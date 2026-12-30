import 'dart:math';

import 'package:flutter_riverpod/legacy.dart';

import 'package:finance_copilot/models/dashboard_chart.dart';

/// In-memory state for the History-tab chart editor.
///
/// Holds three lists:
///   * `charts` — what's currently displayed and edited.
///   * `pristine` — the default charts, loaded from
///     `assets/default_charts.json`: the target of `reset()` and the baseline
///     of `isDirty` (what could be exported as the new defaults).
///   * `saved` — the charts in force when no editor is on: the configuration
///     saved from the editor, or the defaults when none is saved. The
///     baseline of `hasUnsavedChanges` (what a restart would lose).
///
/// Mutations replace state immutably so Riverpod sees the change.
class EditableChartsState {
  final List<DashboardChart> charts;
  final List<DashboardChart> pristine;
  final List<DashboardChart> saved;

  /// [saved] is the defaults ([pristine]) when left out: nothing saved.
  const EditableChartsState({required this.charts, required this.pristine, List<DashboardChart>? saved}) : saved = saved ?? pristine;

  EditableChartsState copyWith({
    List<DashboardChart>? charts,
    List<DashboardChart>? pristine,
    List<DashboardChart>? saved,
  }) => EditableChartsState(
    charts: charts ?? this.charts,
    pristine: pristine ?? this.pristine,
    saved: saved ?? this.saved,
  );

  /// True when the user's working set differs from the loaded JSON.
  /// Used to surface a dirty indicator on the Export FAB.
  bool get isDirty => !_sameCharts(charts, pristine);

  /// True when the working set differs from the [saved] charts: edits a
  /// restart would lose. Used to surface a dirty indicator on the Save FAB.
  bool get hasUnsavedChanges => !_sameCharts(charts, saved);

  static bool _sameCharts(List<DashboardChart> a, List<DashboardChart> b) {
    if (a.length != b.length) return false;
    for (var i = 0; i < a.length; i++) {
      if (a[i] != b[i]) return false;
    }
    return true;
  }
}

class EditableChartsNotifier extends StateNotifier<EditableChartsState> {
  EditableChartsNotifier(super.initial);

  /// Append a new chart at the end. Used when the editor creates a fresh
  /// custom or combined chart. Picks an id one less than the smallest
  /// existing — JSON-loaded charts use -1, -2, ... so user additions
  /// continue downward.
  void add(DashboardChart chart) {
    final existingIds = state.charts.map((c) => c.id).toList();
    final nextId = existingIds.isEmpty ? -1 : (existingIds.reduce(min) - 1);
    final placed = chart.copyWith(
      id: chart.id == 0 ? nextId : chart.id,
      sortOrder: state.charts.length,
    );
    state = state.copyWith(charts: [...state.charts, placed]);
  }

  /// Replace the chart with the same id. No-op when id is missing.
  void update(DashboardChart chart) {
    final list = [
      for (final c in state.charts) c.id == chart.id ? chart : c,
    ];
    state = state.copyWith(charts: list);
  }

  /// Remove by id.
  void delete(int id) {
    state = state.copyWith(
      charts: state.charts.where((c) => c.id != id).toList(),
    );
  }

  /// Move a chart up (-1) or down (+1) within the list. The caller
  /// constrains which charts are reorderable; this method just swaps
  /// adjacent positions in the bucket sublist.
  void move(int id, int direction) {
    final list = [...state.charts];
    final idx = list.indexWhere((c) => c.id == id);
    if (idx < 0) return;
    final target = idx + direction;
    if (target < 0 || target >= list.length) return;
    final tmp = list[idx];
    list[idx] = list[target];
    list[target] = tmp;
    // Re-sequence sortOrder so the rendered order matches the list order.
    for (var i = 0; i < list.length; i++) {
      list[i] = list[i].copyWith(sortOrder: i);
    }
    state = state.copyWith(charts: list);
  }

  /// Restore a single role chart (cash / saving / portfolio /
  /// liquid_investments) from the pristine baseline. Used by the FAB
  /// menu's "Restore Cash" etc. items when the user has deleted one.
  void restoreRole(String role) {
    if (state.charts.any((c) => c.widgetType == role)) return; // already present
    final template = state.pristine.where((c) => c.widgetType == role).firstOrNull;
    if (template == null) return;
    add(template.copyWith(id: 0)); // 0 → notifier picks a fresh id
  }

  /// Back to the default charts: the working set and the saved baseline both
  /// become a fresh copy of the pristine list. The caller forgets the saved
  /// configuration with it. Wipes any user edits in this session.
  void reset() {
    state = state.copyWith(charts: List.of(state.pristine), saved: List.of(state.pristine));
  }

  /// The working set is now the saved configuration: no unsaved changes.
  void markSaved() {
    state = state.copyWith(saved: List.of(state.charts));
  }

  /// Replace the entire list — used by the Combine flow when the user
  /// edits / creates a combined chart (the editor returns a full chart;
  /// we just splice it into state via update or add).
  void replaceAll(List<DashboardChart> charts) {
    state = state.copyWith(charts: charts);
  }
}
