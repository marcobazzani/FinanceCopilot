import 'package:finance_copilot/database/database.dart';
import 'package:finance_copilot/services/classification/spending_by_category.dart';

/// Role of a node in the yearly cash-flow Sankey.
enum CashFlowNodeKind {
  /// The year's income (Income records, same figure as the yearly chart).
  income,

  /// Refunds received in the ledger (money back for something spent).
  refunds,

  /// Refunds that came in the period for expenses of another period: those
  /// expenses count net where they were spent.
  refundsForOtherPeriods,

  /// Ledger spending the yearly figures and refunds do not explain: money
  /// that came in without an Income record.
  untrackedIncome,

  /// Savings went down in the year: the drop funded part of the expenses.
  fromSavings,

  /// Everything available in the year: income plus what came out of savings.
  total,
  essential,
  discretionary,

  /// Ledger spending without a category: tracked, not yet classified.
  uncategorized,

  /// What a spread saving plan set aside in the year (the ledger's "Saving
  /// for X" rows): tracked spending, one node per plan.
  savingPlan,

  /// Expenses the ledger does not contain at all (cash, accounts never
  /// imported): yearly expenses − ledger spending.
  untrackedExpenses,

  /// Savings went up in the year.
  saved,

  /// Expenses of the period whose refund came in another period: they count
  /// net in their categories, but the money left in this period.
  refundedInOtherPeriods,

  /// An expense category (categorized ledger spending).
  expense,
}

class CashFlowNode {
  final String id;
  final CashFlowNodeKind kind;

  /// Column, left to right: 0 sources, 1 total, 2 groups, 3 expense categories.
  final int layer;
  final double value;
  final int? categoryId;

  /// The spread event a [CashFlowNodeKind.savingPlan] node stands for.
  final String? eventName;
  const CashFlowNode({required this.id, required this.kind, required this.layer, required this.value, this.categoryId, this.eventName});

  @override
  String toString() => '$id=$value';
}

class CashFlowLink {
  final String from;
  final String to;
  final double value;
  const CashFlowLink(this.from, this.to, this.value);

  @override
  String toString() => '$from->$to=$value';
}

/// One year — or one month of it — of cash flow as a Sankey graph:
/// income (+ refunds, + untracked income, + from savings) → available → essential /
/// discretionary / saving plans / uncategorized / untracked expenses / saved →
/// expense categories.
///
/// [income], [savings] and [expenses] are the period's Income/Expense/Savings
/// figures (expenses = income − savings), so both charts always agree. The
/// ledger splits the expenses into categorized, saving-plan and uncategorized
/// spending (tracked all three), and the gap between ledger spending and the
/// period's expenses is always shown explicitly, never spread or dropped:
/// ledger < expenses → the rest is "untracked expenses" (not in the ledger);
/// ledger > expenses → the excess is "untracked income" (money spent that no
/// Income record accounts for).
class CashFlowSankey {
  /// In layer order; within a layer, top to bottom.
  final List<CashFlowNode> nodes;
  final List<CashFlowLink> links;
  final double income;
  final double savings;

  /// Categorized ledger spending of the year (named categories only).
  final double categorized;

  /// Ledger spending of the year without a category.
  final double uncategorized;

  /// What the spread saving plans set aside in the year: the ledger's "Saving
  /// for X" rows. The yearly savings already went down by them.
  final double savingPlans;

  /// Refunds received in the ledger in the year.
  final double refunds;

  /// What the period's expenses got back in another period, and what came
  /// back in this one for other periods' expenses (see
  /// [SpendingPeriod.refundedInOtherPeriods]).
  final double refundedInOtherPeriods;
  final double refundsForOtherPeriods;

  const CashFlowSankey({
    required this.nodes,
    required this.links,
    required this.income,
    required this.savings,
    required this.categorized,
    required this.uncategorized,
    this.savingPlans = 0,
    this.refunds = 0,
    this.refundedInOtherPeriods = 0,
    this.refundsForOtherPeriods = 0,
  });

  /// All spending the ledger holds for the year.
  double get ledgerSpending => categorized + uncategorized + savingPlans;

  double get expenses => income - savings;

  /// Ledger spending above the yearly expenses.
  double get untrackedIncome => _gap > 0 ? _gap : 0;

