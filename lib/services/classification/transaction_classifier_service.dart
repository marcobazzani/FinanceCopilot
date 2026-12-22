import 'package:drift/drift.dart';

import 'package:finance_copilot/database/database.dart';
import 'package:finance_copilot/database/manual_edit_tracker.dart';
import 'package:finance_copilot/database/tables.dart';
import 'package:finance_copilot/services/classification/description_normalizer.dart';
import 'package:finance_copilot/services/classification/ledger_roles.dart';
import 'package:finance_copilot/services/classification/rule_service.dart';
import 'package:finance_copilot/services/classification/spending_by_category.dart' show RateLookup;
import 'package:finance_copilot/services/domain/expense_offset_service.dart';
import 'package:finance_copilot/services/domain/expense_offsets.dart';
import 'package:finance_copilot/services/domain/extraordinary_event_service.dart';
import 'package:finance_copilot/services/import/stored_import_data.dart' show decodeRawMetadata;
import 'package:finance_copilot/utils/logger.dart';

final _log = getLogger('TransactionClassifierService');

/// AppConfigs key holding the normalizer version the stored keys were built with.
const kNormalizerVersionKey = 'NORMALIZER_VERSION';

/// Outcome of one classifier pass.
class ClassifyResult {
  /// Rows that were candidates (in scope, not ledger-excluded and, unless
  /// overwriting, uncategorized).
  final int scanned;

  /// Rows whose category actually changed (set by a rule or cleared because
  /// the ledger now explains them, or because no rule matches them any more).
  final int changed;
  final int viaRules;

  /// Rows in scope with a [LedgerRole] (transfer / no-op / adjustment /
  /// cancelled): never categorized, not counted anywhere else.
  final int excluded;

  /// Rows in scope still without a category after the pass (excluded rows
  /// are not counted).
  final int uncategorizedAfter;

  /// Rows that lost a category no rule gives them any more.
  final int cleared;

  const ClassifyResult({
    required this.scanned,
    required this.changed,
    required this.viaRules,
    required this.excluded,
    required this.uncategorizedAfter,
    this.cleared = 0,
  });

  static const empty = ClassifyResult(scanned: 0, changed: 0, viaRules: 0, excluded: 0, uncategorizedAfter: 0);

  @override
  String toString() =>
      'ClassifyResult(scanned=$scanned changed=$changed rules=$viaRules excluded=$excluded left=$uncategorizedAfter cleared=$cleared)';
}

/// Categorized rows that no active rule matches, of one merchant (or, for
/// rows without a merchant key, one description) and one category. Their
/// category was set by hand, or by a rule since deleted, changed or turned
/// off.
class UnmatchedGroup {
  /// What the rows are called: the counterparty, else the merchant key, else
  /// the description.
  final String label;
  final int categoryId;
  final List<int> ids;
  const UnmatchedGroup({required this.label, required this.categoryId, required this.ids});
}

/// Uncategorized transactions sharing one merchant key.
class MerchantGroup {
  final String merchantKey;
  final String? counterparty;
  final BankEntryKind? entryKind;
  final int count;

  /// Sum of |amount| per currency (mixed-currency groups are not summed).
  final Map<String, double> totalByCurrency;
  final DateTime firstDate;
  final DateTime lastDate;
  final Set<int> accountIds;

  /// The most recent transaction of the group — what the wizard shows.
  final int latestTransactionId;

  /// Sum of |amount| in base currency over the rows with a known FX rate
  /// (0 when the ledger was not valued). Rows without a rate are counted in
  /// [fxMissing] and contribute nothing — never a guessed rate.
  final double baseTotal;
  final int fxMissing;

  const MerchantGroup({
    required this.merchantKey,
    required this.counterparty,
    required this.entryKind,
    required this.count,
    required this.totalByCurrency,
    required this.firstDate,
    required this.lastDate,
    required this.accountIds,
    required this.latestTransactionId,
    this.baseTotal = 0,
    this.fxMissing = 0,
  });

  /// Total when the group is single-currency, else null.
  (String, double)? get singleCurrencyTotal => totalByCurrency.length == 1 ? (totalByCurrency.keys.first, totalByCurrency.values.first) : null;
}

class ClassificationProgress {
  /// Rows that take part in categorization (ledger-excluded rows are not in it).
  final int total;
  final int categorized;

