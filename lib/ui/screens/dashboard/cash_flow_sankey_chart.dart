part of 'dashboard_screen.dart';

/// A period's income and savings, exactly as the Income/Expense/Savings chart
/// and the monthly table compute them (expenses = income − savings), plus the
/// refund Income records the savings figure contains.
typedef CashFlowTotals = ({double income, double savings, double refunds});

/// [CashFlowTotals] of a year.
typedef CashFlowYearTotals = CashFlowTotals;

/// What the savings of some periods are made of, beyond the ledger, to say
/// what their untracked figure is (see [explainUntracked]): the accounts the
/// savings read, the Income records (refund records for what they count, with
/// what they hold), the buys and sells of the savings' investments and the
/// pension contributions the savings take out of them.
typedef UntrackedInputs = ({
  Set<int> savingAccountIds,
  List<PairingRecord> records,
  List<({int id, String name, DateTime day, double amount})> investedMoves,
  List<ExplainRecord> pensionContributions,
});

/// [UntrackedInputs] of [periods] from [data] and the invested [moves], as its
/// month buckets measure them: each month to its end, or to [today] in the
/// month in progress. [usedOfIncome] is how much of each refund record paid
/// expenses back.
UntrackedInputs _untrackedInputsOf(
  _IncomeExpenseData data,
  List<InvestedMove> moves,
  Set<(int, int)> periods,
  DateTime today,
  Map<int, double> usedOfIncome,
) {
  bool inPeriods(DateTime d) => periods.contains((d.year, d.month));
  final day = DateTime(today.year, today.month, today.day);
  int? idOf(String key, String prefix) => key.startsWith(prefix) ? int.tryParse(key.substring(prefix.length)) : null;
  final savingAssets = {for (final s in data.savingSeries) ?idOf(s.key, 'asset_invested:')};
  return (
    savingAccountIds: {
      for (final s in data.savingSeries)
        if (s.spots.isNotEmpty) ?idOf(s.key, 'account:'),
    },
    records: [
      for (final r in data.incomeRecords)
        if (inPeriods(r.date)) (record: r, full: r.amount, refund: false),
      for (final r in data.refundRecords)
        if (inPeriods(r.date)) (record: r, full: r.amount + (usedOfIncome[r.id] ?? 0), refund: true),
    ],
    investedMoves: [
      for (final m in moves)
        if (savingAssets.contains(m.assetId) && inPeriods(m.day) && !DateTime(m.day.year, m.day.month, m.day.day).isAfter(day))
          (id: m.eventId, name: m.assetName, day: m.day, amount: m.amount),
    ],
    pensionContributions: [
      for (final r in data.pensionRecords)
        if (inPeriods(r.date)) r,
    ],
  );
}

/// "Where the money goes": the picked [periods] of cash flow, summed, as a
/// Sankey: income (+ from savings / untracked income) → available →
/// essential / discretionary / saving plans / uncategorized / untracked
/// expenses / saved → expense categories.
///
/// Income, savings and expenses are [totals]: the yearly chart's and the
/// monthly table's figures of those periods; the ledger in [spending] only
/// splits the expenses by category and saving plan, and what it does not
/// account for stays visible as untracked income / expenses. Privacy mode
/// masks the amounts; band widths and percentages (shape, not size) stay.
class CashFlowSankeyCard extends ConsumerStatefulWidget {
  final SpendingByCategoryData spending;

  /// The (year, month) periods shown, summed.
  final Set<(int, int)> periods;

  /// Income, savings and refunds of [periods].
  final CashFlowTotals totals;

  /// The refund Income records of [periods] (what is left of each once the
  /// expenses it paid back are taken out), in base currency: inside
  /// [CashFlowTotals.refunds], so the refunds node lists them with the
  /// ledger's refunds.
  final List<ExplainRecord> refundRecords;

  /// The Income records of [periods], in base currency: what
  /// [CashFlowTotals.income] adds up, listed under the income node.
  final List<ExplainRecord> incomeRecords;

  /// What the savings of [periods] are made of beyond the ledger: with it, the
  /// untracked nodes open what they are made of.
  final UntrackedInputs? untracked;

