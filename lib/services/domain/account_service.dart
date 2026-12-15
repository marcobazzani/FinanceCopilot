import 'package:drift/drift.dart';

import 'package:finance_copilot/database/database.dart';
import 'package:finance_copilot/database/query_helpers.dart';
import 'package:finance_copilot/database/tables.dart';
import 'package:finance_copilot/services/domain/expense_offset_service.dart';
import 'package:finance_copilot/utils/logger.dart';

final _log = getLogger('AccountService');

/// Lightweight stats for an account's transactions.
class AccountStats {
  final int count;
  final DateTime? firstDate;
  final DateTime? lastDate;
  final double? balance;

  const AccountStats({required this.count, this.firstDate, this.lastDate, this.balance});
}

/// SQL to get the latest balance per account: the balance_after from the
/// transaction with the latest date, tiebroken by highest id within that date,
/// among the rows that HAVE a balance — a hand-entered row with no balance on
/// the latest day must not make the account's balance disappear.
String _latestBalanceSql({required bool bounded}) =>
    'SELECT t.account_id, t.balance_after FROM transactions t '
    'INNER JOIN ('
    '  SELECT account_id, MAX(value_date) AS max_date FROM transactions '
    'WHERE balance_after IS NOT NULL '
    '${bounded ? 'AND value_date < ? ' : ''}'
    'GROUP BY account_id'
    ') md ON t.account_id = md.account_id AND t.value_date = md.max_date '
    'WHERE t.id = ('
    '  SELECT MAX(id) FROM transactions t2 '
    '  WHERE t2.account_id = t.account_id AND t2.value_date = md.max_date '
    '  AND t2.balance_after IS NOT NULL'
    ')';

String _statsSql({required bool bounded}) =>
    'SELECT account_id, COUNT(*) AS cnt, '
    'MIN(value_date) AS first_date, MAX(value_date) AS last_date '
    'FROM transactions '
    '${bounded ? 'WHERE value_date < ? ' : ''}'
    'GROUP BY account_id';

class AccountService {
  final AppDatabase _db;

  AccountService(this._db);

  Future<List<Account>> getAll() async {
    final result = await (_db.select(_db.accounts)..orderBy([(a) => OrderingTerm.asc(a.sortOrder)])).get();
    _log.fine('getAll: ${result.length} accounts');
    return result;
  }

  Stream<List<Account>> watchAll() => (_db.select(_db.accounts)..orderBy([(a) => OrderingTerm.asc(a.sortOrder)])).watch();

  Future<Account> getById(int id) => (_db.select(_db.accounts)..where((a) => a.id.equals(id))).getSingle();

  Future<int> create({
    required String name,
    required String currency,
    String institution = '',
  }) async {
    _log.info('create: name=$name, currency=$currency');

    // Set sortOrder to max+1 so new accounts appear at the end
    final maxOrder = await _db
        .customSelect(
          'SELECT COALESCE(MAX(sort_order), 0) AS max_order FROM accounts',
        )
        .getSingle();
    final nextOrder = (maxOrder.read<int>('max_order')) + 1;

    return _db
        .into(_db.accounts)
        .insert(
          AccountsCompanion.insert(
            name: name,
            type: const Value(AccountType.bank),
            currency: Value(currency),
            institution: Value(institution),
            sortOrder: Value(nextOrder),
          ),
        );
  }

  Future<bool> update(int id, AccountsCompanion companion) {
    _log.info('update: id=$id');
    return (_db.update(_db.accounts)..where((a) => a.id.equals(id))).write(companion).then((rows) => rows > 0);
  }

  /// Deletes the account with its transactions (and the refunds linked to
  /// them) and import config in one transaction: a failure part-way deletes
  /// nothing.
  Future<int> delete(int id) => deleteMany([id]);

  Future<int> deleteMany(List<int> ids) async {
    if (ids.isEmpty) return 0;
    _log.warning('deleteMany: ${ids.length} accounts $ids (cascade: refund links, transactions, import configs)');
    return _db.transaction(() async {
      await ExpenseOffsetService(_db).deleteForAccounts(ids);
      await (_db.delete(_db.transactions)..where((t) => t.accountId.isIn(ids))).go();
      await (_db.delete(_db.importConfigs)..where((c) => c.accountId.isIn(ids))).go();
      return (_db.delete(_db.accounts)..where((a) => a.id.isIn(ids))).go();
    });
  }

  /// Reorder accounts by updating sortOrder for each account.
  Future<void> reorder(List<int> orderedIds) async {
    _log.info('reorder: ${orderedIds.length} accounts');
    await _db.batch((batch) {
      for (var i = 0; i < orderedIds.length; i++) {
        batch.update(
          _db.accounts,
          AccountsCompanion(sortOrder: Value(i)),
          where: (a) => a.id.equals(orderedIds[i]),
        );
      }
    });
  }

  /// Get transaction stats for all accounts.
  Future<Map<int, AccountStats>> getStatsForAll({DateTime? through}) async {
    final statsRows = await _db
        .customSelect(
          _statsSql(bounded: through != null),
          variables: throughVars(through),
          readsFrom: {_db.transactions},
        )
        .get();
    final balances = await _fetchLatestBalances(through: through);
    return _buildStats(statsRows, balances);
  }

  /// Watch transaction stats reactively.
  Stream<Map<int, AccountStats>> watchStatsForAll({DateTime? through}) {
    return _db
        .customSelect(
          _statsSql(bounded: through != null),
          variables: throughVars(through),
          readsFrom: {_db.transactions},
        )
        .watch()
        .asyncMap((statsRows) async {
          final balances = await _fetchLatestBalances(through: through);
          return _buildStats(statsRows, balances);
        });
  }

  Future<Map<int, double?>> _fetchLatestBalances({DateTime? through}) async {
    final rows = await _db
        .customSelect(
          _latestBalanceSql(bounded: through != null),
          variables: throughVars(through),
          readsFrom: {_db.transactions},
        )
        .get();
    return {
      for (final row in rows) row.read<int>('account_id'): row.readNullable<double>('balance_after'),
    };
  }

  Map<int, AccountStats> _buildStats(
    List<QueryRow> statsRows,
    Map<int, double?> balances,
  ) {
    return {
      for (final row in statsRows)
        row.read<int>('account_id'): AccountStats(
          count: row.read<int>('cnt'),
          firstDate: _epochToDate(row.readNullable<int>('first_date')),
          lastDate: _epochToDate(row.readNullable<int>('last_date')),
          balance: balances[row.read<int>('account_id')],
        ),
    };
  }

  static DateTime? _epochToDate(int? epochSec) => epochSec != null ? DateTime.fromMillisecondsSinceEpoch(epochSec * 1000) : null;
}
