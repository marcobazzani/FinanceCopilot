import 'package:drift/drift.dart' as drift;
import 'dart:io';
import 'package:finance_copilot/utils/dialogs.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import 'package:finance_copilot/database/database.dart';
import 'package:finance_copilot/database/tables.dart';
import 'package:finance_copilot/l10n/app_strings.dart';
import 'package:finance_copilot/services/classification/ledger_roles.dart';
import 'package:finance_copilot/services/providers/providers.dart';
import 'package:finance_copilot/ui/screens/accounts/refund_links_section.dart';
import 'package:finance_copilot/ui/screens/classification/transaction_classify_card.dart';
import 'package:finance_copilot/ui/screens/dashboard/dashboard_screen.dart' show currencySymbol;
import 'package:finance_copilot/ui/screens/events/event_detail_screen.dart';
import 'package:finance_copilot/ui/screens/events/transaction_actions.dart';
import 'package:finance_copilot/ui/widgets/category_ui.dart';
import 'package:finance_copilot/ui/widgets/edit_form_fields.dart';
import 'package:finance_copilot/ui/widgets/privacy_text.dart';
import 'package:finance_copilot/ui/widgets/raw_import_data_panel.dart';
import 'package:finance_copilot/utils/formatters.dart' as fmt;
import 'package:finance_copilot/utils/logger.dart';
import 'package:finance_copilot/utils/visualization_clock.dart' show dateOnly, editedDates;

final _log = getLogger('TransactionEditScreen');

/// Asks, then deletes [tx] — the service recomputes its account's balances —
/// and says whether it did. Behind the transaction's trashcan on this screen
/// and the ledger row's swipe.
Future<bool> confirmAndDeleteTransaction(BuildContext context, WidgetRef ref, Transaction tx) async {
  final s = ref.read(appStringsProvider);
  final transactions = ref.read(transactionServiceProvider);
  final confirmed = await showConfirmDialog(
    context,
    title: s.deleteTransactionTitle,
    content: s.cannotBeUndone,
    confirmLabel: s.delete,
    cancelLabel: s.cancel,
    confirmColor: Colors.red,
  );
  if (!confirmed) return false;
  _log.warning('deleting transaction id=${tx.id}');
  await transactions.delete(tx.id);
  return true;
}

/// Opens the transaction editor on [tx], with the account it is in: how every
/// place that shows a transaction opens it — a ledger row and its category
/// badge, the Cash Flow rows, the Sankey and explain lists.
Future<void> openTransactionEditor(BuildContext context, WidgetRef ref, Transaction tx) async {
  final account =
      ref.read(accountsProvider).value?.where((a) => a.id == tx.accountId).firstOrNull ??
      await ref.read(accountServiceProvider).getById(tx.accountId);
  if (!context.mounted) return;
  await Navigator.push(
    context,
    MaterialPageRoute(
      builder: (_) => TransactionEditScreen(transaction: tx, account: account),
    ),
  );
}

/// The transaction editor, the one place a transaction is worked on (see
/// [openTransactionEditor]), or the form of a new one.
///
/// An existing transaction shows, top to bottom: its fields, saved with
/// Save; then its classification card — the wizard's: a category, and the
/// rule that gives it, applied at once — or why the ledger leaves it no
/// category; the actions it takes, as a ledger row's menu offers them
/// ([transactionActionsFor]); what it is linked to (the event that accounts
/// for it, a credit line it was paid with, its refunds); and the cells it
/// was imported from. A new transaction is its fields and its category.
class TransactionEditScreen extends ConsumerStatefulWidget {
  final Transaction? transaction; // null = create new
  final Account account;

  const TransactionEditScreen({
    super.key,
    this.transaction,
    required this.account,
  });

  @override
  ConsumerState<TransactionEditScreen> createState() => _TransactionEditScreenState();
}

class _TransactionEditScreenState extends ConsumerState<TransactionEditScreen> {
  String get locale => ref.read(appLocaleProvider).value ?? Platform.localeName;
  final _formKey = GlobalKey<FormState>();
  late TextEditingController _amountCtrl;
  late TextEditingController _descCtrl;
  late TextEditingController _descFullCtrl;
  late TextEditingController _balanceCtrl;
  late TextEditingController _currencyCtrl;
  late TransactionStatus _status;
  late DateTime _selectedDate;

  /// A new transaction's category. An existing one's is the classification
  /// card's, applied at once: Save never writes it.
  int? _categoryId;
  bool _saving = false;

  /// Whether the account's balances are computed — asked of the ledger
  /// ([TransactionService.computesBalances]: its saved import config re-runs
  /// the running balance after every save, replacing a written one): 'Balance
  /// after' is then derived, so it is shown read-only and never sent. False
  /// until the answer has loaded, and for the accounts whose balances the
  /// ledger leaves as they are.
  bool _balanceComputed = false;

