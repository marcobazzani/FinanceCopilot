import 'dart:io';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:intl/intl.dart';

import 'package:finance_copilot/database/database.dart';
import 'package:finance_copilot/services/domain/account_service.dart';
import 'package:finance_copilot/services/domain/accounts_total.dart';
import 'package:finance_copilot/l10n/app_strings.dart';
import 'package:finance_copilot/services/providers/providers.dart';
import 'package:finance_copilot/utils/dialogs.dart';
import 'package:finance_copilot/utils/formatters.dart' as fmt;
import 'package:finance_copilot/ui/screens/accounts/account_detail_screen.dart';
import 'package:finance_copilot/ui/screens/accounts/capex_screen.dart' show AdjustmentsView;
import 'package:finance_copilot/ui/screens/dashboard/dashboard_screen.dart' show currencySymbol;
import 'package:finance_copilot/ui/screens/accounts/income_screen.dart';
import 'package:finance_copilot/ui/screens/classification/categories_rules_screen.dart';
import 'package:finance_copilot/ui/widgets/empty_state.dart';
import 'package:finance_copilot/ui/widgets/footnote.dart';
import 'package:finance_copilot/ui/widgets/global_app_bar_actions.dart';
import 'package:finance_copilot/ui/widgets/mobile_pull_to_refresh.dart';
import 'package:finance_copilot/ui/widgets/privacy_text.dart';
import 'package:finance_copilot/ui/widgets/selection/selectable_item.dart';
import 'package:finance_copilot/ui/widgets/selection/selection_action_bar.dart';
import 'package:finance_copilot/ui/widgets/selection/selection_controller.dart';
import 'package:finance_copilot/ui/widgets/swipe_to_delete.dart';

class AccountsScreen extends ConsumerStatefulWidget {
  const AccountsScreen({super.key});

  @override
  ConsumerState<AccountsScreen> createState() => _AccountsScreenState();
}

class _AccountsScreenState extends ConsumerState<AccountsScreen> with SingleTickerProviderStateMixin {
  late final TabController _tabController;

  @override
  void initState() {
    super.initState();
    _tabController = TabController(length: 3, vsync: this);
  }

  @override
  void dispose() {
    _tabController.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final s = ref.watch(appStringsProvider);
    final uncategorized = ref.watch(classificationProgressProvider(null)).value?.uncategorized ?? 0;
    final rulesDirty = ref.watch(rulesDirtyProvider);
    return Scaffold(
      appBar: AppBar(
        actions: globalAppBarActions(
          context,
          ref,
          local: [
            // The single classification entry point: the full-screen
            // Categories & rules view (wizard, rule runs, rules, categories).
            AppBarAction(
              icon: Icons.auto_fix_high,
              color: rulesDirty ? Theme.of(context).colorScheme.tertiary : null,
              tooltip: uncategorized > 0 ? s.reviewUncategorizedCount(uncategorized) : s.classificationWizardTitle,
              onPressed: () => Navigator.push(
                context,
                MaterialPageRoute(builder: (_) => const CategoriesRulesScreen()),
              ),
            ),
          ],
        ),
        bottom: TabBar(
          controller: _tabController,
          tabs: [
            Tab(text: s.navAccounts),
            Tab(text: s.navIncome),
            Tab(text: s.navAdjustments),
          ],
        ),
      ),
      body: TabBarView(
        controller: _tabController,
        children: const [
          _AccountsListTab(),
          IncomeScreen(),
          AdjustmentsView(),
        ],
      ),
    );
  }
}

class _AccountsListTab extends ConsumerStatefulWidget {
  const _AccountsListTab();

  @override
  ConsumerState<_AccountsListTab> createState() => _AccountsListTabState();
}

class _AccountsListTabState extends ConsumerState<_AccountsListTab> {
  final _selection = SelectionController<int>();
  bool _inactiveOpen = false;