  /// Ledger spending not covered by the yearly expenses plus refunds
  /// received (spending is gross; the yearly expenses are net of refunds,
  /// which land in savings). The refunds linked to expenses of another
  /// period move money between the two: here they are what this period's
  /// expenses got back elsewhere (money that left here) and what came here
  /// for other periods. Positive = untracked income, negative = untracked
  /// expenses.
  double get _gap => ledgerSpending + refundedInOtherPeriods - refunds - refundsForOtherPeriods - expenses;

  /// Yearly expenses the ledger does not contain.
  double get untrackedExpenses => _gap < 0 ? -_gap : 0;
  bool get isEmpty => nodes.isEmpty;

  /// Share of income saved; null without income (same as the yearly chart's
  /// definition, which only reports it when income > 0).
  double? get savingsRate => income > 0 ? savings / income : null;

  /// The value every column is measured against (the total node).
  double get scaleTotal => income + refunds + refundsForOtherPeriods + untrackedIncome + (savings < 0 ? -savings : 0);
}

const _eps = 0.005;

String cashFlowExpenseNodeId(int categoryId) => 'out:$categoryId';

String cashFlowSavingPlanNodeId(int eventId) => 'plan:$eventId';

/// [income] and [savings] come from the Income/Expense/Savings bucket of
/// [year] — of its [month] (1–12), when given; [spending] supplies the
/// category split of that period's expenses and its spread saving plans.
///
/// Refunds received come from two sources that never hold the same money:
/// [recordedRefunds] (refund Income records — e.g. the part of a pay slip
/// that reimburses expenses, booked in the ledger inside the salary row) and
/// the ledger's refund inflows ([SpendingPeriod.refunds]). Both land in
/// savings, so both explain spending the period's expenses net out.
CashFlowSankey buildCashFlowSankey({
  required int year,
  int? month,
  required double income,
  required double savings,
  double recordedRefunds = 0,
  required SpendingByCategoryData spending,
  required Map<int, Category> categories,
}) => buildCashFlowSankeyFor(
  period: spending.period(year, month),
  income: income,
  savings: savings,
  recordedRefunds: recordedRefunds,
  categories: categories,
);

