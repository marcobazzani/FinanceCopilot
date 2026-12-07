// Pins the absolute return / TWRR / CAGR line of a pillar card, ahead of
// sharing it with the asset list: what it reads, the dashes of a figure that is
// not known, the locale, and the privacy split — the return in money is
// position size and is blurred, the three percentages are shape and are not.
//
// Each test asserts the blurred and the readable half side by side, so a line
// that blurred everything would fail just as one that leaked.
import 'package:drift/native.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:intl/date_symbol_data_local.dart';

import 'package:finance_copilot/database/database.dart';
import 'package:finance_copilot/database/providers.dart';
import 'package:finance_copilot/services/pillars/pillar_performance.dart';
import 'package:finance_copilot/services/pillars/pillar_service.dart';
import 'package:finance_copilot/services/providers/providers.dart';
import 'package:finance_copilot/ui/screens/dashboard/dashboard_screen.dart' show AllSeriesData, allSeriesDataProvider;
import 'package:finance_copilot/ui/screens/pillars/pillars_screen.dart';

void main() {
  late AppDatabase db;
  late Pillar pillar;
  late ProviderContainer container;

  setUpAll(() async => initializeDateFormatting());
  setUp(() async {
    db = AppDatabase.forTesting(NativeDatabase.memory());
    final id = await PillarService(db).create(name: 'Retirement');
    pillar = (await PillarService(db).getById(id))!;
  });
  tearDown(() => db.close());

  /// 1,200 against 1,000 put in: 200 (20%), TWRR 18%, CAGR 17%.
  PillarPerformanceSnapshot snapshot() => PillarPerformanceSnapshot(
    asOfDate: DateTime(2026, 3, 10),
    marketValue: 1200,
    netInvested: 1000,
    absoluteReturnAmount: 200,
    absoluteReturnPct: 0.2,
    twrr: 0.18,
    cagr: 0.17,
    hasSufficientHistory: true,
  );

  Future<void> settle(WidgetTester tester) async {
    for (var i = 0; i < 10; i++) {
      await tester.pump(const Duration(milliseconds: 60));
    }
  }

  Future<void> pump(
    WidgetTester tester, {
    required AsyncValue<Map<String, PillarPerformanceSnapshot>> performance,
    String language = 'en',
  }) async {
    tester.view.physicalSize = const Size(1200, 900);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          databaseProvider.overrideWithValue(db),
          portableLanguageProvider.overrideWith((ref) => language),
          appLocaleProvider.overrideWith((ref) => Stream.value(language == 'it' ? 'it_IT' : 'en_US')),
          baseCurrencyProvider.overrideWithValue(const AsyncData('EUR')),
          pillarsProvider.overrideWithValue(AsyncData([pillar])),
          standardPillarsProvider.overrideWithValue(AsyncData([pillar])),
          virtualPortfoliosProvider.overrideWithValue(const AsyncData([])),
          activeAssetsProvider.overrideWithValue(const AsyncData([])),
          assetsProvider.overrideWithValue(const AsyncData([])),
          pillarAssetsProvider.overrideWithValue(const AsyncData([])),
          assetMarketValuesProvider.overrideWithValue(const AsyncData({})),
          unassignedFractionProvider.overrideWithValue(const AsyncData({})),
          allSeriesDataProvider.overrideWithValue(const AsyncData<AllSeriesData?>(null)),
          pillarPerformanceSnapshotsProvider.overrideWithValue(performance),
          privacyModeProvider.overrideWith((ref) => false),
        ],
        child: const MaterialApp(home: PillarsScreen()),
      ),
    );
    container = ProviderScope.containerOf(tester.element(find.byType(PillarsScreen)));
    await settle(tester);
  }

  Future<void> unmount(WidgetTester tester) async {
    await tester.pumpWidget(const SizedBox.shrink());
    await tester.pump(const Duration(milliseconds: 100));
  }

  bool masked(Finder f) => find.ancestor(of: f, matching: find.byType(ImageFiltered)).evaluate().isNotEmpty;

  /// What a `Text` reads, whether it was built from a string or from spans.
  String plain(WidgetTester tester, Finder f) {
    final text = tester.widget<Text>(f);
    return text.data ?? text.textSpan!.toPlainText();
  }

  for (final (language, label, amount, shape) in [
    ('en', 'Abs', '200.00 EUR', ' (20.0%) · TWRR 18.0% · CAGR 17.0%'),
    ('it', 'Ass.', '200,00 EUR', ' (20,0%) · TWRR 18,0% · CAGR 17,0%'),
  ]) {
    testWidgets('$language: the line reads the return and its three percentages; privacy blurs only the amount', (tester) async {
      await pump(tester, performance: AsyncData({pillar.id: snapshot()}), language: language);
      try {
        final amountText = find.text(amount);
        final shapeText = find.textContaining('TWRR ${language == 'it' ? '18,0' : '18.0'}%');
        final labelText = find.textContaining(label);
        expect(amountText, findsOneWidget, reason: 'the return in money, in the locale');
        expect(shapeText, findsOneWidget);
        expect(labelText, findsOneWidget);
        expect(plain(tester, shapeText), contains(shape));
        expect(masked(amountText), isFalse, reason: 'nothing is blurred before privacy is on');

        container.read(privacyModeProvider.notifier).state = true;
        await settle(tester);
        expect(masked(amountText), isTrue, reason: 'the return in money is position size');
        expect(masked(shapeText), isFalse, reason: 'the three percentages are shape');
        expect(masked(labelText), isFalse, reason: 'the label is a word');
      } finally {
        await unmount(tester);
      }
    });
  }

  testWidgets('performance not known yet: a dash for each figure, never 0', (tester) async {
    await pump(tester, performance: const AsyncLoading());
    try {
      expect(find.text('Abs — · TWRR — · CAGR —'), findsOneWidget);
    } finally {
      await unmount(tester);
    }
  });

  testWidgets('a pillar with nothing valued: a dash for the amount and for each percentage', (tester) async {
    await pump(tester, performance: AsyncData({pillar.id: PillarPerformanceSnapshot.empty(DateTime(2026, 3, 10))}));
    try {
      final shapeText = find.textContaining('(—) · TWRR — · CAGR —');
      expect(shapeText, findsOneWidget);
      expect(find.textContaining('Abs'), findsOneWidget);
      expect(find.textContaining('(0.0%)'), findsNothing, reason: 'unknown is not 0');
    } finally {
      await unmount(tester);
    }
  });
}
