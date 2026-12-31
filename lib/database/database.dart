import 'dart:io';

import 'package:drift/drift.dart';
import 'package:drift/native.dart';
import 'package:flutter/foundation.dart' show visibleForTesting;
import 'package:path/path.dart' as p;
import 'package:path_provider/path_provider.dart';
import 'package:sqlite3/sqlite3.dart';

import '../services/import/stored_import_data.dart';
import '../utils/logger.dart';
import 'category_seeds.dart';
import 'db_file_name.dart';
import 'edit_log.dart';
import 'manual_edit_tracker.dart';
import 'tables.dart';

part 'database.g.dart';

final _log = getLogger('Database');

/// Thrown when [AppDatabase.mergeFromAttachedDb] is asked to merge a backup
/// whose drift schema version does not match this app's. A column-intersection
/// copy across schema versions would silently drop or mis-fill columns, so the
/// merge is refused outright.
class SchemaVersionMismatchException implements Exception {
  const SchemaVersionMismatchException({
    required this.localVersion,
    required this.remoteVersion,
  });

  /// This app's drift schema version.
  final int localVersion;

  /// The backup file's drift schema version.
  final int remoteVersion;

  @override
  String toString() =>
      'SchemaVersionMismatchException(local: $localVersion, '
      'remote: $remoteVersion)';
}

@DriftDatabase(
  tables: [
    Intermediaries,
    Accounts,
    Categories,
    Transactions,
    AutoCategorizationRules,
    Assets,
    AssetEvents,
    AssetSnapshots,
    Buffers,
    BufferTransactions,
    MarketPrices,
    ExchangeRates,
    HealthReimbursements,
    AppConfigs,
    ImportConfigs,
    Incomes,
    AssetCompositions,
    ExtraordinaryEvents,
    ExtraordinaryEventEntries,
    PortfolioModels,
    PortfolioModelItems,
    Pillars,
    PillarAssets,
    ExpenseOffsets,
  ],
)
class AppDatabase extends _$AppDatabase {
  AppDatabase() : this._tracked(ManualEditTracker());

  AppDatabase._tracked(ManualEditTracker tracker) : manualEdits = tracker, super(_openConnection().interceptWith(tracker));

  /// Open a database at a specific file path.
  AppDatabase.withPath(String path) : manualEdits = null, super(_openAtPath(path));

  /// For testing: inject a custom executor, optionally with [manualEdits]
  /// tracking like the app's own database.
  AppDatabase.forTesting(QueryExecutor e, {this.manualEdits}) : super(manualEdits == null ? e : e.interceptWith(manualEdits));

  /// Records manual edits on this database (see [ManualEditTracker]); null
  /// when it is not tracked.
  final ManualEditTracker? manualEdits;

  /// When the data was last edited by hand (see [ManualEditTracker]), or null
  /// when it never was since tracking began.
  Future<String?> lastManualEdit() async =>
      (await (select(appConfigs)..where((c) => c.key.equals(kLastManualEditKey))).getSingleOrNull())?.value;

  /// What was edited by hand (see [ManualEditTracker]); empty when nothing
  /// was since tracking began.
  Future<EditLog> manualEditLog() async =>
      EditLog.decode((await (select(appConfigs)..where((c) => c.key.equals(kManualEditLogKey))).getSingleOrNull())?.value);

  /// The manual-edit stamp, edit log and drift schema version of the database
  /// file at [path] (a backup snapshot), read straight from the file.
  static ({String? lastManualEdit, EditLog editLog, int schemaVersion}) readSnapshotFacts(String path) {
    final raw = sqlite3.open(path, mode: OpenMode.readOnly);
    try {
      String? config(String key) {
        final rows = raw.select('SELECT value FROM app_configs WHERE key = ?', [key]);
        return rows.isEmpty ? null : rows.first['value'] as String?;
      }

      return (lastManualEdit: config(kLastManualEditKey), editLog: EditLog.decode(config(kManualEditLogKey)), schemaVersion: raw.userVersion);
    } finally {
      raw.close();
    }
  }

  /// Returns the DB file reference without opening or creating it.
  static Future<File> dbFile() async {
    final dir = await getApplicationSupportDirectory();
    return File(p.join(dir.path, dbFileName));
  }

  /// Deletes the database [file] and its journal, once its database is closed.
  /// The connection lives on a background isolate, which can still be letting
  /// go of the file for a moment after [close] has returned, and Windows
  /// refuses to delete a file that is open: a refused delete is tried again
  /// until [patience] has passed. A journal left behind would be replayed onto
  /// the next database of that name.
  static Future<void> deleteFile(File file, {Duration patience = const Duration(seconds: 3)}) async {
    final deadline = DateTime.now().add(patience);
    for (final path in [
      file.path,
      for (final sidecar in const ['-journal', '-wal', '-shm']) '${file.path}$sidecar',
    ]) {
      final target = File(path);
      while (true) {
        try {
          if (target.existsSync()) target.deleteSync();
          break;
        } on FileSystemException {
          if (DateTime.now().isAfter(deadline)) rethrow;
          await Future<void>.delayed(const Duration(milliseconds: 100));
        }
      }
    }
  }

  @override
  int get schemaVersion => 51;

