part of 'account_detail_screen.dart';

/// What picking the expenses a refund pays back starts from: the refund
/// ([source]), its currency, and what is left of it to use ([left]). An inflow
/// that is a payslip's credit carrying a refund record in Income is that
/// record ([payslipDay]: its day), so the refund counts once; an inflow its
/// Income records already hold as income ([recordedAsIncome]: their day) can
/// be no refund as well. A relink ([replacing]: the link, and what its
/// expense is called) moves a link of the refund to other expenses: what it
/// holds is in [left], and its expense can take it back.
class RefundPick {
  final RefundSource source;
  final String currency;
  final double left;
  final DateTime? payslipDay;
  final DateTime? recordedAsIncome;
  final ({ExpenseOffset link, String expense})? replacing;
  const RefundPick({
    required this.source,
    required this.currency,
    required this.left,
    this.payslipDay,
    this.recordedAsIncome,
    this.replacing,
  });

  /// The links the one made replaces: what [ExpenseOffsetService.link]
  /// deletes first.
  Set<int> get replacedIds => {?replacing?.link.id};
}

/// Opens All accounts, with its filters, on the expenses [source] can pay
/// back, to pick them; the refund is all of what is left of it, unless told
/// less. An insurance refund can list only the expenses it pays back under a
/// coverage ([_RefundCoverageFilter]). An inflow carrying a payslip's refund
/// record is that record. Says so instead when nothing is left of the refund.
/// With [replacing], a relink: the link's own refund, all it holds free again
/// and offered first, the expenses listed as if it were gone.
Future<void> openRefundPicker(
  BuildContext context,
  WidgetRef ref,
  RefundSource source, {
  ({ExpenseOffset link, String expense})? replacing,
}) async {
  final s = ref.read(appStringsProvider);
  final offsets = ref.read(expenseOffsetServiceProvider);
  var src = source;
  DateTime? payslipDay, recordedAsIncome;
  if (source.transactionId case final id? when replacing == null) {
    final held = await offsets.recordsHeldBy(id);
    if (held.refundRecordId case final record?) {
      src = RefundSource.income(record);
      payslipDay = (await ref.read(incomeServiceProvider).getById(record)).valueDate;
    }
    recordedAsIncome = held.recordedAsIncome;
  }
  final refund = await offsets.amountOf(src);
  if (refund == null) return;
  final left = refund.amount - await offsets.usedOf(src, excluding: {?replacing?.link.id});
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
        refundOf: RefundPick(
          source: src,
          currency: refund.currency,
          left: left,
          payslipDay: payslipDay,
          recordedAsIncome: recordedAsIncome,
          replacing: replacing,
        ),
      ),
    ),
  );
}

