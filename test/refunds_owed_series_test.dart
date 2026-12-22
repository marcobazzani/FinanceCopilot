// A refund linked to an expense counts where the expense was spent: owed back
// from the expense's day until it came, in the Saving total. The expense is
// net on its own day, and the refund moves nothing when it comes.
import 'package:drift/drift.dart' hide isNotNull, isNull;
import 'package:drift/native.dart';
import 'package:fl_chart/fl_chart.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:finance_copilot/database/database.dart';
import 'package:finance_copilot/database/providers.dart';
import 'package:finance_copilot/database/tables.dart';
import 'package:finance_copilot/l10n/app_strings.dart';
import 'package:finance_copilot/services/domain/account_service.dart';
import 'package:finance_copilot/services/domain/asset_service.dart';
import 'package:finance_copilot/services/domain/expense_offset_service.dart';
import 'package:finance_copilot/services/domain/expense_offsets.dart' show RefundSource;
import 'package:finance_copilot/services/domain/extraordinary_event_service.dart';
import 'package:finance_copilot/services/market/market_price_service.dart';
import 'package:finance_copilot/services/providers/providers.dart';
import 'package:finance_copilot/ui/screens/dashboard/dashboard_screen.dart' show allSeriesDataProvider, AllSeriesData;
import 'package:finance_copilot/utils/chart_math.dart' as chart_math;

class _OfflineMarketPriceService extends MarketPriceService {
  _OfflineMarketPriceService(super.db);

  @override
  Future<Map<DateTime, double>> fetchHistoricalPrices(String ticker, String currency, DateTime from) async => const {};
}

