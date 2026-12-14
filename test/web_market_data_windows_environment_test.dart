// On Windows the headless WebView runs in a WebView2 environment whose user
// data lives in the app's local data folder, and its cookies are read in that
// same environment; elsewhere nothing changes.
//
// Pinned bug: WebView2 kept its user data next to the executable. Where that
// folder is not writable (the app unpacked under Program Files) creating the
// browser fails with access denied, and no page ever loaded: every solve
// waited out its 30 s and the app never reached the provider.
import 'package:drift/native.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:flutter_inappwebview/flutter_inappwebview.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:path/path.dart' as p;

import 'package:finance_copilot/database/database.dart';
import 'package:finance_copilot/services/market/web_market_data_service.dart';

class _Environment extends PlatformWebViewEnvironment {
  _Environment(super.params, this.platform) : super.implementation();

  final _Platform platform;

  @override
  Future<PlatformWebViewEnvironment> create({WebViewEnvironmentSettings? settings}) async {
    if (platform.failEnvironment) throw StateError('WebView2 runtime missing');
    final environment = _Environment(PlatformWebViewEnvironmentCreationParams(settings: settings), platform);
    platform.environments.add(environment);
    return environment;
  }
}

class _Cookies extends PlatformCookieManager {
  _Cookies(super.params) : super.implementation();
}

/// Headless WebViews whose page never finishes loading: a solve stays in
/// flight until the service is disposed.
class _HeadlessWebView extends PlatformHeadlessInAppWebView {
  _HeadlessWebView(super.params) : super.implementation();

  @override
  Future<void> run() async {}

  @override
  Future<void> dispose() async {}
}

class _Platform extends InAppWebViewPlatform {
  bool failEnvironment = false;
  final environments = <_Environment>[];
  final webViews = <PlatformHeadlessInAppWebViewCreationParams>[];
  final cookieManagers = <PlatformCookieManagerCreationParams>[];

  @override
  PlatformWebViewEnvironment createPlatformWebViewEnvironmentStatic() => _Environment(const PlatformWebViewEnvironmentCreationParams(), this);

  @override
  PlatformHeadlessInAppWebView createPlatformHeadlessInAppWebView(PlatformHeadlessInAppWebViewCreationParams params) {
    webViews.add(params);
    return _HeadlessWebView(params);
  }

  @override
  PlatformCookieManager createPlatformCookieManager(PlatformCookieManagerCreationParams params) {
    cookieManagers.add(params);
    return _Cookies(params);
  }
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  const cacheDir = '/local/app/data';
  late AppDatabase db;
  late _Platform platform;

  setUp(() {
    db = AppDatabase.forTesting(NativeDatabase.memory());
    platform = _Platform();
    InAppWebViewPlatform.instance = platform;
    WebMarketDataService.resetWebViewEnvironmentForTest();
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger.setMockMethodCallHandler(
      const MethodChannel('plugins.flutter.io/path_provider'),
      (call) async => call.method == 'getApplicationCacheDirectory' ? cacheDir : null,
    );
  });

  tearDown(() async {
    debugDefaultTargetPlatformOverride = null;
    WebMarketDataService.resetWebViewEnvironmentForTest();
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger.setMockMethodCallHandler(
      const MethodChannel('plugins.flutter.io/path_provider'),
      null,
    );
    await db.close();
  });

  /// Starts a solve on a new service, lets it create its WebView, then
  /// releases it. The WebView's creation parameters.
  Future<PlatformHeadlessInAppWebViewCreationParams> solveOnce() async {
    final svc = WebMarketDataService(db);
    final solving = svc.ensureWebViewForTest();
    await pumpEventQueue();
    svc.dispose();
    expect(await solving, isFalse);
    return platform.webViews.last;
  }

  test('on Windows: the WebView runs in an environment with its data in the local app data folder', () async {
    debugDefaultTargetPlatformOverride = TargetPlatform.windows;

    final webView = await solveOnce();

    final environment = platform.environments.single;
    expect(environment.settings?.userDataFolder, p.join(cacheDir, 'WebView2'));
    expect(webView.webViewEnvironment, same(environment));
    expect(platform.cookieManagers.map((m) => m.webViewEnvironment), contains(same(environment)), reason: 'its cookies read in it');
  });

  test('on Windows: one environment for every instance', () async {
    debugDefaultTargetPlatformOverride = TargetPlatform.windows;

    final first = await solveOnce();
    final second = await solveOnce();

    expect(platform.environments, hasLength(1));
    expect(second.webViewEnvironment, same(first.webViewEnvironment));
  });

  test('on Windows, an environment that cannot be created: the default one, as before', () async {
    debugDefaultTargetPlatformOverride = TargetPlatform.windows;
    platform.failEnvironment = true;

    final webView = await solveOnce();

    expect(webView.webViewEnvironment, isNull);
  });

  for (final other in [TargetPlatform.macOS, TargetPlatform.android]) {
    test('on ${other.name}: no environment, the WebView as before', () async {
      debugDefaultTargetPlatformOverride = other;

      final webView = await solveOnce();

      expect(webView.webViewEnvironment, isNull);
      expect(platform.environments, isEmpty);
    });
  }
}
