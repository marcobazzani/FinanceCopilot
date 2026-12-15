// A refund the user links to expenses pays them back: the expense counts net
// of it, that part of the refund is neither income nor a refund of its own.
// Links apply in id order while they fit, and a link that does not fit, or
// names a row the ledger explains otherwise, is left out — never stretched.
import 'package:finance_copilot/database/database.dart';
import 'package:finance_copilot/database/tables.dart';
import 'package:finance_copilot/services/classification/ledger_roles.dart';
import 'package:finance_copilot/services/domain/adjustment_items.dart';
import 'package:finance_copilot/services/domain/expense_offsets.dart';
import 'package:flutter_test/flutter_test.dart';

Transaction _tx(
  int id,
  double amount,
  DateTime date, {
  int account = 1,
  String currency = 'EUR',
  BankEntryKind? kind,
  TransactionStatus status = TransactionStatus.settled,
  int? categoryId,
}) => Transaction(
  id: id,
  accountId: account,
  operationDate: date,
  valueDate: date,
  amount: amount,
  description: 'tx $id',
  status: status,
  currency: currency,
  tags: '[]',
  createdAt: date,
  entryKind: kind,
  categoryId: categoryId,
);

ExpenseOffset _link(int id, int expenseId, double amount, {int? refund, int? income}) => ExpenseOffset(
  id: id,
  expenseId: expenseId,
  refundTransactionId: refund,
  incomeId: income,
  amount: amount,
  createdAt: DateTime(2026, 1, 1),
);

Income _income(int id, double amount, DateTime date, {IncomeType type = IncomeType.refund, String currency = 'EUR'}) =>
    Income(id: id, date: date, valueDate: date, amount: amount, type: type, currency: currency, createdAt: date);

const _noAdjustments = AdjustmentInputs(events: [], entriesByEvent: {}, reimbursementsByEvent: {});