/// Edits the link [link]: what it pays back, within what its refund and its
/// expense leave ([ExpenseOffsetService.roomOf]); or its refund moved to other
/// expenses, in the picker, the link replaced. [title] names its other side as
/// the list of links does, [expense] its expense.
Future<void> editRefundLink(BuildContext context, WidgetRef ref, ExpenseOffset link, {required String title, required String expense}) async {
  final s = ref.read(appStringsProvider);
  final service = ref.read(expenseOffsetServiceProvider);
  final source = RefundSource.of(link);
  final (room, refund) = (await service.roomOf(link.id), await service.amountOf(source));
  if (room == null || refund == null || !context.mounted) return;
  final edit = await showDialog<({double? amount, bool relink})>(
    context: context,
    builder: (_) => _RefundLinkDialog(link: link, title: title, room: room, currency: refund.currency),
  );
  if (edit == null || !context.mounted) return;
  if (edit.relink) return openRefundPicker(context, ref, source, replacing: (link: link, expense: expense));
  final amount = edit.amount;
  if (amount == null) return;
  try {
    await service.setAmount(link.id, amount);
  } on ArgumentError catch (e) {
    _log.warning('refund link amount refused: $e');
    if (context.mounted) showInfoSnack(context, s.refundLinkRefused);
    return;
  }
  if (context.mounted) showInfoSnack(context, s.refundLinkUpdatedSnack);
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

/// The refund amount typed ([text]) in cents, when it can be used: null while
/// it is missing or wrong (see [_readRefundPart]).
int? _usableRefundPart(String text, {required double left, required String locale, required AppStrings s}) {
  final read = _readRefundPart(text, left: left, locale: locale, s: s);
  return read.error == null && read.cents > 0 ? read.cents : null;
}

/// The share covered typed in the coverage filter ([text], in [locale]), in
/// percent, and what is wrong with it (null when nothing is): more than 0, at
/// most 100.
({double? percent, String? error}) _readCoveredPercent(String text, {required String locale, required AppStrings s}) {
  final value = fmt.readOptionalNumber(text, locale: locale).value;
  if (value == null || value <= 0 || value > 100) return (percent: null, error: s.refundCoveredInvalid);
  return (percent: value, error: null);
}

/// The deductible typed in the coverage filter ([text], in [locale]), in
/// cents, and what is wrong with it (null when nothing is: an empty field is
/// no deductible).
({int? cents, String? error}) _readDeductible(String text, {required String locale, required AppStrings s}) {
  final read = fmt.readOptionalNumber(text, locale: locale);
  final cents = ((read.value ?? 0) * 100).round();
  if (read.invalid || cents < 0) return (cents: null, error: s.invalidNumber);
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

  /// What the refund amount starts at: all that is left of the refund; on a
  /// relink, what the link held.
  String _initialRefundPart() {
    final pick = widget.refundOf;
    if (pick == null) return '';
    final locale = ref.read(appLocaleProvider).value ?? Platform.localeName;
    return fmt.editableFigure(pick.replacing?.link.amount ?? pick.left, fmt.amountFormat(locale), locale: locale);
  }

  /// The coverage the listed expenses are paid back under, and the refund
  /// amount they are matched against, in cents: null while the filter is
  /// off, or while the refund amount cannot be read.
  ({RefundCoverage coverage, int refundCents})? _appliedCoverage() {
    final pick = widget.refundOf;
    final coverage = _coverage;
    if (pick == null || coverage == null) return null;
    final locale = ref.read(appLocaleProvider).value ?? Platform.localeName;
    final refund = _usableRefundPart(_refundPartCtrl.text, left: pick.left, locale: locale, s: ref.read(appStringsProvider));
    return refund == null ? null : (coverage: coverage, refundCents: refund);
  }

  /// The rows the picker lists: those the refund can pay back
  /// ([_refundable]) and, under a coverage, only the expenses the coverage
  /// pays the refund amount back of (of their whole amount). Kept while none
  /// of them changes.
  List<Transaction> _listedForRefund(List<Transaction> transactions, LedgerResolution? resolution) {
    final refundable = _refundable(transactions, resolution);
    final applied = _appliedCoverage();
    if (applied == null) return refundable;
    if (identical(_memoCoverSource, refundable) && _memoCoverKey == applied) return _memoCovered!;
    _memoCoverSource = refundable;
    _memoCoverKey = applied;
    return _memoCovered = [
      for (final t in refundable)
        if (applied.coverage.matches(expenseCents: (-t.amount * 100).round(), refundCents: applied.refundCents)) t,
    ];
  }

  /// The refund amount set to [cents], as the bar offers it.
  void _setRefundPart(int cents) {
    final locale = ref.read(appLocaleProvider).value ?? Platform.localeName;
    _refundPartCtrl.text = fmt.editableFigure(cents / 100, fmt.amountFormat(locale), locale: locale);
  }

  /// Links the refund to the picked expenses: for [amounts] (expense id →
  /// cents), or — with none — for amounts said expense by expense in the
  /// allocation dialog. Out of the refund amount typed and of what is left
  /// of the refund now, not when the picking began; a relink replaces its
  /// link in the same write.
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
    final leftNow = ((refund.amount - await service.usedOf(pick.source, excluding: pick.replacedIds)) * 100).round();
    if (!mounted) return;
    final Map<int, double>? linked;
    if (amounts != null) {
      linked = {for (final e in amounts.entries) e.key: e.value / 100};
    } else {
      linked = await showDialog<Map<int, double>>(
        context: context,
        builder: (_) => _RefundAllocationDialog(
          pick: RefundPick(
            source: pick.source,
            currency: pick.currency,
            left: (part.cents < leftNow ? part.cents : leftNow) / 100,
            replacing: pick.replacing,
          ),
          expenses: picked,
          offsets: offsets,
        ),
      );
    }
    if (linked == null || linked.isEmpty || !mounted) return;
    try {
      await service.link(pick.source, linked, replacing: pick.replacedIds);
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
/// it); a payslip's refund says it is that record. Under it, the coverage
/// filter of an insurance refund ([onCoverageChanged]: the coverage it sets).
class _RefundPickHeader extends StatelessWidget {
  final RefundPick pick;
  final TextEditingController part;
  final String locale;
  final AppStrings s;
  final ValueChanged<RefundCoverage?> onCoverageChanged;
  const _RefundPickHeader({required this.pick, required this.part, required this.locale, required this.s, required this.onCoverageChanged});

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final money = fmt.currencyFormat(locale, currencySymbol(pick.currency));
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        ListenableBuilder(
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
                    helper: PrivacySentence(
                      s.refundPartFree(privacySlot(0)),
                      figures: [money.format(pick.left)],
                      key: const Key('refundPartFree'),
                    ),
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
        ),
        const SizedBox(height: 8),
        // A relink: the link the one made replaces.
        if (pick.replacing case final r?) ...[
          Text(s.refundRelinkFrom(r.expense), key: const Key('refundRelinkFrom'), style: theme.textTheme.bodyMedium),
          const SizedBox(height: 8),
        ],
        _RefundCoverageFilter(pick: pick, part: part, locale: locale, s: s, onChanged: onCoverageChanged),
      ],
    );
  }
}