  @override
  MigrationStrategy get migration => MigrationStrategy(
    onCreate: (Migrator m) async {
      _log.info('Creating database schema (v$schemaVersion)');
      await m.createAll();
      await _createIndexes();
      await _seedAppConfig();
      await seedDefaultCategories();
      await _writeCategorySeedVersion();
      _log.info('Database schema created and seeded');
    },
    onUpgrade: (Migrator m, int from, int to) async {
      _log.info('Upgrading database from v$from to v$to');
      if (from < 2) {
        await m.createTable(importConfigs);
      }
      if (from < 3) {
        await customStatement('ALTER TABLE accounts ADD COLUMN sort_order INTEGER NOT NULL DEFAULT 0');
        await customStatement('UPDATE accounts SET sort_order = id');
      }
      if (from < 5) {
        await customStatement('ALTER TABLE assets ADD COLUMN sort_order INTEGER NOT NULL DEFAULT 0');
        await customStatement('UPDATE assets SET sort_order = id');
      }
      if (from < 6) {
        await customStatement("ALTER TABLE depreciation_schedules ADD COLUMN step_frequency TEXT NOT NULL DEFAULT 'monthly'");
        await customStatement(
          'CREATE INDEX IF NOT EXISTS idx_depreciation_entries_schedule_date '
          'ON depreciation_entries(schedule_id, date ASC)',
        );
      }
      if (from < 7) {
        await customStatement('ALTER TABLE depreciation_schedules ADD COLUMN expense_date INTEGER NULL');
      }
      if (from < 8) {
        await customStatement('ALTER TABLE assets ADD COLUMN yahoo_ticker TEXT NULL');
      }
      if (from < 9) {
        await customStatement(
          "INSERT OR IGNORE INTO app_configs (key, value, description) "
          "VALUES ('ALPHA_VANTAGE_API_KEY', '', 'Alpha Vantage API key (free: alphavantage.co/support/#api-key)')",
        );
        await customStatement(
          "INSERT OR IGNORE INTO app_configs (key, value, description) "
          "VALUES ('MARKET_PRICE_PROVIDER', 'alphavantage', 'Market price data provider: alphavantage or yahoo')",
        );
      }
      if (from < 10) {
        await customStatement(
          "INSERT OR IGNORE INTO app_configs (key, value, description) "
          "VALUES ('GOOGLE_SHEETS_ID', '', 'Google Sheets spreadsheet ID for market price data')",
        );
      }
      if (from < 11) {
        await customStatement(
          "INSERT OR IGNORE INTO app_configs (key, value, description) "
          "VALUES ('PRICE_PROVIDER', 'investing', 'Price data provider: investing or googlesheets')",
        );
      }
      if (from < 12) {
        // Drop unused tables
        await customStatement('DROP TABLE IF EXISTS portfolio_models');
        await customStatement('DROP TABLE IF EXISTS portfolio_assets');
        await customStatement('DROP TABLE IF EXISTS portfolios');
        await customStatement('DROP TABLE IF EXISTS daily_snapshots');
        await customStatement('DROP TABLE IF EXISTS performance_summaries');
        await customStatement('DROP TABLE IF EXISTS calendar_days');
      }
      if (from < 13) {
        // dashboardCharts table was created here historically; v32
        // drops it again (chart config now lives in JSON asset).
      }
      if (from < 14) {
        // Legacy tables (income_adjustments, income_adjustment_expenses)
        // were introduced here and dropped in v28. Users upgrading from
        // pre-v14 straight to >=v28 never had data in them — we skip
        // creating them since the schema no longer defines the classes.
      }
      if (from < 15) {
        await m.createTable(incomes);
      }
      if (from < 16) {
        await customStatement(
          "INSERT OR IGNORE INTO app_configs (key, value, description) "
          "VALUES ('LOCALE', '', 'Display locale (empty = system default)')",
        );
      }
      if (from < 17) {
        await customStatement('ALTER TABLE dashboard_charts ADD COLUMN source_chart_ids TEXT');
      }
      if (from < 18) {
        if (!await _hasColumn('dashboard_charts', 'widget_type')) {
          await customStatement("ALTER TABLE dashboard_charts ADD COLUMN widget_type TEXT NOT NULL DEFAULT 'chart'");
          await customStatement('UPDATE dashboard_charts SET sort_order = sort_order + 1');
          await customStatement(
            "INSERT INTO dashboard_charts (title, widget_type, sort_order, series_json) "
            "VALUES ('Price Changes', 'price_changes', 0, '[]')",
          );
        }
      }
      if (from < 19) {
        if (!await _tableExists('asset_compositions')) {
          await m.createTable(assetCompositions);
        }
      }
      if (from < 20) {
        if (!await _hasColumn('incomes', 'type')) {
          await customStatement(
            "ALTER TABLE incomes ADD COLUMN type TEXT NOT NULL DEFAULT 'income'",
          );
          await customStatement(
            "UPDATE incomes SET type = 'refund' WHERE LOWER(description) LIKE '%rimborso%'",
          );
        }
        if (await _hasColumn('incomes', 'description')) {
          await customStatement(
            'ALTER TABLE incomes DROP COLUMN description',
          );
        }
      }
      if (from < 21) {
        if (!await _hasColumn('assets', 'instrument_type')) {
          await customStatement(
            "ALTER TABLE assets ADD COLUMN instrument_type TEXT NOT NULL DEFAULT 'etf'",
          );
          await customStatement(
            "ALTER TABLE assets ADD COLUMN asset_class TEXT NOT NULL DEFAULT 'equity'",
          );
          const migration = {
            'stock': ('stock', 'equity'),
            'stockEtf': ('etf', 'equity'),
            'bondEtf': ('etf', 'fixedIncome'),
            'commEtf': ('etf', 'commodities'),
            'goldEtc': ('etc', 'commodities'),
            'monEtf': ('etf', 'moneyMarket'),
            'crypto': ('crypto', 'crypto'),
            'cash': ('cash', 'cash'),
            'pension': ('pension', 'multiAsset'),
            'deposit': ('deposit', 'cash'),
            'realEstate': ('realEstate', 'realEstate'),
            'alternative': ('alternative', 'alternative'),
            'liability': ('liability', 'fixedIncome'),
          };
          for (final entry in migration.entries) {
            await customStatement(
              "UPDATE assets SET instrument_type = '${entry.value.$1}', "
              "asset_class = '${entry.value.$2}' "
              "WHERE asset_type = '${entry.key}'",
            );
          }
        }
      }
      if (from < 22) {
        if (!await _tableExists('intermediaries')) {
          await customStatement(
            'CREATE TABLE intermediaries ('
            'id INTEGER PRIMARY KEY AUTOINCREMENT, '
            'name TEXT NOT NULL, '
            'sort_order INTEGER NOT NULL DEFAULT 0, '
            "created_at INTEGER NOT NULL DEFAULT (CAST(strftime('%s', CURRENT_TIMESTAMP) AS INTEGER)), "
            "updated_at INTEGER NOT NULL DEFAULT (CAST(strftime('%s', CURRENT_TIMESTAMP) AS INTEGER))"
            ')',
          );
        }
        if (!await _hasColumn('accounts', 'intermediary_id')) {
          await customStatement(
            'ALTER TABLE accounts ADD COLUMN intermediary_id INTEGER REFERENCES intermediaries(id)',
          );
        }
        if (!await _hasColumn('assets', 'intermediary_id')) {
          await customStatement(
            'ALTER TABLE assets ADD COLUMN intermediary_id INTEGER REFERENCES intermediaries(id)',
          );
        }
        // Create intermediaries from existing account institutions
        await customStatement(
          "INSERT OR IGNORE INTO intermediaries (name) "
          "SELECT DISTINCT institution FROM accounts "
          "WHERE institution != '' AND institution IS NOT NULL",
        );
        // Link accounts to their intermediary
        await customStatement(
          'UPDATE accounts SET intermediary_id = ('
          '  SELECT id FROM intermediaries WHERE intermediaries.name = accounts.institution'
          ") WHERE institution != '' AND institution IS NOT NULL AND intermediary_id IS NULL",
        );
        _log.info('Migration 22: intermediaries table created, accounts linked');
      }
      if (from < 23) {
        // Drop unused event types — only buy/sell/revalue are supported
        final deleted = await customUpdate(
          "DELETE FROM asset_events WHERE type NOT IN ('buy', 'sell', 'revalue')",
          updates: {assetEvents},
        );
        _log.info('Migration 23: removed $deleted legacy event type records');
      }
      if (from < 24) {
        // Add value_date to asset_events and incomes (default = date)
        if (!await _hasColumn('asset_events', 'value_date')) {
          await customStatement(
            'ALTER TABLE asset_events ADD COLUMN value_date INTEGER NOT NULL DEFAULT 0',
          );
          await customStatement('UPDATE asset_events SET value_date = date');
        }
        if (!await _hasColumn('incomes', 'value_date')) {
          await customStatement(
            'ALTER TABLE incomes ADD COLUMN value_date INTEGER NOT NULL DEFAULT 0',
          );
          await customStatement('UPDATE incomes SET value_date = date');
        }
        _log.info('Migration 24: added value_date to asset_events and incomes');
      }
      if (from < 25) {
        await customStatement(
          "INSERT OR REPLACE INTO app_configs (key, value) "
          "VALUES ('PENDING_BALANCE_RECALC', '1')",
        );
        _log.info('Migration 25: flagged balance recalculation');
      }
      if (from < 26) {
        // Drop ghost columns left over from removed bank-import feature.
        // These columns no longer exist in the schema (tables.dart) but
        // persist in databases created before they were removed.
        if (await _hasColumn('accounts', 'bank_account_id')) {
          await customStatement('ALTER TABLE accounts DROP COLUMN bank_account_id');
        }
        if (await _hasColumn('accounts', 'bank_session_id')) {
          await customStatement('ALTER TABLE accounts DROP COLUMN bank_session_id');
        }
        _log.info('Migration 26: dropped ghost columns from accounts');
      }
      if (from < 27) {
        // Unify DepreciationSchedules + IncomeAdjustments into ExtraordinaryEvents.
        // Phase 1 migration: create new tables + backfill. Old tables kept
        // read-only until v28 cleanup.
        await m.createTable(extraordinaryEvents);
        await m.createTable(extraordinaryEventEntries);

        // Backfill CAPEX schedules → outflow/spread events (preserve IDs).
        await customStatement('''
              INSERT INTO extraordinary_events
                (id, name, direction, treatment, total_amount, currency, event_date,
                 transaction_id, step_frequency, spread_start, spread_end, buffer_id,
                 is_active, created_at, updated_at)
              SELECT
                id, asset_name, 'outflow', 'spread', total_amount, currency,
                COALESCE(expense_date, start_date),
                transaction_id, step_frequency, start_date, end_date, buffer_id,
                is_active, created_at, updated_at
              FROM depreciation_schedules
            ''');

        // Backfill CAPEX entries → scheduled entries (negate amount).
        await customStatement('''
              INSERT INTO extraordinary_event_entries
                (event_id, date, amount, entry_kind, cumulative, remaining)
              SELECT schedule_id, date, -amount, 'scheduled', cumulative, remaining
              FROM depreciation_entries
            ''');

        // Backfill IncomeAdjustments → inflow/instant events (fresh IDs).
        final oldIas = await customSelect(
          'SELECT id, name, total_amount, currency, income_date, is_active, created_at '
          'FROM income_adjustments',
        ).get();
        final idMap = <int, int>{};
        for (final row in oldIas) {
          final oldId = row.read<int>('id');
          final insertResult = await customInsert(
            'INSERT INTO extraordinary_events '
            '(name, direction, treatment, total_amount, currency, event_date, '
            ' is_active, created_at, updated_at) '
            'VALUES (?, ?, ?, ?, ?, ?, ?, ?, ?)',
            variables: [
              Variable.withString(row.read<String>('name')),
              Variable.withString('inflow'),
              Variable.withString('instant'),
              Variable.withReal(row.read<double>('total_amount')),
              Variable.withString(row.read<String>('currency')),
              Variable.withDateTime(row.read<DateTime>('income_date')),
              Variable.withBool(row.read<bool>('is_active')),
              Variable.withDateTime(row.read<DateTime>('created_at')),
              Variable.withDateTime(row.read<DateTime>('created_at')),
            ],
          );
          idMap[oldId] = insertResult;
        }

        // Backfill IncomeAdjustmentExpenses → manual entries (positive amount).
        for (final entry in idMap.entries) {
          await customStatement(
            'INSERT INTO extraordinary_event_entries '
            '(event_id, date, amount, entry_kind, description, created_at) '
            'SELECT ?, date, amount, ?, description, created_at '
            'FROM income_adjustment_expenses WHERE adjustment_id = ?',
            [
              entry.value,
              'manual',
              entry.key,
            ],
          );
        }

        // NB: zero-amount inflow events (e.g. credit-line buckets)
        // are left as inflow/instant. Reclassifying them to outflow would
        // shift their chart contribution from the incomeAdj series
        // (excluded from the Cash line) into the adjustment series
        // (included in Cash), producing a spurious Cash-line jump.

        _log.info('Migration 27: created ExtraordinaryEvents, backfilled ${idMap.length + 1} events');
      }
      if (from < 28) {
        // Cleanup: drop the legacy tables whose data was backfilled in v27,
        // rename buffers.linked_depreciation_id -> linked_event_id (the
        // stored IDs match since v27 preserved CAPEX schedule IDs), and
        // drop the long-unused transactions.depreciation_id column.
        await customStatement('PRAGMA foreign_keys = OFF');
        try {
          // Drop child tables before parents (FK order).
          await customStatement('DROP TABLE IF EXISTS depreciation_entries');
          await customStatement('DROP TABLE IF EXISTS depreciation_schedules');
          await customStatement('DROP TABLE IF EXISTS income_adjustment_expenses');
          await customStatement('DROP TABLE IF EXISTS income_adjustments');

          // Rename Buffers FK column. SQLite ≥3.25 supports RENAME COLUMN.
          if (await _hasColumn('buffers', 'linked_depreciation_id')) {
            await customStatement('ALTER TABLE buffers RENAME COLUMN linked_depreciation_id TO linked_event_id');
          }

          // Drop the unused Transactions.depreciation_id column.
          if (await _hasColumn('transactions', 'depreciation_id')) {
            await customStatement('ALTER TABLE transactions DROP COLUMN depreciation_id');
          }
        } finally {
          await customStatement('PRAGMA foreign_keys = ON');
        }
        _log.info(
          'Migration 28: dropped legacy CAPEX/IncomeAdj tables, '
          'renamed buffers FK, dropped transactions.depreciation_id',
        );
      }
      if (from < 29) {
        // Every asset must now have an intermediary. Any asset currently
        // without one is moved to a "Default" intermediary created on the
        // fly (or reused if it already exists).
        final orphanCount = (await customSelect(
          'SELECT COUNT(*) AS c FROM assets WHERE intermediary_id IS NULL',
        ).getSingle()).read<int>('c');

        if (orphanCount > 0) {
          // Find or create the Default intermediary.
          final existing = await customSelect(
            "SELECT id FROM intermediaries WHERE name = 'Default' LIMIT 1",
          ).getSingleOrNull();
          int defaultId;
          if (existing != null) {
            defaultId = existing.read<int>('id');
          } else {
            await customStatement(
              "INSERT INTO intermediaries (name) VALUES ('Default')",
            );
            defaultId = (await customSelect(
              "SELECT id FROM intermediaries WHERE name = 'Default' LIMIT 1",
            ).getSingle()).read<int>('id');
          }
          await customStatement(
            'UPDATE assets SET intermediary_id = ? WHERE intermediary_id IS NULL',
            [defaultId],
          );
          _log.info('Migration 29: moved $orphanCount orphan assets to Default intermediary (id=$defaultId)');
        } else {
          _log.info('Migration 29: no orphan assets to backfill');
        }
      }
      if (from < 30) {
        // Per-source number-format locale for imports. NULL means
        // "Auto — use the app's configured locale at import time".
        if (!await _hasColumn('import_configs', 'number_locale')) {
          await customStatement(
            'ALTER TABLE import_configs ADD COLUMN number_locale TEXT',
          );
        }
        if (!await _hasColumn('intermediaries', 'default_import_locale')) {
          await customStatement(
            'ALTER TABLE intermediaries ADD COLUMN default_import_locale TEXT',
          );
        }
        _log.info('Migration 30: added number_locale columns');
      }
      if (from < 31) {
        // Ephemeral inflow adjustments — line-of-credit money. Routed
        // to Cash (negated) but never to Saving.
        if (!await _hasColumn('extraordinary_events', 'is_ephemeral')) {
          await customStatement(
            'ALTER TABLE extraordinary_events '
            'ADD COLUMN is_ephemeral INTEGER NOT NULL DEFAULT 0',
          );
        }
        _log.info('Migration 31: added extraordinary_events.is_ephemeral');
      }
      if (from < 32) {
        // Chart configuration moved to assets/default_charts.json. The
        // dashboard_charts table is no longer used; drop it (and its
        // generated row data) entirely.
        await customStatement('DROP TABLE IF EXISTS dashboard_charts');
        _log.info('Migration 32: dropped dashboard_charts table');
      }
      if (from < 33) {
        // Backfill: every existing revalue event becomes a market_prices
        // row, so manual assets render in every dashboard, allocation,
        // health KPI, and chart consumer the same way priced assets do.
        // close_price = revalue.amount / qty_at_value_date so a later
        // buy/sell can't retroactively shift the implied per-unit price.
        // Must stay in sync with resyncRevaluePricesForAsset in
        // asset_event_service.dart.
        await customStatement(
          "INSERT OR REPLACE INTO market_prices (asset_id, date, close_price, currency) "
          "SELECT e.asset_id, e.value_date, e.amount / qty.q, "
          "       COALESCE((SELECT a.currency FROM assets a WHERE a.id = e.asset_id), 'EUR') "
          "FROM asset_events e "
          "JOIN ("
          "  SELECT rev.id, "
          "         (SELECT SUM(CASE WHEN sub.type = 'buy' THEN COALESCE(sub.quantity, 0) "
          "                          WHEN sub.type = 'sell' THEN -COALESCE(sub.quantity, 0) "
          "                          ELSE 0 END) "
          "          FROM asset_events sub "
          "          WHERE sub.asset_id = rev.asset_id "
          "          AND sub.value_date <= rev.value_date) AS q "
          "  FROM asset_events rev "
          "  WHERE rev.type = 'revalue'"
          ") qty ON qty.id = e.id "
          "WHERE e.type = 'revalue' AND qty.q > 0",
        );
        _log.info('Migration 33: backfilled market_prices from revalue events');
      }
      if (from < 34) {
        // Add `asset_id` column to incomes so pension-contribution
        // rows can be linked back to their source pension fund. The
        // column is nullable; existing rows leave it NULL.
        if (!await _hasColumn('incomes', 'asset_id')) {
          await customStatement(
            'ALTER TABLE incomes ADD COLUMN asset_id INTEGER REFERENCES assets(id)',
          );
          _log.info('Migration 34: added asset_id column to incomes');
        }
      }
      if (from < 35) {
        // valuationMethod was wrongly defaulted to eventDriven for every
        // newly-created asset. Promote any asset with a ticker or ISIN
        // (i.e., a public price source exists) to marketPrice. Assets
        // with neither — genuinely manual revaluation funds — stay as is.
        await customStatement(
          "UPDATE assets SET valuation_method='marketPrice' "
          "WHERE valuation_method='eventDriven' "
          "AND ((ticker IS NOT NULL AND ticker <> '') "
          "  OR (isin IS NOT NULL AND isin <> ''))",
        );
        _log.info('Migration 35: promoted eventDriven assets with public source to marketPrice');
      }
      if (from < 36) {
        if (!await _tableExists('pillars')) {
          await m.createTable(pillars);
        }
        if (!await _tableExists('pillar_assets')) {
          await m.createTable(pillarAssets);
        }
        _log.info('Migration 36: created pillars + pillar_assets');
      }
      if (from < 37) {
        if (await _hasColumn('pillars', 'reference_portfolio')) {
          await customStatement(
            'ALTER TABLE pillars DROP COLUMN reference_portfolio',
          );
          _log.info('Migration 37: dropped pillars.reference_portfolio');
        }
      }
      if (from < 38) {
        if (await _hasColumn('pillars', 'emoji')) {
          await customStatement(
            'ALTER TABLE pillars DROP COLUMN emoji',
          );
          _log.info('Migration 38: dropped pillars.emoji');
        }
      }
      if (from < 39) {
        // Drop the never-read legacy price-provider column of assets
        // (carry-over from a long-removed provider integration) and the
        // unused registered_events table + RegisteredEventType enum.
        // (Cache-key + asset.exchange normalisation deferred to v40 —
        // v39's own UPDATE was clobbered by an earlier rename pass.)
        if (await _hasColumn('assets', 'yahoo_ticker')) {
          await customStatement('ALTER TABLE assets DROP COLUMN yahoo_ticker');
        }
        await customStatement('DROP TABLE IF EXISTS registered_events');
        _log.info('Migration 39: dropped the legacy price-provider column, registered_events');
      }
      if (from < 40) {
        // (a) Rename the legacy cache keys of app_configs to their
        //     PROVIDER_* names using INSERT-OR-IGNORE then DELETE so we
        //     survive the partial state v39 left behind (where some
        //     PROVIDER_* rows already exist alongside their legacy
        //     counterparts). The PROVIDER_* row wins; the legacy key gets
        //     cleaned up.
        // (b) Heal stored description text that still mentions the
        //     external provider by name (cosmetic, but eliminates a
        //     grep hit on a fresh-from-old-DB install).
        // (c) Normalise assets.exchange to canonical English provider
        //     names (e.g. 'MIL'→'Milan', 'NYQ'→'NYSE'). Same heal
        //     applied to PROVIDER_*_<exchange> cache-key suffixes so
        //     the asset row and the cache key continue to agree.
        await customStatement(
          "INSERT OR IGNORE INTO app_configs (key, value, description) "
          "SELECT 'PROVIDER_CID_' || SUBSTR(key, LENGTH('INVESTING_CID_') + 1), value, "
          "       REPLACE(description, 'Investing.com', 'provider') "
          "FROM app_configs WHERE key LIKE 'INVESTING_CID_%'",
        );
        await customStatement(
          "INSERT OR IGNORE INTO app_configs (key, value, description) "
          "SELECT 'PROVIDER_URL_' || SUBSTR(key, LENGTH('INVESTING_URL_') + 1), value, "
          "       REPLACE(description, 'Investing.com', 'provider') "
          "FROM app_configs WHERE key LIKE 'INVESTING_URL_%'",
        );
        await customStatement(
          "INSERT OR IGNORE INTO app_configs (key, value, description) "
          "SELECT 'PROVIDER_FX_CID_' || SUBSTR(key, LENGTH('INVESTING_FX_CID_') + 1), value, "
          "       REPLACE(description, 'Investing.com', 'provider') "
          "FROM app_configs WHERE key LIKE 'INVESTING_FX_CID_%'",
        );
        await customStatement("DELETE FROM app_configs WHERE key LIKE 'INVESTING_%'");

        // (b) cosmetic heal of any remaining provider mentions in description
        await customStatement(
          "UPDATE app_configs SET description = REPLACE(description, 'Investing.com', 'provider') "
          "WHERE description LIKE '%Investing.com%'",
        );

        // (c) normalise asset.exchange + cache-key suffixes via the
        //     legacy-alias map (codes + Italian variants → canonical
        //     English name).
        const aliases = {
          'MIL': 'Milan',
          'NYQ': 'NYSE',
          'NMS': 'NASDAQ',
          'NYS': 'NYSE',
          'ASE': 'AMEX',
          'XETRA': 'Xetra',
          'FRA': 'Frankfurt',
          'LON': 'London',
          'AMS': 'Amsterdam',
          'PAR': 'Paris',
          'BRU': 'Brussels',
          'LIS': 'Lisbon',
          'SIX': 'Switzerland',
          'TSE': 'Toronto',
          'HKG': 'Hong Kong',
          'TYO': 'Tokyo',
          'Milano': 'Milan',
          'Londra': 'London',
          'Francoforte': 'Frankfurt',
          'Parigi': 'Paris',
          'Bruxelles': 'Brussels',
          'Lisbona': 'Lisbon',
          'Svizzera': 'Switzerland',
        };
        for (final entry in aliases.entries) {
          final from_ = entry.key;
          final to = entry.value;
          await customStatement(
            'UPDATE assets SET exchange = ? WHERE exchange = ?',
            [to, from_],
          );
          // Cache-key suffix rename. Using INSERT OR IGNORE + DELETE
          // again so a row with the canonical suffix wins if both forms
          // happen to coexist.
          for (final prefix in const ['PROVIDER_CID_', 'PROVIDER_URL_']) {
            await customStatement(
              "INSERT OR IGNORE INTO app_configs (key, value, description) "
              "SELECT REPLACE(key, ?, ?), value, description "
              "FROM app_configs WHERE key LIKE ? AND key LIKE ?",
              ['_$from_', '_$to', '$prefix%', '%_$from_'],
            );
            await customStatement(
              "DELETE FROM app_configs WHERE key LIKE ? AND key LIKE ?",
              ['$prefix%', '%_$from_'],
            );
          }
        }
        _log.info(
          'Migration 40: legacy cache keys renamed to PROVIDER_*; '
          'asset.exchange + cache-key suffixes normalised to canonical names',
        );
      }
      if (from < 41) {
        if (!await _tableExists('portfolio_models')) {
          await m.createTable(portfolioModels);
        }
        if (!await _tableExists('portfolio_model_items')) {
          await m.createTable(portfolioModelItems);
        }
        if (!await _hasColumn('pillars', 'portfolio_model_id')) {
          await customStatement(
            'ALTER TABLE pillars ADD COLUMN portfolio_model_id TEXT '
            'REFERENCES portfolio_models(id) ON DELETE SET NULL',
          );
        }
        _log.info('Migration 41: created portfolio models and linked pillars');
      }
      if (from < 42) {
        if (!await _hasColumn('assets', 'include_in_savings') && await _hasColumn('assets', 'include_in_net_worth')) {
          await customStatement(
            'ALTER TABLE assets RENAME COLUMN include_in_net_worth TO include_in_savings',
          );
        }
        _log.info('Migration 42: renamed assets.include_in_net_worth to include_in_savings');
      }
      if (from < 43) {
        if (!await _hasColumn('portfolio_model_items', 'preferred_ticker')) {
          await customStatement(
            'ALTER TABLE portfolio_model_items ADD COLUMN preferred_ticker TEXT',
          );
        }
        if (!await _hasColumn('portfolio_model_items', 'preferred_exchange')) {
          await customStatement(
            'ALTER TABLE portfolio_model_items ADD COLUMN preferred_exchange TEXT',
          );
        }
        _log.info('Migration 43: added preferred listing metadata to portfolio model items');
      }
      if (from < 44) {
        // Import configs gain scope columns so asset-event (by intermediary /
        // by single asset) and income imports can persist their mapping,
        // alongside the original account-scoped transaction configs.
        // account_id must also become NULLABLE. See _rebuildImportConfigs.
        await _ensureImportConfigsScoped();
        _log.info('Migration 44: scoped import_configs');
      }
      if (from < 45) {
        // v44 originally shipped a broken migration that left account_id
        // NOT NULL (ALTER ADD COLUMN can't relax it), so asset/income configs
        // failed to insert. Repair any DB that took that path by rebuilding
        // the table with a nullable account_id. No-op when already correct.
        await _ensureImportConfigsScoped();
        _log.info('Migration 45: ensured import_configs.account_id is nullable');
      }
      if (from < 46) {
        // 'balance' was removed from ValuationMethod (it had a UI label but no
        // implemented behavior). Any asset stored as 'balance' falls back to
        // the default market-price valuation.
        await customStatement("UPDATE assets SET valuation_method = 'marketPrice' WHERE valuation_method = 'balance'");
        _log.info("Migration 46: converted any 'balance' valuation assets to 'marketPrice'");
      }
      if (from < 47) {
        // Retro-fix transactions that were imported under a 'filtered' balance
        // config: rows whose filter-column value is NOT in the config's
        // include set never moved the balance, but were stored status=settled
        // (the importer only set status from an explicit status-column mapping,
        // which these sources don't have). Mark them cancelled. Status-only —
        // balance_after is intentionally NOT touched (it is already correct).
        await _migrateCancelledFromFilteredConfigs();
      }
      if (from < 48) {
        if (!await _hasColumn('pillars', 'kind')) {
          await customStatement(
            "ALTER TABLE pillars ADD COLUMN kind TEXT NOT NULL DEFAULT 'standard'",
          );
        }
        _log.info('Migration 48: added pillars.kind (default standard)');
      }
      if (from < 49) {
        // asset_events.exchange_rate is "units of event currency per one base
        // currency", but carried no record of WHICH base it was quoted
        // against — so switching base currency silently reused rates that
        // belonged to the old base. Existing rows are left NULL, which reads
        // as "quoted against the current base": correct, because a base
        // change is exactly what stamps the outgoing base onto them.
        if (!await _hasColumn('asset_events', 'exchange_rate_base')) {
          await customStatement('ALTER TABLE asset_events ADD COLUMN exchange_rate_base TEXT NULL');
        }
        _log.info('Migration 49: added asset_events.exchange_rate_base');
      }
      if (from < 50) {
        // Transaction categorization. Categories/Transactions.category_id/
        // auto_categorization_rules existed since v1 but were never used;
        // extend them and seed the default category list (categories only —
        // classification is always driven by user-defined rules).
        if (!await _hasColumn('categories', 'key')) {
          await customStatement('ALTER TABLE categories ADD COLUMN key TEXT NULL');
        }
        if (!await _hasColumn('categories', 'is_archived')) {
          await customStatement('ALTER TABLE categories ADD COLUMN is_archived INTEGER NOT NULL DEFAULT 0');
        }
        if (!await _hasColumn('categories', 'sort_order')) {
          await customStatement('ALTER TABLE categories ADD COLUMN sort_order INTEGER NOT NULL DEFAULT 0');
        }
        if (!await _hasColumn('transactions', 'merchant_key')) {
          await customStatement('ALTER TABLE transactions ADD COLUMN merchant_key TEXT NULL');
        }
        if (!await _hasColumn('transactions', 'counterparty')) {
          await customStatement('ALTER TABLE transactions ADD COLUMN counterparty TEXT NULL');
        }
        if (!await _hasColumn('transactions', 'entry_kind')) {
          await customStatement('ALTER TABLE transactions ADD COLUMN entry_kind TEXT NULL');
        }
        if (!await _hasColumn('auto_categorization_rules', 'match_type')) {
          await customStatement(
            "ALTER TABLE auto_categorization_rules ADD COLUMN match_type TEXT NOT NULL DEFAULT 'merchantKey'",
          );
        }
        if (!await _hasColumn('auto_categorization_rules', 'account_id')) {
          await customStatement('ALTER TABLE auto_categorization_rules ADD COLUMN account_id INTEGER NULL');
        }
        if (!await _hasColumn('auto_categorization_rules', 'direction')) {
          await customStatement(
            "ALTER TABLE auto_categorization_rules ADD COLUMN direction TEXT NOT NULL DEFAULT 'any'",
          );
        }
        if (!await _hasColumn('auto_categorization_rules', 'amount_min')) {
          await customStatement('ALTER TABLE auto_categorization_rules ADD COLUMN amount_min REAL NULL');
        }
        if (!await _hasColumn('auto_categorization_rules', 'amount_max')) {
          await customStatement('ALTER TABLE auto_categorization_rules ADD COLUMN amount_max REAL NULL');
        }
        await seedDefaultCategories();
        _log.info('Migration 50: transaction categorization columns + default categories');
      }
      if (from < 51) {
        // The parts of expenses paid back by an inflow or by a payslip's
        // refund: a new table, nothing to fill. A handful of rows, read
        // whole: no index.
        if (!await _tableExists('expense_offsets')) {
          await m.createTable(expenseOffsets);
        }
        _log.info('Migration 51: expense_offsets');
      }
      await _createIndexes();
    },
    beforeOpen: (details) async {
      await _purgeOrphanedTransactions();
      await _purgeOrphanedExpenseOffsets();
      await _seedNewDefaultCategories();
    },
  );