/// [buildCashFlowSankey] over any [period] of spending, e.g. several months
/// summed ([SpendingByCategoryData.sumOfMonths]); [income], [savings] and
/// [recordedRefunds] are the same periods' figures.
CashFlowSankey buildCashFlowSankeyFor({
  required SpendingPeriod period,
  required double income,
  required double savings,
  double recordedRefunds = 0,
  required Map<int, Category> categories,
}) {
  final named =
      <MapEntry<int, double>>[
        for (final e in period.byCategory.entries)
          if (e.key != null && e.value >= _eps) MapEntry(e.key!, e.value),
      ]..sort((a, b) {
        final c = b.value.compareTo(a.value);
        return c != 0 ? c : a.key.compareTo(b.key);
      });
  final categorized = named.fold(0.0, (a, e) => a + e.value);
  final uncategorized = period.amount(null);
  final plans = [
    for (final p in period.savingPlans)
      if (p.amount >= _eps) p,
  ];
  final savingPlans = plans.fold(0.0, (a, p) => a + p.amount);
  final refunds = period.refunds + recordedRefunds;
  final refundedElsewhere = period.refundedInOtherPeriods;
  final forElsewhere = period.refundsForOtherPeriods;
  final expenses = income - savings;

  CashFlowSankey result(List<CashFlowNode> nodes, List<CashFlowLink> links) => CashFlowSankey(
    nodes: nodes,
    links: links,
    income: income,
    savings: savings,
    categorized: categorized,
    uncategorized: uncategorized,
    savingPlans: savingPlans,
    refunds: refunds,
    refundedInOtherPeriods: refundedElsewhere,
    refundsForOtherPeriods: forElsewhere,
  );

  if (income.abs() < _eps && savings.abs() < _eps && categorized + uncategorized + savingPlans + refundedElsewhere < _eps) {
    return result(const [], const []);
  }
  // Balance: income + refunds + refunds for other periods + untracked
  // income (+ from savings) = ledger spending + refunded in other periods +
  // saved + untracked expenses.
  final untrackedIncome = categorized + uncategorized + savingPlans + refundedElsewhere - refunds - forElsewhere - expenses;

  final nodes = <CashFlowNode>[];
  final links = <CashFlowLink>[];
  const total = 'total';

  // Layer 0: sources.
  if (income >= _eps) {
    nodes.add(CashFlowNode(id: 'income', kind: CashFlowNodeKind.income, layer: 0, value: income));
    links.add(CashFlowLink('income', total, income));
  }
  if (refunds >= _eps) {
    nodes.add(CashFlowNode(id: 'refunds', kind: CashFlowNodeKind.refunds, layer: 0, value: refunds));
    links.add(CashFlowLink('refunds', total, refunds));
  }
  if (forElsewhere >= _eps) {
    nodes.add(CashFlowNode(id: 'refundsForOtherPeriods', kind: CashFlowNodeKind.refundsForOtherPeriods, layer: 0, value: forElsewhere));
    links.add(CashFlowLink('refundsForOtherPeriods', total, forElsewhere));
  }
  if (untrackedIncome >= _eps) {
    nodes.add(CashFlowNode(id: 'untrackedIncome', kind: CashFlowNodeKind.untrackedIncome, layer: 0, value: untrackedIncome));
    links.add(CashFlowLink('untrackedIncome', total, untrackedIncome));
  }
  if (savings <= -_eps) {
    nodes.add(CashFlowNode(id: 'fromSavings', kind: CashFlowNodeKind.fromSavings, layer: 0, value: -savings));
    links.add(CashFlowLink('fromSavings', total, -savings));
  }

  // Layer 1: total.
  final available =
      income +
      (refunds >= _eps ? refunds : 0) +
      (forElsewhere >= _eps ? forElsewhere : 0) +
      (untrackedIncome > 0 ? untrackedIncome : 0) +
      (savings < 0 ? -savings : 0);
  nodes.add(CashFlowNode(id: total, kind: CashFlowNodeKind.total, layer: 1, value: available));

  // Layers 2-3: where it went.
  final categoryNodes = <CashFlowNode>[];
  void group(String id, CashFlowNodeKind kind, List<MapEntry<int, double>> cats) {
    if (cats.isEmpty) return;
    final sum = cats.fold(0.0, (a, e) => a + e.value);
    nodes.add(CashFlowNode(id: id, kind: kind, layer: 2, value: sum));
    links.add(CashFlowLink(total, id, sum));
    for (final e in cats) {
      final cid = cashFlowExpenseNodeId(e.key);
      categoryNodes.add(CashFlowNode(id: cid, kind: CashFlowNodeKind.expense, layer: 3, value: e.value, categoryId: e.key));
      links.add(CashFlowLink(id, cid, e.value));
    }
  }

  group('grp:essential', CashFlowNodeKind.essential, [
    for (final e in named)
      if (categories[e.key]?.isEssential == true) e,
  ]);
  group('grp:discretionary', CashFlowNodeKind.discretionary, [
    for (final e in named)
      if (categories[e.key]?.isEssential != true) e,
  ]);
  for (final p in plans) {
    final id = cashFlowSavingPlanNodeId(p.eventId);
    nodes.add(CashFlowNode(id: id, kind: CashFlowNodeKind.savingPlan, layer: 2, value: p.amount, eventName: p.name));
    links.add(CashFlowLink(total, id, p.amount));
  }
  if (uncategorized >= _eps) {
    nodes.add(CashFlowNode(id: 'grp:uncategorized', kind: CashFlowNodeKind.uncategorized, layer: 2, value: uncategorized));
    links.add(CashFlowLink(total, 'grp:uncategorized', uncategorized));
  }
  if (refundedElsewhere >= _eps) {
    nodes.add(CashFlowNode(id: 'refundedInOtherPeriods', kind: CashFlowNodeKind.refundedInOtherPeriods, layer: 2, value: refundedElsewhere));
    links.add(CashFlowLink(total, 'refundedInOtherPeriods', refundedElsewhere));
  }
  if (-untrackedIncome >= _eps) {
    nodes.add(CashFlowNode(id: 'grp:untracked', kind: CashFlowNodeKind.untrackedExpenses, layer: 2, value: -untrackedIncome));
    links.add(CashFlowLink(total, 'grp:untracked', -untrackedIncome));
  }
  if (savings >= _eps) {
    nodes.add(CashFlowNode(id: 'saved', kind: CashFlowNodeKind.saved, layer: 2, value: savings));
    links.add(CashFlowLink(total, 'saved', savings));
  }
  nodes.addAll(categoryNodes);
  return result(nodes, links);
}
