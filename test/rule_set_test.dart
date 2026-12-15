// RuleSet finds, for any row, the same rule a test of every rule in
// evaluation order finds: the first active one that matches. Its index only
// skips rules that cannot match (a merchant rule of another key, an entry-type
// rule of another type).
import 'dart:math';

import 'package:finance_copilot/database/database.dart';
import 'package:finance_copilot/database/tables.dart';
import 'package:finance_copilot/services/classification/rule_service.dart';
import 'package:flutter_test/flutter_test.dart';

AutoCategorizationRule _rule(
  int id,
  RuleMatchType type,
  String pattern, {
  int category = 1,
  bool active = true,
  int? account,
  RuleDirection direction = RuleDirection.any,
  double? min,
  double? max,
}) => AutoCategorizationRule(
  id: id,
  pattern: RuleService.normalizePattern(type, pattern),
  categoryId: category,
  priority: id,
  isActive: active,
  createdAt: DateTime(2024),
  matchType: type,
  accountId: account,
  direction: direction,
  amountMin: min,
  amountMax: max,
);

CompiledRule? _byScan(List<CompiledRule> rules, RuleInput t) {
  for (final r in rules) {
    if (r.matches(t)) return r;
  }
  return null;
}

void main() {
  test('the first matching rule decides, across match types', () {
    final rules = RuleSet([
      CompiledRule(_rule(1, RuleMatchType.contains, 'amazon prime', category: 10)),
      CompiledRule(_rule(2, RuleMatchType.merchantKey, 'AMAZON', category: 20)),
      CompiledRule(_rule(3, RuleMatchType.entryKind, BankEntryKind.cardPayment.name, category: 30)),
      CompiledRule(_rule(4, RuleMatchType.regex, r'amaz.n', category: 40)),
    ]);
    RuleInput row(String desc, {String? key, BankEntryKind? kind}) =>
        RuleInput(accountId: 1, amount: -10, description: desc, merchantKey: key, entryKind: kind);

    expect(rules.firstMatch(row('AMAZON PRIME video', key: 'AMAZON', kind: BankEntryKind.cardPayment))?.categoryId, 10);
    expect(rules.firstMatch(row('Amazon EU', key: 'AMAZON', kind: BankEntryKind.cardPayment))?.categoryId, 20);
    expect(rules.firstMatch(row('Amazon EU', key: 'AMAZONEU', kind: BankEntryKind.cardPayment))?.categoryId, 30);
    expect(rules.firstMatch(row('Amazon EU', key: 'AMAZONEU'))?.categoryId, 40);
    expect(rules.firstMatch(row('Esselunga', key: 'ESSELUNGA')), isNull);
  });

  test('a merchant or entry-type rule late in the order still loses to an earlier text rule', () {
    final rules = RuleSet([
      CompiledRule(_rule(1, RuleMatchType.regex, r'^pagamento', category: 10)),
      CompiledRule(_rule(2, RuleMatchType.merchantKey, 'TIM', category: 20)),
      CompiledRule(_rule(3, RuleMatchType.entryKind, BankEntryKind.directDebit.name, category: 30)),
    ]);
    const t = RuleInput(accountId: 1, amount: -30, description: 'Pagamento TIM', merchantKey: 'TIM', entryKind: BankEntryKind.directDebit);
    expect(rules.firstMatch(t)?.rule.id, 1);
  });

  test('scope and bounds count: a candidate that fails them gives way to the next', () {
    final rules = RuleSet([
      CompiledRule(_rule(1, RuleMatchType.merchantKey, 'TIM', category: 10, account: 2)),
      CompiledRule(_rule(2, RuleMatchType.merchantKey, 'TIM', category: 20, direction: RuleDirection.inflow)),
      CompiledRule(_rule(3, RuleMatchType.merchantKey, 'TIM', category: 30, min: 100)),
      CompiledRule(_rule(4, RuleMatchType.merchantKey, 'TIM', category: 40)),
    ]);
    expect(rules.firstMatch(const RuleInput(accountId: 1, amount: -30, description: 'x', merchantKey: 'TIM'))?.categoryId, 40);
    expect(rules.firstMatch(const RuleInput(accountId: 2, amount: -30, description: 'x', merchantKey: 'TIM'))?.categoryId, 10);
    expect(rules.firstMatch(const RuleInput(accountId: 1, amount: 30, description: 'x', merchantKey: 'TIM'))?.categoryId, 20);
    expect(rules.firstMatch(const RuleInput(accountId: 1, amount: -300, description: 'x', merchantKey: 'TIM'))?.categoryId, 30);
  });

  test('active() keeps only the rules switched on, in the order given', () {
    final set = RuleSet.active([
      _rule(1, RuleMatchType.merchantKey, 'TIM', category: 10, active: false),
      _rule(2, RuleMatchType.merchantKey, 'TIM', category: 20),
      _rule(3, RuleMatchType.contains, 'tim', category: 30),
    ]);
    expect(set.rules.map((r) => r.rule.id), [2, 3]);
    expect(set.firstMatch(const RuleInput(accountId: 1, amount: -5, description: 'tim', merchantKey: 'TIM'))?.categoryId, 20);
  });

  test('an invalid regex matches nothing, wherever it sits', () {
    final rules = RuleSet([
      CompiledRule(_rule(1, RuleMatchType.regex, '(unclosed', category: 10)),
      CompiledRule(_rule(2, RuleMatchType.contains, 'unclosed', category: 20)),
    ]);
    expect(rules.firstMatch(const RuleInput(accountId: 1, amount: -5, description: '(unclosed'))?.categoryId, 20);
  });

  for (final seed in [11, 12, 13, 14]) {
    test('generated rules and rows: the same rule as testing every rule in order (seed $seed)', () {
      final rnd = Random(seed);
      const keys = ['TIM', 'NETFLIX', 'AMAZON', 'ESSELUNGA', 'COOP'];
      const words = ['tim', 'netflix', 'amaz', 'esse', 'coop', 'pagamento', 'sdd'];
      final all = <AutoCategorizationRule>[];
      for (var i = 1; i <= 60; i++) {
        final type = RuleMatchType.values[rnd.nextInt(RuleMatchType.values.length)];
        final pattern = switch (type) {
          RuleMatchType.merchantKey => keys[rnd.nextInt(keys.length)],
          RuleMatchType.contains => words[rnd.nextInt(words.length)],
          RuleMatchType.regex => '${words[rnd.nextInt(words.length)]}.*\\d',
          RuleMatchType.entryKind => BankEntryKind.values[rnd.nextInt(BankEntryKind.values.length)].name,
        };
        final min = rnd.nextInt(5) == 0 ? rnd.nextInt(80).toDouble() : null;
        all.add(
          _rule(
            i,
            type,
            pattern,
            category: 1 + rnd.nextInt(8),
            active: rnd.nextInt(5) != 0,
            account: rnd.nextInt(4) == 0 ? 1 + rnd.nextInt(2) : null,
            direction: RuleDirection.values[rnd.nextInt(RuleDirection.values.length)],
            min: min,
            max: rnd.nextInt(5) == 0 ? (min ?? 0) + rnd.nextInt(100) : null,
          ),
        );
      }
      final active = [
        for (final r in all)
          if (r.isActive) CompiledRule(r),
      ];
      final set = RuleSet.active(all);
      var matched = 0;
      for (var i = 0; i < 500; i++) {
        final t = RuleInput(
          accountId: 1 + rnd.nextInt(2),
          amount: (rnd.nextBool() ? -1 : 1) * rnd.nextInt(150).toDouble(),
          description: '${words[rnd.nextInt(words.length)]} ${rnd.nextInt(10)} ${words[rnd.nextInt(words.length)]}',
          descriptionFull: rnd.nextBool() ? null : words[rnd.nextInt(words.length)],
          merchantKey: rnd.nextInt(6) == 0 ? null : keys[rnd.nextInt(keys.length)],
          entryKind: rnd.nextInt(6) == 0 ? null : BankEntryKind.values[rnd.nextInt(BankEntryKind.values.length)],
        );
        final expected = _byScan(active, t);
        if (expected != null) matched++;
        expect(set.firstMatch(t)?.rule.id, expected?.rule.id, reason: 'row $i: ${t.description} key=${t.merchantKey} kind=${t.entryKind}');
      }
      expect(matched, greaterThan(200), reason: 'rows the rules mostly match');
    });
  }
}
