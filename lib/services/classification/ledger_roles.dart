import 'package:finance_copilot/database/database.dart';
import 'package:finance_copilot/database/tables.dart';
import 'package:finance_copilot/services/domain/adjustment_items.dart';
import 'package:finance_copilot/services/domain/entry_pairing.dart';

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
}

/// Bank-declared entry kinds that are money moving between the user's own
/// instruments, never spending or income — a transfer even when the other
/// leg lives in an account that was never imported.
const _declaredTransferKinds = {BankEntryKind.cardTopUp, BankEntryKind.fxExchange};

int ledgerDayKey(DateTime d) => DateTime(d.year, d.month, d.day).millisecondsSinceEpoch;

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

  /// The synthetic "Saving for X" rows: the scheduled steps of spread events
  /// no transaction accounts for.
  final List<SavingScheduleItem> savingItems;

  const LedgerResolution({required this.roles, required this.pairing, required this.adjustmentLabels, required this.savingItems});
}

/// Resolve how the ledger explains each of [transactions]: the whole ledger,
/// never one account's rows, since the other leg of a transfer is in another
/// account. Pairs come first: a cancelled row, a transfer (a pair across
/// accounts, a card top-up, an FX exchange) and a no-op are never an
/// adjustment. An event's anchor, entries and reimbursements only match the
/// rows nothing else explains ([resolveAdjustments]: same day, cents and
/// sign, the oldest first). Labels default to the event's name. Pure: no IO.
LedgerResolution resolveLedger({
  required List<Transaction> transactions,
  required AdjustmentInputs adjustments,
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

  if (adjustments.events.isEmpty) return LedgerResolution(roles: roles, pairing: pairing, adjustmentLabels: const {}, savingItems: const []);
  String same(String n) => n;
  final resolved = resolveAdjustments(
    events: adjustments.events,
    entriesByEvent: adjustments.entriesByEvent,
    reimbursementsByEvent: adjustments.reimbursementsByEvent,
    transactions: [
      for (final t in transactions)
        if (!roles.containsKey(t.id)) t,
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
  return LedgerResolution(roles: roles, pairing: pairing, adjustmentLabels: resolved.annotatedTxIds, savingItems: resolved.savingItems);
}

/// The [LedgerRole] of every row the ledger explains (see [resolveLedger]).
Map<int, LedgerRole> resolveLedgerRoles({required List<Transaction> transactions, required AdjustmentInputs adjustments}) =>
    resolveLedger(transactions: transactions, adjustments: adjustments).roles;

/// The ledger's synthetic "Saving for X" rows (see [resolveLedger]).
List<SavingScheduleItem> resolveSavingItems({required List<Transaction> transactions, required AdjustmentInputs adjustments}) =>
    adjustments.events.isEmpty ? const [] : resolveLedger(transactions: transactions, adjustments: adjustments).savingItems;
