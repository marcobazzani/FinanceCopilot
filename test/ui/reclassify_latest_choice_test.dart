// Classifying a transaction puts the learned rule where it decides that
// transaction. Re-classifying a merchant used to add the new rule last,
// behind the older rule, and re-applying the rules to everything put every
// transaction back in the old category (TIM, YouTube, Netflix…). The wizard's
// undo gives back whatever the step changed in an existing rule.
import 'package:drift/drift.dart' hide isNotNull, isNull;
import 'package:drift/native.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:intl/date_symbol_data_local.dart';

import 'package:finance_copilot/database/database.dart';
import 'package:finance_copilot/database/providers.dart';
import 'package:finance_copilot/database/tables.dart';
import 'package:finance_copilot/services/classification/category_service.dart';
import 'package:finance_copilot/services/classification/rule_service.dart';
import 'package:finance_copilot/services/classification/transaction_classifier_service.dart';
import 'package:finance_copilot/services/providers/providers.dart';
import 'package:finance_copilot/ui/screens/classification/classification_wizard_screen.dart';
import 'package:finance_copilot/ui/screens/classification/transaction_classify_card.dart';
import 'package:finance_copilot/ui/screens/events/transaction_edit_screen.dart';
import 'package:finance_copilot/ui/widgets/category_ui.dart';

