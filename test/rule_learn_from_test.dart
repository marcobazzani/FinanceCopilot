// A rule learned from classifying a transaction is put where it decides that
// transaction: re-classifying a merchant used to add the new rule last, after
// the older rule that kept winning — re-applying the rules to everything then
// put every transaction back in the old category.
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
  late int acct;
  late int utilities, subscriptions, groceries;

  setUp(() async {
    db = AppDatabase.forTesting(NativeDatabase.memory());
    rules = RuleService(db);
    clf = TransactionClassifierService(db);
    acct = await db.into(db.accounts).insert(AccountsCompanion.insert(name: 'Main'));
    final cats = CategoryService(db);
    utilities = (await cats.getByKey('utilities'))!.id;
    subscriptions = (await cats.getByKey('subscriptionsEntertainment'))!.id;
    groceries = (await cats.getByKey('groceries'))!.id;
  });
  tearDown(() => db.close());

  Future<Transaction> tx(String desc, double amount, {int? categoryId, DateTime? date}) async {
    final d = date ?? DateTime(2024, 3, 10);
    final n = TransactionClassifierService.normalize(description: desc, amount: amount);
    final id = await db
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
    return (db.select(db.transactions)..where((t) => t.id.equals(id))).getSingle();
  }

  Future<int> rule(RuleMatchType type, String pattern, int categoryId, {RuleDirection direction = RuleDirection.any, bool active = true}) =>
      rules.create(matchType: type, pattern: pattern, categoryId: categoryId, direction: direction, isActive: active);

  Future<List<int>> order() async => [for (final r in await rules.getAll()) r.id];
  Future<int?> categoryOf(Transaction t) async => (await (db.select(db.transactions)..where((x) => x.id.equals(t.id))).getSingle()).categoryId;

  Future<LearnedRule> learn(Transaction t, String key, int categoryId, {RuleDirection direction = RuleDirection.outflow}) =>
      rules.learnFrom(RuleInput.of(t), matchType: RuleMatchType.merchantKey, pattern: key, categoryId: categoryId, direction: direction);

  test('no rule matches the transaction: the learned rule is created, last', () async {
    final other = await rule(RuleMatchType.contains, 'esselunga', groceries);
    final t = await tx('TIM', -30);
    final learned = await learn(t, t.merchantKey!, subscriptions);
    expect(learned.created, isTrue);
    expect(await order(), [other, learned.id]);
  });

  test('an older, wider rule gives it another category: the learned rule goes right before it, and wins a re-apply', () async {
    final first = await rule(RuleMatchType.contains, 'esselunga', groceries);
    final t = await tx('TIM', -30, categoryId: utilities);
    final old = await rule(RuleMatchType.merchantKey, t.merchantKey!, utilities);
    final last = await rule(RuleMatchType.contains, 'coop', groceries);

    final learned = await learn(t, t.merchantKey!, subscriptions);
    expect(learned.created, isTrue);
    expect(learned.previousOrder, isNull, reason: 'deleting a new rule is undo enough');
    expect(await order(), [first, learned.id, old, last]);
    expect((await rules.getById(old))!.categoryId, utilities, reason: 'the older rule keeps its inflows');

    await clf.reapplyAll();
    expect(await categoryOf(t), subscriptions);
  });

  test('same match, pattern and scope: the older rule takes the new category instead of a duplicate', () async {
    final t = await tx('TIM', -30, categoryId: utilities);
    final old = await rule(RuleMatchType.merchantKey, t.merchantKey!, utilities, direction: RuleDirection.outflow);

    final learned = await learn(t, t.merchantKey!, subscriptions);
    expect(learned.id, old);
    expect(learned.created, isFalse);
    expect(learned.previousCategoryId, utilities);
    expect(await order(), [old], reason: 'no duplicate');
    expect((await rules.getById(old))!.categoryId, subscriptions);
  });

  test('the same rule, shadowed further down, moves ahead instead of being duplicated', () async {
    final t = await tx('TIM', -30, categoryId: utilities);
    final old = await rule(RuleMatchType.merchantKey, t.merchantKey!, utilities);
    final between = await rule(RuleMatchType.contains, 'coop', groceries);
    final shadowed = await rule(RuleMatchType.merchantKey, t.merchantKey!, subscriptions, direction: RuleDirection.outflow);
    await clf.reapplyAll();
    expect(await categoryOf(t), utilities, reason: 'the older rule wins: the reported bug');

    final learned = await learn(t, t.merchantKey!, subscriptions);
    expect(learned.id, shadowed);
    expect(learned.created, isFalse);
    expect(learned.previousOrder, [old, between, shadowed]);
    expect(await order(), [shadowed, old, between]);

    await clf.reapplyAll();
    expect(await categoryOf(t), subscriptions);
  });

  test('the first matching rule already gives the chosen category: the learned rule only joins, last', () async {
    final t = await tx('TIM', -30);
    final wide = await rule(RuleMatchType.contains, 'tim', subscriptions);
    final learned = await learn(t, t.merchantKey!, subscriptions);
    expect(learned.created, isTrue);
    expect(await order(), [wide, learned.id]);
  });

  test('a learned rule that does not match the transaction is only created, last', () async {
    final t = await tx('TIM', -30, categoryId: utilities);
    final old = await rule(RuleMatchType.merchantKey, t.merchantKey!, utilities);
    final learned = await rules.learnFrom(RuleInput.of(t), matchType: RuleMatchType.contains, pattern: 'never there', categoryId: subscriptions);
    expect(learned.created, isTrue);
    expect(await order(), [old, learned.id]);
  });

  test('the same rule switched off ahead of the older one is switched back on, and decides', () async {
    final t = await tx('TIM', -30, categoryId: utilities);
    final off = await rule(RuleMatchType.merchantKey, t.merchantKey!, subscriptions, direction: RuleDirection.outflow, active: false);
    final old = await rule(RuleMatchType.merchantKey, t.merchantKey!, utilities);

    final learned = await learn(t, t.merchantKey!, subscriptions);
    expect(learned.id, off);
    expect(learned.created, isFalse);
    expect(learned.previousOrder, isNull, reason: 'nothing moved');
    expect(await order(), [off, old]);
    expect((await rules.getById(off))!.isActive, isTrue);
    await clf.reapplyAll();
    expect(await categoryOf(t), subscriptions);
  });
}
