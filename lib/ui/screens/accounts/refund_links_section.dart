import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import 'package:finance_copilot/database/database.dart';
import 'package:finance_copilot/services/domain/expense_offsets.dart' show AppliedOffset;
import 'package:finance_copilot/services/providers/providers.dart';
import 'package:finance_copilot/ui/screens/accounts/account_detail_screen.dart' show editRefundLink;
import 'package:finance_copilot/ui/screens/dashboard/dashboard_screen.dart' show currencySymbol;
import 'package:finance_copilot/ui/widgets/privacy_text.dart';
import 'package:finance_copilot/utils/formatters.dart' as fmt;

/// The refunds linked to the transaction [transactionId] — the refunds of an
/// expense, or the expenses a refund pays back — or to the income record
/// [incomeId] (a payslip's refund): each with its other side, what it pays
/// back (masked: position size), Edit (its amount, or its refund moved to
/// other expenses: [editRefundLink]) and Unlink. A link the ledger does not
/// count says so. Nothing at all without a link.
class RefundLinksSection extends ConsumerWidget {
  final int? transactionId;
  final int? incomeId;
  const RefundLinksSection.transaction(int this.transactionId, {super.key}) : incomeId = null;
  const RefundLinksSection.income(int this.incomeId, {super.key}) : transactionId = null;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final s = ref.watch(appStringsProvider);
    final inputs = ref.watch(expenseOffsetInputsProvider).value;
    final links = [
      for (final l in inputs?.links ?? const <ExpenseOffset>[])
        if (transactionId != null ? (l.expenseId == transactionId || l.refundTransactionId == transactionId) : l.incomeId == incomeId) l,
    ]..sort((a, b) => a.id.compareTo(b.id));
    if (inputs == null || links.isEmpty) return const SizedBox.shrink();

    final locale = ref.watch(appLocaleProvider).value ?? Platform.localeName;
    final dateFmt = fmt.shortDateFormat(locale);
    final byId = {for (final t in ref.watch(allTransactionsProvider).value ?? const <Transaction>[]) t.id: t};
    final counted = {for (final a in ref.watch(ledgerSnapshotProvider).value?.offsets.applied ?? const <AppliedOffset>[]) a.link.id};
    final theme = Theme.of(context);
    String described(Transaction? t, int id) => t == null ? '#$id' : (t.description.isNotEmpty ? t.description : s.noDescription);

    Widget row(ExpenseOffset l, {required bool ofExpense}) {
      // The other side: the refund of an expense, the expense of a refund.
      final String title;
      final DateTime? day;
      final String? currency;
      if (!ofExpense) {
        final t = byId[l.expenseId];
        (title, day, currency) = (described(t, l.expenseId), t?.valueDate, t?.currency);
      } else if (l.refundTransactionId case final id?) {
        final t = byId[id];
        (title, day, currency) = (described(t, id), t?.valueDate, t?.currency);
      } else {
        final i = inputs.incomes[l.incomeId];
        (title, day, currency) = (i == null ? '#${l.incomeId}' : s.payslipRefundOn(dateFmt.format(i.valueDate)), null, i?.currency);
      }
      final symbol = currencySymbol(currency ?? byId[transactionId]?.currency ?? inputs.incomes[incomeId]?.currency ?? '');
      final notes = [if (day != null) dateFmt.format(day), if (!counted.contains(l.id)) s.refundLinkNotCounted];
      void edit() => editRefundLink(context, ref, l, title: title, expense: described(byId[l.expenseId], l.expenseId));
      return ListTile(
        key: ValueKey('refundLink_${l.id}'),
        dense: true,
        contentPadding: EdgeInsets.zero,
        leading: const Icon(Icons.replay, size: 20),
        title: Text(title, maxLines: 1, overflow: TextOverflow.ellipsis),
        subtitle: notes.isEmpty ? null : Text(notes.join(' · ')),
        onTap: edit,
        trailing: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            PrivacyText(fmt.currencyFormat(locale, symbol).format(l.amount), style: const TextStyle(fontWeight: FontWeight.w600)),
            IconButton(
              key: ValueKey('editRefundLink_${l.id}'),
              icon: const Icon(Icons.edit_outlined, size: 20),
              tooltip: s.refundLinkEdit,
              onPressed: edit,
            ),
            IconButton(
              key: ValueKey('unlinkRefund_${l.id}'),
              icon: const Icon(Icons.link_off, size: 20),
              tooltip: s.unlinkRefund,
              onPressed: () => ref.read(expenseOffsetServiceProvider).unlink(l.id),
            ),
          ],
        ),
      );
    }

    final ofExpense = [
      for (final l in links)
        if (transactionId != null && l.expenseId == transactionId) l,
    ];
    final ofRefund = [
      for (final l in links)
        if (transactionId == null || l.expenseId != transactionId) l,
    ];
    Widget header(String text) => Padding(
      padding: const EdgeInsets.only(top: 8),
      child: Text(text, style: theme.textTheme.titleSmall),
    );
    return Column(
      key: const Key('refundLinksSection'),
      crossAxisAlignment: CrossAxisAlignment.stretch,
      mainAxisSize: MainAxisSize.min,
      children: [
        if (ofExpense.isNotEmpty) ...[header(s.refundsOfExpense), for (final l in ofExpense) row(l, ofExpense: true)],
        if (ofRefund.isNotEmpty) ...[header(s.expensesOfRefund), for (final l in ofRefund) row(l, ofExpense: false)],
      ],
    );
  }
}
