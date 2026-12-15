// Settings → Categories & rules → "Re-apply rules to everything": the
// categorized transactions no rule matches any more (their rule deleted,
// changed or turned off, or set by hand) used to keep their category for
// good. The confirmation now lists them: the ones ticked keep their category,
// the others lose it with the re-application.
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

void main() {
  const s = AppStrings.en;
  late AppDatabase db;
  late int acct;
  late int utilities, fuel, otherIncome;
  late int enel1, enel2, opening, tim;

  setUpAll(() async => initializeDateFormatting('en'));

  var day = 0;
  Future<int> tx(String desc, double amount, {int? categoryId}) {
    final d = DateTime(2024, 1, 1).add(Duration(days: day++));
    final n = TransactionClassifierService.normalize(description: desc, amount: amount);
    return db
        .into(db.transactions)
        .insert(
          TransactionsCompanion.insert(
            accountId: acct,
            operationDate: d,
            valueDate: d,
            amount: amount,
            description: Value(desc),
            categoryId: Value(categoryId),
            merchantKey: Value(n.merchantKey),
            counterparty: Value(n.counterparty),
            entryKind: Value(n.entryKind),
          ),
        );
  }

  setUp(() async {
    db = AppDatabase.forTesting(NativeDatabase.memory());
    acct = await db.into(db.accounts).insert(AccountsCompanion.insert(name: 'Main'));
    final cats = CategoryService(db);
    utilities = (await cats.getByKey('utilities'))!.id;
    fuel = (await cats.getByKey('carFuelTolls'))!.id;
    otherIncome = (await cats.getByKey('otherIncome'))!.id;
    enel1 = await tx('E-Distribuzione', -40, categoryId: fuel);
    enel2 = await tx('E-Distribuzione', -50, categoryId: fuel);
    opening = await tx('Opening balance', 900, categoryId: otherIncome);
    tim = await tx('TIM', -30, categoryId: utilities);
  });
  tearDown(() => db.close());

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

  Future<Map<int, int?>> categories() async => {for (final t in await db.select(db.transactions).get()) t.id: t.categoryId};

  Future<void> timRule() async {
    final key = (await (db.select(db.transactions)..where((t) => t.id.equals(tim))).getSingle()).merchantKey!;
    await RuleService(db).create(matchType: RuleMatchType.merchantKey, pattern: key, categoryId: utilities);
  }

  Future<void> openReapply(WidgetTester tester) async {
    await tester.tap(find.byKey(const Key('reclassifyEverything')));
    await settle(tester);
  }

  testWidgets('the transactions no rule matches are listed; the unticked lose their category, the ticked keep it', (tester) async {
    await timRule();
    await pumpScreen(tester);
    try {
      await openReapply(tester);
      expect(find.text(s.reclassifyEverythingBody), findsOneWidget);
      expect(find.text(s.categorizedWithoutRuleIntro(3)), findsOneWidget);
      // The biggest group first: E-Distribuzione (2), then the opening balance.
      final first = find.byKey(const ValueKey('reapplyKeep_0'));
      final second = find.byKey(const ValueKey('reapplyKeep_1'));
      expect(find.descendant(of: first, matching: find.text(s.transactionCount(2))), findsOneWidget);
      expect(find.descendant(of: second, matching: find.text(s.transactionCount(1))), findsOneWidget);
      expect(tester.widget<CheckboxListTile>(first).value, isFalse, reason: 're-applying makes the categories the rules\'');

      await tester.tap(second);
      await settle(tester);
      await tester.tap(find.byKey(const Key('reapplyConfirm')));
      await settle(tester);

      expect(await categories(), {enel1: null, enel2: null, opening: otherIncome, tim: utilities});
      expect(find.text(s.reclassifyResultSnack(0, 2, 2)), findsOneWidget);
    } finally {
      await unmount(tester);
    }
  });

  testWidgets('"Keep them all" ticks every group: nothing loses its category', (tester) async {
    await pumpScreen(tester);
    try {
      await openReapply(tester);
      expect(find.text(s.categorizedWithoutRuleIntro(4)), findsOneWidget);
      await tester.tap(find.byKey(const Key('reapplyKeepAll')));
      await settle(tester);
      for (var i = 0; i < 3; i++) {
        expect(tester.widget<CheckboxListTile>(find.byKey(ValueKey('reapplyKeep_$i'))).value, isTrue);
      }
      await tester.tap(find.byKey(const Key('reapplyConfirm')));
      await settle(tester);
      expect(await categories(), {enel1: fuel, enel2: fuel, opening: otherIncome, tim: utilities});
    } finally {
      await unmount(tester);
    }
  });

  testWidgets('Cancel changes nothing', (tester) async {
    await pumpScreen(tester);
    try {
      await openReapply(tester);
      await tester.tap(find.widgetWithText(TextButton, s.cancel));
      await settle(tester);
      expect(find.byType(AlertDialog), findsNothing);
      expect(await categories(), {enel1: fuel, enel2: fuel, opening: otherIncome, tim: utilities});
    } finally {
      await unmount(tester);
    }
  });

  testWidgets('every category has a rule behind it: the plain confirmation, nothing to keep', (tester) async {
    await (db.delete(db.transactions)..where((t) => t.id.isIn([enel1, enel2, opening]))).go();
    await timRule();
    await pumpScreen(tester);
    try {
      await openReapply(tester);
      expect(find.text(s.reclassifyEverythingBody), findsOneWidget);
      expect(find.byKey(const Key('reapplyUnmatchedIntro')), findsNothing);
      expect(find.byType(CheckboxListTile), findsNothing);
      await tester.tap(find.widgetWithText(FilledButton, s.reclassifyEverything));
      await settle(tester);
      expect(await categories(), {tim: utilities});
      expect(find.text(s.classifyResultSnack(0, 0)), findsOneWidget);
    } finally {
      await unmount(tester);
    }
  });
}
