import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import 'package:finance_copilot/database/database.dart';
import 'package:finance_copilot/database/tables.dart';
import 'package:finance_copilot/services/classification/rule_service.dart';
import 'package:finance_copilot/services/classification/transaction_classifier_service.dart';
import 'package:finance_copilot/services/market/exchange_rate_service.dart' show CachedRateResolver;
import 'package:finance_copilot/services/providers/providers.dart';
import 'package:finance_copilot/ui/widgets/category_edit_dialog.dart';
import 'package:finance_copilot/ui/widgets/category_ui.dart';
import 'package:finance_copilot/ui/widgets/privacy_text.dart';
import 'package:finance_copilot/ui/widgets/wizard_nav_bar.dart';
import 'package:finance_copilot/utils/dialogs.dart';
import 'package:finance_copilot/utils/formatters.dart' as fmt;
import 'package:finance_copilot/utils/logger.dart';

final _log = getLogger('TransactionClassifyCard');

enum _RuleScope { merchant, contains, entryKind, onlyThis }

/// One applied classification, kept for exact undo.
class ClassifyStep {
  /// The rule this step created: undo deletes it.
  final int? ruleId;
  final Set<int> changedIds;

  /// An existing rule this step gave another category: undo gives it back
  /// [ruleCategoryBefore].
  final ({int ruleId, int categoryId})? ruleCategoryBefore;

  /// The evaluation order before this step moved an existing rule ahead.
  final List<int>? ruleOrderBefore;

  const ClassifyStep({required this.ruleId, required this.changedIds, this.ruleCategoryBefore, this.ruleOrderBefore});
}

/// The classification card: one transaction of a merchant [group] (the
/// first of [samples]), category choice, rule scope, Skip / Apply. The single
/// implementation used by the classification wizard and by the transaction
/// editor, every other place that classifies a transaction. Without [onSkip]
/// (the editor), a categorized transaction offers Remove category instead.
///
/// Give it a key per group: its inputs reset when a new state is created.
class TransactionClassifyCard extends ConsumerStatefulWidget {
  final MerchantGroup group;

  /// The rows the group stands for, the one shown first.
  final List<Transaction> samples;

  /// Scope of the surrounding screen (enables "this account only").
  final int? accountId;
  final VoidCallback? onSkip;
  final ValueChanged<ClassifyStep>? onApplied;
  final ValueChanged<bool>? onBusyChanged;

  const TransactionClassifyCard({
    super.key,
    required this.group,
    required this.samples,
    this.accountId,
    this.onSkip,
    this.onApplied,
    this.onBusyChanged,
  });

  @override
  ConsumerState<TransactionClassifyCard> createState() => _TransactionClassifyCardState();
}

class _TransactionClassifyCardState extends ConsumerState<TransactionClassifyCard> {
  final _containsCtrl = TextEditingController();

  int? _categoryId;
  late _RuleScope _scope;
  bool _thisAccountOnly = false;
  bool _busy = false;
  RuleMatchCount? _containsPreview;

  @override
  void initState() {
    super.initState();
    _scope = _defaultScope(widget.group);
    _containsCtrl.text = widget.group.counterparty ?? '';
    // A categorized row (in its editor) starts on the category it has.
    _categoryId = widget.samples.firstOrNull?.categoryId;
  }

  @override
  void didUpdateWidget(TransactionClassifyCard oldWidget) {
    super.didUpdateWidget(oldWidget);
    // A recomputed group can lose its entry kind: the "this entry type" scope
    // is then gone, so the card falls back to its default scope.
    if (_scope == _RuleScope.entryKind && !_hasEntryKind(widget.group)) _scope = _defaultScope(widget.group);
  }

  static _RuleScope _defaultScope(MerchantGroup g) => g.merchantKey.isEmpty ? _RuleScope.onlyThis : _RuleScope.merchant;

  static bool _hasEntryKind(MerchantGroup g) => g.entryKind != null && g.entryKind != BankEntryKind.unknown;

