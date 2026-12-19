import 'dart:async';
import 'dart:convert';
import 'package:dio/dio.dart';
import 'package:drift/drift.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter_inappwebview/flutter_inappwebview.dart';
import 'package:path/path.dart' as p;
import 'package:path_provider/path_provider.dart';

import 'package:finance_copilot/database/database.dart';
import 'package:finance_copilot/database/manual_edit_tracker.dart';
import 'package:finance_copilot/utils/formatters.dart' show formatYmd;
import 'package:finance_copilot/utils/logger.dart';
import 'package:finance_copilot/services/market/web_page_parser.dart';
import 'package:finance_copilot/services/market/market_price_service.dart';

part 'web_market_data_results.dart';

final _log = getLogger('WebMarketDataService');

/// Provider host. Centralised so callers and tests don't sprinkle the
/// literal across the codebase. The host is data — replacing it would
/// change which provider we integrate with.
const kProviderHost = 'www.investing.com';
const kProviderApiHost = 'api.investing.com';

/// Instrument search lives on its own host. The legacy
/// `api/search/v2/search` endpoint still answers 200 but its `quotes` array
/// is permanently empty, so every lookup silently returned nothing: new
/// assets could not be created and imports could not resolve a name or cid
/// (already-resolved assets kept pricing from their cached cid, which is why
/// the breakage stayed invisible). See the search contract test.
const kProviderSearchHost = 'endpoints.investing.com';
const kProviderBase = 'https://$kProviderHost';
const kProviderApiBase = 'https://$kProviderApiHost';
const kProviderSearchBase = 'https://$kProviderSearchHost';

/// The browser the plain HTTP client presents itself as to the provider: a
/// WebKit page, the one the macOS WebView sends. The provider refuses a
/// client that claims to be Chromium (in its user agent or its `sec-ch-ua`
/// hints) without Chromium's TLS handshake, and Dart's handshake is the same
/// on every platform: claiming Chromium is refused everywhere. That is why the
/// identity of the WebView itself — Chromium on Windows and Android — is never
/// borrowed for a plain request without the browser's cookies.
const kProviderClientUserAgent = 'Mozilla/5.0 (Macintosh; Intel Mac OS X 10_15_7) AppleWebKit/605.1.15 (KHTML, like Gecko)';

/// the market data provider exchange name mapping.
/// Synonyms accepted when filtering search results by exchange. Keys are
/// the canonical English name we store in `assets.exchange` and use as
/// the cache-key suffix; values are the alternative spellings the
/// provider may return (Italian-locale variants, etc.).
const _exchangeSynonyms = <String, List<String>>{
  'Milan': ['Milan', 'Milano'],
  'NYSE': ['NYSE', 'NASDAQ'], // provider lists AMZN as NASDAQ even though it's NYSE
  'NASDAQ': ['NASDAQ'],
  'AMEX': ['AMEX'],
  'Xetra': ['Xetra'],
  'Frankfurt': ['Frankfurt', 'Francoforte'],
  'London': ['London', 'Londra'],
  'Amsterdam': ['Amsterdam'],
  'Paris': ['Paris', 'Parigi'],
  'Brussels': ['Brussels', 'Bruxelles'],
  'Lisbon': ['Lisbon', 'Lisbona'],
  'Switzerland': ['Switzerland', 'Svizzera'],
  'Toronto': ['Toronto'],
  'Hong Kong': ['Hong Kong'],
  'Tokyo': ['Tokyo'],
};

/// What the CF-solve loop should do after a page finished loading in the
/// headless WebView. Pure decision logic, extracted for testability.
enum CfSolveAction {
  /// Challenge interstitial is still running — do nothing and wait.
  wait,

  /// We were bounced to the www host — navigate back to the api host.
  goToApiHost,

  /// The API probe succeeded — extract cookies and finish.
  solved,

  /// The API is challenge-protected — navigate top-level to the API URL
  /// (a real navigation can pass the managed challenge; a fetch() cannot).
  startChallengeNav,
}

/// Decides the next step of the Cloudflare solve loop.
///
/// The provider hardened its bot protection: the api-host root page is no
/// longer challenged, but `/api/financialdata/...` paths serve a Cloudflare
/// *managed challenge* (`cf-mitigated: challenge`). A JS `fetch()` can never
/// pass that challenge — only a top-level navigation can — so when the probe
/// comes back 403 we navigate the WebView to the API URL itself.
@visibleForTesting
CfSolveAction nextCfSolveAction({
  required String? title,
  required String? host,
  required int? probeStatus,
  required bool challengeNavStarted,
}) {
  if (title != null && title.contains('Just a moment')) return CfSolveAction.wait;
  if (host == kProviderHost) return CfSolveAction.goToApiHost;
  if (probeStatus == 200) return CfSolveAction.solved;
  if (!challengeNavStarted) return CfSolveAction.startChallengeNav;
  return CfSolveAction.wait;
}

/// Fetches historical prices from the market data provider.
///
/// Asks with a plain HTTP client first: the provider answers it unless it is
/// challenging clients. Only then a headless WebView solves the Cloudflare
/// challenge, and the requests go through it (or through the plain client with
/// its cookies, where the provider accepts that) for the rest of the session.
class WebMarketDataService extends MarketPriceService {
  static const _requestTimeout = Duration(seconds: 20);
  static const _webViewReadyTimeout = Duration(seconds: 35);

  /// How long after a failed Cloudflare solve no other is started: a solve
  /// waits up to 30 s for a page that may never load, and every request of a
  /// sync would otherwise wait for its own. A refresh starts over at once
  /// (see [syncPrices]).
  static const _solveRetryAfter = Duration(minutes: 5);

  /// The pauses before a plain request answered with a Cloudflare challenge
  /// is asked again, one per extra try (see [_fetchDirect]).
  static const defaultChallengeRetryPauses = [Duration(seconds: 1), Duration(seconds: 2)];
  final List<Duration> _challengeRetryPauses;

  final Dio _dio;
  final Future<String?> Function(Uri)? _pageFetcher;
  final Future<Map<String, dynamic>?> Function(String url, String domainId)? _jsFetchOverride;

  /// Test seam: when non-null, [_ensureWebView] calls this instead of the
  /// real headless-WebView Cloudflare solve.
  final Future<bool> Function()? _solveOverride;

  /// Persistent headless WebView for CF-protected API calls.
  HeadlessInAppWebView? _webView;
  InAppWebViewController? _webViewController;
  DateTime? _webViewReadyAt;
  String _cfCookieStr = '';
  String _cfUserAgent = '';

  /// True after Dio gets a 403 — all subsequent fetches use JS fetch.
  bool _dioBlocked = false;

  /// True once a plain request without the browser was not answered with JSON
  /// (a challenge, a refusal, no connection): the session then asks through
  /// the headless WebView, as [_webViewFetch] always did before. A refresh asks
  /// plainly again (see [syncPrices]).
  bool _directBlocked = false;

  /// When the last Cloudflare solve failed (see [_solveRetryAfter]).
  DateTime? _solveFailedAt;

  /// Stops the Cloudflare solve in flight (timers + waiters); see [dispose].
  void Function()? _abortSolve;
  bool _disposed = false;

  /// [pageFetcher] is a test seam: when non-null, [resolveFromInstrumentUrlString]
  /// uses it instead of the built-in Dio + WebView fetch path.
  /// [solveHeadless] is a test seam for the Cloudflare solve step.
  /// [challengeRetryPauses]: see [defaultChallengeRetryPauses].
  WebMarketDataService(
    super.db, {
    Dio? dio,
    Future<String?> Function(Uri)? pageFetcher,
    Future<bool> Function()? solveHeadless,
    @visibleForTesting Future<Map<String, dynamic>?> Function(String url, String domainId)? jsFetchOverride,
    @visibleForTesting List<Duration> challengeRetryPauses = defaultChallengeRetryPauses,
  }) : _challengeRetryPauses = challengeRetryPauses,
       _dio =
           dio ??
           Dio(
             BaseOptions(
               connectTimeout: const Duration(seconds: 10),
               receiveTimeout: _requestTimeout,
               sendTimeout: const Duration(seconds: 10),
             ),
           ),
       _pageFetcher = pageFetcher,
       _solveOverride = solveHeadless,
       _jsFetchOverride = jsFetchOverride;

  @visibleForTesting
  bool get isDisposed => _disposed;

  /// Releases what this instance owns: stops a Cloudflare solve in flight
  /// (its timers, and whoever awaits it), disposes the headless WebView and
  /// closes the network client. The provider calls this when it rebuilds the
  /// service (the DB reloads after an import, restore or wipe), so replaced
  /// instances don't keep a browser and sockets alive. Calls still in flight
  /// then wind down with null/empty results; the instance must not be reused.
  void dispose() {
    if (_disposed) return;
    _disposed = true;
    _abortSolve?.call();
    _abortSolve = null;
    final webView = _webView;
    _webView = null;
    _webViewController = null;
    _webViewReadyAt = null;
    // Fire-and-forget: nothing waits for a replaced instance to wind down.
    unawaited(webView?.dispose().catchError((Object e) => _log.fine('dispose: WebView dispose failed: $e')));
    _dio.close(force: true);
  }

