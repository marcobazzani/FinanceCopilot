// The All accounts ledger offers the account-spanning actions of an account's
// own ledger: the row menu, the account filter, the total of the accounts in
// view in the base currency, and selecting rows to set their category. An
// account's name on a row opens that account. Deleting, editing and the other
// account-level actions stay on each account's screen.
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
import 'package:finance_copilot/services/domain/extraordinary_event_service.dart';
import 'package:finance_copilot/services/providers/providers.dart';
import 'package:finance_copilot/ui/screens/accounts/account_detail_screen.dart';
import 'package:finance_copilot/ui/screens/dashboard/dashboard_screen.dart' show currencySymbol;
import 'package:finance_copilot/ui/screens/events/event_edit_screen.dart';
import 'package:finance_copilot/utils/formatters.dart' as fmt;

void main() {
  const s = AppStrings.en;
  final money = fmt.currencyFormat('en_US', currencySymbol('EUR'));
  late AppDatabase db;
  late int main;
  late int savings;
  late int other;

  setUpAll(() async => initializeDateFormatting('en'));
  setUp(() async {
    db = AppDatabase.forTesting(NativeDatabase.memory());
    main = await db.into(db.accounts).insert(AccountsCompanion.insert(name: 'Main'));
    savings = await db.into(db.accounts).insert(AccountsCompanion.insert(name: 'Savings'));
    other = await db.into(db.accounts).insert(AccountsCompanion.insert(name: 'Other'));
  });
  tearDown(() => db.close());

  Future<int> tx(int account, DateTime day, double amount, String desc, {int? categoryId}) => db
      .into(db.transactions)
      .insert(
        TransactionsCompanion.insert(
          accountId: account,
          operationDate: day,
          valueDate: day,
          amount: amount,
          description: Value(desc),
          categoryId: Value(categoryId),
        ),
      );

  Future<void> settle(WidgetTester tester) async {
    for (var i = 0; i < 12; i++) {
      await tester.pump(const Duration(milliseconds: 60));
    }
  }

  Future<void> pump(
    WidgetTester tester,
    Widget home, {
    bool private = false,
    Map<int, double?> converted = const {},
  }) async {
    tester.view.physicalSize = const Size(1200, 1600);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          databaseProvider.overrideWithValue(db),
          appLocaleProvider.overrideWith((ref) => Stream.value('en_US')),
          baseCurrencyProvider.overrideWith((ref) => Stream.value('EUR')),
          privacyModeProvider.overrideWith((ref) => private),
          convertedAccountStatsProvider.overrideWith((ref) async => converted),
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

  Finder inKey(String key, String text) => find.descendant(of: find.byKey(Key(key)), matching: find.text(text));
  bool masked(Finder f) => find.ancestor(of: f, matching: find.byType(ImageFiltered)).evaluate().isNotEmpty;
  Widget allAccounts() => AccountDetailScreen(account: buildAllAccountsVirtual('All accounts'));

  testWidgets('the row menu of an inflow offers flagging it as income, and no spreading', (tester) async {
    await tx(main, DateTime(2026, 1, 20), 500, 'Salary');
    await pump(tester, allAccounts());
    try {
      await tester.tap(find.byTooltip(s.transactionActionsTooltip).first);
      await settle(tester);
      expect(find.text(s.flagAsIncomeTooltip), findsOneWidget);
      expect(find.text(s.spreadSpendingMenu), findsNothing, reason: 'spreading is for spending');
    } finally {
      await unmount(tester);
    }
  });

  testWidgets('the row menu of a spending offers a credit line and spreading; spreading opens the event form', (tester) async {
    await tx(savings, DateTime(2026, 1, 10), -40, 'Shop');
    await pump(tester, allAccounts());
    try {
      await tester.tap(find.byTooltip(s.transactionActionsTooltip).first);
      await settle(tester);
      expect(find.text(s.assignToCreditLineMenu), findsOneWidget);
      await tester.tap(find.text(s.spreadSpendingMenu).last);
      await settle(tester);
      expect(find.byType(EventEditScreen), findsOneWidget);
    } finally {
      await unmount(tester);
    }
  });

  testWidgets('a row names its account, and tapping the name opens that account', (tester) async {
    final row = await tx(savings, DateTime(2026, 1, 10), -40, 'Shop');
    await pump(tester, allAccounts());
    try {
      await tester.tap(find.byKey(ValueKey('txAccount:$row')));
      await settle(tester);
      expect(find.descendant(of: find.byType(AppBar), matching: find.text('Savings')), findsOneWidget);
    } finally {
      await unmount(tester);
    }
  });

  testWidgets('selecting rows in All accounts sets their category; it offers no delete', (tester) async {
    final coop = await tx(main, DateTime(2026, 1, 20), -12.5, 'Coop');
    final shop = await tx(savings, DateTime(2026, 1, 10), -40, 'Shop');
    final groceries = (await CategoryService(db).getByKey('groceries'))!.id;
    await pump(tester, allAccounts());
    try {
      await tester.longPress(find.text('Coop'));
      await settle(tester);
      expect(find.text(s.nSelected(1)), findsOneWidget);
      expect(find.byTooltip(s.delete), findsNothing, reason: 'deleting stays on the account\'s own screen');

      // While rows are being selected a tap toggles the row, whatever the row
      // shows under it: the row's own widgets are not hit-testable then.
      await tester.tap(find.text('Shop'), warnIfMissed: false);
      await settle(tester);
      expect(find.text(s.nSelected(2)), findsOneWidget);

      await tester.tap(find.byKey(const Key('bulkSetCategory')));
      await settle(tester);
      await tester.tap(find.text('Groceries').last);
      await settle(tester);

      final rows = await (db.select(db.transactions)..where((t) => t.id.isIn([coop, shop]))).get();
      expect(rows.map((r) => r.categoryId), [groceries, groceries]);
      expect(find.text(s.nSelected(2)), findsNothing, reason: 'the selection clears once the category is set');
    } finally {
      await unmount(tester);
    }
  });

  testWidgets('the account filter narrows All accounts to the picked account; a transfer with one of its legs and no saving row', (
    tester,
  ) async {
    await tx(main, DateTime(2026, 1, 20), -5, 'Coffee');
    await tx(other, DateTime(2026, 1, 21), -3, 'Bread');
    await tx(main, DateTime(2026, 1, 15), -100, 'To savings');
    await tx(savings, DateTime(2026, 1, 15), 100, 'From main');
    final events = ExtraordinaryEventService(db);
    final car = await events.create(
      name: 'Car',
      direction: EventDirection.outflow,
      treatment: EventTreatment.spread,
      totalAmount: 1200,
      currency: 'EUR',
      eventDate: DateTime(2026, 1, 1),
      stepFrequency: StepFrequency.monthly,
      spreadStart: DateTime(2025, 1, 1),
      spreadEnd: DateTime(2025, 12, 1),
    );
    await events.generateScheduledEntries(car);
    await pump(tester, allAccounts());
    try {
      expect(find.text('Bread'), findsOneWidget);
      expect(find.text(s.savingForLabel('Car')), findsWidgets);

      await tester.tap(find.byKey(const Key('ledgerFilterButton')));
      await settle(tester);
      await tester.tap(find.byKey(ValueKey('accountChip_$main')));
      await settle(tester);
      await tester.tap(find.text(s.filterApply));
      await settle(tester);

      expect(find.text('Coffee'), findsOneWidget);
      expect(find.text('Bread'), findsNothing);
      expect(find.text(s.transferLabel), findsOneWidget, reason: 'the transfer has a leg in Main');
      expect(find.text(s.savingForLabel('Car')), findsNothing, reason: 'a saving row has no account');
      expect(find.widgetWithText(InputChip, 'Main'), findsOneWidget);

      tester.widget<InputChip>(find.widgetWithText(InputChip, 'Main')).onDeleted!();
      await settle(tester);
      expect(find.text('Bread'), findsOneWidget, reason: 'removing the pill widens the ledger again');
    } finally {
      await unmount(tester);
    }
  });

  testWidgets('the total is the active accounts in view, in the base currency; the inactive and the unconverted are counted as they are', (
    tester,
  ) async {
    final usd = await db.into(db.accounts).insert(AccountsCompanion.insert(name: 'Usd', currency: const Value('USD')));
    final old = await db.into(db.accounts).insert(AccountsCompanion.insert(name: 'Old', isActive: const Value(false)));
    await tx(main, DateTime(2026, 1, 20), 1000, 'Pay main');
    await tx(savings, DateTime(2026, 1, 20), 500, 'Pay savings');
    await tx(other, DateTime(2026, 1, 20), 40, 'Pay other');
    await pump(tester, allAccounts(), converted: {main: 1000, savings: 500, other: 40, usd: null, old: 200});
    try {
      expect(inKey('allAccountsLedgerTotal', '${s.balance}: ${money.format(1540)}'), findsOneWidget, reason: 'the inactive one is left out');
      expect(inKey('allAccountsLedgerExcluded', s.accountsTotalExcluded(1)), findsOneWidget, reason: 'the account with no rate is counted');

      await tester.tap(find.byKey(const Key('ledgerFilterButton')));
      await settle(tester);
      await tester.tap(find.byKey(ValueKey('accountChip_$savings')));
      await settle(tester);
      await tester.tap(find.text(s.filterApply));
      await settle(tester);
      expect(inKey('allAccountsLedgerTotal', '${s.balance}: ${money.format(500)}'), findsOneWidget, reason: 'only the picked account');
      expect(find.byKey(const Key('allAccountsLedgerExcluded')), findsNothing);
    } finally {
      await unmount(tester);
    }
  });

  testWidgets('privacy mode masks the total; the count stays readable', (tester) async {
    await tx(main, DateTime(2026, 1, 20), 1000, 'Pay main');
    await tx(savings, DateTime(2026, 1, 20), 500, 'Pay savings');
    await pump(tester, allAccounts(), private: true, converted: {main: 1000, savings: 500, other: 0});
    try {
      expect(masked(inKey('allAccountsLedgerTotal', '${s.balance}: ${money.format(1500)}')), isTrue);
      expect(masked(find.text(s.transactionCount(2))), isFalse);
    } finally {
      await unmount(tester);
    }
  });
}
