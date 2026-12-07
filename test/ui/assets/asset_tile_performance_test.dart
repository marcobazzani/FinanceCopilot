// Asset list: a position still held and valued shows its absolute return, TWRR
// and CAGR under the stats line — the figures a pillar card shows, for that
// asset alone. The return in money is position size and is blurred in privacy
// mode; the label and the three percentages are shape and stay readable.
//
// No line where there is nothing to measure or nothing known: a position closed
// (no money left in), an asset without events, an inactive one, one without a
// price or with a cost basis in another currency without a rate. Those say why
// elsewhere on the tile; a dash line would only repeat it.
import 'dart:async';

import 'package:drift/drift.dart' hide isNotNull, isNull;
import 'package:drift/native.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_riverpod/misc.dart' show Override;
import 'package:flutter_test/flutter_test.dart';
import 'package:intl/date_symbol_data_local.dart';

import 'package:finance_copilot/database/database.dart';
import 'package:finance_copilot/database/providers.dart';
import 'package:finance_copilot/database/tables.dart';
import 'package:finance_copilot/services/market/market_price_service.dart';
import 'package:finance_copilot/services/pillars/pillar_performance.dart';
import 'package:finance_copilot/services/providers/providers.dart';
import 'package:finance_copilot/ui/screens/assets/assets_screen.dart';

class _OfflineMarketPriceService extends MarketPriceService {
  _OfflineMarketPriceService(super.db);

  @override
  Future<Map<DateTime, double>> fetchHistoricalPrices(String ticker, String currency, DateTime from) async => const {};
}

