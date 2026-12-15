import 'dart:io';

import 'package:drift/native.dart';
import 'package:finance_copilot/database/database.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:path/path.dart' as p;
import 'package:sqlite3/sqlite3.dart' as sqlite;

/// Migration 51: the expense_offsets table (the parts of expenses refunds
/// paid back), and the startup purge of a link whose side is gone.
void main() {
  late Directory dir;
  late String path;

  setUp(() async {
    dir = await Directory.systemTemp.createTemp('fc_migration_v51_');
    path = p.join(dir.path, 'migration.db');
  });

  tearDown(() async {
    await dir.delete(recursive: true);
  });

  Future<void> currentDb() async {
    final db = AppDatabase.forTesting(NativeDatabase(File(path)));
    await db.select(db.accounts).get();
    await db.close();
  }

  Future<Set<String>> tables(AppDatabase db) async => {
    for (final r in await db.customSelect("SELECT name FROM sqlite_master WHERE type = 'table'").get()) r.read<String>('name'),
  };

  test('v50 → v51 creates expense_offsets with its constraints', () async {
    await currentDb();
    final raw = sqlite.sqlite3.open(path);
    try {
      raw.execute('DROP TABLE expense_offsets');
      raw.execute('PRAGMA user_version = 50');
    } finally {
      raw.close();
    }

    final db = AppDatabase.forTesting(NativeDatabase(File(path)));
    addTearDown(db.close);
    expect((await db.customSelect('PRAGMA user_version').get()).first.read<int>('user_version'), 51);
    expect(await tables(db), contains('expense_offsets'));

    final account = await db.into(db.accounts).insert(AccountsCompanion.insert(name: 'Main'));
    Future<int> tx(double amount) => db
        .into(db.transactions)
        .insert(
          TransactionsCompanion.insert(accountId: account, operationDate: DateTime(2026, 1, 1), valueDate: DateTime(2026, 1, 1), amount: amount),
        );
    final expense = await tx(-10), refund = await tx(10);
    await db.customStatement('INSERT INTO expense_offsets (expense_id, refund_transaction_id, amount) VALUES ($expense, $refund, 5)');
    // Exactly one source, and a positive amount.
    for (final bad in [
      'INSERT INTO expense_offsets (expense_id, amount) VALUES ($expense, 5)',
      'INSERT INTO expense_offsets (expense_id, refund_transaction_id, income_id, amount) VALUES ($expense, $refund, 1, 5)',
      'INSERT INTO expense_offsets (expense_id, refund_transaction_id, amount) VALUES ($expense, $refund, 0)',
    ]) {
      await expectLater(db.customStatement(bad), throwsA(anything), reason: bad);
    }
    expect(await db.select(db.expenseOffsets).get(), hasLength(1));
  });

  test('a link whose transaction or income record is gone is purged when the database opens; the others stay', () async {
    final db = AppDatabase.forTesting(NativeDatabase(File(path)));
    final account = await db.into(db.accounts).insert(AccountsCompanion.insert(name: 'Main'));
    Future<int> tx(double amount) => db
        .into(db.transactions)
        .insert(
          TransactionsCompanion.insert(accountId: account, operationDate: DateTime(2026, 1, 1), valueDate: DateTime(2026, 1, 1), amount: amount),
        );
    final expense = await tx(-100), refund = await tx(50);
    final income = await db
        .into(db.incomes)
        .insert(IncomesCompanion.insert(date: DateTime(2026, 1, 2), valueDate: DateTime(2026, 1, 2), amount: 20));
    await db.close();

    final raw = sqlite.sqlite3.open(path);
    try {
      raw.execute('INSERT INTO expense_offsets (expense_id, refund_transaction_id, amount) VALUES ($expense, $refund, 50)');
      raw.execute('INSERT INTO expense_offsets (expense_id, income_id, amount) VALUES ($expense, $income, 20)');
      raw.execute('INSERT INTO expense_offsets (expense_id, refund_transaction_id, amount) VALUES (999, $refund, 1)');
      raw.execute('INSERT INTO expense_offsets (expense_id, refund_transaction_id, amount) VALUES ($expense, 998, 1)');
      raw.execute('INSERT INTO expense_offsets (expense_id, income_id, amount) VALUES ($expense, 997, 1)');
    } finally {
      raw.close();
    }

    final reopened = AppDatabase.forTesting(NativeDatabase(File(path)));
    addTearDown(reopened.close);
    final kept = await reopened.select(reopened.expenseOffsets).get();
    expect([for (final l in kept) (l.expenseId, l.refundTransactionId, l.incomeId)], [(expense, refund, null), (expense, null, income)]);
  });
}
