// History tab: the charts the editor saves are the charts of the app.
//  * Save is one of the editor's buttons, with a dot while there are edits a
//    restart would lose; it stores the charts in the app config and says so;
//  * after a restart the saved charts show, over the default charts, with the
//    editor off too;
//  * Reset to Defaults forgets the saved charts with the edits;
//  * a write that fails is said, and changes nothing: the edits stay unsaved,
//    the saved charts stay as they were;
//  * Export still writes the default charts, which refuse what only a saved
//    configuration can hold.
import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:intl/date_symbol_data_local.dart';

import 'package:finance_copilot/l10n/app_strings.dart';
import 'package:finance_copilot/models/dashboard_chart.dart';
import 'package:finance_copilot/services/providers/providers.dart';

import 'dashboard_harness.dart';

void main() {
  const s = AppStrings.en;
  final h = DashboardHarness();

  setUpAll(() async => initializeDateFormatting());
  setUp(h.open);
  tearDown(h.close);

  Finder save() => find.byTooltip(s.chartSaveTitle);
  Finder unsavedDot() => find.byKey(const Key('chartsUnsavedDot'));
  Finder tile(String title) => find.widgetWithText(ExpansionTile, title);

  Future<String?> savedRow() async =>
      (await (h.db.select(h.db.appConfigs)..where((c) => c.key.equals(kSavedChartsKey))).getSingleOrNull())?.value;

  List<String> titles() => [for (final c in h.container.read(dashboardChartsProvider)) c.title];

  Future<void> open(WidgetTester tester, {bool editor = true}) async {
    await h.pump(tester, overrides: [debugChartsDefaultProvider.overrideWithValue(editor)]);
    await h.openTab(tester, 'History');
  }

  /// A new start of the app over the same database.
  Future<void> restart(WidgetTester tester, {bool editor = false}) async {
    await h.unmount(tester);
    await open(tester, editor: editor);
  }

  void deleteChart(String title) {
    h.container.read(editableChartsProvider.notifier).delete(h.container.read(dashboardChartsProvider).firstWhere((c) => c.title == title).id);
  }

  Future<void> tapSave(WidgetTester tester) async {
    await tester.tap(save());
    await h.settle(tester);
  }

  testWidgets('Save is one of the editor buttons: there with the editor on, not without it', (tester) async {
    await h.seed();
    await open(tester, editor: false);
    try {
      expect(save(), findsNothing);
    } finally {
      await h.unmount(tester);
    }
    await open(tester);
    try {
      expect(save(), findsOneWidget);
      expect(unsavedDot(), findsNothing, reason: 'nothing edited yet');
    } finally {
      await h.unmount(tester);
    }
  });

  testWidgets('Save stores the charts, says so, and clears the dot; a restart shows them with the editor off', (tester) async {
    await h.seed();
    await open(tester);
    try {
      expect(tile('Invested'), findsOneWidget);
      deleteChart('Invested');
      await h.settle(tester);
      expect(unsavedDot(), findsOneWidget);
      expect(await savedRow(), isNull, reason: 'an edit is not saved by itself');

      await tapSave(tester);
      expect(find.text(s.chartsSaved), findsOneWidget);
      expect(unsavedDot(), findsNothing);
      final saved = jsonDecode((await savedRow())!) as Map<String, dynamic>;
      expect([for (final c in saved['charts'] as List) (c as Map)['title']], isNot(contains('Invested')));
      expect([for (final c in saved['charts'] as List) (c as Map)['title']], contains('Cash'));

      await restart(tester);
      expect(titles(), isNot(contains('Invested')), reason: 'the saved charts, over the default charts');
      expect(titles(), contains('Cash'));
      expect(tile('Invested'), findsNothing);
      expect(tile('Total Assets'), findsOneWidget, reason: 'the rest is as it was');
      expect(find.byTooltip(s.chartResetDefaults), findsNothing, reason: 'the editor is off: it is the charts, not an edit');
    } finally {
      await h.unmount(tester);
    }
  });

  testWidgets('with the editor on again, the saved charts are the starting point: nothing unsaved, and Save leaves them as they are', (
    tester,
  ) async {
    await h.seed();
    await open(tester);
    try {
      deleteChart('Invested');
      await h.settle(tester);
      await tapSave(tester);
      final first = await savedRow();

      await restart(tester, editor: true);
      expect(titles(), isNot(contains('Invested')));
      expect(unsavedDot(), findsNothing);
      await tapSave(tester);
      expect(await savedRow(), first, reason: 'what is saved reads back and writes the same');
    } finally {
      await h.unmount(tester);
    }
  });

  testWidgets('Reset to Defaults asks, and forgets the saved charts with the edits; Cancel keeps both', (tester) async {
    await h.seed();
    await open(tester);
    try {
      deleteChart('Invested');
      await h.settle(tester);
      await tapSave(tester);
      deleteChart('Cash');
      await h.settle(tester);

      await tester.tap(find.byTooltip(s.chartResetDefaults));
      await h.settle(tester);
      expect(find.text(s.chartResetConfirmBody), findsOneWidget, reason: 'it says the saved configuration goes too');
      await h.tapDialogButton(tester, s.cancel);
      expect(titles(), isNot(contains('Cash')));
      expect(await savedRow(), isNotNull);

      await tester.tap(find.byTooltip(s.chartResetDefaults));
      await h.settle(tester);
      await h.tapDialogButton(tester, s.chartResetDefaults);
      expect(await savedRow(), isNull, reason: 'the row is deleted, not rewritten with the defaults');
      expect(titles(), containsAll(['Invested', 'Cash']));
      expect(unsavedDot(), findsNothing);

      await restart(tester);
      expect(tile('Invested'), findsOneWidget, reason: 'the default charts, again');
    } finally {
      await h.unmount(tester);
    }
  });

  testWidgets('a failed Save is said and changes nothing: the edit stays unsaved, nothing is stored', (tester) async {
    await h.seed();
    await h.db.customStatement(
      "CREATE TRIGGER fail_save BEFORE INSERT ON app_configs WHEN NEW.key = '$kSavedChartsKey' BEGIN SELECT RAISE(ABORT, 'disk full'); END",
    );
    await open(tester);
    try {
      deleteChart('Invested');
      await h.settle(tester);
      await tapSave(tester);

      expect(find.text(s.chartsSaveFailed), findsOneWidget);
      expect(find.text(s.chartsSaved), findsNothing);
      expect(await savedRow(), isNull);
      expect(unsavedDot(), findsOneWidget, reason: 'still not saved');
    } finally {
      await h.unmount(tester);
    }
  });

  testWidgets('a failed reset is said and changes nothing: the edits and the saved charts stay', (tester) async {
    await h.seed();
    await open(tester);
    try {
      deleteChart('Invested');
      await h.settle(tester);
      await tapSave(tester);
      // The "saved" snack bar goes first: the next one waits behind it.
      await tester.pump(const Duration(seconds: 5));
      deleteChart('Cash');
      await h.settle(tester);
      await h.db.customStatement(
        "CREATE TRIGGER fail_reset BEFORE DELETE ON app_configs WHEN OLD.key = '$kSavedChartsKey' BEGIN SELECT RAISE(ABORT, 'locked'); END",
      );

      await tester.tap(find.byTooltip(s.chartResetDefaults));
      await h.settle(tester);
      await h.tapDialogButton(tester, s.chartResetDefaults);

      expect(find.text(s.chartsSaveFailed), findsOneWidget);
      expect(await savedRow(), isNotNull);
      expect(titles(), isNot(contains('Cash')), reason: 'the edits are still there');
      expect(unsavedDot(), findsOneWidget);
    } finally {
      await h.unmount(tester);
    }
  });

  testWidgets('a selection no category covers: Export says it cannot, Save keeps it, a restart still has it', (tester) async {
    await h.seed();
    await open(tester);
    try {
      h.container
          .read(editableChartsProvider.notifier)
          .add(
            DashboardChart(
              id: 0,
              title: 'Odd',
              widgetType: 'chart',
              sortOrder: 0,
              seriesJson: '[{"type":"account","id":999}]',
              createdAt: DateTime(2026, 1, 1),
            ),
          );
      await h.settle(tester);

      await tester.tap(find.byTooltip(s.chartExportTitle));
      await h.settle(tester);
      expect(find.text(s.chartExportPartialTitle), findsOneWidget, reason: 'the default charts name no account');
      await h.tapDialogButton(tester, s.cancel);

      await tapSave(tester);
      expect(find.text(s.chartsSaved), findsOneWidget);
      expect(await savedRow(), contains('"series"'));

      await restart(tester);
      final odd = h.container.read(dashboardChartsProvider).where((c) => c.title == 'Odd');
      expect(odd, hasLength(1));
      expect(jsonDecode(odd.single.seriesJson), [
        {'type': 'account', 'id': 999},
      ]);
    } finally {
      await h.unmount(tester);
    }
  });

  testWidgets('Export still writes the charts as the default charts, and copies them', (tester) async {
    String? clipboard;
    tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(SystemChannels.platform, (call) async {
      if (call.method == 'Clipboard.setData') clipboard = (call.arguments as Map)['text'] as String?;
      return null;
    });
    addTearDown(() => tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(SystemChannels.platform, null));
    await h.seed();
    await open(tester);
    try {
      await tester.tap(find.byTooltip(s.chartExportTitle));
      await h.settle(tester);
      expect(find.text(s.chartExportInstructions), findsOneWidget);
      final json = tester.widget<SelectableText>(find.byType(SelectableText)).data!;
      expect(clipboard, json, reason: 'what is shown is what was copied');
      final charts = (jsonDecode(json) as Map<String, dynamic>)['charts'] as List;
      expect([for (final c in charts) (c as Map)['title']], contains('Totals'));
      expect((charts.firstWhere((c) => (c as Map)['title'] == 'Totals') as Map)['sourceChartIds'], contains('Total Assets'));
      expect([for (final c in charts) (c as Map).containsKey('id')], everyElement(isFalse), reason: 'no ids: they are in-memory only');
    } finally {
      await h.unmount(tester);
    }
  });
}
