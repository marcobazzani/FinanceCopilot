// A transaction the ledger already explains as a transfer (a pair across
// accounts, a card top-up, an FX exchange), a no-op or a cancelled line is
// never an adjustment: an event's entries only match the rows nothing else
// explains. An entry used to go to the oldest row of its day and amount, even
// a transfer leg in another account, and left the payment it was made for
// counted as spending.
import 'package:finance_copilot/database/database.dart';
import 'package:finance_copilot/database/tables.dart';
import 'package:finance_copilot/services/classification/ledger_roles.dart';
import 'package:finance_copilot/services/domain/adjustment_items.dart';
import 'package:flutter_test/flutter_test.dart';

Transaction _tx(
  int id,
  int account,
  double amount,
  DateTime date, {
  String description = '',
  BankEntryKind? kind,
  TransactionStatus status = TransactionStatus.settled,
}) => Transaction(
  id: id,
  accountId: account,
  operationDate: date,
  valueDate: date,
  amount: amount,
  description: description.isEmpty ? 'tx $id' : description,
  status: status,
  currency: 'EUR',
  tags: '[]',
  createdAt: date,
  entryKind: kind,
);

ExtraordinaryEvent _event(
  int id,
  String name, {
  EventDirection direction = EventDirection.outflow,
  EventTreatment treatment = EventTreatment.instant,
  double total = 1,
  required DateTime date,
  bool ephemeral = false,
}) => ExtraordinaryEvent(
  id: id,
  name: name,
  direction: direction,
  treatment: treatment,
  totalAmount: total,
  currency: 'EUR',
  eventDate: date,
  isEphemeral: ephemeral,
  isActive: true,
  createdAt: date,
  updatedAt: date,
);

ExtraordinaryEventEntry _entry(int id, int eventId, DateTime date, double amount, {EventEntryKind kind = EventEntryKind.manual}) =>
    ExtraordinaryEventEntry(id: id, eventId: eventId, date: date, amount: amount, entryKind: kind, description: '', createdAt: date);

void main() {
  const fineco = 1, revolut = 2;
  final day = DateTime(2026, 12, 11);
  final fido = _event(5, 'Fido Fideuram', direction: EventDirection.inflow, total: 200000, date: DateTime(2026, 7, 7), ephemeral: true);

  AdjustmentInputs fidoDrawdown(double amount, DateTime on) => AdjustmentInputs(
    events: [fido],
    entriesByEvent: {
      5: [_entry(230, 5, on, amount)],
    },
    reimbursementsByEvent: const {},
  );

  test('a credit-line drawdown goes to the payment, not to the card payment that is the other leg of a top-up', () {
    // Fineco pays Revolut by card, Revolut is topped up, Revolut pays the
    // bill: three rows of 2,626.73 on one day, the oldest the transfer leg.
    final transactions = [
      _tx(221046, fineco, -2626.73, day, description: 'Pagamento Visa Debit - Revolut', kind: BankEntryKind.cardPayment),
      _tx(222065, revolut, 2626.73, day, description: 'Ricarica', kind: BankEntryKind.cardTopUp),
      _tx(222066, revolut, -2626.73, day, description: 'E-distribuzione', kind: BankEntryKind.cardPayment),
    ];
    final r = resolveLedger(transactions: transactions, adjustments: fidoDrawdown(2626.73, day), financedLabel: (n) => 'Financed: $n');
    expect(r.roles[221046], LedgerRole.transfer);
    expect(r.roles[222065], LedgerRole.transfer);
    expect(r.roles[222066], LedgerRole.adjustment);
    expect(r.adjustmentLabels, {222066: 'Financed: Fido Fideuram'});
  });

  test('a no-op leg is never an adjustment: the entry takes the other row of its amount', () {
    final transactions = [
      _tx(1, fineco, -80, day), // a charge…
      _tx(2, fineco, 80, day), // …and its reversal: a no-op with one of the two charges
      _tx(3, fineco, -80, day),
    ];
    final r = resolveLedger(transactions: transactions, adjustments: fidoDrawdown(80, day));
    expect(r.roles[2], LedgerRole.noOp);
    final charges = [r.roles[1], r.roles[3]];
    expect(charges, unorderedEquals([LedgerRole.noOp, LedgerRole.adjustment]), reason: 'the leg of the no-op is not the drawdown');
    expect(r.adjustmentLabels.keys.single, r.roles[1] == LedgerRole.adjustment ? 1 : 3);
  });

  test('a cancelled row is never an adjustment, even the oldest of its amount', () {
    final transactions = [_tx(1, fineco, -80, day, status: TransactionStatus.cancelled), _tx(2, fineco, -80, day)];
    final r = resolveLedger(transactions: transactions, adjustments: fidoDrawdown(80, day));
    expect(r.roles[1], LedgerRole.cancelled);
    expect(r.roles[2], LedgerRole.adjustment);
  });

  test('an anchor the same day and amount as a transfer leg matches nothing', () {
    final event = _event(1, 'Car', total: 500, date: day);
    final transactions = [_tx(1, fineco, -500, day), _tx(2, revolut, 500, day)];
    final r = resolveLedger(
      transactions: transactions,
      adjustments: AdjustmentInputs(events: [event], entriesByEvent: const {}, reimbursementsByEvent: const {}),
    );
    expect(r.roles[1], LedgerRole.transfer);
    expect(r.roles[2], LedgerRole.transfer);
    expect(r.adjustmentLabels, isEmpty);
  });

  test('a scheduled step whose only row of its day and amount is a transfer leg stays a saving row', () {
    final car = _event(
      7,
      'Car',
      treatment: EventTreatment.spread,
      total: 1200,
      date: DateTime(2027, 1, 1),
    );
    final step = DateTime(2026, 12, 1);
    final transactions = [_tx(1, fineco, -100, step), _tx(2, revolut, 100, step)];
    final r = resolveLedger(
      transactions: transactions,
      adjustments: AdjustmentInputs(
        events: [car],
        entriesByEvent: {
          7: [_entry(1, 7, step, -100, kind: EventEntryKind.scheduled)],
        },
        reimbursementsByEvent: const {},
      ),
      savingForLabel: (n) => 'Saving for $n',
    );
    expect(r.adjustmentLabels, isEmpty, reason: 'the transfer is not the saving');
    expect([for (final i in r.savingItems) (i.date, i.amount, i.eventName)], [(step, -100.0, 'Car')]);
    expect(
      resolveSavingItems(
        transactions: transactions,
        adjustments: AdjustmentInputs(
          events: [car],
          entriesByEvent: {
            7: [_entry(1, 7, step, -100, kind: EventEntryKind.scheduled)],
          },
          reimbursementsByEvent: const {},
        ),
      ),
      hasLength(1),
    );
  });

  test('labels default to the event\'s name; the roles and the labels agree', () {
    final transactions = [_tx(1, revolut, -40, day)];
    final r = resolveLedger(transactions: transactions, adjustments: fidoDrawdown(40, day));
    expect(r.adjustmentLabels, {1: 'Fido Fideuram'});
    expect(resolveLedgerRoles(transactions: transactions, adjustments: fidoDrawdown(40, day)), {1: LedgerRole.adjustment});
  });

  test('no events: the pairs only, nothing labelled, no saving rows', () {
    final r = resolveLedger(transactions: [_tx(1, fineco, -5, day), _tx(2, revolut, 5, day)], adjustments: AdjustmentInputs.empty);
    expect(r.roles, {1: LedgerRole.transfer, 2: LedgerRole.transfer});
    expect(r.adjustmentLabels, isEmpty);
    expect(r.savingItems, isEmpty);
  });
}
