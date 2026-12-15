part of 'providers.dart';

// ── Service providers ──

Provider<T> _dbService<T>(T Function(AppDatabase) ctor) => Provider<T>((ref) => ctor(ref.watch(databaseProvider)));

final intermediaryServiceProvider = _dbService(IntermediaryService.new);
final accountServiceProvider = _dbService(AccountService.new);
final assetServiceProvider = _dbService(AssetService.new);
final importServiceProvider = _dbService(ImportService.new);
final transactionServiceProvider = _dbService(TransactionService.new);
final assetEventServiceProvider = _dbService(AssetEventService.new);
final importConfigServiceProvider = _dbService(ImportConfigService.new);
final categoryServiceProvider = _dbService(CategoryService.new);
final ruleServiceProvider = _dbService(RuleService.new);
final ruleTransferServiceProvider = _dbService(RuleTransferService.new);
final transactionClassifierServiceProvider = _dbService(TransactionClassifierService.new);

final exchangeRateServiceProvider = Provider<ExchangeRateService>((ref) {
  final priceService = ref.watch(marketPriceServiceProvider);
  final provider = priceService is WebMarketDataService ? priceService : null;
  return ExchangeRateService(ref.watch(databaseProvider), providerService: provider);
});

// Both rebuild whenever the DB reloads (import, restore, wipe); the replaced
// instance must release its network client (and the market service its
// headless WebView and solve timers).
final marketPriceServiceProvider = Provider<MarketPriceService>((ref) {
  final db = ref.watch(databaseProvider);
  final service = WebMarketDataService(db);
  ref.onDispose(service.dispose);
  return service;
});

final compositionServiceProvider = Provider<CompositionService>((ref) {
  final priceService = ref.watch(marketPriceServiceProvider);
  final service = CompositionService(
    ref.watch(databaseProvider),
    providerService: priceService is WebMarketDataService ? priceService : null,
  );
  ref.onDispose(service.dispose);
  return service;
});

/// Compares this device's manual edits with the Drive backup and publishes
/// the result to [backupSyncStatusProvider]. Survives database reloads: it
/// follows each new database instead of being rebuilt with it.
final backupSyncControllerProvider = Provider<BackupSyncController>((ref) {
  final controller = BackupSyncController(
    drive: ref.watch(googleDriveSyncProvider),
    store: const SettingsSyncBaseStore(),
    database: () => ref.read(databaseProvider),
    publish: (status) => ref.read(backupSyncStatusProvider.notifier).state = status,
  );
  ref.listen(databaseProvider, (_, db) => controller.attach(db), fireImmediately: true);
  ref.onDispose(controller.dispose);
  return controller;
});

// Dashboard chart configuration is no longer DB-backed; see
// `lib/services/editable_charts_notifier.dart` and
// `lib/services/default_charts_loader.dart`.

// ── Buffer provider (shared with ExtraordinaryEvents for reimbursements) ──

final bufferServiceProvider = _dbService(BufferService.new);

// ── Extraordinary events (unified CAPEX + IncomeAdj replacement) ──

final extraordinaryEventServiceProvider = _dbService(ExtraordinaryEventService.new);

// ── Income providers ──

final incomeServiceProvider = _dbService(IncomeService.new);

/// The refunds linked to expenses.
final expenseOffsetServiceProvider = _dbService(ExpenseOffsetService.new);

// ── Pillar providers ──

final pillarServiceProvider = _dbService(PillarService.new);
final portfolioModelServiceProvider = _dbService(PortfolioModelService.new);
final portfolioRebalanceServiceProvider = Provider<PortfolioRebalanceService>((ref) {
  final db = ref.watch(databaseProvider);
  final priceService = ref.watch(marketPriceServiceProvider);
  return PortfolioRebalanceService(
    db,
    marketDataService: priceService is WebMarketDataService ? priceService : null,
  );
});