  /// Rows with a [LedgerRole], reported for transparency.
  final int excluded;

  /// Money that takes part in categorization, as |amount| in the base
  /// [currency], and the part of it already categorized — all three or none:
  /// null when the ledger was not valued (no rate lookup given). Rows without
  /// an FX rate are excluded from both sums and counted in [fxExcluded].
  final ({double total, double categorized, String currency})? amounts;
  final int fxExcluded;

  const ClassificationProgress({
    required this.total,
    required this.categorized,
    this.excluded = 0,
    this.amounts,
    this.fxExcluded = 0,
  });
  int get uncategorized => total - categorized;

  double? get totalAmount => amounts?.total;
  double? get categorizedAmount => amounts?.categorized;
  String? get baseCurrency => amounts?.currency;
  double? get uncategorizedAmount {
    final money = amounts;
    return money == null ? null : money.total - money.categorized;
  }

  /// Progress is measured in money when the ledger is valued (what matters is
  /// how much of the spending is explained, not how many rows), in rows
  /// otherwise.
  double get fraction {
    final money = amounts;
    if (money != null) return money.total == 0 ? 1.0 : (money.categorized / money.total).clamp(0.0, 1.0);
    return total == 0 ? 1.0 : categorized / total;
  }
}

/// A ledger snapshot plus the |amount| of every row in base currency.
/// `null` in [baseAbs] = no FX rate known for that row on its value date.
class LedgerValuation {
  final String baseCurrency;
  final Map<int, double?> baseAbs;
  const LedgerValuation(this.baseCurrency, this.baseAbs);
}

/// Match counts for a rule preview.
class RuleMatchCount {
  final int total;
  final int uncategorized;
  const RuleMatchCount({required this.total, required this.uncategorized});
}

/// One consistent read of the ledger: every transaction plus the structural
/// role the ledger assigns to some of them.
class LedgerSnapshot {
  final List<Transaction> transactions;
  final Map<int, LedgerRole> roles;

  /// The refunds linked to expenses that apply (see [resolveLedger]).
  final OffsetResolution offsets;

  /// The refunds linked to expenses an extraordinary event accounts for (see
  /// [LedgerResolution.eventRefunds]).
  final List<EventRefund> eventRefunds;

  /// The refunds linked to expenses no event accounts for (see
  /// [LedgerResolution.owedRefunds]).
  final List<OwedRefund> owedRefunds;

  /// The rows of a transfer or no-op pair: both legs are in the ledger.
  final Set<int> pairedIds;
  const LedgerSnapshot(
    this.transactions,
    this.roles, {
    this.offsets = OffsetResolution.empty,
    this.eventRefunds = const [],
    this.owedRefunds = const [],
    this.pairedIds = const {},
  });

  bool isExcluded(Transaction t) => roles.containsKey(t.id);

  /// Rows that take part in categorization.
  Iterable<Transaction> get participating => transactions.where((t) => !roles.containsKey(t.id));
}

/// The single classifier. Categories on rows are the cached result of the
/// user's rules; this service recomputes them on demand over the whole
/// ledger. Rows the ledger already explains (see [LedgerRole]) never take
/// part. No provenance flags, no heuristics.
class TransactionClassifierService {
  final AppDatabase _db;
  final RuleService _rules;
  final ExtraordinaryEventService _events;

  TransactionClassifierService(this._db) : _rules = RuleService(_db), _events = ExtraordinaryEventService(_db);

  // ── Ledger snapshot ──

  Future<LedgerSnapshot> loadLedger() async {
    final all = await _db.select(_db.transactions).get();
    final adj = await _events.getAdjustmentInputs();
    final resolution = resolveLedger(transactions: all, adjustments: adj, offsets: await ExpenseOffsetService(_db).getInputs());
    return LedgerSnapshot(
      all,
      resolution.roles,
      offsets: resolution.offsets,
      eventRefunds: resolution.eventRefunds,
      owedRefunds: resolution.owedRefunds,
      pairedIds: {
        for (final p in [...resolution.pairing.transfers, ...resolution.pairing.noOps]) ...[p.inflowId, p.outflowId],
      },
    );
  }

