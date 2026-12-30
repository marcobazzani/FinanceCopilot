import 'dart:convert';
import 'dart:io';
import 'dart:math';
import 'dart:ui';

import 'package:fl_chart/fl_chart.dart';
import 'package:flutter/foundation.dart' show defaultTargetPlatform, TargetPlatform, ValueListenable;
import 'package:flutter/gestures.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_riverpod/legacy.dart';
import 'package:drift/drift.dart' show OrderingTerm, Variable;
import 'package:intl/intl.dart';
import 'package:url_launcher/url_launcher.dart';
import '../../../utils/asset_value_math.dart';
import '../../../utils/chart_math.dart' as chart_math;
import '../../../utils/dialogs.dart';
import '../../../utils/formatters.dart' as fmt;
import 'package:finance_copilot/utils/logger.dart' show getLogger;
import 'package:finance_copilot/utils/visualization_clock.dart' show startOfNextDay;

import '../../../database/database.dart';
import '../../../database/tables.dart';
import '../../../database/providers.dart';
import '../../../l10n/app_strings.dart';
import '../../../models/dashboard_chart.dart';
import 'package:finance_copilot/services/charts/default_charts_exporter.dart';
import 'package:finance_copilot/services/charts/default_charts_loader.dart';
import 'package:finance_copilot/services/classification/cash_flow_explanation.dart';
import 'package:finance_copilot/services/classification/cash_flow_sankey.dart';
import 'package:finance_copilot/services/classification/ledger_roles.dart' show EventRefund, resolveSavingItems;
import 'package:finance_copilot/ui/screens/events/transaction_edit_screen.dart' show openTransactionEditor;
import 'package:finance_copilot/ui/screens/classification/categories_rules_screen.dart';
import 'package:finance_copilot/services/classification/spending_by_category.dart';
import 'package:finance_copilot/services/classification/untracked_explanation.dart';
import 'package:finance_copilot/services/domain/asset_event_service.dart' show AssetEventService;
import 'package:finance_copilot/services/domain/asset_service.dart' show AssetStats;
import 'package:finance_copilot/services/domain/expense_offsets.dart' show OffsetResolution;
import 'package:finance_copilot/services/market/exchange_rate_service.dart';
import 'package:finance_copilot/services/pillars/financial_health_service.dart';
import 'package:finance_copilot/services/pillars/health_balance_sheet.dart';
import 'package:finance_copilot/services/pillars/pillar_performance.dart';
import 'package:finance_copilot/services/portfolio/allocation_computation_service.dart';
import '../../../services/providers/providers.dart';
import '../../widgets/ath_celebration_overlay.dart';
import '../../widgets/global_app_bar_actions.dart';
import '../../widgets/privacy_text.dart';
import '../../widgets/category_ui.dart';
import '../../widgets/empty_state.dart';
import '../../widgets/footnote.dart';
import '../../widgets/row_icon_badge.dart';
import '../../widgets/sankey_chart.dart';
import 'package:finance_copilot/ui/screens/allocation/allocation_tab.dart';
import '../../widgets/mobile_pull_to_refresh.dart';
import 'cash_flow_period.dart';
import 'eoy_projection.dart';
import 'fullscreen_chart_screen.dart';
import 'income_yoy.dart';

part 'models.dart';
part 'rate_resolver.dart';
part 'data_providers.dart';
part 'cashflow_math.dart';
part 'chart_card.dart';
part 'unified_chart.dart';
part 'daily_changes_card.dart';
part 'cashflow_tab.dart';
part 'yearly_summary_table.dart';
part 'monthly_grid.dart';
part 'cash_flow_explain_dialog.dart';
part 'yoy_diff_table.dart';
part 'cashflow_charts.dart';
part 'cash_flow_sankey_chart.dart';
part 'cash_flow_stats.dart';
part 'cash_flow_stat_charts.dart';
part 'cash_flow_overview.dart';
part 'cash_flow_period_bar.dart';
part 'totals_table.dart';
part 'health_tab.dart';
part 'chart_editor_dialog.dart';

final _chartsLog = getLogger('DashboardCharts');

// ════════════════════════════════════════════════════
// Dashboard screen with dynamic custom charts
// ════════════════════════════════════════════════════

/// A series key `'<type>:<id>'` (e.g. `'asset_market:5'`) split into its type
/// and numeric id; null for a key of any other shape (`'_total'`,
/// `'cf:saving'`).
({String type, int id})? parseSeriesKey(String key) {
  final parts = key.split(':');
  if (parts.length != 2) return null;
  final id = int.tryParse(parts[1]);
  return id == null ? null : (type: parts[0], id: id);
}

/// Public facade over the role resolvers living on `_DashboardScreenState`.
/// Lets tests (and any future external caller) compute role-driven totals
/// without reaching into the private State class. The semantics and
/// fallbacks are defined on `_DashboardScreenState.spotsForRole`.
class ChartRoles {
  const ChartRoles._();

