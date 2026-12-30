// Charts saved from the editor, over the default charts.
//  * the exporter, asked for a saved configuration, writes what the default
//    charts refuse: a selection no category covers, as explicit series, and a
//    combined chart's picks as picked; the loader reads both back;
//  * the notifier tells what is unsaved (apart from what is not the defaults),
//    and a reset brings the defaults back as the saved baseline too;
//  * the providers: the saved row, when there is one, is what the dashboard
//    shows (the editor off or on, edits aside); no row, or one that cannot be
//    read, is the default charts.
import 'dart:convert';

import 'package:drift/native.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_riverpod/misc.dart' show Override;
import 'package:flutter_test/flutter_test.dart';
import 'package:logging/logging.dart';

import 'package:finance_copilot/database/database.dart';
import 'package:finance_copilot/database/providers.dart';
import 'package:finance_copilot/database/tables.dart';
import 'package:finance_copilot/l10n/app_strings.dart';
import 'package:finance_copilot/services/charts/default_charts_exporter.dart';
import 'package:finance_copilot/services/charts/default_charts_loader.dart';
import 'package:finance_copilot/services/charts/editable_charts_notifier.dart';
import 'package:finance_copilot/services/providers/providers.dart';

Account _account(int id, {bool active = true}) => Account(
  id: id,
  name: 'Account $id',
  type: AccountType.bank,
  currency: 'EUR',
  institution: '',
  isActive: active,
  includeInNetWorth: true,
  sortOrder: 0,
  createdAt: DateTime(2024, 1, 1),
  updatedAt: DateTime(2024, 1, 1),
);

DashboardChart _chart(int id, String title, {String widgetType = 'chart', String series = '[]', String? sources, int sortOrder = 0}) =>
    DashboardChart(
      id: id,
      title: title,
      widgetType: widgetType,
      sortOrder: sortOrder,
      seriesJson: series,
      sourceChartIds: sources,
      createdAt: DateTime(2024, 1, 1),
    );

String _series(List<(String, int)> keys, {int sign = 1}) => jsonEncode([
  for (final (type, id) in keys) {'type': type, 'id': id, if (sign != 1) 'sign': sign},
]);

Set<String> _keys(String seriesJson) => {
  for (final e in (jsonDecode(seriesJson) as List).cast<Map<String, dynamic>>()) '${e['type']}:${e['id']}${e['sign'] == -1 ? ':-' : ''}',
};