  /// Re-emits a fresh [LedgerSnapshot] whenever transactions or anything the
  /// adjustment and refund resolution depends on changes.
  ///
  /// The SQL text must be unique among the app's trigger streams: drift shares
  /// stream queries by their SQL, so a plain `SELECT 1` would be merged with
  /// `ExtraordinaryEventService.watchAdjustmentRevision()` and inherit its
  /// (transaction-less) table set.
  Stream<LedgerSnapshot> watchLedger() {
    return _db
        .customSelect(
          "SELECT 'ledger' AS trigger",
          readsFrom: {
            _db.transactions,
            _db.extraordinaryEvents,
            _db.extraordinaryEventEntries,
            _db.bufferTransactions,
            _db.expenseOffsets,
            _db.incomes,
          },
        )
        .watch()
        .asyncMap((_) => loadLedger());
  }

  // ── Classification ──

  /// Apply all active rules (priority order, first match wins) to the rows
  /// that take part in categorization. Ledger-excluded rows are skipped and,
  /// if they still carry a category from before, cleared — unless their role
  /// keeps it ([LedgerRole.keepsCategory]: a refund link explains them).
  ///
  /// [overwrite] = false: only rows without a category are touched.
  /// [overwrite] = true: rows matching a rule get that category even if they
  /// already had one; rows matching nothing keep whatever they have.
  Future<ClassifyResult> classifyAll({int? accountId, bool overwrite = false}) => _classify(accountId: accountId, overwrite: overwrite);

  /// [classifyAll] with overwrite, which in the same pass clears the
  /// category of the rows of [clearUnmatched] that no rule matches: the ones
  /// the user chose not to keep among [categorizedWithoutRule].
  Future<ClassifyResult> reapplyAll({int? accountId, Set<int> clearUnmatched = const {}}) =>
      _classify(accountId: accountId, overwrite: true, clearUnmatched: clearUnmatched);

  Future<ClassifyResult> _classify({int? accountId, required bool overwrite, Set<int> clearUnmatched = const {}}) async {
    final rules = await _rules.activeRuleSet();
    final ledger = await loadLedger();

    final byCategory = <int?, List<int>>{};
    var scanned = 0, viaRules = 0, excluded = 0, leftover = 0, cleared = 0;
    for (final tx in ledger.transactions) {
      if (accountId != null && tx.accountId != accountId) continue;
      if (ledger.isExcluded(tx)) {
        excluded++;
        if (tx.categoryId != null && !ledger.roles[tx.id]!.keepsCategory) (byCategory[null] ??= []).add(tx.id);
        continue;
      }
      if (!overwrite && tx.categoryId != null) continue;
      scanned++;
      final cat = rules.firstMatch(RuleInput.of(tx))?.categoryId;
      if (cat == null) {
        if (tx.categoryId != null && clearUnmatched.contains(tx.id)) {
          cleared++;
          (byCategory[null] ??= []).add(tx.id);
          leftover++;
        } else if (tx.categoryId == null) {
          leftover++;
        }
        continue;
      }
      if (cat == tx.categoryId) continue;
      viaRules++;
      (byCategory[cat] ??= []).add(tx.id);
    }

    final changed = byCategory.values.fold<int>(0, (s, l) => s + l.length);
    if (changed > 0) {
      await _db.transaction(() async {
        for (final e in byCategory.entries) {
          for (final chunk in _chunks(e.value, 500)) {
            await (_db.update(_db.transactions)..where((t) => t.id.isIn(chunk))).write(
              TransactionsCompanion(categoryId: Value(e.key)),
            );
          }
        }
      });
    }
    final result = ClassifyResult(
      scanned: scanned,
      changed: changed,
      viaRules: viaRules,
      excluded: excluded,
      uncategorizedAfter: leftover,
      cleared: cleared,
    );
    _log.info('classifyAll(account=$accountId overwrite=$overwrite): $result');
    return result;
  }

  /// The categorized rows, among those taking part, that no active rule
  /// matches: re-applying the rules to everything leaves them as they are
  /// unless told to clear them (see [classifyAll]).
  Future<List<UnmatchedGroup>> categorizedWithoutRule({int? accountId}) async =>
      unmatchedGroupsOf(await loadLedger(), await _rules.activeRuleSet(), accountId: accountId);