/// The coverage filter of an insurance refund, which pays back a share of an
/// expense with at least a deductible not covered ([RefundCoverage]): once
/// turned on, it looks for the expense the refund amount ([part]) is of —
/// 80 at 80% is of 100, 80 at 100% with a deductible of 100 is of 180 — and
/// only the expenses within ±0.10 of it are listed. It says which expense it
/// looks for (masked: position size, like the refund it comes from); the
/// share and the deductible are terms of a policy, never masked. It starts
/// at 80% covered and no deductible; the usual shares and deductibles are a
/// tap away, any other is typed beside them. [onChanged] gets the coverage:
/// null while off, or while a figure cannot be read (the field says why).
class _RefundCoverageFilter extends StatefulWidget {
  final RefundPick pick;
  final TextEditingController part;
  final String locale;
  final AppStrings s;
  final ValueChanged<RefundCoverage?> onChanged;
  const _RefundCoverageFilter({required this.pick, required this.part, required this.locale, required this.s, required this.onChanged});

  @override
  State<_RefundCoverageFilter> createState() => _RefundCoverageFilterState();
}

class _RefundCoverageFilterState extends State<_RefundCoverageFilter> {
  var _on = false;
  late final _shareFigure = NumberFormat.decimalPattern(widget.locale);
  late final _percentCtrl = TextEditingController(text: _percentText(RefundCoverage.defaultPercent));
  late final _deductibleCtrl = TextEditingController(text: _deductibleText(0));

  String _percentText(double percent) => fmt.editableFigure(percent, _shareFigure, locale: widget.locale);

  String _deductibleText(int cents) => fmt.editableFigure(cents / 100, fmt.amountFormat(widget.locale), locale: widget.locale);

  @override
  void dispose() {
    _percentCtrl.dispose();
    _deductibleCtrl.dispose();
    super.dispose();
  }

  /// The coverage the fields say, while on and both can be read.
  RefundCoverage? _coverage() {
    if (!_on) return null;
    final percent = _readCoveredPercent(_percentCtrl.text, locale: widget.locale, s: widget.s).percent;
    final deductible = _readDeductible(_deductibleCtrl.text, locale: widget.locale, s: widget.s).cents;
    return percent == null || deductible == null ? null : RefundCoverage(percent: percent, deductibleCents: deductible);
  }

  void _changed() {
    setState(() {});
    widget.onChanged(_coverage());
  }

