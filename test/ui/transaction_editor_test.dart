// The transaction editor is the one place a transaction is worked on: a
// ledger row opens it, and shows the same actions in its menu.
// - Its fields come first, Save closing them; below them, its category is
//   the wizard's classification card, applied at once: a categorized row
//   starts on its category and can lose it, the rules staying as they are;
//   Save writes the fields and never undoes the card.
// - A row the ledger explains says why it takes no category, and still
//   offers the actions it takes.
// - Its actions run from it: an outflow assigned to a credit line shows as
//   financed, linked to the line; an inflow flagged as income is recorded;
//   spreading an outflow seeds the event form with it. An outflow the ledger
//   explains otherwise takes none, in the editor or the row's menu.
// - Privacy masks the row's amount, never the words around it.
import 'package:drift/drift.dart' hide isNotNull, isNull;
import 'package:drift/native.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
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
import 'package:finance_copilot/services/domain/expense_offset_service.dart';
import 'package:finance_copilot/services/domain/expense_offsets.dart' show RefundSource;
import 'package:finance_copilot/services/domain/extraordinary_event_service.dart';
import 'package:finance_copilot/services/providers/providers.dart';
import 'package:finance_copilot/ui/screens/accounts/account_detail_screen.dart';
import 'package:finance_copilot/ui/screens/classification/transaction_classify_card.dart';
import 'package:finance_copilot/ui/screens/events/event_detail_screen.dart';
import 'package:finance_copilot/ui/screens/events/event_edit_screen.dart';
import 'package:finance_copilot/ui/screens/events/transaction_actions.dart';
import 'package:finance_copilot/ui/screens/events/transaction_edit_screen.dart';

