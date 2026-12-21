// What came back for an expense a credit line financed lands in an account:
// the credit line's series gives it back the day it came, so the Saving total
// moves no more than the expense moved it — not at all.
import 'package:drift/drift.dart' hide isNotNull, isNull;
import 'package:drift/native.dart';
import 'package:fl_chart/fl_chart.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:finance_copilot/database/database.dart';
import 'package:finance_copilot/database/providers.dart';
import 'package:finance_copilot/database/tables.dart';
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
  final opened = DateTime(2026, 12, 1), drawn = DateTime(2026, 12, 11), paidBack = DateTime(2026, 12, 14);
  late int creditLine;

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
      nowProvider.overrideWithValue(() => DateTime(2026, 12, 21, 12)),
      waybackDateProvider.overrideWith((ref) => day),
    ],
  );

  double at(AllSeriesData data, List<FlSpot> spots, DateTime day) {
    final x = chart_math.calendarDaysBetween(data.firstDate, day).toDouble();
    var y = 0.0;
    for (final s in spots) {
      if (s.x > x) break;
      y = s.y;
    }
    return y;
  }

  setUp(() async {
    db = AppDatabase.forTesting(NativeDatabase.memory());
    final account = await db.into(db.accounts).insert(AccountsCompanion.insert(name: 'Main'));
    Future<int> row(DateTime day, double amount, double balance, String description) => db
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
    await row(opened, 5000, 5000, 'Opening');
    final grid = await row(drawn, -2626.73, 2373.27, 'GRID CONNECTION');
    final brother = await row(paidBack, 1313.37, 3686.64, 'PAYMENT FROM BROTHER');
    final events = ExtraordinaryEventService(db);
    creditLine = await events.create(
      name: 'Credit line',
      direction: EventDirection.inflow,
      treatment: EventTreatment.instant,
      totalAmount: 200000,
      currency: 'EUR',
      eventDate: DateTime(2026, 7, 8),
      isEphemeral: true,
    );
    await events.addManualEntry(eventId: creditLine, date: drawn, amount: 2626.73, description: 'GRID CONNECTION');
    await ExpenseOffsetService(db).link(RefundSource.transaction(brother), {grid: 1313.37});
  });

  tearDown(() async => db.close());

  test("the credit line gives back what came back for its drawdown, the day it came: the savings do not move", () async {
    final container = containerAsOf(null);
    addTearDown(container.dispose);
    final data = (await container.read(allSeriesDataProvider.future))!;
    final drawdowns = data.ephemeralInflows.singleWhere((s) => s.key == 'ephemeral_inflow_events:$creditLine').spots;
    final account = data.accounts.single.spots;
    expect(at(data, drawdowns, drawn), closeTo(2626.73, 0.001));
    expect(at(data, drawdowns, paidBack), closeTo(1313.36, 0.001), reason: 'what the drawdown cost net of the refund');
    for (final day in [opened, drawn, paidBack, DateTime(2026, 12, 21)]) {
      expect(at(data, account, day) + at(data, drawdowns, day), closeTo(5000, 0.001), reason: '$day');
    }
  });

  test('as of a day before the refund came, the drawdown counts in full', () async {
    final container = containerAsOf(DateTime(2026, 12, 12));
    addTearDown(container.dispose);
    final data = (await container.read(allSeriesDataProvider.future))!;
    final drawdowns = data.ephemeralInflows.singleWhere((s) => s.key == 'ephemeral_inflow_events:$creditLine').spots;
    expect(drawdowns.last.y, closeTo(2626.73, 0.001));
    expect(drawdowns.map((s) => s.y).toSet(), {closeTo(2626.73, 0.001)}, reason: 'no refund yet, not even past the day');
  });
}
