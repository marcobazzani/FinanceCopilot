// A refund linked to an expense an extraordinary event accounts for (a credit
// line's drawdown, an event's purchase) is part of what the event cost coming
// back: the ledger names it with the event, so the event's series can give it
// back and the savings move no more than the expense did. A refund of any
// other expense is owed back from the expense's day until it came.
import 'package:finance_copilot/database/database.dart';
import 'package:finance_copilot/database/tables.dart';
import 'package:finance_copilot/services/classification/ledger_roles.dart';
import 'package:finance_copilot/services/domain/adjustment_items.dart';
import 'package:finance_copilot/services/domain/expense_offsets.dart';
import 'package:flutter_test/flutter_test.dart';

Transaction _tx(int id, double amount, DateTime date) => Transaction(
  id: id,
  accountId: 1,
  operationDate: date,
  valueDate: date,
  amount: amount,
  description: 'tx $id',
  status: TransactionStatus.settled,
  currency: 'EUR',
  tags: '[]',
  createdAt: date,
);

ExpenseOffset _link(int id, int expenseId, double amount, {int? refund, int? income}) => ExpenseOffset(
  id: id,
  expenseId: expenseId,
  refundTransactionId: refund,
  incomeId: income,
  amount: amount,
  createdAt: DateTime(2026, 1, 1),
);

ExtraordinaryEvent _event(int id, {required EventDirection direction, required double total, required DateTime date, bool ephemeral = false}) =>
    ExtraordinaryEvent(
      id: id,
      name: 'event $id',
      direction: direction,
      treatment: EventTreatment.instant,
      totalAmount: total,
      currency: 'EUR',
      eventDate: date,
      isEphemeral: ephemeral,
      isActive: true,
      createdAt: date,
      updatedAt: date,
    );

ExtraordinaryEventEntry _entry(int id, int eventId, DateTime date, double amount) => ExtraordinaryEventEntry(
  id: id,
  eventId: eventId,
  date: date,
  amount: amount,
  entryKind: EventEntryKind.manual,
  description: '',
  createdAt: date,
);

void main() {
  final drawn = DateTime(2026, 12, 11), paidBack = DateTime(2026, 12, 14), payslip = DateTime(2026, 12, 27);
  // A credit line whose entry is the 2,626.73 paid on the 11th.
  final creditLine = AdjustmentInputs(
    events: [_event(5, direction: EventDirection.inflow, total: 200000, date: DateTime(2026, 7, 8), ephemeral: true)],
    entriesByEvent: {
      5: [_entry(1, 5, drawn, 2626.73)],
    },
    reimbursementsByEvent: const {},
  );

  test("a refund of a credit line's drawdown is the credit line's: what came back, the day it came", () {
    final ledger = resolveLedger(
      transactions: [_tx(1, -2626.73, drawn), _tx(2, 1313.37, paidBack), _tx(3, -50, drawn), _tx(4, 50, paidBack)],
      adjustments: creditLine,
      offsets: OffsetInputs(links: [_link(10, 1, 1313.37, refund: 2), _link(11, 3, 50, refund: 4)], incomes: const {}),
    );
    expect(ledger.adjustmentEvents, {1: 5});
    expect(ledger.eventRefunds, [
      (eventId: 5, day: paidBack, expenseDay: drawn, amount: 1313.37, currency: 'EUR'),
    ], reason: "the 50 paid back is no event's");
  });

  test("a payslip's refund of a drawdown came the day of the payslip", () {
    final record = Income(id: 7, date: payslip, valueDate: payslip, amount: 300, type: IncomeType.refund, currency: 'EUR', createdAt: payslip);
    final ledger = resolveLedger(
      transactions: [_tx(1, -2626.73, drawn)],
      adjustments: creditLine,
      offsets: OffsetInputs(links: [_link(10, 1, 300, income: 7)], incomes: {7: record}),
    );
    expect(ledger.eventRefunds, [(eventId: 5, day: payslip, expenseDay: drawn, amount: 300.0, currency: 'EUR')]);
  });

  test("a refund of an event's purchase is that event's", () {
    final bought = DateTime(2026, 3, 26);
    final car = AdjustmentInputs(
      events: [_event(2, direction: EventDirection.outflow, total: 20400, date: bought)],
      entriesByEvent: const {},
      reimbursementsByEvent: const {},
    );
    final ledger = resolveLedger(
      transactions: [_tx(1, -20400, bought), _tx(2, 400, DateTime(2026, 4, 2))],
      adjustments: car,
      offsets: OffsetInputs(links: [_link(10, 1, 400, refund: 2)], incomes: const {}),
    );
    expect(ledger.eventRefunds, [(eventId: 2, day: DateTime(2026, 4, 2), expenseDay: bought, amount: 400.0, currency: 'EUR')]);
  });

  test('no link, or a link to a row no event accounts for: no refund of an event', () {
    expect(resolveLedger(transactions: [_tx(1, -2626.73, drawn), _tx(2, 1313.37, paidBack)], adjustments: creditLine).eventRefunds, isEmpty);
    final elsewhere = resolveLedger(
      transactions: [_tx(1, -100, drawn), _tx(2, 100, paidBack)],
      adjustments: creditLine,
      offsets: OffsetInputs(links: [_link(10, 1, 100, refund: 2)], incomes: const {}),
    );
    expect(elsewhere.adjustmentEvents, isEmpty);
    expect(elsewhere.eventRefunds, isEmpty);
  });

  test("a refund of an expense no event accounts for is owed back from the expense's day until it came, one per link", () {
    final record = Income(id: 7, date: payslip, valueDate: payslip, amount: 300, type: IncomeType.refund, currency: 'EUR', createdAt: payslip);
    final ledger = resolveLedger(
      transactions: [_tx(1, -2626.73, drawn), _tx(2, 1313.37, paidBack), _tx(3, -50, drawn), _tx(4, 50, paidBack), _tx(5, -400, drawn)],
      adjustments: creditLine,
      offsets: OffsetInputs(
        links: [_link(10, 1, 1313.37, refund: 2), _link(11, 3, 50, refund: 4), _link(12, 5, 100, refund: 4), _link(13, 5, 300, income: 7)],
        incomes: {7: record},
      ),
    );
    expect(ledger.owedRefunds, [
      (day: paidBack, expenseDay: drawn, amount: 50.0, currency: 'EUR'),
      (day: payslip, expenseDay: drawn, amount: 300.0, currency: 'EUR'),
    ], reason: "the drawdown's refund is the credit line's; the 100 of the 50 inflow does not fit, it applies to none");
    expect(ledger.eventRefunds.single.amount, 1313.37);
  });
}