  @override
  void dispose() {
    _containsCtrl.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final s = ref.watch(appStringsProvider);
    final g = widget.group;
    final theme = Theme.of(context);
    final locale = ref.watch(appLocaleProvider).value ?? Platform.localeName;
    final samples = widget.samples;
    final tx = samples.firstOrNull;
    // In the editor (no Skip), a categorized row can lose its category.
    final removable = widget.onSkip == null && tx?.categoryId != null;
    // Every category used at least once (by a rule or on a row), most
    // recently used first — the user's own working set, never truncated.
    final recent = ref.watch(usedCategoryIdsProvider).value ?? const <int>[];
    final byId = ref.watch(categoriesByIdProvider);
    final baseCurrency = ref.watch(baseCurrencyProvider).value;
    final dateFmt = fmt.fullDateFormat(locale);
    final amtFmt = fmt.amountFormat(locale);

    return Card(
      key: ValueKey('wizardGroup_${g.merchantKey}'),
      child: Padding(
        padding: const EdgeInsets.all(16),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            // ── The transaction ──
            TransactionHeader(
              tx: tx,
              counterparty: g.counterparty,
              merchantKey: g.merchantKey,
              entryKind: g.entryKind,
              accountIds: g.accountIds,
            ),
            const SizedBox(height: 8),
            Text(
              g.count > 1 ? s.wizardSimilarCount(g.count - 1) : s.wizardNoSimilar,
              key: const Key('wizardSimilar'),
              style: theme.textTheme.bodyMedium?.copyWith(color: theme.colorScheme.primary, fontWeight: FontWeight.w600),
            ),
            const SizedBox(height: 4),
            // How much money this decision explains: the group's total per
            // currency (position size → masked in privacy mode; the count of
            // transactions stays readable).
            Wrap(
              spacing: 6,
              crossAxisAlignment: WrapCrossAlignment.center,
              children: [
                PrivacySentence(
                  s.wizardGroupTotal(g.count, privacySlot(0)),
                  figures: [g.totalByCurrency.entries.map((e) => '${amtFmt.format(e.value)} ${e.key}').join(' + ')],
                  key: const Key('wizardGroupTotal'),
                  style: theme.textTheme.bodyMedium?.copyWith(fontWeight: FontWeight.w600),
                ),
                if (g.totalByCurrency.length > 1 && baseCurrency != null && g.baseTotal > 0)
                  PrivacyText('≈ ${amtFmt.format(g.baseTotal)} $baseCurrency', style: theme.textTheme.bodySmall),
                if (g.fxMissing > 0)
                  Text(s.wizardGroupFxMissing(g.fxMissing), style: theme.textTheme.bodySmall?.copyWith(color: theme.colorScheme.error)),
              ],
            ),
            if (samples.length > 1) ...[
              const SizedBox(height: 4),
              ExpansionTile(
                tilePadding: EdgeInsets.zero,
                title: Text(s.wizardSamples, style: const TextStyle(fontWeight: FontWeight.w600)),
                children: [
                  for (final t in samples.skip(1))
                    ListTile(
                      dense: true,
                      contentPadding: EdgeInsets.zero,
                      title: Text(t.description, maxLines: 1, overflow: TextOverflow.ellipsis, style: const TextStyle(fontSize: 12)),
                      subtitle: Text(dateFmt.format(t.valueDate), style: const TextStyle(fontSize: 11)),
                      trailing: PrivacyText('${amtFmt.format(t.amount)} ${t.currency}', style: const TextStyle(fontSize: 12)),
                    ),
                ],
              ),
            ],
            const Divider(height: 24),

            // ── Category ──
            Text(s.category, style: theme.textTheme.titleSmall),
            const SizedBox(height: 8),
            Wrap(
              spacing: 8,
              runSpacing: 8,
              crossAxisAlignment: WrapCrossAlignment.center,
              children: [
                for (final id in recent)
                  if (byId[id] != null)
                    ChoiceChip(
                      key: ValueKey('recentCat_$id'),
                      avatar: Icon(categoryIcon(byId[id]!), size: 16, color: categoryPaint(byId[id]!, theme.colorScheme)),
                      label: Text(categoryLabel(byId[id]!, s)),
                      selected: _categoryId == id,
                      onSelected: (_) => setState(() => _categoryId = id),
                    ),
                ActionChip(
                  key: const Key('wizardPickCategory'),
                  avatar: const Icon(Icons.search, size: 16),
                  label: Text(_categoryId == null || byId[_categoryId] == null ? s.wizardPickCategory : categoryLabel(byId[_categoryId]!, s)),
                  onPressed: () async {
                    final pick = await showCategoryPicker(context, selected: _categoryId, allowNone: false, recentIds: recent);
                    if (pick != null && pick.categoryId != null) setState(() => _categoryId = pick.categoryId);
                  },
                ),
                ActionChip(
                  key: const Key('wizardNewCategory'),
                  avatar: const Icon(Icons.add, size: 16),
                  label: Text(s.newCategory),
                  onPressed: () async {
                    final id = await showCategoryEditDialog(context);
                    if (id != null) setState(() => _categoryId = id);
                  },
                ),
              ],
            ),
            const SizedBox(height: 16),

            // ── Rule scope ──
            Text(s.wizardRuleScope, style: theme.textTheme.titleSmall),
            const SizedBox(height: 8),
            SegmentedButton<_RuleScope>(
              showSelectedIcon: false,
              segments: [
                if (g.merchantKey.isNotEmpty)
                  ButtonSegment(value: _RuleScope.merchant, label: Text(s.wizardScopeMerchant), icon: const Icon(Icons.storefront, size: 16)),
                ButtonSegment(value: _RuleScope.contains, label: Text(s.wizardScopeContains), icon: const Icon(Icons.text_fields, size: 16)),
                if (_hasEntryKind(g))
                  ButtonSegment(value: _RuleScope.entryKind, label: Text(s.wizardScopeEntryKind), icon: const Icon(Icons.category, size: 16)),
                ButtonSegment(value: _RuleScope.onlyThis, label: Text(s.wizardScopeOnlyThis), icon: const Icon(Icons.looks_one, size: 16)),
              ],
              selected: {_scope},
              onSelectionChanged: (v) => setState(() {
                _scope = v.first;
                if (_scope == _RuleScope.contains) _refreshContainsPreview(g);
              }),
            ),
            if (_scope == _RuleScope.contains) ...[
              const SizedBox(height: 8),
              TextField(
                key: const Key('wizardContainsField'),
                controller: _containsCtrl,
                decoration: InputDecoration(
                  labelText: s.wizardScopeContains,
                  border: const OutlineInputBorder(),
                  isDense: true,
                  helperText: _containsPreview == null ? null : s.ruleMatchesPreview(_containsPreview!.total, _containsPreview!.uncategorized),
                ),
                onChanged: (_) => _refreshContainsPreview(g),
              ),
            ],
            if (_scope == _RuleScope.entryKind && g.entryKind != null) ...[
              const SizedBox(height: 8),
              Text('${s.entryType}: ${s.entryKindName(g.entryKind!)}', style: theme.textTheme.bodySmall),
            ],
            if (widget.accountId != null && _scope != _RuleScope.onlyThis) ...[
              const SizedBox(height: 4),
              SwitchListTile(
                dense: true,
                contentPadding: EdgeInsets.zero,
                title: Text(_thisAccountOnly ? s.wizardScopeThisAccount : s.wizardScopeAllAccounts),
                value: !_thisAccountOnly,
                onChanged: (v) => setState(() => _thisAccountOnly = !v),
              ),
            ],
            const SizedBox(height: 16),

            // ── Actions ──
            // The wizard skips a group; the editor takes the category off a
            // categorized row instead.
            WizardNavBar(
              secondaryKey: removable ? const Key('wizardRemoveCategory') : const Key('wizardSkip'),
              secondaryIcon: removable ? Icons.block : Icons.skip_next,
              secondaryLabel: removable ? s.removeCategory : (widget.onSkip == null ? null : s.wizardSkip),
              onSecondary: _busy ? null : (removable ? () => _removeCategory(tx!) : widget.onSkip),
              primaryKey: const Key('wizardApply'),
              primaryIcon: Icons.check,
              primaryBusy: _busy,
              primaryLabel: s.wizardApply,
              onPrimary: _busy || _categoryId == null || tx == null ? null : () => _apply(g, tx),
            ),
          ],
        ),
      ),
    );
  }

  AutoCategorizationRule _draftRule(MerchantGroup g, int categoryId) {
    final (type, pattern) = switch (_scope) {
      _RuleScope.merchant => (RuleMatchType.merchantKey, g.merchantKey),
      _RuleScope.contains => (RuleMatchType.contains, _containsCtrl.text),
      // No kind left (see didUpdateWidget): an empty, invalid pattern.
      _RuleScope.entryKind => (RuleMatchType.entryKind, g.entryKind?.name ?? ''),
      _RuleScope.onlyThis => throw StateError('no rule for onlyThis'),
    };
    return AutoCategorizationRule(
      id: -1,
      pattern: RuleService.normalizePattern(type, pattern),
      categoryId: categoryId,
      priority: 0,
      isActive: true,
      createdAt: DateTime.now(),
      matchType: type,
      accountId: _thisAccountOnly ? widget.accountId : null,
      direction: _direction(categoryId),
      amountMin: null,
      amountMax: null,
    );
  }

  /// The shown transaction's direction (see [RuleService.directionFor]).
  RuleDirection _direction(int categoryId) {
    final amount = widget.samples.firstOrNull?.amount ?? -1;
    final cat = ref.read(categoriesByIdProvider)[categoryId == 0 ? _categoryId : categoryId];
    return RuleService.directionFor(amount, cat?.type);
  }

  Future<void> _refreshContainsPreview(MerchantGroup g) async {
    final text = _containsCtrl.text;
    if (!RuleService.isValidPattern(RuleMatchType.contains, text)) {
      setState(() => _containsPreview = null);
      return;
    }
    final count = await ref.read(transactionClassifierServiceProvider).countMatches(CompiledRule(_draftRule(g, 0)));
    if (mounted && _containsCtrl.text == text) setState(() => _containsPreview = count);
  }

  void _setBusy(bool v) {
    setState(() => _busy = v);
    widget.onBusyChanged?.call(v);
  }

  /// Takes the category off [tx] alone, as "Only this transaction" gives
  /// one: the rules stay as they are.
  Future<void> _removeCategory(Transaction tx) async {
    final s = ref.read(appStringsProvider);
    final clf = ref.read(transactionClassifierServiceProvider);
    _setBusy(true);
    try {
      await clf.setCategory([tx.id], null);
      if (mounted) showInfoSnack(context, s.categoryRemovedSnack);
    } finally {
      if (mounted) setState(() => _busy = false);
      widget.onBusyChanged?.call(false);
    }
  }

  Future<void> _apply(MerchantGroup g, Transaction tx) async {
    final s = ref.read(appStringsProvider);
    final cat = _categoryId!;
    final clf = ref.read(transactionClassifierServiceProvider);
    // An already categorized row being re-classified: rows sharing its
    // category are moved too (classifyAll only fills uncategorized rows).
    final from = tx.categoryId;
    _setBusy(true);
    try {
      if (_scope == _RuleScope.onlyThis) {
        await clf.setCategory([tx.id], cat);
        widget.onApplied?.call(ClassifyStep(ruleId: null, changedIds: {tx.id}));
        if (mounted) showInfoSnack(context, s.setCategoryCount(1));
      } else {
        final draft = _draftRule(g, cat);
        if (!RuleService.isValidPattern(draft.matchType, draft.pattern)) {
          if (mounted) showInfoSnack(context, s.invalidPattern);
          return;
        }
        final before = await clf.uncategorizedIds();
        // The rule is put where it decides this row: the latest choice wins
        // over older rules, also when everything is re-applied.
        final learned = await ref
            .read(ruleServiceProvider)
            .learnFrom(
              RuleInput.of(tx),
              matchType: draft.matchType,
              pattern: draft.pattern,
              categoryId: cat,
              accountId: draft.accountId,
              direction: draft.direction,
            );
        final ruleId = learned.id;
        final result = await clf.classifyAll(overwrite: false);
        final after = await clf.uncategorizedIds();
        final changed = before.difference(after);
        if (from != null && from != cat) {
          changed.addAll(await clf.recategorizeMatching(CompiledRule(draft.copyWith(id: ruleId)), fromCategoryId: from));
        }
        final categoryBefore = learned.previousCategoryId;
        widget.onApplied?.call(
          ClassifyStep(
            ruleId: learned.created ? ruleId : null,
            changedIds: changed,
            ruleCategoryBefore: categoryBefore == null ? null : (ruleId: ruleId, categoryId: categoryBefore),
            ruleOrderBefore: learned.previousOrder,
          ),
        );
        _log.info('wizard: rule $ruleId (${draft.matchType.name}="${draft.pattern}") → $result');
        if (mounted) showInfoSnack(context, s.wizardApplied(changed.length));
      }
    } finally {
      // Reported even when the wizard swapped this card away mid-apply (the
      // applied rule classified its group): it would otherwise stay busy,
      // with Undo disabled.
      if (mounted) setState(() => _busy = false);
      widget.onBusyChanged?.call(false);
    }
  }
}