  /// Purge transactions whose account_id no longer exists in the accounts table.
  ///
  /// This can accumulate from past import bugs or repeated re-imports under
  /// different account IDs. Safe to run on every startup — a foreign-key
  /// violation would be far more expensive to diagnose than this DELETE.
  ///
  /// When rows are actually removed, the freed pages are reclaimed with a
  /// `VACUUM` so the file shrinks. VACUUM cannot run inside a transaction, so
  /// it is issued here in `beforeOpen` (which is not transactional) and only
  /// when there is something to reclaim — a clean startup does no extra work.
  Future<void> _purgeOrphanedTransactions() async {
    final deleted = await customUpdate(
      'DELETE FROM transactions WHERE account_id NOT IN (SELECT id FROM accounts)',
      updates: {transactions},
      updateKind: UpdateKind.delete,
    );
    if (deleted > 0) {
      _log.warning('Purged $deleted orphaned transaction(s) with no matching account');
      try {
        await customStatement('VACUUM');
        _log.info('VACUUM reclaimed space after purging orphaned transactions');
      } catch (e) {
        // VACUUM is best-effort cleanup — never block startup if it fails
        // (e.g. another connection holds a lock).
        _log.warning('VACUUM after orphan purge failed (harmless): $e');
      }
    }
  }

