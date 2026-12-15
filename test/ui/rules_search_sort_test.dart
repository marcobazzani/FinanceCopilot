// Settings → Categories & rules → Rules: hundreds of rules can be searched
// and sorted. A search finds a rule by pattern, category, account or entry
// type; the list sorts by order of application, pattern, category or by the
// transactions each rule would classify now. Dragging stays in the order of
// application, also within a search.
import 'package:drift/drift.dart' hide isNotNull, isNull;
import 'package:drift/native.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:intl/date_symbol_data_local.dart';

import 'package:finance_copilot/database/database.dart';
import 'package:finance_copilot/database/providers.dart';
import 'package:finance_copilot/database/tables.dart';
import 'package:finance_copilot/l10n/app_strings.dart';
import 'package:finance_copilot/services/classification/category_service.dart';
import 'package:finance_copilot/services/classification/rule_service.dart';
import 'package:finance_copilot/services/classification/transaction_classifier_service.dart';
import 'package:finance_copilot/services/providers/providers.dart';
import 'package:finance_copilot/ui/screens/classification/categories_rules_screen.dart';
import 'package:finance_copilot/ui/widgets/empty_state.dart';

void main() {
  const s = AppStrings.en;
  late AppDatabase db;
  late RuleService rules;
  late int main, card;
  late int utilities, groceries, subscriptions;

  setUpAll(() async => initializeDateFormatting('en'));
  setUp(() async {
    db = AppDatabase.forTesting(NativeDatabase.memory());
    rules = RuleService(db);
    main = await db.into(db.accounts).insert(AccountsCompanion.insert(name: 'Main'));
    card = await db.into(db.accounts).insert(AccountsCompanion.insert(name: 'Credit card'));
    final cats = CategoryService(db);
    utilities = (await cats.getByKey('utilities'))!.id;
    groceries = (await cats.getByKey('groceries'))!.id;
    subscriptions = (await cats.getByKey('subscriptionsEntertainment'))!.id;
  });
  tearDown(() => db.close());

  var day = 0;
  Future<void> tx(String desc, double amount) {
    final d = DateTime(2024, 1, 1).add(Duration(days: day++));
    final n = TransactionClassifierService.normalize(description: desc, amount: amount);
    return db
        .into(db.transactions)
        .insert(
          TransactionsCompanion.insert(
            accountId: main,
            operationDate: d,
            valueDate: d,
            amount: amount,
            description: Value(desc),
            merchantKey: Value(n.merchantKey),
            counterparty: Value(n.counterparty),
            entryKind: Value(n.entryKind),
          ),
        );
  }

  Future<void> settle(WidgetTester tester) async {
    for (var i = 0; i < 12; i++) {
      await tester.pump(const Duration(milliseconds: 60));
    }
  }

  Future<void> pumpScreen(WidgetTester tester) async {
    tester.view.physicalSize = const Size(1200, 2000);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          databaseProvider.overrideWithValue(db),
          appLocaleProvider.overrideWith((ref) => Stream.value('en_US')),
          privacyModeProvider.overrideWith((ref) => false),
        ],
        child: const MaterialApp(home: CategoriesRulesScreen()),
      ),
    );
    await settle(tester);
  }

  Future<void> unmount(WidgetTester tester) async {
    await tester.pumpWidget(const SizedBox.shrink());
    await tester.pump(const Duration(milliseconds: 100));
  }

  Finder pattern(String p) => find.textContaining(p, findRichText: true);
  final searchBox = find.widgetWithText(TextField, s.searchRulesHint);

  Future<void> search(WidgetTester tester, String text) async {
    await tester.enterText(searchBox, text);
    await settle(tester);
  }

  Future<void> sortBy(WidgetTester tester, String name) async {
    await tester.tap(find.byKey(const Key('rulesSort')));
    await settle(tester);
    await tester.tap(find.text(name).last);
    await settle(tester);
  }

  /// Patterns of [patterns] shown, top to bottom.
  List<String> rendered(WidgetTester tester, List<String> patterns) {
    final shown = [
      for (final p in patterns)
        if (pattern(p).evaluate().isNotEmpty) (p, tester.getTopLeft(pattern(p)).dy),
    ]..sort((a, b) => a.$2.compareTo(b.$2));
    return [for (final x in shown) x.$1];
  }

  testWidgets('a search finds rules by pattern, category, account and entry type; one that finds nothing says so', (tester) async {
    await rules.create(matchType: RuleMatchType.merchantKey, pattern: 'TIM', categoryId: utilities);
    await rules.create(matchType: RuleMatchType.merchantKey, pattern: 'EDISTRIBUZIONE', categoryId: utilities);
    await rules.create(matchType: RuleMatchType.contains, pattern: 'esselunga', categoryId: groceries, accountId: card);
    await rules.create(matchType: RuleMatchType.entryKind, pattern: BankEntryKind.directDebit.name, categoryId: subscriptions);
    const all = ['TIM', 'EDISTRIBUZIONE', 'esselunga', 'Direct debit'];
    await pumpScreen(tester);
    try {
      expect(rendered(tester, all), all);

      await search(tester, 'e-distrib');
      expect(rendered(tester, all), ['EDISTRIBUZIONE'], reason: 'a merchant by the letters of its name');
      await search(tester, 'grocer');
      expect(rendered(tester, all), ['esselunga'], reason: 'by category');
      await search(tester, 'credit');
      expect(rendered(tester, all), ['esselunga'], reason: 'by account');
      await search(tester, 'debit');
      expect(rendered(tester, all), ['Direct debit'], reason: 'by entry type');

      await search(tester, 'zzz');
      expect(rendered(tester, all), isEmpty);
      expect(find.widgetWithText(EmptyState, s.noResultsFound), findsOneWidget);
      expect(searchBox, findsOneWidget, reason: 'the box stays, with what was typed');

      await tester.tap(find.descendant(of: searchBox, matching: find.byIcon(Icons.clear)));
      await settle(tester);
      expect(rendered(tester, all), all);
    } finally {
      await unmount(tester);
    }
  });

  testWidgets('sorted by pattern: no drag handle, each rule shows its place in the order of application', (tester) async {
    final tim = await rules.create(matchType: RuleMatchType.merchantKey, pattern: 'TIM', categoryId: groceries);
    final amazon = await rules.create(matchType: RuleMatchType.merchantKey, pattern: 'AMAZON', categoryId: utilities);
    final netflix = await rules.create(matchType: RuleMatchType.merchantKey, pattern: 'NETFLIX', categoryId: subscriptions);
    const all = ['TIM', 'AMAZON', 'NETFLIX'];
    await pumpScreen(tester);
    try {
      expect(find.byIcon(Icons.drag_handle), findsNWidgets(3));
      await sortBy(tester, s.ruleSortPattern);
      expect(rendered(tester, all), ['AMAZON', 'NETFLIX', 'TIM']);
      expect(find.byIcon(Icons.drag_handle), findsNothing, reason: 'a drop means nothing in this order');
      for (final (id, place) in [(tim, '1'), (amazon, '2'), (netflix, '3')]) {
        expect(tester.widget<Text>(find.byKey(ValueKey('rulePosition_$id'))).data, place);
      }

      await sortBy(tester, s.ruleSortCategory);
      expect(rendered(tester, all), ['TIM', 'NETFLIX', 'AMAZON'], reason: 'Groceries, Subscriptions…, Utilities');

      await sortBy(tester, s.ruleSortApplication);
      expect(rendered(tester, all), all);
      expect(find.byIcon(Icons.drag_handle), findsNWidgets(3));
    } finally {
      await unmount(tester);
    }
  });

  testWidgets('each rule shows the transactions it would classify now; sorted by them, the ones classifying none come first', (tester) async {
    await tx('TIM', -30);
    await tx('TIM', -35);
    await tx('Esselunga', -20);
    final tim = await rules.create(matchType: RuleMatchType.merchantKey, pattern: 'TIM', categoryId: utilities);
    final shadowed = await rules.create(
      matchType: RuleMatchType.merchantKey,
      pattern: 'TIM',
      categoryId: subscriptions,
      direction: RuleDirection.outflow,
    );
    final esselunga = await rules.create(matchType: RuleMatchType.contains, pattern: 'esselunga', categoryId: groceries);
    final off = await rules.create(matchType: RuleMatchType.contains, pattern: 'tim', categoryId: groceries, isActive: false);
    await pumpScreen(tester);
    try {
      Text coverage(int id) => tester.widget<Text>(find.byKey(ValueKey('ruleCoverage_$id')));
      expect(coverage(tim).data, '2 transactions');
      expect(coverage(esselunga).data, '1 transaction');
      expect(coverage(shadowed).data, '0 transactions', reason: 'the rule before it takes all its transactions');
      final theme = Theme.of(tester.element(find.byKey(ValueKey('ruleCoverage_$shadowed'))));
      expect(coverage(shadowed).style?.color, theme.colorScheme.error, reason: 'a rule that does nothing stands out');
      expect(coverage(tim).style?.color, isNot(theme.colorScheme.error));
      expect(find.byKey(ValueKey('ruleCoverage_$off')), findsNothing, reason: 'a rule turned off classifies nothing by choice');

      await sortBy(tester, s.ruleSortCoverage);
      final order = [
        for (final id in [tim, shadowed, esselunga, off]) (id, tester.getTopLeft(find.byKey(ValueKey('rule_$id'))).dy),
      ]..sort((a, b) => a.$2.compareTo(b.$2));
      expect([for (final x in order) x.$1], [shadowed, esselunga, tim, off]);
    } finally {
      await unmount(tester);
    }
  });

  testWidgets('dragging within a search moves the rule right before the one it is dropped above', (tester) async {
    final ids = [
      for (final p in ['shop one', 'other', 'shop two', 'misc', 'shop three'])
        await rules.create(matchType: RuleMatchType.contains, pattern: p, categoryId: groceries),
    ];
    await pumpScreen(tester);
    try {
      await search(tester, 'shop');
      expect(rendered(tester, ['shop one', 'shop two', 'shop three', 'other', 'misc']), ['shop one', 'shop two', 'shop three']);
      final row = find.ancestor(of: pattern('shop three'), matching: find.byType(ListTile));
      final handle = find.descendant(of: row, matching: find.byIcon(Icons.drag_handle));
      final rowHeight = tester.getSize(row).height;
      final gesture = await tester.startGesture(tester.getCenter(handle));
      await tester.pump(const Duration(milliseconds: 100));
      for (var i = 0; i < 10; i++) {
        await gesture.moveBy(Offset(0, -rowHeight * 1.2 / 10));
        await tester.pump(const Duration(milliseconds: 16));
      }
      await gesture.up();
      await settle(tester);

      expect(rendered(tester, ['shop one', 'shop two', 'shop three']), ['shop one', 'shop three', 'shop two']);
      expect((await rules.getAll()).map((r) => r.id), [ids[0], ids[1], ids[4], ids[2], ids[3]], reason: 'right before "shop two"');
    } finally {
      await unmount(tester);
    }
  });
}
