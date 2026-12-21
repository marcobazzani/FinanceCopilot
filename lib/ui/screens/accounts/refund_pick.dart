part of 'account_detail_screen.dart';

/// What picking the expenses a refund pays back starts from: the refund
/// ([source]), its currency, and what is left of it to use ([left]). An
/// inflow in an income category ([incomeInflow]: a salary) is income but
/// for the part of it that is a refund: the picker asks for that part
/// instead of offering all of it.
class RefundPick {
  final RefundSource source;
  final String currency;
  final double left;
  final bool incomeInflow;
  const RefundPick({required this.source, required this.currency, required this.left, this.incomeInflow = false});
}

/// Opens All accounts, with its filters, on the expenses [source] can pay
/// back, to say how much of it is a refund, pick them and say how much of
/// each. Says so instead when nothing is left of the refund.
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
  final category = refund.categoryId == null ? null : ref.read(categoriesByIdProvider)[refund.categoryId];
  await Navigator.push(
    context,
    MaterialPageRoute(
      builder: (_) => AccountDetailScreen(
        account: buildAllAccountsVirtual(s.allAccounts),
        refundOf: RefundPick(source: source, currency: refund.currency, left: left, incomeInflow: category?.type == CategoryType.income),
      ),
    ),
  );
}

/// The refund part typed in the picker ([text], in [locale]): in cents, and
/// what is wrong with it (null when nothing is: an empty field is 0 cents).
({int cents, String? error}) _readRefundPart(String text, {required double left, required String locale, required AppStrings s}) {
  final read = fmt.readOptionalNumber(text, locale: locale);
  if (read.invalid) return (cents: 0, error: s.invalidNumber);
  final value = read.value;
  if (value == null) return (cents: 0, error: null);
  final cents = (value * 100).round();
  if (cents <= 0) return (cents: 0, error: s.invalidNumber);
  if (cents > (left * 100).round()) return (cents: 0, error: s.refundTooMuch);
  return (cents: cents, error: null);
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

  /// What the refund part starts at: all that is left of the refund, but
  /// nothing of an income inflow, whose refund part the user says.
  String _initialRefundPart() {
    final pick = widget.refundOf;
    if (pick == null || pick.incomeInflow) return '';
    final locale = ref.read(appLocaleProvider).value ?? Platform.localeName;
    return fmt.editableFigure(pick.left, fmt.amountFormat(locale), locale: locale);
  }

  /// What the refund pays back of each picked expense, asked and linked: out
  /// of the refund part typed, and of what is left of the refund now, not
  /// when the picking began.
  Future<void> _confirmRefundPick(List<Transaction> all, OffsetResolution offsets) async {
    final pick = widget.refundOf!;
    final s = ref.read(appStringsProvider);
    final locale = ref.read(appLocaleProvider).value ?? Platform.localeName;
    final part = _readRefundPart(_refundPartCtrl.text, left: pick.left, locale: locale, s: s);
    if (part.cents <= 0 || part.error != null) return;
    final service = ref.read(expenseOffsetServiceProvider);
    final picked = [
      for (final t in all)
        if (_selection.contains(t.id)) t,
    ]..sort((a, b) => a.valueDate.compareTo(b.valueDate));
    if (picked.isEmpty) return;
    final refund = await service.amountOf(pick.source);
    if (refund == null || !mounted) return;
    final leftNow = ((refund.amount - await service.usedOf(pick.source)) * 100).round();
    if (!mounted) return;
    final amounts = await showDialog<Map<int, double>>(
      context: context,
      builder: (_) => _RefundAllocationDialog(
        pick: RefundPick(source: pick.source, currency: pick.currency, left: (part.cents < leftNow ? part.cents : leftNow) / 100),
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

/// The top of the picker: how much of the inflow or record is a refund
/// (masked: position size, what is still free of it), what to do, and which
/// rows are listed. On an income inflow, where a payslip's refund already in
/// Income belongs.
class _RefundPickHeader extends StatelessWidget {
  final RefundPick pick;
  final TextEditingController part;
  final String locale;
  final AppStrings s;
  const _RefundPickHeader({required this.pick, required this.part, required this.locale, required this.s});

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final money = fmt.currencyFormat(locale, currencySymbol(pick.currency));
    return ListenableBuilder(
      listenable: part,
      builder: (context, _) => Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              SizedBox(
                width: 220,
                child: TextField(
                  key: const Key('refundPart'),
                  controller: part,
                  keyboardType: const TextInputType.numberWithOptions(decimal: true),
                  decoration: InputDecoration(
                    isDense: true,
                    border: const OutlineInputBorder(),
                    labelText: s.refundPartLabel,
                    errorText: _readRefundPart(part.text, left: pick.left, locale: locale, s: s).error,
                    helper: PrivacySentence(
                      s.refundPartFree(privacySlot(0)),
                      figures: [money.format(pick.left)],
                      key: const Key('refundPartFree'),
                    ),
                  ),
                ),
              ),
              const SizedBox(width: 12),
              Expanded(
                child: Padding(
                  padding: const EdgeInsets.only(top: 8),
                  child: Text(s.refundPickInstructions, style: theme.textTheme.bodyMedium?.copyWith(fontWeight: FontWeight.w600)),
                ),
              ),
            ],
          ),
          if (pick.incomeInflow) ...[
            const SizedBox(height: 6),
            Text(s.refundPartIncomeHint, key: const Key('refundPartIncomeHint'), style: theme.textTheme.bodySmall),
          ],
          const SizedBox(height: 4),
          Text(s.refundPickOnly(pick.currency), style: theme.textTheme.bodySmall),
        ],
      ),
    );
  }
}

/// The picker's bottom bar: how many expenses are picked, and the button
/// that goes on to say how much of each the refund pays back — once the
/// refund part can be used.
class _RefundPickBar extends StatelessWidget {
  final SelectionController<int> selection;
  final TextEditingController part;
  final bool Function() partUsable;
  final VoidCallback onConfirm;
  final AppStrings s;
  const _RefundPickBar({required this.selection, required this.part, required this.partUsable, required this.onConfirm, required this.s});

  @override
  Widget build(BuildContext context) => ListenableBuilder(
    listenable: Listenable.merge([selection, part]),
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
                  onPressed: count == 0 || !partUsable() ? null : onConfirm,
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
/// positive, or more than what is left of its expense, and until they add up
/// to the whole refund ([RefundPick.left]: the refund part): a refund more
/// than the picked expenses can take is no link to make, it says so.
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
    final part = _cents(widget.pick.left);
    final over = total > part;
    // What the picked expenses can still take, all together: less than the
    // refund, and no amounts make the link.
    final room = widget.expenses.fold<int>(0, (a, t) => a + _cents(_leftOf(t)));
    final ({String template, List<String> figures})? shortfall = room < part
        ? (template: s.refundOverExpenses(privacySlot(0), privacySlot(1)), figures: [money.format(part / 100), money.format(room / 100)])
        : (!problems && !over && total < part
              ? (template: s.refundLeftToAssign(privacySlot(0)), figures: [money.format((part - total) / 100)])
              : null);
    final canLink = !problems && total == part && total > 0;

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
            if (shortfall != null) ...[
              const SizedBox(height: 4),
              PrivacySentence(
                shortfall.template,
                figures: shortfall.figures,
                key: const Key('refundShortfall'),
                style: theme.textTheme.bodySmall?.copyWith(color: theme.colorScheme.error),
              ),
            ],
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
