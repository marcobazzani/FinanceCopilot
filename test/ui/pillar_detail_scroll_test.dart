// Pillar detail: the page scrolls as one. The objective card, the History chart
// and the asset rows used to share the screen, the rows squeezed into whatever
// height was left: a short window showed the search bar and no asset at all,
// and only the rows' own little pane scrolled. Pinned here:
//  * the search and the "In pillar only" chip filter the rows;
//  * on the app's default 800×600 window every asset row can be reached and
//    assigned;
//  * the page scrolls from the objective card too, by touch and by wheel;
//  * on a pillar with nothing assigned the History card is already there, so
//    the first slider move fills it in place instead of pushing the row being
//    dragged out from under the pointer;
//  * a search brings what it matches into view, the search field staying put.
import 'package:drift/drift.dart' hide isNotNull, isNull;
import 'package:drift/native.dart';
import 'package:fl_chart/fl_chart.dart';
import 'package:flutter/foundation.dart' show precisionErrorTolerance;
import 'package:flutter/gestures.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:intl/date_symbol_data_local.dart';

import 'package:finance_copilot/database/database.dart';
import 'package:finance_copilot/database/providers.dart';
import 'package:finance_copilot/database/tables.dart';
import 'package:finance_copilot/l10n/app_strings.dart';
import 'package:finance_copilot/services/pillars/pillar_service.dart';
import 'package:finance_copilot/services/providers/providers.dart';
import 'package:finance_copilot/ui/screens/dashboard/dashboard_screen.dart' show AllSeriesData, ChartSeries, allSeriesDataProvider;
import 'package:finance_copilot/ui/screens/pillars/pillar_detail_screen.dart';

