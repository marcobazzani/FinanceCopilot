// A row a refund link explains — an expense paid back in full, a refund used
// in full — takes no part in categorization, but keeps the category it has:
// unlinking the refund gives the row back as it was. Every other row the
// ledger explains (a transfer leg, a cancelled row) still loses its category.
import 'package:drift/drift.dart' hide isNull, isNotNull;
import 'package:drift/native.dart';
import 'package:finance_copilot/database/database.dart';
import 'package:finance_copilot/database/tables.dart';
import 'package:finance_copilot/services/classification/ledger_roles.dart';
import 'package:finance_copilot/services/classification/rule_service.dart';
import 'package:finance_copilot/services/classification/transaction_classifier_service.dart';
import 'package:finance_copilot/services/domain/expense_offset_service.dart';
import 'package:finance_copilot/services/domain/expense_offsets.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  late AppDatabase db;
  late TransactionClassifierService classifier;
  late int main, card, shopping, refunds;

  setUp(() async {
    db = AppDatabase.forTesting(NativeDatabase.memory());
    classifier = TransactionClassifierService(db);
    main = await db.into(db.accounts).insert(AccountsCompanion.insert(name: 'Main'));
    card = await db.into(db.accounts).insert(AccountsCompanion.insert(name: 'Card'));
    Future<int> category(String key) async => (await (db.select(db.categories)..where((c) => c.key.equals(key))).getSingle()).id;
    shopping = await category('groceries');
    refunds = await category('refunds');
  });
  tearDown(() => db.close());

  Future<int> row(int account, int day, double amount, String desc, {int? categoryId, TransactionStatus? status}) => db
      .into(db.transactions)
      .insert(
        TransactionsCompanion.insert(
          accountId: account,
          operationDate: DateTime(2026, 3, day),
          valueDate: DateTime(2026, 3, day),
          amount: amount,
          description: Value(desc),
          merchantKey: Value(desc.toUpperCase()),
          categoryId: Value(categoryId),
          status: Value.absentIfNull(status),
        ),
      );

  Future<int?> categoryOf(int id) async => (await (db.select(db.transactions)..where((t) => t.id.equals(id))).getSingle()).categoryId;

  test('classifying keeps the category of the rows a refund explains, and clears that of a transfer leg', () async {
    final shoes = await row(main, 1, -80, 'Shoes', categoryId: shopping);
    final back = await row(main, 9, 80, 'Shoes back', categoryId: refunds);
    final out = await row(main, 5, -500, 'To card', categoryId: shopping);
    final inflow = await row(card, 5, 500, 'From main', categoryId: refunds);
    final voided = await row(main, 6, -15, 'Voided', categoryId: shopping, status: TransactionStatus.cancelled);
    await ExpenseOffsetService(db).link(RefundSource.transaction(back), {shoes: 80});
    // A rule that would give the refund another category, were it classified.
    await RuleService(db).create(pattern: 'SHOESBACK', categoryId: shopping, matchType: RuleMatchType.merchantKey);

    final ledger = await classifier.loadLedger();
    expect(ledger.roles[shoes], LedgerRole.refunded);
    expect(ledger.roles[back], LedgerRole.refund);
    expect(ledger.offsets.isFullyRefunded(ledger.transactions.firstWhere((t) => t.id == shoes)), isTrue);

    await classifier.reapplyAll();
    expect(await categoryOf(shoes), shopping);
    expect(await categoryOf(back), refunds, reason: 'no rule touches it while the link explains it');
    expect(await categoryOf(out), isNull);
    expect(await categoryOf(inflow), isNull);
    expect(await categoryOf(voided), isNull);

    // Unlinked, both take part again as they were.
    final link = (await db.select(db.expenseOffsets).get()).single;
    await ExpenseOffsetService(db).unlink(link.id);
    final after = await classifier.loadLedger();
    expect(after.roles.containsKey(shoes), isFalse);
    expect(after.roles.containsKey(back), isFalse);
    expect(await categoryOf(shoes), shopping);
  });
}
