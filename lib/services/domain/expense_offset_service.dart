import 'dart:math';

import 'package:drift/drift.dart';

import 'package:finance_copilot/database/database.dart';
import 'package:finance_copilot/database/tables.dart';
import 'package:finance_copilot/services/domain/expense_offsets.dart';
import 'package:finance_copilot/services/domain/income_pairing.dart';
import 'package:finance_copilot/utils/logger.dart';

final _log = getLogger('ExpenseOffsetService');

/// What a link already holds on a transaction or an income record, when an
/// edit would leave it less than that: [linked] is what its links add up to,
/// in its currency.
typedef OffsetEditConflict = ({double linked});

/// The refunds linked to expenses: an inflow, or a payslip's refund (an
/// income record of type refund), paying back all or part of one or more
/// expenses (see [ExpenseOffsets]).
class ExpenseOffsetService {
  final AppDatabase _db;
  ExpenseOffsetService(this._db);

  /// Every link, and the income records links pay expenses back with.
  Future<OffsetInputs> getInputs() async {
    final links = await _db.select(_db.expenseOffsets).get();
    final incomeIds = {
      for (final l in links)
        if (l.incomeId != null) l.incomeId!,
    };
    final incomes = incomeIds.isEmpty ? const <Income>[] : await (_db.select(_db.incomes)..where((i) => i.id.isIn(incomeIds))).get();
    return OffsetInputs(links: links, incomes: {for (final i in incomes) i.id: i});
  }

  /// [getInputs] again whenever a link or an income record changes. The SQL
  /// text must be unique among the app's trigger streams: drift shares
  /// stream queries by their SQL.
  Stream<OffsetInputs> watchInputs() =>
      _db.customSelect("SELECT 'expense offsets' AS trigger", readsFrom: {_db.expenseOffsets, _db.incomes}).watch().asyncMap((_) => getInputs());

  /// The links an expense, a refund inflow or an income record takes part in.
  Future<List<ExpenseOffset>> linksOf({int? transactionId, int? incomeId}) {
    final q = _db.select(_db.expenseOffsets)
      ..where(
        (o) => transactionId != null
            ? (o.expenseId.equals(transactionId) | o.refundTransactionId.equals(transactionId))
            : o.incomeId.equals(incomeId ?? -1),
      )
      ..orderBy([(o) => OrderingTerm.asc(o.id)]);
    return q.get();
  }

  /// What the inflow [transactionId] holds of the Income records (see
  /// [pairInflowsWithRecords], records of its currency): a payslip's credit
  /// carrying a refund record gives that record ([refundRecordId], the first
  /// with something left, else the first), which is the refund to link, so it
  /// counts once; records that are income only give their day
  /// ([recordedAsIncome]): all of the inflow is income already, and none of
  /// it can be a refund as well. Neither, for an inflow no record holds.
  Future<({int? refundRecordId, DateTime? recordedAsIncome})> recordsHeldBy(int transactionId) async {
    const none = (refundRecordId: null, recordedAsIncome: null);
    final t = await (_db.select(_db.transactions)..where((t) => t.id.equals(transactionId))).getSingleOrNull();
    if (t == null || t.amount <= 0) return none;
    final from = t.valueDate.subtract(const Duration(days: pairingSlackDays + 1));
    final to = t.valueDate.add(const Duration(days: pairingSlackDays + 1));
    final records =
        await (_db.select(_db.incomes)
              ..where((i) => i.currency.equals(t.currency) & i.type.isIn([IncomeType.income.name, IncomeType.refund.name]))
              ..where((i) => i.valueDate.isBetweenValues(from, to)))
            .get();
    int cents(double v) => (v * 100).round();
    final held = pairInflowsWithRecords(
      [(id: t.id, day: t.valueDate, cents: cents(t.amount))],
      [for (final r in records) (id: r.id, day: r.valueDate, cents: cents(r.amount))],
    )[t.id];
    if (held == null) return none;
    final byId = {for (final r in records) r.id: r};
    final refunds = [
      for (final id in held)
        if (byId[id]!.type == IncomeType.refund) byId[id]!,
    ];
    if (refunds.isEmpty) return (refundRecordId: null, recordedAsIncome: t.valueDate);
    for (final r in refunds) {
      if (cents(r.amount - await usedOf(RefundSource.income(r.id))) > 0) return (refundRecordId: r.id, recordedAsIncome: null);
    }
    return (refundRecordId: refunds.first.id, recordedAsIncome: null);
  }