  // ──────────────────────────────────────────────
  // Headless WebView: solve CF + make API calls in same browser context
  // ──────────────────────────────────────────────

  /// The WebView2 environment the headless pages run in, on Windows; null
  /// elsewhere, and where it could not be created (the default one is used
  /// then, as before). Its user data lives in the app's local data folder:
  /// WebView2 otherwise keeps it next to the executable, and where that folder
  /// is not writable (the app unpacked under Program Files) no page ever
  /// loads. Created once, for every instance.
  static Future<WebViewEnvironment?>? _environment;

  /// The cookies of [_environment]'s pages, read in that same environment: the
  /// default cookie store on Windows belongs to the default environment, a
  /// second browser with other cookies.
  static CookieManager? _environmentCookies;

  static Future<WebViewEnvironment?> _webViewEnvironment() {
    if (kIsWeb || defaultTargetPlatform != TargetPlatform.windows) return Future.value();
    return _environment ??= _createEnvironment();
  }

  static Future<WebViewEnvironment?> _createEnvironment() async {
    try {
      final cache = await getApplicationCacheDirectory();
      final environment = await WebViewEnvironment.create(
        settings: WebViewEnvironmentSettings(userDataFolder: p.join(cache.path, 'WebView2')),
      );
      _environmentCookies = CookieManager.instance(webViewEnvironment: environment);
      return environment;
    } catch (e) {
      _log.warning('WebView2 environment not created, using the default one: $e');
      return null;
    }
  }

  static CookieManager get _cookies => _environmentCookies ?? CookieManager.instance();

  /// Test seam: forgets the Windows WebView2 environment, so the next solve
  /// creates it again.
  @visibleForTesting
  static void resetWebViewEnvironmentForTest() {
    _environment = null;
    _environmentCookies = null;
  }

  /// Whether the WebView is ready (CF solved, not expired).
  bool get _isWebViewReady {
    final readyAt = _webViewReadyAt;
    return _webViewController != null && readyAt != null && DateTime.now().difference(readyAt).inMinutes < 30;
  }

  /// Mutex: only one CF solve at a time.
  Completer<bool>? _cfSolving;

  /// Cookie extraction callback for headless WebView.
  Future<void> _onCfSolved(InAppWebViewController controller) async {
    _webViewController = controller;
    _webViewReadyAt = DateTime.now();
    try {
      final cookieManager = _cookies;
      // Collect cookies from both www and api domains
      final merged = <String, String>{};
      for (final domain in ['$kProviderBase/', '$kProviderApiBase/']) {
        final cookies = await cookieManager.getCookies(url: WebUri(domain));
        for (final c in cookies) {
          merged[c.name] = c.value.toString();
        }
      }
      _cfCookieStr = merged.entries.map((e) => '${e.key}=${e.value}').join('; ');
      _cfUserAgent = await controller.evaluateJavascript(source: 'navigator.userAgent') as String? ?? '';
      final hasCf = merged.containsKey('cf_clearance');
      _log.info('Cloudflare solved - ${merged.length} cookies (cf_clearance: $hasCf)');
    } catch (e) {
      _log.warning('Failed to extract cookies: $e');
    }
  }

  /// Ensure WebView is running and CF is solved.
  /// After solving, probes Dio once to check if it works or gets 403.
  /// Within [_solveRetryAfter] of a failed solve, says no at once.
  Future<bool> _ensureWebView() async {
    if (_disposed) return false;
    if (_isWebViewReady) return true;
    final inFlight = _cfSolving;
    if (inFlight != null) return inFlight.future;
    if (_solveFailedAt case final failedAt? when DateTime.now().difference(failedAt) < _solveRetryAfter) return false;
    final solving = Completer<bool>();
    _cfSolving = solving;
    var result = false;
    try {
      result = await (_solveOverride ?? _solveHeadless)();
      // Probe Dio once so all subsequent calls know whether to use Dio or JS
      if (result && !_dioBlocked) {
        try {
          final headers = Map<String, String>.from(_browserHeaders);
          if (_cfUserAgent.isNotEmpty) headers['User-Agent'] = _cfUserAgent;
          if (_cfCookieStr.isNotEmpty) headers['Cookie'] = _cfCookieStr;
          await _dio.get(
            _probeApiUrl,
            options: Options(headers: headers, validateStatus: (s) => s != null && s < 400),
          );
          _log.info('Dio probe: OK - using Dio for API calls');
        } on DioException catch (e) {
          if (e.response?.statusCode == 403) {
            _dioBlocked = true;
            _log.info('Dio probe: 403 - all fetches will use WebView JS');
          }
        } catch (_) {}
      }
    } catch (e) {
      // A failed CF solve must not leave the mutex completer dangling —
      // that would hang every subsequent _ensureWebView call forever.
      _log.warning('_ensureWebView: CF solve failed: $e');
      result = false;
    } finally {
      _solveFailedAt = result ? null : DateTime.now();
      solving.complete(result);
      _cfSolving = null;
    }
    return result;
  }

  /// Test seam: exercises [_ensureWebView] directly so the CF-solve mutex
  /// lifecycle can be verified without a real headless WebView.
  Future<bool> ensureWebViewForTest() => _ensureWebView();

  /// Test seam: installs [controller] as the solved WebView context, as a
  /// completed Cloudflare solve does; null detaches it, as a re-solve does.
  @visibleForTesting
  set webViewControllerForTest(InAppWebViewController? controller) {
    _webViewController = controller;
    _webViewReadyAt = controller == null ? null : DateTime.now();
  }

  /// A small real API request used to (a) probe whether this JS/Dio context
  /// can reach the API and (b) trigger the managed challenge via top-level
  /// navigation. cid 46925 is a liquid, always-available instrument.
  String get _probeApiUrl {
    final now = DateTime.now();
    return _historicalUrl(46925, now.subtract(const Duration(days: 7)), now, addMissingRows: false);
  }

  /// The daily price history of instrument [cid] from [from] to [to].
  /// [addMissingRows] has the provider fill the days without a trade.
  static String _historicalUrl(int cid, DateTime from, DateTime to, {required bool addMissingRows}) =>
      '$kProviderApiBase/api/financialdata/historical/$cid'
      '?start-date=${formatYmd(from)}&end-date=${formatYmd(to)}'
      '&time-frame=Daily&add-missing-rows=$addMissingRows';

  /// The close of one price-history row: `last_closeRaw`, a number or a
  /// numeric string. Null when missing, unreadable or not positive, and for a
  /// row that is not an object.
  static double? _closeOf(Object? row) {
    if (row is! Map) return null;
    final raw = row['last_closeRaw'];
    final price = raw is num ? raw.toDouble() : (raw is String ? double.tryParse(raw) : null);
    return price != null && price > 0 ? price : null;
  }

  /// Runs a same-origin fetch() of [_probeApiUrl] inside the WebView and
  /// returns the HTTP status (or null on JS/timeout errors).
  Future<int?> _jsProbeStatus(InAppWebViewController controller) async {
    try {
      final result = await controller
          .callAsyncJavaScript(
            functionBody:
                '''
          try {
            const r = await fetch('$_probeApiUrl', { headers: { 'domain-id': 'www' } });
            return r.status;
          } catch (e) { return -1; }
        ''',
          )
          .timeout(const Duration(seconds: 15));
      final v = result?.value;
      if (v is int) return v;
      if (v is num) return v.toInt();
      return null;
    } catch (e) {
      _log.fine('_jsProbeStatus: $e');
      return null;
    }
  }