  /// See [categorizedWithoutRule]: the biggest groups first.
  static List<UnmatchedGroup> unmatchedGroupsOf(LedgerSnapshot ledger, RuleSet rules, {int? accountId}) {
    final groups = <(bool, String, int), ({String label, List<int> ids})>{};
    for (final t in ledger.participating) {
      final cat = t.categoryId;
      if (cat == null || (accountId != null && t.accountId != accountId)) continue;
      if (rules.firstMatch(RuleInput.of(t)) != null) continue;
      final key = t.merchantKey;
      final keyed = key != null && key.isNotEmpty;
      final group = groups[(keyed, keyed ? key : t.description, cat)] ??= (label: t.counterparty ?? (keyed ? key : t.description), ids: <int>[]);
      group.ids.add(t.id);
    }
    return [
      for (final MapEntry(key: (_, _, cat), value: g) in groups.entries) UnmatchedGroup(label: g.label, categoryId: cat, ids: g.ids),
    ]..sort((a, b) {
      final n = b.ids.length.compareTo(a.ids.length);
      return n != 0 ? n : a.label.compareTo(b.label);
    });
  }

  /// For each active rule, how many rows taking part it would classify now:
  /// those it is the first matching rule of. A rule missing from the map
  /// classifies none (it matches nothing, or rules before it take all its
  /// rows).
  static Map<int, int> coverageOf(LedgerSnapshot ledger, RuleSet rules) {
    final out = <int, int>{};
    for (final t in ledger.participating) {
      final id = rules.firstMatch(RuleInput.of(t))?.rule.id;
      if (id != null) out[id] = (out[id] ?? 0) + 1;
    }
    return out;
  }

  /// Set (or clear) the category on specific rows.
  Future<int> setCategory(Iterable<int> ids, int? categoryId) async {
    final list = ids.toList();
    if (list.isEmpty) return 0;
    var n = 0;
    await _db.transaction(() async {
      for (final chunk in _chunks(list, 500)) {
        n += await (_db.update(_db.transactions)..where((t) => t.id.isIn(chunk))).write(
          TransactionsCompanion(categoryId: Value(categoryId)),
        );
      }
    });
    return n;
  }

  /// Rows matched by [rule] among the participating rows (preview for the
  /// rule editor).
  Future<RuleMatchCount> countMatches(CompiledRule rule) async {
    final ledger = await loadLedger();
    var total = 0, unc = 0;
    for (final tx in ledger.participating) {
      if (!rule.matches(RuleInput.of(tx))) continue;
      total++;
      if (tx.categoryId == null) unc++;
    }
    return RuleMatchCount(total: total, uncategorized: unc);
  }

  // ── Progress & grouping (wizard) ──

  static ClassificationProgress progressOf(LedgerSnapshot ledger, {int? accountId, LedgerValuation? valuation}) {
    var total = 0, done = 0, excluded = 0, fxExcluded = 0;
    var totalAmount = 0.0, doneAmount = 0.0;
    for (final t in ledger.transactions) {
      if (accountId != null && t.accountId != accountId) continue;
      if (ledger.isExcluded(t)) {
        excluded++;
        continue;
      }
      total++;
      if (t.categoryId != null) done++;
      if (valuation != null) {
        final v = valuation.baseAbs[t.id];
        if (v == null) {
          fxExcluded++;
        } else {
          totalAmount += v;
          if (t.categoryId != null) doneAmount += v;
        }
      }
    }
    return ClassificationProgress(
      total: total,
      categorized: done,
      excluded: excluded,
      amounts: valuation == null ? null : (total: totalAmount, categorized: doneAmount, currency: valuation.baseCurrency),
      fxExcluded: fxExcluded,
    );
  }

  /// Value every row of [ledger] in [baseCurrency] on its value date. Rows in
  /// the base currency need no rate; the others are looked up and, when no
  /// rate exists, recorded as null (excluded and counted by the consumers).
  static Future<LedgerValuation> valueLedger(LedgerSnapshot ledger, {required RateLookup rate, required String baseCurrency}) async {
    final out = <int, double?>{};
    for (final t in ledger.transactions) {
      if (t.currency == baseCurrency) {
        out[t.id] = t.amount.abs();
        continue;
      }
      final d = t.valueDate;
      final dayKey = DateTime(d.year, d.month, d.day).millisecondsSinceEpoch ~/ 1000;
      final r = await rate(t.currency, dayKey);
      out[t.id] = r == null ? null : t.amount.abs() * r;
    }
    return LedgerValuation(baseCurrency, out);
  }