void main() {
  late AppDatabase db;
  late int account;
  final opened = DateTime(2026, 11, 1), spent = DateTime(2026, 12, 12), paidBack = DateTime(2026, 12, 21);

  ProviderContainer containerAsOf(DateTime? day) => ProviderContainer(
    overrides: [
      databaseProvider.overrideWithValue(db),
      baseCurrencyProvider.overrideWithValue(const AsyncData('EUR')),
      defaultTaxRateProvider.overrideWithValue(const AsyncData(0.26)),
      marketPriceServiceProvider.overrideWithValue(_OfflineMarketPriceService(db)),
      accountsProvider.overrideWithValue(const AsyncData(<Account>[])),
      accountStatsProvider.overrideWithValue(const AsyncData(<int, AccountStats>{})),
      assetsProvider.overrideWithValue(const AsyncData(<Asset>[])),
      assetStatsProvider.overrideWithValue(const AsyncData(<int, AssetStats>{})),
      extraordinaryEventsProvider.overrideWithValue(const AsyncData(<ExtraordinaryEvent>[])),
      nowProvider.overrideWithValue(() => DateTime(2026, 12, 22, 12)),
      waybackDateProvider.overrideWith((ref) => day),
    ],
  );

  Future<AllSeriesData> seriesAsOf(DateTime? day) async {
    final container = containerAsOf(day);
    addTearDown(container.dispose);
    final data = await container.read(allSeriesDataProvider.future);
    return data!;
  }

  double at(AllSeriesData data, List<FlSpot> spots, DateTime day) {
    final x = chart_math.calendarDaysBetween(data.firstDate, day).toDouble();
    var y = 0.0;
    for (final s in spots) {
      if (s.x > x) break;
      y = s.y;
    }
    return y;
  }

  // The account's balance and what is owed back, together: the Saving total.
  double saving(AllSeriesData data, DateTime day) => at(data, data.accounts.single.spots, day) + at(data, data.refundsOwed.single.spots, day);

  var balance = 0.0;
  Future<int> row(DateTime day, double amount, String description) {
    balance += amount;
    return db
        .into(db.transactions)
        .insert(
          TransactionsCompanion.insert(
            accountId: account,
            operationDate: day,
            valueDate: day,
            amount: amount,
            balanceAfter: Value(balance),
            description: Value(description),
          ),
        );
  }

  setUp(() async {
    db = AppDatabase.forTesting(NativeDatabase.memory());
    account = await db.into(db.accounts).insert(AccountsCompanion.insert(name: 'Main'));
    balance = 0;
    await row(opened, 5000, 'Opening');
  });

  tearDown(() async => db.close());

  test(
    'a refund is owed back from the day of its expense until it came: the savings count the expense net that day, then do not move',
    () async {
      final optician = await row(spent, -650, 'OPTICIAN');
      final insurer = await row(paidBack, 552.5, 'INSURER');
      await ExpenseOffsetService(db).link(RefundSource.transaction(insurer), {optician: 552.5});
      final data = await seriesAsOf(null);
      final owed = data.refundsOwed.single;
      expect(owed.key, 'refunds_owed:0');
      expect(owed.name, AppStrings.en.refundsOwedSeries);
      expect(at(data, owed.spots, DateTime(2026, 12, 11)), 0);
      expect(at(data, owed.spots, spent), closeTo(552.5, 1e-9));
      expect(at(data, owed.spots, DateTime(2026, 12, 20)), closeTo(552.5, 1e-9));
      expect(at(data, owed.spots, paidBack), closeTo(0, 1e-9));
      expect(saving(data, spent), closeTo(4902.5, 1e-9), reason: '650 out, 552.50 of it owed back: 97.50 spent');
      expect(saving(data, paidBack), closeTo(4902.5, 1e-9), reason: 'the refund came: nothing moves');
      expect(data.savingSeries.map((s) => s.key), contains('refunds_owed:0'));
    },
  );

  test('a refund that came before its expense is owed the other way until the expense', () async {
    final deposit = await row(spent, 100, 'DEPOSIT BACK');
    final booking = await row(paidBack, -300, 'BOOKING');
    await ExpenseOffsetService(db).link(RefundSource.transaction(deposit), {booking: 100});
    final data = await seriesAsOf(null);
    expect(at(data, data.refundsOwed.single.spots, spent), closeTo(-100, 1e-9));
    expect(saving(data, spent), closeTo(5000, 1e-9), reason: 'the money came for an expense not made yet');
    expect(saving(data, paidBack), closeTo(4800, 1e-9));
  });

  test('as of a day between the expense and its refund, the expense counts net already: the refund is owed, not there yet', () async {
    final optician = await row(spent, -650, 'OPTICIAN');
    final insurer = await row(paidBack, 552.5, 'INSURER');
    await ExpenseOffsetService(db).link(RefundSource.transaction(insurer), {optician: 552.5});
    final data = await seriesAsOf(DateTime(2026, 12, 15));
    expect(data.refundsOwed.single.spots.last.y, closeTo(552.5, 1e-9));
    expect(saving(data, DateTime(2026, 12, 15)), closeTo(4902.5, 1e-9));
  });

  test('as of a day after a refund but before its expense, the refund is owed the other way: no saving yet', () async {
    final deposit = await row(spent, 100, 'DEPOSIT BACK');
    final booking = await row(paidBack, -300, 'BOOKING');
    await ExpenseOffsetService(db).link(RefundSource.transaction(deposit), {booking: 100});
    final data = await seriesAsOf(DateTime(2026, 12, 15));
    expect(data.refundsOwed.single.spots.last.y, closeTo(-100, 1e-9));
    expect(saving(data, DateTime(2026, 12, 15)), closeTo(5000, 1e-9));
  });

  test('without a linked refund there is nothing owed; an expense a credit line finances gives its refund to the credit line', () async {
    final grid = await row(spent, -2626.73, 'GRID CONNECTION');
    final brother = await row(paidBack, 1313.37, 'PAYMENT FROM BROTHER');
    expect((await seriesAsOf(null)).refundsOwed, isEmpty);

    final events = ExtraordinaryEventService(db);
    final creditLine = await events.create(
      name: 'Credit line',
      direction: EventDirection.inflow,
      treatment: EventTreatment.instant,
      totalAmount: 200000,
      currency: 'EUR',
      eventDate: DateTime(2026, 7, 8),
      isEphemeral: true,
    );
    await events.addManualEntry(eventId: creditLine, date: spent, amount: 2626.73, description: 'GRID CONNECTION');
    await ExpenseOffsetService(db).link(RefundSource.transaction(brother), {grid: 1313.37});
    expect((await seriesAsOf(null)).refundsOwed, isEmpty);
  });

  test('in another currency, what is owed is valued in base at each of its days, as its account is', () async {
    final dollars = await db.into(db.accounts).insert(AccountsCompanion.insert(name: 'Dollars', currency: const Value('USD')));
    for (final (day, rate) in [(opened, 0.9), (paidBack, 0.8)]) {
      await db.into(db.exchangeRates).insert(ExchangeRatesCompanion.insert(fromCurrency: 'USD', toCurrency: 'EUR', date: day, rate: rate));
    }
    Future<int> usd(DateTime day, double amount, double after, String description) => db
        .into(db.transactions)
        .insert(
          TransactionsCompanion.insert(
            accountId: dollars,
            operationDate: day,
            valueDate: day,
            amount: amount,
            balanceAfter: Value(after),
            description: Value(description),
            currency: const Value('USD'),
          ),
        );
    await usd(opened, 1000, 1000, 'OPENING');
    final clinic = await usd(spent, -400, 600, 'CLINIC');
    final insurer = await usd(paidBack, 300, 900, 'INSURER');
    await ExpenseOffsetService(db).link(RefundSource.transaction(insurer), {clinic: 300});
    final data = await seriesAsOf(null);
    expect(at(data, data.refundsOwed.single.spots, spent), closeTo(270, 1e-9), reason: '300 USD at 0.9');
    expect(at(data, data.refundsOwed.single.spots, paidBack), closeTo(0, 1e-9));
  });
}