  /// [source]'s whole amount, its currency and, for an inflow, its category;
  /// null when it is gone.
  Future<({double amount, String currency, int? categoryId})?> amountOf(RefundSource source) async {
    if (source.transactionId case final id?) {
      final t = await (_db.select(_db.transactions)..where((t) => t.id.equals(id))).getSingleOrNull();
      return t == null ? null : (amount: t.amount, currency: t.currency, categoryId: t.categoryId);
    }
    final i = await (_db.select(_db.incomes)..where((i) => i.id.equals(source.incomeId!))).getSingleOrNull();
    return i == null ? null : (amount: i.amount, currency: i.currency, categoryId: null);
  }

  /// What [source] already paid back, in its currency; the links [excluding]
  /// left out.
  Future<double> usedOf(RefundSource source, {Set<int> excluding = const {}}) async => _sum(
    (await (_db.select(_db.expenseOffsets)..where(
              (o) => source.transactionId != null ? o.refundTransactionId.equals(source.transactionId!) : o.incomeId.equals(source.incomeId!),
            ))
            .get())
        .where((l) => !excluding.contains(l.id)),
  );

  /// What already came back for each of [expenseIds], in their currency; the
  /// links [excluding] left out.
  Future<Map<int, double>> refundedOf(Iterable<int> expenseIds, {Set<int> excluding = const {}}) async {
    final ids = expenseIds.toList();
    if (ids.isEmpty) return const {};
    final out = <int, double>{};
    for (final l in await (_db.select(_db.expenseOffsets)..where((o) => o.expenseId.isIn(ids))).get()) {
      if (excluding.contains(l.id)) continue;
      out[l.expenseId] = (out[l.expenseId] ?? 0) + l.amount;
    }
    return out;
  }

  /// Links [source] to the expenses of [amounts] (expense id → what of it
  /// came back, in the currency both share), in place of its links
  /// [replacing]: a relink, what they held free again. Refused with an
  /// [ArgumentError], nothing written, when an amount is not positive, a side
  /// is not what it must be (the refund an inflow or a refund income record,
  /// each expense an outflow of the same currency, none cancelled), a link
  /// replaced is not one of [source]'s, or an expense would come back for
  /// more than it cost, or the refund pay back more than it is.
  Future<void> link(RefundSource source, Map<int, double> amounts, {Set<int> replacing = const {}}) =>
      _db.transaction(() => _link(source, amounts, replacing: replacing));

  /// Sets what the link [linkId] pays back to [amount], in the currency both
  /// sides share: the same link, its place among the others kept. Refused as
  /// [link] refuses a link, nothing written: [amount] not positive or more
  /// than [roomOf] says, a side no longer what it must be, the link gone.
  Future<void> setAmount(int linkId, double amount) => _db.transaction(() async {
    final link = await _linkById(linkId);
    if (link == null) throw ArgumentError.value(linkId, 'linkId', 'no such link');
    await _link(RefundSource.of(link), {link.expenseId: amount}, replacing: {linkId}, keep: link);
  });

  /// The most the link [linkId] can pay back, in the currency both sides
  /// share: the least of what its refund and its expense leave once their
  /// other links are taken out. Null when it or a side is gone.
  Future<double?> roomOf(int linkId) async {
    final link = await _linkById(linkId);
    if (link == null) return null;
    final source = RefundSource.of(link);
    final refund = await amountOf(source);
    final expense = await (_db.select(_db.transactions)..where((t) => t.id.equals(link.expenseId))).getSingleOrNull();
    if (refund == null || expense == null) return null;
    final ofRefund = _cents(refund.amount) - _cents(await usedOf(source, excluding: {linkId}));
    final refunded = (await refundedOf([link.expenseId], excluding: {linkId}))[link.expenseId] ?? 0;
    final ofExpense = _cents(-expense.amount) - _cents(refunded);
    return max(0, min(ofRefund, ofExpense)) / 100;
  }

  Future<ExpenseOffset?> _linkById(int id) => (_db.select(_db.expenseOffsets)..where((o) => o.id.equals(id))).getSingleOrNull();

