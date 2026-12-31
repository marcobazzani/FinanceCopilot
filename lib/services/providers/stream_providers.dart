part of 'providers.dart';

// ── Reactive stream providers ──

final intermediariesProvider = StreamProvider<List<Intermediary>>((ref) {
  return ref.watch(intermediaryServiceProvider).watchAll();
});

final accountsProvider = StreamProvider<List<Account>>((ref) {
  return ref.watch(accountServiceProvider).watchAll();
});

final accountStatsProvider = StreamProvider<Map<int, AccountStats>>((ref) {
  final through = ref.watch(waybackDateProvider);
  return ref.watch(accountServiceProvider).watchStatsForAll(through: through);
});

final assetsProvider = StreamProvider<List<Asset>>((ref) {
  return ref.watch(assetServiceProvider).watchAll();
});

final activeAssetsProvider = StreamProvider<List<Asset>>((ref) {
  return ref.watch(assetServiceProvider).watchActive();
});

final pillarsProvider = StreamProvider<List<Pillar>>((ref) {
  return ref.watch(pillarServiceProvider).watchAll();
});

/// Only standard (partition-based) pillars.
final standardPillarsProvider = StreamProvider<List<Pillar>>((ref) {
  return ref
      .watch(pillarServiceProvider)
      .watchAll()
      .map(
        (list) => list.where((p) => p.kind == PillarKind.standard).toList(),
      );
});

/// Only virtual portfolios (overlap-based, no Objective).
final virtualPortfoliosProvider = StreamProvider<List<Pillar>>((ref) {
  return ref
      .watch(pillarServiceProvider)
      .watchAll()
      .map(
        (list) => list.where((p) => p.kind == PillarKind.virtual).toList(),
      );
});

final pillarAssetsProvider = StreamProvider<List<PillarAsset>>((ref) {
  return ref.watch(pillarServiceProvider).watchAllAssignments();
});

final portfolioModelsProvider = StreamProvider<List<PortfolioModel>>((ref) async* {
  final service = ref.watch(portfolioModelServiceProvider);
  await service.seedBuiltInModels();
  yield* service.watchAll();
});

final portfolioModelItemsProvider = StreamProvider.family<List<PortfolioModelItem>, String>((ref, modelId) {
  return ref.watch(portfolioModelServiceProvider).watchItems(modelId);
});

/// For one pillar: assetId → fraction of that asset's total holding.
final pillarFractionProvider = FutureProvider.family<Map<int, double>, String>((ref, pillarId) {
  ref.watch(pillarAssetsProvider);
  return ref.read(pillarServiceProvider).fractionsForPillar(pillarId);
});

final unassignedFractionProvider = FutureProvider<Map<int, double>>((ref) async {
  ref.watch(pillarAssetsProvider);
  final svc = ref.read(pillarServiceProvider);
  final assets = await ref.watch(activeAssetsProvider.future);
  final out = <int, double>{};
  for (final a in assets) {
    final total = await svc.totalQuantity(a.id);
    if (total > 0) {
      final unassigned = await svc.unassignedQty(a.id);
      out[a.id] = unassigned / total;
    }
  }
  return out;
});

/// Asset composition breakdowns (country / sector / holding weights from
/// the composition provider).
final assetCompositionsProvider = StreamProvider<Map<int, List<AssetComposition>>>((ref) {
  final db = ref.watch(databaseProvider);
  return (db.select(db.assetCompositions)).watch().map((rows) {
    final map = <int, List<AssetComposition>>{};
    for (final row in rows) {
      map.putIfAbsent(row.assetId, () => []).add(row);
    }
    return map;
  });
});

final assetStatsProvider = StreamProvider<Map<int, AssetStats>>((ref) {
  final through = ref.watch(waybackDateProvider);
  return ref.watch(assetServiceProvider).watchStatsForAll(through: through);
});

/// Transactions for a specific account (pass accountId as family parameter).
/// Released when no screen shows the account any more: one live query per
/// account opened would otherwise pile up for the whole session.
final accountTransactionsProvider = StreamProvider.autoDispose.family<List<Transaction>, int>((ref, accountId) {
  final through = ref.watch(waybackDateProvider);
  return ref.watch(transactionServiceProvider).watchByAccount(accountId, through: through);
});

/// All transactions across every account — feeds the read-only virtual
/// "All accounts" entry.
final allTransactionsProvider = StreamProvider<List<Transaction>>((ref) {
  final through = ref.watch(waybackDateProvider);
  return ref.watch(transactionServiceProvider).watchAll(through: through);
});

// ── Transaction categorization ──

/// Active (non-archived) categories in display order.
final categoriesProvider = StreamProvider<List<Category>>((ref) {
  return ref.watch(categoryServiceProvider).watchAll();
});