void main() {
  const s = AppStrings.en;
  late AppDatabase db;
  late int main, savings, groceries;

  setUpAll(() async => initializeDateFormatting('en'));
  setUp(() async {
    db = AppDatabase.forTesting(NativeDatabase.memory());
    main = await db.into(db.accounts).insert(AccountsCompanion.insert(name: 'Main'));
    savings = await db.into(db.accounts).insert(AccountsCompanion.insert(name: 'Savings'));
    groceries = (await CategoryService(db).getByKey('groceries'))!.id;
  });
  tearDown(() => db.close());

  /// A row of [account] as an import writes it: with the merchant key, the
  /// counterparty and the entry kind the classifier reads.
  Future<int> tx(
    int account,
    String desc,
    double amount,
    DateTime day, {
    int? categoryId,
    TransactionStatus status = TransactionStatus.settled,
  }) {
    final n = TransactionClassifierService.normalize(description: desc, amount: amount);
    return db
        .into(db.transactions)
        .insert(
          TransactionsCompanion.insert(
            accountId: account,
            operationDate: day,
            valueDate: day,
            amount: amount,
            description: Value(desc),
            categoryId: Value(categoryId),
            status: Value(status),
            merchantKey: Value(n.merchantKey),
            counterparty: Value(n.counterparty),
            entryKind: Value(n.entryKind),
          ),
        );
  }

  Future<Transaction> transaction(int id) => (db.select(db.transactions)..where((t) => t.id.equals(id))).getSingle();
  Future<Account> account(int id) => (db.select(db.accounts)..where((a) => a.id.equals(id))).getSingle();

  Future<void> settle(WidgetTester tester) async {
    for (var i = 0; i < 14; i++) {
      await tester.pump(const Duration(milliseconds: 60));
    }
  }

  Future<void> pumpLedger(WidgetTester tester, int accountId, {bool private = false}) async {
    tester.view.physicalSize = const Size(1200, 1800);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    final a = await account(accountId);
    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          databaseProvider.overrideWithValue(db),
          appLocaleProvider.overrideWith((ref) => Stream.value('en_US')),
          baseCurrencyProvider.overrideWith((ref) => Stream.value('EUR')),
          privacyModeProvider.overrideWith((ref) => private),
        ],
        child: MaterialApp(home: AccountDetailScreen(account: a)),
      ),
    );
    await settle(tester);
  }

  Future<void> unmount(WidgetTester tester) async {
    await tester.pumpWidget(const SizedBox.shrink());
    await tester.pump(const Duration(milliseconds: 100));
  }

  Future<void> tap(WidgetTester tester, Finder f) async {
    await tester.ensureVisible(f);
    await settle(tester);
    await tester.tap(f);
    await settle(tester);
  }

  Finder row(String desc) => find.ancestor(of: find.text(desc), matching: find.byType(ListTile)).first;
  bool masked(Finder f) => find.ancestor(of: f, matching: find.byType(ImageFiltered)).evaluate().isNotEmpty;

  /// Opens the editor of the ledger row [desc], as a tap on it does.
  Future<void> openEditor(WidgetTester tester, String desc) async {
    await tester.tap(find.text(desc));
    await settle(tester);
    expect(find.byType(TransactionEditScreen), findsOneWidget);
  }

  testWidgets('the editor offers exactly the actions of its ledger row\'s menu', (tester) async {
    await tx(main, 'Salary', 1500, DateTime(2026, 1, 27));
    await tx(main, 'Coop', -12.5, DateTime(2026, 1, 10));
    await pumpLedger(tester, main);
    try {
      for (final desc in ['Salary', 'Coop']) {
        await tester.tap(find.descendant(of: row(desc), matching: find.byType(PopupMenuButton<TransactionAction>)));
        await settle(tester);
        final menu = [
          for (final item in tester.widgetList<PopupMenuItem<TransactionAction>>(find.byType(PopupMenuItem<TransactionAction>))) item.value!,
        ];
        expect(menu, isNotEmpty, reason: desc);
        final labels = [for (final a in menu) a.label(s)];
        await tester.sendKeyEvent(LogicalKeyboardKey.escape);
        await settle(tester);

        await openEditor(tester, desc);
        final buttons = find.descendant(of: find.byType(TransactionActionButtons), matching: find.byType(OutlinedButton));
        expect(buttons, findsNWidgets(menu.length), reason: desc);
        for (final (i, a) in menu.indexed) {
          expect(find.byKey(a.buttonKey), findsOneWidget, reason: '$desc: ${a.name}');
          expect(
            find.descendant(of: find.byKey(a.buttonKey), matching: find.text(labels[i])),
            findsOneWidget,
            reason: 'the same words',
          );
        }
        await tester.pageBack();
        await settle(tester);
      }
    } finally {
      await unmount(tester);
    }
  });

  testWidgets('the fields come first, Save closing them; the category is below them', (tester) async {
    await tx(main, 'Esselunga', -20, DateTime(2026, 1, 12));
    await tx(main, 'To savings', -100, DateTime(2026, 1, 15));
    await tx(savings, 'From main', 100, DateTime(2026, 1, 15));
    await pumpLedger(tester, main);
    try {
      double top(Finder f) => tester.getTopLeft(f).dy;
      final save = find.widgetWithText(FilledButton, s.saveChanges);
      final lastField = find.widgetWithText(TextFormField, s.currency);

      await openEditor(tester, 'Esselunga');
      expect(top(find.byType(TextFormField).first), lessThan(top(save)), reason: 'the form starts the page');
      expect(top(lastField), lessThan(top(save)));
      expect(top(save), lessThan(top(find.byType(TransactionClassifyCard))), reason: 'the category under the form');
      await tester.pageBack();
      await settle(tester);

      // A row the ledger explains: the reason it takes no category is there too.
      await openEditor(tester, 'To savings');
      expect(top(save), lessThan(top(find.byKey(const Key('notCategorizableNote')))));
    } finally {
      await unmount(tester);
    }
  });

  testWidgets('the card classifies at once, and Save writes the fields without undoing it', (tester) async {
    await tx(main, 'Coop', -12.5, DateTime(2026, 1, 10), categoryId: groceries);
    final first = await tx(main, 'Esselunga', -20, DateTime(2026, 1, 12));
    final second = await tx(main, 'Esselunga', -30, DateTime(2026, 1, 14));
    await pumpLedger(tester, main);
    try {
      await tester.tap(find.text('Esselunga').last);
      await settle(tester);
      expect(find.byType(TransactionClassifyCard), findsOneWidget);
      await tap(tester, find.byKey(ValueKey('recentCat_$groceries')));
      await tap(tester, find.byKey(const Key('wizardApply')));
      expect((await transaction(first)).categoryId, groceries);
      expect((await transaction(second)).categoryId, groceries, reason: 'the same merchant, by its rule');
      expect(find.byType(TransactionEditScreen), findsOneWidget, reason: 'the editor stays open');

      await tester.enterText(find.widgetWithText(TextFormField, s.description), 'Esselunga Milano');
      await tap(tester, find.widgetWithText(FilledButton, s.saveChanges));

      expect(find.byType(TransactionEditScreen), findsNothing);
      final saved = await transaction(first);
      expect(saved.description, 'Esselunga Milano');
      expect(saved.categoryId, groceries, reason: 'the category the card applied stays');
    } finally {
      await unmount(tester);
    }
  });

  testWidgets('a categorized row starts on its category; Remove category takes it off this row alone', (tester) async {
    final first = await tx(main, 'Esselunga', -20, DateTime(2026, 1, 12), categoryId: groceries);
    final second = await tx(main, 'Esselunga', -30, DateTime(2026, 1, 14), categoryId: groceries);
    await pumpLedger(tester, main);
    try {
      await tester.tap(find.text('Esselunga').last);
      await settle(tester);
      final pick = find.byKey(const Key('wizardPickCategory'));
      expect(
        find.descendant(of: pick, matching: find.text('Groceries')),
        findsOneWidget,
        reason: 'the category it has',
      );
      expect(tester.widget<FilledButton>(find.byKey(const Key('wizardApply'))).onPressed, isNotNull);
      expect(find.byKey(const Key('wizardSkip')), findsNothing, reason: 'no queue to skip in');

      await tap(tester, find.byKey(const Key('wizardRemoveCategory')));
      expect(find.text(s.categoryRemovedSnack), findsOneWidget);
      expect((await transaction(first)).categoryId, isNull);
      expect((await transaction(second)).categoryId, groceries, reason: 'only this row');
      expect(
        find.descendant(of: pick, matching: find.text(s.wizardPickCategory)),
        findsOneWidget,
        reason: 'the card follows',
      );
      expect(find.byKey(const Key('wizardRemoveCategory')), findsNothing, reason: 'nothing left to remove');
    } finally {
      await unmount(tester);
    }
  });

  testWidgets('a row the ledger explains says why it takes no category, and offers the actions it takes', (tester) async {
    await tx(main, 'To savings', -100, DateTime(2026, 1, 15));
    await tx(savings, 'From main', 100, DateTime(2026, 1, 15));
    await pumpLedger(tester, savings);
    try {
      await openEditor(tester, 'From main');
      expect(find.byType(TransactionClassifyCard), findsNothing);
      expect(find.byKey(const Key('notCategorizableNote')), findsOneWidget);
      expect(find.text(s.notCategorizableBecause(s.ledgerRoleName(LedgerRole.transfer))), findsOneWidget);
      expect(find.byKey(TransactionAction.flagAsIncome.buttonKey), findsOneWidget);
      expect(find.byKey(TransactionAction.markAsRefund.buttonKey), findsNothing, reason: 'a transfer pays nothing back');
    } finally {
      await unmount(tester);
    }
  });

  testWidgets('privacy: the explained row\'s amount is masked, the reason and the actions are not', (tester) async {
    await tx(main, 'To savings', -100, DateTime(2026, 1, 15));
    await tx(savings, 'From main', 100, DateTime(2026, 1, 15));
    await pumpLedger(tester, savings, private: true);
    try {
      await openEditor(tester, 'From main');
      final header = find.byType(TransactionHeader);
      final amount = find.descendant(of: header, matching: find.text('100.00 EUR'));
      expect(amount, findsOneWidget);
      expect(masked(amount), isTrue, reason: 'the amount is position size');
      expect(masked(find.text(s.notCategorizableBecause(s.ledgerRoleName(LedgerRole.transfer)))), isFalse);
      expect(masked(find.text(s.flagAsIncomeTooltip)), isFalse);
    } finally {
      await unmount(tester);
    }
  });

  testWidgets('an outflow the ledger explains takes no action, in its editor or its row\'s menu; one refunded in full keeps them', (
    tester,
  ) async {
    await tx(main, 'To savings', -100, DateTime(2026, 1, 15));
    await tx(savings, 'From main', 100, DateTime(2026, 1, 15));
    await tx(main, 'Voided', -15, DateTime(2026, 1, 16), status: TransactionStatus.cancelled);
    await tx(main, 'Coop', -12.5, DateTime(2026, 1, 10));
    final shoes = await tx(main, 'Shoes', -80, DateTime(2026, 1, 5));
    final returned = await tx(main, 'Shoes returned', 80, DateTime(2026, 1, 9));
    await ExpenseOffsetService(db).link(RefundSource.transaction(returned), {shoes: 80});
    await pumpLedger(tester, main);
    try {
      Finder menuOf(String desc) => find.descendant(of: row(desc), matching: find.byType(PopupMenuButton<TransactionAction>)).hitTestable();
      for (final (desc, takes) in [('To savings', false), ('Voided', false), ('Coop', true), ('Shoes', true)]) {
        expect(menuOf(desc), takes ? findsOneWidget : findsNothing, reason: '$desc: its row\'s menu');
        await openEditor(tester, desc);
        for (final a in [TransactionAction.assignToCreditLine, TransactionAction.spreadSpending]) {
          expect(find.byKey(a.buttonKey), takes ? findsOneWidget : findsNothing, reason: '$desc: ${a.name}');
        }
        await tester.pageBack();
        await settle(tester);
      }
      expect(
        tester.getTopRight(find.descendant(of: row('To savings'), matching: find.text('-EUR100.00'))).dx,
        tester.getTopRight(find.descendant(of: row('Coop'), matching: find.text('-EUR12.50'))).dx,
        reason: 'a row without a menu keeps its room: the amounts stay in line',
      );
    } finally {
      await unmount(tester);
    }
  });

  testWidgets('an outflow assigned to a credit line from its editor shows as financed, and opens the line', (tester) async {
    final fido = await ExtraordinaryEventService(db).create(
      name: 'Fido',
      direction: EventDirection.inflow,
      treatment: EventTreatment.instant,
      totalAmount: 5000,
      currency: 'EUR',
      eventDate: DateTime(2026, 1, 1),
      isEphemeral: true,
    );
    await tx(main, 'Builder', -300, DateTime(2026, 1, 12));
    await pumpLedger(tester, main);
    try {
      await openEditor(tester, 'Builder');
      expect(find.byType(TransactionClassifyCard), findsOneWidget, reason: 'spending to classify, for now');
      await tap(tester, find.byKey(TransactionAction.assignToCreditLine.buttonKey));
      expect(find.text('Fido · EUR · 1/1/2026'), findsOneWidget, reason: 'the line proposed');
      await tap(tester, find.byKey(const Key('creditLineAssign')));

      final entries = await (db.select(db.extraordinaryEventEntries)..where((e) => e.eventId.equals(fido))).get();
      expect(entries.map((e) => (e.amount, e.date)), [(300.0, DateTime(2026, 1, 12))]);
      final link = find.byKey(const Key('txAccountedBy'));
      expect(find.descendant(of: link, matching: find.text(s.financedForLabel('Fido'))), findsOneWidget);
      expect(find.text(s.notCategorizableBecause(s.ledgerRoleName(LedgerRole.adjustment))), findsOneWidget);
      expect(find.byType(TransactionClassifyCard), findsNothing, reason: 'the line accounts for it now');
      expect(find.byKey(TransactionAction.assignToCreditLine.buttonKey), findsNothing, reason: 'financed already: no second drawdown');

      await tap(tester, link);
      expect(find.byType(EventDetailScreen), findsOneWidget);
    } finally {
      await unmount(tester);
    }
  });

  testWidgets('an inflow flagged as income from its editor is recorded on its day', (tester) async {
    await tx(main, 'Salary', 1500, DateTime(2026, 1, 27));
    await pumpLedger(tester, main);
    try {
      await openEditor(tester, 'Salary');
      await tap(tester, find.byKey(TransactionAction.flagAsIncome.buttonKey));
      await tap(tester, find.widgetWithText(FilledButton, s.add));

      final incomes = await db.select(db.incomes).get();
      expect(incomes.map((i) => (i.amount, i.type, i.valueDate, i.currency)), [(1500.0, IncomeType.income, DateTime(2026, 1, 27), 'EUR')]);
      expect(find.text(s.incomeFlaggedSnack), findsOneWidget);
    } finally {
      await unmount(tester);
    }
  });

  testWidgets('spreading an outflow from its editor opens the event form seeded with it', (tester) async {
    await tx(main, 'Sofa', -1200, DateTime(2026, 1, 20));
    await pumpLedger(tester, main);
    try {
      await openEditor(tester, 'Sofa');
      await tap(tester, find.byKey(TransactionAction.spreadSpending.buttonKey));
      final form = tester.widget<EventEditScreen>(find.byType(EventEditScreen));
      expect(
        (form.seedName, form.seedAmount, form.seedCurrency, form.seedDate, form.seedDirection, form.seedTreatment),
        ('Sofa', 1200.0, 'EUR', DateTime(2026, 1, 20), EventDirection.outflow, EventTreatment.spread),
      );
    } finally {
      await unmount(tester);
    }
  });
}