  /// [link]'s checks and writes, in the caller's transaction. The links
  /// [replacing] are deleted first, so what they held is free again; a
  /// refusal rolls that back with the rest. [keep]: the one link written
  /// keeps its id and when it was made (an amount set).
  Future<void> _link(RefundSource source, Map<int, double> amounts, {required Set<int> replacing, ExpenseOffset? keep}) async {
    if (amounts.isEmpty) throw ArgumentError.value(amounts, 'amounts', 'no expense');
    if (replacing.isNotEmpty) {
      final replaced = await (_db.select(_db.expenseOffsets)..where((o) => o.id.isIn(replacing))).get();
      if (replaced.length != replacing.length || !replaced.every(source.isSourceOf)) {
        throw ArgumentError.value(replacing, 'replacing', 'not links of $source');
      }
      await (_db.delete(_db.expenseOffsets)..where((o) => o.id.isIn(replacing))).go();
    }
    final String currency;
    final int capacity;
    if (source.transactionId case final id?) {
      final refund = await (_db.select(_db.transactions)..where((t) => t.id.equals(id))).getSingleOrNull();
      if (refund == null || refund.amount <= 0 || refund.status == TransactionStatus.cancelled) {
        throw ArgumentError.value(id, 'source', 'not an inflow');
      }
      currency = refund.currency;
      capacity = _cents(refund.amount);
    } else {
      final income = await (_db.select(_db.incomes)..where((i) => i.id.equals(source.incomeId!))).getSingleOrNull();
      if (income == null || income.type != IncomeType.refund) throw ArgumentError.value(source.incomeId, 'source', 'not a refund income record');
      currency = income.currency;
      capacity = _cents(income.amount);
    }
    final used = _cents(await usedOf(source));
    final adding = amounts.values.fold<int>(0, (a, v) => a + _cents(v));
    if (amounts.values.any((v) => _cents(v) <= 0)) throw ArgumentError.value(amounts, 'amounts', 'an amount is not positive');
    if (used + adding > capacity) throw ArgumentError.value(amounts, 'amounts', 'more than what is left of the refund');

    final expenses = await (_db.select(_db.transactions)..where((t) => t.id.isIn(amounts.keys))).get();
    final refunded = await refundedOf(amounts.keys);
    for (final MapEntry(key: id, value: amount) in amounts.entries) {
      final e = expenses.where((t) => t.id == id).firstOrNull;
      if (e == null || e.amount >= 0 || e.status == TransactionStatus.cancelled || e.currency != currency || e.id == source.transactionId) {
        throw ArgumentError.value(id, 'expense', 'not an outflow in $currency');
      }
      if (_cents(refunded[id] ?? 0) + _cents(amount) > _cents(-e.amount)) {
        throw ArgumentError.value(id, 'expense', 'would come back for more than it cost');
      }
    }
    await _db.batch((b) {
      for (final MapEntry(key: id, value: amount) in amounts.entries) {
        b.insert(
          _db.expenseOffsets,
          ExpenseOffsetsCompanion.insert(
            id: Value.absentIfNull(keep?.id),
            expenseId: id,
            refundTransactionId: Value(source.transactionId),
            incomeId: Value(source.incomeId),
            amount: _cents(amount) / 100,
            createdAt: Value.absentIfNull(keep?.createdAt),
          ),
        );
      }
    });
    _log.info(
      keep != null
          ? 'setAmount: link ${keep.id} of $source'
          : 'link: $source pays back ${amounts.length} expense(s)${replacing.isEmpty ? '' : ', in place of ${replacing.length} link(s)'}',
    );
  }

  Future<int> unlink(int linkId) {
    _log.info('unlink: $linkId');
    return (_db.delete(_db.expenseOffsets)..where((o) => o.id.equals(linkId))).go();
  }

  /// Deletes the links naming any of [transactionIds], on either side: what
  /// deleting those transactions takes.
  Future<int> deleteForTransactions(Iterable<int> transactionIds) {
    final ids = transactionIds.toList();
    if (ids.isEmpty) return Future.value(0);
    return (_db.delete(_db.expenseOffsets)..where((o) => o.expenseId.isIn(ids) | o.refundTransactionId.isIn(ids))).go();
  }

  /// Deletes the links naming a transaction of [accountIds].
  Future<int> deleteForAccounts(Iterable<int> accountIds) {
    final ids = accountIds.toList();
    if (ids.isEmpty) return Future.value(0);
    final rows = _db.selectOnly(_db.transactions)
      ..addColumns([_db.transactions.id])
      ..where(_db.transactions.accountId.isIn(ids));
    return (_db.delete(_db.expenseOffsets)..where((o) => o.expenseId.isInQuery(rows) | o.refundTransactionId.isInQuery(rows))).go();
  }

  /// Deletes the links paying expenses back with any of [incomeIds].
  Future<int> deleteForIncomes(Iterable<int> incomeIds) {
    final ids = incomeIds.toList();
    if (ids.isEmpty) return Future.value(0);
    return (_db.delete(_db.expenseOffsets)..where((o) => o.incomeId.isIn(ids))).go();
  }