  Future<bool> _solveHeadless() async {
    _log.info('Solving CF via headless WebView...');
    final previous = _webView;
    if (previous != null) {
      try {
        await previous.dispose();
      } catch (_) {}
      _webView = null;
      _webViewController = null;
    }
    final environment = await _webViewEnvironment();
    // Disposed while the old WebView was torn down: a new one would leak.
    if (_disposed) return false;
    _dioBlocked = false; // reset — will probe after solve
    final completer = Completer<bool>();
    Timer? timeout;
    Timer? cookiePoll;
    bool challengeNavStarted = false;
    bool handling = false;
    _abortSolve = () {
      timeout?.cancel();
      cookiePoll?.cancel();
      if (!completer.isCompleted) completer.complete(false);
    };

    Future<void> finish(InAppWebViewController controller) async {
      if (completer.isCompleted) return;
      timeout?.cancel();
      cookiePoll?.cancel();
      await _onCfSolved(controller);
      // An abort may have resolved the solve while cookies were extracted.
      if (!completer.isCompleted) completer.complete(true);
    }

    // Top-level navigation to the API URL: a real navigation can pass the
    // managed challenge that now protects /api/financialdata/... paths,
    // where a fetch() cannot.
    Future<void> startChallengeNav(InAppWebViewController controller) async {
      challengeNavStarted = true;
      _log.info('API is challenge-protected, navigating to API URL to solve...');
      await controller.loadUrl(urlRequest: URLRequest(url: WebUri(_probeApiUrl)));
      // Fallback for platforms where the final JSON response does not render
      // as a page (no onLoadStop, e.g. Android treats it as a download):
      // detect challenge completion via the clearance cookie, then hop back
      // to the api root to restore a same-origin JS context for fetches.
      cookiePoll = Timer.periodic(const Duration(seconds: 1), (_) async {
        if (completer.isCompleted) {
          cookiePoll?.cancel();
          return;
        }
        try {
          final cookies = await _cookies.getCookies(url: WebUri('$kProviderApiBase/'));
          if (cookies.any((c) => c.name == 'cf_clearance')) {
            cookiePoll?.cancel();
            _log.info('cf_clearance obtained, returning to api root...');
            await controller.loadUrl(
              urlRequest: URLRequest(url: WebUri('$kProviderApiBase/')),
            );
          }
        } catch (_) {}
      });
    }

    final webView = _webView = HeadlessInAppWebView(
      webViewEnvironment: environment,
      // Start on the api host so subsequent fetch() calls are same-origin.
      initialUrlRequest: URLRequest(url: WebUri('$kProviderApiBase/')),
      initialSettings: InAppWebViewSettings(javaScriptEnabled: true),
      onLoadStop: (controller, url) async {
        if (completer.isCompleted || handling) return;
        handling = true;
        try {
          final title = await controller.getTitle();
          _log.fine('CF headless onLoadStop: url=$url title=$title');

          // Only probe when the decision needs it (not on challenge pages).
          final needsProbe = !(title?.contains('Just a moment') ?? false) && url?.host != kProviderHost;
          final probeStatus = needsProbe ? await _jsProbeStatus(controller) : null;

          switch (nextCfSolveAction(
            title: title,
            host: url?.host,
            probeStatus: probeStatus,
            challengeNavStarted: challengeNavStarted,
          )) {
            case CfSolveAction.wait:
              if (challengeNavStarted && probeStatus != null) {
                _log.warning('CF solve: API probe still $probeStatus after challenge nav');
              }
            case CfSolveAction.goToApiHost:
              _log.info('Landed on www, navigating to api host for same-origin...');
              await controller.loadUrl(
                urlRequest: URLRequest(url: WebUri('$kProviderApiBase/')),
              );
            case CfSolveAction.solved:
              await finish(controller);
            case CfSolveAction.startChallengeNav:
              await startChallengeNav(controller);
          }
        } finally {
          handling = false;
        }
      },
    );
    timeout = Timer(const Duration(seconds: 30), () async {
      _log.warning('CF headless timed out');
      cookiePoll?.cancel();
      try {
        await _webView?.dispose();
      } catch (_) {}
      _webView = null;
      if (!completer.isCompleted) completer.complete(false);
    });
    await webView.run();
    return completer.future;
  }

  /// Fetch API data by running fetch() inside the WebView's JS context.
  /// Same-origin since the WebView is loaded on the api host.
  Future<Map<String, dynamic>?> _fetchViaJsFetch(String url, {String domainId = 'www'}) async {
    if (_jsFetchOverride != null) {
      return _jsFetchOverride(url, domainId);
    }
    // Read once: a re-solve nulls the field while the first script is in
    // flight, and the fallback below must run on the same page anyway.
    final controller = _webViewController;
    if (controller == null) return null;
    try {
      final js =
          '''
        (async () => {
          try {
            const r = await fetch('$url', {
              headers: { 'domain-id': '$domainId' }
            });
            if (!r.ok) return JSON.stringify({__error: r.status});
            return JSON.stringify(await r.json());
          } catch(e) {
            return JSON.stringify({__error: e.toString()});
          }
        })()
      ''';
      final result = await controller
          .callAsyncJavaScript(
            functionBody:
                '''
          const r = await fetch('$url', {
            headers: { 'domain-id': '$domainId' }
          });
          if (!r.ok) return {__error: r.status};
          return await r.json();
        ''',
          )
          .timeout(_requestTimeout);
      if (result == null || result.value == null) {
        // Fallback to evaluateJavascript for platforms where callAsyncJavaScript
        // doesn't work as expected
        final resultStr = await controller.evaluateJavascript(source: js).timeout(_requestTimeout);
        if (resultStr == null) return null;
        final decoded = jsonDecode(resultStr is String ? resultStr : resultStr.toString());
        if (decoded is Map<String, dynamic> && decoded.containsKey('__error')) {
          _log.warning('_fetchViaJsFetch: $url -> error ${decoded['__error']}');
          return null;
        }
        return decoded as Map<String, dynamic>;
      }
      final value = result.value;
      // The platforms hand the script's object back in different shapes: JSON
      // decoded on Windows and Android, the native dictionary (a
      // Map<Object?, Object?>, its rows too) on macOS. One shape for all.
      if (value is Map) {
        final map = jsonDecode(jsonEncode(value)) as Map<String, dynamic>;
        if (map.containsKey('__error')) {
          _log.warning('_fetchViaJsFetch: $url -> error ${map['__error']}');
          return null;
        }
        return map;
      }
      // If returned as string, decode it
      if (value is String) {
        final decoded = jsonDecode(value);
        if (decoded is Map<String, dynamic> && decoded.containsKey('__error')) {
          _log.warning('_fetchViaJsFetch: $url -> error ${decoded['__error']}');
          return null;
        }
        return decoded as Map<String, dynamic>;
      }
      return null;
    } catch (e) {
      _log.fine('_fetchViaJsFetch: $url -> $e');
      return null;
    }
  }

  /// Fetch HTML via the WebView's JS context (bypasses CF for pages like
  /// the provider's equities pages that block plain Dio). Used by CompositionService.
  ///
  /// Asked with [InAppWebViewController.callAsyncJavaScript], which waits for
  /// the page's fetch on every platform: on Windows `evaluateJavascript` hands
  /// back the pending promise as nothing, so it alone never returned a page
  /// there. `evaluateJavascript` stays the fallback where the first gives no
  /// page, as in [_fetchViaJsFetch].
  Future<String?> fetchHtml(String url) async {
    if (!_isWebViewReady) {
      final ok = await _ensureWebView().timeout(_webViewReadyTimeout, onTimeout: () => false);
      if (!ok) return null;
    }
    // Read once, after the wait above: a re-solve or dispose nulls the field.
    final controller = _webViewController;
    if (controller == null) return null;
    String? page(Object? value) => value is String && value.isNotEmpty ? value : null;
    try {
      final result = await controller
          .callAsyncJavaScript(
            functionBody:
                '''
          const r = await fetch('$url');
          if (!r.ok) return null;
          return await r.text();
        ''',
          )
          .timeout(_requestTimeout);
      if (page(result?.value) case final html?) return html;
    } catch (e) {
      _log.fine('fetchHtml: $url -> $e');
    }
    try {
      final result = await controller
          .evaluateJavascript(
            source:
                '''
        (async () => {
          try {
            const r = await fetch('$url');
            if (!r.ok) return null;
            return await r.text();
          } catch(e) { return null; }
        })()
      ''',
          )
          .timeout(_requestTimeout);
      return page(result);
    } catch (e) {
      _log.fine('fetchHtml: $url -> $e');
      return null;
    }
  }

  /// Headers that mimic a real browser's XHR call (from Edge HAR analysis),
  /// without the `sec-ch-ua` client hints: they claim Chromium, which the
  /// provider refuses from a client without Chromium's TLS handshake (see
  /// [kProviderClientUserAgent]).
  static const _browserHeaders = {
    'Accept': '*/*',
    'Accept-Language': 'en-US,en;q=0.9',
    'Origin': kProviderBase,
    'Referer': '$kProviderBase/',
    'Domain-Id': 'www',
    'sec-fetch-dest': 'empty',
    'sec-fetch-mode': 'cors',
    'sec-fetch-site': 'same-site',
  };

  /// Make a CF-protected API call.
  ///
  /// Asked plainly first ([_fetchDirect]): no browser is started while the
  /// provider answers that way — a headless WebView costs seconds to start
  /// (WebView2 on Windows most of all) and runs every request through its
  /// page. Once a plain request is refused, the session goes through the
  /// WebView: Dio with its cookies where the provider accepts that (403 e.g.
  /// where the WebView's identity is Chromium, see [kProviderClientUserAgent]),
  /// else JS fetch in its page.
  Future<Map<String, dynamic>?> _webViewFetch(String url, {String domainId = 'www'}) async {
    // The [jsFetchOverride] test seam replaces the transport wholesale, so
    // there is no WebView to get ready and no Cloudflare challenge to solve.
    // Without this, any test driving a caller of this method (e.g. `search`)
    // would just get null from the readiness gate.
    if (_jsFetchOverride != null) {
      return _fetchViaJsFetch(url, domainId: domainId).timeout(_requestTimeout, onTimeout: () => null);
    }

    if (!_directBlocked) {
      final direct = await _fetchDirect(url, domainId: domainId);
      if (direct != null) return direct;
    }

    // Ensure WebView is ready (solves CF, caches cookies, probes Dio)
    if (!_isWebViewReady) {
      final ok = await _ensureWebView().timeout(_webViewReadyTimeout, onTimeout: () => false);
      if (!ok) return null;
    }

    // If Dio is known to be blocked, go straight to JS fetch
    if (_dioBlocked) {
      return await _fetchViaJsFetch(url, domainId: domainId).timeout(_requestTimeout, onTimeout: () => null);
    }

    return _fetchWithDioThenJs(url, domainId: domainId).timeout(_requestTimeout, onTimeout: () => null);
  }

