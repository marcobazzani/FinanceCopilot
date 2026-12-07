// The absolute return / TWRR / CAGR line shared by the pillar cards and the
// asset list: its figures, its dashes, the locale, the privacy split — the
// return in money is position size and is blurred, the three percentages are
// shape and are not — and a narrow space, where it ends in an ellipsis instead
// of overflowing.
//
// The privacy test asserts the blurred and the readable half side by side, so
// a line that blurred everything would fail just as one that leaked.
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:intl/date_symbol_data_local.dart';

import 'package:finance_copilot/l10n/app_strings.dart';
import 'package:finance_copilot/services/pillars/pillar_performance.dart';
import 'package:finance_copilot/services/providers/providers.dart';
import 'package:finance_copilot/ui/widgets/performance_summary.dart';

void main() {
  setUpAll(() async => initializeDateFormatting());

  /// 1,234.5 against 1,000 put in: 234.5 (23.46%), TWRR 18%, CAGR 17%.
  PillarPerformanceSnapshot snapshot() => PillarPerformanceSnapshot(
    asOfDate: DateTime(2026, 3, 10),
    marketValue: 1234.5,
    netInvested: 1000,
    absoluteReturnAmount: 234.5,
    absoluteReturnPct: 0.2346,
    twrr: 0.18,
    cagr: 0.17,
    hasSufficientHistory: true,
  );

  late ProviderContainer container;

  Future<void> pump(
    WidgetTester tester,
    PillarPerformanceSnapshot? snap, {
    String language = 'en',
    String currency = '€',
    double width = 600,
    TextStyle? style,
  }) async {
    final locale = language == 'it' ? 'it_IT' : 'en_US';
    await tester.pumpWidget(
      ProviderScope(
        overrides: [privacyModeProvider.overrideWith((ref) => false)],
        child: MaterialApp(
          home: Scaffold(
            body: Align(
              alignment: Alignment.topLeft,
              child: SizedBox(
                width: width,
                child: PerformanceSummary(s: AppStrings.of(language), locale: locale, currency: currency, snapshot: snap, style: style),
              ),
            ),
          ),
        ),
      ),
    );
    container = ProviderScope.containerOf(tester.element(find.byType(PerformanceSummary)));
  }

  bool masked(Finder f) => find.ancestor(of: f, matching: find.byType(ImageFiltered)).evaluate().isNotEmpty;

  /// The paragraph holding the label and the percentages.
  Finder line() => find.textContaining('TWRR');

  for (final (language, label, amount, shape) in [
    ('en', 'Abs', '234.50 €', '(23.5%) · TWRR 18.0% · CAGR 17.0%'),
    ('it', 'Ass.', '234,50 €', '(23,5%) · TWRR 18,0% · CAGR 17,0%'),
  ]) {
    testWidgets('$language: the amount carries the currency given, the percentages have one decimal; privacy blurs only the amount', (
      tester,
    ) async {
      await pump(tester, snapshot(), language: language);

      expect(find.text(amount), findsOneWidget);
      final text = tester.widget<Text>(line());
      expect(text.textSpan!.toPlainText(), startsWith('$label '));
      expect(text.textSpan!.toPlainText(), endsWith(' $shape'));
      expect(masked(find.text(amount)), isFalse, reason: 'nothing is blurred before privacy is on');

      container.read(privacyModeProvider.notifier).state = true;
      await tester.pump();
      expect(masked(find.text(amount)), isTrue, reason: 'the return in money is position size');
      expect(masked(line()), isFalse, reason: 'the label and the three percentages are shape');
    });
  }

  testWidgets('a negative return keeps its sign on the amount and on the percentages', (tester) async {
    await pump(
      tester,
      PillarPerformanceSnapshot(
        asOfDate: DateTime(2026, 3, 10),
        marketValue: 850,
        netInvested: 1000,
        absoluteReturnAmount: -150,
        absoluteReturnPct: -0.15,
        twrr: -0.12,
        cagr: -0.05,
        hasSufficientHistory: true,
      ),
    );

    expect(find.text('-150.00 €'), findsOneWidget);
    expect(line(), findsOneWidget);
    expect(tester.widget<Text>(line()).textSpan!.toPlainText(), endsWith('(-15.0%) · TWRR -12.0% · CAGR -5.0%'));
  });

  testWidgets('performance not known yet: a dash for each figure, one plain line', (tester) async {
    await pump(tester, null);

    expect(find.text('Abs — · TWRR — · CAGR —'), findsOneWidget);
  });

  testWidgets('nothing valued: a dash for the amount and for each percentage, never 0', (tester) async {
    await pump(tester, PillarPerformanceSnapshot.empty(DateTime(2026, 3, 10)));

    expect(tester.widget<Text>(line()).textSpan!.toPlainText(), endsWith('(—) · TWRR — · CAGR —'));
    expect(find.text('—'), findsOneWidget, reason: 'the amount');
    expect(find.textContaining('0.0'), findsNothing);
  });

  testWidgets('a figure that cannot be worked out is a dash while the others stay', (tester) async {
    await pump(
      tester,
      PillarPerformanceSnapshot(
        asOfDate: DateTime(2026, 3, 10),
        marketValue: 1200,
        netInvested: 1000,
        absoluteReturnAmount: 200,
        absoluteReturnPct: 0.2,
        twrr: null,
        cagr: null,
        hasSufficientHistory: false,
      ),
    );

    expect(find.text('200.00 €'), findsOneWidget);
    expect(tester.widget<Text>(line()).textSpan!.toPlainText(), endsWith('(20.0%) · TWRR — · CAGR —'));
  });

  testWidgets('the style given is the style of the whole line, the amount included', (tester) async {
    const style = TextStyle(color: Color(0xFF123456), fontSize: 11);
    await pump(tester, snapshot(), style: style);

    expect(tester.widget<Text>(line()).style, style);
    expect(tester.widget<Text>(find.text('234.50 €')).style, style);
  });

  testWidgets('in a narrow space it stays one line and ends in an ellipsis, with no overflow', (tester) async {
    // Room for the label and the amount, not for the percentages after them.
    await pump(tester, snapshot(), width: 200);

    expect(tester.takeException(), isNull);
    expect(find.text('234.50 €'), findsOneWidget);
    final text = tester.widget<Text>(line());
    expect(text.maxLines, 1);
    expect(text.overflow, TextOverflow.ellipsis);
    expect(tester.getSize(line()).width, lessThanOrEqualTo(200));
    expect(tester.getSize(line()).height, lessThan(24), reason: 'one line of small text');
  });
}