/// What classifying one transaction takes: its merchant group and its sample
/// rows, the transaction first (see
/// [TransactionClassifierService.classificationContextFor]).
typedef ClassificationContext = ({MerchantGroup group, List<Transaction> rows});

/// The [ClassificationContext] of the transaction [transactionId], its group
/// valued in the base currency once that has loaded. Null when the row is
/// gone or the ledger explains it (a transfer, no-op, adjustment or cancelled
/// row): it takes no category.
Future<ClassificationContext?> loadClassificationContext(WidgetRef ref, int transactionId) {
  final base = ref.read(baseCurrencyProvider).value;
  final rates = base == null ? null : CachedRateResolver(ref.read(exchangeRateServiceProvider), base);
  return ref.read(transactionClassifierServiceProvider).classificationContextFor(transactionId, rate: rates?.getRate, baseCurrency: base);
}

/// The top of a transaction's card: who it is (the counterparty, else the
/// merchant key, else [tx]'s statement line), the merchant key a "This
/// merchant" rule matches, the entry type and the accounts; then [tx]'s
/// amount (position size: masked), day and statement line. The
/// classification card shows its merchant group's; the transaction editor a
/// row's ([TransactionHeader.of]) when the ledger explains it.
class TransactionHeader extends ConsumerWidget {
  final Transaction? tx;
  final String? counterparty;
  final String merchantKey;
  final BankEntryKind? entryKind;
  final Iterable<int> accountIds;