  /// [url] asked by the plain client without the browser's cookies, as a
  /// WebKit page would ask it ([_browserHeaders], [kProviderClientUserAgent]).
  /// Null when the answer is not JSON — a challenge, a refusal, an error, no
  /// connection — and then [_directBlocked]: the rest of the session asks
  /// through the WebView.
  ///
  /// A Cloudflare challenge ([isCloudflareChallenge]) is asked again after
  /// each of [_challengeRetryPauses]: Cloudflare challenges now and then a
  /// client it lets through the rest of the time (requests from a datacenter
  /// network most of all), and the same request asked again is answered.
  /// Every other answer is final: a refusal, an error, a moved endpoint or a
  /// changed answer is never hidden behind tries.
  Future<Map<String, dynamic>?> _fetchDirect(String url, {required String domainId}) async {
    String? failure;
    for (var tries = 0; ; tries++) {
      var challenged = false;
      try {
        final response = await _dio
            .get<Object?>(
              url,
              options: Options(
                responseType: ResponseType.json,
                headers: {..._browserHeaders, 'Domain-Id': domainId, 'User-Agent': kProviderClientUserAgent},
              ),
            )
            .timeout(_requestTimeout);
        final data = response.data;
        if (data is Map<String, dynamic>) return data;
        if (data is Map) return Map<String, dynamic>.from(data);
        failure = 'no JSON answer';
      } on DioException catch (e) {
        challenged = isCloudflareChallenge(e.response);
        failure = '${e.response?.statusCode ?? e.type.name}${challenged ? ' (challenge)' : ''}';
      } catch (e) {
        failure = '$e';
      }
      if (!challenged || tries >= _challengeRetryPauses.length || _disposed) break;
      _log.info('Direct request: challenged - asking again (${tries + 1} of ${_challengeRetryPauses.length})');
      await Future<void>.delayed(_challengeRetryPauses[tries]);
    }
    if (!_directBlocked) _log.info('Direct request: $failure - using the WebView for the rest of the session');
    _directBlocked = true;
    return null;
  }

  /// [response] is Cloudflare challenging the client (a 403 it marks
  /// `cf-mitigated: challenge`), not the provider refusing the request.
  @visibleForTesting
  static bool isCloudflareChallenge(Response<Object?>? response) =>
      response?.statusCode == 403 && response?.headers.value('cf-mitigated') == 'challenge';

  @visibleForTesting
  Future<Map<String, dynamic>?> fetchWithDioThenJsForTest(
    String url, {
    String domainId = 'www',
  }) => _fetchWithDioThenJs(url, domainId: domainId);

  Future<Map<String, dynamic>?> _fetchWithDioThenJs(String url, {String domainId = 'www'}) async {
    try {
      final headers = Map<String, String>.from(_browserHeaders);
      // The WebView's own identity: its clearance cookie is only good with it.
      headers['User-Agent'] = _cfUserAgent.isNotEmpty ? _cfUserAgent : kProviderClientUserAgent;
      if (_cfCookieStr.isNotEmpty) {
        headers['Cookie'] = _cfCookieStr;
      }

      // Typed as what it is before the checks below: any JSON value.
      final response = await _dio.get<Object?>(
        url,
        options: Options(
          responseType: ResponseType.json,
          headers: headers,
        ),
      );
      final data = response.data;
      if (data is Map<String, dynamic>) return data;
      if (data is Map) return Map<String, dynamic>.from(data);
      _log.info('_webViewFetch: Dio returned non-JSON response, switching to JS fetch');
      _dioBlocked = true;
      return await _fetchViaJsFetch(url, domainId: domainId);
    } on DioException catch (e) {
      if (e.response?.statusCode == 403) {
        _dioBlocked = true;
        _log.info('_webViewFetch: Dio 403, switching to JS fetch');
        return await _fetchViaJsFetch(url, domainId: domainId).timeout(_requestTimeout, onTimeout: () => null);
      }
      _log.info('_webViewFetch: Dio ${e.response?.statusCode}, switching to JS fetch');
      _dioBlocked = true;
      return await _fetchViaJsFetch(url, domainId: domainId).timeout(_requestTimeout, onTimeout: () => null);
    } catch (e) {
      _log.fine('_webViewFetch: failed - $e');
      return null;
    }
  }

  // ──────────────────────────────────────────────
  // the market data provider API: Search
  // ──────────────────────────────────────────────

  /// Search the market data provider for any query (name, ISIN, ticker, fund ID).
  /// Searches both international (www) and Italian (it) domains, merges results.
  /// Type names always come from the English (www) domain for consistent classification.
  /// Build the instrument-search URL for [query]. Exposed so the contract
  /// test can assert the app and the test agree on the endpoint.
  @visibleForTesting
  static String searchUrlFor(String query) =>
      '$kProviderSearchBase/pd-instruments/v1/instruments/search'
      '?query=${Uri.encodeComponent(query)}&domain_id=$_searchDomainId';

  /// Catalogue id for the instrument-search endpoint. `1` is the
  /// international catalogue and already covers Italian bonds and funds, so
  /// one call replaces the legacy www + it domain pair.
  static const _searchDomainId = 1;

  Future<List<ProviderSearchResult>> search(String query) async {
    final url = searchUrlFor(query);

    _log.info('search: $query');

    // Via _webViewFetch (Dio or in-page JS depending on _dioBlocked) because
    // the endpoint sits behind the same Cloudflare challenge as the rest.
    final results = <int, ProviderSearchResult>{};
    try {
      final data = await _webViewFetch(url, domainId: 'www');
      final instruments = (data?['instruments'] as List?) ?? const [];
      for (final entry in instruments) {
        final r = _parseSearchResult(entry);
        if (r == null) continue;
        results.putIfAbsent(r.cid, () => r);
      }
    } catch (e) {
      _log.warning('search: failed for $query: $e');
    }

    _log.info('search: got ${results.length} results for $query');
    return results.values.toList();
  }

  /// Resolve exchange listings for [isin] even when the search index does not
  /// match the raw ISIN. Every returned listing is verified against the
  /// instrument page ISIN before it can be used for pricing or asset creation.
  Future<List<ProviderSearchResult>> resolveListingsByIsin({
    required String isin,
    String? description,
    String? preferredTicker,
    String? preferredExchange,
    Iterable<String> extraQueries = const [],
  }) async {
    final targetIsin = isin.trim().toUpperCase();
    if (targetIsin.isEmpty) return const [];

    final byCid = <int, ProviderSearchResult>{};
    final detailsByCid = <int, ProviderSearchResult?>{};
    final canonicalPreferredExchange = _canonicalExchange(preferredExchange);
    final cached = await _cachedPreferredListing(
      isin: targetIsin,
      preferredTicker: preferredTicker,
      preferredExchange: canonicalPreferredExchange,
    );
    if (cached != null) byCid[cached.cid] = cached;

    final queries = _instrumentLookupQueries(
      isin: targetIsin,
      description: description,
      preferredTicker: preferredTicker,
      extraQueries: extraQueries,
    );

    for (final query in queries) {
      final results = await search(query);
      final isExactIsinQuery = query.trim().toUpperCase() == targetIsin;
      for (final candidate in results) {
        if (isExactIsinQuery || _matchesPreferredListing(candidate, preferredTicker, canonicalPreferredExchange)) {
          final listing = _trustedSearchListing(candidate, targetIsin);
          byCid[listing.cid] = listing;
          await _cacheResolvedListing(targetIsin, listing);
          continue;
        }

        final details = detailsByCid.putIfAbsent(
          candidate.cid,
          () => candidate.isin == targetIsin ? candidate : null,
        );
        final resolved = details ?? await resolveSearchResultDetails(candidate);
        detailsByCid[candidate.cid] = resolved;
        final resolvedIsin = (resolved?.isin ?? candidate.isin)?.trim().toUpperCase();
        if (resolvedIsin != targetIsin) continue;

        final listing = _mergeSearchAndPageResult(
          candidate,
          resolved,
          targetIsin,
        );
        byCid[listing.cid] = listing;
        await _cacheResolvedListing(targetIsin, listing);
      }
    }

    return byCid.values.toList()..sort((a, b) {
      final byExchange = a.exchange.compareTo(b.exchange);
      if (byExchange != 0) return byExchange;
      return a.symbol.compareTo(b.symbol);
    });
  }

  /// Fetch historical prices for an already-resolved listing. This avoids
  /// resolving the ticker again through a default exchange before an asset row
  /// exists locally.
  Future<Map<DateTime, double>> fetchHistoricalPricesForListing(
    ProviderSearchResult listing,
    DateTime from,
  ) {
    if (listing.cid <= 0) return Future.value(const {});
    final label = listing.symbol.trim().isNotEmpty ? listing.symbol : listing.description;
    return _fetchByCid(listing.cid, from, label: label);
  }

  List<String> _instrumentLookupQueries({
    required String isin,
    required String? description,
    required String? preferredTicker,
    required Iterable<String> extraQueries,
  }) {
    final seen = <String>{};
    final queries = <String>[];

    void add(String value) {
      final normalized = _squashLookupWhitespace(value);
      if (normalized.length < 3) return;
      final key = normalized.toLowerCase();
      if (seen.add(key)) queries.add(normalized);
    }

    add(isin);
    final ticker = preferredTicker?.trim();
    if (ticker != null && ticker.isNotEmpty) {
      add(ticker);
    }
    final desc = description?.trim();
    if (desc != null && desc.isNotEmpty) {
      add(desc);
      add(_removeInstrumentLookupNoise(desc));
      final significantPrefix = _significantLookupTokens(desc).take(6).join(' ');
      add(significantPrefix);
    }
    for (final query in extraQueries) {
      add(query);
    }
    return queries;
  }

