import 'dart:convert';
import 'dart:io';

import 'package:file_picker/file_picker.dart';
import 'package:flutter/foundation.dart' show listEquals;
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import 'package:finance_copilot/database/database.dart';
import 'package:finance_copilot/database/tables.dart';
import 'package:finance_copilot/l10n/app_strings.dart';
import 'package:finance_copilot/services/classification/rule_transfer_service.dart';
import 'package:finance_copilot/services/classification/transaction_classifier_service.dart' show UnmatchedGroup;
import 'package:finance_copilot/services/providers/providers.dart';
import 'package:finance_copilot/ui/widgets/category_edit_dialog.dart';
import 'package:finance_copilot/ui/screens/classification/classification_wizard_screen.dart';
import 'package:finance_copilot/ui/screens/classification/reapply_rules_dialog.dart';
import 'package:finance_copilot/ui/screens/classification/rule_edit_dialog.dart';
import 'package:finance_copilot/ui/screens/classification/rule_list_order.dart';
import 'package:finance_copilot/ui/widgets/category_ui.dart';
import 'package:finance_copilot/ui/widgets/empty_state.dart';
import 'package:finance_copilot/ui/widgets/global_app_bar_actions.dart';
import 'package:finance_copilot/ui/widgets/mobile_pull_to_refresh.dart';
import 'package:finance_copilot/ui/widgets/search_field.dart';
import 'package:finance_copilot/ui/widgets/swipe_to_delete.dart';
import 'package:finance_copilot/utils/dialogs.dart';
import 'package:finance_copilot/utils/formatters.dart' as fmt;
import 'package:finance_copilot/utils/logger.dart';

final _log = getLogger('CategoriesRulesScreen');

/// Settings → Categories & rules. Two tabs: the category list and the rule
/// list, plus the two classifier actions and the rules export / import.
class CategoriesRulesScreen extends ConsumerStatefulWidget {
  const CategoriesRulesScreen({super.key});

  @override
  ConsumerState<CategoriesRulesScreen> createState() => _CategoriesRulesScreenState();
}

class _CategoriesRulesScreenState extends ConsumerState<CategoriesRulesScreen> with SingleTickerProviderStateMixin {
  late final TabController _tabs = TabController(length: 2, vsync: this);
  bool _showArchived = false;
  bool _busy = false;

  // Kept here, not in the tab, so that they outlive a switch of tab.
  final _ruleSearch = TextEditingController();
  RuleSort _ruleSort = RuleSort.application;

  @override
  void initState() {
    super.initState();
    // The "+" app-bar action depends on the active tab.
    _tabs.addListener(() {
      if (mounted) setState(() {});
    });
  }

  @override
  void dispose() {
    _tabs.dispose();
    _ruleSearch.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final s = ref.watch(appStringsProvider);
    return Scaffold(
      appBar: AppBar(
        title: Text(s.categoriesAndRules),
        bottom: TabBar(
          controller: _tabs,
          tabs: [
            Tab(key: const Key('tabRules'), text: s.rules),
            Tab(key: const Key('tabCategories'), text: s.categories),
          ],
        ),
        actions: globalAppBarActions(
          context,
          ref,
          local: [
            AppBarAction(
              icon: Icons.add,
              tooltip: _tabs.index == 0 ? s.newRule : s.newCategory,
              onPressed: () async {
                if (_tabs.index == 0) {
                  if (await showRuleEditDialog(context)) _markDirty();
                } else {
                  await showCategoryEditDialog(context);
                }
              },
            ),
            AppBarAction(
              icon: Icons.rule_folder_outlined,
              tooltip: s.rulesTransfer,
              // Disabled while the classifier or an import runs.
              submenu: _busy
                  ? const []
                  : [
                      AppBarSubAction(label: s.exportRules, onSelected: _exportRules),
                      AppBarSubAction(label: s.importRules, onSelected: _importRules),
                    ],
            ),
          ],
        ),
      ),
      body: TabBarView(
        controller: _tabs,
        children: [
          _RulesTab(
            busy: _busy,
            onRun: _run,
            search: _ruleSearch,
            sort: _ruleSort,
            onSort: (v) => setState(() => _ruleSort = v),
          ),
          _CategoriesTab(showArchived: _showArchived, onToggleArchived: (v) => setState(() => _showArchived = v)),
        ],
      ),
    );
  }