  /// The classification card's context (see [loadClassificationContext]), for
  /// the category and the ledger role the row had when it was loaded
  /// ([_classifiedFor]): loaded again once either changes. What went wrong
  /// when it could not be loaded.
  ClassificationContext? _classification;
  Object? _classificationError;
  ({int? categoryId, LedgerRole? role})? _classifiedFor;
  bool _classificationLoaded = false;

  bool get _isEditing => widget.transaction != null;

  @override
  void initState() {
    super.initState();
    final tx = widget.transaction;
    final locale = ref.read(appLocaleProvider).value ?? Platform.localeName;

    // A new row defaults to today's calendar day, never the clock time.
    _selectedDate = tx?.valueDate ?? dateOnly(DateTime.now());
    // Every digit of the stored figures: an untouched field saves unchanged.
    final amtFmt = fmt.amountFormat(locale);
    _amountCtrl = TextEditingController(
      text: tx != null ? fmt.editableFigure(tx.amount, amtFmt, locale: locale) : '',
    );
    _descCtrl = TextEditingController(text: tx?.description ?? '');
    _descFullCtrl = TextEditingController(text: tx?.descriptionFull ?? '');
    _balanceCtrl = TextEditingController(
      text: tx?.balanceAfter != null ? fmt.editableFigure(tx!.balanceAfter!, amtFmt, locale: locale) : '',
    );
    _currencyCtrl = TextEditingController(text: tx?.currency ?? widget.account.currency);
    _status = tx?.status ?? TransactionStatus.settled;
    _categoryId = tx?.categoryId;
    _loadBalanceSetting();
    if (tx != null) {
      // The card's context follows the row: loaded for it as opened, again
      // once its category or its ledger role changes.
      _classifyFor(tx, null);
      ref.listenManual(allTransactionsProvider, (_, _) => _reclassify());
      ref.listenManual(ledgerResolutionProvider, (_, _) => _reclassify());
    }
  }

  @override
  void dispose() {
    _amountCtrl.dispose();
    _descCtrl.dispose();
    _descFullCtrl.dispose();
    _balanceCtrl.dispose();
    _currencyCtrl.dispose();
    super.dispose();
  }

  /// The transaction as it is now: what was applied here (a category, an
  /// assignment) shows at once. The one the screen was opened with until the
  /// ledger has loaded.
  Transaction _liveTransaction(List<Transaction>? ledger) {
    final opened = widget.transaction!;
    return ledger?.where((t) => t.id == opened.id).firstOrNull ?? opened;
  }

  void _reclassify() {
    final tx = _liveTransaction(ref.read(allTransactionsProvider).value);
    _classifyFor(tx, ref.read(ledgerResolutionProvider).value?.roles[tx.id]);
  }

  /// Loads the classification card's context for [tx] unless it was loaded
  /// for its category and its ledger [role] already.
  void _classifyFor(Transaction tx, LedgerRole? role) {
    final key = (categoryId: tx.categoryId, role: role);
    if (key == _classifiedFor) return;
    _classifiedFor = key;
    void loaded(ClassificationContext? c, Object? error) {
      if (!mounted || _classifiedFor != key) return;
      setState(() {
        _classification = c;
        _classificationError = error;
        _classificationLoaded = true;
      });
    }

    loadClassificationContext(ref, tx.id).then(
      (c) => loaded(c, null),
      onError: (Object e) {
        _log.warning('classification context of transaction ${tx.id}: $e');
        loaded(null, e);
      },
    );
  }

