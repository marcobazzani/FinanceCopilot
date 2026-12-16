part of 'account_detail_screen.dart';

extension _AccountDetailListBuilders on _AccountDetailScreenState {
  /// Single source of truth for the rendered ledger: applies text search,
  /// collapses the whole ledger's no-op/transfer pairs, reads the event
  /// adjustments of the whole ledger's resolution, merges synthetic saving
  /// rows (merged view only), then applies the structured kind/date/amount
  /// filter. Used by both the rendered list and the selection ("select all")
  /// id snapshot so they never diverge.
  _ComposedLedger _composeEntries(
    List<Transaction> transactions, {
    required LedgerResolution? resolution,
    required AppStrings s,
  }) {
    // Text constraints (contains / doesn't-contain) apply to the raw
    // transactions before pairing/collapsing, over the same searchable fields
    // as before (description + full description + amount).
    final searched = !_filter.hasTextFilter
        ? transactions
        : transactions.where((t) {
            return _filter.textMatches('${t.description} ${t.descriptionFull ?? ''} ${t.amount}');
          }).toList();

    final txEntries = _buildEntries(filtered: searched, collapseTransfers: _isReadOnly, pairing: resolution?.pairing);

    // Read from the whole ledger's resolution: which transaction an event
    // accounts for — and so which of its scheduled entries are left as
    // synthetic saving rows — never depends on the search, nor on the account
    // shown.
    final annotatedTxIds = resolution?.adjustmentLabels ?? const <int, String>{};

    // Synthetic "Saving for X" spread rows: merged All-accounts view only
    // (no account), each in its spread event's currency. The text constraints
    // match them over what they show: their label and amount. Insert by date
    // (desc), preserving same-day order.
    final savingItems = (resolution != null && _isReadOnly && !_picking) ? resolution.savingItems : const <SavingScheduleItem>[];
    final savingEntries = <_AdjustmentEntry>[
      for (final item in savingItems)
        if (!_filter.hasTextFilter || _filter.textMatches('${s.savingForLabel(item.eventName)} ${item.amount}'))
          _AdjustmentEntry(date: item.date, amount: item.amount, eventName: item.eventName, currency: item.currency),
    ];
    final List<_Entry> allEntries;
    if (savingEntries.isEmpty) {
      allEntries = txEntries;
    } else {
      final merged = List<_Entry>.of(txEntries);
      for (final se in savingEntries) {
        var idx = merged.indexWhere((e) => e.valueDate.isBefore(se.valueDate));
        if (idx < 0) idx = merged.length;
        merged.insert(idx, se);
      }
      allEntries = merged;
    }

    // Kind/date/amount filtering runs on the composed rows (text was already
    // applied above). Skip the pass entirely when no per-row filter is set.
    final entries = _filter.hasRowFilter
        ? allEntries
              .where(
                (e) =>
                    _filter.matches(_entryKinds(e, annotatedTxIds), e.valueDate, _entryAmount(e)) &&
                    _entryMatchesCategory(e) &&
                    _entryMatchesAccount(e),
              )
              .toList()
        : allEntries;

    return (entries: entries, annotatedTxIds: annotatedTxIds, ledgerEmpty: transactions.isEmpty && savingItems.isEmpty);
  }

  /// Classifies a display [_Entry] to its set of [EntryKind]s for filtering.
  /// Collapsed pairs are a single kind; a standalone transaction carries its
  /// sign/cancelled kinds plus [EntryKind.adjustment] when annotated (an
  /// adjustment may itself be an inflow or an outflow).
  Set<EntryKind> _entryKinds(_Entry e, Map<int, String> annotatedTxIds) {
    return switch (e) {
      _TransferEntry() => {EntryKind.transfer},
      _NoOpEntry() => {EntryKind.noOp},
      // Synthetic saving rows ARE adjustments and also count as an in/outflow
      // by sign (they distribute the spread over time).
      _AdjustmentEntry(:final amount) => {
        EntryKind.adjustment,
        if (amount > 0) EntryKind.inflow else if (amount < 0) EntryKind.outflow,
      },
      _TxEntry(:final tx) => {
        ...classifyTransactionKinds(tx),
        if (annotatedTxIds.containsKey(tx.id)) EntryKind.adjustment,
      },
    };
  }