  /// Purge the expense offsets one of whose sides no longer exists: the
  /// services delete a link with its transaction or income record, this
  /// catches any path that did not (the links are no foreign keys the
  /// database enforces).
  Future<void> _purgeOrphanedExpenseOffsets() async {
    final deleted = await customUpdate(
      'DELETE FROM expense_offsets WHERE expense_id NOT IN (SELECT id FROM transactions) '
      'OR (refund_transaction_id IS NOT NULL AND refund_transaction_id NOT IN (SELECT id FROM transactions)) '
      'OR (income_id IS NOT NULL AND income_id NOT IN (SELECT id FROM incomes))',
      updates: {expenseOffsets},
      updateKind: UpdateKind.delete,
    );
    if (deleted > 0) _log.warning('Purged $deleted expense offset(s) whose transaction or income record is gone');
  }

  /// Migration 47: mark transactions cancelled when they were imported under a
  /// `filtered` balance config and their filter-column value is NOT in the
  /// config's include set. These rows never moved the balance but were stored
  /// status=settled. Status-only — `balance_after` is left untouched.
  ///
  /// Deterministic: uses exact set membership against the saved
  /// `__balanceFilterInclude`, never phrase/regex matching. Idempotent.
  @visibleForTesting
  Future<void> runMigrateCancelledFromFilteredConfigs() => _migrateCancelledFromFilteredConfigs();