  @override
  Widget build(BuildContext context) {
    final s = ref.watch(appStringsProvider);
    final Widget body;
    if (_isEditing) {
      final tx = _liveTransaction(ref.watch(allTransactionsProvider).value);
      // How the whole ledger explains the row, as its ledger row reads it:
      // why it takes no category, which actions it takes, what accounts for
      // it. Null until it has loaded.
      final resolution = ref.watch(ledgerResolutionProvider).value;
      final role = resolution?.roles[tx.id];
      body = Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          ..._fields(s),
          const Divider(height: 48),
          _category(tx, role, s),
          const SizedBox(height: 16),
          TransactionActionButtons(
            actions: transactionActionsFor(tx, role),
            s: s,
            onPressed: (a) => runTransactionAction(context, ref, tx, a),
          ),
          if (resolution?.adjustmentEvents[tx.id] case final eventId?)
            ListTile(
              key: const Key('txAccountedBy'),
              contentPadding: EdgeInsets.zero,
              leading: const Icon(Icons.link),
              title: Text(resolution!.adjustmentLabels[tx.id] ?? ''),
              trailing: const Icon(Icons.chevron_right),
              onTap: () => Navigator.push(context, MaterialPageRoute(builder: (_) => EventDetailScreen(eventId: eventId))),
            ),
          // The refunds linked to it, either side.
          RefundLinksSection.transaction(tx.id),
          if (widget.transaction!.rawMetadata != null) ...[const SizedBox(height: 12), RawImportDataPanel(widget.transaction!.rawMetadata!)],
        ],
      );
    } else {
      body = Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: _fields(s));
    }
    return Scaffold(
      appBar: AppBar(
        title: Text(_isEditing ? s.editTransactionTitle : s.newTransactionTitle),
        actions: [
          if (_isEditing)
            IconButton(
              icon: const Icon(Icons.delete_outline, color: Colors.red),
              tooltip: s.delete,
              onPressed: _confirmDelete,
            ),
        ],
      ),
      // One scroll view, every field built: Save validates them all, even
      // the ones scrolled out of sight.
      body: Form(
        key: _formKey,
        child: SingleChildScrollView(padding: const EdgeInsets.all(16), child: body),
      ),
    );
  }

  /// The row's classification card, the wizard's; or, for a row the ledger
  /// explains ([role]), the row and why it takes no category.
  Widget _category(Transaction tx, LedgerRole? role, AppStrings s) {
    final c = _classification;
    if (!_classificationLoaded) {
      return const Padding(
        padding: EdgeInsets.all(24),
        child: Center(child: CircularProgressIndicator()),
      );
    }
    if (c != null && role == null) {
      return TransactionClassifyCard(
        // A new card, its inputs reset, once the category changed.
        key: ValueKey(('classify', tx.id, c.rows.first.categoryId)),
        group: c.group,
        samples: c.rows,
        accountId: tx.accountId,
      );
    }
    final error = _classificationError;
    final why = error != null
        ? s.error(error)
        : role == null
        ? s.transactionNotClassifiable
        : s.notCategorizableBecause(s.ledgerRoleName(role));
    return Card(
      child: Padding(
        padding: const EdgeInsets.all(16),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            TransactionHeader.of(tx),
            const Divider(height: 24),
            Row(
              key: const Key('notCategorizableNote'),
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                const Icon(Icons.info_outline),
                const SizedBox(width: 12),
                Expanded(child: Text(why)),
              ],
            ),
          ],
        ),
      ),
    );
  }

  /// The fields, then Save (Create for a new transaction).
  List<Widget> _fields(AppStrings s) => [
    // Date picker
    DateFormField(
      date: _selectedDate,
      onPicked: (picked) => setState(() => _selectedDate = picked),
    ),
    const SizedBox(height: 12),

    // Amount
    TextFormField(
      controller: _amountCtrl,
      decoration: InputDecoration(
        labelText: '${s.amount} *',
        border: const OutlineInputBorder(),
        // An example the locale parser reads back: "-123,45" in it_IT.
        hintText: fmt.amountFormat(locale).format(-123.45),
      ),
      keyboardType: const TextInputType.numberWithOptions(decimal: true, signed: true),
      textInputAction: TextInputAction.next,
      validator: (v) => requiredNumberError(v, s, locale: locale),
    ),
    const SizedBox(height: 12),

    // Description
    TextFormField(
      controller: _descCtrl,
      decoration: InputDecoration(
        labelText: s.description,
        border: const OutlineInputBorder(),
      ),
      textInputAction: TextInputAction.next,
      maxLines: 1,
    ),
    const SizedBox(height: 12),

    // Full description
    TextFormField(
      controller: _descFullCtrl,
      decoration: InputDecoration(
        labelText: s.fullDescription,
        border: const OutlineInputBorder(),
      ),
      textInputAction: TextInputAction.next,
      maxLines: 3,
    ),
    const SizedBox(height: 12),

    // Balance after: typed, unless the account's balance setting computes it
    // (see _balanceComputed) — then it is a read-only position figure, masked
    // in privacy mode.
    if (_balanceComputed)
      InputDecorator(
        decoration: InputDecoration(
          labelText: s.balanceAfter,
          border: const OutlineInputBorder(),
          helperText: s.balanceAfterComputedHint,
          helperMaxLines: 2,
        ),
        baseStyle: Theme.of(context).textTheme.bodyLarge,
        isEmpty: widget.transaction?.balanceAfter == null,
        child: PrivacyText(
          widget.transaction?.balanceAfter == null ? '' : fmt.amountFormat(locale).format(widget.transaction!.balanceAfter!),
          style: Theme.of(context).textTheme.bodyLarge,
        ),
      )
    else
      TextFormField(
        controller: _balanceCtrl,
        decoration: InputDecoration(
          labelText: s.balanceAfter,
          border: const OutlineInputBorder(),
        ),
        keyboardType: const TextInputType.numberWithOptions(decimal: true, signed: true),
        textInputAction: TextInputAction.done,
        // Optional, but a typed balance the locale cannot read must be
        // flagged, not silently dropped on save.
        validator: (v) => fmt.readOptionalNumber(v ?? '', locale: locale).invalid ? s.invalidNumber : null,
      ),
    const SizedBox(height: 12),

    // Currency + Status row
    Row(
      children: [
        Expanded(
          child: TextFormField(
            controller: _currencyCtrl,
            decoration: InputDecoration(
              labelText: s.currency,
              border: const OutlineInputBorder(),
            ),
          ),
        ),
        const SizedBox(width: 12),
        Expanded(
          child: DropdownButtonFormField<TransactionStatus>(
            initialValue: _status,
            decoration: InputDecoration(
              labelText: s.statusLabel,
              border: const OutlineInputBorder(),
            ),
            items: TransactionStatus.values
                .map((status) => DropdownMenuItem(value: status, child: Text(s.transactionStatusName(status))))
                .toList(),
            onChanged: (v) => setState(() => _status = v!),
          ),
        ),
      ],
    ),

    // A new transaction's category: there is no row yet for a rule to learn
    // from, its classification card comes once it is saved.
    if (!_isEditing) ...[
      const SizedBox(height: 12),
      CategoryField(value: _categoryId, onChanged: (v) => setState(() => _categoryId = v)),
    ],

    const SizedBox(height: 24),
    FilledButton(
      onPressed: _saving ? null : _save,
      child: Text(_isEditing ? s.saveChanges : s.createTransaction),
    ),
  ];

  /// Reads whether the account's balances are computed (see [_balanceComputed]).
  Future<void> _loadBalanceSetting() async {
    final computed = await ref.read(transactionServiceProvider).computesBalances(widget.account.id);
    if (mounted && computed) setState(() => _balanceComputed = true);
  }

  Future<void> _save() async {
    // A second tap while the first save is in flight must not insert twice.
    if (_saving || !_formKey.currentState!.validate()) return;

    final amount = fmt.tryParseLocalized(_amountCtrl.text, locale: locale)!;
    // A computed balance is not sent: the ledger recomputes it after the save.
    final balance = _balanceComputed || _balanceCtrl.text.isEmpty ? null : fmt.tryParseLocalized(_balanceCtrl.text, locale: locale);
    final svc = ref.read(transactionServiceProvider);
    setState(() => _saving = true);
    try {
      if (_isEditing) {
        final tx = widget.transaction!;
        // The refunds linked to it must still fit: unlinked first, never
        // stretched or dropped by an edit.
        final conflict = await ref
            .read(expenseOffsetServiceProvider)
            .conflictForTransaction(tx.id, amount: amount, currency: _currencyCtrl.text, status: _status);
        if (conflict != null) {
          if (mounted) {
            final s = ref.read(appStringsProvider);
            final money = fmt.currencyFormat(locale, currencySymbol(tx.currency));
            showInfoSnack(context, s.offsetEditConflict(privacySlot(0)), maskedFigures: [money.format(conflict.linked)]);
          }
          return;
        }
        // The user sees one date: the value date. The booking date keys the
        // import dedup: see editedDates.
        final dates = editedDates(edited: _selectedDate, valueDate: tx.valueDate, bookingDate: tx.operationDate);
        _log.info('saving transaction id=${tx.id}');
        // No category: the classification card applied it already, and a
        // value read when the screen opened would undo that.
        await svc.update(
          tx.id,
          TransactionsCompanion(
            operationDate: drift.Value.absentIfNull(dates.bookingDate),
            valueDate: drift.Value.absentIfNull(dates.valueDate),
            amount: drift.Value(amount),
            description: drift.Value(_descCtrl.text),
            descriptionFull: drift.Value(_descFullCtrl.text.isNotEmpty ? _descFullCtrl.text : null),
            balanceAfter: _balanceComputed ? const drift.Value.absent() : drift.Value(balance),
            currency: drift.Value(_currencyCtrl.text),
            status: drift.Value(_status),
          ),
        );
      } else {
        _log.info('creating transaction for account=${widget.account.id}');
        await svc.create(
          accountId: widget.account.id,
          operationDate: _selectedDate,
          amount: amount,
          description: _descCtrl.text,
          descriptionFull: _descFullCtrl.text.isNotEmpty ? _descFullCtrl.text : null,
          balanceAfter: balance,
          currency: _currencyCtrl.text,
          status: _status,
          categoryId: _categoryId,
        );
      }

      if (mounted) Navigator.pop(context);
    } finally {
      if (mounted) setState(() => _saving = false);
    }
  }

  Future<void> _confirmDelete() async {
    if (await confirmAndDeleteTransaction(context, ref, widget.transaction!) && mounted) Navigator.pop(context);
  }
}