  @override
  void dispose() {
    _selection.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final s = ref.watch(appStringsProvider);
    final accountsAsync = ref.watch(accountsProvider);
    final statsAsync = ref.watch(accountStatsProvider);
    final intermediariesAsync = ref.watch(intermediariesProvider);
    final baseCurrency = ref.watch(baseCurrencyProvider).value ?? 'EUR';
    final locale = ref.watch(appLocaleProvider).value ?? Platform.localeName;
    final convertedStats = ref.watch(convertedAccountStatsProvider).value ?? {};

    return ListenableBuilder(
      listenable: _selection,
      builder: (lbCtx, _) {
        // The list as it is drawn: each bank's active accounts, then the
        // inactive ones. The ids follow that order, so range-select on
        // long-press follows the screen; the accounts of a closed section are
        // not selectable, so Select all cannot reach them.
        final accounts = accountsAsync.value ?? const <Account>[];
        final intermediaries = intermediariesAsync.value ?? const <Intermediary>[];
        final sections = _sections(accounts, intermediaries);
        final allAccountIds = <int>[
          for (final g in sections.groups) ...g.accounts.map((a) => a.id),
          if (_inactiveOpen) ...sections.inactive.map((a) => a.id),
        ];
        _selection.setOrderedIds(allAccountIds);
        return Scaffold(
          body: accountsAsync.when(
            data: (accounts) {
              if (accounts.isEmpty && (intermediariesAsync.value ?? []).isEmpty) {
                return EmptyState(
                  icon: Icons.account_balance,
                  message: s.noAccountsYet,
                  actionLabel: s.newAccountTitle,
                  onAction: () => showCreateAccountDialog(context),
                );
              }

              final stats = statsAsync.value ?? {};

              return MobilePullToRefresh(
                child: ListView(
                  padding: const EdgeInsets.only(bottom: 80),
                  physics: const AlwaysScrollableScrollPhysics(),
                  children: [
                    const _AllAccountsCard(),
                    for (final g in sections.groups)
                      _buildGroup(context, g.bank, g.accounts, stats, convertedStats, baseCurrency, locale, intermediaries),
                    if (sections.inactive.isNotEmpty)
                      ExpansionTile(
                        key: const Key('accountsInactiveTile'),
                        title: Text(s.inactiveAccounts(sections.inactive.length), style: const TextStyle(fontWeight: FontWeight.w600)),
                        initiallyExpanded: _inactiveOpen,
                        onExpansionChanged: (open) => setState(() => _inactiveOpen = open),
                        children: [
                          for (final a in sections.inactive)
                            _accountRow(
                              context,
                              a,
                              stats: stats,
                              convertedStats: convertedStats,
                              baseCurrency: baseCurrency,
                              locale: locale,
                              intermediaries: intermediaries,
                              indent: false,
                              bankName: intermediaries.where((i) => i.id == a.intermediaryId).firstOrNull?.name,
                            ),
                        ],
                      ),
                  ],
                ),
              );
            },
            loading: () => const Center(child: CircularProgressIndicator()),
            error: (e, _) => Center(child: Text(s.error(e))),
          ),
          bottomNavigationBar: _selection.active
              ? SelectionActionBar<int>(
                  controller: _selection,
                  visibleIds: allAccountIds,
                  onDelete: (ids) => ref.read(accountServiceProvider).deleteMany(ids.toList()),
                )
              : null,
          floatingActionButton: _selection.active
              ? null
              : Column(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    FloatingActionButton.small(
                      heroTag: 'add_intermediary',
                      onPressed: () => _showManageIntermediariesDialog(context),
                      child: const Icon(Icons.business),
                    ),
                    const SizedBox(height: 8),
                    FloatingActionButton(
                      heroTag: 'add_account',
                      onPressed: () => showCreateAccountDialog(context),
                      child: const Icon(Icons.add),
                    ),
                  ],
                ),
        );
      },
    );
  }

  Widget _buildGroup(
    BuildContext context,
    Intermediary? intermediary,
    List<Account> accounts,
    Map<int, AccountStats> stats,
    Map<int, double?> convertedStats,
    String baseCurrency,
    String locale,
    List<Intermediary> intermediaries,
  ) {
    // A bank with several accounts shows their subtotal, only when every one
    // of them has a balance in the base currency: never a partial sum.
    final sum = sumOfBalances(accounts, convertedStats);
    final subtotal = accounts.length > 1 && sum.counted > 0 && sum.excluded == 0 ? sum.total : null;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        IntermediaryGroupHeader(
          intermediary: intermediary,
          count: accounts.length,
          trailing: subtotal == null
              ? null
              : Padding(
                  // Clears the move menu of the rows below, so the subtotal sits
                  // over their balances.
                  padding: const EdgeInsets.only(right: 40),
                  child: PrivacyText(
                    fmt.currencyFormat(locale, currencySymbol(baseCurrency)).format(subtotal),
                    key: ValueKey('groupSubtotal:${intermediary?.id}'),
                    style: Theme.of(context).textTheme.titleSmall?.copyWith(fontWeight: FontWeight.w700),
                  ),
                ),
        ),
        for (final account in accounts)
          _accountRow(
            context,
            account,
            stats: stats,
            convertedStats: convertedStats,
            baseCurrency: baseCurrency,
            locale: locale,
            intermediaries: intermediaries,
          ),
        const Divider(height: 1),
      ],
    );
  }

  /// One account of a list: its row, which selects, and swipes to delete.
  Widget _accountRow(
    BuildContext context,
    Account account, {
    required Map<int, AccountStats> stats,
    required Map<int, double?> convertedStats,
    required String baseCurrency,
    required String locale,
    required List<Intermediary> intermediaries,
    bool indent = true,
    String? bankName,
  }) {
    return SelectableItem<int>(
      key: ValueKey(account.id),
      controller: _selection,
      id: account.id,
      child: SwipeToDelete.custom(
        key: ValueKey('dismiss_account_${account.id}'),
        confirmAndDelete: () => confirmAndDeleteAccount(context, ref, account),
        child: _AccountTile(
          account: account,
          stats: stats[account.id],
          convertedBalance: convertedStats[account.id],
          baseCurrency: baseCurrency,
          locale: locale,
          intermediaries: intermediaries,
          indent: indent,
          bankName: bankName,
          onMove: (newId) => ref.read(intermediaryServiceProvider).moveAccount(account.id, newId),
          onTap: () => Navigator.push(
            context,
            MaterialPageRoute(
              builder: (_) => AccountDetailScreen(account: account),
            ),
          ),
        ),
      ),
    );
  }

  /// The list as it is drawn: the active accounts by bank, the banks in their
  /// order and the unassigned last; then the inactive accounts.
  ({List<_AccountSection> groups, List<Account> inactive}) _sections(List<Account> accounts, List<Intermediary> intermediaries) {
    final byBank = <int?, List<Account>>{};
    for (final a in accounts.where((a) => a.isActive)) {
      (byBank[a.intermediaryId] ??= []).add(a);
    }
    return (
      groups: [
        for (final i in intermediaries)
          if (byBank[i.id] case final list?) (bank: i, accounts: list),
        if (byBank[null] case final list?) (bank: null, accounts: list),
      ],
      inactive: accounts.where((a) => !a.isActive).toList(),
    );
  }

  Future<void> _showManageIntermediariesDialog(BuildContext context) => showManageIntermediariesDialog(context, ref);
}