void main() {
  final jan = DateTime(2026, 1, 10), feb = DateTime(2026, 2, 3);

  OffsetResolution resolve(
    List<Transaction> txs,
    List<ExpenseOffset> links, {
    Map<int, Income> incomes = const {},
    Set<int> explained = const {},
  }) => resolveOffsets(
    byId: {for (final t in txs) t.id: t},
    explained: explained,
    inputs: OffsetInputs(links: links, incomes: incomes),
  );

  group('resolveOffsets', () {
    test('an expense counts net of what came back for it, a refund for what is left of it', () {
      final expense = _tx(1, -100, jan), refund = _tx(2, 60, feb);
      final r = resolve([expense, refund], [_link(10, 1, 40, refund: 2)]);
      expect(r.applied.single.link.id, 10);
      expect(r.applied.single.refundDay, feb, reason: "the refund's own day, not the expense's");
      expect(r.netOf(expense), -60);
      expect(r.residualOf(refund), 20);
      expect(r.refundedOf, {1: 40});
      expect(r.usedOfTransaction, {2: 40});
      expect(r.isFullyRefunded(expense), isFalse);
      expect(r.isFullyUsed(refund), isFalse);
      expect(r.linkedTransactionIds, {1, 2});
    });

    test('one refund paying back several expenses, in full, is used in full', () {
      final a = _tx(1, -30, jan), b = _tx(2, -20.5, jan), refund = _tx(3, 50.5, feb);
      final r = resolve([a, b, refund], [_link(10, 1, 30, refund: 3), _link(11, 2, 20.5, refund: 3)]);
      expect(r.isFullyRefunded(a), isTrue);
      expect(r.isFullyRefunded(b), isTrue);
      expect(r.isFullyUsed(refund), isTrue);
      expect(r.residualOf(refund), 0);
    });

    test('links apply in id order while they fit: the one that would pay back more than the expense cost is left out', () {
      final expense = _tx(1, -100, jan), r1 = _tx(2, 70, feb), r2 = _tx(3, 50, feb);
      // Link 11 (older) takes 70; link 12 would bring it to 120 > 100.
      final r = resolve([expense, r1, r2], [_link(12, 1, 50, refund: 3), _link(11, 1, 70, refund: 2)]);
      expect(r.applied.map((a) => a.link.id), [11]);
      expect(r.netOf(expense), -30);
      expect(r.residualOf(r2), 50, reason: 'the link that did not fit takes nothing from its refund');
    });

    test('a refund never pays back more than it is', () {
      final a = _tx(1, -100, jan), b = _tx(2, -100, jan), refund = _tx(3, 120, feb);
      final r = resolve([a, b, refund], [_link(10, 1, 80, refund: 3), _link(11, 2, 80, refund: 3)]);
      expect(r.applied.map((x) => x.link.id), [10]);
      expect(r.residualOf(refund), closeTo(40, 1e-9));
      expect(r.netOf(b), -100);
    });

    test('cents decide whether a link fits: float noise never stretches or drops one', () {
      final expense = _tx(1, -0.3, jan), refund = _tx(2, 0.3, feb);
      final r = resolve([expense, refund], [_link(10, 1, 0.1, refund: 2), _link(11, 1, 0.2, refund: 2)]);
      expect(r.applied, hasLength(2));
      expect(r.isFullyRefunded(expense), isTrue);
      expect(r.isFullyUsed(refund), isTrue);
    });

    test('a side the ledger explains otherwise, a missing side or another currency: the link is left out', () {
      final expense = _tx(1, -100, jan), transfer = _tx(2, 50, feb), usd = _tx(3, 50, feb, currency: 'USD'), inflowAsExpense = _tx(4, 10, jan);
      final r = resolve(
        [expense, transfer, usd, inflowAsExpense],
        [
          _link(10, 1, 50, refund: 2), // the refund is a transfer leg
          _link(11, 1, 50, refund: 3), // another currency
          _link(12, 1, 50, refund: 99), // gone
          _link(13, 99, 50, refund: 2), // the expense is gone
          _link(14, 4, 5, refund: 2), // the "expense" is an inflow
        ],
        explained: {2},
      );
      expect(r.applied, isEmpty);
      expect(r.netOf(expense), -100);
    });

    test("a payslip's refund pays expenses back within its amount, on its own day; only a refund record does", () {
      final a = _tx(1, -300, jan), b = _tx(2, -200, jan);
      final r = resolve(
        [a, b],
        [_link(10, 1, 300, income: 7), _link(11, 2, 200, income: 7), _link(12, 2, 100, income: 8)],
        incomes: {
          7: _income(7, 409.11, feb),
          8: _income(8, 1000, feb, type: IncomeType.income),
        },
      );
      expect(r.applied.map((x) => x.link.id), [10], reason: 'link 11 would take 500 of 409.11; record 8 is no refund');
      expect(r.applied.single.refundDay, feb);
      expect(r.usedOfIncome, {7: 300});
      expect(r.residualOfIncome(_income(7, 409.11, feb)), closeTo(109.11, 1e-9));
      expect(r.netOf(b), -200);
    });
  });

  group('resolveLedger with links', () {
    test('an expense paid back in full is refunded, a refund used in full is a refund; a part leaves both to spending', () {
      final full = _tx(1, -40, jan), part = _tx(2, -100, jan), r1 = _tx(3, 40, feb), r2 = _tx(4, 90, feb);
      final ledger = resolveLedger(
        transactions: [full, part, r1, r2],
        adjustments: _noAdjustments,
        offsets: OffsetInputs(links: [_link(10, 1, 40, refund: 3), _link(11, 2, 30, refund: 4)], incomes: const {}),
      );
      expect(ledger.roles, {1: LedgerRole.refunded, 3: LedgerRole.refund});
      expect(ledger.offsets.netOf(part), -70);
      expect(ledger.offsets.residualOf(r2), 60);
    });

    test('a transfer leg is never a refund: the link naming it is left out and the pair stays a transfer', () {
      // The inflow is the other leg of a card top-up from another account.
      final expense = _tx(1, -50, jan), topUpOut = _tx(2, -80, feb, account: 2), topUpIn = _tx(3, 80, feb, kind: BankEntryKind.cardTopUp);
      final ledger = resolveLedger(
        transactions: [expense, topUpOut, topUpIn],
        adjustments: _noAdjustments,
        offsets: OffsetInputs(links: [_link(10, 1, 50, refund: 3)], incomes: const {}),
      );
      expect(ledger.roles[3], LedgerRole.transfer);
      expect(ledger.roles.containsKey(1), isFalse);
      expect(ledger.offsets.applied, isEmpty);
      expect(ledger.offsets.netOf(expense), -50);
    });

    test('a row a link names is no adjustment: the event entry of its day and amount is left to the rows nothing explains', () {
      final event = ExtraordinaryEvent(
        id: 5,
        name: 'Car repair',
        direction: EventDirection.outflow,
        treatment: EventTreatment.instant,
        totalAmount: 500,
        currency: 'EUR',
        eventDate: DateTime(2026, 1, 1),
        isEphemeral: false,
        isActive: true,
        createdAt: jan,
        updatedAt: jan,
      );
      final linked = _tx(1, -70, jan), other = _tx(2, -70, jan), refund = _tx(3, 20, feb);
      final ledger = resolveLedger(
        transactions: [linked, other, refund],
        adjustments: AdjustmentInputs(
          events: [event],
          entriesByEvent: {
            5: [
              ExtraordinaryEventEntry(
                id: 1,
                eventId: 5,
                date: jan,
                amount: -70,
                entryKind: EventEntryKind.manual,
                description: '',
                createdAt: jan,
              ),
            ],
          },
          reimbursementsByEvent: const {},
        ),
        offsets: OffsetInputs(links: [_link(10, 1, 20, refund: 3)], incomes: const {}),
      );
      expect(ledger.roles[2], LedgerRole.adjustment, reason: 'the entry went to the row no link names');
      expect(ledger.roles.containsKey(1), isFalse);
      expect(ledger.offsets.netOf(linked), -50);
    });

    test('canTakeRefund: an outflow in the currency, not cancelled, not paid back in full, that nothing else explains', () {
      final open = _tx(1, -100, jan), paidBack = _tx(2, -40, jan), usd = _tx(3, -10, jan, currency: 'USD');
      final cancelled = _tx(4, -10, jan, status: TransactionStatus.cancelled), inflow = _tx(5, 40, feb), partly = _tx(6, -50, jan);
      final r2 = _tx(7, 10, feb);
      final ledger = resolveLedger(
        transactions: [open, paidBack, usd, cancelled, inflow, partly, r2],
        adjustments: _noAdjustments,
        offsets: OffsetInputs(links: [_link(10, 2, 40, refund: 5), _link(11, 6, 10, refund: 7)], incomes: const {}),
      );
      bool can(Transaction t) => canTakeRefund(t, currency: 'EUR', ledger: ledger);
      expect(can(open), isTrue);
      expect(can(partly), isTrue, reason: '40 of it is still to come back');
      expect(can(paidBack), isFalse);
      expect(can(usd), isFalse);
      expect(can(cancelled), isFalse);
      expect(can(inflow), isFalse);
      expect(canTakeRefund(usd, currency: 'USD', ledger: ledger), isTrue);
    });

    test('only the roles a refund link gives keep the category the row has', () {
      expect(LedgerRole.refunded.keepsCategory, isTrue);
      expect(LedgerRole.refund.keepsCategory, isTrue);
      for (final r in [LedgerRole.transfer, LedgerRole.noOp, LedgerRole.adjustment, LedgerRole.cancelled]) {
        expect(r.keepsCategory, isFalse, reason: '$r');
      }
    });

    test('resolveLedgerRoles and resolveSavingItems read the same links', () {
      final full = _tx(1, -40, jan), refund = _tx(2, 40, feb);
      final inputs = OffsetInputs(links: [_link(10, 1, 40, refund: 2)], incomes: const {});
      expect(resolveLedgerRoles(transactions: [full, refund], adjustments: _noAdjustments, offsets: inputs), {
        1: LedgerRole.refunded,
        2: LedgerRole.refund,
      });
      expect(resolveSavingItems(transactions: [full, refund], adjustments: _noAdjustments, offsets: inputs), isEmpty);
    });
  });
}