void main() {
  final today = DateTime(2026, 3, 10);
  final bought = DateTime(2025, 1, 10);
  late AppDatabase db;
  late ProviderContainer container;

  setUpAll(() async => initializeDateFormatting());
  setUp(() => db = AppDatabase.forTesting(NativeDatabase.memory()));
  tearDown(() => db.close());

  /// 10 units bought for 1,000 on [bought].
  final heldEvents = [(EventType.buy, bought, 1000.0, 10.0)];

  /// Closing at 121 today: 1,210 for the 10 units, 210 (21%) over the 1,000.
  final risingCloses = [(bought, 100.0), (DateTime(2025, 6, 2), 110.0), (today, 121.0)];

  /// An asset of its own broker, with its [events] — (type, day, amount, units)
  /// — and the closing prices given. Each event records its unit price unless
  /// [recordPrice] is off.
  Future<int> seedAsset(
    String name, {
    bool active = true,
    bool recordPrice = true,
    String eventCurrency = 'EUR',
    List<(EventType, DateTime, double, double)> events = const [],
    List<(DateTime, double)> closes = const [],
  }) async {
    final broker = await db.into(db.intermediaries).insert(IntermediariesCompanion.insert(name: '$name broker'));
    final id = await db
        .into(db.assets)
        .insert(
          AssetsCompanion.insert(
            name: name,
            assetType: AssetType.stockEtf,
            valuationMethod: ValuationMethod.marketPrice,
            intermediaryId: broker,
            isActive: Value(active),
          ),
        );
    for (final (type, day, amount, units) in events) {
      await db
          .into(db.assetEvents)
          .insert(
            AssetEventsCompanion.insert(
              assetId: id,
              date: day,
              valueDate: day,
              type: type,
              amount: amount,
              quantity: Value(units),
              price: recordPrice ? Value(amount / units) : const Value.absent(),
              currency: Value(eventCurrency),
            ),
          );
    }
    for (final (day, close) in closes) {
      await db.into(db.marketPrices).insert(MarketPricesCompanion.insert(assetId: id, date: day, closePrice: close, currency: 'EUR'));
    }
    return id;
  }

  Future<void> settle(WidgetTester tester) async {
    for (var i = 0; i < 20; i++) {
      await tester.pump(const Duration(milliseconds: 50));
    }
  }

  Future<void> pumpScreen(WidgetTester tester, {String language = 'en', List<Override> overrides = const []}) async {
    tester.view.physicalSize = const Size(1200, 1600);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    const screen = AssetsScreen();
    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          databaseProvider.overrideWithValue(db),
          nowProvider.overrideWithValue(() => today.add(const Duration(hours: 12))),
          marketPriceServiceProvider.overrideWithValue(_OfflineMarketPriceService(db)),
          portableLanguageProvider.overrideWith((ref) => language),
          appLocaleProvider.overrideWith((ref) => Stream.value(language == 'it' ? 'it_IT' : 'en_US')),
          privacyModeProvider.overrideWith((ref) => false),
          ...overrides,
        ],
        child: const MaterialApp(home: screen),
      ),
    );
    container = ProviderScope.containerOf(tester.element(find.byWidget(screen)));
    await settle(tester);
  }

  Future<void> unmount(WidgetTester tester) async {
    await tester.pumpWidget(const SizedBox.shrink());
    await tester.pump(const Duration(milliseconds: 100));
  }

  Finder inTile(int id, Finder f) => find.descendant(of: find.byKey(ValueKey(id)), matching: f);

  /// The paragraph holding the label and the percentages of a tile's line.
  Finder lineOf(int id) => inTile(id, find.textContaining('TWRR'));

  String plain(WidgetTester tester, Finder f) => tester.widget<Text>(f).textSpan!.toPlainText();

  bool masked(Finder f) => find.ancestor(of: f, matching: find.byType(ImageFiltered)).evaluate().isNotEmpty;

  testWidgets('a held, valued position: the line sits under the stats line; privacy blurs only the amount', (tester) async {
    final fund = await seedAsset('Fund', events: heldEvents, closes: risingCloses);
    await pumpScreen(tester);
    try {
      final line = lineOf(fund);
      expect(line, findsOneWidget);
      expect(inTile(fund, find.text('210.00 €')), findsOneWidget, reason: 'the return in money, as the tile writes its amounts');
      expect(plain(tester, line), startsWith('Abs '));
      expect(plain(tester, line), endsWith(' (21.0%) · TWRR 21.0% · CAGR 17.8%'), reason: '210 on 1,000; 424 days');

      final stats = inTile(fund, find.textContaining('1 event', findRichText: true));
      expect(stats, findsOneWidget);
      expect(tester.getTopLeft(line).dx, tester.getTopLeft(stats).dx, reason: 'aligned with the stats line');
      expect(tester.getTopLeft(line).dy, greaterThanOrEqualTo(tester.getBottomLeft(stats).dy), reason: 'under the stats line');
      expect(masked(inTile(fund, find.text('210.00 €'))), isFalse, reason: 'nothing is blurred before privacy is on');

      container.read(privacyModeProvider.notifier).state = true;
      await settle(tester);
      expect(masked(inTile(fund, find.text('210.00 €'))), isTrue, reason: 'the return in money is position size');
      expect(masked(lineOf(fund)), isFalse, reason: 'the label and the three percentages are shape');
      expect(masked(inTile(fund, find.text('1,210.00 €'))), isTrue, reason: 'the value beside it stays blurred, as before');
    } finally {
      await unmount(tester);
    }
  });

  testWidgets('it: the label and the figures are spelled in the locale', (tester) async {
    final fund = await seedAsset('Fund', events: heldEvents, closes: risingCloses);
    await pumpScreen(tester, language: 'it');
    try {
      final line = lineOf(fund);
      expect(line, findsOneWidget);
      expect(inTile(fund, find.text('210,00 €')), findsOneWidget);
      expect(plain(tester, line), startsWith('Ass. '));
      expect(plain(tester, line), endsWith(' (21,0%) · TWRR 21,0% · CAGR 17,8%'));
    } finally {
      await unmount(tester);
    }
  });

  testWidgets('each tile shows its own asset\'s figures, a loss with its sign', (tester) async {
    final winner = await seedAsset('Winner', events: heldEvents, closes: risingCloses);
    final loser = await seedAsset('Loser', events: heldEvents, closes: risingCloses);
    PillarPerformanceSnapshot snap(double ret, double pct, double twrr, double cagr) => PillarPerformanceSnapshot(
      asOfDate: today,
      marketValue: 1000 + ret,
      netInvested: 1000,
      absoluteReturnAmount: ret,
      absoluteReturnPct: pct,
      twrr: twrr,
      cagr: cagr,
      hasSufficientHistory: true,
    );
    await pumpScreen(
      tester,
      overrides: [
        assetPerformanceSnapshotsProvider.overrideWithValue(
          AsyncData({winner: snap(300, 0.3, 0.25, 0.1), loser: snap(-150, -0.15, -0.12, -0.05)}),
        ),
      ],
    );
    try {
      expect(plain(tester, lineOf(winner)), endsWith(' (30.0%) · TWRR 25.0% · CAGR 10.0%'));
      expect(inTile(winner, find.text('300.00 €')), findsOneWidget);
      expect(plain(tester, lineOf(loser)), endsWith(' (-15.0%) · TWRR -12.0% · CAGR -5.0%'));
      expect(inTile(loser, find.text('-150.00 €')), findsOneWidget);
      expect(inTile(winner, find.text('-150.00 €')), findsNothing);
    } finally {
      await unmount(tester);
    }
  });

  testWidgets('only a held, active, valued position with a known cost has the line', (tester) async {
    final fund = await seedAsset('Fund', events: heldEvents, closes: risingCloses);
    final closed = await seedAsset(
      'Closed',
      events: [...heldEvents, (EventType.sell, DateTime(2025, 9, 10), 1200.0, 10.0)],
      closes: [(bought, 100.0), (DateTime(2025, 9, 10), 120.0)],
    );
    final idle = await seedAsset('Idle');
    final inactive = await seedAsset('Inactive', active: false, events: heldEvents, closes: risingCloses);
    final unpriced = await seedAsset('Unpriced', recordPrice: false, events: heldEvents);
    // A buy price on record but never a market price: the history values it at
    // that price, a return of exactly 0 that nobody earned.
    final neverPriced = await seedAsset('Never priced', events: heldEvents);
    final boughtInUsd = await seedAsset('Bought in USD', eventCurrency: 'USD', events: heldEvents, closes: risingCloses);
    await pumpScreen(tester);
    try {
      expect(lineOf(fund), findsOneWidget);
      for (final (name, id) in [
        ('closed: no money left in to measure against', closed),
        ('no events', idle),
        ('inactive', inactive),
        ('no price at all', unpriced),
        ('no market price, only its buy price', neverPriced),
        ('cost basis in USD without a rate', boughtInUsd),
      ]) {
        expect(lineOf(id), findsNothing, reason: name);
      }

      // The tiles still say what they said: why a value or a gain is missing.
      expect(inTile(unpriced, find.text('No market data')), findsOneWidget);
      expect(inTile(neverPriced, find.text('No market data')), findsOneWidget);
      expect(inTile(neverPriced, find.text('1,000.00 €')), findsOneWidget, reason: 'valued at its buy price, flagged as not from a market');
      expect(inTile(boughtInUsd, find.text('Cost basis unknown')), findsOneWidget);
      expect(inTile(idle, find.text('No events yet')), findsOneWidget);

      // The closed one has figures of its own; the tile leaves them out because
      // a return on net money put in means nothing once none is left.
      final snapshots = await container.read(assetPerformanceSnapshotsProvider.future);
      expect(snapshots[closed]!.hasFigures, isTrue);
      expect(snapshots[unpriced]!.hasFigures, isFalse);
      expect(snapshots[boughtInUsd]!.hasFigures, isFalse);
      expect(snapshots.containsKey(inactive), isFalse, reason: 'inactive assets are outside the history');
    } finally {
      await unmount(tester);
    }
  });

  testWidgets('while the figures load: no line, and the rest of the tile is there', (tester) async {
    final fund = await seedAsset('Fund', events: heldEvents, closes: risingCloses);
    await pumpScreen(
      tester,
      overrides: [assetPerformanceSnapshotsProvider.overrideWith((ref) => Completer<Map<int, PillarPerformanceSnapshot>>().future)],
    );
    try {
      expect(lineOf(fund), findsNothing);
      expect(inTile(fund, find.text('1,210.00 €')), findsOneWidget);
      expect(inTile(fund, find.textContaining('1 event', findRichText: true)), findsOneWidget);
    } finally {
      await unmount(tester);
    }
  });
}
