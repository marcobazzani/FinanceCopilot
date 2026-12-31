import 'package:finance_copilot/database/database.dart';
import 'package:finance_copilot/database/tables.dart';
import 'package:finance_copilot/utils/logger.dart';

final _log = getLogger('ExpenseOffsets');

/// Where a refund comes from: an inflow of the ledger ([transactionId]), or
/// the refund an income record holds ([incomeId], a payslip's expense
/// refund). Exactly one is set.
class RefundSource {
  final int? transactionId;
  final int? incomeId;
  const RefundSource.transaction(int id) : transactionId = id, incomeId = null;
  const RefundSource.income(int id) : transactionId = null, incomeId = id;

  /// The source [link] pays its expense back with.
  factory RefundSource.of(ExpenseOffset link) =>
      link.refundTransactionId != null ? RefundSource.transaction(link.refundTransactionId!) : RefundSource.income(link.incomeId!);

  /// Whether [link] pays an expense back with this source.
  bool isSourceOf(ExpenseOffset link) => transactionId != null ? link.refundTransactionId == transactionId : link.incomeId == incomeId;

  @override
  bool operator ==(Object other) => other is RefundSource && other.transactionId == transactionId && other.incomeId == incomeId;
  @override
  int get hashCode => Object.hash(transactionId, incomeId);
  @override
  String toString() => transactionId != null ? 'RefundSource(tx $transactionId)' : 'RefundSource(income $incomeId)';
}

/// What resolving the expense offsets needs from the database: every link,
/// and the income records links pay expenses back with.
class OffsetInputs {
  final List<ExpenseOffset> links;
  final Map<int, Income> incomes;
  const OffsetInputs({required this.links, required this.incomes});

  static const empty = OffsetInputs(links: [], incomes: {});
}

/// A link that applies, with what its two sides are: [expense], and the
/// day its refund came ([refundDay]: the inflow's or the income record's
/// value date).
typedef AppliedOffset = ({ExpenseOffset link, Transaction expense, DateTime refundDay});

/// The expense offsets the ledger applies: each expense net of what came
/// back for it, and how much of each refund paid expenses back. Amounts are
/// in the currency both sides share, positive.
class OffsetResolution {
  final List<AppliedOffset> applied;

  /// Expense id → how much of it came back.
  final Map<int, double> refundedOf;

  /// Refund inflow id → how much of it paid expenses back.
  final Map<int, double> usedOfTransaction;

  /// Income record id → how much of its refund paid expenses back.
  final Map<int, double> usedOfIncome;

  const OffsetResolution({required this.applied, required this.refundedOf, required this.usedOfTransaction, required this.usedOfIncome});

  static const empty = OffsetResolution(applied: [], refundedOf: {}, usedOfTransaction: {}, usedOfIncome: {});

  /// [expense]'s amount net of what came back for it: negative, or 0 once it
  /// came back in full.
  double netOf(Transaction expense) => expense.amount + (refundedOf[expense.id] ?? 0);

  /// What is left of the refund inflow [refund] once the expenses it paid
  /// back are taken out.
  double residualOf(Transaction refund) => refund.amount - (usedOfTransaction[refund.id] ?? 0);

  /// What is left of the income record [income]'s refund.
  double residualOfIncome(Income income) => income.amount - (usedOfIncome[income.id] ?? 0);

  /// [expense] came back in full: it is no spending at all.
  bool isFullyRefunded(Transaction expense) => _cents(netOf(expense)) == 0 && refundedOf.containsKey(expense.id);

  /// All of [refund] paid expenses back: none of it is income or a refund
  /// of its own.
  bool isFullyUsed(Transaction refund) => _cents(residualOf(refund)) == 0 && usedOfTransaction.containsKey(refund.id);

  /// Every transaction an applied link names, on either side.
  Set<int> get linkedTransactionIds => {...refundedOf.keys, ...usedOfTransaction.keys};
}

int _cents(double amount) => (amount * 100).round();

/// The links of [inputs] that apply to the ledger [byId]: both sides exist,
/// the expense is an outflow and the refund an inflow (or a refund income
/// record) of the same currency, and nothing in [explained] (a transfer, a
/// no-op, a cancelled row) is either side. Links apply in id order while
/// they fit: an expense never comes back for more than it cost, a refund
/// never pays back more than it is. A link that does not apply is left out
/// and logged, never stretched to fit.
OffsetResolution resolveOffsets({required Map<int, Transaction> byId, required Set<int> explained, required OffsetInputs inputs}) {
  if (inputs.links.isEmpty) return OffsetResolution.empty;
  final applied = <AppliedOffset>[];
  final refunded = <int, int>{};
  final usedTx = <int, int>{};
  final usedIncome = <int, int>{};
  final links = [...inputs.links]..sort((a, b) => a.id.compareTo(b.id));
  for (final link in links) {
    final expense = byId[link.expenseId];
    final cents = _cents(link.amount);
    String? skip;
    DateTime? refundDay;
    if (expense == null || expense.amount >= 0 || explained.contains(expense.id)) {
      skip = 'its expense ${link.expenseId} is no outflow the ledger leaves to spending';
    } else if (cents <= 0) {
      skip = 'no amount';
    } else if (_cents(-expense.amount) - (refunded[expense.id] ?? 0) < cents) {
      skip = 'more than what is left of the expense';
    } else if (link.refundTransactionId case final refundId?) {
      final refund = byId[refundId];
      if (refund == null || refund.amount <= 0 || explained.contains(refundId) || refund.currency != expense.currency) {
        skip = 'its refund $refundId is no inflow of the same currency the ledger leaves free';
      } else if (_cents(refund.amount) - (usedTx[refundId] ?? 0) < cents) {
        skip = 'more than what is left of the refund';
      } else {
        refundDay = refund.valueDate;
        usedTx[refundId] = (usedTx[refundId] ?? 0) + cents;
      }
    } else {
      final income = inputs.incomes[link.incomeId];
      if (income == null || income.type != IncomeType.refund || income.currency != expense.currency) {
        skip = 'its income record ${link.incomeId} is no refund of the same currency';
      } else if (_cents(income.amount) - (usedIncome[income.id] ?? 0) < cents) {
        skip = 'more than what is left of the refund';
      } else {
        refundDay = income.valueDate;
        usedIncome[income.id] = (usedIncome[income.id] ?? 0) + cents;
      }
    }
    if (skip != null || refundDay == null) {
      _log.warning('expense offset ${link.id} not applied: ${skip ?? 'no refund'}');
      continue;
    }
    refunded[expense!.id] = (refunded[expense.id] ?? 0) + cents;
    applied.add((link: link, expense: expense, refundDay: refundDay));
  }
  Map<int, double> amounts(Map<int, int> cents) => {for (final e in cents.entries) e.key: e.value / 100};
  return OffsetResolution(
    applied: applied,
    refundedOf: amounts(refunded),
    usedOfTransaction: amounts(usedTx),
    usedOfIncome: amounts(usedIncome),
  );
}