  void _markDirty() => ref.read(rulesDirtyProvider.notifier).state = true;

  Future<void> _run({required bool overwrite}) async {
    final s = ref.read(appStringsProvider);
    final classifier = ref.read(transactionClassifierServiceProvider);
    var clear = const <int>{};
    if (overwrite) {
      // What no rule gives a category is listed first: the user keeps it, or
      // it goes with the rest of the re-application.
      setState(() => _busy = true);
      final List<UnmatchedGroup> unmatched;
      try {
        unmatched = await classifier.categorizedWithoutRule();
      } finally {
        if (mounted) setState(() => _busy = false);
      }
      if (!mounted) return;
      final answer = await showReapplyRulesDialog(context, ref, unmatched);
      if (answer == null || !mounted) return;
      clear = answer;
    }
    // Read before the (long) run: the screen may be closed by the time it
    // ends, its ref unusable, and the applied rules are no longer "changed".
    final dirty = ref.read(rulesDirtyProvider.notifier);
    setState(() => _busy = true);
    try {
      final r = overwrite ? await classifier.reapplyAll(clearUnmatched: clear) : await classifier.classifyAll();
      dirty.state = false;
      if (mounted) {
        showInfoSnack(
          context,
          r.cleared > 0
              ? s.reclassifyResultSnack(r.viaRules, r.cleared, r.uncategorizedAfter)
              : s.classifyResultSnack(r.changed, r.uncategorizedAfter),
        );
      }
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  /// Saves the categories and rules to a JSON file the user picks, to import
  /// them on another database.
  Future<void> _exportRules() async {
    final s = ref.read(appStringsProvider);
    final service = ref.read(ruleTransferServiceProvider);
    try {
      final export = await service.exportJson();
      final saved = await FilePicker.saveFile(
        dialogTitle: s.exportRulesPickerTitle,
        fileName: RuleTransferService.fileNameFor(DateTime.now()),
        bytes: utf8.encode(export.json),
        mimeType: 'application/json',
      );
      if (saved == null || !mounted) return;
      showInfoSnack(context, s.rulesExported(export.rules, export.categories));
    } catch (e, st) {
      _log.warning('rules export failed', e, st);
      if (mounted) showInfoSnack(context, s.rulesExportFailed);
    }
  }

  /// Replaces the rules with those of a rules file the user picks, once they
  /// confirm what it holds and what it replaces. Like any rule change, it is
  /// applied to the transactions by the next classifier run.
  Future<void> _importRules() async {
    final s = ref.read(appStringsProvider);
    final RuleFile file;
    try {
      final picked = await FilePicker.pickFile(dialogTitle: s.importRulesPickerTitle, type: FileType.custom, allowedExtensions: ['json']);
      if (picked == null) return;
      file = RuleTransferService.parse(await picked.readAsBytes());
    } on RuleFileException catch (e) {
      _log.warning('rules import refused: $e');
      if (mounted) showInfoSnack(context, s.ruleFileProblem(e.problem));
      return;
    } catch (e, st) {
      _log.warning('rules import failed', e, st);
      if (mounted) showInfoSnack(context, s.rulesImportFailed);
      return;
    }
    final current = (await ref.read(ruleServiceProvider).getAll()).length;
    if (!mounted) return;
    final ok = await showConfirmDialog(
      context,
      title: s.importRulesConfirmTitle,
      content: s.importRulesConfirmBody(file.rules.length, file.categories.length, current),
      confirmLabel: current > 0 ? s.importRulesReplace : s.importRulesConfirm,
      cancelLabel: s.cancel,
      confirmColor: current > 0 ? Theme.of(context).colorScheme.error : null,
    );
    if (!ok || !mounted) return;
    // Read before the import: the screen may be closed by the time it ends.
    final dirty = ref.read(rulesDirtyProvider.notifier);
    final service = ref.read(ruleTransferServiceProvider);
    setState(() => _busy = true);
    try {
      final r = await service.importFile(file);
      if (r.rulesImported > 0 || r.rulesReplaced > 0) dirty.state = true;
      if (mounted) {
        showInfoSnack(context, s.rulesImported(r.rulesImported, r.categoriesAdded, skipped: r.rulesSkipped, missingAccounts: r.missingAccounts));
      }
    } catch (e, st) {
      _log.warning('rules import failed', e, st);
      if (mounted) showInfoSnack(context, s.rulesImportFailed);
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }
}

/// The order a drag just dropped a list in, shown until the database streams
/// the list back in that order: without it the list snapped back to the old
/// order until the save came back. Shared by the rule and category tabs.
mixin _PendingOrder<W extends ConsumerStatefulWidget> on ConsumerState<W> {
  List<int>? _pendingIds;

  /// [live] in the pending order while the database has not caught up. The
  /// pending order is dropped once [live] agrees with it, or no longer holds
  /// the same rows (the live list then wins).
  List<T> inPendingOrder<T>(List<T> live, int Function(T) idOf) {
    final ids = _pendingIds;
    if (ids == null) return live;
    final liveIds = [for (final x in live) idOf(x)];
    if (listEquals(liveIds, ids) || liveIds.length != ids.length || !liveIds.toSet().containsAll(ids)) {
      _pendingIds = null;
      return live;
    }
    final rank = {for (var i = 0; i < ids.length; i++) ids[i]: i};
    return [...live]..sort((a, b) => rank[idOf(a)]!.compareTo(rank[idOf(b)]!));
  }

  /// Shows [ids] at once, then saves them with [write]; a failed save shows
  /// the live order again.
  Future<void> saveOrder(List<int> ids, Future<void> Function() write) async {
    setState(() => _pendingIds = ids);
    try {
      await write();
    } catch (_) {
      if (mounted) setState(() => _pendingIds = null);
      rethrow;
    }
  }
}

// ── Rules ──

class _RulesTab extends ConsumerStatefulWidget {
  final bool busy;
  final Future<void> Function({required bool overwrite}) onRun;
  final TextEditingController search;
  final RuleSort sort;
  final ValueChanged<RuleSort> onSort;
  const _RulesTab({required this.busy, required this.onRun, required this.search, required this.sort, required this.onSort});

  @override
  ConsumerState<_RulesTab> createState() => _RulesTabState();
}

class _RulesTabState extends ConsumerState<_RulesTab> with _PendingOrder {
  @override
  Widget build(BuildContext context) {
    final s = ref.watch(appStringsProvider);
    final theme = Theme.of(context);
    final busy = widget.busy;
    final onRun = widget.onRun;
    final rules = inPendingOrder(ref.watch(categorizationRulesProvider).value ?? const <AutoCategorizationRule>[], (r) => r.id);
    final byId = ref.watch(categoriesByIdProvider);
    final accounts = {for (final a in ref.watch(accountsProvider).value ?? const <Account>[]) a.id: a.name};
    final dirty = ref.watch(rulesDirtyProvider);
    final progress = ref.watch(classificationProgressProvider(null)).value;

    final header = Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        if (dirty)
          Card(
            key: const Key('rulesDirtyBanner'),
            color: theme.colorScheme.tertiaryContainer,
            child: ListTile(
              leading: const Icon(Icons.info_outline),
              title: Text(s.rulesChangedBanner),
            ),
          ),
        Wrap(
          spacing: 8,
          runSpacing: 8,
          crossAxisAlignment: WrapCrossAlignment.center,
          children: [
            if (progress != null && progress.uncategorized > 0)
              FilledButton.icon(
                key: const Key('openWizard'),
                onPressed: () => Navigator.push(context, MaterialPageRoute(builder: (_) => const ClassificationWizardScreen())),
                icon: const Icon(Icons.auto_fix_high),
                label: Text(s.reviewUncategorizedCount(progress.uncategorized)),
              ),
            FilledButton.tonalIcon(
              key: const Key('classifyUncategorized'),
              onPressed: busy ? null : () => onRun(overwrite: false),
              icon: const Icon(Icons.play_arrow),
              label: Text(s.classifyUncategorized),
            ),
            OutlinedButton.icon(
              key: const Key('reclassifyEverything'),
              onPressed: busy ? null : () => onRun(overwrite: true),
              icon: const Icon(Icons.replay),
              label: Text(s.reclassifyEverything),
            ),
            if (busy) const SizedBox(width: 20, height: 20, child: CircularProgressIndicator(strokeWidth: 2)),
          ],
        ),
        if (progress != null)
          Padding(
            padding: const EdgeInsets.symmetric(vertical: 8),
            child: Text(
              s.wizardProgress(progress.categorized, progress.total, (progress.fraction * 100).round()),
              style: theme.textTheme.bodySmall,
            ),
          ),
        const Divider(),
        if (rules.isNotEmpty)
          Padding(
            padding: const EdgeInsets.only(bottom: 8),
            child: Row(
              children: [
                Expanded(
                  child: SearchField(
                    key: const Key('rulesSearch'),
                    controller: widget.search,
                    hintText: s.searchRulesHint,
                    onChanged: (_) => setState(() {}),
                  ),
                ),
                const SizedBox(width: 4),
                _RuleSortMenu(sort: widget.sort, onChanged: widget.onSort, s: s),
              ],
            ),
          ),
      ],
    );

    if (rules.isEmpty) {
      return MobilePullToRefresh(
        child: ListView(
          physics: const AlwaysScrollableScrollPhysics(),
          padding: const EdgeInsets.all(12),
          children: [
            header,
            Padding(
              padding: const EdgeInsets.symmetric(vertical: 24),
              child: EmptyState(icon: Icons.rule, message: s.noRulesYet),
            ),
          ],
        ),
      );
    }

    String? accountOf(AutoCategorizationRule r) => r.accountId == null ? null : (accounts[r.accountId] ?? '#${r.accountId}');
    final coverage = ref.watch(ruleCoverageProvider).value;
    final shown = shownRules(
      rules,
      query: widget.search.text,
      sort: widget.sort,
      coverage: coverage ?? const {},
      labels: (r) {
        final c = byId[r.categoryId];
        return (pattern: _patternLabel(r, s), category: c == null ? '' : categoryLabel(c, s), account: accountOf(r));
      },
    );
    final position = {for (var i = 0; i < rules.length; i++) rules[i].id: i + 1};
    // Only the order of application can be dragged: in any other the place
    // a rule is dropped at means nothing.
    final draggable = widget.sort == RuleSort.application;

    // One scrollable for the header and the rules: built as they scroll into
    // view, and a dragged rule scrolls the list along.
    return MobilePullToRefresh(
      child: ReorderableListView.builder(
        physics: const AlwaysScrollableScrollPhysics(),
        padding: const EdgeInsets.all(12),
        buildDefaultDragHandles: false,
        header: header,
        footer: shown.isEmpty
            ? Padding(
                padding: const EdgeInsets.symmetric(vertical: 24),
                child: EmptyState(icon: Icons.search_off, message: s.noResultsFound),
              )
            : null,
        itemCount: shown.length,
        // onReorderItem already delivers the post-removal target index.
        onReorderItem: (from, to) async {
          final ids = moveWithin([for (final r in rules) r.id], [for (final r in shown) r.id], from, to);
          final svc = ref.read(ruleServiceProvider);
          final dirty = ref.read(rulesDirtyProvider.notifier);
          await saveOrder(ids, () => svc.reorder(ids));
          dirty.state = true;
        },
        itemBuilder: (ctx, i) {
          final r = shown[i];
          return _RuleTile(
            key: ValueKey('rule_${r.id}'),
            index: i,
            draggable: draggable,
            position: position[r.id]!,
            coverage: !r.isActive || coverage == null ? null : coverage[r.id] ?? 0,
            rule: r,
            category: byId[r.categoryId],
            accountName: accountOf(r),
            s: s,
          );
        },
      ),
    );
  }
}

/// A rule's pattern as the list shows it: an entry type by its name.
String _patternLabel(AutoCategorizationRule rule, AppStrings s) => rule.matchType == RuleMatchType.entryKind
    ? s.entryKindName(BankEntryKind.values.firstWhere((k) => k.name == rule.pattern, orElse: () => BankEntryKind.unknown))
    : rule.pattern;

/// The order of the rules list (see [RuleSort]).
class _RuleSortMenu extends StatelessWidget {
  final RuleSort sort;
  final ValueChanged<RuleSort> onChanged;
  final AppStrings s;
  const _RuleSortMenu({required this.sort, required this.onChanged, required this.s});

