// An adjustment's manual entries are picked with a long press: deleted
// together, or, on an inflow, moved together to another inflow in the same
// currency. A scheduled entry is regenerated from its adjustment, so it is
// never picked.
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
import 'package:finance_copilot/ui/screens/events/event_detail_screen.dart';
import 'package:finance_copilot/ui/widgets/selection/selection_action_bar.dart';

void main() {
  const s = AppStrings.en;
  late AppDatabase db;
  late ExtraordinaryEventService events;

  setUpAll(() async => initializeDateFormatting('en'));
  setUp(() {
    db = AppDatabase.forTesting(NativeDatabase.memory());
    events = ExtraordinaryEventService(db);
  });
  tearDown(() => db.close());

  Future<void> settle(WidgetTester tester) async {
    for (var i = 0; i < 12; i++) {
      await tester.pump(const Duration(milliseconds: 60));
    }
  }

  Future<void> pumpDetail(WidgetTester tester, int eventId) async {
    tester.view.physicalSize = const Size(1200, 2400);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          databaseProvider.overrideWithValue(db),
          extraordinaryEventServiceProvider.overrideWithValue(events),
          appLocaleProvider.overrideWith((ref) => Stream.value('en_US')),
          privacyModeProvider.overrideWith((ref) => false),
        ],
        child: MaterialApp(home: EventDetailScreen(eventId: eventId)),
      ),
    );
    await settle(tester);
  }

  Future<void> unmount(WidgetTester tester) async {
    await tester.pumpWidget(const SizedBox.shrink());
    await tester.pump(const Duration(milliseconds: 100));
  }

  Future<int> inflow(String name, {String currency = 'EUR'}) => events.create(
    name: name,
    direction: EventDirection.inflow,
    treatment: EventTreatment.instant,
    totalAmount: 10000,
    currency: currency,
    eventDate: DateTime(2026, 1, 1),
  );

  Future<void> select(WidgetTester tester, String amount) async {
    await tester.longPress(find.text(amount));
    await settle(tester);
  }

  // While rows are picked, a tap on a row toggles it: the row's own widgets
  // are not hit-testable then.
  Future<void> toggle(WidgetTester tester, String amount) async {
    await tester.tap(find.text(amount), warnIfMissed: false);
    await settle(tester);
  }

  testWidgets('entries picked on an inflow move to the other inflow chosen, and the screen says so', (tester) async {
    final loan = await inflow('Credit Lombard');
    final gift = await inflow('Gift');
    await inflow('Dollars', currency: 'USD');
    final a = await events.addManualEntry(eventId: loan, date: DateTime(2026, 2, 1), amount: 300);
    final b = await events.addManualEntry(eventId: loan, date: DateTime(2026, 3, 1), amount: 120);
    await events.addManualEntry(eventId: loan, date: DateTime(2026, 4, 1), amount: 50);
    await pumpDetail(tester, loan);
    try {
      await select(tester, '300.00 €');
      expect(find.text(s.nSelected(1)), findsOneWidget);
      await toggle(tester, '120.00 €');
      expect(find.text(s.nSelected(2)), findsOneWidget);
      expect(find.widgetWithText(FloatingActionButton, s.addEventEntryTitle), findsNothing, reason: 'no adding while picking');

      await tester.tap(find.byKey(const Key('moveEntries')));
      await settle(tester);
      expect(find.text(s.moveEntriesTitle(2)), findsOneWidget);
      expect(find.byKey(ValueKey('moveTarget:$gift')), findsOneWidget);
      expect(find.textContaining('Dollars'), findsNothing, reason: 'an inflow in another currency is not offered');
      expect(find.textContaining('Credit Lombard ·'), findsNothing, reason: 'nor the adjustment itself');

      await tester.tap(find.byKey(ValueKey('moveTarget:$gift')));
      await settle(tester);
      expect((await events.getEntries(gift)).map((e) => e.id), [a, b]);
      expect((await events.getEntries(loan)).map((e) => e.amount), [50]);
      expect(find.text(s.entriesMoved(2, 'Gift')), findsOneWidget);
      expect(find.text(s.nSelected(2)), findsNothing, reason: 'the selection clears');
      expect(find.text('300.00 €'), findsNothing, reason: 'the moved entries left this adjustment');
    } finally {
      await unmount(tester);
    }
  });

  testWidgets('no other inflow in its currency: the screen says there is none to move to', (tester) async {
    final loan = await inflow('Credit Lombard');
    await inflow('Dollars', currency: 'USD');
    await events.addManualEntry(eventId: loan, date: DateTime(2026, 2, 1), amount: 300);
    await pumpDetail(tester, loan);
    try {
      await select(tester, '300.00 €');
      await tester.tap(find.byKey(const Key('moveEntries')));
      await settle(tester);
      expect(find.text(s.noMoveTargets('EUR')), findsOneWidget);
      expect(find.byType(SimpleDialog), findsNothing);
    } finally {
      await unmount(tester);
    }
  });

  testWidgets('picked entries are deleted together, once confirmed', (tester) async {
    final loan = await inflow('Credit Lombard');
    await events.addManualEntry(eventId: loan, date: DateTime(2026, 2, 1), amount: 300);
    await events.addManualEntry(eventId: loan, date: DateTime(2026, 3, 1), amount: 120);
    await pumpDetail(tester, loan);
    try {
      await select(tester, '300.00 €');
      await toggle(tester, '120.00 €');
      await tester.tap(find.byTooltip(s.delete).last);
      await settle(tester);
      expect(find.text(s.bulkDeleteBody(2)), findsOneWidget);
      await tester.tap(find.descendant(of: find.byType(AlertDialog), matching: find.widgetWithText(FilledButton, s.delete)));
      await settle(tester);
      expect(await events.getEntries(loan), isEmpty);
    } finally {
      await unmount(tester);
    }
  });

  testWidgets('an outflow adjustment picks its entries to delete them, never to move them', (tester) async {
    final car = await events.create(
      name: 'Repairs',
      direction: EventDirection.outflow,
      treatment: EventTreatment.instant,
      totalAmount: 500,
      currency: 'EUR',
      eventDate: DateTime(2026, 1, 1),
    );
    await inflow('Gift');
    await events.addManualEntry(eventId: car, date: DateTime(2026, 2, 1), amount: 40);
    await pumpDetail(tester, car);
    try {
      await select(tester, '40.00 €');
      expect(find.text(s.nSelected(1)), findsOneWidget);
      expect(find.byType(SelectionActionBar<int>), findsOneWidget);
      expect(find.byKey(const Key('moveEntries')), findsNothing);
    } finally {
      await unmount(tester);
    }
  });

  testWidgets('a scheduled entry is never picked', (tester) async {
    final bonus = await events.create(
      name: 'Bonus',
      direction: EventDirection.inflow,
      treatment: EventTreatment.spread,
      totalAmount: 1200,
      currency: 'EUR',
      eventDate: DateTime(2026, 1, 1),
      stepFrequency: StepFrequency.monthly,
      spreadStart: DateTime(2026, 1, 1),
      spreadEnd: DateTime(2026, 12, 1),
    );
    await pumpDetail(tester, bonus);
    try {
      await tester.longPress(find.text('100.00 €').first);
      await settle(tester);
      expect(find.byType(SelectionActionBar<int>), findsNothing);
      expect(find.text(s.nSelected(1)), findsNothing);
    } finally {
      await unmount(tester);
    }
  });
}