/// Every category including archived ones (management screen, label lookup
/// for rows still pointing at an archived category).
final allCategoriesProvider = StreamProvider<List<Category>>((ref) {
  return ref.watch(categoryServiceProvider).watchAll(includeArchived: true);
});

/// Categories by id — includes archived so existing rows always resolve.
final categoriesByIdProvider = Provider<Map<int, Category>>((ref) {
  final list = ref.watch(allCategoriesProvider).value ?? const <Category>[];
  return {for (final c in list) c.id: c};
});

/// Rules in evaluation order.
final categorizationRulesProvider = StreamProvider<List<AutoCategorizationRule>>((ref) {
  return ref.watch(ruleServiceProvider).watchAll();
});

/// For each active rule, the transactions it would classify now (see
/// [TransactionClassifierService.coverageOf]); a rule missing from the map
/// classifies none. Kept only while the rules list shows it.
final ruleCoverageProvider = StreamProvider.autoDispose<Map<int, int>>((ref) {
  final rules = ref.watch(categorizationRulesProvider).value;
  if (rules == null) return const Stream.empty();
  final active = RuleSet.active(rules);
  return ref.watch(transactionClassifierServiceProvider).watchLedger().map((l) => TransactionClassifierService.coverageOf(l, active));
});

/// Every category the user has actually used, most recently used first:
/// categories targeted by a rule (newest rule first), then categories set
/// directly on transactions. Unbounded by design — "used at least once" is
/// the whole criterion.
final usedCategoryIdsProvider = StreamProvider<List<int>>((ref) {
  final db = ref.watch(databaseProvider);
  return db
      .customSelect(
        'SELECT category_id AS id, MAX(last_used) AS last_used FROM ('
        '  SELECT category_id, created_at AS last_used FROM auto_categorization_rules'
        '  UNION ALL'
        '  SELECT category_id, 0 AS last_used FROM transactions WHERE category_id IS NOT NULL'
        ') GROUP BY category_id ORDER BY last_used DESC, id',
        readsFrom: {db.autoCategorizationRules, db.transactions},
      )
      .watch()
      .map((rows) => rows.map((r) => r.read<int>('id')).toList());
});

/// Classification progress measured in base-currency money (rows without an
/// FX rate excluded and counted); family key = accountId (null = whole ledger).
final classificationProgressProvider = StreamProvider.family<ClassificationProgress, int?>((ref, accountId) async* {
  // Watched before the await: a dependency first read after it would be
  // read on a ref the await may have outlived.
  final rateService = ref.watch(exchangeRateServiceProvider);
  final classifier = ref.watch(transactionClassifierServiceProvider);
  final base = await ref.watch(baseCurrencyProvider.future);
  final rates = CachedRateResolver(rateService, base);
  yield* classifier.watchProgress(accountId: accountId, rate: rates.getRate, baseCurrency: base);
});

/// Uncategorized merchant groups, the ones worth the most money first;
/// family key = accountId. Only the wizard shows them: released when it
/// closes, instead of re-grouping the whole ledger on every write for the
/// rest of the session.
final uncategorizedGroupsProvider = StreamProvider.autoDispose.family<List<MerchantGroup>, int?>((ref, accountId) async* {
  final rateService = ref.watch(exchangeRateServiceProvider);
  final classifier = ref.watch(transactionClassifierServiceProvider);
  final base = await ref.watch(baseCurrencyProvider.future);
  final rates = CachedRateResolver(rateService, base);
  yield* classifier.watchUncategorizedGroups(accountId: accountId, rate: rates.getRate, baseCurrency: base);
});

/// Structural ledger roles (transfer / no-op / adjustment / cancelled) for
/// every explained row. Rows in this map never take part in categorization.
final ledgerRolesProvider = StreamProvider<Map<int, LedgerRole>>((ref) {
  return ref.watch(transactionClassifierServiceProvider).watchLedger().map((l) => l.roles);
});

/// Every refund linked to an expense, and the income records links pay
/// expenses back with: what resolving them takes.
final expenseOffsetInputsProvider = StreamProvider<OffsetInputs>((ref) {
  return ref.watch(expenseOffsetServiceProvider).watchInputs();
});

/// The whole ledger as the classifier reads it: the rows it explains and the
/// refunds linked to expenses that apply (each expense net of what came back
/// for it), from one read — what spending and the yearly figures count,
/// never one from a read and the other from the next.
final ledgerSnapshotProvider = StreamProvider<LedgerSnapshot>((ref) {
  return ref.watch(transactionClassifierServiceProvider).watchLedger();
});

