// A credit-line drawdown flagged on a payment the same day a top-up of the
// same amount came in from another account: the payment is the adjustment in
// every view, and the top-up a transfer. The Fido entry used to go to the
// oldest row of its day and amount: in All accounts, the categorization and
// the Sankey that was the card payment from the other account (the top-up's
// other leg, a transfer), so the payment stayed spending; the payment's own
// account, pairing its rows alone, folded the top-up and the payment into a
// no-op.
import 'package:drift/drift.dart' hide isNotNull, isNull;
import 'package:drift/native.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:intl/date_symbol_data_local.dart';

import 'package:finance_copilot/database/database.dart';
import 'package:finance_copilot/database/providers.dart';
import 'package:finance_copilot/database/tables.dart';
import 'package:finance_copilot/l10n/app_strings.dart';
import 'package:finance_copilot/services/classification/category_service.dart';
import 'package:finance_copilot/services/classification/ledger_roles.dart';
import 'package:finance_copilot/services/classification/transaction_classifier_service.dart';
import 'package:finance_copilot/services/domain/extraordinary_event_service.dart';
import 'package:finance_copilot/services/providers/providers.dart';
import 'package:finance_copilot/ui/screens/accounts/account_detail_screen.dart';

void main() {
  const s = AppStrings.en;
  final day = DateTime(2026, 12, 11, 14, 35, 28);
  late AppDatabase db;
  late int fineco, revolut;
  late int cardPayment, topUp, payment;

  setUpAll(() async => initializeDateFormatting('en'));

  Future<int> tx(int account, double amount, String desc, BankEntryKind kind, {int? categoryId}) => db
      .into(db.transactions)
      .insert(
        TransactionsCompanion.insert(
          accountId: account,
          operationDate: day,
          valueDate: day,
          amount: amount,
          description: Value(desc),
          entryKind: Value(kind),
          categoryId: Value(categoryId),
        ),
      );

  setUp(() async {
    db = AppDatabase.forTesting(NativeDatabase.memory());
    fineco = await db.into(db.accounts).insert(AccountsCompanion.insert(name: 'Fineco'));
    revolut = await db.into(db.accounts).insert(AccountsCompanion.insert(name: 'Revolut'));
    final fuel = (await CategoryService(db).getByKey('carFuelTolls'))!.id;
    // Fineco pays Revolut by card, Revolut is topped up, Revolut pays the
    // bill — the card payment first, the oldest of the two outflows.
    cardPayment = await tx(fineco, -2626.73, 'Pagamento Visa Debit - Revolut', BankEntryKind.cardPayment);
    topUp = await tx(revolut, 2626.73, 'Ricarica', BankEntryKind.cardTopUp);
    payment = await tx(revolut, -2626.73, 'E-distribuzione', BankEntryKind.cardPayment, categoryId: fuel);
    final events = ExtraordinaryEventService(db);
    final fido = await events.create(
      name: 'Fido Fideuram',
      direction: EventDirection.inflow,
      treatment: EventTreatment.instant,
      totalAmount: 200000,
      currency: 'EUR',
      eventDate: DateTime(2026, 7, 7),
      isEphemeral: true,
    );
    // What flagging the payment as financed writes: its date and amount.
    await events.addManualEntry(eventId: fido, date: day, amount: 2626.73, description: 'E-distribuzione');
  });
  tearDown(() => db.close());

  Future<void> settle(WidgetTester tester) async {
    for (var i = 0; i < 12; i++) {
      await tester.pump(const Duration(milliseconds: 60));
    }
  }

  Future<void> pump(WidgetTester tester, int? accountId) async {
    tester.view.physicalSize = const Size(1200, 1800);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    final account = accountId == null
        ? buildAllAccountsVirtual('All accounts')
        : await (db.select(db.accounts)..where((a) => a.id.equals(accountId))).getSingle();
    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          databaseProvider.overrideWithValue(db),
          appLocaleProvider.overrideWith((ref) => Stream.value('en_US')),
          baseCurrencyProvider.overrideWith((ref) => Stream.value('EUR')),
          privacyModeProvider.overrideWith((ref) => false),
          convertedAccountStatsProvider.overrideWith((ref) async => const <int, double?>{}),
        ],
        child: MaterialApp(home: AccountDetailScreen(account: account)),
      ),
    );
    await settle(tester);
  }

  Future<void> unmount(WidgetTester tester) async {
    await tester.pumpWidget(const SizedBox.shrink());
    await tester.pump(const Duration(milliseconds: 100));
  }

  final financed = find.text(s.financedForLabel('Fido Fideuram'));
  Finder row(String desc) => find.ancestor(of: find.text(desc), matching: find.byType(ListTile)).first;
  Finder categoryOf(int id) => find.byKey(ValueKey('txCategory:$id'));

  testWidgets('the payment\'s account: the payment is financed and takes no category; the top-up is a transfer', (tester) async {
    await pump(tester, revolut);
    try {
      expect(find.descendant(of: row('E-distribuzione'), matching: financed), findsOneWidget);
      expect(financed, findsOneWidget);
      expect(categoryOf(payment), findsNothing);
      expect(categoryOf(topUp), findsNothing);
      expect(find.descendant(of: row('Ricarica'), matching: find.text(s.ledgerRoleName(LedgerRole.transfer))), findsOneWidget);
      expect(find.text(s.noOpLabel), findsNothing, reason: 'the top-up and the payment used to collapse into a no-op here');
    } finally {
      await unmount(tester);
    }
  });

  testWidgets('the other account: its card payment is the top-up\'s other leg, a transfer, never financed', (tester) async {
    await pump(tester, fineco);
    try {
      expect(financed, findsNothing);
      expect(categoryOf(cardPayment), findsNothing, reason: 'a transfer takes no category');
      expect(
        find.descendant(of: row('Pagamento Visa Debit - Revolut'), matching: find.text(s.ledgerRoleName(LedgerRole.transfer))),
        findsOneWidget,
      );
    } finally {
      await unmount(tester);
    }
  });

  testWidgets('All accounts: the same payment is financed; the card payment and the top-up are one transfer', (tester) async {
    await pump(tester, null);
    try {
      expect(financed, findsOneWidget);
      expect(find.descendant(of: row('E-distribuzione'), matching: financed), findsOneWidget);
      expect(find.text(s.transferLabel), findsOneWidget);
    } finally {
      await unmount(tester);
    }
  });

  test('categorization and the spending figures leave the payment out: its category goes, it is in no re-apply list', () async {
    final classifier = TransactionClassifierService(db);
    final ledger = await classifier.loadLedger();
    expect(ledger.roles, {cardPayment: LedgerRole.transfer, topUp: LedgerRole.transfer, payment: LedgerRole.adjustment});
    expect(await classifier.categorizedWithoutRule(), isEmpty);
    await classifier.classifyAll();
    final saved = await (db.select(db.transactions)..where((t) => t.id.equals(payment))).getSingle();
    expect(saved.categoryId, isNull, reason: 'a row the ledger explains carries no category');
  });
}