  String _name(RuleSort v) => switch (v) {
    RuleSort.application => s.ruleSortApplication,
    RuleSort.pattern => s.ruleSortPattern,
    RuleSort.category => s.ruleSortCategory,
    RuleSort.coverage => s.ruleSortCoverage,
  };

  @override
  Widget build(BuildContext context) => PopupMenuButton<RuleSort>(
    key: const Key('rulesSort'),
    tooltip: s.rulesSortedBy(_name(sort)),
    icon: const Icon(Icons.sort),
    onSelected: onChanged,
    itemBuilder: (_) => [
      for (final v in RuleSort.values)
        CheckedPopupMenuItem<RuleSort>(
          key: Key('rulesSort:${v.name}'),
          value: v,
          checked: v == sort,
          child: Text(_name(v)),
        ),
    ],
  );
}

class _RuleTile extends ConsumerWidget {
  /// Where the tile sits in the list shown (what a drag reports).
  final int index;

  /// Dragging moves the rule in the order of application.
  final bool draggable;

  /// 1-based place in the order of application, shown when not [draggable].
  final int position;

  /// Transactions the rule would classify now; null for a rule turned off
  /// (it classifies none) or while they are counted.
  final int? coverage;
  final AutoCategorizationRule rule;
  final Category? category;
  final String? accountName;
  final AppStrings s;
  const _RuleTile({
    super.key,
    required this.index,
    required this.draggable,
    required this.position,
    required this.coverage,
    required this.rule,
    required this.category,
    required this.accountName,
    required this.s,
  });

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final theme = Theme.of(context);
    final amtFmt = fmt.amountFormat(ref.watch(appLocaleProvider).value ?? Platform.localeName);
    final scope = <String>[
      ?accountName,
      if (rule.direction != RuleDirection.any) s.ruleDirectionName(rule.direction),
      if (rule.amountMin != null) '≥ ${amtFmt.format(rule.amountMin)}',
      if (rule.amountMax != null) '≤ ${amtFmt.format(rule.amountMax)}',
    ];
    final covered = coverage;