  /// How [periods] read in a title, e.g. "Jan 2024 · 2025".
  final String periodLabel;
  final String locale;
  const CashFlowSankeyCard({
    super.key,
    required this.spending,
    required this.periods,
    required this.totals,
    required this.periodLabel,
    required this.locale,
    this.refundRecords = const [],
    this.incomeRecords = const [],
    this.untracked,
  });

  @override
  ConsumerState<CashFlowSankeyCard> createState() => CashFlowSankeyCardState();
}

class CashFlowSankeyCardState extends ConsumerState<CashFlowSankeyCard> with _SpendingDrillDown<CashFlowSankeyCard> {
  @override
  SpendingByCategoryData spendingOf(CashFlowSankeyCard card) => card.spending;

  @override
  Widget build(BuildContext context) {
    final s = ref.watch(appStringsProvider);
    final d = widget.spending;
    final byId = ref.watch(categoriesByIdProvider);
    final scheme = Theme.of(context).colorScheme;
    final theme = Theme.of(context);

    final spent = d.sumOfMonths(widget.periods);
    final totals = widget.totals;
    final graph = buildCashFlowSankeyFor(
      period: spent,
      income: totals.income,
      savings: totals.savings,
      recordedRefunds: totals.refunds,
      categories: byId,
    );
    if (graph.isEmpty) {
      return Padding(
        padding: const EdgeInsets.all(24),
        child: EmptyState(key: const Key('spendingEmpty'), icon: Icons.account_tree_outlined, message: s.spendingByCategoryEmpty),
      );
    }
    final money = fmt.currencyFormat(widget.locale, currencySymbol(d.baseCurrency));
    final pct = NumberFormat.decimalPercentPattern(locale: widget.locale, decimalDigits: 1);

    Color colorOf(CashFlowNode n) => switch (n.kind) {
      CashFlowNodeKind.income => Colors.green.shade700,
      CashFlowNodeKind.expense => byId[n.categoryId] != null ? categoryPaint(byId[n.categoryId]!, scheme) : scheme.outline,
      CashFlowNodeKind.fromSavings => scheme.error,
      CashFlowNodeKind.total => scheme.primary,
      CashFlowNodeKind.essential => scheme.tertiary,
      CashFlowNodeKind.discretionary => scheme.secondary,
      CashFlowNodeKind.refunds => Colors.teal.shade400,
      CashFlowNodeKind.refundsForOtherPeriods => Colors.teal.shade200,
      CashFlowNodeKind.refundedInOtherPeriods => Colors.teal.shade200,
      CashFlowNodeKind.untrackedIncome => Colors.green.shade300,
      CashFlowNodeKind.uncategorized => scheme.outlineVariant,
      CashFlowNodeKind.savingPlan => Colors.amber.shade700,
      CashFlowNodeKind.untrackedExpenses => scheme.outline,
      CashFlowNodeKind.saved => Colors.green.shade600,
    };
    String labelOf(CashFlowNode n) => switch (n.kind) {
      CashFlowNodeKind.income => s.legendIncome,
      CashFlowNodeKind.expense => categoryLabelFor(n.categoryId, byId, s),
      CashFlowNodeKind.fromSavings => s.sankeyFromSavings,
      CashFlowNodeKind.total => s.sankeyTotal,
      CashFlowNodeKind.essential => s.sankeyEssential,
      CashFlowNodeKind.discretionary => s.sankeyDiscretionary,
      CashFlowNodeKind.refunds => s.sankeyRefunds,
      CashFlowNodeKind.refundsForOtherPeriods => s.sankeyRefundsForOtherPeriods,
      CashFlowNodeKind.refundedInOtherPeriods => s.sankeyRefundedInOtherPeriods,
      CashFlowNodeKind.untrackedIncome => s.sankeyUntrackedIncome,
      CashFlowNodeKind.uncategorized => s.uncategorized,
      // The ledger's own label for these rows.
      CashFlowNodeKind.savingPlan => s.savingForLabel(n.eventName!),
      CashFlowNodeKind.untrackedExpenses => s.sankeyUntrackedExpenses,
      CashFlowNodeKind.saved => s.sankeySaved,
    };

    final nodeById = {for (final n in graph.nodes) n.id: n};
    final specs = [for (final n in graph.nodes) SankeyNodeSpec(id: n.id, layer: n.layer, value: n.value, color: colorOf(n))];
    final links = [
      for (final l in graph.links)
        SankeyLinkSpec(
          from: l.from,
          to: l.to,
          value: l.value,
          // Sources colour their band into the total; after it, the destination does.
          color: colorOf(nodeById[l.from]!.layer == 0 ? nodeById[l.from]! : nodeById[l.to]!),
        ),
    ];

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Padding(
          padding: const EdgeInsets.fromLTRB(8, 16, 8, 8),
          child: SankeyChart(
            key: const Key('cashFlowSankey'),
            nodes: specs,
            links: links,
            onNodeTap: (id) => _onNodeTap(context, nodeById[id]!, labelOf(nodeById[id]!)),
            labelBuilder: (context, spec) {
              final n = nodeById[spec.id]!;
              final share = graph.scaleTotal == 0 ? 0.0 : n.value / graph.scaleTotal;
              final first = n.layer == 0;
              const small = TextStyle(fontSize: 10);
              return Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: first ? CrossAxisAlignment.end : CrossAxisAlignment.start,
                children: [
                  Text(
                    labelOf(n),
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: const TextStyle(fontSize: 11, fontWeight: FontWeight.w600),
                  ),
                  Row(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      Flexible(
                        child: PrivacyText(money.format(n.value), style: small, maxLines: 1, overflow: TextOverflow.ellipsis),
                      ),
                      Text(' · ${pct.format(share)}', style: small),
                    ],
                  ),
                ],
              );
            },
          ),
        ),
        Padding(
          padding: const EdgeInsets.fromLTRB(16, 0, 16, 12),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              if (spent.transfersExcluded >= 0.005)
                // How much money was moved: position size, masked.
                PrivacyText(
                  s.sankeyTransfersExcluded(money.format(spent.transfersExcluded)),
                  key: const Key('sankeyTransfersExcluded'),
                  style: theme.textTheme.bodySmall?.copyWith(color: scheme.onSurfaceVariant),
                ),
              Text(
                [s.sankeySource, if (d.fxExcluded > 0) s.spendingFxExcluded(d.fxExcluded), s.sankeyTapHint].join(' · '),
                key: const Key('spendingFootnote'),
                style: theme.textTheme.bodySmall?.copyWith(color: scheme.onSurfaceVariant),
              ),
            ],
          ),
        ),
      ],
    );
  }

  /// Opens the rows summed into [node] over the picked periods: the income
  /// node, its Income records; an untracked one, what it is made of.
  Future<void> _onNodeTap(BuildContext context, CashFlowNode node, String label) async {
    final s = ref.read(appStringsProvider);
    final periods = widget.periods;
    final title = '$label · ${widget.periodLabel}';
    SheetRow record(ExplainRecord r, String name) => (key: 'sankeyRecord:${r.id}', title: name, day: r.date, amount: r.amount);
    if (node.kind == CashFlowNodeKind.untrackedIncome || node.kind == CashFlowNodeKind.untrackedExpenses) {
      return _openUntracked(context, node.kind, title);
    }
    if (node.kind == CashFlowNodeKind.income) {
      return openRows(
        context,
        (_) => const [],
        title: title,
        locale: widget.locale,
        extras: [for (final r in widget.incomeRecords) record(r, s.incomeTypeName(IncomeType.income))],
      );
    }
    // The rows summed into the node, from the live data.
    final List<int> Function(SpendingByCategoryData)? idsOf = switch (node.kind) {
      CashFlowNodeKind.expense => (d) => d.sumOfMonths(periods).ids(node.categoryId),
      CashFlowNodeKind.uncategorized => (d) => d.sumOfMonths(periods).ids(null),
      CashFlowNodeKind.refunds => (d) => d.sumOfMonths(periods).refundIds,
      CashFlowNodeKind.refundedInOtherPeriods => (d) => d.sumOfMonths(periods).refundedInOtherPeriodsIds,
      CashFlowNodeKind.refundsForOtherPeriods => (d) => d.sumOfMonths(periods).refundsForOtherPeriodsIds,
      _ => null,
    };
    if (idsOf == null) return;
    await openRows(
      context,
      idsOf,
      title: title,
      locale: widget.locale,
      // A payslip's refund is no transaction: the node counts it all the same.
      extras: node.kind == CashFlowNodeKind.refunds
          ? [
              for (final r in widget.refundRecords)
                if ((r.amount * 100).round() != 0) record(r, s.recordedRefundRow),
            ]
          : const [],
    );
  }

  /// The sheet of an untracked node while it is open, and which node.
  ValueNotifier<List<SheetGroup>>? _untrackedLive;
  CashFlowNodeKind? _untrackedKind;

  @override
  void didUpdateWidget(covariant CashFlowSankeyCard oldWidget) {
    super.didUpdateWidget(oldWidget);
    final live = _untrackedLive, kind = _untrackedKind;
    if (live == null || kind == null) return;
    // As a node's own rows: a row re-classified out of the figure leaves it.
    WidgetsBinding.instance.addPostFrameCallback((_) async {
      final groups = await _untrackedGroups(kind);
      if (groups != null && identical(_untrackedLive, live)) live.value = groups;
    });
  }

  /// What the untracked node of [kind] is made of, in one sheet: each part
  /// (see [explainUntracked]) heads its rows, with what it is and what makes
  /// it tracked.
  Future<void> _openUntracked(BuildContext context, CashFlowNodeKind kind, String title) async {
    final groups = await _untrackedGroups(kind);
    if (groups == null || !context.mounted) return;
    final live = ValueNotifier(groups);
    _untrackedLive = live;
    _untrackedKind = kind;
    try {
      await openRows(context, (_) => const [], title: title, locale: widget.locale, groups: live);
    } finally {
      if (identical(_untrackedLive, live)) {
        _untrackedLive = null;
        _untrackedKind = null;
      }
      live.dispose();
    }
  }

  /// The parts of the untracked node of [kind] as the card's data stand now,
  /// each part's amount the node's way round so they add up to it; null
  /// while the ledger is loading.
  Future<List<SheetGroup>?> _untrackedGroups(CashFlowNodeKind kind) async {
    final inputs = widget.untracked;
    final txs = ref.read(allTransactionsProvider).value;
    final ledger = ref.read(ledgerSnapshotProvider).value;
    if (inputs == null || txs == null || ledger == null) return null;
    final s = ref.read(appStringsProvider);
    final categories = ref.read(categoriesByIdProvider);
    final base = widget.spending.baseCurrency;
    final graph = buildCashFlowSankeyFor(
      period: widget.spending.sumOfMonths(widget.periods),
      income: widget.totals.income,
      savings: widget.totals.savings,
      recordedRefunds: widget.totals.refunds,
      categories: categories,
    );
    // A row of another currency counts at its day's rate, as everywhere.
    final resolver = _RateResolver(ref.read(exchangeRateServiceProvider), base);
    final rates = <int, double>{};
    for (final t in txs) {
      if (t.currency == base || !widget.periods.contains((t.valueDate.year, t.valueDate.month))) continue;
      final r = await resolver.getRate(t.currency, toDayKey(t.valueDate));
      if (r != null) rates[t.id] = r;
    }
    final lines = explainUntracked(
      gap: graph.untrackedIncome - graph.untrackedExpenses,
      months: widget.periods,
      today: ref.read(currentDateProvider),
      baseCurrency: base,
      transactions: txs,
      roles: ledger.roles,
      pairedIds: ledger.pairedIds,
      offsets: ledger.offsets,
      categories: categories,
      savingAccountIds: inputs.savingAccountIds,
      records: inputs.records,
      planSteps: [
        for (final e in widget.spending.entries)
          if (e.plan case final plan?) (eventId: plan.eventId, name: plan.name, day: e.day, amount: e.amount),
      ],
      investedMoves: inputs.investedMoves,
      pensionContributions: inputs.pensionContributions,
      rates: rates,
    );
    final sign = kind == CashFlowNodeKind.untrackedIncome ? 1 : -1;
    String nameOf(UntrackedExtra e) => switch (e.kind) {
      UntrackedExtraKind.incomeRecord => s.incomeTypeName(IncomeType.income),
      UntrackedExtraKind.refundRecord => s.recordedRefundRow,
      UntrackedExtraKind.investedMove => '${e.name} · ${s.eventTypeName(e.amount >= 0 ? EventType.buy : EventType.sell)}',
      UntrackedExtraKind.pensionContribution => s.incomeTypeName(IncomeType.pensionContribution),
      UntrackedExtraKind.planStep => s.savingForLabel(e.name),
    };
    return [
      for (final l in lines)
        (
          key: 'untrackedLine:${l.part.name}',
          title: s.untrackedPartLabel(l.part),
          note: s.untrackedPartHint(l.part),
          amount: sign * l.amount,
          ids: l.transactionIds,
          extras: [
            for (final (i, e) in l.extras.indexed) (key: 'untrackedExtra:${l.part.name}:$i', title: nameOf(e), day: e.day, amount: e.amount),
          ],
        ),
    ];
  }
}

