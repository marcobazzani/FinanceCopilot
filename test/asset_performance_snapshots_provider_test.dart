// Each active asset has a performance snapshot of its own: what a pillar
// holding that asset whole would show, with the same exclusions — an asset
// without a market value is left out and counted, never given a figure.
import 'package:drift/native.dart';
import 'package:fl_chart/fl_chart.dart';
import 'package:flutter/material.dart' show Colors;
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:finance_copilot/database/database.dart';
import 'package:finance_copilot/database/tables.dart';
import 'package:finance_copilot/services/pillars/pillar_performance.dart';
import 'package:finance_copilot/services/providers/providers.dart';
import 'package:finance_copilot/ui/screens/dashboard/dashboard_screen.dart' show AllSeriesData, ChartSeries, allSeriesDataProvider;

AllSeriesData _data({required Map<int, List<FlSpot>> invested, required Map<int, List<FlSpot>> market}) {
  List<ChartSeries> series(Map<int, List<FlSpot>> source, String prefix) => [
    for (final e in source.entries) ChartSeries(key: '$prefix:${e.key}', name: '$prefix-${e.key}', color: Colors.blue, spots: e.value),
  ];
  return AllSeriesData(
    firstDate: DateTime(2024, 1, 1),
    accounts: const [],
    assetInvested: series(invested, 'asset_invested'),
    assetMarket: series(market, 'asset_market'),
    assetGain: const [],
    assetNet: const [],
    adjustments: const [],
    incomeAdjustments: const [],
    ephemeralInflows: const [],
    baseCurrency: 'EUR',
  );
}

void main() {
  final asOf = DateTime(2024, 1, 11);
  late AppDatabase db;
  late List<Asset> assets;
  late int rising, falling, unpriced, idle;

  /// Rising: 100 in, worth 120. Falling: 200 in, worth 190. Unpriced: 50 in,
  /// no market value. Idle: no history at all.
  final data = _data(
    invested: {
      1: const [FlSpot(0, 100), FlSpot(10, 100)],
      2: const [FlSpot(0, 200), FlSpot(10, 200)],
      3: const [FlSpot(0, 50), FlSpot(10, 50)],
    },
    market: {
      1: const [FlSpot(0, 100), FlSpot(10, 120)],
      2: const [FlSpot(0, 200), FlSpot(10, 190)],
      3: const [],
    },
  );

  setUp(() async {
    db = AppDatabase.forTesting(NativeDatabase.memory());
    final broker = await db.into(db.intermediaries).insert(IntermediariesCompanion.insert(name: 'Broker'));
    for (final name in ['Rising', 'Falling', 'Unpriced', 'Idle']) {
      await db
          .into(db.assets)
          .insert(
            AssetsCompanion.insert(
              name: name,
              assetType: AssetType.stockEtf,
              valuationMethod: ValuationMethod.marketPrice,
              intermediaryId: broker,
            ),
          );
    }
    assets = await db.select(db.assets).get();
    [rising, falling, unpriced, idle] = [for (final a in assets) a.id];
  });
  tearDown(() => db.close());

  Future<Map<int, PillarPerformanceSnapshot>> snapshots({AllSeriesData? allData, List<Asset>? active}) async {
    final container = ProviderContainer(
      overrides: [
        nowProvider.overrideWithValue(() => asOf),
        allSeriesDataProvider.overrideWith((ref) async => allData),
        activeAssetsProvider.overrideWithValue(AsyncData(active ?? assets)),
      ],
    );
    addTearDown(container.dispose);
    return container.read(assetPerformanceSnapshotsProvider.future);
  }

  void expectSameFigures(PillarPerformanceSnapshot actual, PillarPerformanceSnapshot expected, {String? reason}) {
    expect(actual.marketValue, expected.marketValue, reason: reason);
    expect(actual.netInvested, expected.netInvested, reason: reason);
    expect(actual.absoluteReturnAmount, expected.absoluteReturnAmount, reason: reason);
    expect(actual.absoluteReturnPct, expected.absoluteReturnPct, reason: reason);
    expect(actual.twrr, expected.twrr, reason: reason);
    expect(actual.cagr, expected.cagr, reason: reason);
    expect(actual.excludedAssetCount, expected.excludedAssetCount, reason: reason);
  }

  test('every active asset has a snapshot, each from its own history', () async {
    final result = await snapshots(allData: data);

    expect(result.keys.toSet(), {rising, falling, unpriced, idle});

    final up = result[rising]!;
    expect(up.marketValue, 120);
    expect(up.netInvested, 100);
    expect(up.absoluteReturnAmount, 20);
    expect(up.absoluteReturnPct, closeTo(0.2, 1e-9));
    expect(up.twrr, closeTo(0.2, 1e-9));
    expect(up.asOfDate, asOf);

    final down = result[falling]!;
    expect(down.marketValue, 190, reason: 'not the rising asset\'s 120, nor the two added up');
    expect(down.netInvested, 200);
    expect(down.absoluteReturnAmount, -10);
    expect(down.absoluteReturnPct, closeTo(-0.05, 1e-9));
  });

  test('the figures are those of a pillar holding the asset whole', () async {
    final result = await snapshots(allData: data);

    for (final id in [rising, falling, unpriced, idle]) {
      expectSameFigures(
        result[id]!,
        computePillarPerformanceSnapshot(asOfDate: asOf, allData: data, fractions: {id: 1.0}),
        reason: 'asset $id',
      );
    }
  });

  test('an asset without a market value has no figures and is counted as left out; one without history has none and nothing left out', () async {
    final result = await snapshots(allData: data);

    expect(result[unpriced]!.hasFigures, isFalse, reason: 'its 50 put in is not set against a missing value');
    expect(result[unpriced]!.excludedAssetCount, 1);
    expect(result[unpriced]!.twrr, isNull);
    expect(result[unpriced]!.cagr, isNull);

    expect(result[idle]!.hasFigures, isFalse);
    expect(result[idle]!.excludedAssetCount, 0);
    expect(result[rising]!.hasFigures, isTrue);
  });

  test('only the active assets are in it', () async {
    final result = await snapshots(allData: data, active: [assets.first]);

    expect(result.keys, [rising]);
  });

  test('no history to draw from: no snapshot at all, not a snapshot of zeros', () async {
    expect(await snapshots(allData: null), isEmpty);
  });
}
