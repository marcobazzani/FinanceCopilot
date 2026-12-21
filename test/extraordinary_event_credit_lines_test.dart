// The credit lines an outflow can be assigned to: the active ephemeral
// inflows — money that can be borrowed and spent — and nothing else.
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

  Future<int> event(String name, {EventDirection direction = EventDirection.inflow, bool creditLine = false, DateTime? on}) => events.create(
    name: name,
    direction: direction,
    treatment: EventTreatment.instant,
    totalAmount: 5000,
    currency: 'EUR',
    eventDate: on ?? DateTime(2026, 1, 1),
    isEphemeral: creditLine,
  );

  test('only the active ephemeral inflows are credit lines', () async {
    final fido = await event('Fido', creditLine: true);
    await event('Inheritance');
    await event('Car', direction: EventDirection.outflow);
    final closed = await event('Old line', creditLine: true);
    await events.update(closed, const ExtraordinaryEventsCompanion(isActive: Value(false)));

    expect([for (final e in await events.getCreditLines()) e.id], [fido]);
  });

  test('a credit line opened after the wayback day is not offered yet', () async {
    final open = await event('Fido', creditLine: true, on: DateTime(2025, 6, 1));
    await event('Later line', creditLine: true, on: DateTime(2026, 6, 1));

    expect([for (final e in await events.getCreditLines(through: DateTime(2026, 1, 1))) e.id], [open]);
  });
}
