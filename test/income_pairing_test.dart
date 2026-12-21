// Pairing money in with the Income records that hold it: a record of its day
// and amount; several records of its day adding up to it (a payslip's salary
// and refund in one credit); a record of its amount a few days apart. A
// record pairs once. And what that tells of an inflow marked as a refund: a
// payslip's refund record it carries is the refund to link; records that are
// income only hold all of it as income.
import 'package:drift/native.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:finance_copilot/database/database.dart';
import 'package:finance_copilot/database/tables.dart';
import 'package:finance_copilot/services/domain/expense_offset_service.dart';
import 'package:finance_copilot/services/domain/expense_offsets.dart';
import 'package:finance_copilot/services/domain/income_pairing.dart';
import 'package:finance_copilot/services/domain/income_service.dart';

void main() {
  PairingItem item(int id, DateTime day, int cents) => (id: id, day: day, cents: cents);
  final d15 = DateTime(2026, 3, 15);

  group('pairInflowsWithRecords', () {
    test('a record of the same day and amount', () {
      expect(pairInflowsWithRecords([item(1, d15, 300000)], [item(10, d15, 300000)]), {
        1: [10],
      });
    });

    test("several records of the day adding up to one credit: a payslip's salary and refund", () {
      expect(
        pairInflowsWithRecords([item(1, d15, 340911)], [item(10, d15, 300000), item(11, d15, 40911), item(12, d15, 999)]),
        {
          1: [10, 11],
        },
      );
    });

    test('a record of the amount a few days apart, never further', () {
      expect(pairInflowsWithRecords([item(1, d15, 12000)], [item(10, DateTime(2026, 3, 11), 12000)]), {
        1: [10],
      });
      expect(pairInflowsWithRecords([item(1, d15, 12000)], [item(10, DateTime(2026, 3, 1), 12000)]), isEmpty);
    });

    test('a record pairs once; the same day beats a few days apart', () {
      final pairs = pairInflowsWithRecords(
        [item(1, DateTime(2026, 3, 12), 5000), item(2, d15, 5000)],
        [item(10, d15, 5000), item(11, DateTime(2026, 3, 13), 5000)],
      );
      expect(pairs, {
        2: [10],
        1: [11],
      });
    });

    test('no record of its amount: the inflow is not paired', () {
      expect(pairInflowsWithRecords([item(1, d15, 55250)], [item(10, d15, 476908)]), isEmpty);
    });
  });

  group('ExpenseOffsetService.recordsHeldBy', () {
    late AppDatabase db;
    late int account;
    setUp(() async {
      db = AppDatabase.forTesting(NativeDatabase.memory());
      account = await db.into(db.accounts).insert(AccountsCompanion.insert(name: 'Main'));
    });
    tearDown(() => db.close());

    Future<int> inflow(double amount, DateTime day) =>
        db.into(db.transactions).insert(TransactionsCompanion.insert(accountId: account, operationDate: day, valueDate: day, amount: amount));

    test("a payslip's credit carrying a refund record: that record, the first with something left", () async {
      final pay = await inflow(3409.11, d15);
      await IncomeService(db).create(date: d15, amount: 3000, currency: 'EUR');
      final refund = await IncomeService(db).create(date: d15, amount: 409.11, type: IncomeType.refund, currency: 'EUR');
      expect(await ExpenseOffsetService(db).recordsHeldBy(pay), (refundRecordId: refund, recordedAsIncome: null));
    });

    test('records that are income only hold all of it as income', () async {
      final pay = await inflow(3000, d15);
      await IncomeService(db).create(date: d15, amount: 3000, currency: 'EUR');
      expect(await ExpenseOffsetService(db).recordsHeldBy(pay), (refundRecordId: null, recordedAsIncome: d15));
    });

    test('money in no record holds, a record of another currency, an outflow: nothing', () async {
      final gift = await inflow(552.50, d15);
      await IncomeService(db).create(date: d15, amount: 552.50, currency: 'USD');
      final spent = await inflow(-3000, d15);
      await IncomeService(db).create(date: d15, amount: 3000, currency: 'EUR');
      const none = (refundRecordId: null, recordedAsIncome: null);
      expect(await ExpenseOffsetService(db).recordsHeldBy(gift), none);
      expect(await ExpenseOffsetService(db).recordsHeldBy(spent), none);
      expect(await ExpenseOffsetService(db).recordsHeldBy(999), none);
    });

    test('a refund record used in full is still the refund: nothing of it is left to link', () async {
      final pay = await inflow(3409.11, d15);
      await IncomeService(db).create(date: d15, amount: 3000, currency: 'EUR');
      final refund = await IncomeService(db).create(date: d15, amount: 409.11, type: IncomeType.refund, currency: 'EUR');
      final expense = await inflow(-500, DateTime(2026, 3, 7));
      await ExpenseOffsetService(db).link(RefundSource.income(refund), {expense: 409.11});
      expect(await ExpenseOffsetService(db).recordsHeldBy(pay), (refundRecordId: refund, recordedAsIncome: null));
    });
  });
}