/// A card over [SpendingByCategoryData] whose rows open the transactions
/// behind them in a sheet. The sheet is its own route and is not rebuilt with
/// the card, so it follows the live data through this: a row re-classified
/// out of what the card shows leaves the list.
mixin _SpendingDrillDown<T extends ConsumerStatefulWidget> on ConsumerState<T> {
  SpendingByCategoryData spendingOf(T card);

  late final _spendingLive = ValueNotifier<SpendingByCategoryData>(spendingOf(widget));

  @override
  void didUpdateWidget(covariant T oldWidget) {
    super.didUpdateWidget(oldWidget);
    // The sheet listening to this lives in another route: notifying it now,
    // in the middle of the build that delivered the new data, would mark it
    // dirty during build. Hand the data over once the frame is done.
    if (spendingOf(oldWidget) != spendingOf(widget)) {
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted) _spendingLive.value = spendingOf(widget);
      });
    }
  }

  @override
  void dispose() {
    _spendingLive.dispose();
    super.dispose();
  }

  /// Opens the rows [idsOf] picks from the spending data, titled [title],
  /// with the [extras] the same figure counts that are no transaction; or,
  /// with [groups], the groups' rows under each group. Nothing when there is
  /// nothing to list.
  Future<void> openRows(
    BuildContext context,
    List<int> Function(SpendingByCategoryData) idsOf, {
    required String title,
    required String locale,
    List<SheetRow> extras = const [],
    ValueListenable<List<SheetGroup>>? groups,
  }) async {
    if (groups == null && idsOf(spendingOf(widget)).isEmpty && extras.isEmpty) return;
    if (groups != null && groups.value.isEmpty) return;
    final ids = _MappedListenable(_spendingLive, idsOf);
    final offsets = _MappedListenable(_spendingLive, (d) => d.offsets);
    try {
      await showTransactionsSheet(
        context,
        ids: ids,
        title: title,
        locale: locale,
        offsets: offsets,
        extras: extras,
        groups: groups,
        extrasCurrency: spendingOf(widget).baseCurrency,
      );
    } finally {
      ids.dispose();
      offsets.dispose();
    }
  }
}

