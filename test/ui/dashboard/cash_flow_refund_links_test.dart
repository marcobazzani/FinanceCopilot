// A refund linked to an expense on the Cash Flow tab: the expense counts net
// where it was spent; a refund of another period's expense is its own line
// and node in the period it came in, and the expense's period shows what came
// back elsewhere — the Expenses list still adds up to its headline, with
// nothing left untracked.
import 'package:drift/drift.dart' hide Column, isNotNull, isNull;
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
  const s = AppStrings.en;
  final money = fmt.currencyFormat('en_US', '€');

  setUpAll(() async => initializeDateFormatting());
  setUp(h.open);
  tearDown(h.close);

  late int groceries;
  final ids = <String, int>{};

  // The harness's salary, 3,000 on the 15th of every month of 2025 and of
  // January–February 2026, lands in the account the same day. 2025: 100 of
  // groceries in June, and 400 on 20 December for something returned and
  // paid back in full on 20 January 2026. 2026: 220 on 10 January; 200 on
  // 10 February, 50 of it paid back by an 80 refund on the 20th.
  //
  // 2026 to 10 March: 6,000 earned, the account grew by 6,060: −60 of
  // expenses = 370 spent net (220 + 150), less 30 left of the February refund,
  // less the 400 that came back for December.
  // 2025: 36,000 earned, 35,500 saved: 500 of expenses = 100 spent, and the
  // 400 that left in December and came back in January.
  Future<void> seed() async {
    await h.seed();
    Future<int> categoryId(String key) async => (await (h.db.select(h.db.categories)..where((c) => c.key.equals(key))).getSingle()).id;
    groceries = await categoryId('groceries');
    final salary = await categoryId('salary');
    final refunds = await categoryId('refunds');
    final account = (await h.db.select(h.db.accounts).get()).single.id;
    final rows = [
      for (final (year, months) in [(2025, 12), (2026, 2)])
        for (var m = 1; m <= months; m++) (DateTime(year, m, 15), 3000.0, salary, 'SALARY'),
      (DateTime(2025, 6, 10), -100.0, groceries, 'CONAD'),
      (DateTime(2025, 12, 20), -400.0, groceries, 'SHOES'),
      (DateTime(2026, 1, 10), -220.0, groceries, 'CONAD'),
      (DateTime(2026, 1, 20), 400.0, refunds, 'SHOES RETURNED'),
      (DateTime(2026, 2, 10), -200.0, groceries, 'CONAD'),
      (DateTime(2026, 2, 20), 80.0, refunds, 'PARTIAL REFUND'),
    ]..sort((a, b) => a.$1.compareTo(b.$1));
    var balance = 15000.0;
    ids.clear();
    for (final (date, amount, category, key) in rows) {
      balance += amount;
      final id = await h.db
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
      ids['$key ${fmt.formatYmd(date)}'] = id;
    }
    final offsets = ExpenseOffsetService(h.db);
    await offsets.link(RefundSource.transaction(ids['SHOES RETURNED 2026-01-20']!), {ids['SHOES 2025-12-20']!: 400});
    await offsets.link(RefundSource.transaction(ids['PARTIAL REFUND 2026-02-20']!), {ids['CONAD 2026-02-10']!: 50});
  }

  Future<void> tap(WidgetTester tester, Finder f) async {
    await tester.tap(f);
    await h.settle(tester);
  }

  Finder inKey(String key, String text) => find.descendant(of: find.byKey(Key(key)), matching: find.text(text));

  testWidgets("the refund's year: the refund of another year's expense is its own line, the list adds up to the Expenses", (tester) async {
    await seed();
    await h.pump(tester);
    try {
      await h.openTab(tester, 'Cash Flow');
      await tap(tester, find.byKey(const Key('cfSpan:year')));
      expect(inKey('sankeyNode:refundsForOtherPeriods', s.sankeyRefundsForOtherPeriods), findsOneWidget);
      expect(find.byKey(const Key('sankeyNode:untrackedIncome')), findsNothing);
      expect(find.byKey(const Key('sankeyNode:grp:untracked')), findsNothing);
      // The node lists the refund that came for December.
      await tester.ensureVisible(find.byKey(const Key('sankeyNode:refundsForOtherPeriods')));
      await h.settle(tester);
      await tap(tester, find.byKey(const Key('sankeyNode:refundsForOtherPeriods')));
      expect(find.byKey(ValueKey('sankeyTx:${ids['SHOES RETURNED 2026-01-20']}')), findsOneWidget);
      expect(find.byKey(ValueKey('sankeyTx:${ids['PARTIAL REFUND 2026-02-20']}')), findsNothing, reason: 'its expense is of this year');
      await tester.tapAt(const Offset(10, 10));
      await h.settle(tester);

      // The groceries node lists each row for what it counts: the 200 of
      // February net of the 50 paid back, its own amount under it.
      await tester.ensureVisible(find.byKey(Key('sankeyNode:out:$groceries')));
      await h.settle(tester);
      await tap(tester, find.byKey(Key('sankeyNode:out:$groceries')));
      final february = find.byKey(ValueKey('sankeyTx:${ids['CONAD 2026-02-10']}'));
      expect(find.descendant(of: february, matching: find.text('-150.00 EUR')), findsOneWidget);
      expect(find.descendant(of: february, matching: find.text('2/10/2026 · ${s.beforeRefundsNote('-200.00 EUR')}')), findsOneWidget);
      final january = find.byKey(ValueKey('sankeyTx:${ids['CONAD 2026-01-10']}'));
      expect(find.descendant(of: january, matching: find.text('-220.00 EUR')), findsOneWidget);
      expect(
        find.descendant(of: january, matching: find.text('1/10/2026')),
        findsOneWidget,
        reason: 'no refund: nothing more to say',
      );
      await tester.tapAt(const Offset(10, 10));
      await h.settle(tester);

      await tap(tester, find.byKey(const Key('cfExpensesCard')));
      expect(inKey('cfStatTotal', money.format(-60)), findsOneWidget);
      expect(inKey('cfSpendingCategory:$groceries', money.format(370)), findsOneWidget, reason: '220 + 200 − 50 back');
      expect(inKey('cfExpensesCategories', money.format(370)), findsOneWidget);
      expect(inKey('cfExpensesRefunds', money.format(-30)), findsOneWidget, reason: 'what is left of the February refund');
      expect(inKey('cfExpensesRefundsForOtherPeriods', s.sankeyRefundsForOtherPeriods), findsOneWidget);
      expect(inKey('cfExpensesRefundsForOtherPeriods', money.format(-400)), findsOneWidget);
      expect(find.byKey(const Key('cfExpensesRefundedInOtherPeriods')), findsNothing);
      expect(find.byKey(const Key('cfExpensesUntracked')), findsNothing, reason: 'nothing is left untracked');
      expect(inKey('cfExpensesTotalRow', money.format(-60)), findsOneWidget);
    } finally {
      await h.unmount(tester);
    }
  });

  // A payslip's refund of 409.11 inside the 15 January salary row (3,409.11
  // in the account), 300 of it linked to the 300 of groceries of 5 January;
  // 50 of groceries on 10 February. 2026 to 10 March: 6,000 earned, the
  // account grew by 6,059.11: −59.11 of expenses = 50 spent, less the 109.11
  // left of the payslip's refund.
  Future<void> seedPayslipRefund() async {
    await h.seed();
    Future<int> categoryId(String key) async => (await (h.db.select(h.db.categories)..where((c) => c.key.equals(key))).getSingle()).id;
    groceries = await categoryId('groceries');
    final salary = await categoryId('salary');
    final account = (await h.db.select(h.db.accounts).get()).single.id;
    final payslip = await h.db
        .into(h.db.incomes)
        .insert(
          IncomesCompanion.insert(
            date: DateTime(2026, 1, 15),
            valueDate: DateTime(2026, 1, 15),
            amount: 409.11,
            type: const Value(IncomeType.refund),
          ),
        );
    final rows = [
      for (final (year, months) in [(2025, 12), (2026, 2)])
        for (var m = 1; m <= months; m++) (DateTime(year, m, 15), year == 2026 && m == 1 ? 3409.11 : 3000.0, salary, 'SALARY'),
      (DateTime(2026, 1, 5), -300.0, groceries, 'PHARMACY'),
      (DateTime(2026, 2, 10), -50.0, groceries, 'CONAD'),
    ]..sort((a, b) => a.$1.compareTo(b.$1));
    var balance = 15000.0;
    int? pharmacy;
    for (final (date, amount, category, key) in rows) {
      balance += amount;
      final id = await h.db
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
      if (key == 'PHARMACY') pharmacy = id;
    }
    await ExpenseOffsetService(h.db).link(RefundSource.income(payslip), {pharmacy!: 300});
  }

  testWidgets("a payslip's refund linked to an expense: the expense is no spending, the rest of the refund is", (tester) async {
    await seedPayslipRefund();
    await h.pump(tester);
    try {
      await h.openTab(tester, 'Cash Flow');
      await tap(tester, find.byKey(const Key('cfSpan:year')));
      await tap(tester, find.byKey(const Key('cfExpensesCard')));
      expect(inKey('cfStatTotal', money.format(-59.11)), findsOneWidget);
      expect(inKey('cfSpendingCategory:$groceries', money.format(50)), findsOneWidget, reason: 'the 300 came back in the payslip');
      expect(inKey('cfExpensesRefunds', money.format(-109.11)), findsOneWidget, reason: 'what is left of the payslip refund');
      expect(find.byKey(const Key('cfExpensesRefundsForOtherPeriods')), findsNothing, reason: 'both in the same year');
      expect(find.byKey(const Key('cfExpensesUntracked')), findsNothing);
      expect(inKey('cfExpensesTotalRow', money.format(-59.11)), findsOneWidget);
    } finally {
      await h.unmount(tester);
    }
  });

  testWidgets("the Sankey's refunds list the payslip's refund it counts, for what is left of it", (tester) async {
    await seedPayslipRefund();
    final payslip = (await (h.db.select(h.db.incomes)..where((i) => i.type.equalsValue(IncomeType.refund))).getSingle()).id;
    await h.pump(tester);
    try {
      await h.openTab(tester, 'Cash Flow');
      await tap(tester, find.byKey(const Key('cfSpan:year')));
      await tester.ensureVisible(find.byKey(const Key('sankeyNode:refunds')));
      await h.settle(tester);
      await tap(tester, find.byKey(const Key('sankeyNode:refunds')));
      expect(find.text('${s.sankeyRefunds} · ${s.cfThisYear} (1)'), findsOneWidget, reason: 'no transaction: the record is the refund');
      final record = find.byKey(ValueKey('sankeyRecord:$payslip'));
      expect(find.descendant(of: record, matching: find.text(s.recordedRefundRow)), findsOneWidget);
      expect(
        find.descendant(of: record, matching: find.text('109.11 EUR')),
        findsOneWidget,
        reason: '409.11 less the 300 linked',
      );
      expect(find.descendant(of: record, matching: find.text('1/15/2026')), findsOneWidget);
    } finally {
      await h.unmount(tester);
    }
  });

  testWidgets("the expense's year: what came back in another year is its own line, no untracked expense", (tester) async {
    await seed();
    await h.pump(tester);
    try {
      await h.openTab(tester, 'Cash Flow');
      await h.pickYear(tester, 2025);
      expect(inKey('sankeyNode:refundedInOtherPeriods', s.sankeyRefundedInOtherPeriods), findsOneWidget);
      expect(find.byKey(const Key('sankeyNode:grp:untracked')), findsNothing);

      await tap(tester, find.byKey(const Key('cfExpensesCard')));
      expect(inKey('cfStatTotal', money.format(500)), findsOneWidget);
      expect(inKey('cfSpendingCategory:$groceries', money.format(100)), findsOneWidget, reason: 'the 400 came back: none of it is spent');
      expect(inKey('cfExpensesRefundedInOtherPeriods', s.sankeyRefundedInOtherPeriods), findsOneWidget);
      expect(inKey('cfExpensesRefundedInOtherPeriods', money.format(400)), findsOneWidget);
      expect(find.byKey(const Key('cfExpensesUntracked')), findsNothing);
      expect(inKey('cfExpensesTotalRow', money.format(500)), findsOneWidget);
    } finally {
      await h.unmount(tester);
    }
  });
}
