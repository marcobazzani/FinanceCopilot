import 'package:drift/drift.dart' show Value;
import 'package:drift/native.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:finance_copilot/database/database.dart';
import 'package:finance_copilot/database/tables.dart';
import 'package:finance_copilot/services/domain/extraordinary_event_service.dart';

void main() {
  late AppDatabase db;
  late ExtraordinaryEventService events;

  setUp(() {
    db = AppDatabase.forTesting(NativeDatabase.memory());
    events = ExtraordinaryEventService(db);
  });
  tearDown(() => db.close());

  Future<int> inflow(String name, {String currency = 'EUR', bool active = true}) async {
    final id = await events.create(
      name: name,
      direction: EventDirection.inflow,
      treatment: EventTreatment.instant,
      totalAmount: 10000,
      currency: currency,
      eventDate: DateTime(2026, 1, 1),
    );
    if (!active) await events.update(id, const ExtraordinaryEventsCompanion(isActive: Value(false)));
    return id;
  }

  Future<int> outflow(String name) => events.create(
    name: name,
    direction: EventDirection.outflow,
    treatment: EventTreatment.instant,
    totalAmount: 500,
    currency: 'EUR',
    eventDate: DateTime(2026, 1, 1),
  );

  Future<List<ExtraordinaryEventEntry>> entriesOf(int eventId) => events.getEntries(eventId);

  group('moveEntries', () {
    test('moves the manual entries to the other inflow, as they are', () async {
      final loan = await inflow('Loan');
      final gift = await inflow('Gift');
      final a = await events.addManualEntry(eventId: loan, date: DateTime(2026, 2, 1), amount: 300, description: 'Builder');
      final b = await events.addManualEntry(eventId: loan, date: DateTime(2026, 3, 1), amount: 120);
      await events.addManualEntry(eventId: loan, date: DateTime(2026, 4, 1), amount: 50);

      expect(await events.moveEntries([a, b], gift), 2);

      final moved = await entriesOf(gift);
      expect(
        [for (final e in moved) (e.id, e.amount, e.date, e.description)],
        [
          (a, 300.0, DateTime(2026, 2, 1), 'Builder'),
          (b, 120.0, DateTime(2026, 3, 1), ''),
        ],
      );
      expect((await entriesOf(loan)).map((e) => e.amount), [50], reason: 'the entry left behind stays');
    });

    test('refuses an outflow target and moves nothing', () async {
      final loan = await inflow('Loan');
      final car = await outflow('Car');
      final a = await events.addManualEntry(eventId: loan, date: DateTime(2026, 2, 1), amount: 300);
      await expectLater(events.moveEntries([a], car), throwsArgumentError);
      expect((await entriesOf(loan)).map((e) => e.id), [a]);
    });

    test('refuses a target in another currency: the amount would change its worth', () async {
      final loan = await inflow('Loan');
      final dollars = await inflow('Dollars', currency: 'USD');
      final a = await events.addManualEntry(eventId: loan, date: DateTime(2026, 2, 1), amount: 300);
      await expectLater(events.moveEntries([a], dollars), throwsArgumentError);
      expect(await entriesOf(dollars), isEmpty);
    });

    test('refuses a scheduled entry, and with it the whole move', () async {
      final spread = await events.create(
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
      final gift = await inflow('Gift');
      final manual = await events.addManualEntry(eventId: spread, date: DateTime(2026, 2, 1), amount: 300);
      final scheduled = (await entriesOf(spread)).firstWhere((e) => e.entryKind == EventEntryKind.scheduled).id;
      await expectLater(events.moveEntries([manual, scheduled], gift), throwsArgumentError);
      expect(await entriesOf(gift), isEmpty, reason: 'all of them or none');
    });

    test('refuses an entry of an outflow adjustment', () async {
      final car = await outflow('Car');
      final gift = await inflow('Gift');
      final a = await events.addManualEntry(eventId: car, date: DateTime(2026, 2, 1), amount: 40);
      await expectLater(events.moveEntries([a], gift), throwsArgumentError);
      expect((await entriesOf(car)).map((e) => e.id), [a]);
    });

    test('refuses an unknown entry', () async {
      final gift = await inflow('Gift');
      await expectLater(events.moveEntries([999], gift), throwsArgumentError);
    });

    test('nothing to move: nothing is read or written', () async {
      expect(await events.moveEntries(const [], 999), 0);
    });
  });

  group('getMoveTargets', () {
    test('the other active inflows in the same currency', () async {
      final loan = await inflow('Loan');
      final gift = await inflow('Gift');
      await inflow('Dollars', currency: 'USD');
      await inflow('Closed', active: false);
      await outflow('Car');
      expect((await events.getMoveTargets(loan)).map((e) => e.id), [gift]);
    });

    test('an outflow adjustment has none', () async {
      final car = await outflow('Car');
      await inflow('Gift');
      expect(await events.getMoveTargets(car), isEmpty);
    });
  });

  test('deleteEntries deletes the manual entries, never a scheduled one', () async {
    final spread = await events.create(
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
    final manual = await events.addManualEntry(eventId: spread, date: DateTime(2026, 2, 1), amount: 300);
    final before = await entriesOf(spread);
    final scheduled = before.firstWhere((e) => e.entryKind == EventEntryKind.scheduled).id;

    expect(await events.deleteEntries([manual, scheduled]), 1);
    final after = await entriesOf(spread);
    expect(after.map((e) => e.id), isNot(contains(manual)));
    expect(after, hasLength(before.length - 1), reason: 'the schedule is untouched');
  });
}
