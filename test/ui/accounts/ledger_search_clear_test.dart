// The account ledger's search box: a clear button shows once something is
// typed, and clearing brings every row back. Pinned before the box moved onto
// the shared SearchField (Settings → Categories & rules uses it too).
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
import 'package:finance_copilot/ui/screens/accounts/account_detail_screen.dart';

void main() {
  const s = AppStrings.en;
  late AppDatabase db;
  late Account main;

  setUpAll(() async => initializeDateFormatting('en'));
  setUp(() async {
    db = AppDatabase.forTesting(NativeDatabase.memory());
    final id = await db.into(db.accounts).insert(AccountsCompanion.insert(name: 'Main'));
    main = await (db.select(db.accounts)..where((a) => a.id.equals(id))).getSingle();
    for (final (day, desc) in [(5, 'Coffee'), (6, 'Rent')]) {
      await db
          .into(db.transactions)
          .insert(
            TransactionsCompanion.insert(
              accountId: main.id,
              operationDate: DateTime(2026, 1, day),
              valueDate: DateTime(2026, 1, day),
              amount: -10,
              description: Value(desc),
            ),
          );
    }
  });
  tearDown(() => db.close());

  Future<void> settle(WidgetTester tester) async {
    for (var i = 0; i < 12; i++) {
      await tester.pump(const Duration(milliseconds: 60));
    }
  }

  testWidgets('typing shows a clear button; clearing empties the box and brings every row back', (tester) async {
    tester.view.physicalSize = const Size(1200, 1600);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          databaseProvider.overrideWithValue(db),
          appLocaleProvider.overrideWith((ref) => Stream.value('en_US')),
          privacyModeProvider.overrideWith((ref) => false),
        ],
        child: MaterialApp(home: AccountDetailScreen(account: main)),
      ),
    );
    await settle(tester);
    try {
      final box = find.widgetWithText(TextField, s.searchTransactions);
      Finder clear() => find.descendant(of: box, matching: find.byIcon(Icons.clear));
      expect(clear(), findsNothing, reason: 'nothing to clear yet');

      await tester.enterText(box, 'cof');
      await settle(tester);
      expect(find.text('Coffee'), findsOneWidget);
      expect(find.text('Rent'), findsNothing);
      expect(clear(), findsOneWidget);

      await tester.tap(clear());
      await settle(tester);
      expect(tester.widget<TextField>(box).controller!.text, isEmpty);
      expect(find.text('Coffee'), findsOneWidget);
      expect(find.text('Rent'), findsOneWidget);
      expect(clear(), findsNothing);
    } finally {
      await tester.pumpWidget(const SizedBox.shrink());
      await tester.pump(const Duration(milliseconds: 100));
    }
  });
}
