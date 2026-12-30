// Edit Combined Chart: the dialog opens with the sources of the chart it edits
// ticked. The Totals chart of the default charts names its sources by title
// (the JSON-driven form: in-memory ids do not outlive a reload), the dialog's
// own Save writes ids, and "auto-include" writes '*'. The dialog used to read
// ids only, swallowing the error on a title: nothing was ticked and Save
// stayed off.
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:intl/date_symbol_data_local.dart';

import 'package:finance_copilot/l10n/app_strings.dart';
import 'package:finance_copilot/models/dashboard_chart.dart';
import 'package:finance_copilot/services/providers/providers.dart';
import 'package:finance_copilot/ui/screens/dashboard/dashboard_screen.dart';

import 'dashboard_harness.dart';

void main() {
  const s = AppStrings.en;
  final h = DashboardHarness();

  setUpAll(() async => initializeDateFormatting());
  setUp(h.open);
  tearDown(h.close);

  DashboardChart chart(int id, String title, int sortOrder, {String? sources}) => DashboardChart(
    id: id,
    title: title,
    widgetType: 'chart',
    sortOrder: sortOrder,
    seriesJson: '[]',
    sourceChartIds: sources,
    createdAt: DateTime(2026, 1, 1),
  );

  Finder dialog() => find.byType(AlertDialog);
  Finder row(String title) => find.descendant(of: dialog(), matching: find.widgetWithText(CheckboxListTile, title));
  Finder autoAll() => row(s.chartCombineAutoAll);
  bool ticked(WidgetTester tester, Finder row) => tester.widget<CheckboxListTile>(row).value ?? false;
  bool saveEnabled(WidgetTester tester) =>
      tester.widget<FilledButton>(find.descendant(of: dialog(), matching: find.widgetWithText(FilledButton, s.save))).onPressed != null;

  /// The titles of the charts to combine that are ticked, in the dialog's order.
  List<String> tickedCharts(WidgetTester tester, Iterable<String> titles) => [
    for (final title in titles)
      if (ticked(tester, row(title))) title,
  ];

  Future<void> openEditor(WidgetTester tester, {List<DashboardChart>? charts, String combined = 'Totals'}) async {
    await h.seed();
    await h.pump(
      tester,
      overrides: [
        // The editor on whatever the environment says.
        debugChartsDefaultProvider.overrideWithValue(true),
        if (charts != null) dashboardChartsProvider.overrideWithValue(charts),
      ],
    );
    await h.openTab(tester, 'History');
    final edit = find.descendant(of: find.widgetWithText(ChartCard, combined), matching: find.byTooltip(s.edit));
    await tester.ensureVisible(edit);
    await h.settle(tester);
    await tester.tap(edit);
    await h.settle(tester);
    expect(find.widgetWithText(AlertDialog, s.chartCombineEditTitle), findsOneWidget);
  }

  const defaultSources = ['Total Assets', 'Saving', 'Invested', 'Cash', 'Portfolio', 'Net Asset Value'];
  const others = ['Liquid Investments', 'Performance'];

  testWidgets('the Totals of the default charts opens with its sources ticked, and can be saved as it is', (tester) async {
    await openEditor(tester);
    try {
      expect(tickedCharts(tester, [...defaultSources, ...others]), defaultSources);
      expect(ticked(tester, autoAll()), isFalse);
      expect(saveEnabled(tester), isTrue, reason: 'two or more charts are picked');
    } finally {
      await h.unmount(tester);
    }
  });

  testWidgets('what the dialog saved reads back: the picks survive a Save and a second edit', (tester) async {
    await openEditor(tester);
    try {
      await tester.tap(row('Cash'));
      await h.settle(tester);
      await tester.tap(row('Liquid Investments'));
      await h.settle(tester);
      final picked = [...defaultSources.where((t) => t != 'Cash'), 'Liquid Investments'];
      expect(tickedCharts(tester, [...defaultSources, ...others]), unorderedEquals(picked));
      await h.tapDialogButton(tester, s.save);

      // The chart now names its sources by id.
      final saved = h.container.read(dashboardChartsProvider).singleWhere((c) => c.title == 'Totals');
      expect(saved.sourceChartIds, startsWith('[-'), reason: 'ids, not titles');

      final edit = find.descendant(of: find.widgetWithText(ChartCard, 'Totals'), matching: find.byTooltip(s.edit));
      await tester.ensureVisible(edit);
      await h.settle(tester);
      await tester.tap(edit);
      await h.settle(tester);
      expect(tickedCharts(tester, [...defaultSources, ...others]), unorderedEquals(picked));
      expect(saveEnabled(tester), isTrue);
    } finally {
      await h.unmount(tester);
    }
  });

  testWidgets('a chart combining every chart opens with Auto-include ticked and the rows locked', (tester) async {
    await openEditor(
      tester,
      charts: [
        chart(-1, 'Zeta', 0),
        chart(-2, 'Overlay', 1, sources: '*'),
        chart(-3, 'Alpha', 2),
      ],
      combined: 'Overlay',
    );
    try {
      expect(ticked(tester, autoAll()), isTrue);
      for (final title in ['Zeta', 'Alpha']) {
        expect(ticked(tester, row(title)), isTrue, reason: '$title is included');
        expect(tester.widget<CheckboxListTile>(row(title)).onChanged, isNull, reason: '$title is locked while everything is included');
      }
      expect(saveEnabled(tester), isTrue);
    } finally {
      await h.unmount(tester);
    }
  });

  testWidgets('sources named by title are matched by title: a title no chart has is ignored', (tester) async {
    await openEditor(
      tester,
      charts: [
        chart(-1, 'Zeta', 0),
        chart(-2, 'Overlay', 1, sources: '["Alpha","Gone"]'),
        chart(-3, 'Alpha', 2),
        chart(-4, 'Beta', 3),
      ],
      combined: 'Overlay',
    );
    try {
      expect(tickedCharts(tester, ['Zeta', 'Alpha', 'Beta']), ['Alpha']);
      expect(saveEnabled(tester), isFalse, reason: 'one chart is not a combination');
    } finally {
      await h.unmount(tester);
    }
  });

  testWidgets('sources named by id: a chart that is gone no longer counts towards the two Save needs', (tester) async {
    await openEditor(
      tester,
      charts: [
        chart(-1, 'Zeta', 0),
        chart(-2, 'Overlay', 1, sources: '[-1,-3,-99]'),
        chart(-3, 'Alpha', 2),
      ],
      combined: 'Overlay',
    );
    try {
      expect(tickedCharts(tester, ['Zeta', 'Alpha']), ['Zeta', 'Alpha']);
      expect(saveEnabled(tester), isTrue);

      await tester.tap(row('Alpha'));
      await h.settle(tester);
      expect(tickedCharts(tester, ['Zeta', 'Alpha']), ['Zeta']);
      expect(saveEnabled(tester), isFalse, reason: 'one chart you can see, and one that is gone, are not two');
    } finally {
      await h.unmount(tester);
    }
  });
}