/// A bank's active accounts: the bank, or null for the unassigned ones.
typedef _AccountSection = ({Intermediary? bank, List<Account> accounts});

/// The top of the Accounts list: the balance of the active accounts in the
/// base currency, how many they are and the latest record among them. Tapping
/// it opens the merged ledger of every account.
class _AllAccountsCard extends ConsumerWidget {
  const _AllAccountsCard();

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final s = ref.watch(appStringsProvider);
    final theme = Theme.of(context);
    final onCard = theme.colorScheme.onPrimaryContainer;
    final locale = ref.watch(appLocaleProvider).value ?? Platform.localeName;
    final base = ref.watch(baseCurrencyProvider).value;
    final sum = ref.watch(activeAccountsTotalProvider).value;
    final accounts = ref.watch(accountsProvider).value ?? const <Account>[];
    final stats = ref.watch(accountStatsProvider).value ?? const <int, AccountStats>{};
    final active = accounts.where((a) => a.isActive).toList();
    DateTime? last;
    for (final a in active) {
      final d = stats[a.id]?.lastDate;
      if (d != null && (last == null || d.isAfter(last))) last = d;
    }
    final money = base == null ? null : fmt.currencyFormat(locale, currencySymbol(base));
    return Card(
      key: const Key('allAccountsCard'),
      margin: const EdgeInsets.fromLTRB(8, 8, 8, 12),
      color: theme.colorScheme.primaryContainer,
      clipBehavior: Clip.antiAlias,
      child: InkWell(
        onTap: () => Navigator.push(
          context,
          MaterialPageRoute(builder: (_) => AccountDetailScreen(account: buildAllAccountsVirtual(s.allAccounts))),
        ),
        child: Padding(
          padding: const EdgeInsets.all(16),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Row(
                children: [
                  Icon(Icons.account_tree, color: onCard),
                  const SizedBox(width: 8),
                  Expanded(
                    child: Text(
                      s.allAccounts,
                      style: theme.textTheme.titleMedium?.copyWith(fontWeight: FontWeight.w600, color: onCard),
                    ),
                  ),
                  Icon(Icons.chevron_right, color: onCard),
                ],
              ),
              const SizedBox(height: 8),
              if (sum != null && money != null)
                PrivacyText(
                  sum.counted == 0 ? '—' : money.format(sum.total),
                  key: const Key('allAccountsTotal'),
                  style: theme.textTheme.headlineMedium?.copyWith(fontWeight: FontWeight.w700, color: onCard),
                ),
              const SizedBox(height: 4),
              Text(
                [s.accountCount(active.length), if (last != null) s.lastRecord(fmt.monthYearFormat(locale).format(last))].join('  ·  '),
                key: const Key('allAccountsSummary'),
                style: theme.textTheme.bodyMedium?.copyWith(color: onCard),
              ),
              if (sum != null && sum.excluded > 0) ...[
                const SizedBox(height: 4),
                Footnote(s.accountsTotalExcluded(sum.excluded), key: const Key('allAccountsExcludedNote')),
              ],
            ],
          ),
        ),
      ),
    );
  }
}

