// A refund linked to an expense counts where the expense was spent, in every
// Cash Flow figure: the savings count it as owed back from the expense's day,
// so Expenses (income − savings) count the expense net on that day. The
// running total of the month the refund came in never drops for it, and a
// refund of last month's expense lowers last month, never the month it came.
import 'package:drift/drift.dart' hide Column, isNotNull, isNull;
import 'package:fl_chart/fl_chart.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:intl/date_symbol_data_local.dart';

import 'package:finance_copilot/database/database.dart';
import 'package:finance_copilot/database/tables.dart';
import 'package:finance_copilot/l10n/app_strings.dart';
import 'package:finance_copilot/services/domain/expense_offset_service.dart';
import 'package:finance_copilot/services/domain/expense_offsets.dart';
import 'package:finance_copilot/utils/formatters.dart' as fmt;

import 'dashboard_harness.dart';

void main() {
  final h = DashboardHarness();
  final money = fmt.currencyFormat('en_US', '€');

  setUpAll(() async => initializeDateFormatting());
  setUp(h.open);
  tearDown(h.close);

  late int health;

  // Today is 10 March 2026. The harness's salary, 3,000 on the 15th of every
  // month of 2025 and of January–February 2026, lands in the account the same
  // day. 152 at the clinic on 25 February, 650 at the optician on 3 March; the
  // insurer pays 136.80 back for the clinic on 5 March and 552.50 for the
  // optician on 8 March, both linked.
  //
  // March to the 10th: the account grew by 39.30 (−650 + 136.80 + 552.50),
  // but 136.80 of it was owed back since February: 97.50 of expenses, the
  // optician net. February: 3,000 earned, 2,848 more in the account and
  // 136.80 owed back: 15.20 of expenses, the clinic net.
  Future<void> seed() async {
    await h.seed();
    Future<int> categoryId(String key) async => (await (h.db.select(h.db.categories)..where((c) => c.key.equals(key))).getSingle()).id;
    health = await categoryId('health');
    final salary = await categoryId('salary');
    final refunds = await categoryId('refunds');
    final account = (await h.db.select(h.db.accounts).get()).single.id;
    final rows = [
      for (final (year, months) in [(2025, 12), (2026, 2)])
        for (var m = 1; m <= months; m++) (DateTime(year, m, 15), 3000.0, salary, 'SALARY'),
      (DateTime(2026, 2, 25), -152.0, health, 'CLINIC'),
      (DateTime(2026, 3, 3), -650.0, health, 'OPTICIAN'),
      (DateTime(2026, 3, 5), 136.8, refunds, 'INSURER'),
      (DateTime(2026, 3, 8), 552.5, refunds, 'INSURER'),
    ]..sort((a, b) => a.$1.compareTo(b.$1));
    var balance = 15000.0;
    final ids = <String, int>{};
    for (final (date, amount, category, key) in rows) {
      balance += amount;
      ids['$key ${fmt.formatYmd(date)}'] = await h.db
          .into(h.db.transactions)
          .insert(
            TransactionsCompanion.insert(
              accountId: account,
              operationDate: date,
              valueDate: date,
              amount: amount,
              balanceAfter: Value(balance),
              description: Value('$key ${fmt.formatYmd(date)}'),
              categoryId: Value(category),
              merchantKey: Value(key),
              entryKind: const Value(BankEntryKind.cardPayment),
            ),
          );
    }
    final offsets = ExpenseOffsetService(h.db);
    await offsets.link(RefundSource.transaction(ids['INSURER 2026-03-05']!), {ids['CLINIC 2026-02-25']!: 136.8});
    await offsets.link(RefundSource.transaction(ids['INSURER 2026-03-08']!), {ids['OPTICIAN 2026-03-03']!: 552.5});
  }

  Future<void> tap(WidgetTester tester, Finder f) async {
    await tester.tap(f);
    await h.settle(tester);
  }

  Finder inKey(String key, String text) => find.descendant(of: find.byKey(Key(key)), matching: find.text(text));
  String period(WidgetTester tester) => tester.widget<Text>(find.byKey(const Key('cfOverviewPeriod'))).data!;
  List<double> running(WidgetTester tester) => [
    for (final spot
        in tester
            .widget<LineChart>(find.descendant(of: find.byKey(const Key('cfExpensesCard')), matching: find.byType(LineChart)))
            .data
            .lineBarsData
            .last
            .spots)
      spot.y,
  ];

  testWidgets("the month the refunds came: its running total never drops for them, the optician counts net on its day", (tester) async {
    await seed();
    await h.pump(tester);
    try {
      await h.openTab(tester, 'Cash Flow');
      expect(period(tester), AppStrings.en.cfThisMonth);
      expect(inKey('cfExpensesCard', money.format(97.5)), findsOneWidget, reason: 'not lowered by the clinic of February');
      final line = running(tester);
      expect(line, hasLength(10), reason: '1 to 10 March');
      for (final (i, expected) in [0.0, 0.0, 97.5, 97.5, 97.5, 97.5, 97.5, 97.5, 97.5, 97.5].indexed) {
        expect(line[i], closeTo(expected, 1e-6), reason: 'March ${i + 1}');
      }
    } finally {
      await h.unmount(tester);
    }
  });

  testWidgets("the refund of last month's expense lowers last month: the clinic counts net in February, nothing untracked", (tester) async {
    await seed();
    await h.pump(tester);
    try {
      await h.openTab(tester, 'Cash Flow');
      await h.pickMonthAt(tester, 14);
      expect(period(tester), 'Feb 2026');
      expect(inKey('cfExpensesCard', money.format(15.2)), findsOneWidget);
      await tap(tester, find.byKey(const Key('cfExpensesCard')));
      expect(inKey('cfSpendingCategory:$health', money.format(15.2)), findsOneWidget, reason: '152 less the 136.80 back');
      expect(find.byKey(const Key('cfExpensesUntracked')), findsNothing);
      expect(inKey('cfExpensesTotalRow', money.format(15.2)), findsOneWidget);
    } finally {
      await h.unmount(tester);
    }
  });
}
