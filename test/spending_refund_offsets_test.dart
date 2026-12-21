// An expense counts net of the refunds linked to it, where it was spent; a
// refund counts only for what is left of it. A refund that came in another
// period than its expense moves money between the two: the expense's period
// shows what came back elsewhere, the refund's period the refunds of other
// periods' expenses, so neither is mistaken for untracked money.
import 'package:finance_copilot/database/database.dart';
import 'package:finance_copilot/database/tables.dart';
import 'package:finance_copilot/services/classification/cash_flow_sankey.dart';
import 'package:finance_copilot/services/classification/ledger_roles.dart';
import 'package:finance_copilot/services/classification/spending_by_category.dart';
import 'package:finance_copilot/services/domain/adjustment_items.dart';
import 'package:finance_copilot/services/domain/expense_offsets.dart';
import 'package:flutter_test/flutter_test.dart';

Transaction _tx(int id, double amount, DateTime date, {int? categoryId, String currency = 'EUR'}) => Transaction(
  id: id,
  accountId: 1,
  operationDate: date,
  valueDate: date,
  amount: amount,
  description: 'tx $id',
  status: TransactionStatus.settled,
  categoryId: categoryId,
  currency: currency,
  tags: '[]',
  createdAt: date,
);

Category _cat(int id, CategoryType type) => Category(id: id, name: 'c$id', type: type, isEssential: false, isArchived: false, sortOrder: id);

ExpenseOffset _link(int id, int expenseId, double amount, {int? refund, int? income}) => ExpenseOffset(
  id: id,
  expenseId: expenseId,
  refundTransactionId: refund,
  incomeId: income,
  amount: amount,
  createdAt: DateTime(2026, 1, 1),
);

const _noAdjustments = AdjustmentInputs(events: [], entriesByEvent: {}, reimbursementsByEvent: {});