  static List<FlSpot> spotsForRole(
    String role,
    List<DashboardChart> charts,
    AllSeriesData allData,
    List<Asset> activeAssets,
  ) => _DashboardScreenState.spotsForRole(role, charts, allData, activeAssets);

  static Set<int> assetIdsForRoleTotal(
    String role,
    List<DashboardChart> charts,
    AllSeriesData allData,
    List<Asset> activeAssets,
  ) => _DashboardScreenState.assetIdsForRoleTotal(role, charts, allData, activeAssets);

  /// The series a role's chart is made of (its fallback composition when the
  /// chart is missing), before they are folded into a total.
  static List<ChartSeries> seriesForRole(
    String role,
    List<DashboardChart> charts,
    AllSeriesData allData,
    List<Asset> activeAssets,
  ) => _DashboardScreenState._seriesForRole(role, charts, allData, activeAssets);

  static double valueForRole(
    String role,
    List<DashboardChart> charts,
    AllSeriesData allData,
    List<Asset> activeAssets,
  ) => _DashboardScreenState.valueForRole(role, charts, allData, activeAssets);
}

class DashboardScreen extends ConsumerStatefulWidget {
  const DashboardScreen({super.key});

  @override
  ConsumerState<DashboardScreen> createState() => _DashboardScreenState();
}

class _ChartZoom {
  double? minX, maxX, minY, maxY;
}

/// The red dot on a chart-editor button that has something to do.
class _DirtyDot extends StatelessWidget {
  const _DirtyDot({super.key});

  @override
  Widget build(BuildContext context) => Container(
    width: 12,
    height: 12,
    decoration: BoxDecoration(
      color: Colors.red.shade400,
      shape: BoxShape.circle,
      border: Border.all(color: Theme.of(context).scaffoldBackgroundColor, width: 2),
    ),
  );
}

class _DashboardScreenState extends ConsumerState<DashboardScreen> with SingleTickerProviderStateMixin {
  late final TabController _tabController;
  final _hiddenPerChart = <int, Set<String>>{}; // chartId → hidden series keys
  final _chartHeights = <int, double>{}; // chartId → user-set height
  final _chartZooms = <int, _ChartZoom>{}; // chartId → independent zoom
  final _hideComponents = <int, bool>{}; // chartId → hide individual lines
  static const _defaultChartHeight = 420.0;
  static const _minChartHeight = 200.0;
  static const _maxChartHeight = 900.0;

  /// Drives the ATH celebration overlay. Created once per Dashboard mount
  /// so its confetti controllers and overlay entry have a clean lifetime.
  late final AthCelebrationController _athController;

  /// Index of the History tab in the [TabBarView] below. Used by the
  /// history-tab-seen gate so the auto-fire ATH overlay only triggers
  /// once the user has actually navigated to the History tab.
  static const int _historyTabIndex = 1;

  @override
  void initState() {
    super.initState();
    _tabController = TabController(length: 4, vsync: this);
    _athController = AthCelebrationController();
    // History-tab gate: flip the provider once the user lands on the
    // History tab. The listener fires per animation tick; gate on
    // `!indexIsChanging` so we only flip when the swipe has settled.
    _tabController.addListener(() {
      if (_tabController.indexIsChanging) return;
      if (_tabController.index != _historyTabIndex) return;
      final notifier = ref.read(historyTabSeenThisSessionProvider.notifier);
      if (!notifier.state) notifier.state = true;
    });
  }

  @override
  void dispose() {
    _athController.dispose();
    _tabController.dispose();
    super.dispose();
  }

  Set<String> _hiddenFor(int chartId) => _hiddenPerChart.putIfAbsent(chartId, () => {});

  double _heightFor(int chartId) => _chartHeights.putIfAbsent(chartId, () => _defaultChartHeight);

  _ChartZoom _zoomFor(int chartId) => _chartZooms.putIfAbsent(chartId, () => _ChartZoom());

  bool _hideComponentsFor(int chartId, {bool defaultValue = true}) => _hideComponents.putIfAbsent(chartId, () => defaultValue);

  @override
  Widget build(BuildContext context) {
    final allDataAsync = ref.watch(allSeriesDataProvider);
    final locale = ref.watch(appLocaleProvider).value ?? Platform.localeName;
    final langCode = ref.watch(portableLanguageProvider);
    final language = langCode.startsWith('it') ? 'it_IT' : 'en_US';
    final s = ref.watch(appStringsProvider);

    return Scaffold(
      appBar: AppBar(
        actions: globalAppBarActions(context, ref),
        bottom: TabBar(
          controller: _tabController,
          tabs: [
            Tab(text: s.dashTabHealth),
            Tab(text: s.dashTabHistory),
            Tab(text: s.dashTabCashFlow),
            Tab(text: s.dashTabAssetsOverview),
          ],
        ),
      ),
      body: TabBarView(
        controller: _tabController,
        children: [
          const _FinancialHealthTab(),
          _buildChartsTab(allDataAsync, locale, language, context, s),
          _buildCashFlowTab(allDataAsync, locale, language, s),
          const AllocationTab(),
        ],
      ),
    );
  }