  @override
  Widget build(BuildContext context) {
    final s = widget.s;
    final theme = Theme.of(context);
    final money = fmt.currencyFormat(widget.locale, currencySymbol(widget.pick.currency));
    final share = NumberFormat.percentPattern(widget.locale)..maximumFractionDigits = 2;
    final percent = _readCoveredPercent(_percentCtrl.text, locale: widget.locale, s: s);
    final deductible = _readDeductible(_deductibleCtrl.text, locale: widget.locale, s: s);
    final coverage = _coverage();

    // A label, the presets, and the field a figure of one's own is typed in.
    Widget terms(String label, List<Widget> presets, Widget field) => Wrap(
      spacing: 6,
      runSpacing: 4,
      crossAxisAlignment: WrapCrossAlignment.center,
      children: [
        SizedBox(width: 96, child: Text(label, style: theme.textTheme.labelLarge)),
        ...presets,
        SizedBox(width: 140, child: field),
      ],
    );
    InputDecoration figure(String? error, {String? suffix}) =>
        InputDecoration(isDense: true, border: const OutlineInputBorder(), suffixText: suffix, errorText: error);

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        FilterChip(
          key: const Key('refundCoverageToggle'),
          avatar: const Icon(Icons.health_and_safety_outlined, size: 18),
          label: Text(s.refundCoverageFilter),
          selected: _on,
          onSelected: (on) {
            _on = on;
            _changed();
          },
          visualDensity: VisualDensity.compact,
        ),
        if (_on) ...[
          const SizedBox(height: 8),
          terms(
            s.refundCoveredLabel,
            [
              for (final p in RefundCoverage.percentPresets)
                ChoiceChip(
                  key: ValueKey('refundCovered_${p.round()}'),
                  label: Text(share.format(p / 100)),
                  selected: percent.percent == p,
                  onSelected: (_) {
                    _percentCtrl.text = _percentText(p);
                    _changed();
                  },
                  visualDensity: VisualDensity.compact,
                ),
            ],
            TextField(
              key: const Key('refundCoveredPercent'),
              controller: _percentCtrl,
              keyboardType: const TextInputType.numberWithOptions(decimal: true),
              decoration: figure(percent.error, suffix: '%'),
              onChanged: (_) => _changed(),
            ),
          ),
          const SizedBox(height: 6),
          terms(
            s.refundDeductibleLabel,
            [
              for (final cents in RefundCoverage.deductiblePresetsCents)
                ChoiceChip(
                  key: ValueKey('refundDeductible_${cents ~/ 100}'),
                  label: Text(money.format(cents / 100)),
                  selected: deductible.cents == cents,
                  onSelected: (_) {
                    _deductibleCtrl.text = _deductibleText(cents);
                    _changed();
                  },
                  visualDensity: VisualDensity.compact,
                ),
            ],
            TextField(
              key: const Key('refundDeductible'),
              controller: _deductibleCtrl,
              keyboardType: const TextInputType.numberWithOptions(decimal: true),
              decoration: figure(deductible.error, suffix: currencySymbol(widget.pick.currency)),
              onChanged: (_) => _changed(),
            ),
          ),
          if (coverage != null)
            // The expense it looks for, as the refund amount is typed.
            ListenableBuilder(
              listenable: widget.part,
              builder: (context, _) {
                final refund = _usableRefundPart(widget.part.text, left: widget.pick.left, locale: widget.locale, s: s);
                if (refund == null) return const SizedBox.shrink();
                final minimum = coverage.deductibleCents == 0
                    ? null
                    : s.refundCoverageMinimum(
                        coverage.percent == 100 ? null : share.format((100 - coverage.percent) / 100),
                        money.format(coverage.deductibleCents / 100),
                      );
                return Padding(
                  padding: const EdgeInsets.only(top: 6),
                  child: PrivacySentence(
                    s.refundCoverageSearch(privacySlot(0), money.format(RefundCoverage.toleranceCents / 100), minimum),
                    figures: [money.format(coverage.expenseCentsFor(refund) / 100)],
                    key: const Key('refundCoverageSearch'),
                    style: theme.textTheme.bodySmall,
                  ),
                );
              },
            ),
        ],
      ],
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

/// What the link [link] pays back, typed: at most [room], what its refund and
/// its expense leave (masked: position size). Save pops the amount; Link to
/// other expenses pops the relink; nothing when cancelled. [title] names the
/// link's other side.
class _RefundLinkDialog extends ConsumerStatefulWidget {
  final ExpenseOffset link;
  final String title;
  final double room;
  final String currency;
  const _RefundLinkDialog({required this.link, required this.title, required this.room, required this.currency});

  @override
  ConsumerState<_RefundLinkDialog> createState() => _RefundLinkDialogState();
}

class _RefundLinkDialogState extends ConsumerState<_RefundLinkDialog> {
  late final String _locale = ref.read(appLocaleProvider).value ?? Platform.localeName;
  late final _amount = TextEditingController(text: fmt.editableFigure(widget.link.amount, fmt.amountFormat(_locale), locale: _locale));

  @override
  void dispose() {
    _amount.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final s = ref.watch(appStringsProvider);
    final theme = Theme.of(context);
    final money = fmt.currencyFormat(_locale, currencySymbol(widget.currency));
    final read = _readRefundPart(_amount.text, left: widget.room, locale: _locale, s: s);
    final cents = read.error == null ? read.cents : 0;
    final canSave = cents > 0 && cents != (widget.link.amount * 100).round();
    return AlertDialog(
      title: Text(s.refundLinkEditTitle),
      content: SizedBox(
        width: 420,
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(widget.title, maxLines: 2, overflow: TextOverflow.ellipsis, style: theme.textTheme.bodyLarge),
            const SizedBox(height: 16),
            TextField(
              key: const Key('refundLinkAmount'),
              controller: _amount,
              keyboardType: const TextInputType.numberWithOptions(decimal: true),
              decoration: InputDecoration(
                border: const OutlineInputBorder(),
                labelText: s.refundPartLabel,
                errorText: read.error,
                helper: PrivacySentence(
                  s.refundLinkAtMost(privacySlot(0)),
                  figures: [money.format(widget.room)],
                  key: const Key('refundLinkRoom'),
                ),
              ),
              onChanged: (_) => setState(() {}),
            ),
          ],
        ),
      ),
      actions: [
        TextButton.icon(
          key: const Key('refundLinkRelink'),
          icon: const Icon(Icons.swap_horiz, size: 18),
          label: Text(s.refundRelink),
          onPressed: () => Navigator.pop(context, (amount: null, relink: true)),
        ),
        TextButton(onPressed: () => Navigator.pop(context), child: Text(s.cancel)),
        FilledButton(
          key: const Key('refundLinkSave'),
          onPressed: canSave ? () => Navigator.pop(context, (amount: cents / 100, relink: false)) : null,
          child: Text(s.save),
        ),
      ],
    );
  }
}
