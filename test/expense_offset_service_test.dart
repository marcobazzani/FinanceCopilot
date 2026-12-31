// The links between refunds and the expenses they pay back: written only
// when both sides are what they must be and fit, deleted with either side,
// carried over when an import replaces the rows they name, and guarded
// against an edit that would leave a side less than its links hold.
import 'package:drift/drift.dart' hide isNull, isNotNull;
import 'package:drift/native.dart';
import 'package:finance_copilot/database/database.dart';
import 'package:finance_copilot/database/tables.dart';
import 'package:finance_copilot/services/domain/account_service.dart';
import 'package:finance_copilot/services/domain/expense_offset_service.dart';
import 'package:finance_copilot/services/domain/expense_offsets.dart';
import 'package:finance_copilot/services/domain/income_service.dart';
import 'package:finance_copilot/services/domain/transaction_service.dart';
import 'package:finance_copilot/services/import/import_service.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  late AppDatabase db;
  late ExpenseOffsetService offsets;
  late int acct;

  setUp(() async {
    db = AppDatabase.forTesting(NativeDatabase.memory());
    offsets = ExpenseOffsetService(db);
    acct = await db.into(db.accounts).insert(AccountsCompanion.insert(name: 'Main'));
  });
  tearDown(() => db.close());

  Future<int> row(
    double amount, {
    int? account,
    DateTime? on,
    String currency = 'EUR',
    TransactionStatus status = TransactionStatus.settled,
    String description = '',
  }) => db
      .into(db.transactions)
      .insert(
        TransactionsCompanion.insert(
          accountId: account ?? acct,
          operationDate: on ?? DateTime(2026, 3, 1),
          valueDate: on ?? DateTime(2026, 3, 1),
          amount: amount,
          description: Value(description),
          currency: Value(currency),
          status: Value(status),
        ),
      );

  Future<int> income(double amount, {IncomeType type = IncomeType.refund, String currency = 'EUR'}) =>
      IncomeService(db).create(date: DateTime(2026, 3, 27), amount: amount, type: type, currency: currency);

  Future<List<ExpenseOffset>> links() => (db.select(db.expenseOffsets)..orderBy([(o) => OrderingTerm.asc(o.id)])).get();

  group('link', () {
    test('writes one link per expense, in cents; the inputs carry the income records links name', () async {
      final a = await row(-30), b = await row(-20), refund = await row(50.004);
      await offsets.link(RefundSource.transaction(refund), {a: 30.0049, b: 20});
      final written = await links();
      expect(
        [for (final l in written) (l.expenseId, l.refundTransactionId, l.incomeId, l.amount)],
        [(a, refund, null, 30.0), (b, refund, null, 20.0)],
      );
      expect(await offsets.usedOf(RefundSource.transaction(refund)), 50);
      expect(await offsets.refundedOf([a, b, 999]), {a: 30, b: 20});
      expect(await offsets.amountOf(RefundSource.transaction(refund)), (amount: 50.004, currency: 'EUR', categoryId: null));

      final payslip = await income(409.11);
      final c = await row(-300);
      await offsets.link(RefundSource.income(payslip), {c: 300});
      final inputs = await offsets.getInputs();
      expect(inputs.links, hasLength(3));
      expect(inputs.incomes.keys, [payslip], reason: 'only the records a link names');
      expect(await offsets.linksOf(incomeId: payslip), hasLength(1));
      expect((await offsets.linksOf(transactionId: refund)).map((l) => l.expenseId), [a, b]);
      expect((await offsets.linksOf(transactionId: a)).single.refundTransactionId, refund);
      expect(await offsets.amountOf(const RefundSource.income(999)), isNull);
    });

    test('refused, nothing written: a side that is not what it must be, or more than what is left', () async {
      final expense = await row(-100),
          refund = await row(60),
          outflow = await row(-10),
          cancelled = await row(40, status: TransactionStatus.cancelled);
      final usd = await row(-10, currency: 'USD'),
          cancelledExpense = await row(-10, status: TransactionStatus.cancelled),
          salary = await income(2000, type: IncomeType.income);
      final source = RefundSource.transaction(refund);
      final refusals = <String, Future<void> Function()>{
        'no expense': () => offsets.link(source, {}),
        'an outflow as the refund': () => offsets.link(RefundSource.transaction(outflow), {expense: 5}),
        'a cancelled refund': () => offsets.link(RefundSource.transaction(cancelled), {expense: 5}),
        'a missing refund': () => offsets.link(const RefundSource.transaction(999), {expense: 5}),
        'an income record that is no refund': () => offsets.link(RefundSource.income(salary), {expense: 5}),
        'a zero amount': () => offsets.link(source, {expense: 0.001}),
        'a negative amount': () => offsets.link(source, {expense: -5}),
        'an inflow as the expense': () => offsets.link(source, {refund: 5}),
        'another currency': () => offsets.link(source, {usd: 5}),
        'a cancelled expense': () => offsets.link(source, {cancelledExpense: 5}),
        'a missing expense': () => offsets.link(source, {999: 5}),
        'more than the refund': () => offsets.link(source, {expense: 60.01}),
      };
      for (final MapEntry(key: why, value: attempt) in refusals.entries) {
        await expectLater(attempt(), throwsArgumentError, reason: why);
      }
      expect(await links(), isEmpty);

      // What is already linked counts, on both sides.
      await offsets.link(source, {expense: 50});
      await expectLater(offsets.link(source, {expense: 10.01}), throwsArgumentError, reason: 'the refund has 10 left');
      final other = await row(80);
      await expectLater(offsets.link(RefundSource.transaction(other), {expense: 50.01}), throwsArgumentError, reason: 'the expense has 50 left');
      await offsets.link(RefundSource.transaction(other), {expense: 50});
      expect(await offsets.refundedOf([expense]), {expense: 100});
      expect(await links(), hasLength(2));
    });

    test('unlink removes one link and leaves the others', () async {
      final a = await row(-30), b = await row(-20), refund = await row(50);
      await offsets.link(RefundSource.transaction(refund), {a: 30, b: 20});
      final first = (await links()).first;
      expect(await offsets.unlink(first.id), 1);
      expect((await links()).map((l) => l.expenseId), [b]);
    });

    test('an amount set: the same link, within what both sides leave once their other links are out', () async {
      // The refund of 100 pays 40 of the 60 of a and 30 of the 80 of b; another refund paid 10 of a.
      final a = await row(-60), b = await row(-80), refund = await row(100), other = await row(10);
      final source = RefundSource.transaction(refund);
      await offsets.link(source, {a: 40, b: 30});
      await offsets.link(RefundSource.transaction(other), {a: 10});
      final [ofA, ofB, ofOther] = await links();
      expect(await offsets.roomOf(ofA.id), 50, reason: 'a leaves 60 − 10, the refund 100 − 30: the least');
      expect(await offsets.roomOf(999), isNull);

      await offsets.setAmount(ofA.id, 50);
      final set = (await links()).first;
      expect((set.id, set.expenseId, set.refundTransactionId, set.amount, set.createdAt), (ofA.id, a, refund, 50.0, ofA.createdAt));
      expect(await offsets.usedOf(source), 80);
      expect(await offsets.roomOf(ofA.id), 50, reason: 'its own amount is no part of what holds it back');

      final refusals = <String, Future<void> Function()>{
        'more than the expense leaves': () => offsets.setAmount(ofA.id, 50.01),
        'more than the refund leaves': () => offsets.setAmount(ofB.id, 50.01),
        'nothing': () => offsets.setAmount(ofA.id, 0.004),
        'a link that is gone': () => offsets.setAmount(999, 5),
      };
      for (final MapEntry(key: why, value: attempt) in refusals.entries) {
        await expectLater(attempt(), throwsArgumentError, reason: why);
      }
      expect([for (final l in await links()) (l.id, l.amount)], [(ofA.id, 50.0), (ofB.id, 30.0), (ofOther.id, 10.0)]);
    });

    test('a relink: the links replaced give their amount back to the new ones, in one go; refused, they stay', () async {
      final shoes = await row(-80), train = await row(-30), dinner = await row(-70), refund = await row(100);
      final source = RefundSource.transaction(refund);
      await offsets.link(source, {shoes: 80, train: 20});
      final [toShoes, toTrain] = await links();

      // All of the refund was used: what the shoes held moves to the dinner and the rest of the train.
      await offsets.link(source, {dinner: 70, train: 10}, replacing: {toShoes.id});
      expect([for (final l in await links()) (l.expenseId, l.amount)], [(train, 20.0), (dinner, 70.0), (train, 10.0)]);
      expect(await offsets.usedOf(source), 100);

      final other = await row(50);
      final [_, toDinner, _] = await links();
      final refusals = <String, Future<void> Function()>{
        "another refund's link": () => offsets.link(RefundSource.transaction(other), {shoes: 5}, replacing: {toDinner.id}),
        'a link that is gone': () => offsets.link(source, {shoes: 5}, replacing: {toShoes.id}),
        'more than the link held': () => offsets.link(source, {shoes: 70.01}, replacing: {toDinner.id}),
        'more than the expense': () => offsets.link(source, {train: 1}, replacing: {toDinner.id}),
      };
      for (final MapEntry(key: why, value: attempt) in refusals.entries) {
        await expectLater(attempt(), throwsArgumentError, reason: why);
        expect([for (final l in await links()) l.id], [toTrain.id, toDinner.id, toDinner.id + 1], reason: '$why: nothing deleted');
      }
    });

    test('watchInputs emits again once a link is written', () async {
      final a = await row(-30), refund = await row(50);
      final seen = <int>[];
      final sub = offsets.watchInputs().listen((i) => seen.add(i.links.length));
      addTearDown(sub.cancel);
      await pumpEventQueue();
      await offsets.link(RefundSource.transaction(refund), {a: 30});
      await pumpEventQueue();
      expect(seen.first, 0);
      expect(seen.last, 1);
    });
  });

  group('deleting a side deletes its links, never the other side', () {
    late int expense, refund, other, payslip;
    setUp(() async {
      expense = await row(-100);
      other = await row(-40);
      refund = await row(60);
      payslip = await income(40);
      await offsets.link(RefundSource.transaction(refund), {expense: 60});
      await offsets.link(RefundSource.income(payslip), {other: 40});
    });

    test('a transaction, either side', () async {
      await TransactionService(db).delete(refund);
      expect((await links()).map((l) => l.incomeId), [payslip]);
      await TransactionService(db).delete(other);
      expect(await links(), isEmpty);
      expect(await (db.select(db.incomes)).get(), hasLength(1));
      expect(await (db.select(db.transactions)..where((t) => t.id.equals(expense))).getSingleOrNull(), isNotNull);
    });

    test('several transactions', () async {
      await TransactionService(db).deleteMany([expense, other]);
      expect(await links(), isEmpty);
    });

    test("an account's transactions, or the account", () async {
      final second = await db.into(db.accounts).insert(AccountsCompanion.insert(name: 'Card'));
      final elsewhere = await row(-10, account: second), back = await row(10, account: second);
      await offsets.link(RefundSource.transaction(back), {elsewhere: 10});
      await TransactionService(db).deleteByAccount(acct);
      expect((await links()).map((l) => l.expenseId), [elsewhere]);
      await AccountService(db).deleteMany([second]);
      expect(await links(), isEmpty);
    });

    test('an income record', () async {
      await IncomeService(db).delete(payslip);
      expect((await links()).map((l) => l.refundTransactionId), [refund]);
      final again = await income(10);
      await offsets.link(RefundSource.income(again), {expense: 10});
      await IncomeService(db).deleteMany([again]);
      expect((await links()).map((l) => l.refundTransactionId), [refund]);
    });
  });

  group('an edit the links no longer fit is refused', () {
    test('of an expense: less than came back for it, another currency, cancelled or no outflow', () async {
      final expense = await row(-100), refund = await row(60);
      expect(await offsets.conflictForTransaction(expense, amount: -100, currency: 'EUR', status: TransactionStatus.settled), isNull);
      await offsets.link(RefundSource.transaction(refund), {expense: 60});
      expect(await offsets.conflictForTransaction(expense, amount: -100, currency: 'EUR', status: TransactionStatus.pending), isNull);
      expect(await offsets.conflictForTransaction(expense, amount: -60, currency: 'EUR', status: TransactionStatus.settled), isNull);
      expect(await offsets.conflictForTransaction(expense, amount: -59.99, currency: 'EUR', status: TransactionStatus.settled), (linked: 60.0));
      expect(await offsets.conflictForTransaction(expense, amount: 100, currency: 'EUR', status: TransactionStatus.settled), isNotNull);
      expect(await offsets.conflictForTransaction(expense, amount: -100, currency: 'USD', status: TransactionStatus.settled), isNotNull);
      expect(await offsets.conflictForTransaction(expense, amount: -100, currency: 'EUR', status: TransactionStatus.cancelled), isNotNull);
    });

    test('of a refund: less than it paid back, or no inflow', () async {
      final expense = await row(-100), refund = await row(60);
      await offsets.link(RefundSource.transaction(refund), {expense: 45.5});
      expect(await offsets.conflictForTransaction(refund, amount: 45.5, currency: 'EUR', status: TransactionStatus.settled), isNull);
      expect(await offsets.conflictForTransaction(refund, amount: 45.49, currency: 'EUR', status: TransactionStatus.settled), (linked: 45.5));
      expect(await offsets.conflictForTransaction(refund, amount: -60, currency: 'EUR', status: TransactionStatus.settled), isNotNull);
    });

    test('of an income record: less than it paid back, another currency, or no refund', () async {
      final expense = await row(-300), payslip = await income(409.11);
      expect(
        await offsets.conflictForIncome(payslip, amount: 1, currency: 'EUR', type: IncomeType.income),
        isNull,
        reason: 'no link',
      );
      await offsets.link(RefundSource.income(payslip), {expense: 300});
      expect(await offsets.conflictForIncome(payslip, amount: 300, currency: 'EUR', type: IncomeType.refund), isNull);
      expect(await offsets.conflictForIncome(payslip, amount: 299.99, currency: 'EUR', type: IncomeType.refund), (linked: 300.0));
      expect(await offsets.conflictForIncome(payslip, amount: 409.11, currency: 'CHF', type: IncomeType.refund), isNotNull);
      expect(await offsets.conflictForIncome(payslip, amount: 409.11, currency: 'EUR', type: IncomeType.income), isNotNull);
    });
  });

  group('carried over when an import replaces the rows', () {
    Transaction t(int id, double amount, DateTime booked, String description) => Transaction(
      id: id,
      accountId: 1,
      operationDate: booked,
      valueDate: booked,
      amount: amount,
      description: description,
      status: TransactionStatus.settled,
      currency: 'EUR',
      tags: '[]',
      createdAt: booked,
    );

    test('replacementOf: the same booking day, cents and description, each new row once, the lowest ids first', () {
      final d = DateTime(2026, 3, 1);
      final replaced = [t(1, -10, d, 'Coffee'), t(2, -10, d, 'Coffee'), t(3, -10.001, d, 'Tea'), t(4, -5, d, 'Gone')];
      final fresh = [
        t(12, -10, d, 'Coffee'),
        t(11, -10, d, 'Coffee'),
        t(13, -10, d.add(const Duration(hours: 5)), 'Tea'),
        t(14, -5, d, 'Changed'),
      ];
      expect(replacementOf(replaced, fresh), {1: 11, 2: 12, 3: 13});
    });

    test('a re-import links the rows that replace the ones linked; a link whose row is gone is dropped', () async {
      final importer = ImportService(db);
      FilePreview statement({String refundAmount = '30.00'}) => FilePreview(
        columns: const ['Date', 'Description', 'Amount'],
        rows: [
          const {'Date': '2026-03-01', 'Description': 'Shoes', 'Amount': '-80.00'},
          const {'Date': '2026-03-02', 'Description': 'Groceries', 'Amount': '-40.00'},
          {'Date': '2026-03-09', 'Description': 'Shoes returned', 'Amount': refundAmount},
        ],
        totalRows: 3,
        numberLocale: 'en_US',
      );
      const mappings = [
        ColumnMapping(sourceColumn: 'Date', targetField: 'date'),
        ColumnMapping(sourceColumn: 'Description', targetField: 'description'),
        ColumnMapping(sourceColumn: 'Amount', targetField: 'amount'),
      ];
      Future<Map<String, int>> idsByDescription() async => {for (final r in await db.select(db.transactions).get()) r.description: r.id};

      await importer.importTransactions(preview: statement(), mappings: mappings, accountId: acct);
      var ids = await idsByDescription();
      // A payslip refund pays the groceries back: its side is no row of the import.
      final payslip = await income(15);
      await offsets.link(RefundSource.transaction(ids['Shoes returned']!), {ids['Shoes']!: 30});
      await offsets.link(RefundSource.income(payslip), {ids['Groceries']!: 15});

      await importer.importTransactions(preview: statement(), mappings: mappings, accountId: acct);
      final before = ids;
      ids = await idsByDescription();
      expect(ids['Shoes'], isNot(before['Shoes']), reason: 'the rows were replaced');
      expect(
        [for (final l in await links()) (l.expenseId, l.refundTransactionId, l.incomeId, l.amount)],
        [
          (ids['Shoes'], ids['Shoes returned'], null, 30.0),
          (ids['Groceries'], null, payslip, 15.0),
        ],
      );

      // The refund now reads differently: its row is gone, so is its link.
      await importer.importTransactions(
        preview: statement(refundAmount: '25.00'),
        mappings: mappings,
        accountId: acct,
      );
      ids = await idsByDescription();
      expect([for (final l in await links()) (l.expenseId, l.incomeId)], [(ids['Groceries'], payslip)]);
    });
  });
}