void main() {
  const shopping = 1, salary = 4, refunds = 5;
  final cats = {shopping: _cat(1, CategoryType.expense), salary: _cat(4, CategoryType.income), refunds: _cat(5, CategoryType.reimbursement)};
  final dec = DateTime(2025, 12, 20), jan = DateTime(2026, 1, 15);

  Future<SpendingByCategoryData> spend(
    List<Transaction> txs,
    List<ExpenseOffset> links, {
    Map<int, Income> incomes = const {},
    RateLookup? rate,
    DateTime? through,
    AdjustmentInputs adjustments = _noAdjustments,
  }) {
    final ledger = resolveLedger(
      transactions: txs,
      adjustments: adjustments,
      offsets: OffsetInputs(links: links, incomes: incomes),
    );
    return aggregateSpendingByCategory(
      transactions: txs,
      categories: cats,
      rate: rate ?? (c, d) async => null,
      baseCurrency: 'EUR',
      now: DateTime(2026, 6, 1),
      through: through,
      excludedIds: ledger.roles.keys.toSet(),
      offsets: ledger.offsets,
      // As the dashboard passes them: the rows an event accounts for.
      accountedElsewhere: {
        for (final e in ledger.roles.entries)
          if (e.value == LedgerRole.adjustment) e.key,
      },
    );
  }

  test('in one month: the expense counts net, the refund for what is left of it', () async {
    final d = await spend(
      [_tx(1, -100, DateTime(2026, 1, 10), categoryId: shopping), _tx(2, 60, DateTime(2026, 1, 20), categoryId: refunds)],
      [_link(10, 1, 40, refund: 2)],
    );
    final janSpent = d.period(2026, 1);
    expect(janSpent.amount(shopping), 60);
    expect(janSpent.refunds, 20);
    expect(janSpent.refundIds, [2]);
    expect(janSpent.refundedInOtherPeriods, 0);
    expect(janSpent.refundsForOtherPeriods, 0);
    expect(d.entries.single.amount, 60, reason: 'the day-by-day sums are net too');
    expect(d.refundsBetween(DateTime(2026, 1, 1), DateTime(2026, 1, 31)), 20);
  });

  test('an expense paid back in full in another period: neither month spent it, each shows its half of the move', () async {
    final d = await spend(
      [_tx(1, -100, dec, categoryId: shopping), _tx(2, 100, jan, categoryId: refunds)],
      [_link(10, 1, 100, refund: 2)],
    );
    final december = d.period(2025, 12), january = d.period(2026, 1);
    expect(december.total, 0);
    expect(december.refundedInOtherPeriods, 100);
    expect(december.refundedInOtherPeriodsIds, [1]);
    expect(january.refunds, 0, reason: 'none of it is a refund of January');
    expect(january.refundsForOtherPeriods, 100);
    expect(january.refundsForOtherPeriodsIds, [2]);
    expect(d.period(2025).refundedInOtherPeriods, 100, reason: 'the years read the same links');
    expect(d.period(2026).refundsForOtherPeriods, 100);

    // Read together, the two months hold both sides: nothing moved between periods.
    final both = d.sumOfMonths([(2025, 12), (2026, 1)]);
    expect((both.refundedInOtherPeriods, both.refundsForOtherPeriods), (0, 0));
    final days = d.sumOfDays(DateTime(2025, 12, 1), DateTime(2026, 1, 31));
    expect((days.refundedInOtherPeriods, days.refundsForOtherPeriods), (0, 0));
    final ranges = d.sumOfRanges([
      (start: DateTime(2025, 12, 1), end: DateTime(2025, 12, 31)),
      (start: DateTime(2026, 1, 1), end: DateTime(2026, 1, 31)),
    ]);
    expect((ranges.refundedInOtherPeriods, ranges.refundsForOtherPeriods), (0, 0));
    final decemberDays = d.sumOfDays(DateTime(2025, 12, 1), DateTime(2025, 12, 31));
    expect((decemberDays.refundedInOtherPeriods, decemberDays.refundsForOtherPeriods), (100, 0));
    // A month counted for a share of it counts its moves for that share.
    expect(d.sumOfMonths([(2026, 1)], shares: {(2026, 1): 0.5}).refundsForOtherPeriods, 50);
  });

  test('each side in base currency at its own day; a side without a rate is left out with its row and counted once', () async {
    Future<double?> rate(String c, int dayKey) async {
      if (c != 'USD') return null;
      return dayKey < DateTime(2026, 1, 1).millisecondsSinceEpoch ~/ 1000 ? 0.9 : 0.8;
    }

    final d = await spend(
      [_tx(1, -100, dec, categoryId: shopping, currency: 'USD'), _tx(2, 80, jan, categoryId: refunds, currency: 'USD')],
      [_link(10, 1, 50, refund: 2)],
      rate: rate,
    );
    expect(d.period(2025, 12).amount(shopping), closeTo(45, 1e-9), reason: '50 USD left of it, at 0.9');
    expect(d.period(2025, 12).refundedInOtherPeriods, closeTo(45, 1e-9));
    expect(d.period(2026, 1).refunds, closeTo(24, 1e-9), reason: '30 USD left of the refund, at 0.8');
    expect(d.period(2026, 1).refundsForOtherPeriods, closeTo(40, 1e-9));
    expect(d.fxExcluded, 0);

    // No rate in January: the refund and its half of the move are left out, counted once.
    final noJanuary = await spend(
      [_tx(1, -100, dec, categoryId: shopping, currency: 'USD'), _tx(2, 80, jan, categoryId: refunds, currency: 'USD')],
      [_link(10, 1, 50, refund: 2)],
      rate: (c, dayKey) async => dayKey < DateTime(2026, 1, 1).millisecondsSinceEpoch ~/ 1000 ? 0.9 : null,
    );
    expect(noJanuary.period(2025, 12).refundedInOtherPeriods, closeTo(45, 1e-9), reason: "December's half has its rate");
    expect(noJanuary.period(2026, 1).refundsForOtherPeriods, 0);
    expect(noJanuary.fxExcluded, 1);
  });

  test("a payslip's refund pays expenses back: its part counts in the period it came in, no transaction to list", () async {
    final payslip = Income(id: 7, date: jan, valueDate: jan, amount: 409.11, type: IncomeType.refund, currency: 'EUR', createdAt: jan);
    final d = await spend([_tx(1, -300, dec, categoryId: shopping)], [_link(10, 1, 300, income: 7)], incomes: {7: payslip});
    expect(d.period(2025, 12).total, 0);
    expect(d.period(2025, 12).refundedInOtherPeriods, 300);
    expect(d.period(2026, 1).refundsForOtherPeriods, 300);
    expect(d.period(2026, 1).refundsForOtherPeriodsIds, isEmpty);
  });

  test('a refund of an expense a credit line finances is outside the cash flow, as the expense is', () async {
    // December: 2626.73 paid with a credit line; half of it paid back by a
    // brother in January, the refund categorized as one.
    final creditLine = ExtraordinaryEvent(
      id: 5,
      name: 'Credit line',
      direction: EventDirection.inflow,
      treatment: EventTreatment.instant,
      totalAmount: 200000,
      currency: 'EUR',
      eventDate: DateTime(2025, 7, 8),
      isEphemeral: true,
      isActive: true,
      createdAt: dec,
      updatedAt: dec,
    );
    final d = await spend(
      [_tx(1, -2626.73, dec, categoryId: shopping), _tx(2, 1313.37, jan, categoryId: refunds), _tx(3, -100, dec, categoryId: shopping)],
      [_link(10, 1, 1313.37, refund: 2)],
      adjustments: AdjustmentInputs(
        events: [creditLine],
        entriesByEvent: {
          5: [
            ExtraordinaryEventEntry(
              id: 1,
              eventId: 5,
              date: dec,
              amount: 2626.73,
              entryKind: EventEntryKind.manual,
              description: '',
              createdAt: dec,
            ),
          ],
        },
        reimbursementsByEvent: const {},
      ),
    );
    expect(d.period(2025, 12).amount(shopping), 100, reason: 'the financed expense is no spending');
    expect(d.period(2025, 12).refundedInOtherPeriods, 0, reason: 'nothing of it left this period through the cash flow');
    expect(d.period(2026, 1).refunds, 0, reason: 'the refund was used for it');
    expect(d.period(2026, 1).refundsForOtherPeriods, 0);
  });

  test('as of a day: a side past it is in no period yet', () async {
    // The refund came in March for an expense of November; as of June only the refund happened.
    final d = await spend(
      [_tx(1, -100, DateTime(2026, 11, 3), categoryId: shopping), _tx(2, 100, DateTime(2026, 3, 2), categoryId: refunds)],
      [_link(10, 1, 100, refund: 2)],
      through: DateTime(2026, 6, 30),
    );
    expect(d.period(2026).refundsForOtherPeriods, 100, reason: 'its expense is no part of the year yet');
    expect(d.period(2026).refundedInOtherPeriods, 0);
  });

  group('the Sankey balances with the moves between periods', () {
    void expectBalanced(CashFlowSankey g) {
      for (final n in g.nodes) {
        final inflow = g.links.where((l) => l.to == n.id).fold(0.0, (a, l) => a + l.value);
        final outflow = g.links.where((l) => l.from == n.id).fold(0.0, (a, l) => a + l.value);
        if (n.layer > 0) expect(inflow, closeTo(n.value, 1e-9), reason: '${n.id} in');
        if (n.layer < 3 && outflow > 0) expect(outflow, closeTo(n.value, 1e-9), reason: '${n.id} out');
      }
      final layer2 = g.nodes.where((n) => n.layer == 2).fold(0.0, (a, n) => a + n.value);
      expect(layer2, closeTo(g.scaleTotal, 1e-9));
    }

    test("the expense's month: what came back elsewhere is no untracked expense", () async {
      // December: 2000 earned, 1000 saved → 1000 left; 400 of it was spent
      // on something refunded in full in January, 600 on groceries.
      final d = await spend(
        [_tx(1, -400, dec, categoryId: shopping), _tx(2, -600, dec, categoryId: shopping), _tx(3, 400, jan, categoryId: refunds)],
        [_link(10, 1, 400, refund: 3)],
      );
      final g = buildCashFlowSankey(year: 2025, month: 12, income: 2000, savings: 1000, spending: d, categories: cats);
      expect(g.refundedInOtherPeriods, 400);
      expect(g.untrackedIncome, 0);
      expect(g.untrackedExpenses, 0);
      expect(g.nodes.where((n) => n.kind == CashFlowNodeKind.refundedInOtherPeriods).single.value, 400);
      expectBalanced(g);
    });

    test("the refund's month: the refund of another month's expense is no untracked income", () async {
      // January: 2000 earned, 400 came back for December, 500 spent → 1900 saved.
      final d = await spend(
        [_tx(1, -400, dec, categoryId: shopping), _tx(3, 400, jan, categoryId: salary), _tx(4, -500, jan, categoryId: shopping)],
        [_link(10, 1, 400, refund: 3)],
      );
      final g = buildCashFlowSankey(year: 2026, month: 1, income: 2000, savings: 1900, spending: d, categories: cats);
      expect(g.refundsForOtherPeriods, 400, reason: 'whatever the inflow is categorized as');
      expect(g.refunds, 0);
      expect(g.untrackedIncome, 0);
      expect(g.untrackedExpenses, 0);
      expect(g.nodes.where((n) => n.kind == CashFlowNodeKind.refundsForOtherPeriods).single.value, 400);
      expectBalanced(g);
    });

    test("a payslip's refund linked in its own month: the expense is net, the record's rest is the refund", () async {
      final payslip = Income(id: 7, date: jan, valueDate: jan, amount: 409.11, type: IncomeType.refund, currency: 'EUR', createdAt: jan);
      final d = await spend([_tx(1, -300, DateTime(2026, 1, 5), categoryId: shopping)], [_link(10, 1, 300, income: 7)], incomes: {7: payslip});
      // The rest of the record (109.11) is what the dashboard passes as recorded refunds.
      final g = buildCashFlowSankey(
        year: 2026,
        month: 1,
        income: 2000,
        savings: 2109.11,
        recordedRefunds: 109.11,
        spending: d,
        categories: cats,
      );
      expect(g.categorized, 0);
      expect(g.refunds, closeTo(109.11, 1e-9));
      expect(g.untrackedIncome, closeTo(0, 1e-9));
      expect(g.untrackedExpenses, closeTo(0, 1e-9));
      expectBalanced(g);
    });
  });
}