  /// Ledger stream with a valuation attached, or without one when no rate
  /// lookup is given (row-count semantics).
  Stream<(LedgerSnapshot, LedgerValuation?)> _watchValued({RateLookup? rate, String? baseCurrency}) {
    if (rate == null || baseCurrency == null) return watchLedger().map((l) => (l, null));
    return watchLedger().asyncMap((l) async => (l, await valueLedger(l, rate: rate, baseCurrency: baseCurrency)));
  }

  Stream<ClassificationProgress> watchProgress({int? accountId, RateLookup? rate, String? baseCurrency}) =>
      _watchValued(rate: rate, baseCurrency: baseCurrency).map((v) => progressOf(v.$1, accountId: accountId, valuation: v.$2));

  Future<ClassificationProgress> progress({int? accountId, RateLookup? rate, String? baseCurrency}) async {
    final ledger = await loadLedger();
    final valuation = rate == null || baseCurrency == null ? null : await valueLedger(ledger, rate: rate, baseCurrency: baseCurrency);
    return progressOf(ledger, accountId: accountId, valuation: valuation);
  }

  /// Uncategorized, participating rows grouped by merchant key. With a
  /// [valuation]: the groups worth the most money come first (that is where
  /// a rule explains the most spending); without one, the biggest by count.
  static List<MerchantGroup> groupsOf(LedgerSnapshot ledger, {int? accountId, LedgerValuation? valuation}) {
    final acc = <String, _GroupAcc>{};
    for (final t in _uncategorizedIn(ledger, accountId: accountId)) {
      final key = t.merchantKey;
      if (key == null) continue;
      (acc[key] ??= _GroupAcc(key)).add(t, valuation);
    }
    return acc.values.map((g) => g.build()).toList()..sort((a, b) {
      if (valuation != null) {
        final v = b.baseTotal.compareTo(a.baseTotal);
        if (v != 0) return v;
      }
      final c = b.count.compareTo(a.count);
      return c != 0 ? c : a.merchantKey.compareTo(b.merchantKey);
    });
  }

  Stream<List<MerchantGroup>> watchUncategorizedGroups({int? accountId, RateLookup? rate, String? baseCurrency}) =>
      _watchValued(rate: rate, baseCurrency: baseCurrency).map((v) => groupsOf(v.$1, accountId: accountId, valuation: v.$2));

  static Iterable<Transaction> _uncategorizedIn(LedgerSnapshot ledger, {int? accountId}) => ledger.participating.where(
    (t) => t.categoryId == null && (accountId == null || t.accountId == accountId),
  );

  static bool _newer(Transaction a, Transaction b) {
    final c = a.valueDate.compareTo(b.valueDate);
    return c != 0 ? c > 0 : a.id > b.id;
  }

  /// Uncategorized, participating rows of one group, newest first.
  Future<List<Transaction>> uncategorizedOf(String merchantKey, {int? accountId, int limit = 50}) async {
    final ledger = await loadLedger();
    final rows = _uncategorizedIn(ledger, accountId: accountId).where((t) => t.merchantKey == merchantKey).toList()
      ..sort((a, b) => _newer(a, b) ? -1 : 1);
    return rows.length > limit ? rows.sublist(0, limit) : rows;
  }

  /// Ids of all uncategorized, participating rows of one group.
  Future<List<int>> uncategorizedIdsOf(String merchantKey, {int? accountId}) async {
    final rows = await uncategorizedOf(merchantKey, accountId: accountId, limit: 1 << 30);
    return rows.map((t) => t.id).toList();
  }

  /// The rows a classification of [t] speaks for: participating rows of the
  /// same merchant that are uncategorized or share [t]'s current category
  /// (for an uncategorized [t] this is exactly its wizard group). [t] first,
  /// then newest first. [t] alone when it has no merchant key.
  static List<Transaction> similarRowsOf(LedgerSnapshot ledger, Transaction t) {
    final key = t.merchantKey;
    final others = key == null
        ? <Transaction>[]
        : (ledger.participating
              .where((o) => o.id != t.id && o.merchantKey == key && (o.categoryId == null || o.categoryId == t.categoryId))
              .toList()
            ..sort((a, b) => _newer(a, b) ? -1 : 1));
    return [t, ...others];
  }