  Future<ProviderSearchResult?> _cachedPreferredListing({
    required String isin,
    required String? preferredTicker,
    required String? preferredExchange,
  }) async {
    final ticker = preferredTicker?.trim();
    final exchange = preferredExchange?.trim();
    if (ticker == null || ticker.isEmpty || exchange == null || exchange.isEmpty) return null;
    final cachedCid = await _readConfig('PROVIDER_CID_${isin}_$exchange');
    final cid = cachedCid == null ? null : int.tryParse(cachedCid);
    if (cid == null || cid <= 0) return null;

    final url = await _readConfig('PROVIDER_URL_${isin}_$exchange');
    var type = await _readConfig('PROVIDER_TYPE_${isin}_$exchange') ?? '';
    if (type.isEmpty) {
      final recovered = await _recoverListingType(
        ticker: ticker,
        exchange: exchange,
        cid: cid,
      );
      type = recovered ?? '';
    }

    return ProviderSearchResult(
      cid: cid,
      description: '',
      symbol: ticker,
      exchange: exchange,
      flag: '',
      type: type,
      url: url,
      isin: isin,
    );
  }

  Future<String?> _recoverListingType({
    required String ticker,
    required String exchange,
    required int cid,
  }) async {
    final candidates = await search(ticker);
    for (final candidate in candidates) {
      if (candidate.cid == cid) return candidate.type;
      if (candidate.symbol.trim().toUpperCase() == ticker.toUpperCase() && _canonicalExchange(candidate.exchange) == exchange) {
        return candidate.type;
      }
    }
    return null;
  }

  bool _matchesPreferredListing(
    ProviderSearchResult candidate,
    String? preferredTicker,
    String? preferredExchange,
  ) {
    final ticker = preferredTicker?.trim().toUpperCase();
    final exchange = preferredExchange?.trim();
    if (ticker == null || ticker.isEmpty || exchange == null || exchange.isEmpty) return false;
    return candidate.symbol.trim().toUpperCase() == ticker && _canonicalExchange(candidate.exchange) == exchange;
  }

  ProviderSearchResult _trustedSearchListing(ProviderSearchResult candidate, String verifiedIsin) {
    return ProviderSearchResult(
      cid: candidate.cid,
      description: candidate.description,
      symbol: candidate.symbol,
      exchange: _canonicalExchange(candidate.exchange) ?? candidate.exchange,
      flag: candidate.flag,
      type: candidate.type,
      url: candidate.url,
      isin: verifiedIsin,
    );
  }

  String? _canonicalExchange(String? exchange) {
    final value = exchange?.trim();
    if (value == null || value.isEmpty) return null;
    return exchangeSynonyms[value] ?? value;
  }

  static final _lookupNoiseWords = RegExp(
    r'\b(UCITS|ETF|ETC|ETN|ACC|DIST|DR|USD|EUR|GBP|CHF|HEDGED|CLASS|1C)\b',
    caseSensitive: false,
  );

  static String _removeInstrumentLookupNoise(String value) => _squashLookupWhitespace(value.replaceAll(_lookupNoiseWords, ' '));

  static Iterable<String> _significantLookupTokens(String value) sync* {
    for (final token in _squashLookupWhitespace(value).split(' ')) {
      if (token.isEmpty) continue;
      if (_lookupNoiseWords.hasMatch(token)) continue;
      yield token;
    }
  }

  static String _squashLookupWhitespace(String value) => value.replaceAll(RegExp(r'\s+'), ' ').trim();

  ProviderSearchResult _mergeSearchAndPageResult(
    ProviderSearchResult searchResult,
    ProviderSearchResult? pageResult,
    String verifiedIsin,
  ) {
    String firstNonEmpty(String? preferred, String fallback) {
      final value = preferred?.trim();
      return value == null || value.isEmpty ? fallback : value;
    }

    return ProviderSearchResult(
      cid: pageResult?.cid ?? searchResult.cid,
      description: firstNonEmpty(pageResult?.description, searchResult.description),
      symbol: firstNonEmpty(pageResult?.symbol, searchResult.symbol),
      exchange:
          exchangeSynonyms[firstNonEmpty(pageResult?.exchange, searchResult.exchange)] ??
          firstNonEmpty(pageResult?.exchange, searchResult.exchange),
      flag: firstNonEmpty(pageResult?.flag, searchResult.flag),
      type: firstNonEmpty(pageResult?.type, searchResult.type),
      url: pageResult?.url ?? searchResult.url,
      isin: verifiedIsin,
    );
  }

  /// The settings value cached under [key], or null.
  Future<String?> _readConfig(String key) async {
    final row = await db
        .customSelect(
          'SELECT value FROM app_configs WHERE key = ?',
          variables: [Variable.withString(key)],
        )
        .getSingleOrNull();
    return row?.read<String>('value');
  }

  /// Caches [value] under [key] (replacing an older one) with a note of what
  /// it is. A provider cache, never an edit, whoever triggers the lookup.
  Future<void> _writeConfig(String key, String value, String description) => automaticWrites(
    () => db.into(db.appConfigs).insertOnConflictUpdate(AppConfigsCompanion.insert(key: key, value: value, description: Value(description))),
  );

  Future<void> _cacheResolvedListing(String isin, ProviderSearchResult listing) async {
    final exchange = exchangeSynonyms[listing.exchange] ?? listing.exchange;
    if (exchange.isEmpty) return;
    await _writeConfig('PROVIDER_CID_${isin}_$exchange', listing.cid.toString(), 'the market data provider cid for $isin on $exchange');
    if (listing.url != null && listing.url!.isNotEmpty) {
      await _writeConfig('PROVIDER_URL_${isin}_$exchange', listing.url!, 'the market data provider URL for $isin');
    }
    if (listing.type.trim().isNotEmpty) {
      await _writeConfig('PROVIDER_TYPE_${isin}_$exchange', listing.type, 'the market data provider type for $isin');
    }
  }

  /// Resolve a user-pasted instrument page URL into an [ProviderSearchResult]
  /// by fetching the page and parsing its embedded `__NEXT_DATA__` JSON,
  /// running canonicalisation up-front and surfacing categorised rejection
  /// reasons for the UI.
  ///
  /// Used when the search API has an indexing gap (some bonds / niche
  /// instruments are reachable by URL but missing from the search corpus).
  /// Caches the resolved cid and URL under the existing
  /// `PROVIDER_CID_<cacheKey>_<exchange>` / `PROVIDER_URL_<cacheKey>_<exchange>`
  /// keys so subsequent [_searchCid] calls hit cache.
  Future<UrlResolveResult> resolveFromInstrumentUrlString(
    String raw, {
    required String cacheKey,
    required String exchange,
  }) async {
    final outcome = canonicaliseInstrumentUrl(raw);
    final canonical = outcome.uri;
    if (canonical == null) {
      // A rejected outcome always names its reason; one that names none is
      // no usable address either.
      return switch (outcome.rejection) {
        InstrumentUrlRejection.invalidFormat || null => const UrlResolveInvalidFormat(),
        InstrumentUrlRejection.wrongHost => const UrlResolveWrongHost(),
        InstrumentUrlRejection.unsupportedCategory => const UrlResolveUnsupportedCategory(),
      };
    }

    String? html;
    try {
      html = await (_pageFetcher ?? _fetchInstrumentPage)(canonical);
    } catch (e) {
      _log.fine('resolveFromInstrumentUrl: fetch threw: $e');
      return const UrlResolveFetchFailed();
    }
    if (html == null || html.isEmpty) {
      return const UrlResolveFetchFailed();
    }

    final parsed = parseProviderPage(html, canonical);
    if (parsed == null) {
      return const UrlResolveParseFailed();
    }

    // Cache cid + URL so future _searchCid calls short-circuit.
    await _writeConfig('PROVIDER_CID_${cacheKey}_$exchange', parsed.cid.toString(), 'the market data provider cid for $cacheKey on $exchange');
    if (parsed.url != null && parsed.url!.isNotEmpty) {
      await _writeConfig('PROVIDER_URL_${cacheKey}_$exchange', parsed.url!, 'the market data provider URL for $cacheKey');
    }
    _log.info('resolveFromInstrumentUrl: $cacheKey on $exchange -> cid=${parsed.cid}');
    return UrlResolveOk(parsed);
  }

  /// Resolve a search hit to its instrument-page metadata without writing
  /// cache rows. This is used by UI flows that need the canonical ISIN after
  /// a generic name/ticker search.
  Future<ProviderSearchResult?> resolveSearchResultDetails(
    ProviderSearchResult result,
  ) async {
    final rawUrl = result.url?.trim();
    if (rawUrl == null || rawUrl.isEmpty) return null;

    final absoluteUrl = rawUrl.startsWith('http') ? rawUrl : '$kProviderBase$rawUrl';
    final outcome = canonicaliseInstrumentUrl(absoluteUrl);
    final canonical = outcome.uri;
    if (canonical == null) return null;

    String? html;
    try {
      html = await (_pageFetcher ?? _fetchInstrumentPage)(canonical);
    } catch (e) {
      _log.fine('resolveSearchResultDetails: fetch threw: $e');
      return null;
    }
    if (html == null || html.isEmpty) return null;

    return parseProviderPage(html, canonical);
  }

