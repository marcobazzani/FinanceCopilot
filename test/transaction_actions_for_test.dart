// Which actions a transaction takes: one list, shown by its editor and by its
// ledger row's menu. An outflow the ledger explains otherwise (a transfer, a
// no-op, an adjustment, a cancelled row) takes none: neither a credit line's
// drawdown nor a spread's anchor would match it, and both would count all the
// same. One refunded in full keeps them: a credit line may have paid it.
import 'package:flutter_test/flutter_test.dart';

import 'package:finance_copilot/database/database.dart';
import 'package:finance_copilot/database/tables.dart';
import 'package:finance_copilot/services/classification/ledger_roles.dart';
import 'package:finance_copilot/ui/screens/events/transaction_actions.dart';

Transaction tx(double amount) => Transaction(
  id: 1,
  accountId: 1,
  operationDate: DateTime(2026, 1, 10),
  valueDate: DateTime(2026, 1, 10),
  amount: amount,
  description: 'tx',
  status: TransactionStatus.settled,
  currency: 'EUR',
  tags: '[]',
  createdAt: DateTime(2026, 1, 10),
);

void main() {
  const outflowActions = [TransactionAction.assignToCreditLine, TransactionAction.spreadSpending];
  const inflowActions = [TransactionAction.flagAsIncome, TransactionAction.markAsRefund];

  test('an outflow the ledger leaves to the cash flow takes both its actions', () {
    expect(transactionActionsFor(tx(-20), null), outflowActions);
  });

  test('an outflow refunded in full keeps them', () {
    expect(transactionActionsFor(tx(-20), LedgerRole.refunded), outflowActions);
  });

  test('an outflow the ledger explains otherwise takes none', () {
    for (final role in [LedgerRole.transfer, LedgerRole.noOp, LedgerRole.adjustment, LedgerRole.cancelled]) {
      expect(transactionActionsFor(tx(-20), role), isEmpty, reason: role.name);
    }
  });

  test('an inflow is income; it pays expenses back unless the ledger explains it otherwise', () {
    expect(transactionActionsFor(tx(80), null), inflowActions);
    expect(transactionActionsFor(tx(80), LedgerRole.refund), inflowActions, reason: 'what is left of it still pays back');
    for (final role in [LedgerRole.transfer, LedgerRole.noOp, LedgerRole.adjustment, LedgerRole.cancelled]) {
      expect(transactionActionsFor(tx(80), role), [TransactionAction.flagAsIncome], reason: role.name);
    }
  });

  test('a zero amount reads as an inflow, as its ledger row shows it', () {
    expect(transactionActionsFor(tx(0), null), inflowActions);
  });
}
