part of 'account_detail_screen.dart';

/// What picking the expenses a refund pays back starts from: the refund
/// ([source]), its currency, and what is left of it to use ([left]). An inflow
/// that is a payslip's credit carrying a refund record in Income is that
/// record ([payslipDay]: its day), so the refund counts once; an inflow its
/// Income records already hold as income ([recordedAsIncome]: their day) can
/// be no refund as well.
class RefundPick {
  final RefundSource source;
  final String currency;
  final double left;
  final DateTime? payslipDay;
  final DateTime? recordedAsIncome;
  const RefundPick({required this.source, required this.currency, required this.left, this.payslipDay, this.recordedAsIncome});
}

/// Opens All accounts, with its filters, on the expenses [source] can pay
/// back, to pick them; the refund is all of what is left of it, unless told
/// less. An inflow carrying a payslip's refund record is that record. Says so
/// instead when nothing is left of the refund.
Future<void> openRefundPicker(BuildContext context, WidgetRef ref, RefundSource source) async {
  final s = ref.read(appStringsProvider);
  final offsets = ref.read(expenseOffsetServiceProvider);
  var src = source;
  DateTime? payslipDay, recordedAsIncome;
  if (source.transactionId case final id?) {
    final held = await offsets.recordsHeldBy(id);
    if (held.refundRecordId case final record?) {
      src = RefundSource.income(record);
      payslipDay = (await ref.read(incomeServiceProvider).getById(record)).valueDate;
    }
    recordedAsIncome = held.recordedAsIncome;
  }
  final refund = await offsets.amountOf(src);
  if (refund == null) return;
  final left = refund.amount - await offsets.usedOf(src);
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
        refundOf: RefundPick(source: src, currency: refund.currency, left: left, payslipDay: payslipDay, recordedAsIncome: recordedAsIncome),
      ),
    ),
  );
}

/// The refund amount typed in the picker ([text], in [locale]): in cents, and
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

/// What the refund gives each of [picked], in cents: oldest first, each what
/// is left of it to come back ([leftOf]), while the [refund] lasts.
Map<int, int> _allocateRefund(List<Transaction> picked, int refund, int Function(Transaction) leftOf) {
  var rest = refund;
  final out = <int, int>{};
  for (final t in [...picked]..sort((a, b) => a.valueDate.compareTo(b.valueDate))) {
    final take = leftOf(t) < rest ? leftOf(t) : rest;
    if (take > 0) out[t.id] = take;
    rest -= take;
  }
  return out;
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

  /// What the refund amount starts at: all that is left of the refund.
  String _initialRefundPart() {
    final pick = widget.refundOf;
    if (pick == null) return '';
    final locale = ref.read(appLocaleProvider).value ?? Platform.localeName;
    return fmt.editableFigure(pick.left, fmt.amountFormat(locale), locale: locale);
  }

  /// The refund amount set to [cents], as the bar offers it.
  void _setRefundPart(int cents) {
    final locale = ref.read(appLocaleProvider).value ?? Platform.localeName;
    _refundPartCtrl.text = fmt.editableFigure(cents / 100, fmt.amountFormat(locale), locale: locale);
  }

  /// Links the refund to the picked expenses: for [amounts] (expense id →
  /// cents), or — with none — for amounts said expense by expense in the
  /// allocation dialog. Out of the refund amount typed and of what is left
  /// of the refund now, not when the picking began.
  Future<void> _linkRefund(List<Transaction> all, OffsetResolution offsets, {Map<int, int>? amounts}) async {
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
    final Map<int, double>? linked;
    if (amounts != null) {
      linked = {for (final e in amounts.entries) e.key: e.value / 100};
    } else {
      linked = await showDialog<Map<int, double>>(
        context: context,
        builder: (_) => _RefundAllocationDialog(
          pick: RefundPick(source: pick.source, currency: pick.currency, left: (part.cents < leftNow ? part.cents : leftNow) / 100),
          expenses: picked,
          offsets: offsets,
        ),
      );
    }
    if (linked == null || linked.isEmpty || !mounted) return;
    try {
      await service.link(pick.source, linked);
    } on ArgumentError catch (e) {
      _log.warning('refund link refused: $e');
      if (mounted) showInfoSnack(context, s.refundLinkRefused);
      return;
    }
    if (!mounted) return;
    showInfoSnack(context, s.refundLinkedSnack(linked.length));
    Navigator.pop(context);
  }
}

/// The top of the picker: the refund amount, all of what is left of the
/// refund unless told less (masked: position size, what is still free of
/// it); a payslip's refund says it is that record.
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
      builder: (context, _) => Row(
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
                helper: PrivacySentence(s.refundPartFree(privacySlot(0)), figures: [money.format(pick.left)], key: const Key('refundPartFree')),
              ),
            ),
          ),
          if (pick.payslipDay case final day?) ...[
            const SizedBox(width: 12),
            Expanded(
              child: Padding(
                padding: const EdgeInsets.only(top: 8),
                child: Text(
                  s.refundFromPayslip(fmt.shortDateFormat(locale).format(day)),
                  key: const Key('refundFromPayslip'),
                  style: theme.textTheme.bodyMedium,
                ),
              ),
            ),
          ],
        ],
      ),
    );
  }
}

