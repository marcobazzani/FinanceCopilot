// classifyAll gives every row the category of the first active rule, in
// evaluation order, that matches it — whatever the mix of match types, scopes
// and bounds. Pinned against a plain scan of every rule, over a generated
// ledger, so that a faster lookup of the matching rules cannot change a
// single category.
import 'dart:math';

import 'package:drift/drift.dart' hide isNull, isNotNull;
import 'package:drift/native.dart';
import 'package:finance_copilot/database/database.dart';
import 'package:finance_copilot/database/tables.dart';
import 'package:finance_copilot/services/classification/rule_service.dart';
import 'package:finance_copilot/services/classification/transaction_classifier_service.dart';
import 'package:flutter_test/flutter_test.dart';

const _merchants = ['ESSELUNGA', 'COOP', 'AMAZON', 'AMAZONMKTP', 'TIM', 'NETFLIX', 'BAR SPORT', 'ENEL'];
const _kinds = [BankEntryKind.cardPayment, BankEntryKind.directDebit, BankEntryKind.transfer, BankEntryKind.fee];

void main() {
  late AppDatabase db;
  late RuleService rules;
  late TransactionClassifierService clf;
  late List<int> accounts;
  late List<int> categories;

  setUp(() async {
    db = AppDatabase.forTesting(NativeDatabase.memory());
    rules = RuleService(db);
    clf = TransactionClassifierService(db);
    accounts = [
      for (final name in ['Main', 'Card']) await db.into(db.accounts).insert(AccountsCompanion.insert(name: name)),
    ];
    categories = (await db.select(db.categories).get()).map((c) => c.id).take(6).toList();
  });
  tearDown(() => db.close());

  /// A generated ledger and rule set: every match type, direction, account
  /// scope and amount bound, an invalid regex and inactive rules, rules
  /// shadowing each other. Each row on its own day, so that none pairs up as
  /// a transfer or a no-op and every row takes part.
  Future<void> generate(Random rnd, {required bool someCategorized}) async {
    for (var i = 0; i < 140; i++) {
      final merchant = _merchants[rnd.nextInt(_merchants.length)];
      final day = DateTime(2024, 1, 1).add(Duration(days: i));
      final amount = (rnd.nextBool() ? -1 : 1) * (1 + rnd.nextInt(400)).toDouble();
      await db
          .into(db.transactions)
          .insert(
            TransactionsCompanion.insert(
              accountId: accounts[rnd.nextInt(accounts.length)],
              operationDate: day,
              valueDate: day,
              amount: amount,
              description: Value('pagamento $merchant ${rnd.nextInt(90)}'),
              descriptionFull: Value(rnd.nextBool() ? null : 'ref ${merchant.toLowerCase()} milano'),
              merchantKey: Value(rnd.nextInt(10) == 0 ? null : merchant.replaceAll(' ', '')),
              entryKind: Value(rnd.nextInt(5) == 0 ? null : _kinds[rnd.nextInt(_kinds.length)]),
              categoryId: Value(someCategorized && rnd.nextInt(3) == 0 ? categories[rnd.nextInt(categories.length)] : null),
            ),
          );
    }
    for (var i = 0; i < 40; i++) {
      final type = RuleMatchType.values[rnd.nextInt(RuleMatchType.values.length)];
      final merchant = _merchants[rnd.nextInt(_merchants.length)];
      final pattern = switch (type) {
        RuleMatchType.merchantKey => merchant.replaceAll(' ', ''),
        RuleMatchType.contains => merchant.toLowerCase().substring(0, 3),
        RuleMatchType.regex => '${merchant.toLowerCase().substring(0, 2)}.*(milano|[0-4]\\d)',
        RuleMatchType.entryKind => _kinds[rnd.nextInt(_kinds.length)].name,
      };
      final min = rnd.nextInt(4) == 0 ? (50 + rnd.nextInt(100)).toDouble() : null;
      await db
          .into(db.autoCategorizationRules)
          .insert(
            AutoCategorizationRulesCompanion.insert(
              pattern: pattern,
              categoryId: categories[rnd.nextInt(categories.length)],
              matchType: Value(type),
              accountId: Value(rnd.nextInt(4) == 0 ? accounts[rnd.nextInt(accounts.length)] : null),
              direction: Value(RuleDirection.values[rnd.nextInt(RuleDirection.values.length)]),
              amountMin: Value(min),
              amountMax: Value(rnd.nextInt(4) == 0 ? (min ?? 0) + 100 + rnd.nextInt(200) : null),
              priority: Value(rnd.nextInt(30)),
              isActive: Value(rnd.nextInt(6) != 0),
            ),
          );
    }
    // Never compiles: it must match nothing, wherever it sits.
    await db
        .into(db.autoCategorizationRules)
        .insert(
          AutoCategorizationRulesCompanion.insert(
            pattern: '(unclosed',
            categoryId: categories.first,
            matchType: const Value(RuleMatchType.regex),
            priority: const Value(0),
          ),
        );
  }

  /// The category of the first active rule matching [t], by testing every
  /// rule in evaluation order.
  int? firstMatchByScan(List<CompiledRule> active, Transaction t) {
    for (final r in active) {
      if (r.matches(RuleInput.of(t))) return r.categoryId;
    }
    return null;
  }

  for (final seed in [1, 2, 3]) {
    test('re-applying to everything: each row takes the first matching rule\'s category (seed $seed)', () async {
      await generate(Random(seed), someCategorized: true);
      final before = {for (final t in await db.select(db.transactions).get()) t.id: t};
      final active = await rules.compileActive();
      expect(before.values.where((t) => firstMatchByScan(active, t) != null).length, greaterThan(60), reason: 'a ledger the rules mostly match');
      await clf.classifyAll(overwrite: true);
      for (final t in await db.select(db.transactions).get()) {
        final expected = firstMatchByScan(active, before[t.id]!) ?? before[t.id]!.categoryId;
        expect(t.categoryId, expected, reason: 'row ${t.id}: "${t.description}"');
      }
    });

    test('applying to the uncategorized: only they change, each to the first matching rule\'s category (seed $seed)', () async {
      await generate(Random(seed), someCategorized: true);
      final before = {for (final t in await db.select(db.transactions).get()) t.id: t};
      final active = await rules.compileActive();
      await clf.classifyAll();
      for (final t in await db.select(db.transactions).get()) {
        final was = before[t.id]!;
        final expected = was.categoryId ?? firstMatchByScan(active, was);
        expect(t.categoryId, expected, reason: 'row ${t.id}: "${t.description}"');
      }
    });
  }
}
