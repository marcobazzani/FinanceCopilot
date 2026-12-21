import 'package:finance_copilot/database/database.dart';
import 'package:finance_copilot/database/tables.dart';
import 'package:finance_copilot/services/classification/cash_flow_explanation.dart' show ExplainRecord;
import 'package:finance_copilot/services/classification/ledger_roles.dart';
import 'package:finance_copilot/services/domain/expense_offsets.dart';

/// What the untracked income or expenses of a period are made of. The
/// period's Expenses are its income less what its balances saved; its ledger
/// splits them by category. What one sees and the other does not is untracked:
/// these are the parts of it the ledger can name, row by row.
enum UntrackedPart {
  /// Money in without a category the ledger leaves alone: the balances grew
  /// by it, and nothing says what it is (income, a refund, a transfer).
  uncategorizedInflows,

  /// Money in with an income category and no Income record of its day and
  /// amount: income is what the records hold, so the balances grew by
  /// something no income accounts for.
  incomeWithoutRecord,

  /// Income records no money in of their day and amount matches: income paid
  /// where the ledger does not look (cash, an account never imported).
  recordsWithoutInflow,

  /// Money moved to or from an account whose other leg the ledger does not
  /// have: an account never imported, cash deposited or withdrawn, a transfer
  /// whose legs are on different days.
  unpairedTransfers,

  /// The bank movements of the investments category against what went into
  /// the savings' investments (their buys and sells, less the pension
  /// contributions the savings take out): commissions, or a buy paid by a
  /// movement of another category or from outside the ledger.
  investments,

  /// Ledger rows, records and saving-plan steps dated after today: the
  /// period counts them, the balances do not have them yet.
  afterToday,

  /// Ledger rows of accounts whose balances the savings do not include (an
  /// account switched off, one without balances): spent, but saved from
  /// nothing the savings see.
  outsideSavings,

  /// What is left: what the balances moved that no row above explains —
  /// exchange rates, commissions, opening balances, adjustments without a
  /// matching row.
  other,
}

/// What a row of a part that is no transaction is.
enum UntrackedExtraKind { incomeRecord, refundRecord, investedMove, pensionContribution, planStep }

/// A row of a part that is no transaction, in base currency, as it moved:
/// an Income record (what the figures count of it), a buy (positive) or sell
/// (negative) of an investment, a pension contribution or a saving plan's
/// step (negative: out of the savings). [name] is the investment's or the
/// plan's.
typedef UntrackedExtra = ({UntrackedExtraKind kind, int id, DateTime day, double amount, String name});

/// One part of the untracked figure. [amount] is what it adds to the
/// untracked income (negative: to the untracked expenses), in base currency.
/// [transactionIds] and [extras] are the rows that make it.
class UntrackedLine {
  final UntrackedPart part;
  final double amount;
  final List<int> transactionIds;
  final List<UntrackedExtra> extras;
  const UntrackedLine({required this.part, required this.amount, this.transactionIds = const [], this.extras = const []});

  @override
  String toString() => '${part.name}=${amount.toStringAsFixed(2)} ${transactionIds.length}tx ${extras.length}extra';
}

/// An Income record of the period, in base currency: [record] holds what the
/// figures count of it (a refund's part linked to expenses is not), [full]
/// what the record holds, the money that came in with it; [refund] when it is
/// a refund record.
typedef PairingRecord = ({ExplainRecord record, double full, bool refund});

/// Days apart a record and its money in can be and still pair, when no row
/// of the record's own day has its amount.
const _pairingSlackDays = 5;