/// The picker's bottom bar: what linking would do with the expenses picked,
/// and Link. The refund goes to them oldest first, each for what is left of
/// it to come back, and all of it is to be used: when it cannot be, the bar
/// says why, with the fix a tap away (Use only what the expenses can take).
/// Edit amounts says how much of each instead. Amounts are position size:
/// masked.
class _RefundPickBar extends StatelessWidget {
  final RefundPick pick;
  final SelectionController<int> selection;
  final TextEditingController part;
  final List<Transaction> Function() refundable;
  final OffsetResolution offsets;
  final String locale;
  final AppStrings s;
  final void Function(Map<int, int> amounts) onLink;
  final VoidCallback onEditAmounts;
  final void Function(int cents) onUseOnly;
  const _RefundPickBar({
    required this.pick,
    required this.selection,
    required this.part,
    required this.refundable,
    required this.offsets,
    required this.locale,
    required this.s,
    required this.onLink,
    required this.onEditAmounts,
    required this.onUseOnly,
  });

  @override
  Widget build(BuildContext context) => ListenableBuilder(
    listenable: Listenable.merge([selection, part]),
    builder: (context, _) {
      final theme = Theme.of(context);
      final money = fmt.currencyFormat(locale, currencySymbol(pick.currency));
      String m(int cents) => money.format(cents / 100);
      final picked = [
        for (final t in refundable())
          if (selection.contains(t.id)) t,
      ];
      int leftOf(Transaction t) => (-offsets.netOf(t) * 100).round();
      final read = _readRefundPart(part.text, left: pick.left, locale: locale, s: s);
      final room = picked.fold<int>(0, (a, t) => a + leftOf(t));
      final amounts = _allocateRefund(picked, read.cents, leftOf);

      // What linking would do, or why it cannot.
      final ({String template, List<String> figures, bool error})? say;
      var canLink = false;
      int? useOnly;
      if (pick.recordedAsIncome case final day?) {
        say = (template: s.refundSalaryRecorded(fmt.shortDateFormat(locale).format(day)), figures: const [], error: true);
      } else if (picked.isEmpty) {
        say = (template: s.refundPickTapHint, figures: const [], error: false);
      } else if (read.error != null || read.cents <= 0) {
        // The field says what is wrong with it; the bar, where to look.
        say = (template: read.error != null ? s.refundFixAmount : s.refundPartMissing, figures: const [], error: true);
      } else if (room < read.cents) {
        say = (template: s.refundOverExpenses(privacySlot(0), privacySlot(1)), figures: [m(read.cents), m(room)], error: true);
        useOnly = room;
      } else {
        canLink = true;
        final one = picked.length == 1 ? picked.single : null;
        if (one == null) {
          say = (template: s.refundOnMany(privacySlot(0), picked.length), figures: [m(read.cents)], error: false);
        } else {
          final after = leftOf(one) - read.cents;
          final name = one.description.isNotEmpty ? one.description : s.noDescription;
          say = after <= 0
              ? (template: s.refundOnOneInFull(privacySlot(0), name), figures: [m(read.cents)], error: false)
              : (template: s.refundOnOne(privacySlot(0), name, privacySlot(1)), figures: [m(read.cents), m(after)], error: false);
        }
      }
      return Material(
        elevation: 8,
        color: theme.colorScheme.surfaceContainerHighest,
        child: SafeArea(
          top: false,
          child: Padding(
            padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
            child: Row(
              children: [
                IconButton(icon: const Icon(Icons.close), tooltip: s.cancel, onPressed: picked.isEmpty ? null : selection.clear),
                const SizedBox(width: 4),
                Expanded(
                  child: PrivacySentence(
                    say.template,
                    figures: say.figures,
                    key: const Key('refundPickSummary'),
                    style: theme.textTheme.bodyMedium?.copyWith(color: say.error ? theme.colorScheme.error : null),
                  ),
                ),
                if (useOnly case final cents? when cents > 0)
                  TextButton(
                    key: const Key('refundUseOnly'),
                    onPressed: () => onUseOnly(cents),
                    child: PrivacySentence(s.refundUseOnly(privacySlot(0)), figures: [m(cents)]),
                  ),
                TextButton(
                  key: const Key('refundEditAmounts'),
                  onPressed: picked.isEmpty || pick.recordedAsIncome != null || read.cents <= 0 || read.error != null ? null : onEditAmounts,
                  child: Text(s.refundEditAmounts),
                ),
                const SizedBox(width: 4),
                FilledButton(key: const Key('refundPickLink'), onPressed: canLink ? () => onLink(amounts) : null, child: Text(s.refundLink)),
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
