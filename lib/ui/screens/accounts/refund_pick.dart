part of 'account_detail_screen.dart';

/// What picking the expenses a refund pays back starts from: the refund
/// ([source]), its currency, and what is left of it to use ([left]).
class RefundPick {
  final RefundSource source;
  final String currency;
  final double left;
  const RefundPick({required this.source, required this.currency, required this.left});
}

/// Opens All accounts, with its filters, on the expenses [source] can pay
/// back, to pick them and say how much of each. Says so instead when
/// nothing is left of the refund.
Future<void> openRefundPicker(BuildContext context, WidgetRef ref, RefundSource source) async {
  final s = ref.read(appStringsProvider);
  final offsets = ref.read(expenseOffsetServiceProvider);
  final refund = await offsets.amountOf(source);
  if (refund == null) return;
  final left = refund.amount - await offsets.usedOf(source);
  if (!context.mounted) return;
  if ((left * 100).round() <= 0) {
    showInfoSnack(context, s.refundNothingLeft);
    return;
  }
  await Navigator.push(
    context,
    MaterialPageRoute(
      builder: (_) => AccountDetailScreen(
        account: buildAllAccountsVirtual(s.allAccounts),
        refundOf: RefundPick(source: source, currency: refund.currency, left: left),
      ),
    ),
  );
}

extension _AccountDetailRefundPick on _AccountDetailScreenState {
  /// The rows a refund can pay back: [canTakeRefund] in its currency. Kept
  /// while neither the ledger nor its resolution changes.
  List<Transaction> _refundable(List<Transaction> transactions, LedgerResolution? resolution) {
    final pick = widget.refundOf!;
    if (resolution == null) return const [];
    if (identical(_memoPickSource, transactions) && identical(_memoPickResolution, resolution)) return _memoPicked!;
    _memoPickSource = transactions;
    _memoPickResolution = resolution;
    return _memoPicked = [
      for (final t in transactions)
        if (t.id != pick.source.transactionId && canTakeRefund(t, currency: pick.currency, ledger: resolution)) t,
    ];
  }

  /// What the refund pays back of each picked expense, asked and linked:
  /// out of what is left of it now, not when the picking began.
  Future<void> _confirmRefundPick(List<Transaction> all, OffsetResolution offsets) async {
    final pick = widget.refundOf!;
    final s = ref.read(appStringsProvider);
    final service = ref.read(expenseOffsetServiceProvider);
    final picked = [
      for (final t in all)
        if (_selection.contains(t.id)) t,
    ]..sort((a, b) => a.valueDate.compareTo(b.valueDate));
    if (picked.isEmpty) return;
    final refund = await service.amountOf(pick.source);
    if (refund == null || !mounted) return;
    final left = refund.amount - await service.usedOf(pick.source);
    if (!mounted) return;
    final amounts = await showDialog<Map<int, double>>(
      context: context,
      builder: (_) => _RefundAllocationDialog(
        pick: RefundPick(source: pick.source, currency: pick.currency, left: left),
        expenses: picked,
        offsets: offsets,
      ),
    );
    if (amounts == null || amounts.isEmpty || !mounted) return;
    try {
      await service.link(pick.source, amounts);
    } on ArgumentError catch (e) {
      _log.warning('refund link refused: $e');
      if (mounted) showInfoSnack(context, s.refundLinkRefused);
      return;
    }
    if (!mounted) return;
    showInfoSnack(context, s.refundLinkedSnack(amounts.length));
    Navigator.pop(context);
  }
}

/// The picker's bottom bar: how many expenses are picked, and the button
/// that goes on to say how much of each the refund pays back.
class _RefundPickBar extends StatelessWidget {
  final SelectionController<int> selection;
  final VoidCallback onConfirm;
  final AppStrings s;
  const _RefundPickBar({required this.selection, required this.onConfirm, required this.s});

  @override
  Widget build(BuildContext context) => ListenableBuilder(
    listenable: selection,
    builder: (context, _) {
      final count = selection.count;
      return Material(
        elevation: 8,
        color: Theme.of(context).colorScheme.surfaceContainerHighest,
        child: SafeArea(
          top: false,
          child: Padding(
            padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
            child: Row(
              children: [
                IconButton(icon: const Icon(Icons.close), tooltip: s.cancel, onPressed: count == 0 ? null : selection.clear),
                const SizedBox(width: 4),
                Expanded(child: Text(s.nSelected(count), overflow: TextOverflow.ellipsis)),
                FilledButton(
                  key: const Key('refundPickConfirm'),
                  onPressed: count == 0 ? null : onConfirm,
                  child: Text(s.refundPickConfirm(count)),
                ),
              ],
            ),
          ),
        ),
      );
    },
  );
}