  Future<void> _migrateCancelledFromFilteredConfigs() async {
    // Read transaction-scoped import configs.
    final configRows = await customSelect(
      "SELECT account_id, mappings_json FROM import_configs "
      "WHERE account_id IS NOT NULL AND scope = 'transaction'",
    ).get();

    var totalFlipped = 0;
    for (final cfg in configRows) {
      final accountId = cfg.read<int>('account_id');
      // Unreadable settings (logged): skip rather than guess.
      final balance = SavedImportMappings.decode(cfg.read<String>('mappings_json')).balance;
      if (balance == null || balance.mode != BalanceMode.filtered) continue;
      final filterColumn = balance.filterColumn;
      if (filterColumn == null || filterColumn.isEmpty) continue;

      // Empty include set means "include everything" (mirrors the importer);
      // nothing to cancel.
      final include = balance.filterInclude;
      if (include.isEmpty) continue;

      // For each settled transaction on this account, read its filter value
      // from raw_metadata and flip to cancelled when not in the include set.
      final txRows = await customSelect(
        "SELECT id, raw_metadata FROM transactions "
        "WHERE account_id = ? AND status = 'settled' AND raw_metadata IS NOT NULL",
        variables: [Variable.withInt(accountId)],
      ).get();

      final toCancel = <int>[];
      for (final t in txRows) {
        final meta = decodeRawMetadata(t.read<String>('raw_metadata'));
        if (meta == null) continue; // no parseable metadata — leave untouched (no guessing)
        if (!meta.containsKey(filterColumn)) continue;
        final value = (meta[filterColumn] ?? '').toString().trim();
        if (!include.contains(value)) {
          toCancel.add(t.read<int>('id'));
        }
      }

      for (final id in toCancel) {
        await customUpdate(
          "UPDATE transactions SET status = 'cancelled' WHERE id = ?",
          variables: [Variable.withInt(id)],
          updates: {transactions},
          updateKind: UpdateKind.update,
        );
      }
      totalFlipped += toCancel.length;
    }
    if (totalFlipped > 0) {
      _log.info('Migration 47: marked $totalFlipped transaction(s) cancelled from filtered import configs');
    }
  }