/// The parts of [gap] — the Sankey's untracked figure of [months], positive
/// as untracked income, negative as untracked expenses — the ledger names.
///
/// - A row the ledger counts as spending or a refund that the balances do not
///   have: dated after [today], or in an account not among
///   [savingAccountIds] (or without a balance).
/// - The balances' rows (in [savingAccountIds], with a balance, up to
///   [today]) the ledger leaves alone: money in without a category, money in
///   of an income category that no Income record of [records] pairs with (its
///   day, its amount — or several records of its day adding up to it, a
///   payslip's salary and refund in one credit), the records no money in
///   pairs with, and the money moved whose other leg is missing (a transfer
///   the bank declares with no partner in [pairedIds], an outflow or inflow of
///   a transfer category; a security's leg, of the [investmentsKey] category,
///   is the invested series' and stays with what is left).
/// - [planSteps] (saving-plan steps, positive) and [records] after [today].
/// - The bank movements of the [investmentsKey] category against what went
///   into the savings' investments: their [investedMoves] over [months] (each
///   positive for a buy, negative for a sell), less the
///   [pensionContributions] the savings take out of them.
///
/// What no part names is the last line, [UntrackedPart.other]: the lines
/// always add up to [gap]. [rates] gives a row's rate to base on its day (a
/// row of the base currency needs none); a row without one is left to what is
/// left. Pure: no IO.
List<UntrackedLine> explainUntracked({
  required double gap,
  required Set<(int, int)> months,
  required DateTime today,
  required String baseCurrency,
  required List<Transaction> transactions,
  required Map<int, LedgerRole> roles,
  required Set<int> pairedIds,
  required OffsetResolution offsets,
  required Map<int, Category> categories,
  required Set<int> savingAccountIds,
  required List<PairingRecord> records,
  List<({int eventId, String name, DateTime day, double amount})> planSteps = const [],
  List<({int id, String name, DateTime day, double amount})> investedMoves = const [],
  List<ExplainRecord> pensionContributions = const [],
  Map<int, double> rates = const {},
  String investmentsKey = 'investments',
}) {
  DateTime dayOf(DateTime d) => DateTime(d.year, d.month, d.day);
  final day = dayOf(today);
  bool inMonths(DateTime d) => months.contains((d.year, d.month));
  int cents(double v) => (v * 100).round();

  final amounts = <UntrackedPart, double>{};
  final ids = <UntrackedPart, List<int>>{};
  final extras = <UntrackedPart, List<UntrackedExtra>>{};
  void add(UntrackedPart part, double amount, {int? id, UntrackedExtra? extra}) {
    amounts[part] = (amounts[part] ?? 0) + amount;
    if (id != null) (ids[part] ??= []).add(id);
    if (extra != null) (extras[part] ??= []).add(extra);
  }

  UntrackedExtra recordRow(PairingRecord r) => (
    kind: r.refund ? UntrackedExtraKind.refundRecord : UntrackedExtraKind.incomeRecord,
    id: r.record.id,
    day: r.record.date,
    amount: r.record.amount,
    name: '',
  );

  // The balances' money in the ledger leaves alone, waiting for its record.
  final inflows = <Transaction>[];
  final baseOf = <int, double>{};
  for (final t in transactions) {
    if (t.amount == 0 || !inMonths(t.valueDate)) continue;
    final rate = t.currency == baseCurrency ? 1.0 : rates[t.id];
    if (rate == null) continue;
    final role = roles[t.id];
    final type = t.categoryId == null ? null : categories[t.categoryId]?.type;
    final after = dayOf(t.valueDate).isAfter(day);
    final inSavings = savingAccountIds.contains(t.accountId) && t.balanceAfter != null && !after;
    final spending = role == null && t.amount < 0 && t.status != TransactionStatus.cancelled && type != CategoryType.transfer;
    final refund =
        role == null &&
        t.amount > 0 &&
        t.status != TransactionStatus.cancelled &&
        (type == CategoryType.reimbursement || type == CategoryType.expense);
    if (spending || refund) {
      // The ledger counts it; the balances, which do not have it, do not.
      if (!inSavings) {
        add(
          after ? UntrackedPart.afterToday : UntrackedPart.outsideSavings,
          -(spending ? offsets.netOf(t) : offsets.residualOf(t)) * rate,
          id: t.id,
        );
      }
      continue;
    }
    if (!inSavings) continue;
    if (role == LedgerRole.transfer && !pairedIds.contains(t.id)) {
      add(UntrackedPart.unpairedTransfers, t.amount * rate, id: t.id);
    } else if (role != null || t.status == TransactionStatus.cancelled) {
      continue;
    } else if (type == CategoryType.transfer) {
      add(
        categories[t.categoryId]?.key == investmentsKey ? UntrackedPart.investments : UntrackedPart.unpairedTransfers,
        t.amount * rate,
        id: t.id,
      );
    } else if (t.amount > 0) {
      inflows.add(t);
      baseOf[t.id] = t.amount * rate;
    }
  }

  // Records after today: counted, not in the balances yet.
  final open = <PairingRecord>[];
  for (final r in records) {
    if (!inMonths(r.record.date)) continue;
    if (dayOf(r.record.date).isAfter(day)) {
      add(UntrackedPart.afterToday, -r.record.amount, extra: recordRow(r));
    } else {
      open.add(r);
    }
  }
  for (final s in planSteps) {
    if (inMonths(s.day) && dayOf(s.day).isAfter(day)) {
      add(
        UntrackedPart.afterToday,
        s.amount,
        extra: (kind: UntrackedExtraKind.planStep, id: s.eventId, day: s.day, amount: -s.amount, name: s.name),
      );
    }
  }
  for (final m in investedMoves) {
    if (!inMonths(m.day)) continue;
    add(
      UntrackedPart.investments,
      m.amount,
      extra: (kind: UntrackedExtraKind.investedMove, id: m.id, day: m.day, amount: m.amount, name: m.name),
    );
  }
  for (final p in pensionContributions) {
    if (!inMonths(p.date)) continue;
    add(
      UntrackedPart.investments,
      -p.amount,
      extra: (kind: UntrackedExtraKind.pensionContribution, id: p.id, day: p.date, amount: -p.amount, name: ''),
    );
  }

  // Records and money in, paired: a record of the same day and amount; then
  // several records of the day adding up to one credit; then a record of the
  // same amount a few days apart.
  inflows.sort((a, b) => a.id.compareTo(b.id));
  open.sort((a, b) => a.record.id.compareTo(b.record.id));
  final paired = <int>{};
  final used = <int>{};
  bool sameDay(DateTime a, DateTime b) => dayOf(a) == dayOf(b);
  for (final t in inflows) {
    for (final r in open) {
      if (used.contains(r.record.id) || !sameDay(r.record.date, t.valueDate) || cents(r.full) != cents(baseOf[t.id]!)) continue;
      used.add(r.record.id);
      paired.add(t.id);
      break;
    }
  }
  for (final t in inflows) {
    if (paired.contains(t.id)) continue;
    final ofDay = [
      for (final r in open)
        if (!used.contains(r.record.id) && sameDay(r.record.date, t.valueDate)) r,
    ];
    if (ofDay.length < 2 || ofDay.length > 10) continue;
    for (var mask = 1; mask < 1 << ofDay.length; mask++) {
      if (mask & (mask - 1) == 0) continue;
      var sum = 0;
      for (var i = 0; i < ofDay.length; i++) {
        if (mask & (1 << i) != 0) sum += cents(ofDay[i].full);
      }
      if (sum != cents(baseOf[t.id]!)) continue;
      for (var i = 0; i < ofDay.length; i++) {
        if (mask & (1 << i) != 0) used.add(ofDay[i].record.id);
      }
      paired.add(t.id);
      break;
    }
  }
  for (final t in inflows) {
    if (paired.contains(t.id)) continue;
    for (final r in open) {
      if (used.contains(r.record.id) || cents(r.full) != cents(baseOf[t.id]!)) continue;
      if (dayOf(r.record.date).difference(dayOf(t.valueDate)).inDays.abs() > _pairingSlackDays) continue;
      used.add(r.record.id);
      paired.add(t.id);
      break;
    }
  }
  for (final t in inflows) {
    if (paired.contains(t.id)) continue;
    add(t.categoryId == null ? UntrackedPart.uncategorizedInflows : UntrackedPart.incomeWithoutRecord, baseOf[t.id]!, id: t.id);
  }
  for (final r in open) {
    if (!used.contains(r.record.id)) add(UntrackedPart.recordsWithoutInflow, -r.record.amount, extra: recordRow(r));
  }

  final lines = [
    for (final part in UntrackedPart.values)
      if (part != UntrackedPart.other && amounts.containsKey(part) && cents(amounts[part]!) != 0)
        UntrackedLine(part: part, amount: amounts[part]!, transactionIds: ids[part] ?? const [], extras: extras[part] ?? const []),
  ]..sort((a, b) => b.amount.abs().compareTo(a.amount.abs()));
  final rest = gap - lines.fold(0.0, (a, l) => a + l.amount);
  if (cents(rest) != 0) lines.add(UntrackedLine(part: UntrackedPart.other, amount: rest));
  return lines;
}