  const TransactionHeader({super.key, required this.tx, this.counterparty, required this.merchantKey, this.entryKind, required this.accountIds});

  /// [t] on its own.
  TransactionHeader.of(Transaction t, {super.key})
    : tx = t,
      counterparty = t.counterparty,
      merchantKey = t.merchantKey ?? '',
      entryKind = t.entryKind,
      accountIds = [t.accountId];

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final s = ref.watch(appStringsProvider);
    final theme = Theme.of(context);
    final locale = ref.watch(appLocaleProvider).value ?? Platform.localeName;
    final accountName = {for (final a in ref.watch(accountsProvider).value ?? const <Account>[]) a.id: a.name};
    final tx = this.tx;
    final kind = entryKind;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Row(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    counterparty ?? (merchantKey.isNotEmpty ? merchantKey : tx?.description ?? ''),
                    style: theme.textTheme.titleLarge,
                    key: const Key('wizardCounterparty'),
                  ),
                  // The computed merchant key — what a "This merchant" rule
                  // will match on. Shown so a bad extraction is visible.
                  if (merchantKey.isNotEmpty)
                    Text(
                      '${s.merchant}: $merchantKey',
                      key: const Key('wizardMerchantKey'),
                      style: theme.textTheme.bodySmall?.copyWith(fontFamily: 'monospace', color: theme.colorScheme.onSurfaceVariant),
                    ),
                  const SizedBox(height: 4),
                  Wrap(
                    spacing: 8,
                    runSpacing: 4,
                    crossAxisAlignment: WrapCrossAlignment.center,
                    children: [
                      if (kind != null && kind != BankEntryKind.unknown)
                        Chip(
                          label: Text(s.entryKindName(kind)),
                          visualDensity: VisualDensity.compact,
                          materialTapTargetSize: MaterialTapTargetSize.shrinkWrap,
                        ),
                      Text(
                        '${s.wizardAccountsLabel}: ${accountIds.map((id) => accountName[id] ?? '#$id').join(', ')}',
                        style: theme.textTheme.bodySmall,
                      ),
                    ],
                  ),
                ],
              ),
            ),
            if (tx != null)
              PrivacyText(
                '${fmt.amountFormat(locale).format(tx.amount)} ${tx.currency}',
                key: const Key('wizardAmount'),
                style: theme.textTheme.titleLarge?.copyWith(
                  color: tx.amount >= 0 ? Colors.green.shade700 : Colors.red.shade700,
                  fontWeight: FontWeight.bold,
                ),
              ),
          ],
        ),
        if (tx != null) ...[
          const SizedBox(height: 8),
          Text(fmt.fullDateFormat(locale).format(tx.valueDate), style: theme.textTheme.bodySmall),
          const SizedBox(height: 4),
          SelectableText(tx.description, style: theme.textTheme.bodyMedium?.copyWith(fontFamily: 'monospace', fontSize: 12)),
        ],
      ],
    );
  }
}