    return SwipeToDelete.custom(
      key: ValueKey('dismiss_rule_${rule.id}'),
      confirmAndDelete: () => confirmAndDeleteRule(context, ref, rule),
      child: ListTile(
        leading: draggable
            ? ReorderableDragStartListener(index: index, child: const Icon(Icons.drag_handle))
            : Tooltip(
                message: s.rulePositionTooltip,
                child: SizedBox(
                  width: 36,
                  child: Text(
                    '$position',
                    key: ValueKey('rulePosition_${rule.id}'),
                    textAlign: TextAlign.center,
                    maxLines: 1,
                    style: theme.textTheme.labelMedium,
                  ),
                ),
              ),
        title: Text.rich(
          TextSpan(
            children: [
              TextSpan(text: '${s.ruleMatchTypeName(rule.matchType)}: ', style: theme.textTheme.bodySmall),
              TextSpan(
                text: _patternLabel(rule, s),
                style: const TextStyle(fontWeight: FontWeight.w600),
              ),
            ],
          ),
          maxLines: 1,
          overflow: TextOverflow.ellipsis,
        ),
        subtitle: Row(
          children: [
            Flexible(child: CategoryChip(category: category)),
            if (scope.isNotEmpty) ...[
              const SizedBox(width: 8),
              Flexible(
                child: Text(scope.join(' · '), style: theme.textTheme.bodySmall, overflow: TextOverflow.ellipsis),
              ),
            ],
            if (covered != null) ...[
              const SizedBox(width: 8),
              Tooltip(
                message: s.ruleCoverageTooltip,
                child: Text(
                  s.transactionCount(covered),
                  key: ValueKey('ruleCoverage_${rule.id}'),
                  // A rule that classifies nothing is worth a look: it matches
                  // nothing, or rules before it take all its transactions.
                  style: theme.textTheme.bodySmall?.copyWith(color: covered == 0 ? theme.colorScheme.error : null),
                ),
              ),
            ],
          ],
        ),
        trailing: Switch(
          value: rule.isActive,
          onChanged: (v) async {
            await ref.read(ruleServiceProvider).setActive(rule.id, v);
            ref.read(rulesDirtyProvider.notifier).state = true;
          },
        ),
        onTap: () async {
          if (await showRuleEditDialog(context, rule: rule)) ref.read(rulesDirtyProvider.notifier).state = true;
        },
      ),
    );
  }
}

