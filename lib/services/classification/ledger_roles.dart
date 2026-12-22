import 'package:finance_copilot/database/database.dart';
import 'package:finance_copilot/database/tables.dart';
import 'package:finance_copilot/services/domain/adjustment_items.dart';
import 'package:finance_copilot/services/domain/entry_pairing.dart';
import 'package:finance_copilot/services/domain/expense_offsets.dart';

/// Structural role the ledger already assigns to a row. Rows with a role are
/// explained by the ledger itself (a pair, an adjustment, a cancelled line)
/// and therefore NEVER take part in categorization: no rule is applied to
/// them, they are not queued in the wizard, and they are excluded from
/// progress counts and from spending charts.
enum LedgerRole {
  /// Cross-account pair (same day, currency, |amount|, opposite sign), or a
  /// movement the bank itself declares as one — a card top-up or an FX
  /// exchange — whose other leg may live outside the ledger or settle on a
  /// later day.
  transfer,

  /// Same-account pair netting to zero (charge + reversal).
  noOp,

  /// Anchor / entry / reimbursement of an extraordinary event: never a row
  /// that is already a transfer, a no-op or cancelled.
  adjustment,

  /// `status == cancelled`.
  cancelled,

  /// An expense that came back in full (see [OffsetResolution]): it is no
  /// spending at all.
  refunded,

  /// An inflow all of which paid expenses back: none of it is income or a
  /// refund of its own.
  refund;

  /// The row keeps the category it has: a link the user can undo explains
  /// it, and undoing it gives the row back as it was. The other roles leave
  /// a row no category at all.
  bool get keepsCategory => this == refunded || this == refund;
}

/// Bank-declared entry kinds that are money moving between the user's own
/// instruments, never spending or income — a transfer even when the other
/// leg lives in an account that was never imported.
const _declaredTransferKinds = {BankEntryKind.cardTopUp, BankEntryKind.fxExchange};

int ledgerDayKey(DateTime d) => DateTime(d.year, d.month, d.day).millisecondsSinceEpoch;

/// Part of what an extraordinary event cost that came back: a refund the user
/// linked to an expense the event accounts for (a credit line's drawdown, an
/// event's purchase). [amount] is in [currency], the expense's; [day] is the
/// day the refund came, [expenseDay] the day the expense was paid.
typedef EventRefund = ({int eventId, DateTime day, DateTime expenseDay, double amount, String currency});

/// A refund the user linked to an expense no event accounts for: owed back
/// from the day the expense was paid ([expenseDay]) until the day it came
/// ([day]). The savings count it where the expense was spent, so the expense
/// is net on its own day and the refund moves nothing when it comes. [amount]
/// is the link's, in [currency], the expense's.
typedef OwedRefund = ({DateTime day, DateTime expenseDay, double amount, String currency});

/// How the ledger explains its rows. Resolved over the whole ledger and read
/// by every view (each account's ledger, All accounts, categorization,
/// spending), so that a row is explained the same way everywhere.
class LedgerResolution {
  /// The structural role of every row the ledger explains.
  final Map<int, LedgerRole> roles;

  /// The transfer and no-op pairs, the ones a ledger collapses into one row
  /// when both legs are in view.
  final TxPairing pairing;

  /// The rows an extraordinary event accounts for, each with its label.
  final Map<int, String> adjustmentLabels;

  /// The rows an extraordinary event accounts for: transaction id → event id.
  final Map<int, int> adjustmentEvents;

  /// The synthetic "Saving for X" rows: the scheduled steps of spread events
  /// no transaction accounts for.
  final List<SavingScheduleItem> savingItems;

  /// The refunds linked to expenses that apply: each expense net of what
  /// came back for it.
  final OffsetResolution offsets;

  const LedgerResolution({
    required this.roles,
    required this.pairing,
    required this.adjustmentLabels,
    required this.savingItems,
    this.offsets = OffsetResolution.empty,
    this.adjustmentEvents = const {},
  });

  /// The refunds linked to expenses an event accounts for, one per link. The
  /// expense is outside the cash flow, the event's; what came back for it
  /// lowers what the event cost, so it is outside the cash flow too: it moves
  /// the savings no more than the expense did.
  List<EventRefund> get eventRefunds => [
    for (final a in offsets.applied)
      if (adjustmentEvents[a.expense.id] case final eventId?)
        (eventId: eventId, day: a.refundDay, expenseDay: a.expense.valueDate, amount: a.link.amount, currency: a.expense.currency),
  ];

  /// The refunds linked to expenses no event accounts for, one per link (see
  /// [OwedRefund]); those of an event's expenses are its [eventRefunds].
  List<OwedRefund> get owedRefunds => [
    for (final a in offsets.applied)
      if (!adjustmentEvents.containsKey(a.expense.id))
        (day: a.refundDay, expenseDay: a.expense.valueDate, amount: a.link.amount, currency: a.expense.currency),
  ];
}

