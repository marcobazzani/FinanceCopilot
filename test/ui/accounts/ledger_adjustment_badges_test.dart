// The adjustment badges of the ledger rows, in an account's ledger and in All
// accounts, and the category badge the ledger's roles give each row: the
// transactions an extraordinary event accounts for (an anchor, a credit-line
// drawdown) carry the event's name and take no category; plain spending
// takes one. Pinned before every view started reading one resolution of the
// whole ledger.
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
import 'package:finance_copilot/services/domain/extraordinary_event_service.dart';
import 'package:finance_copilot/services/providers/providers.dart';
import 'package:finance_copilot/ui/screens/accounts/account_detail_screen.dart';

void main() {
  const s = AppStrings.en;
  late AppDatabase db;
  late int fineco, revolut;
  late int dental, drawdown, coffee, pizza;

  setUpAll(() async => initializeDateFormatting('en'));

  Future<int> tx(int account, DateTime day, double amount, String desc) => db
      .into(db.transactions)
      .insert(TransactionsCompanion.insert(accountId: account, operationDate: day, valueDate: day, amount: amount, description: Value(desc)));

  setUp(() async {
    db = AppDatabase.forTesting(NativeDatabase.memory());
    fineco = await db.into(db.accounts).insert(AccountsCompanion.insert(name: 'Fineco'));
    revolut = await db.into(db.accounts).insert(AccountsCompanion.insert(name: 'Revolut'));
    final events = ExtraordinaryEventService(db);
    await events.create(
      name: 'Dental',
      direction: EventDirection.outflow,
      treatment: EventTreatment.instant,
      totalAmount: 3000,
      currency: 'EUR',
      eventDate: DateTime(2026, 3, 10),
    );
    final fido = await events.create(
      name: 'Fido Fideuram',
      direction: EventDirection.inflow,
      treatment: EventTreatment.instant,
      totalAmount: 200000,
      currency: 'EUR',
      eventDate: DateTime(2026, 1, 1),
      isEphemeral: true,
    );
    dental = await tx(fineco, DateTime(2026, 3, 10), -3000, 'Studio dentistico');
    coffee = await tx(fineco, DateTime(2026, 3, 11), -10, 'Coffee');
    drawdown = await tx(fineco, DateTime(2026, 3, 12), -500, 'Bonifico');
    pizza = await tx(revolut, DateTime(2026, 3, 12), -20, 'Pizza');
    await events.addManualEntry(eventId: fido, date: DateTime(2026, 3, 12), amount: 500, description: 'Bonifico');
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

  Finder row(String desc) => find.ancestor(of: find.text(desc), matching: find.byType(ListTile)).first;
  Finder badgeOn(String desc, String label) => find.descendant(of: row(desc), matching: find.text(label));
  Finder categoryOf(int id) => find.byKey(ValueKey('txCategory:$id'));

  testWidgets('an account\'s ledger: the anchor and the drawdown carry their event, take no category; spending takes one', (tester) async {
    await pump(tester, fineco);
    try {
      expect(badgeOn('Studio dentistico', s.adjustedForLabel('Dental')), findsOneWidget);
      expect(badgeOn('Bonifico', s.financedForLabel('Fido Fideuram')), findsOneWidget);
      expect(find.text(s.adjustedForLabel('Dental')), findsOneWidget);
      expect(find.text(s.financedForLabel('Fido Fideuram')), findsOneWidget);
      expect(categoryOf(dental), findsNothing);
      expect(categoryOf(drawdown), findsNothing);
      expect(categoryOf(coffee), findsOneWidget);
    } finally {
      await unmount(tester);
    }
  });

  testWidgets('All accounts: the same badges, and every account\'s spending takes a category', (tester) async {
    await pump(tester, null);
    try {
      expect(badgeOn('Studio dentistico', s.adjustedForLabel('Dental')), findsOneWidget);
      expect(badgeOn('Bonifico', s.financedForLabel('Fido Fideuram')), findsOneWidget);
      expect(find.text(s.financedForLabel('Fido Fideuram')), findsOneWidget);
      expect(categoryOf(dental), findsNothing);
      expect(categoryOf(drawdown), findsNothing);
      expect(categoryOf(coffee), findsOneWidget);
      expect(categoryOf(pizza), findsOneWidget);
    } finally {
      await unmount(tester);
    }
  });
}