// ── Categories ──

class _CategoriesTab extends ConsumerStatefulWidget {
  final bool showArchived;
  final ValueChanged<bool> onToggleArchived;
  const _CategoriesTab({required this.showArchived, required this.onToggleArchived});

  @override
  ConsumerState<_CategoriesTab> createState() => _CategoriesTabState();
}

class _CategoriesTabState extends ConsumerState<_CategoriesTab> with _PendingOrder {
  @override
  Widget build(BuildContext context) {
    final s = ref.watch(appStringsProvider);
    final theme = Theme.of(context);
    final showArchived = widget.showArchived;
    final onToggleArchived = widget.onToggleArchived;
    final all = ref.watch(allCategoriesProvider).value ?? const <Category>[];
    final cats = inPendingOrder(showArchived ? all : all.where((c) => !c.isArchived).toList(), (c) => c.id);

    return MobilePullToRefresh(
      child: ListView(
        physics: const AlwaysScrollableScrollPhysics(),
        padding: const EdgeInsets.all(12),
        children: [
          Row(
            children: [
              Expanded(
                child: SwitchListTile(
                  dense: true,
                  contentPadding: EdgeInsets.zero,
                  title: Text(s.showArchived),
                  value: showArchived,
                  onChanged: onToggleArchived,
                ),
              ),
              TextButton.icon(
                key: const Key('restoreDefaults'),
                onPressed: () async {
                  final n = await ref.read(categoryServiceProvider).restoreDefaults();
                  if (context.mounted) showInfoSnack(context, s.restoredCategories(n));
                },
                icon: const Icon(Icons.restore, size: 18),
                label: Text(s.restoreDefaultCategories),
              ),
            ],
          ),
          const Divider(),
          if (cats.isEmpty)
            Padding(
              padding: const EdgeInsets.symmetric(vertical: 24),
              child: EmptyState(icon: Icons.label_outline, message: s.noCategoriesYet),
            )
          else
            ReorderableListView.builder(
              shrinkWrap: true,
              physics: const NeverScrollableScrollPhysics(),
              buildDefaultDragHandles: false,
              itemCount: cats.length,
              onReorderItem: (from, to) async {
                final ids = cats.map((c) => c.id).toList();
                final moved = ids.removeAt(from);
                ids.insert(to, moved);
                // Keep hidden archived rows after the visible ones.
                final hidden = all.where((c) => !ids.contains(c.id)).map((c) => c.id);
                final svc = ref.read(categoryServiceProvider);
                await saveOrder(ids, () => svc.reorder([...ids, ...hidden]));
              },
              itemBuilder: (ctx, i) {
                final c = cats[i];
                final color = categoryPaint(c, theme.colorScheme);
                return SwipeToDelete.custom(
                  key: ValueKey('dismiss_cat_${c.id}'),
                  confirmAndDelete: () => confirmAndDeleteCategory(context, ref, c),
                  child: ListTile(
                    key: ValueKey('cat_${c.id}'),
                    leading: ReorderableDragStartListener(index: i, child: const Icon(Icons.drag_handle)),
                    title: Row(
                      children: [
                        Icon(categoryIcon(c), color: color, size: 20),
                        const SizedBox(width: 8),
                        Flexible(
                          child: Text(
                            categoryLabel(c, s),
                            style: c.isArchived ? TextStyle(color: theme.disabledColor, decoration: TextDecoration.lineThrough) : null,
                            overflow: TextOverflow.ellipsis,
                          ),
                        ),
                        if (c.isEssential) ...[const SizedBox(width: 6), Icon(Icons.star, size: 14, color: theme.colorScheme.tertiary)],
                      ],
                    ),
                    subtitle: Text(
                      [s.categoryTypeName(c.type), if (c.isArchived) s.archived].join(' · '),
                      style: theme.textTheme.bodySmall,
                    ),
                    trailing: const Icon(Icons.chevron_right),
                    onTap: () => showCategoryEditDialog(context, category: c),
                  ),
                );
              },
            ),
        ],
      ),
    );
  }
}
