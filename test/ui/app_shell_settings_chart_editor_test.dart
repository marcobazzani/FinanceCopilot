// The app shell's Settings dialog: the chart-editor switch.
//  * it shows the launch default until a choice is stored, and names it;
//  * moving it is a choice Save stores in the app config (even one equal to the
//    default: the choice is what Reset forgets); Cancel stores nothing;
//  * Reset to default forgets the stored choice on Save (the row is deleted)
//    and brings the launch default back, and Cancel keeps it;
//  * a Save that leaves the switch alone leaves the choice as it was, and the
//    choice is saved with the other settings or not at all.
import 'dart:async';
import 'dart:io';

import 'package:drift/native.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:intl/date_symbol_data_local.dart';

import 'package:finance_copilot/build_flags.dart';
import 'package:finance_copilot/database/database.dart';
import 'package:finance_copilot/database/providers.dart';
import 'package:finance_copilot/l10n/app_strings.dart';
import 'package:finance_copilot/main.dart';
import 'package:finance_copilot/services/app_actions_controller.dart';
import 'package:finance_copilot/services/app_settings.dart';
import 'package:finance_copilot/services/market/market_price_service.dart';
import 'package:finance_copilot/services/providers/providers.dart';
import 'package:finance_copilot/services/sync/google_drive_sync_service.dart';

/// The shell keys the local DB file and the Drive backup by this name; CI
/// always passes `--dart-define=DB_FILE_NAME=…`.
const _dbFileName = String.fromEnvironment('DB_FILE_NAME');
const _pathProvider = MethodChannel('plugins.flutter.io/path_provider');

class _SignedOutSync extends GoogleDriveSyncService {
  @override
  bool get isSignedIn => false;

  @override
  String? get userEmail => null;

  @override
  bool get needsReauth => false;

  @override
  Future<bool> trySilentSignIn() async => false;

  @override
  Future<DriveFileInfo?> getRemoteInfo() async => null;
}

class _OfflinePrices extends MarketPriceService {
  _OfflinePrices(super.db);

  @override
  Future<Map<DateTime, double>> fetchHistoricalPrices(String ticker, String currency, DateTime from) async => const {};
}