  /// Fetch an instrument page HTML. Plain Dio first (works for most pages and
  /// avoids cross-origin fetch limits); if blocked (403), fall back to the
  /// CF-aware WebView fetch.
  Future<String?> _fetchInstrumentPage(Uri url) async {
    try {
      final response = await _dio.get<String>(
        url.toString(),
        options: Options(
          headers: {
            'User-Agent': kProviderClientUserAgent,
            'Accept': 'text/html,application/xhtml+xml',
            'Accept-Language': 'en-US,en;q=0.9',
          },
          responseType: ResponseType.plain,
          followRedirects: true,
          validateStatus: (s) => s != null && s < 400,
        ),
      );
      return response.data;
    } on DioException catch (e) {
      if (e.response?.statusCode == 403) {
        _log.info('_fetchInstrumentPage: 403, retrying via WebView for ${url.path}');
        return await fetchHtml(url.toString());
      }
      _log.fine('_fetchInstrumentPage: ${e.response?.statusCode} for ${url.path}');
      return null;
    } catch (e) {
      _log.fine('_fetchInstrumentPage: $e');
      return null;
    }
  }

  /// Parse one entry of the instrument-search response, or null when the entry
  /// carries no usable instrument id.
  ///
  /// Every fallback below is load-bearing — the payload differs per instrument
  /// class:
  ///  * `symbol` is ABSENT for currency pairs; `display_symbol`/`short_name`
  ///    hold "EUR/USD" there, and the FX cid lookup matches on that string.
  ///  * `type` is lowercase singular for most classes (`etf`, `bond`, `fund`,
  ///    `currency`) but plural title-case for equities (`Equities`), so
  ///    classification must go through [normaliseProviderType].
  ///  * `ISIN` is returned directly. The legacy endpoint never was, which is
  ///    why [resolveListingsByIsin] had to fetch the instrument page just to
  ///    verify a match; it can now short-circuit.
  static ProviderSearchResult? _parseSearchResult(Object? entry) {
    if (entry is! Map) return null;
    // An int, or the same id as a whole double: macOS hands the numbers of an
    // answer read in the WebView's page back as doubles.
    final cid = switch (entry['id']) {
      final int id => id,
      final double id when id == id.truncateToDouble() => id.toInt(),
      _ => null,
    };
    if (cid == null) return null;
    String field(String key) => (entry[key] as String?)?.trim() ?? '';
    String firstOf(List<String> keys) => keys.map(field).firstWhere((v) => v.isNotEmpty, orElse: () => '');

    final symbol = firstOf(['symbol', 'display_symbol', 'short_name']);
    final isin = field('ISIN');
    final link = field('link');
    return ProviderSearchResult(
      cid: cid,
      description: firstOf(['long_name', 'short_name']),
      symbol: symbol,
      exchange: field('exchange_short_name'),
      flag: field('country'),
      type: field('type'),
      url: link.isEmpty ? null : link,
      isin: isin.isEmpty ? null : isin,
    );
  }

  /// Search for a ticker/ISIN on the market data provider, filtered by exchange.
  /// Returns the market data provider cid (instrument ID) or null.
  /// When [searchTerm] is an ISIN (12 chars, starts with 2 letters),
  /// matches by exchange only (ISIN results have exchange-specific symbols).
  Future<int?> _searchCid(String searchTerm, String exchange) async {
    // Check cached cid first
    final cidKey = 'PROVIDER_CID_${searchTerm}_$exchange';
    final cachedCid = await _readConfig(cidKey);
    if (cachedCid != null) {
      final cached = int.tryParse(cachedCid);
      if (cached != null) return cached;
    }

    final exchangeNameList = _exchangeSynonyms[exchange] ?? [exchange];
    final isIsin = searchTerm.length == 12 && RegExp(r'^[A-Z]{2}\w{10}$').hasMatch(searchTerm);

    _log.info('searchCid: $searchTerm on ${exchangeNameList.first} (isIsin=$isIsin)');

    final results = await search(searchTerm);

    // Cache helper
    Future<int> cacheAndReturn(ProviderSearchResult r) async {
      await _writeConfig(cidKey, r.cid.toString(), 'the market data provider cid for $searchTerm on ${exchangeNameList.first}');
      if (r.url != null && r.url!.isNotEmpty) {
        await _writeConfig('PROVIDER_URL_${searchTerm}_$exchange', r.url!, 'the market data provider URL for $searchTerm');
      }
      _log.info('searchCid: found $searchTerm -> cid=${r.cid} symbol=${r.symbol} (${r.exchange})');
      return r.cid;
    }

    if (isIsin) {
      // ISIN search: match by exchange only (symbols differ per exchange)
      for (final r in results) {
        if (exchangeNameList.any((name) => name.toLowerCase() == r.exchange.toLowerCase())) {
          return cacheAndReturn(r);
        }
      }
      // No exchange match -- take first result as fallback
      if (results.isNotEmpty) {
        _log.warning(
          'searchCid: ISIN $searchTerm - no exchange match for ${exchangeNameList.first}, '
          'using first result: ${results.first.symbol}@${results.first.exchange}',
        );
        return cacheAndReturn(results.first);
      }
    } else {
      // Ticker search: match by symbol AND exchange
      for (final r in results) {
        if (r.symbol.toUpperCase() == searchTerm.toUpperCase() &&
            exchangeNameList.any((name) => name.toLowerCase() == r.exchange.toLowerCase())) {
          return cacheAndReturn(r);
        }
      }
    }

    _log.warning(
      'searchCid: $searchTerm not found on ${exchangeNameList.first} '
      '(candidates: ${results.map((r) => '${r.symbol}@${r.exchange}').join(', ')})',
    );
    return null;
  }

  // ──────────────────────────────────────────────
  // the market data provider API: Live FX rate
  // ──────────────────────────────────────────────

  /// Cache of FX pair cids: "EUR/USD" → cid
  final _fxCidCache = <String, int>{};

  /// In-memory cache of live FX rates with 10-min TTL.
  final _fxRateCache = <String, (double, DateTime)>{};
  static const _fxRateTtl = Duration(minutes: 10);

  /// In-memory cache of live asset prices (assetId -> (price, fetchedAt)).
  final _livePriceCache = <int, (double, DateTime)>{};

  @override
  void onTodayPriceSynced(int assetId, double price, DateTime date) {
    _livePriceCache[assetId] = (price, date);
  }

  /// Whether the live price for [assetId] was fetched within the last 15 minutes.
  /// If true, the market is considered open; otherwise closed.
  bool isMarketOpen(int assetId) {
    final cached = _livePriceCache[assetId];
    if (cached == null) return false;
    final now = DateTime.now();
    final today = DateTime(now.year, now.month, now.day);
    final priceDate = cached.$2;
    final priceDay = DateTime(priceDate.year, priceDate.month, priceDate.day);
    return !priceDay.isBefore(today);
  }

  /// Get the live exchange rate from [from] to [to] via the market data provider.
  /// Searches for the currency pair, then fetches the latest price.
  ///
  /// Callers asking for a pair whose lookup is already in flight share it
  /// (the asset valuations ask per asset while the rate sync runs, all for
  /// the same few pairs); the shared lookup is dropped once done, so a pair
  /// with no rate is asked again next time.
  Future<double?> getLiveFxRate(String from, String to) {
    if (from == to) return Future.value(1.0);

    final pairKey = '$from/$to';

    // Check cache
    final cached = _fxRateCache[pairKey];
    if (cached != null && DateTime.now().difference(cached.$2) < _fxRateTtl) {
      return Future.value(cached.$1);
    }

    // A block body: `remove` returns this very future, and a future handed
    // back from `whenComplete` would be waited for — by itself.
    return _fxRateInFlight[pairKey] ??= _fetchLiveFxRate(from, to).whenComplete(() {
      _fxRateInFlight.remove(pairKey);
    });
  }

  /// Live-rate lookups in flight, by pair (see [getLiveFxRate]).
  final _fxRateInFlight = <String, Future<double?>>{};

  Future<double?> _fetchLiveFxRate(String from, String to) async {
    final pairKey = '$from/$to';
    final inversePairKey = '$to/$from';

    // Try direct pair first, then inverse
    var rate = await _fetchFxRate(pairKey);
    if (rate != null) {
      _fxRateCache[pairKey] = (rate, DateTime.now());
      _persistFxRate(from, to, rate);
      return rate;
    }

    rate = await _fetchFxRate(inversePairKey);
    if (rate != null) {
      final invRate = 1.0 / rate;
      _fxRateCache[pairKey] = (invRate, DateTime.now());
      _persistFxRate(from, to, invRate);
      return invRate;
    }

    return null;
  }

