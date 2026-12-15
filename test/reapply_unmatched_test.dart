// Re-applying the rules to everything: a category no rule gives any more
// (its rule was deleted, changed or turned off, or it was set by hand) used to
// stay forever. The categorized transactions no rule matches are listed, and
// re-applying clears the ones the user does not keep. Also: how many
// transactions each rule would classify now.
import 'package:drift/drift.dart' hide isNull, isNotNull;
import 'package:drift/native.dart';
import 'package:finance_copilot/database/database.dart';
import 'package:finance_copilot/database/tables.dart';
import 'package:finance_copilot/services/classification/category_service.dart';
import 'package:finance_copilot/services/classification/rule_service.dart';
import 'package:finance_copilot/services/classification/transaction_classifier_service.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  late AppDatabase db;
  late RuleService rules;
  late TransactionClassifierService clf;
  late int acctA, acctB;
  late int utilities, fuel, groceries, otherIncome;

  setUp(() async {
    db = AppDatabase.forTesting(NativeDatabase.memory());
    rules = RuleService(db);
    clf = TransactionClassifierService(db);
    acctA = await db.into(db.accounts).insert(AccountsCompanion.insert(name: 'Main'));
    acctB = await db.into(db.accounts).insert(AccountsCompanion.insert(name: 'Card'));
    final cats = CategoryService(db);
    utilities = (await cats.getByKey('utilities'))!.id;
    fuel = (await cats.getByKey('carFuelTolls'))!.id;
    groceries = (await cats.getByKey('groceries'))!.id;
    otherIncome = (await cats.getByKey('otherIncome'))!.id;
  });
  tearDown(() => db.close());

  var day = 0;
  Future<int> tx(String desc, double amount, {int? categoryId, int? account}) {
    // A day each: no two rows pair up as a transfer or a no-op.
    final d = DateTime(2024, 1, 1).add(Duration(days: day++));
    final n = TransactionClassifierService.normalize(description: desc, amount: amount);
    return db
        .into(db.transactions)
        .insert(
          TransactionsCompanion.insert(
            accountId: account ?? acctA,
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

  Future<int?> categoryOf(int id) async => (await (db.select(db.transactions)..where((t) => t.id.equals(id))).getSingle()).categoryId;
  Future<String> keyOf(int id) async => (await (db.select(db.transactions)..where((t) => t.id.equals(id))).getSingle()).merchantKey!;

  group('categorizedWithoutRule', () {
    test('lists the categorized rows no active rule matches, by merchant and category, the biggest group first', () async {
      final enel1 = await tx('E-Distribuzione', -40, categoryId: fuel);
      final enel2 = await tx('E-Distribuzione', -50, categoryId: fuel);
      final opening = await tx('Opening balance', 900, categoryId: otherIncome);
      final tim = await tx('TIM', -30, categoryId: utilities);
      await tx('Unknown', -5); // uncategorized: nothing to keep or clear
      await rules.create(matchType: RuleMatchType.merchantKey, pattern: await keyOf(tim), categoryId: utilities);
      // Switched off: it gives nothing.
      await rules.create(matchType: RuleMatchType.contains, pattern: 'opening', categoryId: otherIncome, isActive: false);

      final groups = await clf.categorizedWithoutRule();
      expect(groups.map((g) => g.categoryId), [fuel, otherIncome]);
      expect(groups[0].ids.toSet(), {enel1, enel2});
      expect(groups[1].ids, [opening]);
      expect(groups.first.label, isNotEmpty);
    });

    test('rows the ledger explains (a transfer pair) are not listed', () async {
      final d = DateTime(2024, 6, 1);
      for (final (acct, amount) in [(acctA, -100.0), (acctB, 100.0)]) {
        await db
            .into(db.transactions)
            .insert(
              TransactionsCompanion.insert(
                accountId: acct,
                operationDate: d,
                valueDate: d,
                amount: amount,
                description: const Value('Giroconto'),
                categoryId: Value(groceries),
              ),
            );
      }
      expect(await clf.categorizedWithoutRule(), isEmpty);
    });

    test('one account only, when asked', () async {
      await tx('E-Distribuzione', -40, categoryId: fuel);
      final card = await tx('E-Distribuzione', -50, categoryId: fuel, account: acctB);
      final groups = await clf.categorizedWithoutRule(accountId: acctB);
      expect([for (final g in groups) ...g.ids], [card]);
    });
  });

  group('reapplyAll', () {
    test('clears the rows it is given that no rule matches, keeps the others, applies every rule', () async {
      final cleared = await tx('E-Distribuzione', -40, categoryId: fuel);
      final kept = await tx('Opening balance', 900, categoryId: otherIncome);
      final tim = await tx('TIM', -30, categoryId: groceries);
      final timRule = await rules.create(matchType: RuleMatchType.merchantKey, pattern: await keyOf(tim), categoryId: utilities);
      expect(timRule, isPositive);

      final r = await clf.reapplyAll(clearUnmatched: {cleared, tim});
      expect(await categoryOf(cleared), isNull);
      expect(await categoryOf(kept), otherIncome, reason: 'kept: not in the set');
      expect(await categoryOf(tim), utilities, reason: 'a rule matches it: the rule wins, never cleared');
      expect((r.cleared, r.viaRules, r.changed, r.uncategorizedAfter), (1, 1, 2, 1));
    });

    test('nothing to clear: the same as re-applying to everything', () async {
      final kept = await tx('Opening balance', 900, categoryId: otherIncome);
      final r = await clf.reapplyAll();
      expect(await categoryOf(kept), otherIncome);
      expect(r.cleared, 0);
    });

    test('a deleted rule: its rows are listed, and cleared once the user does not keep them', () async {
      final a = await tx('E-Distribuzione', -40);
      final b = await tx('E-Distribuzione', -50);
      final id = await rules.create(matchType: RuleMatchType.merchantKey, pattern: await keyOf(a), categoryId: fuel);
      await clf.classifyAll();
      expect([await categoryOf(a), await categoryOf(b)], [fuel, fuel]);

      await rules.delete(id);
      final groups = await clf.categorizedWithoutRule();
      expect(groups.single.ids.toSet(), {a, b});
      await clf.reapplyAll(clearUnmatched: groups.single.ids.toSet());
      expect([await categoryOf(a), await categoryOf(b)], [null, null]);
    });
  });

  group('coverageOf', () {
    test('counts, per rule, the rows it is the first match of: a rule the ones before take everything from covers none', () async {
      final t1 = await tx('TIM', -30);
      await tx('TIM', -35);
      await tx('Esselunga', -20, categoryId: groceries);
      final wide = await rules.create(matchType: RuleMatchType.merchantKey, pattern: await keyOf(t1), categoryId: utilities);
      final shadowed = await rules.create(
        matchType: RuleMatchType.merchantKey,
        pattern: await keyOf(t1),
        categoryId: groceries,
        direction: RuleDirection.outflow,
      );
      final grocery = await rules.create(matchType: RuleMatchType.contains, pattern: 'esselunga', categoryId: groceries);
      final off = await rules.create(matchType: RuleMatchType.contains, pattern: 'tim', categoryId: groceries, isActive: false);

      final coverage = TransactionClassifierService.coverageOf(await clf.loadLedger(), await rules.activeRuleSet());
      expect(coverage[wide], 2);
      expect(coverage[grocery], 1, reason: 'categorized rows count too: what a re-apply would give them');
      expect(coverage.containsKey(shadowed), isFalse);
      expect(coverage.containsKey(off), isFalse);
    });
  });
}