/// [source] seen through [map]: notifies whenever [source] does.
class _MappedListenable<S, T> extends ChangeNotifier implements ValueListenable<T> {
  final ValueListenable<S> source;
  final T Function(S) map;
  _MappedListenable(this.source, this.map) {
    source.addListener(notifyListeners);
  }
  @override
  T get value => map(source.value);
  @override
  void dispose() {
    source.removeListener(notifyListeners);
    super.dispose();
  }
}

/// A row of a sheet that is no transaction (an Income record, a buy of an
/// investment, a saving plan's step), as it moved, in the sheet's
/// `extrasCurrency`.
typedef SheetRow = ({String key, String title, DateTime day, double amount});

/// Rows of a sheet under what they are: [title] and [note] head them, with
/// [amount], what the group adds to the figure the sheet explains (in the
/// sheet's `extrasCurrency`).
typedef SheetGroup = ({String key, String title, String note, double amount, List<int> ids, List<SheetRow> extras});

/// A list of transactions, biggest first, in a sheet; tapping one swaps the
/// list for the classification wizard's card in the same sheet (no dialog
/// over the sheet). [ids] are the rows to list; when it changes (e.g. a row
/// re-classified out of a Sankey node) the list follows. With [offsets] (the
/// spending figures' links), a row shows what those figures count of it: an
/// expense net of its refunds, a refund for what is left of it. Without, the
/// amounts the rows moved, as an account's balance moved by them. [extras]
/// are rows the same figure counts that are no transaction (a payslip's
/// refund), in [extrasCurrency], listed among them. With [groups], the sheet
/// lists each group under its heading instead, following it as it changes.
Future<void> showTransactionsSheet(
  BuildContext context, {
  required ValueListenable<List<int>> ids,
  required String title,
  required String locale,
  ValueListenable<OffsetResolution>? offsets,
  List<SheetRow> extras = const [],
  ValueListenable<List<SheetGroup>>? groups,
  String extrasCurrency = '',
}) => showModalBottomSheet<void>(
  context: context,
  showDragHandle: true,
  isScrollControlled: true,
  builder: (_) => DraggableScrollableSheet(
    expand: false,
    initialChildSize: 0.6,
    builder: (ctx, controller) => _NodeTransactionsSheet(
      ids: ids,
      offsets: offsets,
      extras: extras,
      groups: groups,
      extrasCurrency: extrasCurrency,
      title: title,
      locale: locale,
      controller: controller,
    ),
  ),
);

