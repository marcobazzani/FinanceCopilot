import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import 'package:finance_copilot/database/database.dart';
import 'package:finance_copilot/database/tables.dart';
import 'package:finance_copilot/l10n/app_strings.dart';
import 'package:finance_copilot/services/classification/ledger_roles.dart' show LedgerRole;
import 'package:finance_copilot/services/domain/expense_offsets.dart' show RefundSource;
import 'package:finance_copilot/services/providers/providers.dart';
import 'package:finance_copilot/ui/screens/accounts/account_detail_screen.dart' show openRefundPicker;
import 'package:finance_copilot/ui/screens/events/event_edit_screen.dart';
import 'package:finance_copilot/ui/widgets/income_split_dialog.dart';
import 'package:finance_copilot/ui/widgets/privacy_text.dart';
import 'package:finance_copilot/utils/dialogs.dart';
import 'package:finance_copilot/utils/formatters.dart' as fmt;

/// What can be done to a transaction besides editing its fields and its
/// category. The transaction editor offers these actions, and a ledger row's
/// menu as shortcuts: both list [transactionActionsFor] and run
/// [runTransactionAction], so they always offer the same actions, the same
/// way.
enum TransactionAction {
  /// An inflow recorded as income, split across the income types.
  flagAsIncome,

  /// An inflow paying back part or all of one or more expenses.
  markAsRefund,

  /// An outflow a credit line paid: a drawdown of it.
  assignToCreditLine,

  /// An outflow spread over time, as a saving plan.
  spreadSpending;

  /// The key of the action's item in a ledger row's menu.
  Key get menuKey => Key(name);

  /// The key of the action's button in the transaction editor.
  Key get buttonKey => Key('tx${name[0].toUpperCase()}${name.substring(1)}');

  IconData get icon => switch (this) {
    flagAsIncome => Icons.label_important_outline,
    markAsRefund => Icons.replay,
    assignToCreditLine => Icons.credit_card,
    spreadSpending => Icons.timeline,
  };

  String label(AppStrings s) => switch (this) {
    flagAsIncome => s.flagAsIncomeTooltip,
    markAsRefund => s.markAsRefundMenu,
    assignToCreditLine => s.assignToCreditLineMenu,
    spreadSpending => s.spreadSpendingMenu,
  };
}

/// The actions [tx] takes, in the order they are offered. An inflow (a zero
/// amount reads as one, as a ledger row shows it) can be income and, unless
/// the ledger explains it otherwise ([role]: a transfer, a no-op, an
/// adjustment, a cancelled row), pay expenses back. An outflow can be a
/// credit line's drawdown, or be spread over time — unless the ledger
/// explains it otherwise: the ledger would match neither the drawdown nor
/// the spread's anchor to it, and both would count all the same, an expense
/// that is not there. One refunded in full still can: a credit line may have
/// paid it, and its event then takes the refund back.
List<TransactionAction> transactionActionsFor(Transaction tx, LedgerRole? role) => tx.amount >= 0
    ? [TransactionAction.flagAsIncome, if (role == null || role == LedgerRole.refund) TransactionAction.markAsRefund]
    : [
        if (role == null || role == LedgerRole.refunded) ...const [TransactionAction.assignToCreditLine, TransactionAction.spreadSpending],
      ];

/// Runs [action] on [tx]. [context] and [ref] belong to the screen it is run
/// from, which outlives the dialogs the action opens.
Future<void> runTransactionAction(BuildContext context, WidgetRef ref, Transaction tx, TransactionAction action) => switch (action) {
  TransactionAction.flagAsIncome => flagTransactionAsIncome(context, ref, tx),
  TransactionAction.markAsRefund => openRefundPicker(context, ref, RefundSource.transaction(tx.id)),
  TransactionAction.assignToCreditLine => assignTransactionToCreditLine(context, ref, tx),
  TransactionAction.spreadSpending => spreadTransactionSpending(context, tx),
};