  /// Ensure `import_configs` has the scoped shape: nullable account_id plus
  /// intermediary_id / asset_id / scope. Idempotent — rebuilds the table only
  /// when account_id is still NOT NULL, otherwise just adds missing columns.
  /// SQLite can't relax NOT NULL via ALTER, so the rebuild uses the
  /// create-new → copy → drop → rename dance.
  Future<void> _ensureImportConfigsScoped() async {
    final needsRebuild = await _columnIsNotNull('import_configs', 'account_id');
    if (needsRebuild) {
      await customStatement('PRAGMA foreign_keys = OFF');
      try {
        await customStatement('DROP TABLE IF EXISTS import_configs_new');
        await customStatement('''
          CREATE TABLE import_configs_new (
            id INTEGER NOT NULL PRIMARY KEY AUTOINCREMENT,
            account_id INTEGER REFERENCES accounts (id),
            intermediary_id INTEGER REFERENCES intermediaries (id),
            asset_id INTEGER REFERENCES assets (id),
            scope TEXT NOT NULL DEFAULT 'transaction',
            skip_rows INTEGER NOT NULL DEFAULT 0,
            mappings_json TEXT NOT NULL DEFAULT '{}',
            formula_json TEXT NOT NULL DEFAULT '[]',
            hash_columns_json TEXT NOT NULL DEFAULT '[]',
            number_locale TEXT,
            updated_at INTEGER NOT NULL DEFAULT (strftime('%s', 'now'))
          )
        ''');
        // Copy preserving scope/intermediary_id/asset_id when those columns
        // already exist (broken-v44 DBs have them), else default scope.
        final hasScope = await _hasColumn('import_configs', 'scope');
        if (hasScope) {
          await customStatement('''
            INSERT INTO import_configs_new
              (id, account_id, intermediary_id, asset_id, scope, skip_rows, mappings_json, formula_json, hash_columns_json, number_locale, updated_at)
            SELECT id, account_id, intermediary_id, asset_id,
                   COALESCE(scope, 'transaction'), skip_rows, mappings_json, formula_json, hash_columns_json, number_locale, updated_at
            FROM import_configs
          ''');
        } else {
          await customStatement('''
            INSERT INTO import_configs_new
              (id, account_id, scope, skip_rows, mappings_json, formula_json, hash_columns_json, number_locale, updated_at)
            SELECT id, account_id, 'transaction', skip_rows, mappings_json, formula_json, hash_columns_json, number_locale, updated_at
            FROM import_configs
          ''');
        }
        await customStatement('DROP TABLE import_configs');
        await customStatement('ALTER TABLE import_configs_new RENAME TO import_configs');
      } finally {
        await customStatement('PRAGMA foreign_keys = ON');
      }
    } else {
      if (!await _hasColumn('import_configs', 'intermediary_id')) {
        await customStatement('ALTER TABLE import_configs ADD COLUMN intermediary_id INTEGER');
      }
      if (!await _hasColumn('import_configs', 'asset_id')) {
        await customStatement('ALTER TABLE import_configs ADD COLUMN asset_id INTEGER');
      }
      if (!await _hasColumn('import_configs', 'scope')) {
        await customStatement("ALTER TABLE import_configs ADD COLUMN scope TEXT NOT NULL DEFAULT 'transaction'");
      }
    }
  }

