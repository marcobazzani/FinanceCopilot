// Marking a refund: from an inflow of the ledger, or from a payslip's refund
// record, All accounts opens on the expenses it can pay back (outflows of its
// currency that nothing else explains), all of the refund to use unless told
// less; a tap picks them, the bar says what linking does (or why it cannot,
// with the fix a tap away) and links, Edit amounts says how much of each. The
// ledger then shows each expense net of it and the refund the expenses it
// paid back; the edit screens list the links, unlink them, and refuse an edit
// the links would no longer fit.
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
import 'package:finance_copilot/services/classification/ledger_roles.dart';
import 'package:finance_copilot/services/domain/expense_offset_service.dart';
import 'package:finance_copilot/services/domain/expense_offsets.dart';
import 'package:finance_copilot/services/domain/extraordinary_event_service.dart';
import 'package:finance_copilot/services/domain/income_service.dart';
import 'package:finance_copilot/services/providers/providers.dart';
import 'package:finance_copilot/ui/screens/accounts/account_detail_screen.dart';
import 'package:finance_copilot/ui/screens/accounts/income_screen.dart';
import 'package:finance_copilot/ui/screens/events/transaction_actions.dart';
import 'package:finance_copilot/ui/screens/events/transaction_edit_screen.dart';
import 'package:finance_copilot/utils/formatters.dart' as fmt;

/// Pushes [screen] over a home route, as the app opens an edit screen: saving
/// pops back to it.
class _Launcher extends StatelessWidget {
  final Widget Function() screen;
  const _Launcher(this.screen);

  @override
  Widget build(BuildContext context) => Scaffold(
    body: Center(
      child: ElevatedButton(
        key: const Key('open'),
        onPressed: () => Navigator.push(context, MaterialPageRoute<void>(builder: (_) => screen())),
        child: const Text('open'),
      ),
    ),
  );
}

