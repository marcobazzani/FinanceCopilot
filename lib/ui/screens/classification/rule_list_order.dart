import 'package:finance_copilot/database/database.dart';
import 'package:finance_copilot/database/tables.dart';

/// How the rules list is ordered.
enum RuleSort {
  /// The order the rules are tried in: the first that matches decides. The
  /// only order a rule can be dragged in.
  application,

  /// By pattern, A to Z.
  pattern,

  /// By category, then pattern.
  category,

  /// The rules that would classify the fewest transactions first: those
  /// that classify none (they match nothing, or rules before them take all
  /// their transactions) on top. Rules turned off come last.
  coverage,
}

/// What a rule is searched and sorted by, as the list shows it: its pattern
/// (an entry type by its name), its category's name and its account's.
typedef RuleLabels = ({String pattern, String category, String? account});

/// The rules of [rules] (in evaluation order) that [query] finds, ordered by
/// [sort]. The query is looked for, ignoring case, in the pattern, the
/// category and the account; a merchant pattern is also found by the letters
/// and digits of the query alone ("e-distrib" finds EDISTRIBUZIONE).
/// [coverage]: see [RuleSort.coverage], a rule missing from it covers none.
List<AutoCategorizationRule> shownRules(
  List<AutoCategorizationRule> rules, {
  required String query,
  required RuleSort sort,
  required RuleLabels Function(AutoCategorizationRule rule) labels,
  Map<int, int> coverage = const {},
}) {
  final q = query.trim().toLowerCase();
  final key = _merchantKeyOf(q);
  final found = <({AutoCategorizationRule rule, int at, RuleLabels labels})>[];
  for (var i = 0; i < rules.length; i++) {
    final r = rules[i];
    final l = labels(r);
    final hit =
        q.isEmpty ||
        l.pattern.toLowerCase().contains(q) ||
        l.category.toLowerCase().contains(q) ||
        (l.account?.toLowerCase().contains(q) ?? false) ||
        (r.matchType == RuleMatchType.merchantKey && key.isNotEmpty && r.pattern.contains(key));
    if (hit) found.add((rule: r, at: i, labels: l));
  }
  int byText(String a, String b) => a.toLowerCase().compareTo(b.toLowerCase());
  switch (sort) {
    case RuleSort.application:
      break;
    case RuleSort.pattern:
      found.sort((a, b) {
        final c = byText(a.labels.pattern, b.labels.pattern);
        return c != 0 ? c : a.at.compareTo(b.at);
      });
    case RuleSort.category:
      found.sort((a, b) {
        var c = byText(a.labels.category, b.labels.category);
        if (c == 0) c = byText(a.labels.pattern, b.labels.pattern);
        return c != 0 ? c : a.at.compareTo(b.at);
      });
    case RuleSort.coverage:
      found.sort((a, b) {
        if (a.rule.isActive != b.rule.isActive) return a.rule.isActive ? -1 : 1;
        final c = (coverage[a.rule.id] ?? 0).compareTo(coverage[b.rule.id] ?? 0);
        return c != 0 ? c : a.at.compareTo(b.at);
      });
  }
  return [for (final f in found) f.rule];
}

/// The evaluation order [all] after a drag, in a list showing [shown] (some
/// of [all], in the same order), took the rule at [from] to [to] (its index
/// once taken out of the list): the rule lands right before the rule it now
/// precedes in [shown], or right after the one it now follows when it ends
/// the list. Without a search [shown] is [all]: a plain move.
List<int> moveWithin(List<int> all, List<int> shown, int from, int to) {
  final moved = shown[from];
  final rest = [...shown]..removeAt(from);
  if (rest.isEmpty) return all;
  final order = [...all]..remove(moved);
  if (to < rest.length) {
    order.insert(order.indexOf(rest[to]), moved);
  } else {
    order.insert(order.indexOf(rest.last) + 1, moved);
  }
  return order;
}

/// The letters and digits of [query], upper-cased: how a merchant key spells
/// a name.
String _merchantKeyOf(String query) {
  final out = StringBuffer();
  for (final ch in query.toUpperCase().runes) {
    if ((ch >= 0x30 && ch <= 0x39) || (ch >= 0x41 && ch <= 0x5A)) out.writeCharCode(ch);
  }
  return out.toString();
}