/// Records the inflow [tx] as income. One inflow is often a mix (a salary,
/// an expense refund, a pension contribution), so the user splits it in
/// [showIncomeSplitDialog] and one Income record is written per part. The
/// dialog only returns balanced plans: the records always add up to the
/// transaction's amount.
Future<void> flagTransactionAsIncome(BuildContext context, WidgetRef ref, Transaction tx) async {
  final s = ref.read(appStringsProvider);
  final incomes = ref.read(incomeServiceProvider);
  final entries = await showIncomeSplitDialog(context, title: s.flagAsIncomeTitle, total: tx.amount, currency: tx.currency);
  if (entries == null || entries.isEmpty) return;
  await incomes.createSplit(date: tx.valueDate, currency: tx.currency, entries: entries);
  if (context.mounted) showInfoSnack(context, entries.length == 1 ? s.incomeFlaggedSnack : s.incomeFlaggedSplitSnack(entries.length));
}

/// Opens a new spread outflow seeded from the outflow [tx]: its amount,
/// currency, day and description, so only the spread window is left to say.
/// The event's anchor matches [tx] (same day, cents, an outflow): the bank
/// row leaves the totals and the saving plan's steps stand for it, never
/// both.
Future<void> spreadTransactionSpending(BuildContext context, Transaction tx) => Navigator.push(
  context,
  MaterialPageRoute(
    builder: (_) => EventEditScreen(
      seedName: tx.description,
      seedAmount: tx.amount.abs(),
      seedCurrency: tx.currency,
      seedDate: tx.valueDate,
      seedDirection: EventDirection.outflow,
      seedTreatment: EventTreatment.spread,
    ),
  ),
);

/// Assigns the outflow [tx] to the credit line that paid it: a manual entry
/// of its amount on its day, on the credit line the user picks — the ones in
/// its currency first, the closest in date first. The ledger matches the
/// entry to [tx] (same day, cents, an outflow): it shows as financed by the
/// line, outside the cash flow. An identical entry on the same day is asked
/// about, never refused: two equal drawdowns on one day happen.
Future<void> assignTransactionToCreditLine(BuildContext context, WidgetRef ref, Transaction tx) async {
  final s = ref.read(appStringsProvider);
  final locale = ref.read(appLocaleProvider).value ?? Platform.localeName;
  final money = fmt.currencyFormat(locale, tx.currency);
  final service = ref.read(extraordinaryEventServiceProvider);
  // Read through the service: a provider nobody else listens to is paused.
  final lines = await service.getCreditLines(through: ref.read(waybackDateProvider));
  if (!context.mounted) return;
  if (lines.isEmpty) {
    showInfoSnack(context, s.noCreditLinesAvailable);
    return;
  }
  int distance(ExtraordinaryEvent e) => (e.currency == tx.currency ? 0 : 1000000) + e.eventDate.difference(tx.valueDate).inDays.abs();
  lines.sort((a, b) => distance(a).compareTo(distance(b)));

  final lineId = await showDialog<int>(
    context: context,
    builder: (_) => _CreditLineDialog(lines: lines, amount: money.format(tx.amount.abs()), locale: locale, s: s),
  );
  if (lineId == null) return;

  final duplicates = await service.countIdenticalManualEntries(eventId: lineId, date: tx.valueDate, amount: tx.amount.abs());
  if (duplicates > 0) {
    if (!context.mounted) return;
    final addAnyway = await showConfirmDialog(
      context,
      title: s.duplicateAdjustmentTitle,
      content: s.duplicateAdjustmentBody(duplicates, privacySlot(0)),
      maskedFigures: [money.format(tx.amount.abs())],
      confirmLabel: s.addAnyway,
      cancelLabel: s.cancel,
    );
    if (!addAnyway) return;
  }
  await service.addManualEntry(eventId: lineId, date: tx.valueDate, amount: tx.amount.abs(), description: tx.description);
  if (context.mounted) showInfoSnack(context, s.assignedToCreditLineSnack);
}