  /// True when [column] of [table] is declared NOT NULL.
  Future<bool> _columnIsNotNull(String table, String column) async {
    final rows = await customSelect('PRAGMA table_info($table)').get();
    for (final r in rows) {
      if (r.read<String>('name') == column) {
        return r.read<int>('notnull') == 1;
      }
    }
    return false;
  }

  Future<bool> _hasColumn(String table, String column) async {
    final rows = await customSelect('PRAGMA table_info($table)').get();
    return rows.any((r) => r.read<String>('name') == column);
  }

  Future<bool> _tableExists(String table) async {
    final row = await customSelect(
      "SELECT COUNT(*) AS cnt FROM sqlite_master WHERE type='table' AND name=?",
      variables: [Variable.withString(table)],
    ).getSingle();
    return row.read<int>('cnt') > 0;
  }

  /// The indexes of the current schema. An upgrade creates them after its
  /// last step, never in a step: they index tables and columns a later step
  /// may be the one to add.
  Future<void> _createIndexes() async {
    await customStatement(
      'CREATE INDEX IF NOT EXISTS idx_transactions_account_date_id '
      'ON transactions(account_id, operation_date DESC, id DESC)',
    );
    await customStatement(
      'CREATE INDEX IF NOT EXISTS idx_event_entries_event_date '
      'ON extraordinary_event_entries(event_id, date ASC)',
    );
    await customStatement(
      'CREATE INDEX IF NOT EXISTS idx_asset_events_asset_date '
      'ON asset_events(asset_id, date ASC)',
    );
    await customStatement(
      'CREATE INDEX IF NOT EXISTS idx_asset_compositions_asset_id '
      'ON asset_compositions(asset_id)',
    );
    await customStatement(
      'CREATE INDEX IF NOT EXISTS idx_market_prices_asset_date '
      'ON market_prices(asset_id, date DESC)',
    );
    await customStatement(
      'CREATE INDEX IF NOT EXISTS idx_buffer_transactions_buffer_id '
      'ON buffer_transactions(buffer_id)',
    );
    await customStatement(
      'CREATE INDEX IF NOT EXISTS idx_pillar_assets_asset '
      'ON pillar_assets(asset_id)',
    );
    await customStatement(
      'CREATE INDEX IF NOT EXISTS idx_portfolio_model_items_model '
      'ON portfolio_model_items(model_id)',
    );
    await customStatement(
      'CREATE INDEX IF NOT EXISTS idx_pillars_portfolio_model '
      'ON pillars(portfolio_model_id)',
    );
    await customStatement(
      'CREATE INDEX IF NOT EXISTS idx_transactions_merchant_key '
      'ON transactions(merchant_key)',
    );
    await customStatement(
      'CREATE INDEX IF NOT EXISTS idx_transactions_category '
      'ON transactions(category_id)',
    );
  }

  /// Insert the default categories that are not present yet (matched by
  /// [Categories.key]). Idempotent: safe on fresh DBs, on upgrade, and as a
  /// "restore defaults" action. Never touches user-created rows.
  ///
  /// [sinceAfter] restricts the pass to seeds introduced after that seed-set
  /// version, so a startup top-up only adds genuinely new defaults.
  Future<int> seedDefaultCategories({int sinceAfter = 0}) async {
    final existing = await (select(categories)..where((c) => c.key.isNotNull())).get();
    final present = existing.map((c) => c.key).toSet();
    var inserted = 0;
    for (var i = 0; i < defaultCategorySeeds.length; i++) {
      final seed = defaultCategorySeeds[i];
      if (seed.since <= sinceAfter || present.contains(seed.key)) continue;
      await into(categories).insert(
        CategoriesCompanion.insert(
          // Fallback display name when no l10n bundle is at hand (tests,
          // raw SQL). The UI always resolves the localized name via `key`.
          name: seed.key,
          type: seed.type,
          key: Value(seed.key),
          icon: Value(seed.icon),
          color: Value(seed.color),
          isEssential: Value(seed.isEssential),
          sortOrder: Value(i),
        ),
      );
      inserted++;
    }
    return inserted;
  }

  /// Startup top-up: add defaults introduced since the seed-set version this
  /// DB last saw. Defaults the user deleted earlier are NOT re-added.
  Future<void> _seedNewDefaultCategories() async {
    final row = await (select(appConfigs)..where((c) => c.key.equals(kCategorySeedVersionKey))).getSingleOrNull();
    // DBs created before versioning (v50) carry the full v1 seed set.
    final stored = int.tryParse(row?.value ?? '') ?? 1;
    if (stored >= kCategorySeedVersion) return;
    final n = await seedDefaultCategories(sinceAfter: stored);
    await _writeCategorySeedVersion();
    _log.info('Category seed top-up: v$stored → v$kCategorySeedVersion, added $n');
  }

  Future<void> _writeCategorySeedVersion() => into(appConfigs).insertOnConflictUpdate(
    AppConfigsCompanion.insert(
      key: kCategorySeedVersionKey,
      value: kCategorySeedVersion.toString(),
      description: const Value('Version of the default category set already seeded'),
    ),
  );

  /// Seed default AppConfig values from MoneyHistory Graph row 3455.
  Future<void> _seedAppConfig() async {
    final defaults = {
      'RT_SMA_WINDOW': ('365', 'Moving average window for total savings (days)'),
      'EXPENSE_SMA_WINDOW': ('365', 'Moving average window for expenses (days)'),
      'RAL_WINDOW': ('365', 'Window for annualised salary computation (days)'),
      'VOL_WINDOW': ('7', 'Window for volatility computation (days)'),
      'NET_PL_SMA_WINDOW': ('1530', 'Moving average window for net P/L (days)'),
      'TAX_RATE': ('0.26', 'Default Italian capital gains tax rate'),
      'SWR': ('0.0275', 'Safe withdrawal rate'),
      'BASE_CURRENCY': ('EUR', 'Base currency for all calculations'),
      'DEFAULT_DEPRECIATION_METHOD': ('LINEAR', 'Default depreciation method'),
      'LOCALE': ('', 'Display locale (empty = system default)'),
    };

    for (final entry in defaults.entries) {
      await into(appConfigs).insert(
        AppConfigsCompanion.insert(
          key: entry.key,
          value: entry.value.$1,
          description: Value(entry.value.$2),
        ),
      );
    }
  }