void main() {
  final exporter = DefaultChartsExporter();
  const loader = DefaultChartsLoader();

  String export(List<DashboardChart> charts, {required bool saved, List<Account> accounts = const []}) => exporter.export(
    charts: charts,
    activeAccounts: accounts,
    activeAssets: const [],
    activeEvents: const [],
    forSavedConfig: saved,
  );

  List<DashboardChart> load(String json, {List<Account> accounts = const []}) =>
      loader.parse(json, activeAccounts: accounts, activeAssets: const [], activeEvents: const []);

  List<Map<String, dynamic>> entries(String json) => ((jsonDecode(json) as Map<String, dynamic>)['charts'] as List).cast();

  group('exporting a saved configuration', () {
    final accounts = [_account(1), _account(2), _account(3)];
    final partial = _chart(-1, 'Two of three', series: _series([('account', 1), ('account', 2)]));

    test('a selection no category covers is written as explicit series; the default charts still refuse it', () {
      final saved = entries(export([partial], saved: true, accounts: accounts)).single;
      expect(saved['categories'], isEmpty);
      expect(saved['series'], [
        {'type': 'account', 'id': 1},
        {'type': 'account', 'id': 2},
      ]);

      expect(() => export([partial], saved: false, accounts: accounts), throwsA(isA<PartialCategoryExportException>()));
    });

    test('what a category covers stays a category, the rest explicit, signs kept', () {
      final both = _chart(
        -1,
        'Mixed',
        series: jsonEncode([
          for (final a in accounts) {'type': 'account', 'id': a.id},
          {'type': 'asset_market', 'id': 7},
          {'type': 'adjustment_value', 'id': 4, 'sign': -1},
        ]),
      );
      final saved = entries(export([both], saved: true, accounts: accounts)).single;
      expect(saved['categories'], ['all_accounts']);
      expect(saved['series'], [
        {'type': 'asset_market', 'id': 7},
        {'type': 'adjustment_value', 'id': 4, 'sign': -1},
      ]);
    });

    test('a chart the categories cover entirely has no series key, saved or not', () {
      final full = _chart(-1, 'All', widgetType: 'cash', series: _series([for (final a in accounts) ('account', a.id)]));
      for (final savedConfig in [true, false]) {
        final entry = entries(export([full], saved: savedConfig, accounts: accounts)).single;
        expect(entry['categories'], ['all_accounts']);
        expect(entry.containsKey('series'), isFalse, reason: 'saved: $savedConfig');
      }
    });

    test('a combined chart keeps the sources picked, even when they are every chart; auto-include stays "*"', () {
      final a = _chart(-1, 'A');
      final b = _chart(-2, 'B');
      Map<String, dynamic> combined(String sources, {required bool saved}) =>
          entries(export([a, b, _chart(-3, 'Totals', sources: sources)], saved: saved)).last;

      expect(combined('[-1,-2]', saved: true)['sourceChartIds'], '["A","B"]', reason: 'both picked: not "all charts, whichever they become"');
      expect(combined('[-1,-2]', saved: false)['sourceChartIds'], '*', reason: 'the default charts collapse it');
      expect(combined('*', saved: true)['sourceChartIds'], '*');
    });
  });

  group('reading explicit series', () {
    test('they follow the categories; an entry of any other shape is ignored', () {
      final chart = load(
        jsonEncode({
          'charts': [
            {
              'title': 'Mine',
              'categories': ['all_accounts'],
              'series': [
                {'type': 'asset_market', 'id': 7},
                {'type': 'adjustment_value', 'id': 4, 'sign': -1},
                {'type': 'asset_market'},
                {'id': 3},
                {'type': 5, 'id': 3},
                'asset_market:8',
                null,
              ],
            },
          ],
        }),
        accounts: [_account(1)],
      ).single;
      expect(jsonDecode(chart.seriesJson), [
        {'type': 'account', 'id': 1},
        {'type': 'asset_market', 'id': 7},
        {'type': 'adjustment_value', 'id': 4, 'sign': -1},
      ]);
    });

    test('a file without series reads as before', () {
      final chart = load('{"charts":[{"title":"Cash","role":"cash","categories":["all_accounts"]}]}', accounts: [_account(1)]).single;
      expect(jsonDecode(chart.seriesJson), [
        {'type': 'account', 'id': 1},
      ]);
    });
  });

  group('a saved configuration reads back as it was saved', () {
    test('series, roles, signs, order and the combined sources', () {
      final accounts = [_account(1), _account(2), _account(3)];
      final charts = [
        _chart(-1, 'Price Changes', widgetType: 'price_changes'),
        _chart(-2, 'Totals', sources: '[-3,-4]'),
        _chart(-3, 'Cash', widgetType: 'cash', series: _series([for (final a in accounts) ('account', a.id)])),
        _chart(-4, 'Two of three', series: _series([('account', 1), ('account', 2)])),
        _chart(-5, 'Refunds', series: _series([('adjustment_value', 4)], sign: -1)),
      ];
      final back = load(export(charts, saved: true, accounts: accounts), accounts: accounts);

      expect([for (final c in back) (c.title, c.widgetType)], [for (final c in charts) (c.title, c.widgetType)]);
      expect([for (final c in back) _keys(c.seriesJson)], [for (final c in charts) _keys(c.seriesJson)]);
      final totals = back.firstWhere((c) => c.title == 'Totals');
      expect(jsonDecode(totals.sourceChartIds!), ['Cash', 'Two of three']);
    });

    test('an account that was not active when it was saved is still named', () {
      final accounts = [_account(1), _account(2, active: false)];
      final chart = _chart(-1, 'Both', series: _series([('account', 1), ('account', 2)]));
      final json = export([chart], saved: true, accounts: accounts);
      expect(_keys(load(json, accounts: [accounts.first]).single.seriesJson), {'account:1', 'account:2'});
    });
  });

  group('EditableChartsState', () {
    final defaults = [_chart(-1, 'A'), _chart(-2, 'B')];

    test('nothing saved: what is saved is the defaults, so nothing is unsaved', () {
      final s = EditableChartsState(charts: List.of(defaults), pristine: List.of(defaults));
      expect(s.saved, defaults);
      expect(s.hasUnsavedChanges, isFalse);
      expect(s.isDirty, isFalse);
    });

    test('an edit is unsaved and not the defaults; saving makes it neither unsaved nor the defaults', () {
      final n = EditableChartsNotifier(EditableChartsState(charts: List.of(defaults), pristine: List.of(defaults)));
      n.delete(-1);
      expect((n.state.hasUnsavedChanges, n.state.isDirty), (true, true));

      n.markSaved();
      expect((n.state.hasUnsavedChanges, n.state.isDirty), (false, true), reason: 'saved, but still not the defaults');
      expect([for (final c in n.state.saved) c.title], ['B']);

      n.update(_chart(-2, 'B renamed'));
      expect(n.state.hasUnsavedChanges, isTrue);
      expect([for (final c in n.state.saved) c.title], ['B'], reason: 'the saved charts do not follow the edits');
    });

    test('editing back to what is saved is no longer unsaved', () {
      final n = EditableChartsNotifier(EditableChartsState(charts: List.of(defaults), pristine: List.of(defaults)));
      n.update(_chart(-1, 'A renamed'));
      expect(n.state.hasUnsavedChanges, isTrue);
      n.update(_chart(-1, 'A'));
      expect(n.state.hasUnsavedChanges, isFalse);
    });

    test('a saved configuration apart from the defaults: not unsaved, not the defaults; reset brings the defaults as saved', () {
      final saved = [_chart(-1, 'A'), _chart(-2, 'B'), _chart(-3, 'Mine')];
      final n = EditableChartsNotifier(EditableChartsState(charts: List.of(saved), pristine: List.of(defaults), saved: List.of(saved)));
      expect((n.state.hasUnsavedChanges, n.state.isDirty), (false, true));

      n.reset();
      expect([for (final c in n.state.charts) c.title], ['A', 'B']);
      expect([for (final c in n.state.saved) c.title], ['A', 'B']);
      expect((n.state.hasUnsavedChanges, n.state.isDirty), (false, false));
    });

    test('copyWith keeps what it is not given', () {
      final s = EditableChartsState(charts: List.of(defaults), pristine: List.of(defaults), saved: [_chart(-9, 'Z')]);
      expect([for (final c in s.copyWith(charts: const []).saved) c.title], ['Z']);
      expect([for (final c in s.copyWith(saved: const []).charts) c.title], ['A', 'B']);
    });
  });

  group('the providers', () {
    late AppDatabase db;
    late List<LogRecord> warnings;
    final defaults = [_chart(-1, 'Cash', widgetType: 'cash'), _chart(-2, 'Invested')];

    setUp(() async {
      db = AppDatabase.forTesting(NativeDatabase.memory());
      await db.into(db.accounts).insert(AccountsCompanion.insert(name: 'Main'));
      await db.into(db.accounts).insert(AccountsCompanion.insert(name: 'Second'));
      warnings = [];
      final sub = Logger.root.onRecord.where((r) => r.level == Level.WARNING).listen(warnings.add);
      addTearDown(sub.cancel);
    });
    tearDown(() => db.close());

    const mineAndCash = {
      'charts': [
        {
          'role': 'cash',
          'title': 'Cash',
          'categories': ['all_accounts'],
        },
        {
          'widgetType': 'chart',
          'title': 'Mine',
          'series': [
            {'type': 'account', 'id': 1},
          ],
        },
        {'widgetType': 'chart', 'title': 'Totals', 'sourceChartIds': '["Cash","Mine"]'},
      ],
    };

    /// A container as the dashboard keeps it: listened to, loaded.
    Future<ProviderContainer> open({bool editor = false, List<Override> overrides = const []}) async {
      final container = ProviderContainer(
        overrides: [
          databaseProvider.overrideWithValue(db),
          debugChartsDefaultProvider.overrideWithValue(editor),
          defaultChartsLoadedProvider.overrideWith((ref) async => defaults),
          ...overrides,
        ],
      );
      addTearDown(container.dispose);
      container.listen(dashboardChartsProvider, (_, _) {});
      container.listen(unsavedChartsProvider, (_, _) {});
      container.listen(chartsDirtyProvider, (_, _) {});
      await container.read(debugChartsStoredProvider.future);
      await container.read(configuredChartsProvider.future);
      return container;
    }

    List<String> titles(List<DashboardChart> charts) => [for (final c in charts) c.title];

    test('no saved configuration: the default charts, and nothing to save', () async {
      final c = await open(editor: true);
      expect(titles(c.read(configuredChartsProvider).requireValue), ['Cash', 'Invested']);
      expect(titles(c.read(dashboardChartsProvider)), ['Cash', 'Invested']);
      expect((c.read(unsavedChartsProvider), c.read(chartsDirtyProvider)), (false, false));
      expect(warnings, isEmpty);
    });

    test('a saved configuration is the charts, the editor off or on, over the default charts', () async {
      await saveCharts(db, jsonEncode(mineAndCash));
      for (final editor in [false, true]) {
        final c = await open(editor: editor);
        expect(titles(c.read(dashboardChartsProvider)), ['Cash', 'Mine', 'Totals'], reason: 'editor: $editor');
        final editable = c.read(editableChartsProvider);
        expect(titles(editable.pristine), ['Cash', 'Invested'], reason: 'Reset to Defaults still goes back to the defaults');
        expect(editable.hasUnsavedChanges, isFalse);
        expect(c.read(chartsDirtyProvider), editor, reason: 'it is not the defaults: worth exporting, when the editor is on');
      }
    });

    test('a saved configuration is expanded against the live accounts: a new account joins the categories, not the explicit series', () async {
      await saveCharts(db, jsonEncode(mineAndCash));
      await db.into(db.accounts).insert(AccountsCompanion.insert(name: 'Third'));
      final c = await open();
      final byTitle = {for (final chart in c.read(dashboardChartsProvider)) chart.title: chart};
      expect(_keys(byTitle['Cash']!.seriesJson), {'account:1', 'account:2', 'account:3'});
      expect(_keys(byTitle['Mine']!.seriesJson), {'account:1'});
    });

    test('edits show only in the editor, until they are saved', () async {
      await saveCharts(db, jsonEncode(mineAndCash));
      final off = await open();
      off.read(editableChartsProvider.notifier).delete(off.read(editableChartsProvider).charts.first.id);
      expect(titles(off.read(dashboardChartsProvider)), ['Cash', 'Mine', 'Totals'], reason: 'the editor is off: what is saved');
      expect(off.read(unsavedChartsProvider), isFalse, reason: 'no editor, no dot');

      final on = await open(editor: true);
      on.read(editableChartsProvider.notifier).delete(on.read(editableChartsProvider).charts.first.id);
      expect(titles(on.read(dashboardChartsProvider)), ['Mine', 'Totals']);
      expect(on.read(unsavedChartsProvider), isTrue);

      on.read(editableChartsProvider.notifier).markSaved();
      expect(on.read(unsavedChartsProvider), isFalse);
    });

    test('a saved configuration that cannot be read leaves the default charts, and says so', () async {
      for (final bad in ['not json', '{"graphs": []}', '{"charts": [3]}']) {
        warnings.clear();
        await saveCharts(db, bad);
        final c = await open();
        expect(titles(c.read(dashboardChartsProvider)), ['Cash', 'Invested'], reason: bad);
        expect(warnings.map((w) => w.message), contains(startsWith('The saved charts cannot be read')), reason: bad);
      }
    });

    test('saving again replaces the saved configuration; resetting forgets it', () async {
      Future<List<String>> rows() async => [
        for (final r in await db.select(db.appConfigs).get())
          if (r.key == kSavedChartsKey) r.value,
      ];

      await saveCharts(db, jsonEncode(mineAndCash));
      await saveCharts(db, '{"charts":[]}');
      expect(await rows(), ['{"charts":[]}']);

      await resetSavedCharts(db);
      expect(await rows(), isEmpty);
      await resetSavedCharts(db);
      expect(await rows(), isEmpty, reason: 'resetting with nothing saved is no error');

      final c = await open();
      expect(titles(c.read(dashboardChartsProvider)), ['Cash', 'Invested']);
    });

    test('the charts the editor saves are the charts the next start loads', () async {
      final first = await open(editor: true);
      final notifier = first.read(editableChartsProvider.notifier);
      notifier.add(_chart(0, 'Only Main', series: _series([('account', 1)])));
      notifier.delete(-2);
      final json = exporter.export(
        charts: first.read(editableChartsProvider).charts,
        activeAccounts: [for (final a in await db.select(db.accounts).get()) a],
        activeAssets: const [],
        activeEvents: const [],
        forSavedConfig: true,
      );
      await saveCharts(db, json);

      final second = await open();
      expect(titles(second.read(dashboardChartsProvider)), ['Cash', 'Only Main']);
      expect(_keys(second.read(dashboardChartsProvider).last.seriesJson), {'account:1'});
    });
  });

  test('the texts of saving the charts speak both languages', () {
    expect(AppStrings.en.chartSaveTitle, 'Save charts');
    expect(AppStrings.it.chartSaveTitle, 'Salva grafici');
    expect(AppStrings.en.chartsSaved, 'Charts saved');
    expect(AppStrings.it.chartsSaved, 'Grafici salvati');
    expect(AppStrings.en.chartsSaveFailed, 'The charts could not be saved');
    expect(AppStrings.it.chartsSaveFailed, 'Impossibile salvare i grafici');
    expect(AppStrings.en.chartResetConfirmBody, contains('saved configuration'));
    expect(AppStrings.it.chartResetConfirmBody, contains('configurazione salvata'));
  });
}
