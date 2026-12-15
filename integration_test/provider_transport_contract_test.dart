// Live contract test of how the app reaches the market data provider.
//
// The app asks with a plain HTTP request first and starts the headless
// WebView only once such a request is refused. Both ways must bring the data
// back, on every platform:
//  * plain requests, which carry a WebKit identity: the provider refuses a
//    client claiming Chromium over Dart's TLS handshake. While it answers them,
//    no WebView is started at all.
//  * the WebView's page, the way left when plain requests are refused (always,
//    before this transport existed, on Windows): the Cloudflare check is passed
//    in the WebView and every request runs in its page.
//
// It hits the real provider, like the search contract test: it fails when the
// provider stops answering one of the two ways.

@Tags(['live'])
library;

import 'dart:async';

import 'package:dio/dio.dart';
import 'package:drift/drift.dart' hide isNotNull;
import 'package:drift/native.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:integration_test/integration_test.dart';
import 'package:logging/logging.dart';

import 'package:finance_copilot/database/database.dart';
import 'package:finance_copilot/database/tables.dart';
import 'package:finance_copilot/services/market/exchange_rate_service.dart';
import 'package:finance_copilot/services/market/web_market_data_service.dart';

/// A plain client the provider refuses (403) without the WebView's cookies,
/// as it refuses a challenged client: once the check is passed in the WebView,
/// its cookies let a request through (unless [refuseAll], as where the plain
/// client can never pass: then every request runs in the WebView's page).
Dio _challengedClient(List<Uri> refused, {bool refuseAll = false}) => Dio()
  ..interceptors.add(
    InterceptorsWrapper(
      onRequest: (options, handler) {
        if (!refuseAll && options.headers.containsKey('Cookie')) return handler.next(options);
        refused.add(options.uri);
        handler.reject(
          DioException.badResponse(
            statusCode: 403,
            requestOptions: options,
            response: Response(requestOptions: options, statusCode: 403),
          ),
        );
      },
    ),
  );

void main() {
  IntegrationTestWidgetsFlutterBinding.ensureInitialized();

  late AppDatabase db;

  /// What the market data service logged during the test: a failure shows
  /// why a request came back empty (a refusal, a script error in the page).
  late List<String> transportLog;
  late StreamSubscription<LogRecord> logging;
  late Level previousLevel;

  setUp(() {
    transportLog = [];
    previousLevel = Logger.root.level;
    Logger.root.level = Level.ALL;
    logging = Logger.root.onRecord
        .where((r) => r.loggerName == 'WebMarketDataService')
        .listen((r) => transportLog.add('${r.level.name} ${r.message}${r.error == null ? '' : ' ${r.error}'}'));
  });

  tearDown(() async {
    await logging.cancel();
    Logger.root.level = previousLevel;
  });

  setUp(() async {
    db = AppDatabase.forTesting(NativeDatabase.memory());
    final broker = await db.into(db.intermediaries).insert(IntermediariesCompanion.insert(name: 'Broker'));
    final world = await db
        .into(db.assets)
        .insert(
          AssetsCompanion.insert(
            name: 'iShares Core MSCI World',
            assetType: AssetType.stockEtf,
            valuationMethod: ValuationMethod.marketPrice,
            isin: const Value('IE00B4L5Y983'),
            ticker: const Value('SWDA'),
            exchange: const Value('Milan'),
            intermediaryId: broker,
          ),
        );
    final bought = DateTime.now().subtract(const Duration(days: 30));
    await db
        .into(db.assetEvents)
        .insert(
          AssetEventsCompanion.insert(
            assetId: world,
            date: bought,
            valueDate: bought,
            type: EventType.buy,
            amount: 1000,
            quantity: const Value(10),
            price: const Value(100),
          ),
        );
  });
  tearDown(() => db.close());

  /// What came back: the instrument search hits, the stored prices of the
  /// holding, and today's euro-dollar rate.
  Future<(int, int, double?)> askEverything(WebMarketDataService provider, {required bool refresh}) async {
    final hits = await provider.search('IE00B4L5Y983');
    await provider.syncPrices(forceToday: refresh);
    await ExchangeRateService(db, providerService: provider).syncRates(force: true);
    final prices = await db.select(db.marketPrices).get();
    final now = DateTime.now();
    final today = DateTime(now.year, now.month, now.day);
    final euroDollar = await (db.select(
      db.exchangeRates,
    )..where((r) => r.fromCurrency.equals('EUR') & r.toCurrency.equals('USD') & r.date.equals(today))).getSingleOrNull();
    return (hits.length, prices.length, euroDollar?.rate);
  }

  testWidgets('plain requests: search, prices and exchange rates come back without starting the WebView', (tester) async {
    var solves = 0;
    late (int, int, double?) got;
    await tester.runAsync(() async {
      final provider = WebMarketDataService(
        db,
        // A WebView would have to be started only if a plain request were
        // refused; none may be.
        solveHeadless: () async {
          solves++;
          return false;
        },
      );
      try {
        got = await askEverything(provider, refresh: true);
      } finally {
        provider.dispose();
      }
    });
    final (hits, prices, euroDollar) = got;

    expect(
      solves,
      0,
      reason: 'the provider refused a plain request: every session now starts the WebView (seconds on Windows)\n${transportLog.join('\n')}',
    );
    final log = transportLog.join('\n');
    expect(hits, greaterThan(0), reason: 'instrument search\n$log');
    expect(prices, greaterThan(5), reason: 'the price history of the holding\n$log');
    expect(euroDollar, inInclusiveRange(0.5, 2.0), reason: "today's EUR/USD\n$log");
  });

  for (final (way, refuseAll) in [
    ('with the WebView cookies on the plain client, as on macOS', false),
    ("entirely in the WebView's page, as on Windows", true),
  ]) {
    testWidgets('plain requests refused: the check is passed in the WebView and the data come back $way', (tester) async {
      final refused = <Uri>[];
      late (int, int, double?) got;
      await tester.runAsync(() async {
        final provider = WebMarketDataService(db, dio: _challengedClient(refused, refuseAll: refuseAll));
        try {
          // No refresh: a refresh asks plainly again first.
          got = await askEverything(provider, refresh: false);
        } finally {
          provider.dispose();
        }
      });
      final (hits, prices, euroDollar) = got;

      expect(refused, isNotEmpty, reason: 'a plain request was tried, and refused');
      final log = transportLog.join('\n');
      expect(hits, greaterThan(0), reason: 'instrument search\n$log');
      expect(prices, greaterThan(5), reason: 'the price history of the holding\n$log');
      expect(euroDollar, inInclusiveRange(0.5, 2.0), reason: "today's EUR/USD\n$log");
    });
  }
}