  /// Render bucket of a dashboard chart: the Price Changes widget first (0),
  /// then the combined overlays (1), then every other chart (2) — regular and
  /// role-tagged (cash / saving / portfolio / liquid_investments). Only
  /// bucket-2 charts are reorderable.
  static int _bucket(DashboardChart c) {
    if (c.widgetType == 'price_changes') return 0;
    if (c.sourceChartIds != null) return 1;
    return 2;
  }

  Widget _buildChartsTab(
    AsyncValue<AllSeriesData?> allDataAsync,
    String locale,
    String language,
    BuildContext context,
    AppStrings s,
  ) {
    return allDataAsync.when(
      loading: () => const Center(child: CircularProgressIndicator()),
      error: (e, _) => Center(child: Text(s.error(e))),
      data: (allData) {
        if (allData == null) return scrollableEmptyState(Icons.show_chart, s.dashNoData);

        final debugCharts = ref.watch(debugChartsProvider);
        final rawCharts = ref.watch(dashboardChartsProvider);
        // dashboardChartsProvider returns the editor's working copy while the
        // chart editor is on and the saved charts (else the defaults)
        // otherwise — single source of truth.
        // Render order: Price Changes widget first, then combined-overlay
        // charts (Totals), then everything else (regular + role-tagged).
        // Within each bucket, preserve the user's sort_order.
        final charts = [...rawCharts]
          ..sort((a, b) {
            final ba = _bucket(a);
            final bb = _bucket(b);
            if (ba != bb) return ba.compareTo(bb);
            return a.sortOrder.compareTo(b.sortOrder);
          });

        // Build set of chart IDs that are sources of a combined chart.
        // A chart is collapsed (rendered in an ExpansionTile) when, and
        // only when, another chart references it as a source.
        final collapsedChartIds = <int>{};
        for (final chart in charts) {
          if (chart.widgetType == 'chart' && chart.sourceChartIds != null) {
            final resolved = _resolveSourceIds(chart, charts);
            collapsedChartIds.addAll(resolved);
          }
        }

        return Stack(
          children: [
            MobilePullToRefresh(
              child: ListView.builder(
                padding: const EdgeInsets.fromLTRB(16, 16, 40, 96),
                physics: const AlwaysScrollableScrollPhysics(),
                itemCount: charts.length,
                itemBuilder: (context, index) {
                  final chart = charts[index];

                  // Price changes widget
                  if (chart.widgetType == 'price_changes') {
                    // Derive Totals rows from every non-combined chart on the
                    // dashboard — role-tagged ones (cash / saving / portfolio /
                    // liquid_investments) included, so the summary stays in sync
                    // with the chart list.
                    final rowCharts = charts.where((c) => c.widgetType != 'price_changes' && c.sourceChartIds == null).toList();
                    final chartRows = rowCharts.map((c) {
                      final series = _filterSeries(allData, _parseSeriesJson(c.seriesJson));
                      return (title: c.title, series: series);
                    }).toList();
                    return Padding(
                      key: ValueKey(chart.id),
                      padding: const EdgeInsets.only(bottom: 24),
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          _AssetDailyChangesCard(locale: locale, baseCurrency: allData.baseCurrency),
                          const SizedBox(height: 16),
                          _SummaryTotalsTable(
                            allData: allData,
                            locale: locale,
                            chartRows: chartRows,
                            athController: _athController,
                          ),
                        ],
                      ),
                    );
                  }

                  // Chart widgets
                  final isCombined = chart.sourceChartIds != null;

                  List<ChartSeries> filteredSeries;
                  if (isCombined) {
                    filteredSeries = _buildCombinedSeries(charts, chart, allData);
                  } else {
                    final seriesConfigs = _parseSeriesJson(chart.seriesJson);
                    filteredSeries = _filterSeries(allData, seriesConfigs);
                  }

                  final hidden = _hiddenFor(chart.id);
                  final zoom = _zoomFor(chart.id);
                  final hideComp = isCombined ? false : _hideComponentsFor(chart.id);
                  // Charts are in-memory (negative ids), never DB rows. While the
                  // chart editor is on every chart gets the editor affordances;
                  // otherwise every chart is read-only.
                  final isUserChart = debugCharts;
                  // Only bucket-2 charts (regular + role-tagged) are reorderable.
                  // Price Changes and the combined Totals overlay stay fixed.
                  final isReorderable = isUserChart && _bucket(chart) == 2;
                  final bucket2 = charts.where((c) => _bucket(c) == 2).toList();
                  final pos = bucket2.indexWhere((c) => c.id == chart.id);
                  final canMoveUp = isReorderable && pos > 0;
                  final canMoveDown = isReorderable && pos >= 0 && pos < bucket2.length - 1;

                  // Per Material/HIG: actions belong to a single owner. When this
                  // chart lives inside an ExpansionTile (source of the combined
                  // overlay) the Tile header owns edit/delete/reorder, so the
                  // inner chart card renders without them to avoid duplication.
                  final isInsideExpansionTile = collapsedChartIds.contains(chart.id);

                  final chartCard = ChartCard(
                    chart: chart,
                    series: filteredSeries,
                    allData: allData,
                    hidden: hidden,
                    hideComponents: hideComp,
                    locale: locale,
                    language: language,
                    chartHeight: _heightFor(chart.id),
                    zoomMinX: zoom.minX,
                    zoomMaxX: zoom.maxX,
                    zoomMinY: zoom.minY,
                    zoomMaxY: zoom.maxY,
                    onEdit: (isUserChart && !isInsideExpansionTile)
                        ? () => isCombined ? _showCombineChartsDialog(context, charts, chart) : _showChartEditor(context, allData, chart)
                        : null,
                    onDelete: (isUserChart && !isInsideExpansionTile) ? () => _deleteChart(context, chart) : null,
                    onMoveUp: (canMoveUp && !isInsideExpansionTile) ? () => _moveChart(charts, chart, -1) : null,
                    onMoveDown: (canMoveDown && !isInsideExpansionTile) ? () => _moveChart(charts, chart, 1) : null,
                    onToggle: (key) => setState(() {
                      hidden.contains(key) ? hidden.remove(key) : hidden.add(key);
                    }),
                    onToggleGroup: (keys) => setState(() {
                      keys.every(hidden.contains) ? hidden.removeAll(keys) : hidden.addAll(keys);
                    }),
                    onToggleHideComponents: () => setState(() {
                      _hideComponents[chart.id] = !hideComp;
                    }),
                    onZoom: (minX, maxX, minY, maxY) => setState(() {
                      zoom.minX = minX;
                      zoom.maxX = maxX;
                      zoom.minY = minY;
                      zoom.maxY = maxY;
                    }),
                    onHeightChanged: (h) => setState(() {
                      _chartHeights[chart.id] = h.clamp(_minChartHeight, _maxChartHeight);
                    }),
                  );

                  // Source charts: collapsible (same as Cash Flow tab). The
                  // chart actions sit in the title row so the tile keeps its
                  // standard chevron, which rotates on expand.
                  if (collapsedChartIds.contains(chart.id)) {
                    return Padding(
                      key: ValueKey(chart.id),
                      padding: const EdgeInsets.only(bottom: 8),
                      child: ExpansionTile(
                        title: Row(
                          children: [
                            Expanded(
                              child: Text(chart.title, style: const TextStyle(fontWeight: FontWeight.w600)),
                            ),
                            if (isUserChart) ...[
                              if (canMoveUp)
                                IconButton(
                                  icon: const Icon(Icons.arrow_upward, size: 18),
                                  onPressed: () => _moveChart(charts, chart, -1),
                                  tooltip: s.moveUp,
                                ),
                              if (canMoveDown)
                                IconButton(
                                  icon: const Icon(Icons.arrow_downward, size: 18),
                                  onPressed: () => _moveChart(charts, chart, 1),
                                  tooltip: s.moveDown,
                                ),
                              IconButton(
                                icon: const Icon(Icons.edit_outlined, size: 18),
                                onPressed: () =>
                                    isCombined ? _showCombineChartsDialog(context, charts, chart) : _showChartEditor(context, allData, chart),
                                tooltip: s.edit,
                              ),
                              IconButton(
                                icon: const Icon(Icons.delete_outline, size: 18),
                                onPressed: () => _deleteChart(context, chart),
                                tooltip: s.delete,
                              ),
                            ],
                          ],
                        ),
                        children: [chartCard],
                      ),
                    );
                  }

                  return Padding(
                    key: ValueKey(chart.id),
                    padding: const EdgeInsets.only(bottom: 24),
                    child: chartCard,
                  );
                },
              ),
            ),
            if (debugCharts)
              Positioned(
                right: 16,
                bottom: 16,
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.center,
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    // Save keeps the charts as they are in the app config, over
                    // the default charts, with a dirty dot while there are edits
                    // a restart would lose.
                    Stack(
                      alignment: Alignment.topRight,
                      clipBehavior: Clip.none,
                      children: [
                        FloatingActionButton.small(
                          heroTag: 'dash_save',
                          tooltip: s.chartSaveTitle,
                          onPressed: () => _saveCharts(context, charts),
                          child: const Icon(Icons.save_outlined),
                        ),
                        if (ref.watch(unsavedChartsProvider))
                          const Positioned(right: -2, top: -2, child: _DirtyDot(key: Key('chartsUnsavedDot'))),
                      ],
                    ),
                    const SizedBox(height: 8),
                    // Dedicated Export FAB with a dirty dot when the in-memory
                    // editor state differs from the loaded JSON. Click to dump
                    // the current config; paste-and-rebuild instructions in
                    // the modal that follows.
                    Stack(
                      alignment: Alignment.topRight,
                      clipBehavior: Clip.none,
                      children: [
                        FloatingActionButton.small(
                          heroTag: 'dash_export',
                          tooltip: s.chartExportTitle,
                          onPressed: () => _exportConfig(context, charts),
                          child: const Icon(Icons.ios_share),
                        ),
                        if (ref.watch(chartsDirtyProvider)) const Positioned(right: -2, top: -2, child: _DirtyDot(key: Key('chartsDirtyDot'))),
                      ],
                    ),
                    const SizedBox(height: 8),
                    FloatingActionButton.small(
                      heroTag: 'dash_reset',
                      tooltip: s.chartResetDefaults,
                      onPressed: () => _resetToDefaults(context),
                      child: const Icon(Icons.restart_alt),
                    ),
                    const SizedBox(height: 8),
                    // Only allow one combined/overlay chart at a time: hide
                    // the merge FAB whenever one already exists.
                    if (!charts.any((c) => c.sourceChartIds != null)) ...[
                      FloatingActionButton.small(
                        heroTag: 'dash_combine',
                        tooltip: s.chartCombineNewTitle,
                        onPressed: () => _showCombineChartsDialog(context, charts, null),
                        child: const Icon(Icons.merge_type),
                      ),
                      const SizedBox(height: 8),
                    ],
                    MenuAnchor(
                      builder: (ctx, ctrl, _) => FloatingActionButton(
                        heroTag: 'dash_add',
                        tooltip: s.chartNewTitle,
                        onPressed: () => ctrl.isOpen ? ctrl.close() : ctrl.open(),
                        child: const Icon(Icons.add),
                      ),
                      menuChildren: [
                        MenuItemButton(
                          leadingIcon: const Icon(Icons.tune),
                          onPressed: () => _showChartEditor(context, allData, null),
                          child: Text(s.chartNewCustom),
                        ),
                        const Divider(height: 1),
                        for (final role in const ['cash', 'saving', 'portfolio', 'liquid_investments'])
                          MenuItemButton(
                            leadingIcon: const Icon(Icons.add_chart),
                            onPressed: charts.any((c) => c.widgetType == role)
                                ? null // already present — disabled
                                : () => _restoreRoleChart(role),
                            child: Text(s.chartRestoreRole(_roleLabel(role, s))),
                          ),
                      ],
                    ),
                  ],
                ),
              ),
          ],
        );
      },
    );
  }

  Future<void> _showChartEditor(
    BuildContext context,
    AllSeriesData allData,
    DashboardChart? existing,
  ) async {
    final result = await showDialog<_ChartEditorResult>(
      context: context,
      builder: (ctx) => _ChartEditorDialog(
        allData: allData,
        existing: existing,
      ),
    );
    if (result == null) return;

    final notifier = ref.read(editableChartsProvider.notifier);
    final seriesJson = jsonEncode(result.selectedSeries);

    if (existing != null) {
      notifier.update(
        existing.copyWith(
          title: result.title,
          seriesJson: seriesJson,
        ),
      );
    } else {
      notifier.add(
        DashboardChart(
          id: 0, // notifier assigns
          title: result.title,
          widgetType: 'chart',
          sortOrder: 0,
          seriesJson: seriesJson,
          createdAt: DateTime.now(),
        ),
      );
    }
  }

  Future<void> _showCombineChartsDialog(
    BuildContext context,
    List<DashboardChart> charts,
    DashboardChart? existing,
  ) async {
    // Any non-widget chart can feed Totals — both role-tagged (cash, saving,
    // portfolio, liquid_investments) and user-created custom charts.
    final candidates = charts.where((c) => c.widgetType != 'price_changes' && c.sourceChartIds == null).toList();
    final result = await showDialog<_CombineChartsResult>(
      context: context,
      builder: (ctx) => _CombineChartsDialog(
        charts: candidates,
        existing: existing,
      ),
    );
    if (result == null) return;

    final notifier = ref.read(editableChartsProvider.notifier);
    final sourceField = result.autoAll ? '*' : jsonEncode(result.selectedChartIds);

    if (existing != null) {
      notifier.update(
        existing.copyWith(
          title: result.title,
          sourceChartIds: sourceField,
        ),
      );
    } else {
      notifier.add(
        DashboardChart(
          id: 0,
          title: result.title,
          widgetType: 'chart',
          sortOrder: 0,
          seriesJson: '[]',
          sourceChartIds: sourceField,
          createdAt: DateTime.now(),
        ),
      );
    }
  }

  Future<void> _resetToDefaults(BuildContext context) async {
    final s = ref.read(appStringsProvider);
    final db = ref.read(databaseProvider);
    final notifier = ref.read(editableChartsProvider.notifier);
    final confirmed = await showConfirmDialog(
      context,
      title: s.chartResetConfirmTitle,
      content: s.chartResetConfirmBody,
      confirmLabel: s.chartResetDefaults,
      cancelLabel: s.cancel,
    );
    if (!confirmed || !context.mounted) return;
    // Back to the default charts: the edits and the saved configuration go.
    // The pristine list is the most-recently loaded JSON.
    if (await _persistCharts(context, () => resetSavedCharts(db))) notifier.reset();
  }

  /// Move a chart up (-1) or down (+1) within the reorderable bucket.
  /// Fixed items (Price Changes, combined overlay) keep their positions
  /// and sortOrder; only bucket-2 charts are affected.
  Future<void> _moveChart(
    List<DashboardChart> charts,
    DashboardChart chart,
    int direction,
  ) async {
    // Only within the bucket: never past its first or last chart.
    final bucket2 = charts.where((c) => _bucket(c) == 2).toList();
    final idx = bucket2.indexWhere((c) => c.id == chart.id);
    if (idx < 0) return;
    final target = idx + direction;
    if (target < 0 || target >= bucket2.length) return;
    ref.read(editableChartsProvider.notifier).move(chart.id, direction);
  }

  /// The charts as the exporter writes them, or null, after telling why, when
  /// they cannot be written. [forSavedConfig]: see [DefaultChartsExporter.export].
  Future<String?> _chartsJson(
    BuildContext context,
    List<DashboardChart> charts, {
    required bool forSavedConfig,
  }) async {
    final s = ref.read(appStringsProvider);
    final accounts = ref.read(accountsProvider).value ?? const <Account>[];
    final assets = ref.read(activeAssetsProvider).value ?? const <Asset>[];
    final events = ref.read(extraordinaryEventsProvider).value ?? const <ExtraordinaryEvent>[];
    try {
      return DefaultChartsExporter().export(
        charts: charts,
        activeAccounts: accounts,
        activeAssets: assets,
        activeEvents: events,
        forSavedConfig: forSavedConfig,
      );
    } on PartialCategoryExportException catch (e) {
      if (!context.mounted) return null;
      await showDialog<void>(
        context: context,
        builder: (ctx) => AlertDialog(
          title: Text(s.chartExportPartialTitle),
          content: Text(s.chartExportPartialBody('${e.chartTitle}: ${e.reason}')),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(ctx),
              child: Text(s.cancel),
            ),
          ],
        ),
      );
      return null;
    }
  }

  /// Runs [write], the database side of saving or resetting the charts, and
  /// says so when it fails; whether it went through.
  Future<bool> _persistCharts(BuildContext context, Future<void> Function() write) async {
    final s = ref.read(appStringsProvider);
    try {
      await write();
      return true;
    } catch (e, st) {
      _chartsLog.warning('Storing the charts failed', e, st);
      if (context.mounted) showInfoSnack(context, s.chartsSaveFailed);
      return false;
    }
  }

  /// Saves the charts as they are on screen in the app config: from now on
  /// they are the charts, over the default charts, until they are reset.
  Future<void> _saveCharts(BuildContext context, List<DashboardChart> charts) async {
    final s = ref.read(appStringsProvider);
    final db = ref.read(databaseProvider);
    final notifier = ref.read(editableChartsProvider.notifier);
    // Nothing to save before the charts have loaded: it would save none.
    if (ref.read(editableChartsProvider).pristine.isEmpty) return;
    final json = await _chartsJson(context, charts, forSavedConfig: true);
    if (json == null || !context.mounted) return;
    if (!await _persistCharts(context, () => saveCharts(db, json))) return;
    notifier.markSaved();
    if (context.mounted) showInfoSnack(context, s.chartsSaved);
  }

  /// Copies the charts on screen as the JSON of `assets/default_charts.json`
  /// and shows it, with the instructions to make it the new default charts.
  Future<void> _exportConfig(
    BuildContext context,
    List<DashboardChart> charts,
  ) async {
    final s = ref.read(appStringsProvider);
    final json = await _chartsJson(context, charts, forSavedConfig: false);
    if (json == null) return;
    await Clipboard.setData(ClipboardData(text: json));
    if (!context.mounted) return;
    await showDialog<void>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: Text(s.chartExportTitle),
        content: SizedBox(
          width: 560,
          child: SingleChildScrollView(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(s.chartExportInstructions, style: Theme.of(ctx).textTheme.bodyMedium),
                const SizedBox(height: 12),
                Container(
                  decoration: BoxDecoration(
                    color: Theme.of(ctx).colorScheme.surfaceContainerHighest,
                    borderRadius: BorderRadius.circular(6),
                  ),
                  padding: const EdgeInsets.all(8),
                  child: SelectableText(
                    json,
                    style: const TextStyle(fontFamily: 'monospace', fontSize: 11),
                  ),
                ),
              ],
            ),
          ),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(ctx),
            child: Text(s.done),
          ),
        ],
      ),
    );
  }

  /// Recreate a single role chart from the current seed defaults, without
  /// touching any other dashboard_charts row. Used by the "+" FAB menu so
  /// the user can restore an accidentally-deleted Cash / Saving / Portfolio
  /// / Liquid Investments chart with one click.
  Future<void> _restoreRoleChart(String role) async {
    // The notifier's `restoreRole` already grabs a fresh template from
    // the pristine list (which itself was the most recent JSON load).
    ref.read(editableChartsProvider.notifier).restoreRole(role);
  }

  String _roleLabel(String role, AppStrings s) => switch (role) {
    'cash' => s.dashCash,
    'saving' => s.dashSaving,
    'portfolio' => s.dashPortfolio,
    'liquid_investments' => s.dashLiquidInvestments,
    _ => role,
  };

  Future<void> _deleteChart(BuildContext context, DashboardChart chart) async {
    final s = ref.read(appStringsProvider);
    final confirmed = await showConfirmDialog(
      context,
      title: s.chartDeleteTitle,
      content: s.chartDeleteConfirm(chart.title),
      confirmLabel: s.delete,
      cancelLabel: s.cancel,
      confirmColor: Colors.red,
    );
    if (confirmed) {
      ref.read(editableChartsProvider.notifier).delete(chart.id);
    }
  }

  Widget _buildCashFlowTab(
    AsyncValue<AllSeriesData?> allDataAsync,
    String locale,
    String language,
    AppStrings s,
  ) {
    return allDataAsync.when(
      loading: () => const Center(child: CircularProgressIndicator()),
      error: (e, _) => Center(child: Text(s.error(e))),
      data: (allData) {
        if (allData == null) return scrollableEmptyState(Icons.bar_chart, s.noDataYet);
        return _CashFlowTab(allData: allData, locale: locale, language: language);
      },
    );
  }

  /// Resolve the source chart IDs for a combined chart.
  /// Literal "*" means "every non-widget, non-combined chart present" —
  /// this is how the seeded Totals chart stays in sync as the user adds
  /// or removes charts. Role-tagged charts (cash / saving / portfolio /
  /// liquid_investments) are included alongside user-created ones.
  /// The one reading of `sourceChartIds`: the overlay and the Edit Combined
  /// Chart dialog both go through it.
  static List<int> _resolveSourceIds(DashboardChart combined, List<DashboardChart> allCharts) {
    final src = combined.sourceChartIds;
    if (src == null) return const [];
    if (src == '*') {
      return allCharts
          .where((c) => c.id != combined.id && c.widgetType != 'price_changes' && c.sourceChartIds == null)
          .map((c) => c.id)
          .toList();
    }
    try {
      final decoded = jsonDecode(src);
      if (decoded is! List) return const [];
      // Two supported forms: list of int ids (legacy) or list of chart
      // titles (used by the JSON-driven loader, since in-memory ids are
      // not stable across rebuilds).
      if (decoded.every((e) => e is int)) {
        return decoded.cast<int>();
      }
      if (decoded.every((e) => e is String)) {
        final byTitle = {for (final c in allCharts) c.title: c.id};
        return [
          for (final t in decoded.cast<String>())
            if (byTitle.containsKey(t)) byTitle[t]!,
        ];
      }
      return const [];
    } catch (_) {
      return const [];
    }
  }

  /// Build series for a combined chart: each source chart's total becomes a line.
  List<ChartSeries> _buildCombinedSeries(List<DashboardChart> allCharts, DashboardChart combined, AllSeriesData allData) {
    final sourceIds = _resolveSourceIds(combined, allCharts);
    if (sourceIds.isEmpty) return [];

    final result = <ChartSeries>[];
    var colorIdx = 0;

    for (final srcId in sourceIds) {
      final srcChart = allCharts.where((c) => c.id == srcId).firstOrNull;
      if (srcChart == null) continue;

      final seriesConfigs = _parseSeriesJson(srcChart.seriesJson);
      final srcSeries = _filterSeries(allData, seriesConfigs);
      if (srcSeries.isEmpty) continue;

      // Compute total spots for this source chart using the smart logic
      final totalSpots = buildSmartTotalSpots(srcSeries);
      if (totalSpots.isEmpty) continue;

      result.add(
        ChartSeries(
          key: 'combined_src:$srcId',
          name: srcChart.title,
          color: _chartColors[colorIdx % _chartColors.length],
          spots: totalSpots,
        ),
      );
      colorIdx++;
    }

    return result;
  }

  static List<Map<String, dynamic>> _parseSeriesJson(String json) {
    try {
      return (jsonDecode(json) as List).cast<Map<String, dynamic>>();
    } catch (_) {
      return [];
    }
  }

  static List<ChartSeries> _filterSeries(AllSeriesData allData, List<Map<String, dynamic>> configs) {
    final result = <ChartSeries>[];
    for (final config in configs) {
      final type = config['type'] as String?;
      final id = config['id'] as int?;
      if (type == null || id == null) continue;
      // Optional polarity flip — only adjustments use this today, but the
      // implementation is type-agnostic: sign=-1 negates every y value.
      final sign = (config['sign'] as num?)?.toInt() ?? 1;

      // Legacy: the combined `adjustment:<id>` / `income_adj:<id>` keys used
      // before the value/events split now map to BOTH halves so older
      // charts keep rendering the full event contribution.
      final keys = (type == 'adjustment')
          ? const ['adjustment_value', 'adjustment_events']
          : (type == 'income_adj')
          ? const ['income_adj_value', 'income_adj_events']
          : [type];

      for (final prefix in keys) {
        final key = '$prefix:$id';
        final match = allData.allSeries.where((s) => s.key == key);
        if (match.isEmpty) continue;
        final src = match.first;
        result.add(
          sign == 1
              ? src
              : ChartSeries(
                  key: src.key,
                  name: src.name,
                  color: src.color,
                  spots: src.spots.map((p) => FlSpot(p.x, sign * p.y)).toList(),
                  isDashed: src.isDashed,
                  rightAxis: src.rightAxis,
                ),
        );
      }
    }
    return result;
  }

  /// The series of [series] whose key names one of the assets [ids].
  static List<ChartSeries> _seriesOfAssets(List<ChartSeries> series, Set<int> ids) =>
      series.where((ser) => ids.contains(parseSeriesKey(ser.key)?.id)).toList();

  /// Pick asset_market series whose asset's instrumentType is NOT in
  /// `illiquidTypes` (pension / realEstate / alternative / liability).
  /// Used both at seed time (default Liquid Investments chart) and in the
  /// role resolver fallback.
  static List<ChartSeries> _liquidAssetMarket(
    AllSeriesData allData,
    List<Asset> activeAssets,
  ) {
    const illiquid = {
      InstrumentType.pension,
      InstrumentType.realEstate,
      InstrumentType.alternative,
      InstrumentType.liability,
    };
    return _seriesOfAssets(allData.assetMarket, {
      for (final a in activeAssets)
        if (!illiquid.contains(a.instrumentType)) a.id,
    });
  }

  static List<ChartSeries> _savingsAssetInvested(
    AllSeriesData allData,
    List<Asset> activeAssets,
  ) => _seriesOfAssets(allData.assetInvested, {
    for (final a in activeAssets)
      if (a.includeInSavings) a.id,
  });

  static List<ChartSeries> _seriesForRole(
    String role,
    List<DashboardChart> charts,
    AllSeriesData allData,
    List<Asset> activeAssets,
  ) {
    final chart = charts.where((c) => c.widgetType == role).firstOrNull;
    if (chart != null) {
      final series = _filterSeries(allData, _parseSeriesJson(chart.seriesJson));
      if (series.isNotEmpty) return series;
    }
    return switch (role) {
      'cash' => allData.cashSeries,
      'saving' => [
        ...allData.accounts,
        ..._savingsAssetInvested(allData, activeAssets),
        ...allData.adjustments,
        ...allData.incomeAdjustments,
        ...allData.refundsOwed,
      ],
      'portfolio' => allData.assetMarket,
      'liquid_investments' => _liquidAssetMarket(allData, activeAssets),
      'total_assets' => [
        ...allData.accounts,
        ...allData.assetMarket,
        ...allData.adjustments,
      ],
      'net_asset_value' => [
        ...allData.accounts,
        ...allData.assetNet,
        ...allData.adjustments,
      ],
      _ => const <ChartSeries>[],
    };
  }

  /// Role resolver: latest cumulative total for the user's chart of this
  /// role, or the hard-coded fallback composition if the chart is missing
  /// or unresolvable. Keeps Cash Flow + Health working even when the user
  /// deletes a fundamental chart.
  static List<FlSpot> spotsForRole(
    String role,
    List<DashboardChart> charts,
    AllSeriesData allData,
    List<Asset> activeAssets,
  ) => buildSmartTotalSpots(_seriesForRole(role, charts, allData, activeAssets));

  static Set<int> assetIdsForRoleTotal(
    String role,
    List<DashboardChart> charts,
    AllSeriesData allData,
    List<Asset> activeAssets,
  ) {
    const assetTotalTypes = {'asset_invested', 'asset_market', 'asset_net'};
    final ids = <int>{};
    for (final series in smartTotalSeries(_seriesForRole(role, charts, allData, activeAssets))) {
      final key = parseSeriesKey(series.key);
      if (key != null && assetTotalTypes.contains(key.type)) ids.add(key.id);
    }
    return ids;
  }

  /// Scalar latest value for a role — Health KPIs want the current number.
  static double valueForRole(
    String role,
    List<DashboardChart> charts,
    AllSeriesData allData,
    List<Asset> activeAssets,
  ) {
    final spots = spotsForRole(role, charts, allData, activeAssets);
    return spots.isEmpty ? 0.0 : spots.last.y;
  }
}
