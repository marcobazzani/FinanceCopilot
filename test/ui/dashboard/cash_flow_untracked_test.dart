// The Sankey's untracked income, opened: what it is made of, part by part, and
// each part's rows — the parts add up to the node.
import 'package:drift/drift.dart' hide Column, isNotNull, isNull;
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:intl/date_symbol_data_local.dart';

import 'package:finance_copilot/database/database.dart';
import 'package:finance_copilot/database/tables.dart';
import 'package:finance_copilot/l10n/app_strings.dart';
import 'package:finance_copilot/services/classification/untracked_explanation.dart';
import 'package:finance_copilot/ui/screens/events/transaction_edit_screen.dart';
import 'package:finance_copilot/utils/formatters.dart' as fmt;

import 'dashboard_harness.dart';

void main() {
  final h = DashboardHarness();
  const s = AppStrings.en;
  final money = fmt.currencyFormat('en_US', '€');

  setUpAll(() async => initializeDateFormatting());
  setUp(h.open);
  tearDown(h.close);

  final ids = <String, int>{};

  // The harness's salary, 3,000 on the 15th of every month of 2025 and of
  // January–February 2026 with its Income record, lands in the account the
  // same day. 2026: 200 from a friend without a category on 12 February, and a
  // 100 bonus as salary on the 20th that no record holds. The account grew by
  // 6,300 on 6,000 of income: 300 of savings no income explains.
  Future<void> seed() async {
    await h.seed();
    final salary = (await (h.db.select(h.db.categories)..where((c) => c.key.equals('salary'))).getSingle()).id;
    final account = (await h.db.select(h.db.accounts).get()).single.id;
    final rows = [
      for (final (year, months) in [(2025, 12), (2026, 2)])
        for (var m = 1; m <= months; m++) (DateTime(year, m, 15), 3000.0, salary as int?, 'SALARY'),
      (DateTime(2026, 2, 12), 200.0, null, 'FRIEND'),
      (DateTime(2026, 2, 20), 100.0, salary, 'BONUS'),
    ]..sort((a, b) => a.$1.compareTo(b.$1));
    var balance = 15000.0;
    ids.clear();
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
              entryKind: const Value(BankEntryKind.transfer),
            ),
          );
    }
  }

  Future<void> tap(WidgetTester tester, Finder f, {bool scroll = false}) async {
    if (scroll) {
      await tester.ensureVisible(f);
      await h.settle(tester);
    }
    await tester.tap(f);
    await h.settle(tester);
  }

  Finder inKey(Key key, String text) => find.descendant(of: find.byKey(key), matching: find.text(text));
  bool masked(Finder f) => find.ancestor(of: f, matching: find.byType(ImageFiltered)).evaluate().isNotEmpty;

  testWidgets('the untracked income lists its rows, each part heading its own with why they are there', (tester) async {
    await seed();
    await h.pump(tester);
    try {
      await h.openTab(tester, 'Cash Flow');
      await tap(tester, find.byKey(const Key('cfSpan:year')));
      await tap(tester, find.byKey(const Key('sankeyNode:untrackedIncome')), scroll: true);
      expect(find.text('${s.sankeyUntrackedIncome} · ${s.cfThisYear} (2)'), findsOneWidget, reason: 'the two rows, in one list');
      final friend = ValueKey('untrackedLine:${UntrackedPart.uncategorizedInflows.name}');
      expect(inKey(friend, s.untrackedPartLabel(UntrackedPart.uncategorizedInflows)), findsOneWidget);
      expect(inKey(friend, s.untrackedPartHint(UntrackedPart.uncategorizedInflows)), findsOneWidget);
      expect(inKey(friend, money.format(200)), findsOneWidget);
      final bonus = ValueKey('untrackedLine:${UntrackedPart.incomeWithoutRecord.name}');
      expect(inKey(bonus, money.format(100)), findsOneWidget);
      expect(
        find.byKey(ValueKey('untrackedLine:${UntrackedPart.other.name}')),
        findsNothing,
        reason: 'the salaries have their records: nothing is left',
      );
      // Each part over its own rows, biggest part first.
      double top(Finder f) => tester.getTopLeft(f).dy;
      final friendRow = find.byKey(ValueKey('sankeyTx:${ids['FRIEND 2026-02-12']}'));
      final bonusRow = find.byKey(ValueKey('sankeyTx:${ids['BONUS 2026-02-20']}'));
      expect(
        [top(find.byKey(friend)), top(friendRow), top(find.byKey(bonus)), top(bonusRow)],
        orderedEquals(
          [
            ...[top(find.byKey(friend)), top(friendRow), top(find.byKey(bonus)), top(bonusRow)],
          ]..sort(),
        ),
      );

      // A row opens in its editor, as any node's.
      await tap(tester, friendRow);
      expect(find.byType(TransactionEditScreen), findsOneWidget);
    } finally {
      await h.unmount(tester);
    }
  });

  testWidgets('the income node lists the Income records it adds up', (tester) async {
    await seed();
    final records = await (h.db.select(h.db.incomes)..where((i) => i.valueDate.isBiggerOrEqualValue(DateTime(2026, 1, 1)))).get();
    await h.pump(tester);
    try {
      await h.openTab(tester, 'Cash Flow');
      await tap(tester, find.byKey(const Key('cfSpan:year')));
      await tap(tester, find.byKey(const Key('sankeyNode:income')), scroll: true);
      expect(find.text('${s.legendIncome} · ${s.cfThisYear} (2)'), findsOneWidget);
      for (final r in records) {
        final row = find.byKey(ValueKey('sankeyRecord:${r.id}'));
        expect(find.descendant(of: row, matching: find.text(s.incomeTypeName(IncomeType.income))), findsOneWidget);
        expect(find.descendant(of: row, matching: find.text('3,000.00 EUR')), findsOneWidget);
      }
    } finally {
      await h.unmount(tester);
    }
  });

  testWidgets('privacy mode: what a part adds is masked, what it is stays readable', (tester) async {
    await seed();
    await h.pump(tester, isPrivate: true);
    try {
      await h.openTab(tester, 'Cash Flow');
      await tap(tester, find.byKey(const Key('cfSpan:year')));
      await tap(tester, find.byKey(const Key('sankeyNode:untrackedIncome')), scroll: true);
      final friend = ValueKey('untrackedLine:${UntrackedPart.uncategorizedInflows.name}');
      expect(masked(inKey(friend, money.format(200))), isTrue);
      expect(masked(inKey(friend, s.untrackedPartLabel(UntrackedPart.uncategorizedInflows))), isFalse);
    } finally {
      await h.unmount(tester);
    }
  });
}