/// Picks the credit line of [lines] an outflow of [amount] is assigned to,
/// the first one proposed; pops its id, or nothing when cancelled.
class _CreditLineDialog extends StatefulWidget {
  final List<ExtraordinaryEvent> lines;
  final String amount;
  final String locale;
  final AppStrings s;
  const _CreditLineDialog({required this.lines, required this.amount, required this.locale, required this.s});

  @override
  State<_CreditLineDialog> createState() => _CreditLineDialogState();
}

class _CreditLineDialogState extends State<_CreditLineDialog> {
  late int _lineId = widget.lines.first.id;

  @override
  Widget build(BuildContext context) {
    final s = widget.s;
    final dateFmt = fmt.shortDateFormat(widget.locale);
    return AlertDialog(
      title: Text(s.assignToCreditLineTitle),
      content: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          // The outflow's amount is position size: masked in privacy mode.
          PrivacySentence(s.assignToCreditLineBody(privacySlot(0)), figures: [widget.amount]),
          const SizedBox(height: 12),
          DropdownButtonFormField<int>(
            key: const Key('creditLinePick'),
            initialValue: _lineId,
            isExpanded: true,
            decoration: InputDecoration(labelText: s.creditLineLabel),
            items: [
              for (final e in widget.lines)
                DropdownMenuItem(
                  value: e.id,
                  child: Text('${e.name} · ${e.currency} · ${dateFmt.format(e.eventDate)}', overflow: TextOverflow.ellipsis),
                ),
            ],
            onChanged: (v) => setState(() => _lineId = v ?? _lineId),
          ),
        ],
      ),
      actions: [
        TextButton(onPressed: () => Navigator.pop(context), child: Text(s.cancel)),
        FilledButton(key: const Key('creditLineAssign'), onPressed: () => Navigator.pop(context, _lineId), child: Text(s.assign)),
      ],
    );
  }
}

/// A ledger row's menu: the transaction editor's [actions] one tap away;
/// [onSelected] runs the one picked. Without an action there is no menu, its
/// room kept: the row's amount stays in line with the other rows'.
class TransactionActionsMenu extends StatelessWidget {
  final List<TransactionAction> actions;
  final AppStrings s;
  final ValueChanged<TransactionAction> onSelected;
  const TransactionActionsMenu({super.key, required this.actions, required this.s, required this.onSelected});

  @override
  Widget build(BuildContext context) {
    final menu = PopupMenuButton<TransactionAction>(
      iconSize: 18,
      padding: EdgeInsets.zero,
      tooltip: s.transactionActionsTooltip,
      itemBuilder: (_) => [
        for (final a in actions)
          PopupMenuItem(
            key: a.menuKey,
            value: a,
            child: Row(
              children: [
                Icon(a.icon, size: 18),
                const SizedBox(width: 8),
                Expanded(child: Text(a.label(s))),
              ],
            ),
          ),
      ],
      onSelected: onSelected,
    );
    if (actions.isNotEmpty) return menu;
    return Visibility(visible: false, maintainSize: true, maintainAnimation: true, maintainState: true, child: menu);
  }
}

/// The transaction editor's [actions], a button each; [onPressed] runs the
/// one pressed.
class TransactionActionButtons extends StatelessWidget {
  final List<TransactionAction> actions;
  final AppStrings s;
  final ValueChanged<TransactionAction> onPressed;
  const TransactionActionButtons({super.key, required this.actions, required this.s, required this.onPressed});

  @override
  Widget build(BuildContext context) => Wrap(
    spacing: 8,
    runSpacing: 8,
    children: [
      for (final a in actions)
        OutlinedButton.icon(key: a.buttonKey, icon: Icon(a.icon, size: 18), label: Text(a.label(s)), onPressed: () => onPressed(a)),
    ],
  );
}