class _AccountTile extends ConsumerWidget {
  final Account account;
  final AccountStats? stats;
  final double? convertedBalance;
  final String baseCurrency;
  final String locale;
  final VoidCallback onTap;
  final List<Intermediary> intermediaries;
  final void Function(int? newIntermediaryId) onMove;

  /// Whether the row is indented under its bank's header.
  final bool indent;

  /// The bank's name, shown before the stats of a row that has no header above it.
  final String? bankName;

  const _AccountTile({
    required this.account,
    required this.stats,
    this.convertedBalance,
    required this.baseCurrency,
    required this.locale,
    required this.onTap,
    required this.intermediaries,
    required this.onMove,
    this.indent = true,
    this.bankName,
  });

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final s = ref.watch(appStringsProvider);
    final theme = Theme.of(context);
    final balanceFormat = fmt.amountFormat(locale);
    final dateFormat = fmt.monthYearFormat(locale);

    return InkWell(
      onTap: onTap,
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 10),
        child: Row(
          children: [
            if (indent) const SizedBox(width: 28),
            Container(
              width: 40,
              height: 40,
              decoration: BoxDecoration(
                color: account.isActive ? theme.colorScheme.primaryContainer : Colors.grey.shade200,
                borderRadius: BorderRadius.circular(8),
              ),
              child: Icon(
                Icons.account_balance,
                size: 20,
                color: account.isActive ? theme.colorScheme.onPrimaryContainer : Colors.grey,
              ),
            ),
            const SizedBox(width: 12),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    account.name,
                    style: theme.textTheme.titleSmall?.copyWith(
                      fontWeight: FontWeight.w600,
                      color: account.isActive ? null : Colors.grey,
                    ),
                    overflow: TextOverflow.ellipsis,
                  ),
                  const SizedBox(height: 3),
                  _buildStatsLine(context, dateFormat, s),
                ],
              ),
            ),
            Column(
              crossAxisAlignment: CrossAxisAlignment.end,
              children: [
                if (stats?.balance != null) ...[
                  PrivacyText(
                    '${balanceFormat.format(stats!.balance!)} ${account.currency}',
                    style: theme.textTheme.titleSmall?.copyWith(
                      fontWeight: FontWeight.w700,
                      color: account.isActive ? (stats!.balance! >= 0 ? theme.colorScheme.primary : theme.colorScheme.error) : Colors.grey,
                    ),
                  ),
                  if (account.currency != baseCurrency && convertedBalance != null) ...[
                    const SizedBox(height: 2),
                    PrivacyText(
                      '≈ ${balanceFormat.format(convertedBalance!)} ${currencySymbol(baseCurrency)}',
                      style: theme.textTheme.labelSmall?.copyWith(
                        color: Colors.grey,
                      ),
                    ),
                  ],
                ] else
                  Container(
                    padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 2),
                    decoration: BoxDecoration(
                      color: theme.colorScheme.surfaceContainerHighest,
                      borderRadius: BorderRadius.circular(4),
                    ),
                    child: Text(
                      account.currency,
                      style: theme.textTheme.labelSmall?.copyWith(fontWeight: FontWeight.w600),
                    ),
                  ),
                if (!account.isActive) ...[
                  const SizedBox(height: 2),
                  Text(s.inactive, style: theme.textTheme.labelSmall?.copyWith(color: Colors.grey)),
                ],
              ],
            ),
            const SizedBox(width: 4),
            IntermediaryMoveMenu(intermediaries: intermediaries, current: account.intermediaryId, allowUnassigned: true, onMove: onMove),
          ],
        ),
      ),
    );
  }

  Widget _buildStatsLine(BuildContext context, DateFormat dateFormat, AppStrings s) {
    final theme = Theme.of(context);
    final style = theme.textTheme.bodySmall?.copyWith(
      color: theme.colorScheme.onSurfaceVariant,
      fontSize: 12,
    );

    final parts = <InlineSpan>[];
    final bank = bankName?.trim() ?? '';
    if (bank.isNotEmpty && bank.toLowerCase() != account.name.trim().toLowerCase()) {
      parts.add(TextSpan(text: '$bank  ·  ', style: style));
    }
    if (stats == null || stats!.count == 0) {
      parts.add(TextSpan(text: s.noTransactionsYet, style: style));
    } else {
      parts.add(TextSpan(text: s.transactionCount(stats!.count), style: style));
      if (stats!.firstDate != null) {
        parts.add(TextSpan(text: '  ·  ${s.since(dateFormat.format(stats!.firstDate!))}', style: style));
      }
      if (stats!.lastDate != null) {
        parts.add(TextSpan(text: '  ·  ${s.lastRecord(dateFormat.format(stats!.lastDate!))}', style: style));
      }
    }

    return RichText(
      text: TextSpan(children: parts),
      overflow: TextOverflow.ellipsis,
      maxLines: 1,
    );
  }
}