/// A node's transactions, biggest first; tapping one swaps the list for the
/// classification wizard's card in the same sheet (no dialog over the
/// sheet). Back / Skip / Apply return to the list, which follows the ledger.
class _NodeTransactionsSheet extends ConsumerStatefulWidget {
  final ValueListenable<List<int>> ids;
  final ValueListenable<OffsetResolution>? offsets;
  final List<SheetRow> extras;
  final ValueListenable<List<SheetGroup>>? groups;
  final String extrasCurrency;
  final String title;
  final String locale;
  final ScrollController controller;
  const _NodeTransactionsSheet({
    required this.ids,
    this.offsets,
    this.extras = const [],
    this.groups,
    this.extrasCurrency = '',
    required this.title,
    required this.locale,
    required this.controller,
  });

  @override
  ConsumerState<_NodeTransactionsSheet> createState() => _NodeTransactionsSheetState();
}

class _NodeTransactionsSheetState extends ConsumerState<_NodeTransactionsSheet> {
  ClassificationContext? _classifying;
  int? _loadingId;

  Future<void> _open(Transaction t) async {
    setState(() => _loadingId = t.id);
    final ctx = await loadClassificationContext(ref, t.id);
    if (!mounted) return;
    setState(() {
      _loadingId = null;
      _classifying = ctx;
    });
  }