/// How much of each picked expense the refund pays back: each prefilled with
/// what is left of it, while the refund lasts (oldest first). The amounts
/// are read in the locale; Link is off while one cannot be read, is not
/// positive, or more than what is left of its expense, or while they add up
/// to more than what is left of the refund.
class _RefundAllocationDialog extends ConsumerStatefulWidget {
  final RefundPick pick;
  final List<Transaction> expenses;
  final OffsetResolution offsets;
  const _RefundAllocationDialog({required this.pick, required this.expenses, required this.offsets});

  @override
  ConsumerState<_RefundAllocationDialog> createState() => _RefundAllocationDialogState();
}

class _RefundAllocationDialogState extends ConsumerState<_RefundAllocationDialog> {
  late final String _locale = ref.read(appLocaleProvider).value ?? Platform.localeName;
  late final _amountFmt = fmt.amountFormat(_locale);
  late final Map<int, TextEditingController> _amounts;

  /// What is left of [t] to come back, positive.
  double _leftOf(Transaction t) => -widget.offsets.netOf(t);

  @override
  void initState() {
    super.initState();
    // In cents: the prefilled figures carry no rounding noise.
    var refundLeft = _cents(widget.pick.left);
    _amounts = {
      for (final t in widget.expenses)
        t.id: TextEditingController(
          text: () {
            final expenseLeft = _cents(_leftOf(t));
            final take = expenseLeft < refundLeft ? expenseLeft : refundLeft;
            refundLeft -= take;
            return take <= 0 ? '' : fmt.editableFigure(take / 100, _amountFmt, locale: _locale);
          }(),
        ),
    };
  }

  @override
  void dispose() {
    for (final c in _amounts.values) {
      c.dispose();
    }
    super.dispose();
  }

  ({double? value, bool invalid}) _read(int id) => fmt.readOptionalNumber(_amounts[id]!.text, locale: _locale);

  static int _cents(double v) => (v * 100).round();

  @override
  Widget build(BuildContext context) {
    final s = ref.watch(appStringsProvider);
    final dateFmt = fmt.shortDateFormat(_locale);
    final money = fmt.currencyFormat(_locale, currencySymbol(widget.pick.currency));
    final theme = Theme.of(context);
    var total = 0, problems = false;
    final errors = <int, String?>{};
    for (final t in widget.expenses) {
      final read = _read(t.id);
      final v = read.value;
      String? error;
      if (read.invalid) {
        error = s.invalidNumber;
      } else if (v != null && _cents(v) > _cents(_leftOf(t))) {
        error = s.refundTooMuch;
      } else if (v != null && _cents(v) < 0) {
        error = s.invalidNumber;
      }
      errors[t.id] = error;
      if (error != null) problems = true;
      if (v != null && error == null) total += _cents(v);
    }
    final over = total > _cents(widget.pick.left);
    final canLink = !problems && !over && total > 0;

    return AlertDialog(
      title: Text(s.refundAllocateTitle),
      content: SizedBox(
        width: 480,
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            PrivacySentence(
              s.refundLeftOf(privacySlot(0), privacySlot(1)),
              figures: [money.format((_cents(widget.pick.left) - total) / 100), money.format(widget.pick.left)],
              key: const Key('refundLeft'),
              style: theme.textTheme.bodyMedium?.copyWith(color: over ? theme.colorScheme.error : null, fontWeight: FontWeight.w600),
            ),
            const SizedBox(height: 8),
            Flexible(
              child: ListView(
                shrinkWrap: true,
                children: [
                  for (final t in widget.expenses)
                    Padding(
                      padding: const EdgeInsets.symmetric(vertical: 6),
                      child: Row(
                        children: [
                          Expanded(
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                Text(t.description.isNotEmpty ? t.description : s.noDescription, maxLines: 1, overflow: TextOverflow.ellipsis),
                                Text(dateFmt.format(t.valueDate), style: theme.textTheme.bodySmall),
                                PrivacySentence(
                                  s.refundExpenseLeft(privacySlot(0)),
                                  figures: [money.format(_leftOf(t))],
                                  style: theme.textTheme.bodySmall,
                                ),
                              ],
                            ),
                          ),
                          const SizedBox(width: 12),
                          SizedBox(
                            width: 140,
                            child: TextField(
                              key: ValueKey('refundAmount_${t.id}'),
                              controller: _amounts[t.id],
                              keyboardType: const TextInputType.numberWithOptions(decimal: true),
                              decoration: InputDecoration(isDense: true, border: const OutlineInputBorder(), errorText: errors[t.id]),
                              onChanged: (_) => setState(() {}),
                            ),
                          ),
                        ],
                      ),
                    ),
                ],
              ),
            ),
          ],
        ),
      ),
      actions: [
        TextButton(onPressed: () => Navigator.pop(context), child: Text(s.cancel)),
        FilledButton(
          key: const Key('refundLink'),
          onPressed: canLink
              ? () => Navigator.pop(context, {
                  for (final t in widget.expenses)
                    if (_read(t.id).value case final v? when _cents(v) > 0) t.id: _cents(v) / 100,
                })
              : null,
          child: Text(s.refundLink),
        ),
      ],
    );
  }
}
