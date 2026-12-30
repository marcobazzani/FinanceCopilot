// The chart-editor flag: the launch default (the DEBUG_CHARTS environment) is
// overridden by a choice stored in the app config, until that choice is reset.
//  * the stored value is read strictly: 'true' / 'false', anything else is no
//    choice (the default applies);
//  * storing replaces the choice, resetting forgets it (the row is deleted, not
//    rewritten with the default), and the flag follows both without a restart;
//  * the dashboard's charts and the dirty dot follow the flag: with the editor
//    off the editor's edits show nowhere, whichever way the flag got there.
import 'dart:async';

import 'package:drift/native.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_riverpod/misc.dart' show Override;
import 'package:flutter_test/flutter_test.dart';

import 'package:finance_copilot/build_flags.dart';
import 'package:finance_copilot/database/database.dart';
import 'package:finance_copilot/database/providers.dart';
import 'package:finance_copilot/l10n/app_strings.dart';
import 'package:finance_copilot/models/dashboard_chart.dart';
import 'package:finance_copilot/services/providers/providers.dart';

void main() {
  group('parseStoredDebugCharts', () {
    test('reads true and false', () {
      expect(parseStoredDebugCharts('true'), isTrue);
      expect(parseStoredDebugCharts('false'), isFalse);
    });

    test('nothing stored is no choice', () {
      expect(parseStoredDebugCharts(null), isNull);
    });

    test('anything else is no choice either', () {
      for (final value in ['', 'TRUE', 'True', '1', '0', 'yes', 'no', ' true', 'banana']) {
        expect(parseStoredDebugCharts(value), isNull, reason: '"$value"');
      }
    });
  });

  group('the chart-editor flag', () {
    late AppDatabase db;

    setUp(() => db = AppDatabase.forTesting(NativeDatabase.memory()));
    tearDown(() => db.close());

    Future<String?> row() async => (await (db.select(db.appConfigs)..where((c) => c.key.equals(kDebugChartsKey))).getSingleOrNull())?.value;

    /// A container over the database, once the stored choice has loaded.
    Future<ProviderContainer> open({required bool launchDefault, List<Override> overrides = const []}) async {
      final container = ProviderContainer(
        overrides: [databaseProvider.overrideWithValue(db), debugChartsDefaultProvider.overrideWithValue(launchDefault), ...overrides],
      );
      addTearDown(container.dispose);
      // Listened to: a provider nobody listens to is paused, its stream too.
      container.listen(debugChartsProvider, (_, _) {});
      await container.read(debugChartsStoredProvider.future);
      return container;
    }

    /// Waits for the database stream to deliver the write that makes the stored
    /// choice [expected]; the flag has followed by then.
    Future<void> storedBecomes(ProviderContainer container, bool? expected) async {
      final delivered = Completer<void>();
      final subscription = container.listen<AsyncValue<bool?>>(debugChartsStoredProvider, (_, now) {
        if (now.hasValue && now.value == expected && !delivered.isCompleted) delivered.complete();
      }, fireImmediately: true);
      try {
        await delivered.future.timeout(const Duration(seconds: 5));
      } finally {
        subscription.close();
      }
    }

    test('the launch default is the environment', () async {
      final container = ProviderContainer(overrides: [databaseProvider.overrideWithValue(db)]);
      addTearDown(container.dispose);
      expect(container.read(debugChartsDefaultProvider), debugChartsEnabled);
    });

    for (final launchDefault in [false, true]) {
      test('no choice stored: the launch default ($launchDefault) is in force', () async {
        final container = await open(launchDefault: launchDefault);
        expect(container.read(debugChartsProvider), launchDefault);
      });
    }

    for (final (launchDefault, choice) in [(false, true), (true, false)]) {
      test('a stored $choice overrides a launch default of $launchDefault; resetting brings the default back', () async {
        final container = await open(launchDefault: launchDefault);

        await storeDebugCharts(db, choice);
        await storedBecomes(container, choice);
        expect(container.read(debugChartsProvider), choice);
        expect(await row(), '$choice');

        await resetDebugCharts(db);
        await storedBecomes(container, null);
        expect(container.read(debugChartsProvider), launchDefault);
        expect(await row(), isNull, reason: 'the choice is forgotten, not stored as the default');
      });
    }

    test('a choice stored before the app opened is in force once it has loaded', () async {
      await storeDebugCharts(db, true);
      final container = await open(launchDefault: false);
      expect(container.read(debugChartsProvider), isTrue);
    });

    test('storing again replaces the choice', () async {
      final container = await open(launchDefault: false);
      await storeDebugCharts(db, true);
      await storedBecomes(container, true);
      await storeDebugCharts(db, false);
      await storedBecomes(container, false);

      expect(container.read(debugChartsProvider), isFalse);
      expect((await db.select(db.appConfigs).get()).where((c) => c.key == kDebugChartsKey), hasLength(1));
      expect(await row(), 'false');
    });

    test('resetting with nothing stored changes nothing', () async {
      final container = await open(launchDefault: true);
      await resetDebugCharts(db);
      expect(container.read(debugChartsProvider), isTrue);
      expect(await row(), isNull);
    });

    test('a stored value that is no choice leaves the launch default in force', () async {
      await db.into(db.appConfigs).insert(AppConfigsCompanion.insert(key: kDebugChartsKey, value: 'banana'));
      for (final launchDefault in [false, true]) {
        final container = await open(launchDefault: launchDefault);
        expect(container.read(debugChartsProvider), launchDefault);
      }
    });

    group('the editor follows the flag', () {
      DashboardChart chart(int id, String title) =>
          DashboardChart(id: id, title: title, widgetType: 'chart', sortOrder: -id, seriesJson: '[]', createdAt: DateTime(2026, 1, 1));

      final loaded = [chart(-1, 'A'), chart(-2, 'B')];

      Future<ProviderContainer> openOverCharts({required bool launchDefault}) async {
        final container = await open(
          launchDefault: launchDefault,
          overrides: [defaultChartsLoadedProvider.overrideWith((ref) async => loaded)],
        );
        // Listened to, as the dashboard does: a provider nobody listens to is
        // paused, and so is what it reads.
        container.listen(dashboardChartsProvider, (_, _) {});
        await container.read(defaultChartsLoadedProvider.future);
        await container.read(configuredChartsProvider.future);
        return container;
      }

      List<String> titles(ProviderContainer container) => [for (final c in container.read(dashboardChartsProvider)) c.title];

      // Editing 'A' away in the editor shows on the dashboard only while the
      // editor is on; off, the dashboard keeps the charts of the JSON.
      for (final (launchDefault, choice, editorOn) in [
        (false, null, false),
        (true, null, true),
        (false, true, true),
        (true, false, false),
      ]) {
        test('default $launchDefault, stored ${choice ?? 'nothing'}: the editor is ${editorOn ? 'on' : 'off'}', () async {
          if (choice != null) await storeDebugCharts(db, choice);
          final container = await openOverCharts(launchDefault: launchDefault);

          container.read(editableChartsProvider.notifier).delete(-1);

          expect(titles(container), editorOn ? ['B'] : ['A', 'B']);
          expect(container.read(chartsDirtyProvider), editorOn);
        });
      }

      test('switching the editor on and off from the running app swaps the charts without a restart', () async {
        final container = await openOverCharts(launchDefault: false);
        expect(titles(container), ['A', 'B']);
        expect(container.read(chartsDirtyProvider), isFalse);

        await storeDebugCharts(db, true);
        await storedBecomes(container, true);
        container.read(editableChartsProvider.notifier).delete(-1);
        expect(titles(container), ['B'], reason: 'the editor edits what the dashboard shows');
        expect(container.read(chartsDirtyProvider), isTrue);

        await resetDebugCharts(db);
        await storedBecomes(container, null);
        expect(titles(container), ['A', 'B'], reason: 'back to the charts of the JSON');
        expect(container.read(chartsDirtyProvider), isFalse);
      });
    });
  });

  test('the Settings texts name the default in both languages', () {
    expect(AppStrings.en.settingsChartEditorHelp(true), endsWith('Default: on.'));
    expect(AppStrings.en.settingsChartEditorHelp(false), endsWith('Default: off.'));
    expect(AppStrings.it.settingsChartEditorHelp(true), endsWith('Predefinito: attivo.'));
    expect(AppStrings.it.settingsChartEditorHelp(false), endsWith('Predefinito: disattivo.'));
    expect(AppStrings.en.settingsResetToDefault, 'Reset to default');
    expect(AppStrings.it.settingsResetToDefault, 'Ripristina predefinito');
  });
}