  /// Persist an FX rate (both directions) to the DB for offline access.
  /// Uses DoNothing on conflict so syncRates (which uses DoUpdate) always wins,
  /// ensuring a single consistent quoting convention (EUR/X) across devices.
  ///
  /// Fire-and-forget: the live rate is returned without waiting for the
  /// offline copy, and a failed write is only logged.
  void _persistFxRate(String from, String to, double rate) {
    final now = DateTime.now();
    final day = DateTime(now.year, now.month, now.day);
    unawaited(
      db
          .into(db.exchangeRates)
          .insert(
            ExchangeRatesCompanion(
              fromCurrency: Value(from),
              toCurrency: Value(to),
              date: Value(day),
              rate: Value(rate),
            ),
            onConflict: DoNothing(),
          )
          .then((_) {}, onError: (Object e) => _log.warning('Failed to persist FX rate $from/$to: $e')),
    );
    unawaited(
      db
          .into(db.exchangeRates)
          .insert(
            ExchangeRatesCompanion(
              fromCurrency: Value(to),
              toCurrency: Value(from),
              date: Value(day),
              rate: Value(1.0 / rate),
            ),
            onConflict: DoNothing(),
          )
          .then((_) {}, onError: (Object e) => _log.warning('Failed to persist FX rate $to/$from: $e')),
    );
  }

  Future<double?> _fetchFxRate(String pairKey) async {
    try {
      final cid = await _fxPairCid(pairKey);
      if (cid == null) return null;

      // Fetch via WebView (same browser context as CF solve)
      final now = DateTime.now();
      final data = await _webViewFetch(_historicalUrl(cid, now.subtract(const Duration(days: 3)), now, addMissingRows: false));
      if (data == null) return null;

      final rows = (data['data'] as List?) ?? [];
      for (final row in rows) {
        final price = _closeOf(row);
        if (price != null) return price;
      }
      return null;
    } catch (e) {
      _log.warning('_fetchFxRate: $pairKey failed - $e');
      return null;
    }
  }

  /// The instrument id of the currency pair [pairKey] (e.g. "EUR/USD"): from
  /// memory, else the settings cache, else a search (then cached in both).
  /// Null when no listing matches the pair.
  Future<int?> _fxPairCid(String pairKey) async {
    final known = _fxCidCache[pairKey];
    if (known != null) return known;
    final cidKey = 'PROVIDER_FX_CID_$pairKey';
    final cached = await _readConfig(cidKey);
    var cid = cached == null ? null : int.tryParse(cached);
    if (cid == null) {
      final results = await search(pairKey);
      for (final r in results) {
        if (r.symbol.replaceAll(' ', '') == pairKey.replaceAll('/', '') || r.symbol == pairKey) {
          cid = r.cid;
          break;
        }
      }
      if (cid == null) return null;
      await _writeConfig(cidKey, cid.toString(), 'the market data provider FX cid for $pairKey');
    }
    _fxCidCache[pairKey] = cid;
    return cid;
  }

  /// Fetch historical FX rates for a currency pair from [since] to today.
  /// Returns a map of date → rate (closing price).
  Future<Map<DateTime, double>> fetchHistoricalFxRates(String from, String to, DateTime since) async {
    final pairKey = '$from/$to';
    final cid = await _fxPairCid(pairKey);
    if (cid == null) return {};
    return _fetchByCid(cid, since, label: pairKey);
  }

  // ──────────────────────────────────────────────
  // the market data provider API: Historical prices
  // ──────────────────────────────────────────────

  Future<Map<DateTime, double>> _fetchByCid(int cid, DateTime from, {String? label}) async {
    final tag = label ?? 'cid=$cid';
    final now = DateTime.now();
    final url = _historicalUrl(cid, from, now, addMissingRows: true);

    _log.info('fetch: $tag (cid=$cid) from ${formatYmd(from)} to ${formatYmd(now)}');

    final dataMap = await _webViewFetch(url);
    if (dataMap == null) {
      _log.fine('fetch: $tag (cid=$cid) - WebView fetch returned null');
      return {};
    }
    final rows = (dataMap['data'] as List?) ?? [];

    final prices = <DateTime, double>{};
    for (final row in rows) {
      // Use raw fields — they have proper types (ISO date, numeric close)
      final dateStr = row['rowDateTimestamp'] as String?;
      final price = _closeOf(row);
      if (dateStr == null || price == null) continue;

      final dt = DateTime.tryParse(dateStr);
      if (dt == null) continue;
      prices[DateTime(dt.year, dt.month, dt.day)] = price;
    }

    _log.info('fetch: $tag (cid=$cid) -> ${prices.length} prices');
    return prices;
  }

  // ──────────────────────────────────────────────
  // MarketPriceService interface
  // ──────────────────────────────────────────────

  @override
  Future<Map<DateTime, double>> fetchHistoricalPrices(String ticker, String currency, DateTime from) async {
    // Look up the asset's exchange to resolve the CID
    final row = await db
        .customSelect(
          'SELECT exchange FROM assets WHERE ticker = ? LIMIT 1',
          variables: [Variable.withString(ticker)],
        )
        .getSingleOrNull();
    final exchange = row?.readNullable<String>('exchange') ?? 'Milan';

    final cid = await _searchCid(ticker, exchange);
    if (cid == null) return {};
    return _fetchByCid(cid, from, label: ticker);
  }

  /// Human-readable label for an asset: "Name [TICKER] (ISIN)".
  static String _assetLabel(Asset asset) {
    final parts = [asset.name];
    if (asset.ticker != null && asset.ticker!.isNotEmpty) {
      parts.add('[${asset.ticker}]');
    }
    if (asset.isin != null && asset.isin!.isNotEmpty && asset.isin != asset.ticker) {
      parts.add('(${asset.isin})');
    }
    return parts.join(' ');
  }

  /// The term an asset is searched by: its ISIN, else its ticker.
  static String? _searchTermOf(Asset asset) {
    final isin = asset.isin;
    return isin != null && isin.isNotEmpty ? isin : asset.ticker;
  }

  /// The provider page of [asset], as cached when its listing was resolved
  /// (under its search term and exchange, Milan when unset), made absolute on
  /// the provider host. Null when the asset has no search term or no page is
  /// cached.
  Future<String?> providerPageUrl(Asset asset) async {
    final searchTerm = _searchTermOf(asset);
    if (searchTerm == null || searchTerm.isEmpty) return null;
    final path = await _readConfig('PROVIDER_URL_${searchTerm}_${asset.exchange ?? 'Milan'}');
    if (path == null) return null;
    return path.startsWith('http') ? path : '$kProviderBase$path';
  }

  /// Backfill missing the market data provider URLs for assets that already have cached CIDs.
  Future<void> _backfillMissingUrls(List<Asset> assets) async {
    final missing = <(String, String, int)>[]; // (searchTerm, exchange, cachedCid)
    for (final asset in assets) {
      final searchTerm = _searchTermOf(asset);
      if (searchTerm == null || searchTerm.isEmpty) continue;
      final exchange = asset.exchange ?? 'Milan';
      if (await _readConfig('PROVIDER_URL_${searchTerm}_$exchange') != null) continue; // already has URL

      final cachedCid = await _readConfig('PROVIDER_CID_${searchTerm}_$exchange');
      if (cachedCid == null) continue; // no CID cached, will be resolved later
      final cid = int.tryParse(cachedCid);
      if (cid == null) continue;

      missing.add((searchTerm, exchange, cid));
    }

    if (missing.isEmpty) return;
    _log.info('backfillUrls: ${missing.length} assets missing URLs');

    await _runBatched(missing, _maxConcurrency, (record) async {
      final (searchTerm, exchange, cid) = record;
      try {
        final results = await search(searchTerm);
        for (final r in results) {
          if (r.cid == cid && r.url != null && r.url!.isNotEmpty) {
            await _writeConfig('PROVIDER_URL_${searchTerm}_$exchange', r.url!, 'the market data provider URL for $searchTerm');
            _log.info('backfillUrls: cached URL for $searchTerm -> ${r.url}');
            break;
          }
        }
      } catch (e) {
        _log.warning('backfillUrls: failed for $searchTerm: $e');
      }
    });
  }

  /// True when [asset] never got a real name from the provider — an import
  /// that could not resolve the instrument leaves the raw identifier as the
  /// display name (e.g. an asset literally called "IE00BSPLC413").
  ///
  /// Deliberately narrow: anything the user could have typed themselves is
  /// left alone, so a backfill can never overwrite a hand-picked name.
  @visibleForTesting
  static bool hasUnresolvedName(Asset asset) {
    final name = asset.name.trim();
    if (name.isEmpty) return true;
    final isin = asset.isin?.trim() ?? '';
    final ticker = asset.ticker?.trim() ?? '';
    return (isin.isNotEmpty && name.toUpperCase() == isin.toUpperCase()) || (ticker.isNotEmpty && name.toUpperCase() == ticker.toUpperCase());
  }