  void _back() => setState(() => _classifying = null);

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final c = _classifying;
    if (c != null) {
      return TransactionClassifyPane(
        target: c,
        title: widget.title,
        leading: IconButton(key: const Key('sankeySheetBack'), icon: const Icon(Icons.arrow_back), onPressed: _back),
        onDone: _back,
        controller: widget.controller,
      );
    }

    final txs = ref.watch(allTransactionsProvider).value ?? const <Transaction>[];
    return ListenableBuilder(
      listenable: Listenable.merge([widget.ids, ?widget.offsets, ?widget.groups]),
      builder: (context, _) {
        // What each row counts: an expense net of the refunds linked to it, a
        // refund for what is left of it — as every node counts them.
        final offsets = widget.offsets?.value ?? OffsetResolution.empty;
        double counted(Transaction t) => t.amount < 0 ? offsets.netOf(t) : offsets.residualOf(t);
        final byId = {for (final t in txs) t.id: t};
        // Exactly the rows asked for, with the extras, biggest first (|amount|
        // counted, in the row's own currency); newest, then id, break ties.
        List<({Transaction? tx, SheetRow? extra, double amount, DateTime day, String id})> rowsOf(Iterable<int> ids, List<SheetRow> extras) =>
            [
              for (final id in ids.toSet())
                if (byId[id] case final t?) (tx: t, extra: null, amount: counted(t), day: t.valueDate, id: '$id'),
              for (final e in extras) (tx: null, extra: e, amount: e.amount, day: e.day, id: e.key),
            ]..sort((a, b) {
              final c = b.amount.abs().compareTo(a.amount.abs());
              if (c != 0) return c;
              final d = b.day.compareTo(a.day);
              return d != 0 ? d : a.id.compareTo(b.id);
            });
        // A group's heading, then its rows; without groups, the rows alone.
        final groups = widget.groups?.value;
        final items = <Object>[
          if (groups == null) ...rowsOf(widget.ids.value, widget.extras) else for (final g in groups) ...[g, ...rowsOf(g.ids, g.extras)],
        ];
        final count = items.where((i) => i is! SheetGroup).length;
        final dateFmt = fmt.shortDateFormat(widget.locale);
        final amtFmt = fmt.amountFormat(widget.locale);
        final money = fmt.currencyFormat(widget.locale, currencySymbol(widget.extrasCurrency));
        final s = ref.watch(appStringsProvider);
        // The row's own amount, when its refunds make it count less.
        Widget subtitle(Transaction t) {
          final date = dateFmt.format(t.valueDate);
          if ((counted(t) * 100).round() == (t.amount * 100).round()) return Text(date);
          final whole = '${amtFmt.format(t.amount)} ${t.currency}';
          return PrivacySentence(
            '$date · ${t.amount < 0 ? s.beforeRefundsNote(privacySlot(0)) : s.refundNotUsedNote(privacySlot(0))}',
            figures: [whole],
            key: ValueKey('sankeyTxGross:${t.id}'),
          );
        }

        return Column(
          children: [
            Padding(
              padding: const EdgeInsets.fromLTRB(16, 0, 16, 8),
              child: Text('${widget.title} ($count)', style: theme.textTheme.titleMedium),
            ),
            Expanded(
              child: ListView.builder(
                controller: widget.controller,
                itemCount: items.length,
                itemBuilder: (_, i) {
                  final item = items[i];
                  if (item is SheetGroup) {
                    // Why its rows are here, and what they add: position size, masked.
                    return ListTile(
                      key: ValueKey(item.key),
                      tileColor: theme.colorScheme.surfaceContainerHighest,
                      title: Text(item.title, style: const TextStyle(fontWeight: FontWeight.w600)),
                      subtitle: Text(item.note),
                      trailing: PrivacyText(money.format(item.amount), style: const TextStyle(fontWeight: FontWeight.w600)),
                    );
                  }
                  final row = item as ({Transaction? tx, SheetRow? extra, double amount, DateTime day, String id});
                  final t = row.tx;
                  if (t == null) {
                    final e = row.extra!;
                    return ListTile(
                      key: ValueKey(e.key),
                      dense: true,
                      title: Text(e.title, maxLines: 1, overflow: TextOverflow.ellipsis),
                      subtitle: Text(dateFmt.format(e.day)),
                      trailing: PrivacyText('${amtFmt.format(e.amount)} ${widget.extrasCurrency}'),
                    );
                  }
                  return ListTile(
                    key: ValueKey('sankeyTx:${t.id}'),
                    dense: true,
                    title: Text(t.description, maxLines: 1, overflow: TextOverflow.ellipsis),
                    subtitle: subtitle(t),
                    trailing: _loadingId == t.id
                        ? const SizedBox(width: 16, height: 16, child: CircularProgressIndicator(strokeWidth: 2))
                        : PrivacyText('${amtFmt.format(counted(t))} ${t.currency}'),
                    onTap: _loadingId == null ? () => _open(t) : null,
                  );
                },
              ),
            ),
          ],
        );
      },
    );
  }
}
