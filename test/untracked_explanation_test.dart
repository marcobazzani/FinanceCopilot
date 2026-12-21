// The untracked income or expenses of a period, part by part: the rows the
// ledger leaves unexplained, named — money in without a category, income no
// record holds, records no money in matches, transfers whose other leg is
// missing, what the investments grew by beyond their movements, what is dated
// after today or lies outside the savings — and what is left. The parts always
// add up to the figure.
import 'package:finance_copilot/database/database.dart';
import 'package:finance_copilot/database/tables.dart';
import 'package:finance_copilot/services/classification/cash_flow_explanation.dart' show ExplainRecord;
import 'package:finance_copilot/services/classification/ledger_roles.dart';
import 'package:finance_copilot/services/classification/untracked_explanation.dart';
import 'package:finance_copilot/services/domain/expense_offsets.dart';
import 'package:flutter_test/flutter_test.dart';

Transaction _tx(int id, double amount, DateTime day, {int account = 1, int? categoryId, double? balance = 0}) => Transaction(
  id: id,
  accountId: account,
  operationDate: day,
  valueDate: day,
  amount: amount,
  balanceAfter: balance,
  description: 'row $id',
  status: TransactionStatus.settled,
  currency: 'EUR',
  tags: '[]',
  createdAt: day,
  categoryId: categoryId,
);

Category _cat(int id, CategoryType type, {String? key}) =>
    Category(id: id, key: key, name: 'c$id', type: type, isEssential: false, isArchived: false, sortOrder: id);

PairingRecord _record(int id, double amount, DateTime day, {double? full, bool refund = false}) =>
    (record: (id: id, date: day, amount: amount), full: full ?? amount, refund: refund);

