// The Accounts tab's top card: the balance of the active accounts in the base
// currency, how many they are and the latest record among them. A bank with
// several accounts shows their subtotal, unless one of them has no figure.
// Inactive accounts sit in a closed section at the end: out of the totals,
// and out of Select all until the section is opened.
import 'package:drift/drift.dart' hide isNotNull, isNull;
import 'package:drift/native.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:intl/date_symbol_data_local.dart';

import 'package:finance_copilot/database/database.dart';
import 'package:finance_copilot/database/providers.dart';
import 'package:finance_copilot/l10n/app_strings.dart';
import 'package:finance_copilot/services/providers/providers.dart';
import 'package:finance_copilot/ui/screens/accounts/accounts_screen.dart';
import 'package:finance_copilot/ui/screens/dashboard/dashboard_screen.dart' show currencySymbol;
import 'package:finance_copilot/utils/formatters.dart' as fmt;

void main() {
  const s = AppStrings.en;
  final money = fmt.currencyFormat('en_US', currencySymbol('EUR'));
  late AppDatabase db;

  setUpAll(() async => initializeDateFormatting('en'));
  setUp(() => db = AppDatabase.forTesting(NativeDatabase.memory()));
  tearDown(() => db.close());

  Future<int> account(String name, {int? bank, bool active = true}) =>
      db.into(db.accounts).insert(AccountsCompanion.insert(name: name, intermediaryId: Value(bank), isActive: Value(active)));

  Future<void> tx(int account, DateTime day, double amount) =>
      db.into(db.transactions).insert(TransactionsCompanion.insert(accountId: account, operationDate: day, valueDate: day, amount: amount));

  Future<void> settle(WidgetTester tester) async {
    for (var i = 0; i < 12; i++) {
      await tester.pump(const Duration(milliseconds: 60));
    }
  }

  Future<void> pump(WidgetTester tester, {bool private = false, Map<int, double?> converted = const {}}) async {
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
        child: const MaterialApp(home: AccountsScreen()),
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

  testWidgets('the top card: the active accounts in the base currency, how many, and the latest record among them', (tester) async {
    final main = await account('Main');
    final savings = await account('Savings');
    final old = await account('Old', active: false);
    await tx(main, DateTime(2026, 11, 20), 1000);
    await tx(savings, DateTime(2026, 12, 1), 500);
    await tx(old, DateTime(2026, 6, 1), 200);
    await pump(tester, converted: {main: 1000, savings: 500, old: 200});
    try {
      expect(inKey('allAccountsTotal', money.format(1500)), findsOneWidget, reason: 'the inactive account is left out');
      expect(
        tester.widget<Text>(find.byKey(const Key('allAccountsSummary'))).data,
        '${s.accountCount(2)}  ·  ${s.lastRecord(fmt.monthYearFormat('en_US').format(DateTime(2026, 12, 1)))}',
      );
    } finally {
      await unmount(tester);
    }
  });

  testWidgets('an account without a rate is left out of the total, and the card says so', (tester) async {
    final main = await account('Main');
    final savings = await account('Savings');
    await tx(main, DateTime(2026, 1, 20), 1000);
    await tx(savings, DateTime(2026, 1, 20), 500);
    await pump(tester, converted: {main: 1000, savings: null});
    try {
      expect(inKey('allAccountsTotal', money.format(1000)), findsOneWidget);
      expect(inKey('allAccountsExcludedNote', s.accountsTotalExcluded(1)), findsOneWidget);
    } finally {
      await unmount(tester);
    }
  });

  testWidgets('no figure at all: the total reads a dash, never zero', (tester) async {
    final main = await account('Main');
    await tx(main, DateTime(2026, 1, 20), 1000);
    await pump(tester);
    try {
      expect(inKey('allAccountsTotal', '—'), findsOneWidget);
      expect(inKey('allAccountsExcludedNote', s.accountsTotalExcluded(1)), findsOneWidget);
    } finally {
      await unmount(tester);
    }
  });

  testWidgets('privacy mode masks the total; the count and the latest record stay readable', (tester) async {
    final main = await account('Main');
    await tx(main, DateTime(2026, 12, 1), 1000);
    await pump(tester, private: true, converted: {main: 1000});
    try {
      expect(masked(inKey('allAccountsTotal', money.format(1000))), isTrue);
      expect(masked(find.byKey(const Key('allAccountsSummary'))), isFalse);
    } finally {
      await unmount(tester);
    }
  });

  testWidgets('the top card opens the ledger of every account', (tester) async {
    final main = await account('Main');
    await tx(main, DateTime(2026, 1, 20), 1000);
    await pump(tester, converted: {main: 1000});
    try {
      await tester.tap(find.byKey(const Key('allAccountsCard')));
      await settle(tester);
      expect(find.descendant(of: find.byType(AppBar), matching: find.text(s.allAccounts)), findsOneWidget);
    } finally {
      await unmount(tester);
    }
  });

  testWidgets('a bank with several accounts shows their subtotal in its header', (tester) async {
    final revolut = await db.into(db.intermediaries).insert(IntermediariesCompanion.insert(name: 'Revolut'));
    final a = await account('Revolut', bank: revolut);
    final b = await account('Revolut Joint', bank: revolut);
    await tx(a, DateTime(2026, 1, 20), 100);
    await tx(b, DateTime(2026, 1, 20), 50);
    await pump(tester, converted: {a: 100, b: 50});
    try {
      expect(find.text('Revolut (2)'), findsOneWidget);
      expect(inKey('groupSubtotal:$revolut', money.format(150)), findsOneWidget);
    } finally {
      await unmount(tester);
    }
  });

  testWidgets('a bank with an account that has no figure shows no subtotal, rather than a partial one', (tester) async {
    final revolut = await db.into(db.intermediaries).insert(IntermediariesCompanion.insert(name: 'Revolut'));
    final a = await account('Revolut', bank: revolut);
    final b = await account('Revolut Joint', bank: revolut);
    await tx(a, DateTime(2026, 1, 20), 100);
    await tx(b, DateTime(2026, 1, 20), 50);
    await pump(tester, converted: {a: 100, b: null});
    try {
      expect(find.text('Revolut (2)'), findsOneWidget);
      expect(find.byKey(ValueKey('groupSubtotal:$revolut')), findsNothing);
    } finally {
      await unmount(tester);
    }
  });

  testWidgets('inactive accounts sit in a section at the end: closed, they are not listed; open, they name their bank', (tester) async {
    final broker = await db.into(db.intermediaries).insert(IntermediariesCompanion.insert(name: 'Broker'));
    final main = await account('Main', bank: broker);
    await account('Old', bank: broker, active: false);
    await tx(main, DateTime(2026, 1, 20), 1000);
    await pump(tester, converted: {main: 1000});
    try {
      expect(find.text(s.inactiveAccounts(1)), findsOneWidget);
      expect(find.text('Old'), findsNothing, reason: 'the section is closed');

      await tester.tap(find.text(s.inactiveAccounts(1)));
      await settle(tester);
      expect(find.text('Old'), findsOneWidget);
      expect(tester.getTopLeft(find.text('Old')).dy, greaterThan(tester.getTopLeft(find.text('Main')).dy), reason: 'below the active accounts');
      expect(find.textContaining('Broker  ·  ', findRichText: true), findsOneWidget, reason: 'an inactive row names its bank');
    } finally {
      await unmount(tester);
    }
  });

  testWidgets('Select all takes the active accounts only, while the inactive section is closed', (tester) async {
    final main = await account('Main');
    final savings = await account('Savings');
    await account('Old', active: false);
    await tx(main, DateTime(2026, 1, 20), 1000);
    await tx(savings, DateTime(2026, 1, 20), 500);
    await pump(tester, converted: {main: 1000, savings: 500});
    try {
      await tester.longPress(find.text('Main'));
      await settle(tester);
      expect(find.text(s.nSelected(1)), findsOneWidget);
      await tester.tap(find.text(s.selectAll));
      await settle(tester);
      expect(find.text(s.nSelected(2)), findsOneWidget, reason: 'the two active accounts');
    } finally {
      await unmount(tester);
    }
  });
}