  /// Category dimension: only real transaction rows carry a category;
  /// synthetic rows (collapsed pairs, spread adjustments) pass only when no
  /// category restriction is set.
  bool _entryMatchesCategory(_Entry e) {
    return switch (e) {
      _TxEntry(:final tx) => _filter.matchesCategory(tx.categoryId),
      _ => !_filter.hasCategoryFilter,
    };
  }

  /// Account dimension (All accounts only): a row passes when its account is
  /// picked; a transfer or no-op pair when either leg's is. A "Saving for"
  /// row has no account: it passes only when no account is picked.
  bool _entryMatchesAccount(_Entry e) {
    return switch (e) {
      _TxEntry(:final tx) => _filter.matchesAccounts([tx.accountId]),
      _PairEntry(:final inflow, :final outflow) => _filter.matchesAccounts([inflow.accountId, outflow.accountId]),
      _AdjustmentEntry() => !_filter.hasAccountFilter,
    };
  }

  /// The representative amount used for amount-range filtering. Collapsed
  /// pairs use their absolute pair amount; single rows use the signed amount.
  double _entryAmount(_Entry e) {
    return switch (e) {
      _TransferEntry(:final absAmount) => absAmount,
      _NoOpEntry(:final absAmount) => absAmount,
      _AdjustmentEntry(:final amount) => amount,
      _TxEntry(:final tx) => tx.amount,
    };
  }

  /// [filtered] as ledger rows, a pair of [pairing] collapsed into one row
  /// when both of its legs are in view: the whole ledger's pairs, never pairs
  /// found among the rows shown. A transfer's other leg is in another account
  /// (and may be hidden by a search), so pairing one account's rows alone
  /// would make a no-op of a top-up and the payment it funded. Transfers
  /// collapse only where both legs show: the merged All-accounts view
  /// ([collapseTransfers]); no-ops are within one account and collapse in
  /// its ledger too. No [pairing] yet: every row on its own.
  List<_Entry> _buildEntries({required List<Transaction> filtered, required bool collapseTransfers, required TxPairing? pairing}) {
    if (pairing == null || filtered.length < 2) {
      return [for (final t in filtered) _TxEntry(t)];
    }

    final txById = <int, Transaction>{for (final t in filtered) t.id: t};
    final transferOfTx = <int, _TransferEntry>{};
    if (collapseTransfers) {
      for (final p in pairing.transfers) {
        final inflow = txById[p.inflowId], outflow = txById[p.outflowId];
        if (inflow == null || outflow == null) continue;
        final entry = _TransferEntry(inflow: inflow, outflow: outflow);
        transferOfTx[p.inflowId] = entry;
        transferOfTx[p.outflowId] = entry;
      }
    }
    final noOpOfTx = <int, _NoOpEntry>{};
    for (final p in pairing.noOps) {
      final inflow = txById[p.inflowId], outflow = txById[p.outflowId];
      if (inflow == null || outflow == null) continue;
      final entry = _NoOpEntry(inflow: inflow, outflow: outflow);
      noOpOfTx[p.inflowId] = entry;
      noOpOfTx[p.outflowId] = entry;
    }

    final result = <_Entry>[];
    final emitted = <_Entry>{};
    for (final t in filtered) {
      final transfer = transferOfTx[t.id];
      final noOp = noOpOfTx[t.id];
      if (transfer != null) {
        if (emitted.add(transfer)) result.add(transfer);
      } else if (noOp != null) {
        if (emitted.add(noOp)) result.add(noOp);
      } else {
        result.add(_TxEntry(t));
      }
    }
    return result;
  }