void main() {
  final today = DateTime(2026, 12, 21);
  const december = {(2026, 12)};
  final cats = {
    1: _cat(1, CategoryType.income, key: 'salary'),
    2: _cat(2, CategoryType.expense, key: 'groceries'),
    3: _cat(3, CategoryType.transfer, key: 'transfer'),
    4: _cat(4, CategoryType.transfer, key: 'investments'),
    5: _cat(5, CategoryType.reimbursement, key: 'refunds'),
  };

  List<UntrackedLine> explain(
    double gap,
    List<Transaction> txs, {
    Map<int, LedgerRole> roles = const {},
    Set<int> paired = const {},
    List<PairingRecord> records = const [],
    List<({int eventId, String name, DateTime day, double amount})> steps = const [],
    List<({int id, String name, DateTime day, double amount})> invested = const [],
    List<ExplainRecord> pension = const [],
  }) => explainUntracked(
    gap: gap,
    months: december,
    today: today,
    baseCurrency: 'EUR',
    transactions: txs,
    roles: roles,
    pairedIds: paired,
    offsets: OffsetResolution.empty,
    categories: cats,
    savingAccountIds: {1, 2},
    records: records,
    planSteps: steps,
    investedMoves: invested,
    pensionContributions: pension,
  );

  Map<UntrackedPart, double> partsOf(List<UntrackedLine> lines) => {for (final l in lines) l.part: double.parse(l.amount.toStringAsFixed(2))};

  test('money in without a category, and income no record holds: each its part, with its rows', () {
    final lines = explain(
      2121.47,
      [
        _tx(1, 1313.37, DateTime(2026, 12, 14)),
        _tx(2, 552.50, DateTime(2026, 12, 21), categoryId: 1),
        _tx(3, 136.80, DateTime(2026, 12, 21), categoryId: 1),
        _tx(4, 118.80, DateTime(2026, 12, 1), categoryId: 1),
        _tx(5, 4769.08, DateTime(2026, 12, 15), categoryId: 1),
      ],
      records: [_record(50, 4769.08, DateTime(2026, 12, 15))],
    );
    expect(partsOf(lines), {
      UntrackedPart.uncategorizedInflows: 1313.37,
      UntrackedPart.incomeWithoutRecord: 808.10,
    }, reason: 'the salary has its record');
    expect(lines.first.part, UntrackedPart.uncategorizedInflows, reason: 'biggest first');
    expect(lines.firstWhere((l) => l.part == UntrackedPart.incomeWithoutRecord).transactionIds, unorderedEquals([2, 3, 4]));
    expect(lines.any((l) => l.part == UntrackedPart.other), isFalse, reason: 'nothing left');
  });

  test("a payslip's salary and refund in one credit pair with it; a record a few days off pairs too", () {
    final lines = explain(
      0,
      [
        _tx(1, 3409.11, DateTime(2026, 12, 15), categoryId: 1),
        _tx(2, 120, DateTime(2026, 12, 3), categoryId: 1),
      ],
      records: [
        _record(50, 3000, DateTime(2026, 12, 15)),
        // 300 of the refund paid an expense back: it counts 109.11, the credit held all of it.
        _record(51, 109.11, DateTime(2026, 12, 15), full: 409.11, refund: true),
        _record(52, 120, DateTime(2026, 12, 1)),
      ],
    );
    expect(lines, isEmpty);
  });

  test('a record no money in matches is income the ledger does not see; far apart, the two do not pair', () {
    final lines = explain(0, [_tx(1, 500, DateTime(2026, 12, 20), categoryId: 1)], records: [_record(50, 500, DateTime(2026, 12, 2))]);
    expect(partsOf(lines), {UntrackedPart.incomeWithoutRecord: 500, UntrackedPart.recordsWithoutInflow: -500});
    final record = lines.firstWhere((l) => l.part == UntrackedPart.recordsWithoutInflow).extras.single;
    expect((record.kind, record.id, record.amount), (UntrackedExtraKind.incomeRecord, 50, 500.0), reason: 'the record as it is');
  });

  test('transfers whose other leg is missing; an investment leg goes with what went into the investments', () {
    final lines = explain(
      290,
      [
        // A card top-up the bank declares, its other leg nowhere in the ledger.
        _tx(1, 500, DateTime(2026, 12, 14)),
        // Its paired twin elsewhere explains itself.
        _tx(2, 200, DateTime(2026, 12, 14)),
        _tx(3, -200, DateTime(2026, 12, 14), account: 2),
        _tx(4, -200, DateTime(2026, 12, 9), categoryId: 3),
        // 1,000 into a fund, 1,010 out of the account: 10 of commission.
        _tx(5, -1010, DateTime(2026, 12, 4), categoryId: 4),
      ],
      roles: {1: LedgerRole.transfer, 2: LedgerRole.transfer, 3: LedgerRole.transfer},
      paired: {2, 3},
      invested: [(id: 70, name: 'Fund', day: DateTime(2026, 12, 4), amount: 1000)],
    );
    expect(partsOf(lines), {UntrackedPart.unpairedTransfers: 300, UntrackedPart.investments: -10});
    expect(lines.firstWhere((l) => l.part == UntrackedPart.unpairedTransfers).transactionIds, unorderedEquals([1, 4]));
    // The rows that make the 10: what left the account, and what went into the fund.
    final investments = lines.firstWhere((l) => l.part == UntrackedPart.investments);
    expect(investments.transactionIds, [5]);
    expect([for (final e in investments.extras) (e.kind, e.id, e.name, e.amount)], [(UntrackedExtraKind.investedMove, 70, 'Fund', 1000.0)]);
  });

  test('the pension contributions the savings take out are no growth of the investments', () {
    final lines = explain(
      0,
      const [],
      invested: [(id: 70, name: 'Pension fund', day: DateTime(2026, 12, 1), amount: 300)],
      pension: [(id: 9, date: DateTime(2026, 12, 1), amount: 300)],
    );
    expect(lines, isEmpty);
  });

  test('after today: what the period counts and the balances do not have yet', () {
    final lines = explain(
      0,
      [_tx(1, -80, DateTime(2026, 12, 27), categoryId: 2), _tx(2, 30, DateTime(2026, 12, 28), categoryId: 5)],
      records: [_record(50, 1000, DateTime(2026, 12, 27))],
      steps: [
        (eventId: 3, name: 'Car', day: DateTime(2026, 12, 26), amount: 100),
        (eventId: 3, name: 'Car', day: DateTime(2026, 12, 5), amount: 100),
      ],
    );
    expect(partsOf(lines), {UntrackedPart.afterToday: -850, UntrackedPart.other: 850});
    final after = lines.firstWhere((l) => l.part == UntrackedPart.afterToday);
    expect(after.transactionIds, unorderedEquals([1, 2]));
    expect(
      [for (final e in after.extras) (e.kind, e.id, e.amount)],
      unorderedEquals([(UntrackedExtraKind.incomeRecord, 50, 1000.0), (UntrackedExtraKind.planStep, 3, -100.0)]),
      reason: 'a step goes out of the savings',
    );
  });

  test("spending of an account outside the savings is spent from nothing the savings see", () {
    final lines = explain(80, [
      _tx(1, -80, DateTime(2026, 12, 7), account: 3, categoryId: 2),
      _tx(2, -20, DateTime(2026, 12, 7), categoryId: 2, balance: null),
    ]);
    expect(partsOf(lines), {UntrackedPart.outsideSavings: 100, UntrackedPart.other: -20});
    expect(lines.first.transactionIds, unorderedEquals([1, 2]), reason: 'an account without balances is outside them too');
  });

  test('the rest is what no part names: the parts add up to the figure', () {
    final lines = explain(-45.5, [_tx(1, 100, DateTime(2026, 12, 3))]);
    expect(partsOf(lines), {UntrackedPart.uncategorizedInflows: 100, UntrackedPart.other: -145.5});
    expect(lines.fold(0.0, (a, l) => a + l.amount), closeTo(-45.5, 1e-9));
    expect(explain(0, const []), isEmpty);
  });

  test('outside the months, or a row the ledger explains, is no part', () {
    final lines = explain(
      0,
      [
        _tx(1, 100, DateTime(2026, 11, 30)),
        _tx(2, 100, DateTime(2026, 12, 3)),
        _tx(3, -100, DateTime(2026, 12, 3)),
      ],
      roles: {2: LedgerRole.noOp, 3: LedgerRole.noOp},
      paired: {2, 3},
    );
    expect(lines, isEmpty);
  });
}