void main() {
  const s = AppStrings.en;
  late AppDatabase db;

  setUpAll(() async => initializeDateFormatting('en'));
  setUp(() => db = AppDatabase.forTesting(NativeDatabase.memory()));
  tearDown(() => db.close());

  /// 10 units of a listed fund.
  Future<int> seedAsset(String ticker) async {
    final interId = await db.into(db.intermediaries).insert(IntermediariesCompanion.insert(name: 'Broker $ticker'));
    final id = await db
        .into(db.assets)
        .insert(
          AssetsCompanion.insert(
            name: '$ticker fund',
            ticker: Value(ticker),
            assetType: AssetType.stockEtf,
            valuationMethod: ValuationMethod.marketPrice,
            intermediaryId: interId,
          ),
        );
    await db
        .into(db.assetEvents)
        .insert(
          AssetEventsCompanion.insert(
            assetId: id,
            date: DateTime(2025, 1, 1),
            valueDate: DateTime(2025, 1, 1),
            type: EventType.buy,
            amount: 100,
            quantity: const Value(10),
            price: const Value(10),
          ),
        );
    return id;
  }

  Future<List<int>> seedAssets(List<String> tickers) async => [for (final t in tickers) await seedAsset(t)];

  /// A month of history for each of [ids], valued to its end.
  AllSeriesData history(List<int> ids) {
    ChartSeries series(String key, double end) =>
        ChartSeries(key: key, name: key, color: Colors.blue, spots: [const FlSpot(0, 100), FlSpot(30, end)]);
    return AllSeriesData(
      firstDate: DateTime(2025, 1, 1),
      accounts: const [],
      assetInvested: [for (final id in ids) series('asset_invested:$id', 100)],
      assetMarket: [for (final id in ids) series('asset_market:$id', 120)],
      assetGain: const [],
      assetNet: const [],
      adjustments: const [],
      incomeAdjustments: const [],
      ephemeralInflows: const [],
      baseCurrency: 'EUR',
    );
  }

  /// [ids] are valued in decreasing order, so they open in that order.
  Future<void> pumpScreen(
    WidgetTester tester, {
    required String pillarId,
    required List<int> ids,
    required Size size,
    AllSeriesData? allData,
  }) async {
    final pillars = await PillarService(db).getAll();
    final assets = await db.select(db.assets).get();
    tester.view.physicalSize = size;
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          databaseProvider.overrideWithValue(db),
          appLocaleProvider.overrideWith((ref) => Stream.value('en_US')),
          baseCurrencyProvider.overrideWithValue(const AsyncData('EUR')),
          pillarsProvider.overrideWithValue(AsyncData(pillars)),
          standardPillarsProvider.overrideWithValue(AsyncData(pillars)),
          virtualPortfoliosProvider.overrideWithValue(const AsyncData([])),
          activeAssetsProvider.overrideWithValue(AsyncData(assets)),
          assetsProvider.overrideWithValue(AsyncData(assets)),
          pillarAssetsProvider.overrideWithValue(const AsyncData([])),
          assetMarketValuesProvider.overrideWithValue(AsyncData({for (var i = 0; i < ids.length; i++) ids[i]: 1000.0 * (ids.length - i)})),
          unassignedFractionProvider.overrideWithValue(const AsyncData({})),
          allSeriesDataProvider.overrideWithValue(AsyncData<AllSeriesData?>(allData)),
          pillarPerformanceSnapshotsProvider.overrideWithValue(const AsyncData({})),
          privacyModeProvider.overrideWith((ref) => false),
        ],
        child: MaterialApp(home: PillarDetailScreen(pillarId: pillarId)),
      ),
    );
    await tester.pumpAndSettle();
  }

  Finder rowOf(int id) => find.byKey(ValueKey('pillar-row-$id'));

  /// The screen's one vertical scroll view.
  final page = find.byWidgetPredicate((w) => w is Scrollable && axisDirectionToAxis(w.axisDirection) == Axis.vertical);

  double offset(WidgetTester tester) => tester.state<ScrollableState>(page).position.pixels;

  testWidgets('the search and the in-pillar chip filter the rows', (tester) async {
    final ids = await seedAssets(['EM', 'GOLD', 'BOND']);
    final [em, gold, bond] = ids;
    final pillarId = await PillarService(db).create(name: 'Retirement');
    await PillarService(db).assign(pillarId: pillarId, assetId: em, qty: 10);
    await pumpScreen(tester, pillarId: pillarId, ids: ids, size: const Size(1200, 2000));
    Set<int> shown() => {...ids.where((id) => rowOf(id).evaluate().isNotEmpty)};
    expect(shown(), {em, gold, bond});

    await tester.enterText(find.byType(TextField), 'gold');
    await tester.pumpAndSettle();
    expect(shown(), {gold});

    await tester.enterText(find.byType(TextField), '');
    await tester.pumpAndSettle();
    expect(shown(), {em, gold, bond});

    await tester.tap(find.widgetWithText(FilterChip, s.pillarShowAllAssets));
    await tester.pumpAndSettle();
    expect(shown(), {em}, reason: 'only the assets with units in this pillar');
    expect(find.widgetWithText(FilterChip, s.pillarShowInPillarOnly), findsOneWidget);

    await tester.enterText(find.byType(TextField), 'gold');
    await tester.pumpAndSettle();
    expect(shown(), isEmpty);
    expect(find.text(s.noResultsFound), findsOneWidget);
  });

  testWidgets('on an 800×600 window every asset row can be reached and assigned', (tester) async {
    final ids = await seedAssets(['EM', 'GOLD', 'BOND', 'WRLD', 'TECH', 'CASH']);
    final pillarId = await PillarService(db).create(name: 'Retirement', targetValue: 100000);
    await PillarService(db).assign(pillarId: pillarId, assetId: ids.first, qty: 5);
    await pumpScreen(tester, pillarId: pillarId, ids: ids, size: const Size(800, 600), allData: history(ids));

    for (final id in ids) {
      await tester.scrollUntilVisible(rowOf(id), 100, scrollable: page);
      await tester.pumpAndSettle();
      await tester.tap(find.descendant(of: rowOf(id), matching: find.byTooltip('100%')));
      await tester.pumpAndSettle();
      expect(await PillarService(db).qtyFor(pillarId, id), 10, reason: 'every row, the last one too, is on screen when scrolled to');
    }
  });

  testWidgets('the page scrolls from the objective card, by touch and by wheel', (tester) async {
    final ids = await seedAssets(['EM', 'GOLD', 'BOND', 'WRLD', 'TECH', 'CASH']);
    final pillarId = await PillarService(db).create(name: 'Retirement', targetValue: 100000);
    await PillarService(db).assign(pillarId: pillarId, assetId: ids.first, qty: 10);
    await pumpScreen(tester, pillarId: pillarId, ids: ids, size: const Size(1200, 900), allData: history(ids));
    expect(offset(tester), 0);
    final objective = find.ancestor(of: find.text(s.pillarObjective), matching: find.byType(Card));
    final onObjective = tester.getRect(objective).topCenter + const Offset(0, 40);

    await tester.dragFrom(onObjective, const Offset(0, -80));
    await tester.pumpAndSettle();
    final dragged = offset(tester);
    expect(dragged, greaterThan(0), reason: 'a touch drag on the objective card scrolls the page');

    final mouse = TestPointer(1, PointerDeviceKind.mouse)..hover(onObjective);
    await tester.sendEventToBinding(mouse.scroll(const Offset(0, 80)));
    await tester.pumpAndSettle();
    expect(offset(tester), greaterThan(dragged), reason: 'and so does the wheel');
  });

  testWidgets('with nothing assigned, the History card is in place before the first slider move', (tester) async {
    final ids = await seedAssets(['EM']);
    final pillarId = await PillarService(db).create(name: 'Retirement');
    await pumpScreen(tester, pillarId: pillarId, ids: ids, size: const Size(1200, 2000), allData: history(ids));
    expect(find.text(s.pillarHistoryTitle), findsOneWidget, reason: 'the card is there before anything is assigned');
    expect(find.text(s.dashNotEnoughData), findsOneWidget);
    final row = rowOf(ids.single);
    final top = tester.getTopLeft(row).dy;

    final slider = find.descendant(of: row, matching: find.byType(Slider));
    final gesture = await tester.startGesture(tester.getTopLeft(slider) + const Offset(30, 24));
    await gesture.moveBy(const Offset(200, 0));
    await tester.pump();
    expect(tester.widget<Slider>(slider).value, greaterThan(0));
    expect(tester.getTopLeft(row).dy, top, reason: 'the row being dragged stays under the pointer');
    expect(find.byType(LineChart), findsOneWidget, reason: 'the History card fills in place');
    expect(find.text(s.dashNotEnoughData), findsNothing);

    await gesture.up();
    await tester.pumpAndSettle();
    expect(tester.getTopLeft(row).dy, top);
  });

  testWidgets('a search brings what it matches into view, the search field staying put', (tester) async {
    final ids = await seedAssets(['EM', 'BOND', 'WRLD', 'GOLD']);
    final gold = ids.last;
    final pillarId = await PillarService(db).create(name: 'Retirement', targetValue: 100000);
    await PillarService(db).assign(pillarId: pillarId, assetId: ids.first, qty: 10);
    await pumpScreen(tester, pillarId: pillarId, ids: ids, size: const Size(800, 600), allData: history(ids));
    expect(rowOf(gold), findsNothing, reason: 'below the objective card and the chart, out of view');

    await tester.enterText(find.byType(TextField), 'gold');
    await tester.pumpAndSettle();

    expect(rowOf(gold), findsOneWidget);
    final view = tester.getRect(page);
    final row = tester.getRect(rowOf(gold));
    expect(row.top, greaterThanOrEqualTo(view.top));
    expect(row.bottom, lessThanOrEqualTo(view.bottom + precisionErrorTolerance), reason: 'the whole row is on screen');
    expect(find.byType(TextField).hitTestable(), findsOneWidget, reason: 'the search stays above the page');
  });
}