  /// [rows] summarized as one [MerchantGroup] (same shape the wizard shows).
  static MerchantGroup groupOfRows(List<Transaction> rows, {LedgerValuation? valuation}) {
    final g = _GroupAcc(rows.first.merchantKey ?? '');
    for (final t in rows) {
      g.add(t, valuation);
    }
    return g.build();
  }

  /// The wizard's view of one given row (categorized or not): its group and
  /// its sample rows, [txId] first. Null when the row is gone or is explained
  /// by the ledger (transfer, no-op, adjustment, cancelled).
  Future<({MerchantGroup group, List<Transaction> rows})?> classificationContextFor(int txId, {RateLookup? rate, String? baseCurrency}) async {
    final ledger = await loadLedger();
    final t = ledger.transactions.where((x) => x.id == txId).firstOrNull;
    if (t == null || ledger.isExcluded(t)) return null;
    final rows = similarRowsOf(ledger, t);
    final valuation = rate == null || baseCurrency == null ? null : await valueLedger(ledger, rate: rate, baseCurrency: baseCurrency);
    return (group: groupOfRows(rows, valuation: valuation), rows: rows);
  }

  /// Move the participating rows that [rule] matches out of [fromCategoryId]
  /// into the rule's category. Used when an already categorized row is
  /// re-classified: `classifyAll(overwrite: false)` only fills uncategorized
  /// rows, so without this the row the user acted on would not change.
  Future<Set<int>> recategorizeMatching(CompiledRule rule, {required int fromCategoryId}) async {
    final ledger = await loadLedger();
    final ids = {
      for (final t in ledger.participating)
        if (t.categoryId == fromCategoryId && rule.matches(RuleInput.of(t))) t.id,
    };
    await setCategory(ids, rule.categoryId);
    return ids;
  }

  /// Ids of every uncategorized, participating row. The wizard snapshots this
  /// before and after a classifier run to know exactly which rows a new rule
  /// categorized (exact undo without provenance columns).
  Future<Set<int>> uncategorizedIds() async => _uncategorizedIn(await loadLedger()).map((t) => t.id).toSet();

  // ── Derived keys ──

  /// Compute the derived columns for one row (used by import and manual edits).
  static NormalizedEntry normalize({
    required String description,
    String? descriptionFull,
    String? rawMetadataJson,
    required double amount,
  }) => normalizeDescription(
    description: description,
    descriptionFull: descriptionFull,
    rawMetadata: decodeRawMetadata(rawMetadataJson),
    inflow: amount > 0,
  );

  /// Recompute `merchant_key` / `counterparty` / `entry_kind` when the
  /// normalizer version changed or when rows lack a key. Returns the number
  /// of rows rewritten. Safe to call on every startup; maintenance, not an
  /// edit, so its writes are automatic.
  ///
  /// Merchant-key rules are the user's work and must survive a normalizer
  /// change: every rule whose pattern equals an OLD key is re-pointed at the
  /// NEW key(s) those same rows now carry (one rule per distinct new key).
  Future<int> recomputeKeysIfStale({bool force = false}) => automaticWrites(() => _recomputeKeysIfStale(force: force));

  Future<int> _recomputeKeysIfStale({required bool force}) async {
    final row = await (_db.select(_db.appConfigs)..where((c) => c.key.equals(kNormalizerVersionKey))).getSingleOrNull();
    final stored = int.tryParse(row?.value ?? '');
    final versionChanged = stored != normalizerVersion;

    final List<Transaction> rows;
    if (force || versionChanged) {
      rows = await _db.select(_db.transactions).get();
    } else {
      rows = await (_db.select(_db.transactions)..where((t) => t.merchantKey.isNull())).get();
    }
    if (rows.isNotEmpty) {
      // old key → set of new keys its rows moved to.
      final moved = <String, Set<String>>{};
      await _db.transaction(() async {
        await _db.batch((b) {
          for (final tx in rows) {
            final n = normalize(
              description: tx.description,
              descriptionFull: tx.descriptionFull,
              rawMetadataJson: tx.rawMetadata,
              amount: tx.amount,
            );
            final old = tx.merchantKey;
            if (old != null && old != n.merchantKey) (moved[old] ??= {}).add(n.merchantKey);
            b.update(
              _db.transactions,
              TransactionsCompanion(
                merchantKey: Value(n.merchantKey),
                counterparty: Value(n.counterparty),
                entryKind: Value(n.entryKind),
              ),
              where: (t) => t.id.equals(tx.id),
            );
          }
        });
        if (moved.isNotEmpty) await _migrateMerchantRules(moved);
      });
      _log.info('recomputeKeysIfStale: rewrote ${rows.length} rows (versionChanged=$versionChanged force=$force)');
    }
    if (versionChanged) {
      await _db
          .into(_db.appConfigs)
          .insertOnConflictUpdate(
            AppConfigsCompanion.insert(
              key: kNormalizerVersionKey,
              value: normalizerVersion.toString(),
              description: const Value('Version of the description normalizer that built transaction merchant keys'),
            ),
          );
    }
    return rows.length;
  }