void main() {
  late AppDatabase db;
  late RuleService rules;
  late Account account;
  late int utilities, subscriptions, groceries, restaurants;

  setUpAll(() async => initializeDateFormatting('en'));
  setUp(() async {
    db = AppDatabase.forTesting(NativeDatabase.memory());
    rules = RuleService(db);
    final id = await db.into(db.accounts).insert(AccountsCompanion.insert(name: 'Main'));
    account = await (db.select(db.accounts)..where((a) => a.id.equals(id))).getSingle();
    final cats = CategoryService(db);
    utilities = (await cats.getByKey('utilities'))!.id;
    subscriptions = (await cats.getByKey('subscriptionsEntertainment'))!.id;
    groceries = (await cats.getByKey('groceries'))!.id;
    restaurants = (await cats.getByKey('restaurantsBars'))!.id;
  });
  tearDown(() => db.close());

  var day = 0;
  Future<Transaction> tx(String desc, double amount, {int? categoryId}) async {
    final d = DateTime(2024, 1, 1).add(Duration(days: day++));
    final n = TransactionClassifierService.normalize(description: desc, amount: amount);
    final id = await db
        .into(db.transactions)
        .insert(
          TransactionsCompanion.insert(
            accountId: account.id,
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
    return (db.select(db.transactions)..where((t) => t.id.equals(id))).getSingle();
  }

  Future<int?> categoryOf(Transaction t) async => (await (db.select(db.transactions)..where((x) => x.id.equals(t.id))).getSingle()).categoryId;
  Future<List<int>> order() async => [for (final r in await rules.getAll()) r.id];

  Future<void> settle(WidgetTester tester) async {
    for (var i = 0; i < 12; i++) {
      await tester.pump(const Duration(milliseconds: 50));
    }
  }

  Widget scope(Widget home) => ProviderScope(
    overrides: [
      databaseProvider.overrideWithValue(db),
      appLocaleProvider.overrideWith((ref) => Stream.value('en_US')),
      privacyModeProvider.overrideWith((ref) => false),
    ],
    child: MaterialApp(home: home),
  );

  Future<void> unmount(WidgetTester tester) async {
    await tester.pumpWidget(const SizedBox.shrink());
    await tester.pump(const Duration(milliseconds: 100));
  }

  Future<void> pickCategory(WidgetTester tester, String name) async {
    await tester.tap(find.byKey(const Key('wizardPickCategory')));
    await settle(tester);
    await tester.enterText(find.byKey(const Key('categoryPickerSearch')), name);
    await settle(tester);
    await tester.tap(find.text(name).last);
    await settle(tester);
  }

  Future<void> apply(WidgetTester tester) async {
    await tester.ensureVisible(find.byKey(const Key('wizardApply')));
    await tester.tap(find.byKey(const Key('wizardApply')));
    await settle(tester);
  }

  testWidgets('re-classifying a merchant from its transaction: the new rule decides it, and re-applying to everything keeps it', (tester) async {
    final a = await tx('TIM', -30, categoryId: utilities);
    final b = await tx('TIM', -35, categoryId: utilities);
    final old = await rules.create(matchType: RuleMatchType.merchantKey, pattern: a.merchantKey!, categoryId: utilities);
    tester.view.physicalSize = const Size(1200, 1800);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    await tester.pumpWidget(
      scope(
        Scaffold(
          body: Builder(
            builder: (context) => TextButton(
              onPressed: () => showTransactionClassifySheet(context, tx: a, title: 'Classify'),
              child: const Text('open'),
            ),
          ),
        ),
      ),
    );
    await tester.tap(find.text('open'));
    await settle(tester);
    try {
      await pickCategory(tester, 'Subscriptions & entertainment');
      await apply(tester);

      final ids = await order();
      expect(ids, hasLength(2));
      expect(ids.last, old, reason: 'the new rule goes right before the older one');
      expect((await rules.getById(ids.first))!.categoryId, subscriptions);
      expect([await categoryOf(a), await categoryOf(b)], [subscriptions, subscriptions]);

      await TransactionClassifierService(db).reapplyAll();
      expect([await categoryOf(a), await categoryOf(b)], [subscriptions, subscriptions], reason: 'used to go back to Utilities');
    } finally {
      await unmount(tester);
    }
  });

  group('wizard undo', () {
    late Transaction first;

    setUp(() async {
      first = await tx('Esselunga', -20);
      await tx('Esselunga', -30);
      await tx('Pizzikotto', -8);
    });

    Future<void> pumpWizard(WidgetTester tester) async {
      tester.view.physicalSize = const Size(1200, 1800);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.reset);
      await tester.pumpWidget(scope(const ClassificationWizardScreen()));
      await settle(tester);
    }

    Future<void> undo(WidgetTester tester) async {
      await tester.tap(find.byTooltip('Undo last'));
      await settle(tester);
    }

    testWidgets('a rule not applied yet, with the same match, takes the chosen category; undo gives its own back', (tester) async {
      final pending = await rules.create(
        matchType: RuleMatchType.merchantKey,
        pattern: first.merchantKey!,
        categoryId: restaurants,
        direction: RuleDirection.outflow,
      );
      await pumpWizard(tester);
      try {
        await pickCategory(tester, 'Groceries');
        await apply(tester);
        expect(await order(), [pending], reason: 'no duplicate');
        expect((await rules.getById(pending))!.categoryId, groceries);
        expect(await categoryOf(first), groceries);

        await undo(tester);
        expect(await order(), [pending], reason: 'the rule existed before: undo keeps it');
        expect((await rules.getById(pending))!.categoryId, restaurants);
        expect(await categoryOf(first), isNull);
      } finally {
        await unmount(tester);
      }
    });

    testWidgets('an existing rule moved ahead goes back to its place on undo', (tester) async {
      final wide = await rules.create(matchType: RuleMatchType.merchantKey, pattern: first.merchantKey!, categoryId: restaurants);
      final same = await rules.create(
        matchType: RuleMatchType.merchantKey,
        pattern: first.merchantKey!,
        categoryId: groceries,
        direction: RuleDirection.outflow,
      );
      await pumpWizard(tester);
      try {
        await pickCategory(tester, 'Groceries');
        await apply(tester);
        expect(await order(), [same, wide]);
        expect(await categoryOf(first), groceries);

        await undo(tester);
        expect(await order(), [wide, same]);
        expect(await categoryOf(first), isNull);
      } finally {
        await unmount(tester);
      }
    });
  });

  testWidgets('the edit screen\'s merchant rule goes before an older rule of the merchant', (tester) async {
    final t = await tx('Esselunga', -20, categoryId: restaurants);
    final old = await rules.create(
      matchType: RuleMatchType.merchantKey,
      pattern: t.merchantKey!,
      categoryId: restaurants,
      direction: RuleDirection.outflow,
    );
    await tester.pumpWidget(scope(TransactionEditScreen(transaction: t, account: account)));
    await settle(tester);
    try {
      await tester.drag(find.byType(ListView), const Offset(0, -400));
      await settle(tester);
      await tester.tap(find.byType(CategoryField));
      await settle(tester);
      await tester.enterText(find.byKey(const Key('categoryPickerSearch')), 'Grocer');
      await settle(tester);
      await tester.tap(find.text('Groceries').last);
      await settle(tester);
      await tester.tap(find.byType(CheckboxListTile));
      await settle(tester);
      for (var i = 0; i < 8 && find.text('Save Changes').evaluate().isEmpty; i++) {
        await tester.drag(find.byType(ListView), const Offset(0, -300));
        await settle(tester);
      }
      await tester.ensureVisible(find.text('Save Changes'));
      await settle(tester);
      await tester.tap(find.text('Save Changes'));
      await settle(tester);

      final ids = await order();
      expect(ids, hasLength(2));
      expect(ids.last, old);
      expect((await rules.getById(ids.first))!.categoryId, groceries);
      await TransactionClassifierService(db).reapplyAll();
      expect(await categoryOf(t), groceries);
    } finally {
      await unmount(tester);
    }
  });
}
