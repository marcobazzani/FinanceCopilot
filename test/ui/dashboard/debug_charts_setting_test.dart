// History tab: the chart editor (its floating buttons, and edit / delete / move
// on each collapsible chart) is on when the stored choice says so, whatever the
// launch default. Switching the choice from the running app shows or hides it
// on the open screen, with no restart.
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:intl/date_symbol_data_local.dart';

import 'package:finance_copilot/l10n/app_strings.dart';
import 'package:finance_copilot/services/providers/providers.dart';

import 'dashboard_harness.dart';

void main() {
  const s = AppStrings.en;
  final h = DashboardHarness();

  setUpAll(() async => initializeDateFormatting());
  setUp(h.open);
  tearDown(h.close);

  Finder fab(String tooltip) => find.byTooltip(tooltip);
  Finder tileAction(String chart, String tooltip) =>
      find.descendant(of: find.widgetWithText(ExpansionTile, chart), matching: find.byTooltip(tooltip));

  /// Every part of the editor is on screen, or none of it is.
  void expectEditor(bool shown) {
    final matcher = shown ? findsOneWidget : findsNothing;
    for (final tooltip in [s.chartExportTitle, s.chartResetDefaults, s.chartNewTitle]) {
      expect(fab(tooltip), matcher, reason: 'the "$tooltip" button');
    }
    expect(tileAction('Invested', s.edit), matcher);
    expect(tileAction('Invested', s.delete), matcher);
  }

  Future<void> openHistory(WidgetTester tester, {required bool launchDefault}) async {
    await h.pump(tester, overrides: [debugChartsDefaultProvider.overrideWithValue(launchDefault)]);
    await h.openTab(tester, 'History');
    // The charts under test are really there: only the editor differs.
    expect(find.widgetWithText(ExpansionTile, 'Invested'), findsOneWidget);
  }

  for (final (launchDefault, stored, shown) in [
    (false, null, false),
    (true, null, true),
    (false, true, true),
    (true, false, false),
  ]) {
    testWidgets('launch default ${launchDefault ? 'on' : 'off'}, stored ${stored ?? 'nothing'}: the editor is ${shown ? 'shown' : 'hidden'}', (
      tester,
    ) async {
      await h.seed();
      if (stored != null) await storeDebugCharts(h.db, stored);
      await openHistory(tester, launchDefault: launchDefault);
      try {
        expectEditor(shown);
      } finally {
        await h.unmount(tester);
      }
    });
  }

  testWidgets('storing the choice shows the editor on the open screen; resetting it hides the editor again', (tester) async {
    await h.seed();
    await openHistory(tester, launchDefault: false);
    try {
      expectEditor(false);

      await storeDebugCharts(h.db, true);
      await h.settle(tester);
      expectEditor(true);

      await resetDebugCharts(h.db);
      await h.settle(tester);
      expectEditor(false);
    } finally {
      await h.unmount(tester);
    }
  });

  testWidgets('a stored off hides the editor a launch default turned on, and resetting brings it back', (tester) async {
    await h.seed();
    await openHistory(tester, launchDefault: true);
    try {
      expectEditor(true);

      await storeDebugCharts(h.db, false);
      await h.settle(tester);
      expectEditor(false);

      await resetDebugCharts(h.db);
      await h.settle(tester);
      expectEditor(true);
    } finally {
      await h.unmount(tester);
    }
  });
}