  /// Re-point merchant-key rules whose pattern was an old key. When the rows
  /// of one old key now split across several new keys, the first new key
  /// updates the rule in place and the others get a clone, so the rule keeps
  /// covering exactly the rows it covered before.
  Future<int> _migrateMerchantRules(Map<String, Set<String>> moved) async {
    final rules = await (_db.select(
      _db.autoCategorizationRules,
    )..where((r) => r.matchType.equals(RuleMatchType.merchantKey.name) & r.pattern.isIn(moved.keys.toList()))).get();
    var n = 0;
    for (final r in rules) {
      // The query selects a rule by one of these keys, so its new keys are
      // there; a rule without any is left as it is rather than failing the
      // whole recompute.
      final newKeys = moved[r.pattern];
      if (newKeys == null || newKeys.isEmpty) continue;
      final targets = newKeys.toList()..sort();
      await (_db.update(_db.autoCategorizationRules)..where((x) => x.id.equals(r.id))).write(
        AutoCategorizationRulesCompanion(pattern: Value(targets.first)),
      );
      for (final extra in targets.skip(1)) {
        await _db
            .into(_db.autoCategorizationRules)
            .insert(
              AutoCategorizationRulesCompanion.insert(
                pattern: extra,
                categoryId: r.categoryId,
                matchType: Value(r.matchType),
                accountId: Value(r.accountId),
                direction: Value(r.direction),
                amountMin: Value(r.amountMin),
                amountMax: Value(r.amountMax),
                priority: Value(r.priority),
                isActive: Value(r.isActive),
              ),
            );
      }
      n++;
      _log.info('rule ${r.id}: merchant key "${r.pattern}" → ${targets.join(", ")}');
    }
    return n;
  }

  static Iterable<List<T>> _chunks<T>(List<T> list, int size) sync* {
    for (var i = 0; i < list.length; i += size) {
      yield list.sublist(i, i + size > list.length ? list.length : i + size);
    }
  }
}

class _GroupAcc {
  final String key;
  int count = 0;
  double baseTotal = 0;
  int fxMissing = 0;
  final totals = <String, double>{};
  DateTime? first;
  DateTime? last;
  String? counterparty;
  BankEntryKind? entryKind;
  final accountIds = <int>{};
  Transaction? latest;
  _GroupAcc(this.key);

  void add(Transaction t, LedgerValuation? valuation) {
    count++;
    totals[t.currency] = (totals[t.currency] ?? 0) + t.amount.abs();
    if (valuation != null) {
      final v = valuation.baseAbs[t.id];
      if (v == null) {
        fxMissing++;
      } else {
        baseTotal += v;
      }
    }
    if (first == null || t.valueDate.isBefore(first!)) first = t.valueDate;
    if (last == null || t.valueDate.isAfter(last!)) last = t.valueDate;
    counterparty ??= t.counterparty;
    entryKind ??= t.entryKind;
    accountIds.add(t.accountId);
    if (latest == null || TransactionClassifierService._newer(t, latest!)) latest = t;
  }

  MerchantGroup build() => MerchantGroup(
    merchantKey: key,
    counterparty: counterparty,
    entryKind: entryKind,
    count: count,
    totalByCurrency: totals,
    firstDate: first!,
    lastDate: last!,
    accountIds: accountIds,
    latestTransactionId: latest!.id,
    baseTotal: baseTotal,
    fxMissing: fxMissing,
  );
}
