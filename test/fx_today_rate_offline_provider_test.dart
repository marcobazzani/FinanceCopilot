// Today's exchange rate on screen is the stored one: the asset values, the
// account balances and the daily changes never wait on the market data
// provider for it, and the rate sync of each run of the app stores it afresh.
//
// Pinned bug (issue 103, Windows): every position in another currency asked
// the provider for today's rate while the Health tab waited on it. Reached
// through the headless WebView the lookup cost seconds; where the provider
// could not be reached each one timed out, pair and inverse, before falling
// back to the stored rate, and the tab showed its spinner for minutes.
import 'dart:async';

import 'package:drift/drift.dart' hide isNotNull, isNull;
import 'package:drift/native.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:finance_copilot/database/database.dart';
import 'package:finance_copilot/database/providers.dart';
import 'package:finance_copilot/database/tables.dart';
import 'package:finance_copilot/services/domain/asset_service.dart';
import 'package:finance_copilot/services/market/exchange_rate_service.dart';
import 'package:finance_copilot/services/market/web_market_data_service.dart';
import 'package:finance_copilot/services/providers/providers.dart';

void main() {
  final now = DateTime.now();
  final today = DateTime(now.year, now.month, now.day);
  const wait = Duration(seconds: 5);

  late AppDatabase db;
  late int asked;

  setUp(() {
    db = AppDatabase.forTesting(NativeDatabase.memory());
    asked = 0;
  });
  tearDown(() => db.close());

  /// A provider that never answers, counting what it is asked.
  WebMarketDataService unreachable() => WebMarketDataService(
    db,
    jsFetchOverride: (url, domainId) {
      asked++;
      return Completer<Map<String, dynamic>?>().future;
    },
  );

  /// Today's dollar, both directions: [usdInEur] euros.
  Future<void> storedDollar(double usdInEur) async {
    for (final (from, to, rate) in [('USD', 'EUR', usdInEur), ('EUR', 'USD', 1 / usdInEur)]) {
      await db
          .into(db.exchangeRates)
          .insertOnConflictUpdate(ExchangeRatesCompanion.insert(fromCurrency: from, toCurrency: to, date: today, rate: rate));
    }
  }

  group('today\'s rate is the stored one', () {
    test('the provider is never asked for it', () async {
      await storedDollar(0.9);
      final rates = ExchangeRateService(db, providerService: unreachable());

      expect(await rates.getLiveRate('USD', 'EUR').timeout(wait), closeTo(0.9, 1e-12));
      expect(await rates.convertLive(100, 'USD', 'EUR').timeout(wait), closeTo(90, 1e-9));
      expect(asked, 0);
    });

    test('with a provider that never answers: the asset values, the account balances and the daily changes', () async {
      final broker = await db.into(db.intermediaries).insert(IntermediariesCompanion.insert(name: 'Broker'));
      final stock = await db
          .into(db.assets)
          .insert(
            AssetsCompanion.insert(
              name: 'US Stock',
              assetType: AssetType.stockEtf,
              valuationMethod: ValuationMethod.marketPrice,
              intermediaryId: broker,
              currency: const Value('USD'),
            ),
          );
      final bought = today.subtract(const Duration(days: 30));
      await db
          .into(db.assetEvents)
          .insert(
            AssetEventsCompanion.insert(
              assetId: stock,
              date: bought,
              valueDate: bought,
              type: EventType.buy,
              amount: 1000,
              quantity: const Value(10),
              price: const Value(100),
              currency: const Value('USD'),
              exchangeRate: const Value(1.1),
            ),
          );
      await db.into(db.marketPrices).insert(MarketPricesCompanion.insert(assetId: stock, date: today, closePrice: 120, currency: 'USD'));
      final account = await db.into(db.accounts).insert(AccountsCompanion.insert(name: 'Dollars', currency: const Value('USD')));
      await db
          .into(db.transactions)
          .insert(
            TransactionsCompanion.insert(
              accountId: account,
              operationDate: bought,
              valueDate: bought,
              amount: 500,
              balanceAfter: const Value(500),
            ),
          );
      await storedDollar(0.9);

      final container = ProviderContainer(
        overrides: [
          databaseProvider.overrideWithValue(db),
          baseCurrencyProvider.overrideWithValue(const AsyncData('EUR')),
          marketPriceServiceProvider.overrideWithValue(unreachable()),
          assetsProvider.overrideWithValue(AsyncData(await AssetService(db).getAll())),
          assetStatsProvider.overrideWithValue(AsyncData(await AssetService(db).getStatsForAll())),
        ],
      );
      addTearDown(container.dispose);
      // Listened to, as on screen: an unlistened provider pauses its streams.
      container.listen(assetMarketValuesProvider, (_, _) {});
      container.listen(convertedAccountStatsProvider, (_, _) {});
      container.listen(assetDailyChangesProvider(DateTime(2000)), (_, _) {});

      final values = await container.read(assetMarketValuesProvider.future).timeout(wait);
      expect(values[stock], closeTo(10 * 120 * 0.9, 1e-9));
      final balances = await container.read(convertedAccountStatsProvider.future).timeout(wait);
      expect(balances[account], closeTo(500 * 0.9, 1e-9));
      final changes = await container.read(assetDailyChangesProvider(DateTime(2000)).future).timeout(wait);
      expect(changes.single.todayFxRate, closeTo(0.9, 1e-12));
      expect(asked, 0);
    });
  });

  group('the rate sync', () {
    /// A provider quoting every currency at [close] per euro; every pair's
    /// listing is known, so each rate is one price-history request.
    Future<ExchangeRateService> quotingAt(double close) async {
      for (final currency in ExchangeRateService.targetCurrencies) {
        await db.into(db.appConfigs).insertOnConflictUpdate(AppConfigsCompanion.insert(key: 'PROVIDER_FX_CID_EUR/$currency', value: '1'));
      }
      final provider = WebMarketDataService(
        db,
        jsFetchOverride: (url, domainId) async {
          asked++;
          return {
            'data': [
              {'last_closeRaw': close},
            ],
          };
        },
      );
      addTearDown(provider.dispose);
      return ExchangeRateService(db, providerService: provider);
    }

    Future<double?> storedEuroDollar() async => (await (db.select(
      db.exchangeRates,
    )..where((r) => r.fromCurrency.equals('EUR') & r.toCurrency.equals('USD') & r.date.equals(today))).getSingleOrNull())?.rate;

    test('the first of a run asks, though an earlier run stored today\'s rates; a later one skips the stored day', () async {
      await storedDollar(1 / 1.05); // an earlier run's EUR/USD 1.05
      final rates = await quotingAt(1.1);

      await rates.syncRates();
      expect(asked, ExchangeRateService.targetCurrencies.length);
      expect(await storedEuroDollar(), 1.1, reason: 'today\'s rate as of this run');

      await storedDollar(1 / 2.0); // nobody stores this; a second sync must leave it
      await rates.syncRates();
      expect(await storedEuroDollar(), 2.0, reason: 'the stored day is skipped');

      await rates.syncRates(force: true);
      expect(await storedEuroDollar(), 1.1, reason: 'a refresh stores it again');
    });
  });
}