/// Resolve how the ledger explains each of [transactions]: the whole ledger,
/// never one account's rows, since the other leg of a transfer is in another
/// account. Pairs come first: a cancelled row, a transfer (a pair across
/// accounts, a card top-up, an FX exchange) and a no-op are neither a refund
/// nor an adjustment. Then the refunds the user linked to expenses
/// ([offsets], see [resolveOffsets]): an expense that came back in full is
/// [LedgerRole.refunded], an inflow all of which paid expenses back is
/// [LedgerRole.refund]. An event's anchor, entries and reimbursements match
/// the rows the pairs leave ([resolveAdjustments]: same day, cents and sign,
/// the oldest first), but no refund a link uses: an expense can be both an
/// event's (a credit line's drawdown) and paid back in part, and then it stays
/// [LedgerRole.adjustment]. Labels default to the event's name. Pure: no IO.
LedgerResolution resolveLedger({
  required List<Transaction> transactions,
  required AdjustmentInputs adjustments,
  OffsetInputs offsets = OffsetInputs.empty,
  AdjLabel? adjustedLabel,
  AdjLabel? reimbLabel,
  AdjLabel? savingForLabel,
  AdjLabel? financedLabel,
}) {
  final roles = <int, LedgerRole>{};

  for (final t in transactions) {
    if (t.status == TransactionStatus.cancelled) {
      roles[t.id] = LedgerRole.cancelled;
    } else if (_declaredTransferKinds.contains(t.entryKind)) {
      roles[t.id] = LedgerRole.transfer;
    }
  }

  final pairing = pairTransactions(transactions, ledgerDayKey);
  for (final p in pairing.transfers) {
    roles.putIfAbsent(p.inflowId, () => LedgerRole.transfer);
    roles.putIfAbsent(p.outflowId, () => LedgerRole.transfer);
  }
  for (final p in pairing.noOps) {
    roles.putIfAbsent(p.inflowId, () => LedgerRole.noOp);
    roles.putIfAbsent(p.outflowId, () => LedgerRole.noOp);
  }

  final offsetResolution = offsets.links.isEmpty
      ? OffsetResolution.empty
      : resolveOffsets(byId: {for (final t in transactions) t.id: t}, explained: roles.keys.toSet(), inputs: offsets);
  final usedRefunds = offsetResolution.usedOfTransaction.keys.toSet();

  var adjustmentLabels = const <int, String>{};
  var adjustmentEvents = const <int, int>{};
  var savingItems = const <SavingScheduleItem>[];
  if (adjustments.events.isNotEmpty) {
    String same(String n) => n;
    final resolved = resolveAdjustments(
      events: adjustments.events,
      entriesByEvent: adjustments.entriesByEvent,
      reimbursementsByEvent: adjustments.reimbursementsByEvent,
      transactions: [
        for (final t in transactions)
          if (!roles.containsKey(t.id) && !usedRefunds.contains(t.id)) t,
      ],
      dayKey: ledgerDayKey,
      adjustedLabel: adjustedLabel ?? same,
      reimbLabel: reimbLabel ?? same,
      savingForLabel: savingForLabel ?? same,
      financedLabel: financedLabel ?? same,
    );
    for (final id in resolved.annotatedTxIds.keys) {
      roles[id] = LedgerRole.adjustment;
    }
    adjustmentLabels = resolved.annotatedTxIds;
    adjustmentEvents = resolved.eventOfTx;
    savingItems = resolved.savingItems;
  }

  for (final applied in offsetResolution.applied) {
    if (offsetResolution.isFullyRefunded(applied.expense)) roles.putIfAbsent(applied.expense.id, () => LedgerRole.refunded);
  }
  for (final t in transactions) {
    if (offsetResolution.usedOfTransaction.containsKey(t.id) && offsetResolution.isFullyUsed(t)) roles[t.id] = LedgerRole.refund;
  }
  return LedgerResolution(
    roles: roles,
    pairing: pairing,
    adjustmentLabels: adjustmentLabels,
    adjustmentEvents: adjustmentEvents,
    savingItems: savingItems,
    offsets: offsetResolution,
  );
}

/// Whether [expense] can take part of a refund in [currency]: an outflow in
/// it, not cancelled, not refunded in full yet, that [ledger] does not explain
/// as a transfer or a no-op. One an event accounts for (a credit line's
/// drawdown) can: it stays the event's, and the refund then counts as little
/// as the expense does.
bool canTakeRefund(Transaction expense, {required String currency, required LedgerResolution ledger}) {
  if (expense.amount >= 0 || expense.currency != currency || expense.status == TransactionStatus.cancelled) return false;
  final role = ledger.roles[expense.id];
  if (role != null && role != LedgerRole.adjustment) return false;
  return (ledger.offsets.netOf(expense) * 100).round() < 0;
}

/// The [LedgerRole] of every row the ledger explains (see [resolveLedger]).
Map<int, LedgerRole> resolveLedgerRoles({
  required List<Transaction> transactions,
  required AdjustmentInputs adjustments,
  OffsetInputs offsets = OffsetInputs.empty,
}) => resolveLedger(transactions: transactions, adjustments: adjustments, offsets: offsets).roles;

/// The ledger's synthetic "Saving for X" rows (see [resolveLedger]).
List<SavingScheduleItem> resolveSavingItems({
  required List<Transaction> transactions,
  required AdjustmentInputs adjustments,
  OffsetInputs offsets = OffsetInputs.empty,
}) => adjustments.events.isEmpty ? const [] : resolveLedger(transactions: transactions, adjustments: adjustments, offsets: offsets).savingItems;