void main() {
  const s = AppStrings.en;
  final euro = fmt.currencyFormat('en_US', '€');
  // All accounts formats each row in its own currency, the code as its symbol.
  final rowMoney = fmt.currencyFormat('en_US', 'EUR');
  late AppDatabase db;
  late int fineco, revolut, dollars;
  late int shoes, groceries, train, refund;

  setUpAll(() async => initializeDateFormatting('en'));

  Future<int> tx(int account, DateTime day, double amount, String desc, {String currency = 'EUR', TransactionStatus? status}) => db
      .into(db.transactions)
      .insert(
        TransactionsCompanion.insert(
          accountId: account,
          operationDate: day,
          valueDate: day,
          amount: amount,
          description: Value(desc),
          currency: Value(currency),
          status: Value.absentIfNull(status),
        ),
      );

  setUp(() async {
    db = AppDatabase.forTesting(NativeDatabase.memory());
    fineco = await db.into(db.accounts).insert(AccountsCompanion.insert(name: 'Fineco'));
    revolut = await db.into(db.accounts).insert(AccountsCompanion.insert(name: 'Revolut'));
    dollars = await db.into(db.accounts).insert(AccountsCompanion.insert(name: 'Dollars', currency: const Value('USD')));
    shoes = await tx(fineco, DateTime(2026, 3, 1), -80, 'Shoes');
    groceries = await tx(fineco, DateTime(2026, 3, 2), -40, 'Groceries');
    train = await tx(fineco, DateTime(2026, 3, 3), -30, 'Train');
    await tx(dollars, DateTime(2026, 3, 4), -20, 'NY lunch', currency: 'USD');
    await tx(fineco, DateTime(2026, 3, 5), -500, 'To Revolut');
    await tx(revolut, DateTime(2026, 3, 5), 500, 'From Fineco');
    await tx(fineco, DateTime(2026, 3, 6), -15, 'Voided', status: TransactionStatus.cancelled);
    refund = await tx(revolut, DateTime(2026, 3, 9), 100, 'Shoes returned');
  });
  tearDown(() => db.close());

  Future<void> settle(WidgetTester tester) async {
    for (var i = 0; i < 14; i++) {
      await tester.pump(const Duration(milliseconds: 60));
    }
  }

  Future<void> pump(WidgetTester tester, Widget home, {bool isPrivate = false}) async {
    tester.view.physicalSize = const Size(1200, 1800);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          databaseProvider.overrideWithValue(db),
          appLocaleProvider.overrideWith((ref) => Stream.value('en_US')),
          baseCurrencyProvider.overrideWith((ref) => Stream.value('EUR')),
          privacyModeProvider.overrideWith((ref) => isPrivate),
          convertedAccountStatsProvider.overrideWith((ref) async => const <int, double?>{}),
        ],
        child: MaterialApp(home: home),
      ),
    );
    await settle(tester);
  }

  Future<void> unmount(WidgetTester tester) async {
    await tester.pumpWidget(const SizedBox.shrink());
    await tester.pump(const Duration(milliseconds: 100));
  }

  Future<void> tap(WidgetTester tester, Finder f) async {
    await tester.tap(f);
    await settle(tester);
  }

  Finder row(String desc) => find.ancestor(of: find.text(desc), matching: find.byType(ListTile)).first;
  bool masked(Finder f) => find.ancestor(of: f, matching: find.byType(ImageFiltered)).evaluate().isNotEmpty;
  Future<List<ExpenseOffset>> links() => (db.select(db.expenseOffsets)..orderBy([(o) => OrderingTerm.asc(o.id)])).get();
  Future<Account> account(int id) => (db.select(db.accounts)..where((a) => a.id.equals(id))).getSingle();
  Future<Transaction> transaction(int id) => (db.select(db.transactions)..where((t) => t.id.equals(id))).getSingle();
  String field(WidgetTester tester, Key key) => tester.widget<TextField>(find.byKey(key)).controller!.text;
  String figure(double v) => fmt.editableFigure(v, fmt.amountFormat('en_US'), locale: 'en_US');

  Future<void> pushEdit(WidgetTester tester, int id, int accountId) async {
    final (t, a) = (await transaction(id), await account(accountId));
    await pump(tester, _Launcher(() => TransactionEditScreen(transaction: t, account: a)));
    await tap(tester, find.byKey(const Key('open')));
  }

  // A row is picked on the selection layer over it once one is picked: the
  // row itself takes no pointer then.
  Future<void> pick(WidgetTester tester, String desc) async {
    await tester.tap(find.text(desc), warnIfMissed: false);
    await settle(tester);
  }

  // The snack bar shown, gone: the next one shows at once instead of queuing.
  Future<void> dismissSnack(WidgetTester tester) async {
    tester.state<ScaffoldMessengerState>(find.byType(ScaffoldMessenger)).removeCurrentSnackBar();
    await settle(tester);
  }

  Future<void> markAsRefund(WidgetTester tester, String desc) async {
    await tap(tester, find.descendant(of: row(desc), matching: find.byType(PopupMenuButton<TransactionAction>)));
    await tap(tester, find.byKey(const Key('markAsRefund')));
  }

  testWidgets('from an inflow: only the expenses it can pay back are listed; picked, split and linked, the ledger shows them net', (
    tester,
  ) async {
    await pump(tester, AccountDetailScreen(account: buildAllAccountsVirtual('All accounts')));
    try {
      await markAsRefund(tester, 'Shoes returned');
      expect(find.text(s.refundPickTitle), findsOneWidget);
      // All of a refund that is no income is offered, and what is still free of it.
      expect(field(tester, const Key('refundPart')), figure(100));
      expect(find.text(s.refundPartFree(euro.format(100))), findsOneWidget);
      expect(find.byKey(const Key('refundFromPayslip')), findsNothing, reason: 'no payslip: the inflow is the refund');
      for (final listed in ['Shoes', 'Groceries', 'Train']) {
        expect(find.text(listed), findsOneWidget, reason: listed);
      }
      for (final left in ['NY lunch', 'To Revolut', 'From Fineco', 'Voided', 'Shoes returned']) {
        expect(find.text(left), findsNothing, reason: '$left: another currency, a transfer leg, cancelled, or the refund itself');
      }
      expect(tester.widget<FilledButton>(find.byKey(const Key('refundPickLink'))).onPressed, isNull, reason: 'nothing picked yet');
      expect(find.text(s.refundPickTapHint), findsOneWidget);

      await pick(tester, 'Groceries');
      await pick(tester, 'Shoes');
      expect(find.text(s.refundOnMany(euro.format(100), 2)), findsOneWidget);
      expect(tester.widget<FilledButton>(find.byKey(const Key('refundPickLink'))).onPressed, isNotNull, reason: 'all of it fits');
      // How much of each, said expense by expense.
      await tap(tester, find.byKey(const Key('refundEditAmounts')));

      // Oldest first, each for what is left of it while the refund lasts.
      expect(find.text(s.refundAllocateTitle), findsOneWidget);
      expect(field(tester, ValueKey('refundAmount_$shoes')), figure(80));
      expect(field(tester, ValueKey('refundAmount_$groceries')), figure(20));
      expect(find.text(s.refundLeftOf(euro.format(0), euro.format(100))), findsOneWidget);
      await tester.enterText(find.byKey(ValueKey('refundAmount_$groceries')), '41');
      await settle(tester);
      expect(find.text(s.refundTooMuch), findsOneWidget, reason: 'more than the groceries cost');
      expect(tester.widget<FilledButton>(find.byKey(const Key('refundLink'))).onPressed, isNull);
      // All of the refund is to be used: with 5 of it left over, nothing links.
      await tester.enterText(find.byKey(ValueKey('refundAmount_$groceries')), '15');
      await settle(tester);
      expect(find.text(s.refundLeftOf(euro.format(5), euro.format(100))), findsOneWidget);
      expect(find.text(s.refundLeftToAssign(euro.format(5))), findsOneWidget);
      expect(tester.widget<FilledButton>(find.byKey(const Key('refundLink'))).onPressed, isNull);
      await tester.enterText(find.byKey(ValueKey('refundAmount_$groceries')), '20');
      await settle(tester);
      expect(find.byKey(const Key('refundShortfall')), findsNothing);
      await tap(tester, find.byKey(const Key('refundLink')));

      expect(find.text(s.refundLinkedSnack(2)), findsOneWidget);
      expect(find.text(s.refundPickTitle), findsNothing, reason: 'back on the ledger');
      expect(
        [for (final l in await links()) (l.expenseId, l.refundTransactionId, l.amount)],
        [(shoes, refund, 80.0), (groceries, refund, 20.0)],
      );
      await settle(tester);

      // The shoes came back in full; the groceries count net; the refund names what it paid back.
      expect(find.descendant(of: row('Shoes'), matching: find.text(s.ledgerRoleName(LedgerRole.refunded))), findsOneWidget);
      expect(find.byKey(ValueKey('txCategory:$shoes')), findsNothing, reason: 'nothing of it is spending to classify');
      expect(
        find.descendant(of: find.byKey(ValueKey('txRefundedNet:$groceries')), matching: find.text(s.refundedNetLabel(rowMoney.format(-20)))),
        findsOneWidget,
      );
      expect(find.descendant(of: find.byKey(ValueKey('txRefundFor:$refund')), matching: find.text(s.refundForManyLabel(2))), findsOneWidget);
      expect(find.byKey(ValueKey('txCategory:$refund')), findsNothing, reason: 'used in full: nothing of it is left to classify');
      expect(find.byKey(ValueKey('txCategory:$train')), findsOneWidget);
      // An expense paid back can still be marked as an adjustment or spread:
      // an event can account for it as well (a credit line's drawdown).
      Finder menuOf(String desc) => find.descendant(of: row(desc), matching: find.byType(PopupMenuButton<TransactionAction>));
      for (final desc in ['Groceries', 'Shoes', 'Train', 'Shoes returned']) {
        expect(menuOf(desc), findsOneWidget, reason: desc);
      }
    } finally {
      await unmount(tester);
    }
  });

  testWidgets('a refund used in full says so instead of opening the picker; a transfer leg offers no refund', (tester) async {
    await ExpenseOffsetService(db).link(RefundSource.transaction(refund), {shoes: 80, groceries: 20});
    await pump(tester, AccountDetailScreen(account: buildAllAccountsVirtual('All accounts')));
    try {
      expect(find.descendant(of: find.byKey(ValueKey('txRefundFor:$refund')), matching: find.text(s.refundForManyLabel(2))), findsOneWidget);
      expect(
        find.descendant(of: row('Shoes returned'), matching: find.text(s.ledgerRoleName(LedgerRole.refund))),
        findsNothing,
        reason: 'its badge already says what it is',
      );
      await markAsRefund(tester, 'Shoes returned');
      expect(find.text(s.refundNothingLeft), findsOneWidget);
      expect(find.text(s.refundPickTitle), findsNothing);

      // In its account the transfer leg is a row of its own: its menu has no refund.
      await pump(tester, AccountDetailScreen(account: await account(revolut)));
      await tap(tester, find.descendant(of: row('From Fineco'), matching: find.byType(PopupMenuButton<TransactionAction>)));
      expect(find.text(s.flagAsIncomeTooltip), findsWidgets, reason: 'the menu is open');
      expect(find.byKey(const Key('markAsRefund')), findsNothing);
    } finally {
      await unmount(tester);
    }
  });

  testWidgets('privacy: the net of an expense is masked, its date and description stay readable', (tester) async {
    await ExpenseOffsetService(db).link(RefundSource.transaction(refund), {groceries: 15});
    await pump(tester, AccountDetailScreen(account: await account(fineco)), isPrivate: true);
    try {
      final net = find.descendant(of: find.byKey(ValueKey('txRefundedNet:$groceries')), matching: find.text(rowMoney.format(-25)));
      expect(net, findsOneWidget);
      expect(masked(net), isTrue);
      final date = find.descendant(of: row('Groceries'), matching: find.text(fmt.shortDateFormat('en_US').format(DateTime(2026, 3, 2))));
      expect(date, findsOneWidget);
      expect(masked(date), isFalse);
      expect(masked(find.text('Groceries')), isFalse);
      // The day's total counts the groceries net too, masked like every total.
      final dayTotal = find.text('= ${rowMoney.format(-25)}');
      expect(dayTotal, findsOneWidget);
      expect(masked(dayTotal), isTrue);
    } finally {
      await unmount(tester);
    }
  });

  testWidgets('the edit screen lists the refunds of an expense and unlinks one; an edit the links no longer fit is refused', (tester) async {
    await ExpenseOffsetService(db).link(RefundSource.transaction(refund), {groceries: 15});
    await pushEdit(tester, groceries, fineco);
    try {
      expect(find.byKey(const Key('txMarkAsRefund')), findsNothing, reason: 'an expense pays nothing back');
      final section = find.byKey(const Key('refundLinksSection'));
      expect(find.descendant(of: section, matching: find.text(s.refundsOfExpense)), findsOneWidget);
      expect(find.descendant(of: section, matching: find.text('Shoes returned')), findsOneWidget);
      expect(find.descendant(of: section, matching: find.text(euro.format(15))), findsOneWidget);

      // Less than came back for it: refused, nothing saved, the screen stays.
      await tester.enterText(find.byType(TextFormField).at(1), '-10');
      await tap(tester, find.widgetWithText(FilledButton, s.saveChanges));
      expect(find.text(s.offsetEditConflict(euro.format(15))), findsOneWidget);
      expect((await transaction(groceries)).amount, -40);
      expect(find.text(s.editTransactionTitle), findsOneWidget);

      final link = (await links()).single;
      await tap(tester, find.byKey(ValueKey('unlinkRefund_${link.id}')));
      expect(await links(), isEmpty);
      expect(find.byKey(const Key('refundLinksSection')), findsNothing);
      await tap(tester, find.widgetWithText(FilledButton, s.saveChanges));
      expect((await transaction(groceries)).amount, -10, reason: 'unlinked, the edit saves');
      expect(find.byType(TransactionEditScreen), findsNothing);
    } finally {
      await unmount(tester);
    }
  });

  testWidgets("a refund's edit screen offers to mark it and lists the expenses it paid back", (tester) async {
    await ExpenseOffsetService(db).link(RefundSource.transaction(refund), {shoes: 30});
    await pushEdit(tester, refund, revolut);
    try {
      expect(find.byKey(const Key('txMarkAsRefund')), findsOneWidget);
      final section = find.byKey(const Key('refundLinksSection'));
      expect(find.descendant(of: section, matching: find.text(s.expensesOfRefund)), findsOneWidget);
      expect(find.descendant(of: section, matching: find.text('Shoes')), findsOneWidget);
      await tap(tester, find.byKey(const Key('txMarkAsRefund')));
      expect(field(tester, const Key('refundPart')), figure(70), reason: '30 of it is used already');
      expect(find.text(s.refundPartFree(euro.format(70))), findsOneWidget);
      expect(find.text('Shoes'), findsOneWidget, reason: '50 of the shoes is still to come back');
    } finally {
      await unmount(tester);
    }
  });

  testWidgets("a payslip's refund record pays expenses back; its edit form lists them and refuses an amount below them", (tester) async {
    final payslip = await IncomeService(db).create(date: DateTime(2026, 3, 27), amount: 50, type: IncomeType.refund, currency: 'EUR');
    await IncomeService(db).create(date: DateTime(2026, 3, 27), amount: 3000, currency: 'EUR');
    await pump(tester, const Scaffold(body: IncomeScreen()));
    try {
      expect(find.byKey(ValueKey('incomeMarkAsRefund_$payslip')), findsOneWidget);
      expect(
        find.byWidgetPredicate((w) => w.key is ValueKey<String> && (w.key! as ValueKey<String>).value.startsWith('incomeMarkAsRefund_')),
        findsOneWidget,
        reason: 'only the refund record',
      );
      await tap(tester, find.byKey(ValueKey('incomeMarkAsRefund_$payslip')));
      expect(field(tester, const Key('refundPart')), figure(50));
      await pick(tester, 'Train');
      // The record is 50, the train cost 30: the refund is more than the expense, nothing links — the bar says so.
      expect(find.text(s.refundOverExpenses(euro.format(50), euro.format(30))), findsOneWidget);
      expect(tester.widget<FilledButton>(find.byKey(const Key('refundPickLink'))).onPressed, isNull);
      // Only 30 of the record pays the train back: one tap says so, and it links.
      await tap(tester, find.byKey(const Key('refundUseOnly')));
      expect(field(tester, const Key('refundPart')), figure(30));
      expect(find.text(s.refundOnOneInFull(euro.format(30), 'Train')), findsOneWidget);
      await tap(tester, find.byKey(const Key('refundPickLink')));
      expect([for (final l in await links()) (l.expenseId, l.incomeId, l.amount)], [(train, payslip, 30.0)]);
      expect(find.text(s.refundLinkedSnack(1)), findsOneWidget);
      expect(find.textContaining(s.refundUsedFor(1)), findsOneWidget);
      await dismissSnack(tester);

      // The record's form: the expense it pays back, and no amount below it.
      await tap(tester, find.textContaining(s.refundUsedFor(1)));
      final section = find.byKey(const Key('refundLinksSection'));
      expect(find.descendant(of: section, matching: find.text(s.expensesOfRefund)), findsOneWidget);
      expect(find.descendant(of: section, matching: find.text('Train')), findsOneWidget);
      await tester.enterText(find.descendant(of: find.byType(AlertDialog), matching: find.byType(TextField)).at(1), '20');
      await tap(tester, find.widgetWithText(FilledButton, s.save));
      expect(find.text(s.offsetEditConflict(euro.format(30))), findsOneWidget);
      expect((await (db.select(db.incomes)..where((i) => i.id.equals(payslip))).getSingle()).amount, 50);
    } finally {
      await unmount(tester);
    }
  });

  Future<int> payroll(DateTime day, double amount) async {
    final salary = (await (db.select(db.categories)..where((c) => c.key.equals('salary'))).getSingle()).id;
    return db
        .into(db.transactions)
        .insert(
          TransactionsCompanion.insert(
            accountId: fineco,
            operationDate: day,
            valueDate: day,
            amount: amount,
            description: const Value('Payroll'),
            categoryId: Value(salary),
          ),
        );
  }

  testWidgets('a salary no record holds is offered like any inflow: all of it, or the part said', (tester) async {
    final pay = await payroll(DateTime(2026, 3, 15), 3409.11);
    final dentist = await tx(fineco, DateTime(2026, 3, 7), -500, 'Dentist');
    await pump(tester, AccountDetailScreen(account: buildAllAccountsVirtual('All accounts')));
    try {
      await markAsRefund(tester, 'Payroll');
      expect(field(tester, const Key('refundPart')), figure(3409.11), reason: 'all of it, whatever its category');
      await pick(tester, 'Dentist');
      expect(find.text(s.refundOverExpenses(euro.format(3409.11), euro.format(500))), findsOneWidget);
      expect(tester.widget<FilledButton>(find.byKey(const Key('refundPickLink'))).onPressed, isNull);

      await tester.enterText(find.byKey(const Key('refundPart')), '3409.12');
      await settle(tester);
      expect(find.text(s.refundTooMuch), findsOneWidget, reason: 'the field says what is wrong');
      expect(find.text(s.refundFixAmount), findsOneWidget, reason: 'the bar, where to look');
      await tester.enterText(find.byKey(const Key('refundPart')), '');
      await settle(tester);
      expect(find.text(s.refundPartMissing), findsOneWidget);

      // The part of it that is a refund, said: it goes to the dentist, the rest of the dentist still to come back.
      await tester.enterText(find.byKey(const Key('refundPart')), '409.11');
      await settle(tester);
      expect(find.text(s.refundOnOne(euro.format(409.11), 'Dentist', euro.format(90.89))), findsOneWidget);
      await tap(tester, find.byKey(const Key('refundPickLink')));
      expect([for (final l in await links()) (l.expenseId, l.refundTransactionId, l.amount)], [(dentist, pay, 409.11)]);
    } finally {
      await unmount(tester);
    }
  });

  testWidgets("a salary carrying a payslip's refund record is that record: the link goes to it, the refund counts once", (tester) async {
    await payroll(DateTime(2026, 3, 15), 3409.11);
    await IncomeService(db).create(date: DateTime(2026, 3, 15), amount: 3000, currency: 'EUR');
    final record = await IncomeService(db).create(date: DateTime(2026, 3, 15), amount: 409.11, type: IncomeType.refund, currency: 'EUR');
    final dentist = await tx(fineco, DateTime(2026, 3, 7), -500, 'Dentist');
    await pump(tester, AccountDetailScreen(account: buildAllAccountsVirtual('All accounts')));
    try {
      await markAsRefund(tester, 'Payroll');
      expect(find.text(s.refundFromPayslip(fmt.shortDateFormat('en_US').format(DateTime(2026, 3, 15)))), findsOneWidget);
      expect(field(tester, const Key('refundPart')), figure(409.11), reason: 'the refund the payslip holds, not the salary');
      await pick(tester, 'Dentist');
      await tap(tester, find.byKey(const Key('refundPickLink')));
      expect([for (final l in await links()) (l.expenseId, l.refundTransactionId, l.incomeId, l.amount)], [(dentist, null, record, 409.11)]);
    } finally {
      await unmount(tester);
    }
  });

  testWidgets('a salary its records hold as income is no refund as well: the bar says where its refund part belongs', (tester) async {
    await payroll(DateTime(2026, 3, 15), 3000);
    await IncomeService(db).create(date: DateTime(2026, 3, 15), amount: 3000, currency: 'EUR');
    await tx(fineco, DateTime(2026, 3, 7), -500, 'Dentist');
    await pump(tester, AccountDetailScreen(account: buildAllAccountsVirtual('All accounts')));
    try {
      await markAsRefund(tester, 'Payroll');
      await pick(tester, 'Dentist');
      expect(find.text(s.refundSalaryRecorded(fmt.shortDateFormat('en_US').format(DateTime(2026, 3, 15)))), findsOneWidget);
      expect(tester.widget<FilledButton>(find.byKey(const Key('refundPickLink'))).onPressed, isNull);
      expect(tester.widget<TextButton>(find.byKey(const Key('refundEditAmounts'))).onPressed, isNull);
    } finally {
      await unmount(tester);
    }
  });

  testWidgets("privacy: the bar masks what the refund gives, the expense's name stays readable", (tester) async {
    await pump(tester, AccountDetailScreen(account: buildAllAccountsVirtual('All accounts')), isPrivate: true);
    try {
      await markAsRefund(tester, 'Shoes returned');
      await tester.enterText(find.byKey(const Key('refundPart')), '20');
      await settle(tester);
      await pick(tester, 'Train');
      final bar = find.byKey(const Key('refundPickSummary'));
      final amount = find.descendant(of: bar, matching: find.text(euro.format(20)));
      expect(amount, findsOneWidget);
      expect(masked(amount), isTrue);
      final name = find.descendant(of: bar, matching: find.textContaining('Train', findRichText: true));
      expect(name, findsWidgets);
      expect(masked(name.first), isFalse);
    } finally {
      await unmount(tester);
    }
  });

  testWidgets('All accounts: a row opens its transaction, with the account it is in', (tester) async {
    await pump(tester, AccountDetailScreen(account: buildAllAccountsVirtual('All accounts')));
    try {
      await tap(tester, find.text('Train'));
      final screen = tester.widget<TransactionEditScreen>(find.byType(TransactionEditScreen));
      expect(screen.transaction!.id, train);
      expect(screen.account.id, fineco);
      expect(find.byKey(const Key('txMarkAsRefund')), findsNothing, reason: 'an expense pays nothing back');
    } finally {
      await unmount(tester);
    }
  });

  testWidgets("a credit line's drawdown can be paid back too: it stays financed, and shows what it cost net", (tester) async {
    final events = ExtraordinaryEventService(db);
    final creditLine = await events.create(
      name: 'Credit line',
      direction: EventDirection.inflow,
      treatment: EventTreatment.instant,
      totalAmount: 10000,
      currency: 'EUR',
      eventDate: DateTime(2026, 1, 1),
      isEphemeral: true,
    );
    await events.addManualEntry(eventId: creditLine, date: DateTime(2026, 3, 3), amount: 30, description: 'Train');
    await pump(tester, AccountDetailScreen(account: buildAllAccountsVirtual('All accounts')));
    try {
      expect(find.descendant(of: row('Train'), matching: find.text(s.financedForLabel('Credit line'))), findsOneWidget);
      await markAsRefund(tester, 'Shoes returned');
      expect(find.text('Train'), findsOneWidget, reason: 'an expense an event accounts for can be picked');
      await tester.enterText(find.byKey(const Key('refundPart')), '20');
      await settle(tester);
      await pick(tester, 'Train');
      expect(find.text(s.refundOnOne(euro.format(20), 'Train', euro.format(10))), findsOneWidget);
      await tap(tester, find.byKey(const Key('refundPickLink')));
      expect([for (final l in await links()) (l.expenseId, l.amount)], [(train, 20.0)]);
      await settle(tester);

      // Both apply: still the credit line's, and 20 of it came back.
      expect(find.descendant(of: row('Train'), matching: find.text(s.financedForLabel('Credit line'))), findsOneWidget);
      expect(
        find.descendant(of: find.byKey(ValueKey('txRefundedNet:$train')), matching: find.text(s.refundedNetLabel(rowMoney.format(-10)))),
        findsOneWidget,
      );
    } finally {
      await unmount(tester);
    }
  });
}