  /// Merge the contents of an external SQLite backup file at [tmpPath] into
  /// this database via `ATTACH DATABASE`.
  ///
  /// For every user table in the backup: DELETE FROM main + INSERT FROM
  /// SELECT (column intersection). The whole copy runs in one transaction —
  /// it either fully succeeds or rolls back leaving local data untouched.
  /// This avoids the Windows file-lock problem (no close, no file swap).
  ///
  /// Throws [SchemaVersionMismatchException] when the backup's drift schema
  /// version differs from this app's — a column-intersection copy across
  /// schema versions would silently drop or mis-fill columns.
  Future<void> mergeFromAttachedDb(String tmpPath) async {
    // Escape single quotes in the path for SQL string literal safety.
    final sqlPath = tmpPath.replaceAll("'", "''");
    await customStatement("ATTACH DATABASE '$sqlPath' AS src");
    try {
      // Schema-version gate: a backup from a different app version has a
      // different table shape; copying it by column intersection would
      // silently drop or mis-fill columns. Refuse instead of corrupting.
      final remoteVersion = (await customSelect('PRAGMA src.user_version').getSingle()).read<int>('user_version');
      if (remoteVersion != schemaVersion) {
        throw SchemaVersionMismatchException(
          localVersion: schemaVersion,
          remoteVersion: remoteVersion,
        );
      }

      // Discover user tables in the source DB. Exclude SQLite's schema table
      // and Android's auto-generated metadata table, but we DO want
      // `sqlite_sequence` so AUTOINCREMENT counters stay in sync — otherwise
      // the next insert locally could reuse an ID already present in the
      // data we just copied.
      final rows = await customSelect(
        "SELECT name FROM src.sqlite_master "
        "WHERE type='table' "
        "AND name NOT LIKE 'sqlite_stat%' "
        "AND name NOT IN ('sqlite_master', 'sqlite_temp_master', 'android_metadata')",
      ).get();
      final tables = rows.map((r) => r.read<String>('name')).toList();
      _log.info('mergeFromAttachedDb: copying ${tables.length} tables from $tmpPath');

      await transaction(() async {
        // FK constraints would fire during intermediate states while we wipe
        // and repopulate tables. Disable them for the duration of the copy —
        // we trust the remote DB is internally consistent.
        await customStatement('PRAGMA defer_foreign_keys = ON');
        for (final table in tables) {
          try {
            // Use column intersection so schema differences (extra columns in
            // either the source or target) don't cause INSERT failures.
            final srcCols = (await customSelect('PRAGMA src.table_info("$table")').get()).map((r) => r.read<String>('name')).toSet();
            final dstCols = (await customSelect('PRAGMA main.table_info("$table")').get()).map((r) => r.read<String>('name')).toSet();
            final common = srcCols.intersection(dstCols);
            if (common.isEmpty) {
              _log.warning('mergeFromAttachedDb: no common columns for $table, skipping');
              continue;
            }
            final cols = common.map((c) => '"$c"').join(', ');
            await customStatement('DELETE FROM main."$table"');
            await customStatement(
              'INSERT INTO main."$table" ($cols) SELECT $cols FROM src."$table"',
            );
          } catch (e) {
            _log.warning('mergeFromAttachedDb: failed to copy table $table: $e');
            rethrow;
          }
        }
      });
      notifyUpdates({
        for (final table in tables)
          if (table != 'sqlite_sequence') TableUpdate(table),
      });
      _log.info('mergeFromAttachedDb: merge committed');
    } finally {
      try {
        await customStatement('DETACH DATABASE src');
      } catch (e) {
        _log.warning('mergeFromAttachedDb: DETACH failed (harmless): $e');
      }
    }
  }

  /// Create a transactionally-consistent, standalone snapshot of this
  /// database at [destinationPath] using SQLite's `VACUUM INTO`.
  ///
  /// Unlike copying the live `.db` file byte-for-byte, this is safe to run
  /// while other connections (background price sync, the app's own writes)
  /// are reading/writing: SQLite guarantees the output is a complete,
  /// self-consistent copy as of the moment the statement runs. A raw file
  /// copy cannot make that guarantee for either journal mode — a commit
  /// landing mid-copy can hand back a file whose pages span two different
  /// database states, silently corrupting the exported/backed-up copy
  /// while leaving the live database untouched.
  ///
  /// `VACUUM INTO` refuses to overwrite an existing file, so
  /// [destinationPath] must not already exist; [snapshotToTempFile] picks
  /// a fresh path for callers that don't need a specific destination.
  Future<void> vacuumInto(String destinationPath) async {
    final escaped = destinationPath.replaceAll("'", "''");
    await customStatement("VACUUM INTO '$escaped'");
  }

  /// Snapshot this database (see [vacuumInto]) to a fresh file in the
  /// system temp directory and return its path. Callers are responsible
  /// for deleting the file once they're done with it (export/upload).
  Future<String> snapshotToTempFile() async {
    final dir = await _tempDirectory();
    final path = p.join(
      dir.path,
      'financecopilot_snapshot_${DateTime.now().microsecondsSinceEpoch}.db',
    );
    await vacuumInto(path);
    return path;
  }
}

/// The app's temp directory, created when missing. path_provider only
/// returns the path; the OS may purge it at any time (macOS empties
/// `Library/Caches` under disk pressure), and SQLite cannot create a file —
/// a `VACUUM INTO` snapshot, its own temp files — in a directory that is
/// gone.
Future<Directory> _tempDirectory() async {
  final dir = await getTemporaryDirectory();
  if (!await dir.exists()) {
    _log.info('Creating temp directory: ${dir.path}');
    await dir.create(recursive: true);
  }
  return dir;
}

/// Point SQLite's temporary files at the app's cache directory (the native
/// library itself is bundled by package:sqlite3's build hooks), on this
/// isolate. Returns the directory's path.
Future<String> _ensureSqliteConfigured() async {
  final cacheDir = await _tempDirectory();
  sqlite3.tempDirectory = cacheDir.path;
  return cacheDir.path;
}

LazyDatabase _openConnection() => _openLazily(() async => File(p.join((await getApplicationSupportDirectory()).path, dbFileName)));

LazyDatabase _openAtPath(String path) => _openLazily(() async => File(path));

/// The executor the app opens its database [file] with (see [_openLazily]).
@visibleForTesting
QueryExecutor openDatabaseFile(File file) => _openLazily(() async => file);

/// Opens the database file [locate] finds on a background isolate, on first
/// use: its statements run there, so a long query or a slow disk (Windows
/// scans every file write) never stalls a frame. One connection, no read
/// pool: a database attached for a merge ([AppDatabase.mergeFromAttachedDb])
/// is seen only by the connection that attached it.
LazyDatabase _openLazily(Future<File> Function() locate) => LazyDatabase(() async {
  final tempPath = await _ensureSqliteConfigured();
  final file = await locate();
  final parent = file.parent;
  if (!await parent.exists()) {
    _log.info('Creating database directory: ${parent.path}');
    await parent.create(recursive: true);
  }
  _log.info('Opening database: ${file.path}');
  return NativeDatabase.createInBackground(file, isolateSetup: _useTempDirectory(tempPath), setup: _configureConnection);
});

/// Package globals are per isolate: SQLite's own temp files (a VACUUM INTO
/// snapshot builds one) go to the app's cache directory on the database's
/// isolate too. Built here, away from any other state: the function is sent to
/// that isolate with everything it captures.
IsolateSetup _useTempDirectory(String path) => () {
  sqlite3.tempDirectory = path;
};

/// A statement that finds the file locked (the closing connection of a
/// reloaded database finishing its last write) waits for it, instead of
/// failing at once.
void _configureConnection(Database database) => database.execute('PRAGMA busy_timeout = 5000');
