// A refund linked to an expense a credit line financed, on the Cash Flow tab:
// the expense is outside the cash flow, the credit line's, and so is what came
// back for it. The savings do not grow by it, the Expenses are what the ledger
// spent, and nothing is left untracked.
import 'package:drift/drift.dart' hide Column, isNotNull, isNull;
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:intl/date_symbol_data_local.dart';

import 'package:finance_copilot/database/database.dart';
import 'package:finance_copilot/database/tables.dart';
import 'package:finance_copilot/services/domain/expense_offset_service.dart';
import 'package:finance_copilot/services/domain/expense_offsets.dart';
import 'package:finance_copilot/services/domain/extraordinary_event_service.dart';
import 'package:finance_copilot/utils/formatters.dart' as fmt;

import 'dashboard_harness.dart';

void main() {
  final h = DashboardHarness();
  final money = fmt.currencyFormat('en_US', '€');

  setUpAll(() async => initializeDateFormatting());
  setUp(h.open);
  tearDown(h.close);

  late int groceries;

  // The harness's salary, 3,000 on the 15th of every month of 2025 and of
  // January–February 2026, lands in the account the same day. 2026: a grid
  // connection of 2,000 on 5 February paid with a credit line, half of it paid
  // back by a brother on the 12th; 150 of groceries on the 20th.
  //
  // 2026 to 10 March: 6,000 earned, the account grew by 4,850, the credit line
  // gave back the 2,000 of the grid connection less the 1,000 that came back
  // for it: 5,850 saved, 150 of expenses — the groceries.
  Future<void> seed() async {
    await h.seed();
    Future<int> categoryId(String key) async => (await (h.db.select(h.db.categories)..where((c) => c.key.equals(key))).getSingle()).id;
    groceries = await categoryId('groceries');
    final salary = await categoryId('salary');
    final account = (await h.db.select(h.db.accounts).get()).single.id;
    final rows = [
      for (final (year, months) in [(2025, 12), (2026, 2)])
        for (var m = 1; m <= months; m++) (DateTime(year, m, 15), 3000.0, salary, 'SALARY'),
      (DateTime(2026, 2, 5), -2000.0, null, 'GRID CONNECTION'),
      (DateTime(2026, 2, 12), 1000.0, null, 'BROTHER'),
      (DateTime(2026, 2, 20), -150.0, groceries, 'CONAD'),
    ]..sort((a, b) => a.$1.compareTo(b.$1));
    var balance = 15000.0;
    final ids = <String, int>{};
    for (final (date, amount, category, key) in rows) {
      balance += amount;
      ids[key] = await h.db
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
    final events = ExtraordinaryEventService(h.db);
    final creditLine = await events.create(
      name: 'Credit line',
      direction: EventDirection.inflow,
      treatment: EventTreatment.instant,
      totalAmount: 10000,
      currency: 'EUR',
      eventDate: DateTime(2026, 1, 1),
      isEphemeral: true,
    );
    await events.addManualEntry(eventId: creditLine, date: DateTime(2026, 2, 5), amount: 2000, description: 'GRID CONNECTION');
    await ExpenseOffsetService(h.db).link(RefundSource.transaction(ids['BROTHER']!), {ids['GRID CONNECTION']!: 1000});
  }

  Future<void> tap(WidgetTester tester, Finder f) async {
    await tester.tap(f);
    await h.settle(tester);
  }

  Finder inKey(String key, String text) => find.descendant(of: find.byKey(Key(key)), matching: find.text(text));

  testWidgets("a refund of a financed expense leaves the cash flow with it: the Expenses are the ledger's, nothing untracked", (tester) async {
    await seed();
    await h.pump(tester);
    try {
      await h.openTab(tester, 'Cash Flow');
      await tap(tester, find.byKey(const Key('cfSpan:year')));
      expect(
        find.byKey(const Key('sankeyNode:untrackedIncome')),
        findsNothing,
        reason: 'the brother paid back part of what the credit line paid',
      );
      expect(find.byKey(const Key('sankeyNode:grp:untracked')), findsNothing);
      expect(find.byKey(const Key('sankeyNode:refunds')), findsNothing, reason: 'that refund is no refund of a cash-flow expense');

      await tap(tester, find.byKey(const Key('cfExpensesCard')));
      expect(inKey('cfStatTotal', money.format(150)), findsOneWidget);
      expect(inKey('cfSpendingCategory:$groceries', money.format(150)), findsOneWidget);
      expect(find.byKey(const Key('cfExpensesUntracked')), findsNothing, reason: 'nothing is left untracked');
      expect(inKey('cfExpensesTotalRow', money.format(150)), findsOneWidget);
    } finally {
      await h.unmount(tester);
    }
  });
}
