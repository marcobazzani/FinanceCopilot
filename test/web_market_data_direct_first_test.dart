// The market data service asks the provider with a plain HTTP request first,
// and starts the headless WebView only once such a request is refused.
//
// Pinned bugs:
//  * Every session started a headless WebView before its first request, and
//    on Windows sent every request through its page afterwards: the plain
//    client presented itself as Chromium (the WebView's identity there, plus
//    Chromium `sec-ch-ua` hints) without Chromium's TLS handshake, which the
//    provider refuses. Starting WebView2 cost seconds at every launch.
//  * A failed Cloudflare solve was started over by the next request, each
//    waiting up to 30 s: a sync of twelve exchange rates waited twelve times.
//  * `fetchHtml` asked with `evaluateJavascript`, which on Windows hands back
//    the page's pending promise as nothing: no page ever came back there.
import 'dart:convert';
import 'dart:io';

import 'package:dio/dio.dart';
import 'package:drift/drift.dart' hide isNotNull, isNull;
import 'package:drift/native.dart';
import 'package:flutter_inappwebview/flutter_inappwebview.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:finance_copilot/database/database.dart';
import 'package:finance_copilot/database/tables.dart';
import 'package:finance_copilot/services/market/web_market_data_service.dart';

Map<String, dynamic> _swdaSearch() => jsonDecode(File('test/fixtures/instrument_search_swda.json').readAsStringSync()) as Map<String, dynamic>;

/// A client that records every request and answers it with [answer]: a JSON
/// body, or null for a refusal (403).
Dio _client(List<RequestOptions> requests, Object? Function(RequestOptions options) answer) => Dio()
  ..interceptors.add(
    InterceptorsWrapper(
      onRequest: (options, handler) {
        requests.add(options);
        final body = answer(options);
        if (body == null) {
          handler.reject(
            DioException.badResponse(
              statusCode: 403,
              requestOptions: options,
              response: Response(requestOptions: options, statusCode: 403),
            ),
          );
        } else {
          handler.resolve(Response(requestOptions: options, statusCode: 200, data: body));
        }
      },
    ),
  );

/// A solved WebView page: its scripts answer with [script] and [evaluate].
class _Page implements InAppWebViewController {
  _Page({this.script, this.evaluate});

  final Object? Function()? script;
  final Object? Function()? evaluate;
  int scripts = 0;
  int evaluations = 0;

  @override
  Future<CallAsyncJavaScriptResult?> callAsyncJavaScript({
    required String functionBody,
    Map<String, dynamic> arguments = const <String, dynamic>{},
    ContentWorld? contentWorld,
  }) async {
    scripts++;
    final value = script?.call();
    return value == null ? null : CallAsyncJavaScriptResult(value: value);
  }