void main() {
  late Directory dir;
  late AppDatabase db;

  setUpAll(() async => initializeDateFormatting());

  setUp(() async {
    dir = await Directory.systemTemp.createTemp('fc_shell_chart_editor_');
    AppSettings.resetForTesting();
    AppSettings.testConfigDir = dir;
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger.setMockMethodCallHandler(_pathProvider, (call) async => dir.path);
    db = AppDatabase.forTesting(NativeDatabase.memory());
  });

  tearDown(() async {
    await db.close();
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger.setMockMethodCallHandler(_pathProvider, null);
    AppSettings.resetForTesting();
    await dir.delete(recursive: true);
  });

  Future<void> settle(WidgetTester tester) async {
    for (var i = 0; i < 12; i++) {
      await tester.pump(const Duration(milliseconds: 60));
    }
  }

  /// Taps [finder] and lets the flow it starts run through real file I/O,
  /// alternating real time with frames until [until] holds (at most ~2 s).
  Future<void> tapWithIo(WidgetTester tester, Finder finder, {required bool Function() until}) async {
    await tester.runAsync(() async => tester.tap(finder));
    for (var i = 0; i < 40 && !until(); i++) {
      await tester.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 50)));
      await tester.pump(const Duration(milliseconds: 60));
    }
    await settle(tester);
  }

  /// Pumps the shell with the launch default pinned. Without a database file
  /// on disk it settles on the landing page.
  Future<void> pumpShell(WidgetTester tester, {required bool launchDefault, String language = 'en'}) async {
    tester.view.physicalSize = const Size(599, 1600);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          databaseProvider.overrideWithValue(db),
          googleDriveSyncProvider.overrideWith((ref) => _SignedOutSync()),
          marketPriceServiceProvider.overrideWith((ref) => _OfflinePrices(db)),
          portableLanguageProvider.overrideWith((ref) => language),
          appLocaleProvider.overrideWith((ref) => Stream.value('en_US')),
          debugChartsDefaultProvider.overrideWithValue(launchDefault),
        ],
        child: const MaterialApp(home: AppShell(enableStartupSync: false)),
      ),
    );
    // The dashboard keeps the flag listened to while it is on screen; a
    // provider nobody listens to is paused, its database stream too.
    ProviderScope.containerOf(tester.element(find.byType(AppShell))).listen(debugChartsProvider, (_, _) {});
    await settle(tester);
  }

  Future<void> unmount(WidgetTester tester) async {
    await tester.pumpWidget(const SizedBox.shrink());
    await tester.pump(const Duration(milliseconds: 100));
  }

  Future<String?> config(String key) async => (await (db.select(db.appConfigs)..where((c) => c.key.equals(key))).getSingleOrNull())?.value;

  bool dialogClosed() => find.byType(AlertDialog).evaluate().isEmpty;

  /// What the app acts on: the editor is on or off.
  bool editorOn(WidgetTester tester) => ProviderScope.containerOf(tester.element(find.byType(AppShell))).read(debugChartsProvider);

  /// The saved choice reaches the flag through the database stream: real time.
  Future<void> flagBecomes(WidgetTester tester, bool expected) async {
    for (var i = 0; i < 40 && editorOn(tester) != expected; i++) {
      await tester.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 25)));
      await tester.pump();
    }
    expect(editorOn(tester), expected, reason: 'the editor follows what Settings saved');
  }

  group('AppShell', skip: _dbFileName.isEmpty ? 'needs --dart-define=DB_FILE_NAME=<name>' : null, () {
    const s = AppStrings.en;

    Future<void> openSettings(WidgetTester tester, {AppStrings strings = s}) async {
      final registry = ProviderScope.containerOf(tester.element(find.byType(AppShell))).read(globalActionsRegistryProvider)!;
      unawaited(registry.showSettingsDialog(tester.element(find.text(strings.landingTitle))));
      await settle(tester);
      expect(find.widgetWithText(AlertDialog, strings.settingsTitle), findsOneWidget);
    }

    Finder editorSwitch([AppStrings strings = s]) => find.widgetWithText(SwitchListTile, strings.settingsChartEditor);
    Finder resetButton([AppStrings strings = s]) => find.widgetWithText(TextButton, strings.settingsResetToDefault);
    bool switchedOn(WidgetTester tester) => tester.widget<SwitchListTile>(editorSwitch()).value;

    Future<void> save(WidgetTester tester) => tapWithIo(tester, find.widgetWithText(FilledButton, s.save), until: dialogClosed);

    Future<void> cancel(WidgetTester tester) async {
      await tester.tap(find.widgetWithText(TextButton, s.cancel));
      await settle(tester);
    }

    for (final launchDefault in [false, true]) {
      testWidgets('nothing stored, launch default ${launchDefault ? 'on' : 'off'}: the switch shows it, names it and offers no reset', (
        tester,
      ) async {
        await pumpShell(tester, launchDefault: launchDefault);
        try {
          await openSettings(tester);
          expect(switchedOn(tester), launchDefault);
          expect(find.text(s.settingsChartEditorHelp(launchDefault)), findsOneWidget);
          expect(resetButton(), findsNothing, reason: 'there is no stored choice to reset');
        } finally {
          await unmount(tester);
        }
      });
    }

    for (final (launchDefault, choice) in [(false, true), (true, false)]) {
      testWidgets('launch default ${launchDefault ? 'on' : 'off'}: moving the switch to $choice and saving stores it and the editor follows', (
        tester,
      ) async {
        await pumpShell(tester, launchDefault: launchDefault);
        try {
          await openSettings(tester);
          await tester.tap(editorSwitch());
          await settle(tester);
          expect(switchedOn(tester), choice);
          expect(resetButton(), findsOneWidget, reason: 'the choice made can be forgotten');
          expect(await config(kDebugChartsKey), isNull, reason: 'nothing is stored before Save');

          await save(tester);
          expect(find.byType(AlertDialog), findsNothing);
          expect(await config(kDebugChartsKey), '$choice');
          await flagBecomes(tester, choice);
        } finally {
          await unmount(tester);
        }
      });
    }

    testWidgets('Cancel after moving the switch stores nothing', (tester) async {
      await pumpShell(tester, launchDefault: false);
      try {
        await openSettings(tester);
        await tester.tap(editorSwitch());
        await settle(tester);
        await cancel(tester);

        expect(find.byType(AlertDialog), findsNothing);
        expect(await config(kDebugChartsKey), isNull);
        expect(editorOn(tester), isFalse);
      } finally {
        await unmount(tester);
      }
    });

    testWidgets('a stored choice shows with its reset; Reset then Save forgets it and the launch default applies again', (tester) async {
      await storeDebugCharts(db, true);
      await pumpShell(tester, launchDefault: false);
      try {
        await openSettings(tester);
        expect(switchedOn(tester), isTrue, reason: 'the stored choice, not the launch default');
        expect(editorOn(tester), isTrue);
        expect(resetButton(), findsOneWidget);

        await tester.tap(resetButton());
        await settle(tester);
        expect(switchedOn(tester), isFalse, reason: 'the launch default');
        expect(resetButton(), findsNothing);
        expect(await config(kDebugChartsKey), 'true', reason: 'forgotten on Save, not before');

        await save(tester);
        expect(find.byType(AlertDialog), findsNothing);
        expect(await config(kDebugChartsKey), isNull, reason: 'the row is deleted, not rewritten with the default');
        await flagBecomes(tester, false);
      } finally {
        await unmount(tester);
      }
    });

    testWidgets('Reset then Cancel keeps the stored choice', (tester) async {
      await storeDebugCharts(db, true);
      await pumpShell(tester, launchDefault: false);
      try {
        await openSettings(tester);
        await tester.tap(resetButton());
        await settle(tester);
        await cancel(tester);

        expect(await config(kDebugChartsKey), 'true');
        expect(editorOn(tester), isTrue);
      } finally {
        await unmount(tester);
      }
    });

    testWidgets('a choice moved back to the launch default is still a choice: stored, until it is reset', (tester) async {
      await pumpShell(tester, launchDefault: false);
      try {
        await openSettings(tester);
        await tester.tap(editorSwitch());
        await settle(tester);
        await tester.tap(editorSwitch());
        await settle(tester);
        expect(switchedOn(tester), isFalse);
        expect(resetButton(), findsOneWidget);

        await save(tester);
        expect(await config(kDebugChartsKey), 'false');
      } finally {
        await unmount(tester);
      }
    });

    for (final stored in [null, 'true', 'false', 'banana']) {
      testWidgets(
        'Save with the switch left alone leaves ${stored == null
            ? 'no choice'
            : stored == 'banana'
            ? 'a stored value it cannot read'
            : 'the stored $stored'} as it was',
        (tester) async {
          if (stored != null) await db.into(db.appConfigs).insert(AppConfigsCompanion.insert(key: kDebugChartsKey, value: stored));
          await pumpShell(tester, launchDefault: false);
          try {
            await openSettings(tester);
            expect(switchedOn(tester), stored == 'true', reason: 'the stored choice when it reads, else the launch default (off)');
            await save(tester);

            expect(find.byType(AlertDialog), findsNothing);
            expect(await config(kDebugChartsKey), stored);
          } finally {
            await unmount(tester);
          }
        },
      );
    }

    testWidgets('the choice is saved with the other settings: a failing write stores none of them', (tester) async {
      // The choice is written last.
      await db.customStatement(
        "CREATE TRIGGER fail_chart_editor BEFORE INSERT ON app_configs WHEN NEW.key = '$kDebugChartsKey' "
        "BEGIN SELECT RAISE(ABORT, 'disk full'); END",
      );
      await pumpShell(tester, launchDefault: false);
      try {
        await openSettings(tester);
        await tester.enterText(find.widgetWithText(TextFormField, s.settingsDefaultTaxRate), '30');
        await tester.tap(editorSwitch());
        await settle(tester);
        await tester.tap(find.widgetWithText(FilledButton, s.save));
        await settle(tester);

        expect(await config('TAX_RATE'), '0.26', reason: 'the tax rate rolled back with the failed save');
        expect(await config(kDebugChartsKey), isNull);
        expect(find.widgetWithText(AlertDialog, s.settingsTitle), findsOneWidget, reason: 'the dialog stays open to retry');
        expect(find.text(s.settingsSaveFailed), findsOneWidget);
        expect(editorOn(tester), isFalse);
      } finally {
        await unmount(tester);
      }
    });

    testWidgets('the switch and its reset speak the UI language', (tester) async {
      const it = AppStrings.it;
      await pumpShell(tester, launchDefault: true, language: 'it');
      try {
        await openSettings(tester, strings: it);
        expect(editorSwitch(it), findsOneWidget);
        expect(find.text(it.settingsChartEditorHelp(true)), findsOneWidget);
        expect(find.text('Chart editor (debug)'), findsNothing);

        await tester.tap(editorSwitch(it));
        await settle(tester);
        expect(resetButton(it), findsOneWidget);
        expect(find.text('Reset to default'), findsNothing);
      } finally {
        await unmount(tester);
      }
    });
  });
}