/// The whole ledger resolved once and labelled in the UI language: the rows
/// the ledger explains, what an event calls each row it accounts for, and
/// the synthetic saving rows ([resolveLedger]). Every ledger reads it, one
/// account's too: whether a row is an adjustment depends on the other
/// accounts' rows (a transfer's other leg), so it is never resolved on one
/// account's rows.
final ledgerResolutionProvider = FutureProvider<LedgerResolution>((ref) => _resolveLedgerOf(ref));

/// [ledgerResolutionProvider] as if the refund link [linkId] were gone: what
/// relinking that refund picks its expenses against, what the link holds
/// free again on both of its sides.
final ledgerResolutionWithoutLinkProvider = FutureProvider.autoDispose.family<LedgerResolution, int>(
  (ref, linkId) => _resolveLedgerOf(ref, withoutLink: linkId),
);

Future<LedgerResolution> _resolveLedgerOf(Ref ref, {int? withoutLink}) async {
  // Watched before the await: a dependency first read after it would be read
  // on a ref the await may have outlived.
  final s = ref.watch(appStringsProvider);
  final (transactions, adjustments, offsets) = await (
    ref.watch(allTransactionsProvider.future),
    ref.watch(adjustmentInputsProvider.future),
    ref.watch(expenseOffsetInputsProvider.future),
  ).wait;
  return resolveLedger(
    transactions: transactions,
    adjustments: adjustments,
    offsets: withoutLink == null
        ? offsets
        : OffsetInputs(
            links: [
              for (final l in offsets.links)
                if (l.id != withoutLink) l,
            ],
            incomes: offsets.incomes,
          ),
    adjustedLabel: s.adjustedForLabel,
    reimbLabel: s.reimbForLabel,
    savingForLabel: s.savingForLabel,
    financedLabel: s.financedForLabel,
  );
}

/// Set when rules changed since the last classifier run — the management
/// screen shows a "reclassify" reminder until the user runs it.
final rulesDirtyProvider = StateProvider<bool>((ref) => false);

/// Asset events for a specific asset (pass assetId as family parameter).
/// Released when nothing shows the asset any more (see
/// [accountTransactionsProvider]).
final assetEventsProvider = StreamProvider.autoDispose.family<List<AssetEvent>, int>((ref, assetId) {
  final through = ref.watch(waybackDateProvider);
  return ref.watch(assetEventServiceProvider).watchByAsset(assetId, through: through);
});

/// Loads `assets/default_charts.json` and expands the categories against
/// the live accounts / assets / events. The charts every user starts from:
/// what Reset to Defaults brings back and what a role chart is restored from.
/// What the dashboard shows is [configuredChartsProvider]: these, unless a
/// configuration was saved from the chart editor.
final defaultChartsLoadedProvider = FutureProvider<List<DashboardChart>>((ref) async {
  // All three watched up front, so they load side by side rather than each
  // waiting for the one before (a failed load still fails the charts).
  final accounts = ref.watch(accountsProvider.future);
  final assets = ref.watch(activeAssetsProvider.future);
  final events = ref.watch(extraordinaryEventsProvider.future);
  return const DefaultChartsLoader().load(
    activeAccounts: (await accounts).where((a) => a.isActive).toList(),
    activeAssets: await assets,
    activeEvents: await events,
  );
});

/// The charts the dashboard starts from: the configuration saved from the
/// chart editor ([kSavedChartsKey]) when there is one, expanded against the
/// live accounts / assets / events like the defaults, else the default charts.
/// A saved configuration that cannot be read is logged and the defaults apply.
///
/// The saved row is read when this loads, not watched: saving updates what the
/// editor holds itself, and rebuilding the editor under the person editing
/// would renumber its charts.
final configuredChartsProvider = FutureProvider<List<DashboardChart>>((ref) async {
  final db = ref.watch(databaseProvider);
  final defaults = ref.watch(defaultChartsLoadedProvider.future);
  final accounts = ref.watch(accountsProvider.future);
  final assets = ref.watch(activeAssetsProvider.future);
  final events = ref.watch(extraordinaryEventsProvider.future);
  final saved = await (db.select(db.appConfigs)..where((c) => c.key.equals(kSavedChartsKey))).getSingleOrNull();
  // Awaited either way: a configuration is only ready once the defaults the
  // editor resets to are.
  final fallback = await defaults;
  if (saved == null) return fallback;
  try {
    return const DefaultChartsLoader().parse(
      saved.value,
      activeAccounts: (await accounts).where((a) => a.isActive).toList(),
      activeAssets: await assets,
      activeEvents: await events,
    );
  } catch (e, st) {
    _log.warning('The saved charts cannot be read: the default charts apply', e, st);
    return fallback;
  }
});