  @override
  Future<dynamic> evaluateJavascript({required String source, ContentWorld? contentWorld}) async {
    evaluations++;
    return evaluate?.call();
  }

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

bool _isHistory(RequestOptions options) => options.uri.path.contains('/financialdata/historical/');

void main() {
  late AppDatabase db;

  setUp(() => db = AppDatabase.forTesting(NativeDatabase.memory()));
  tearDown(() => db.close());

  Future<int> holding() async {
    final broker = await db.into(db.intermediaries).insert(IntermediariesCompanion.insert(name: 'Broker'));
    final id = await db
        .into(db.assets)
        .insert(
          AssetsCompanion.insert(
            name: 'World',
            assetType: AssetType.stockEtf,
            valuationMethod: ValuationMethod.marketPrice,
            isin: const Value('IE00B4L5Y983'),
            ticker: const Value('SWDA'),
            exchange: const Value('Milan'),
            intermediaryId: broker,
          ),
        );
    // Its listing already resolved: the sync asks for nothing but its prices.
    for (final (key, value) in [('PROVIDER_CID_IE00B4L5Y983_Milan', '46925'), ('PROVIDER_URL_IE00B4L5Y983_Milan', '/etfs/world')]) {
      await db.into(db.appConfigs).insert(AppConfigsCompanion.insert(key: key, value: value));
    }
    return id;
  }

  group('a plain request the provider answers', () {
    test('needs no WebView, and is asked as a WebKit page without cookies would ask it', () async {
      final requests = <RequestOptions>[];
      var solves = 0;
      final svc = WebMarketDataService(
        db,
        dio: _client(requests, (_) => _swdaSearch()),
        solveHeadless: () async {
          solves++;
          return true;
        },
      );
      addTearDown(svc.dispose);

      expect(await svc.search('SWDA'), isNotEmpty);

      expect(solves, 0, reason: 'no headless browser for a request the provider answers');
      final headers = requests.single.headers;
      expect(headers['User-Agent'], kProviderClientUserAgent);
      expect(headers['Domain-Id'], 'www');
      expect(headers.containsKey('Cookie'), isFalse);
      expect(
        [for (final key in headers.keys) key.toLowerCase()].where((key) => key.startsWith('sec-ch-ua')),
        isEmpty,
        reason: 'they claim Chromium',
      );
    });

    test('a price sync stores the prices without starting the WebView', () async {
      final id = await holding();
      final requests = <RequestOptions>[];
      var solves = 0;
      final svc = WebMarketDataService(
        db,
        dio: _client(
          requests,
          (_) => {
            'data': [
              {'rowDateTimestamp': '2026-03-02T00:00:00Z', 'last_closeRaw': 101.5},
            ],
          },
        ),
        solveHeadless: () async {
          solves++;
          return true;
        },
      );
      addTearDown(svc.dispose);

      await svc.syncPrices();

      expect(solves, 0);
      expect(requests.where(_isHistory), isNotEmpty);
      final prices = await (db.select(db.marketPrices)..where((p) => p.assetId.equals(id))).get();
      expect(prices.map((p) => (p.date, p.closePrice)), [(DateTime(2026, 3, 2), 101.5)]);
    });
  });

  test('a refused plain request: the rest of the session goes through the WebView', () async {
    final requests = <RequestOptions>[];
    final page = _Page(script: _swdaSearch);
    final svc = WebMarketDataService(db, dio: _client(requests, (_) => null));
    addTearDown(svc.dispose);
    svc.webViewControllerForTest = page;

    expect(await svc.search('SWDA'), isNotEmpty, reason: "the page's answer");
    expect(requests, hasLength(2), reason: 'the plain request, then the one with the WebView cookies');
    expect(requests.first.headers['User-Agent'], kProviderClientUserAgent);

    expect(await svc.search('SWDA'), isNotEmpty);
    expect(requests, hasLength(2), reason: 'no more plain requests this session');
    expect(page.scripts, 2);
  });

  // Pinned bug: macOS hands the page's answer back as the native dictionary —
  // a Map<Object?, Object?>, its rows too, every number a double — and it was
  // dropped as no answer, then every hit as having no id: through the
  // WebView, no search hit ever came back there.
  test("the page's answer as macOS hands it back: a native dictionary of doubles", () async {
    Object? native(Object? json) => switch (json) {
      final Map<String, dynamic> map => <Object?, Object?>{for (final e in map.entries) e.key: native(e.value)},
      final List<dynamic> list => <Object?>[for (final e in list) native(e)],
      final int number => number.toDouble(),
      _ => json,
    };
    final svc = WebMarketDataService(db, dio: _client([], (_) => null));
    addTearDown(svc.dispose);
    svc.webViewControllerForTest = _Page(script: () => native(_swdaSearch()));

    final hits = await svc.search('SWDA');

    expect(hits, isNotEmpty);
    expect(hits.map((h) => (h.symbol, h.cid)), contains(('SWDA', 46925)));
  });

  test("a price history read in the WebView's page, as macOS hands it back", () async {
    final svc = WebMarketDataService(db, dio: _client([], (_) => null));
    addTearDown(svc.dispose);
    svc.webViewControllerForTest = _Page(
      script: () => <Object?, Object?>{
        'data': <Object?>[
          <Object?, Object?>{'rowDateTimestamp': '2026-03-02T00:00:00Z', 'last_closeRaw': 101.5},
        ],
      },
    );

    final prices = await svc.fetchHistoricalPricesForListing(
      const ProviderSearchResult(cid: 46925, description: 'World', symbol: 'SWDA', exchange: 'Milan', flag: '', type: 'etf'),
      DateTime(2026, 3, 1),
    );

    expect(prices, {DateTime(2026, 3, 2): 101.5});
  });

  test('a failed Cloudflare solve is not started over for a while; a refresh asks again at once', () async {
    final requests = <RequestOptions>[];
    var solves = 0;
    final svc = WebMarketDataService(
      db,
      dio: _client(requests, (_) => null),
      solveHeadless: () async {
        solves++;
        return false;
      },
    );
    addTearDown(svc.dispose);

    expect(await svc.search('A'), isEmpty);
    expect(await svc.search('B'), isEmpty);
    expect(solves, 1, reason: 'the second request is told no at once');
    expect(requests, hasLength(1));

    await svc.syncPrices(forceToday: true); // the refresh: nothing to sync here

    expect(await svc.search('C'), isEmpty);
    expect(requests, hasLength(2), reason: 'asked plainly again');
    expect(solves, 2, reason: 'and solved again');
  });

  test('a price sync where plain requests are refused and no solve succeeds stops before asking for prices', () async {
    await holding();
    final requests = <RequestOptions>[];
    final svc = WebMarketDataService(db, dio: _client(requests, (_) => null), solveHeadless: () async => false);
    addTearDown(svc.dispose);
    await svc.search('SWDA'); // refused, and the solve failed

    await svc.syncPrices();

    expect(requests.where(_isHistory), isEmpty);
  });

  test('an instrument page is asked as a WebKit page', () async {
    final requests = <RequestOptions>[];
    final svc = WebMarketDataService(db, dio: _client(requests, (_) => '<html></html>'));
    addTearDown(svc.dispose);

    await svc.resolveSearchResultDetails(
      const ProviderSearchResult(cid: 1, description: '', symbol: '', exchange: '', flag: '', type: '', url: '/rates-bonds/be0000351602'),
    );

    expect(requests.single.headers['User-Agent'], kProviderClientUserAgent);
  });

  group('fetchHtml', () {
    Future<(String?, _Page)> fetch(_Page page) async {
      final svc = WebMarketDataService(db);
      addTearDown(svc.dispose);
      svc.webViewControllerForTest = page;
      return (await svc.fetchHtml('$kProviderBase/funds/world'), page);
    }

    test('the page the awaited script returns, without a second script', () async {
      final (html, page) = await fetch(_Page(script: () => '<html>a</html>', evaluate: () => '<html>b</html>'));
      expect(html, '<html>a</html>');
      expect(page.evaluations, 0);
    });

    test('no page from the awaited script: the evaluated one', () async {
      final (html, _) = await fetch(_Page(evaluate: () => '<html>b</html>'));
      expect(html, '<html>b</html>');
    });

    test('the awaited script failing: the evaluated one', () async {
      final (html, _) = await fetch(_Page(script: () => throw StateError('unsupported'), evaluate: () => '<html>b</html>'));
      expect(html, '<html>b</html>');
    });

    test('neither: no page', () async {
      final (html, _) = await fetch(_Page(evaluate: () => ''));
      expect(html, isNull);
    });
  });
}