  Widget _buildTxTile({
    required BuildContext context,
    required Transaction tx,
    required bool isPositive,
    required NumberFormat rowAmtFmt,
    required DateFormat dateFmt,
    required Map<int, String> accountNameById,
    required Map<int, Account> accountById,
    required Map<int, Category> categoriesById,
    required Map<int, LedgerRole>? roles,
    required AppStrings s,
    String? adjustedLabel,
    OffsetResolution offsets = OffsetResolution.empty,
  }) {
    final isCancelled = tx.status == TransactionStatus.cancelled;
    final scheme = Theme.of(context).colorScheme;
    // The refunds linked to the row: an expense shows what it cost net of
    // them (masked: position size), a refund the expense it paid back.
    final refunded = offsets.refundedOf[tx.id];
    final net = refunded != null && !offsets.isFullyRefunded(tx) ? offsets.netOf(tx) : null;
    final paidBack = offsets.usedOfTransaction.containsKey(tx.id)
        ? {
            for (final a in offsets.applied)
              if (a.link.refundTransactionId == tx.id) a.expense.id: a.expense,
          }.values.toList()
        : const <Transaction>[];
    final refundLabel = paidBack.isEmpty
        ? null
        : paidBack.length == 1
        ? s.refundForLabel(paidBack.single.description.isNotEmpty ? paidBack.single.description : s.noDescription)
        : s.refundForManyLabel(paidBack.length);
    // An expense a refund pays back is neither an adjustment nor spread: the
    // link explains it, an event would never attach to it (see
    // resolveLedger). With nothing left in its menu, it has none.
    final hasMenu = !_picking && (isPositive || !offsets.linkedTransactionIds.contains(tx.id));
    Widget badge(Widget child, {Key? key}) => Container(
      key: key,
      padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 1),
      decoration: BoxDecoration(color: scheme.tertiaryContainer, borderRadius: BorderRadius.circular(4)),
      child: DefaultTextStyle.merge(
        style: TextStyle(fontSize: 10, color: scheme.onTertiaryContainer),
        child: child,
      ),
    );
    // A row takes a category unless the ledger explains it (a transfer, no-op,
    // adjustment or cancelled row): unknown (null) until the roles have loaded.
    final role = roles?[tx.id];
    final takesCategory = roles == null ? null : role == null;
    final category = tx.categoryId == null ? null : categoriesById[tx.categoryId];
    Text categoryText(String text, {bool muted = false, bool italic = false}) => Text(
      text,
      maxLines: 1,
      overflow: TextOverflow.ellipsis,
      style: TextStyle(
        fontSize: 12,
        fontWeight: muted ? null : FontWeight.w600,
        fontStyle: italic ? FontStyle.italic : null,
        color: muted ? scheme.outline : scheme.onSurfaceVariant,
      ),
    );
    final Widget leading;
    final Widget? categoryLine;
    if (takesCategory == true) {
      // The category's badge, or the "uncategorized" one: tap to classify.
      // While picking expenses for a refund a tap picks the row instead.
      leading = CategoryAvatar(
        key: ValueKey('txCategory:${tx.id}'),
        category: category,
        tooltip: _picking ? null : s.classifyTransaction,
        onTap: _picking ? null : () => showTransactionClassifySheet(context, tx: tx, title: s.classifyTransaction, accountId: tx.accountId),
      );
      categoryLine = category == null ? categoryText(s.uncategorized, muted: true) : categoryText(categoryLabel(category, s));
    } else if (takesCategory == null && category != null) {
      // Roles still loading: the category shows, nothing to classify yet.
      leading = CategoryAvatar(category: category);
      categoryLine = categoryText(categoryLabel(category, s));
    } else {
      leading = RowIconBadge(
        icon: isPositive ? Icons.arrow_downward : Icons.arrow_upward,
        color: isPositive ? Colors.green : Colors.red,
        tint: 0.1,
      );
      // Why it takes no category, unless a badge of the row already says so.
      final saidByBadge =
          role == LedgerRole.cancelled ||
          (role == LedgerRole.adjustment && adjustedLabel != null) ||
          (role == LedgerRole.refund && refundLabel != null);
      categoryLine = role == null || saidByBadge ? null : categoryText(s.ledgerRoleName(role), muted: true, italic: true);
    }
    final tile = ListTile(
      dense: true,
      leading: leading,
      title: Row(
        children: [
          Flexible(
            child: Text(
              tx.description.isNotEmpty ? tx.description : s.noDescription,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: TextStyle(
                fontSize: 14,
                decoration: isCancelled ? TextDecoration.lineThrough : null,
                color: isCancelled ? Theme.of(context).disabledColor : null,
              ),
            ),
          ),
          if (isCancelled) ...[
            const SizedBox(width: 6),
            Container(
              padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 1),
              decoration: BoxDecoration(
                color: Theme.of(context).colorScheme.errorContainer,
                borderRadius: BorderRadius.circular(4),
              ),
              child: Text(
                s.cancelledLabel,
                style: TextStyle(
                  fontSize: 10,
                  color: Theme.of(context).colorScheme.onErrorContainer,
                ),
              ),
            ),
          ],
          if (adjustedLabel != null) ...[const SizedBox(width: 6), badge(Text(adjustedLabel))],
          if (net != null) ...[
            const SizedBox(width: 6),
            badge(
              PrivacySentence(s.refundedNetLabel(privacySlot(0)), figures: [rowAmtFmt.format(net)]),
              key: ValueKey('txRefundedNet:${tx.id}'),
            ),
          ],
          if (refundLabel != null) ...[
            const SizedBox(width: 6),
            Flexible(
              child: badge(
                Text(refundLabel, maxLines: 1, overflow: TextOverflow.ellipsis),
                key: ValueKey('txRefundFor:${tx.id}'),
              ),
            ),
          ],
        ],
      ),
      // The date, the category (or why the row takes none) and, in the
      // All-accounts view, the account.
      subtitle: Row(
        children: [
          Text(dateFmt.format(tx.valueDate), style: const TextStyle(fontSize: 12)),
          if (categoryLine != null) ...[const SizedBox(width: 8), Flexible(child: categoryLine)],
          if (_isReadOnly) ...[
            const SizedBox(width: 6),
            Flexible(
              child: Tooltip(
                message: s.openAccount(accountNameById[tx.accountId] ?? '#${tx.accountId}'),
                child: InkWell(
                  key: ValueKey('txAccount:${tx.id}'),
                  borderRadius: BorderRadius.circular(4),
                  onTap: accountById[tx.accountId] == null || _picking
                      ? null
                      : () => Navigator.push(
                          context,
                          MaterialPageRoute(builder: (_) => AccountDetailScreen(account: accountById[tx.accountId]!)),
                        ),
                  child: Container(
                    padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 1),
                    decoration: BoxDecoration(
                      color: Theme.of(context).colorScheme.secondaryContainer,
                      borderRadius: BorderRadius.circular(4),
                    ),
                    child: Text(
                      accountNameById[tx.accountId] ?? '#${tx.accountId}',
                      style: TextStyle(
                        fontSize: 11,
                        color: Theme.of(context).colorScheme.onSecondaryContainer,
                      ),
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                    ),
                  ),
                ),
              ),
            ),
          ],
        ],
      ),
      trailing: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          PrivacyText(
            '${isPositive ? '+' : ''}${rowAmtFmt.format(tx.amount)}',
            style: TextStyle(
              fontWeight: FontWeight.bold,
              color: isCancelled ? Theme.of(context).disabledColor : (isPositive ? Colors.green.shade700 : Colors.red.shade700),
              fontSize: 14,
              decoration: isCancelled ? TextDecoration.lineThrough : null,
            ),
          ),
          if (hasMenu) ...[
            const SizedBox(width: 4),
            PopupMenuButton<String>(
              iconSize: 18,
              padding: EdgeInsets.zero,
              tooltip: isPositive ? s.flagAsIncomeTooltip : s.flagAsAdjustmentTooltip,
              itemBuilder: (_) => [
                if (isPositive) ...[
                  PopupMenuItem(
                    value: 'flag_income',
                    child: Row(
                      children: [
                        const Icon(Icons.label_important_outline, size: 18),
                        const SizedBox(width: 8),
                        Expanded(child: Text(s.flagAsIncomeTooltip)),
                      ],
                    ),
                  ),
                  // An inflow the ledger explains otherwise (a transfer, a
                  // no-op, an adjustment, a cancelled row) pays nothing back.
                  if (role == null || role == LedgerRole.refund)
                    PopupMenuItem(
                      key: const Key('markAsRefund'),
                      value: 'mark_refund',
                      child: Row(
                        children: [
                          const Icon(Icons.replay, size: 18),
                          const SizedBox(width: 8),
                          Expanded(child: Text(s.markAsRefundMenu)),
                        ],
                      ),
                    ),
                ] else ...[
                  PopupMenuItem(
                    value: 'flag_adjustment',
                    child: Row(
                      children: [
                        const Icon(Icons.compare_arrows, size: 18),
                        const SizedBox(width: 8),
                        Expanded(child: Text(s.flagAsAdjustmentTooltip)),
                      ],
                    ),
                  ),
                  PopupMenuItem(
                    value: 'spread_spending',
                    child: Row(
                      children: [
                        const Icon(Icons.timeline, size: 18),
                        const SizedBox(width: 8),
                        Expanded(child: Text(s.spreadSpendingMenu)),
                      ],
                    ),
                  ),
                ],
              ],
              onSelected: (v) {
                if (v == 'flag_income') _flagAsIncome(tx);
                if (v == 'mark_refund') openRefundPicker(context, ref, RefundSource.transaction(tx.id));
                if (v == 'flag_adjustment') _flagAsAdjustment(tx);
                if (v == 'spread_spending') _createSpreadSpending(tx);
              },
            ),
          ],
        ],
      ),
      onTap: _picking ? () => _selection.toggle(tx.id) : () => _openTransaction(tx),
    );
    // Every transaction row is selectable: in the single account to delete or
    // classify it, in All accounts to classify it. Only the single account
    // swipes a row away, through the transaction's one confirm-and-delete (the
    // service recomputes the account's balances). This builder also draws the
    // legs of an expanded pair, which are transaction rows too; the collapsed
    // pair row and the synthetic saving rows take neither.
    if (_isReadOnly) return SelectableItem<int>(controller: _selection, id: tx.id, child: tile);
    return SelectableItem<int>(
      controller: _selection,
      id: tx.id,
      child: SwipeToDelete.custom(
        key: ValueKey('dismiss_tx_${tx.id}'),
        confirmAndDelete: () => confirmAndDeleteTransaction(context, ref, tx),
        child: tile,
      ),
    );
  }

  /// Opens [tx] with its own account: in All accounts, the account it is in.
  void _openTransaction(Transaction tx) {
    final accounts = ref.read(accountsProvider).value;
    final account = _isReadOnly ? accounts?.where((a) => a.id == tx.accountId).firstOrNull : _liveAccount(accounts);
    if (account == null) return;
    Navigator.push(
      context,
      MaterialPageRoute(
        builder: (_) => TransactionEditScreen(transaction: tx, account: account),
      ),
    );
  }

  void _addTransaction() {
    Navigator.push(
      context,
      MaterialPageRoute(
        builder: (_) => TransactionEditScreen(account: _liveAccount(ref.read(accountsProvider).value)),
      ),
    );
  }
}