/// The charts on screen and under edit: the saved configuration (or the
/// defaults) with the edits made since it loaded. Rebuilt from it when the
/// accounts, assets or events it is expanded against change, and by a restore
/// from backup. `pristine` is the default charts, the target of Reset to
/// Defaults; `saved` is the configuration in force, which the screen updates
/// when it saves (Save) or forgets it (a reset).
final editableChartsProvider = StateNotifierProvider<EditableChartsNotifier, EditableChartsState>((ref) {
  final configured = ref.watch(configuredChartsProvider).value;
  final defaults = ref.watch(defaultChartsLoadedProvider).value;
  final ready = configured != null && defaults != null;
  return EditableChartsNotifier(
    EditableChartsState(
      charts: ready ? List.of(configured) : const [],
      pristine: ready ? List.of(defaults) : const [],
      saved: ready ? List.of(configured) : const [],
    ),
  );
});

/// Dashboard charts source: the editor's working copy while the editor is
/// on; otherwise the charts in force — the saved configuration, or the
/// defaults. Edits not saved show only in the editor. The Health and Cash
/// Flow tabs read their role charts from it too.
final dashboardChartsProvider = Provider<List<DashboardChart>>((ref) {
  final editor = ref.watch(editableChartsProvider);
  return ref.watch(debugChartsProvider) ? editor.charts : editor.saved;
});

/// True when the editor is on and its working set differs from the default
/// charts: there is a configuration to export as the new defaults. Drives the
/// dirty dot on the Export FAB.
final chartsDirtyProvider = Provider<bool>((ref) {
  if (!ref.watch(debugChartsProvider)) return false;
  return ref.watch(editableChartsProvider).isDirty;
});

/// True when the editor is on and holds edits that are not saved: what a
/// restart would lose. Drives the dirty dot on the Save FAB.
final unsavedChartsProvider = Provider<bool>((ref) {
  if (!ref.watch(debugChartsProvider)) return false;
  return ref.watch(editableChartsProvider).hasUnsavedChanges;
});

// ── Buffer transactions (reimbursements; shared across events) ──

final bufferTransactionsProvider = StreamProvider.family<List<BufferTransaction>, int>((ref, bufferId) {
  final through = ref.watch(waybackDateProvider);
  return ref.watch(bufferServiceProvider).watchByBuffer(bufferId, through: through);
});

// ── Extraordinary events stream providers ──

final extraordinaryEventsProvider = StreamProvider<List<ExtraordinaryEvent>>((ref) {
  final through = ref.watch(waybackDateProvider);
  return ref.watch(extraordinaryEventServiceProvider).watchAll(through: through);
});

final extraordinaryEventProvider = StreamProvider.family<ExtraordinaryEvent, int>((ref, id) {
  return ref.watch(extraordinaryEventServiceProvider).watchById(id);
});

final extraordinaryEventEntriesProvider = StreamProvider.family<List<ExtraordinaryEventEntry>, int>((ref, eventId) {
  final through = ref.watch(waybackDateProvider);
  return ref.watch(extraordinaryEventServiceProvider).watchEntries(eventId, through: through);
});

final extraordinaryEventStatsProvider = StreamProvider<Map<int, ExtraordinaryEventStats>>((ref) {
  final through = ref.watch(waybackDateProvider);
  return ref.watch(extraordinaryEventServiceProvider).watchStatsForAll(through: through);
});

/// Aggregated adjustment inputs for the read-only All-Accounts view:
/// active events + their entries + buffer reimbursements, grouped by event id.
///
/// Driven by [ExtraordinaryEventService.watchAdjustmentRevision] so it rebuilds
/// on writes to the events, entries, AND buffer-transactions tables. It
/// previously keyed off `extraordinaryEventsProvider` alone, which is a select
/// over `extraordinary_events`; adding an entry — exactly what "mark as
/// adjustment" does — never re-emitted, so the ledger badge and the day/month
/// totals exclusion stayed stale until the app was restarted.
///
/// A `StreamProvider` rather than a `FutureProvider`: `AsyncValue` is identical
/// across both, so consumers reading `.value` need no change.
final adjustmentInputsProvider = StreamProvider<AdjustmentInputs>((ref) {
  final through = ref.watch(waybackDateProvider);
  final service = ref.watch(extraordinaryEventServiceProvider);
  return service.watchAdjustmentRevision().asyncMap((_) => service.getAdjustmentInputs(through: through));
});

// ── Income stream providers ──

final incomesProvider = StreamProvider<List<Income>>((ref) {
  final through = ref.watch(waybackDateProvider);
  return ref.watch(incomeServiceProvider).watchAll(through: through);
});