  /// Before an import replaces the rows [replaced]: the links naming them,
  /// set aside for [reattach] and deleted.
  Future<List<ExpenseOffset>> detach(List<Transaction> replaced) async {
    if (replaced.isEmpty) return const [];
    final ids = [for (final t in replaced) t.id];
    final links = await (_db.select(_db.expenseOffsets)..where((o) => o.expenseId.isIn(ids) | o.refundTransactionId.isIn(ids))).get();
    if (links.isNotEmpty) await deleteForTransactions(ids);
    return links;
  }

  /// After the import inserted [fresh] in place of [replaced]: [detached]
  /// written back, each replaced side pointing at the row that replaces it —
  /// the same booking day, amount in cents and description, as categories
  /// are carried over. A link whose replaced side has no such row is
  /// dropped: that transaction is no longer in the data. Returns how many
  /// came back.
  Future<int> reattach(List<ExpenseOffset> detached, {required List<Transaction> replaced, required List<Transaction> fresh}) async {
    if (detached.isEmpty) return 0;
    final moved = replacementOf(replaced, fresh);
    final replacedIds = {for (final t in replaced) t.id};
    int? sideOf(int? id) => id == null || !replacedIds.contains(id) ? id : moved[id];
    var back = 0;
    await _db.batch((b) {
      for (final l in detached) {
        final expenseId = sideOf(l.expenseId);
        final refundId = sideOf(l.refundTransactionId);
        if (expenseId == null || (l.refundTransactionId != null && refundId == null)) {
          _log.warning('reattach: link ${l.id} dropped - its transaction is no longer in the import');
          continue;
        }
        b.insert(
          _db.expenseOffsets,
          ExpenseOffsetsCompanion.insert(
            expenseId: expenseId,
            refundTransactionId: Value(refundId),
            incomeId: Value(l.incomeId),
            amount: l.amount,
            createdAt: Value(l.createdAt),
          ),
        );
        back++;
      }
    });
    _log.info('reattach: $back of ${detached.length} link(s) carried over');
    return back;
  }

  /// When an edit would leave the transaction [id] — the [amount],
  /// [currency] and [status] it is about to get — less than its links hold,
  /// or no longer what they need it to be: what they add up to. Null when
  /// they still fit, or it has none.
  Future<OffsetEditConflict?> conflictForTransaction(
    int id, {
    required double amount,
    required String currency,
    required TransactionStatus status,
  }) async {
    final links = await linksOf(transactionId: id);
    if (links.isEmpty) return null;
    final current = await (_db.select(_db.transactions)..where((t) => t.id.equals(id))).getSingleOrNull();
    final asExpense = _sum(links.where((l) => l.expenseId == id));
    final asRefund = _sum(links.where((l) => l.refundTransactionId == id));
    final linked = asExpense + asRefund;
    final changesWhat = current == null || current.currency != currency || status == TransactionStatus.cancelled;
    final fits = asExpense > 0 ? amount < 0 && _cents(-amount) >= _cents(asExpense) : amount > 0 && _cents(amount) >= _cents(asRefund);
    return changesWhat || !fits ? (linked: linked) : null;
  }

  /// [conflictForTransaction] for the income record [id] about to get
  /// [amount], [currency] and [type].
  Future<OffsetEditConflict?> conflictForIncome(int id, {required double amount, required String currency, required IncomeType type}) async {
    final links = await linksOf(incomeId: id);
    if (links.isEmpty) return null;
    final current = await (_db.select(_db.incomes)..where((i) => i.id.equals(id))).getSingleOrNull();
    final linked = _sum(links);
    final fits = current != null && current.currency == currency && type == IncomeType.refund && _cents(amount) >= _cents(linked);
    return fits ? null : (linked: linked);
  }

  static double _sum(Iterable<ExpenseOffset> links) => links.fold<int>(0, (a, l) => a + _cents(l.amount)) / 100;
}

int _cents(double amount) => (amount * 100).round();

/// Which row of [fresh] replaces each row of [replaced]: the same booking
/// day, amount in cents and description, each fresh row taken once, the
/// lowest ids first. A replaced row without one is missing from the map.
Map<int, int> replacementOf(List<Transaction> replaced, List<Transaction> fresh) {
  String key(Transaction t) => '${t.operationDate.year}-${t.operationDate.month}-${t.operationDate.day}|${_cents(t.amount)}|${t.description}';
  final pool = <String, List<Transaction>>{};
  for (final t in [...fresh]..sort((a, b) => a.id.compareTo(b.id))) {
    (pool[key(t)] ??= []).add(t);
  }
  return {
    for (final t in [...replaced]..sort((a, b) => a.id.compareTo(b.id)))
      if (pool[key(t)] case final list? when list.isNotEmpty) t.id: list.removeAt(0).id,
  };
}
