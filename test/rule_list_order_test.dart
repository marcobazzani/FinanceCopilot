// The rules list: what a search finds, the orders it can be sorted in, and
// where a rule dragged in a searched list lands in the order of application.
import 'package:finance_copilot/database/database.dart';
import 'package:finance_copilot/database/tables.dart';
import 'package:finance_copilot/ui/screens/classification/rule_list_order.dart';
import 'package:flutter_test/flutter_test.dart';

AutoCategorizationRule _rule(
  int id,
  String pattern, {
  RuleMatchType type = RuleMatchType.merchantKey,
  int category = 1,
  bool active = true,
  int? account,
}) => AutoCategorizationRule(
  id: id,
  pattern: pattern,
  categoryId: category,
  priority: id,
  isActive: active,
  createdAt: DateTime(2024),
  matchType: type,
  accountId: account,
  direction: RuleDirection.any,
);

void main() {
  const categories = {1: 'Utilities', 2: 'Groceries', 3: 'Subscriptions'};
  const accounts = {7: 'Credit card'};
  RuleLabels labels(AutoCategorizationRule r) => (
    pattern: r.matchType == RuleMatchType.entryKind ? 'Direct debit' : r.pattern,
    category: categories[r.categoryId]!,
    account: accounts[r.accountId],
  );

  final rules = [
    _rule(1, 'TIM', category: 1),
    _rule(2, 'EDISTRIBUZIONE', category: 1),
    _rule(3, 'esselunga', type: RuleMatchType.contains, category: 2, account: 7),
    _rule(4, BankEntryKind.directDebit.name, type: RuleMatchType.entryKind, category: 3),
    _rule(5, 'NETFLIX', category: 3, active: false),
    _rule(6, 'AMAZON', category: 2),
  ];
  List<int> ids(List<AutoCategorizationRule> list) => [for (final r in list) r.id];
  List<int> show(String query, [RuleSort sort = RuleSort.application, Map<int, int> coverage = const {}]) =>
      ids(shownRules(rules, query: query, sort: sort, labels: labels, coverage: coverage));

  group('search', () {
    test('an empty query shows every rule, in the order of application', () {
      expect(show(''), [1, 2, 3, 4, 5, 6]);
      expect(show('   '), [1, 2, 3, 4, 5, 6]);
    });

    test('finds by pattern, category, account and entry type, ignoring case', () {
      expect(show('tim'), [1]);
      expect(show('GROCER'), [3, 6]);
      expect(show('credit'), [3]);
      expect(show('debit'), [4], reason: 'an entry-type rule by the name of its type');
    });

    test('a merchant pattern is found by the letters and digits of the query alone', () {
      expect(show('e-distrib'), [2]);
      expect(show('e distribuzione'), [2]);
    });

    test('a query nothing matches shows nothing', () {
      expect(show('zzz'), isEmpty);
    });
  });

  group('sort', () {
    test('by pattern, A to Z', () {
      expect(show('', RuleSort.pattern), [6, 4, 2, 3, 5, 1]);
    });

    test('by category, then pattern', () {
      expect(show('', RuleSort.category), [6, 3, 4, 5, 2, 1]);
    });

    test('by the transactions covered, fewest first; a rule turned off last', () {
      expect(show('', RuleSort.coverage, {1: 40, 2: 3, 4: 3, 6: 12}), [3, 2, 4, 6, 1, 5]);
    });

    test('a search and a sort together', () {
      expect(show('groceries', RuleSort.pattern), [6, 3]);
    });
  });

  group('moveWithin', () {
    const all = [1, 2, 3, 4, 5, 6];

    test('without a search: a plain move', () {
      expect(moveWithin(all, all, 0, 2), [2, 3, 1, 4, 5, 6]);
      expect(moveWithin(all, all, 5, 0), [6, 1, 2, 3, 4, 5]);
      expect(moveWithin(all, all, 0, 5), [2, 3, 4, 5, 6, 1]);
    });

    test('in a searched list: right before the rule it now precedes', () {
      // Shown: 2, 4, 6. The 6 dragged above the 4 lands right before it.
      expect(moveWithin(all, [2, 4, 6], 2, 1), [1, 2, 3, 6, 4, 5]);
      // The 6 dragged on top lands right before the 2, not at the very top.
      expect(moveWithin(all, [2, 4, 6], 2, 0), [1, 6, 2, 3, 4, 5]);
    });

    test('in a searched list: dragged to the end, right after the last one shown', () {
      expect(moveWithin(all, [2, 4, 6], 0, 2), [1, 3, 4, 5, 6, 2]);
      expect(moveWithin(all, [2, 4, 5], 0, 2), [1, 3, 4, 5, 2, 6]);
    });

    test('a single rule shown has nowhere to go', () {
      expect(moveWithin(all, [4], 0, 0), all);
    });
  });
}