  /// Give a real name (and ticker/exchange, when missing) to assets still
  /// displaying their raw ISIN.
  ///
  /// Search used to be broken provider-side, so imports created assets with no
  /// resolvable metadata. Once search works again the cid resolves from the
  /// ISIN and prices flow, but the ISIN stayed on screen as the name forever
  /// because nothing ever revisited it. Runs as part of the price sync, which
  /// is already the moment the app reconciles assets with the provider.
  Future<void> _backfillUnresolvedNames(List<Asset> assets) async {
    final pending = [
      for (final asset in assets.where(hasUnresolvedName))
        if (_searchTermOf(asset) case final searchTerm? when searchTerm.isNotEmpty) (asset, searchTerm),
    ];
    if (pending.isEmpty) return;
    _log.info('backfillNames: ${pending.length} assets still named after their raw identifier');

    await _runBatched(pending, _maxConcurrency, (record) async {
      final (asset, searchTerm) = record;
      try {
        final results = await search(searchTerm);
        if (results.isEmpty) {
          _log.info('backfillNames: no listing for $searchTerm, leaving the name as-is');
          return;
        }
        // Prefer the asset's own exchange so a multi-listed instrument keeps
        // its ticker for the venue the user actually holds it on.
        final match =
            results.where((r) => _canonicalExchange(r.exchange) == _canonicalExchange(asset.exchange)).firstOrNull ??
            results.firstWhere((r) => r.description.isNotEmpty, orElse: () => results.first);
        if (match.description.isEmpty) return;

        await (db.update(db.assets)..where((a) => a.id.equals(asset.id))).write(
          AssetsCompanion(
            name: Value(match.description),
            // Only fill blanks here: an existing ticker/exchange came from the
            // broker statement and is more authoritative than a search hit.
            ticker: (asset.ticker?.isEmpty ?? true) && match.symbol.isNotEmpty ? Value(match.symbol) : const Value.absent(),
            exchange: (asset.exchange?.isEmpty ?? true) && match.exchange.isNotEmpty ? Value(match.exchange) : const Value.absent(),
          ),
        );
        _log.info('backfillNames: $searchTerm -> "${match.description}" (${match.exchange})');
      } catch (e) {
        _log.warning('backfillNames: failed for $searchTerm: $e');
      }
    });
  }

  /// Max concurrent HTTP requests to the market data provider to avoid rate-limiting.
  static const _maxConcurrency = 3;

  /// Buffer subtracted from firstBuy on initial sync. Covers a long weekend
  /// or holiday cluster so a single non-trading day around the buy date
  /// doesn't yield an empty fetch window.
  static const _initialSyncBuffer = Duration(days: 14);

  /// Default fetch start when no prior price has been stored. Subtracts
  /// [_initialSyncBuffer] from the asset's first buy so a holiday/weekend
  /// around the buy date still captures the prior trading day.
  static DateTime initialSyncDefaultFrom(DateTime? firstBuy) => firstBuy?.subtract(_initialSyncBuffer) ?? DateTime(2020, 1, 1);

  /// Provider data, not an edit: the writes (prices, provider caches, the
  /// names of assets still showing their raw identifier) are automatic.
  ///
  /// [forceToday] is the user's refresh: it also asks the provider again
  /// whatever failed before (a refused plain request, a failed Cloudflare
  /// solve), at once.
  @override
  Future<void> syncPrices({bool forceToday = false}) {
    if (forceToday) {
      _directBlocked = false;
      _solveFailedAt = null;
    }
    return automaticWrites(() => _syncAllPrices(forceToday: forceToday));
  }

  Future<void> _syncAllPrices({required bool forceToday}) async {
    try {
      final assets =
          await (db.select(db.assets)
                ..where((a) => a.isActive.equals(true))
                ..where((a) => a.ticker.isNotNull() | a.isin.isNotNull()))
              .get();

      _log.info('syncPrices: found ${assets.length} active assets with ticker/ISIN');
      if (assets.isEmpty) return;

      final now = DateTime.now();

      // Step 0: Backfill missing URLs for assets with cached CIDs, and give a
      // real name to assets still showing their raw ISIN.
      await _backfillMissingUrls(assets);
      await _backfillUnresolvedNames(assets);

      // Step 1: Resolve CIDs in parallel (search API doesn't need CF cookies)
      final candidates = <(Asset, String)>[]; // (asset, searchTerm)
      final backfillRanges = <int, DateTime>{}; // assetId → backfill-from date
      for (final asset in assets) {
        final searchTerm = _searchTermOf(asset);
        if (searchTerm == null || searchTerm.isEmpty) continue;

        final lastDate = await getLastSyncDate(asset.id);
        final firstBuy = await getFirstBuyDate(asset.id);
        final firstPrice = await getFirstPriceDate(asset.id);
        final defaultFrom = initialSyncDefaultFrom(firstBuy);

        final needsBackfill = firstBuy != null && firstPrice != null && firstBuy.isBefore(firstPrice);

        // Re-fetch from lastDate (not +1) so that an intraday price stored
        // during trading hours gets corrected with the actual close.
        final from = lastDate ?? defaultFrom;

        final needsForward = forceToday || from.isBefore(now);

        if (!needsForward && !needsBackfill) {
          _log.fine('syncPrices: ${_assetLabel(asset)} - already up to date');
          continue;
        }

        if (needsBackfill) {
          backfillRanges[asset.id] = firstBuy;
          _log.info(
            'syncPrices: ${_assetLabel(asset)} - needs backfill from '
            '${formatYmd(firstBuy)} to '
            '${formatYmd(firstPrice)}',
          );
        }

        candidates.add((asset, searchTerm));
      }

      if (candidates.isEmpty) {
        _log.info('syncPrices: no assets need syncing');
        return;
      }

      // Resolve CIDs with bounded concurrency
      final assetCids = <Asset, int>{};
      await _runBatched(candidates, _maxConcurrency, (record) async {
        final (asset, searchTerm) = record;
        final label = _assetLabel(asset);
        final cid = await _searchCid(searchTerm, asset.exchange ?? 'Milan');
        if (cid != null) {
          assetCids[asset] = cid;
          _log.info('syncPrices: $label - resolved cid=$cid');
        } else {
          _log.warning('syncPrices: $label - could not resolve CID, skipping');
        }
      });

      if (assetCids.isEmpty) {
        _log.info('syncPrices: no assets need syncing');
        return;
      }

      // Step 2: where the provider refuses plain requests, the WebView must be
      // ready (solves CF if needed): there is no fetching without it.
      if (_directBlocked && !await _ensureWebView()) {
        _log.warning('syncPrices: could not solve Cloudflare, aborting');
        return;
      }

      // Step 3: Fetch historical prices in parallel with bounded concurrency
      final entries = assetCids.entries.toList();
      await _runBatched(entries, _maxConcurrency, (entry) async {
        final asset = entry.key;
        final cid = entry.value;
        final label = _assetLabel(asset);

        try {
          // Backfill gap if needed (firstBuy → firstPrice)
          final backfillFrom = backfillRanges[asset.id];
          if (backfillFrom != null) {
            final firstPrice = await getFirstPriceDate(asset.id);
            if (firstPrice != null) {
              _log.info(
                'syncPrices: $label - backfilling from '
                '${formatYmd(backfillFrom)}',
              );
              final gapPrices = await _fetchByCid(cid, backfillFrom, label: label);
              if (gapPrices.isNotEmpty) {
                await db.batch((batch) {
                  for (final p in gapPrices.entries) {
                    final c = MarketPricesCompanion(
                      assetId: Value(asset.id),
                      date: Value(p.key),
                      closePrice: Value(p.value),
                      currency: Value(asset.currency),
                    );
                    batch.insert(db.marketPrices, c, onConflict: DoUpdate((_) => c));
                  }
                });
                _log.info('syncPrices: $label - backfilled ${gapPrices.length} prices');
              }
            }
          }

          // Forward fetch (incremental or forceToday)
          final lastDate = await getLastSyncDate(asset.id);
          final firstBuy = await getFirstBuyDate(asset.id);
          final defaultFrom = initialSyncDefaultFrom(firstBuy);

          // Re-fetch from lastDate (not +1) so that an intraday price stored
          // during trading hours gets corrected with the actual close.
          final from = lastDate ?? defaultFrom;

          if (forceToday || from.isBefore(now)) {
            final prices = await _fetchByCid(cid, from, label: label);
            if (prices.isNotEmpty) {
              await db.batch((batch) {
                for (final p in prices.entries) {
                  final c = MarketPricesCompanion(
                    assetId: Value(asset.id),
                    date: Value(p.key),
                    closePrice: Value(p.value),
                    currency: Value(asset.currency),
                  );
                  batch.insert(db.marketPrices, c, onConflict: DoUpdate((_) => c));
                }
              });
              _log.info('syncPrices: $label - stored ${prices.length} prices');
            }
          }
        } catch (e) {
          _log.warning('syncPrices: $label (cid=$cid) - failed: $e');
        }
      });

      _log.info('syncPrices: done');
    } catch (e, stack) {
      _log.warning('syncPrices: error', e, stack);
    }
  }

  /// Run [action] on each item with at most [maxConcurrent] in-flight at once.
  static Future<void> _runBatched<T>(
    List<T> items,
    int maxConcurrent,
    Future<void> Function(T) action,
  ) async {
    var index = 0;
    Future<void> worker() async {
      while (true) {
        final i = index++;
        if (i >= items.length) return;
        await action(items[i]);
      }
    }

    await Future.wait(
      List.generate(
        maxConcurrent.clamp(1, items.length),
        (_) => worker(),
      ),
    );
  }
}
