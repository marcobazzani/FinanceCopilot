part of 'account_detail_screen.dart';

/// Asks, then deletes [account] with its transactions, and says whether it
/// did. Behind the account's trashcan on its detail screen and the swipe of
/// the accounts list. Pass the live row: the message names the account as it
/// is now.
Future<bool> confirmAndDeleteAccount(BuildContext context, WidgetRef ref, Account account) async {
  final s = ref.read(appStringsProvider);
  final accounts = ref.read(accountServiceProvider);
  final confirmed = await showConfirmDialog(
    context,
    title: s.deleteAccountTitle,
    content: s.deleteAccountConfirm(account.name),
    confirmLabel: s.delete,
    cancelLabel: s.cancel,
    confirmColor: Colors.red,
  );
  if (!confirmed) return false;
  _log.warning('deleting account id=${account.id} name=${account.name}');
  await accounts.delete(account.id);
  return true;
}

extension _AccountDetailActions on _AccountDetailScreenState {
  Future<void> _confirmWipeTransactions(BuildContext context) async {
    final s = ref.read(appStringsProvider);
    final txCount = ref.read(accountTransactionsProvider(widget.account.id)).value?.length ?? 0;
    if (txCount == 0) {
      showInfoSnack(context, s.noTransactionsToWipe);
      return;
    }
    final confirmed = await showConfirmDialog(
      context,
      title: s.wipeAllTransactionsTitle,
      content: '${s.wipeTransactionsBody(_liveAccount(ref.read(accountsProvider).value).name)}${s.cannotBeUndone}',
      confirmLabel: s.wipe,
      cancelLabel: s.cancel,
      confirmColor: Colors.orange,
    );
    if (confirmed) {
      _log.warning('wiping transactions for account ${widget.account.id}');
      final deleted = await ref.read(transactionServiceProvider).deleteByAccount(widget.account.id);
      if (context.mounted) {
        showInfoSnack(context, s.wipedTransactions(deleted));
      }
    }
  }

  /// The trashcan: once the account is deleted, its screen is left.
  Future<void> _confirmDeleteAccount(BuildContext context) async {
    if (await confirmAndDeleteAccount(context, ref, _liveAccount(ref.read(accountsProvider).value)) && context.mounted) {
      Navigator.pop(context);
    }
  }

  Future<void> _editAccount(BuildContext context) async {
    await showDialog<void>(
      context: context,
      builder: (_) => _EditAccountDialog(account: _liveAccount(ref.read(accountsProvider).value)),
    );
  }

  /// Open the import wizard on the rows rebuilt from this account's stored
  /// statement columns, so the mapping can be changed and the import re-run
  /// without the original file.
  Future<void> _rerunImportFromStored(BuildContext context) async {
    final s = ref.read(appStringsProvider);
    final importer = ref.read(importServiceProvider);
    final config = await ref.read(importConfigServiceProvider).getByAccount(widget.account.id);
    final preview = await importer.previewFromStoredRows(widget.account.id, numberLocale: config?.numberLocale);
    if (!context.mounted) return;
    if (preview == null) {
      showInfoSnack(context, s.rerunImportNoStoredRows);
      return;
    }
    await Navigator.push(
      context,
      MaterialPageRoute(
        builder: (_) => ImportScreen(preselectedAccountId: widget.account.id, storedPreview: preview),
      ),
    );
  }

  /// Bulk "Set category" on the current multi-selection.
  Future<void> _bulkSetCategory(BuildContext context) async {
    final s = ref.read(appStringsProvider);
    final ids = _selection.ids.toList();
    if (ids.isEmpty) return;
    final pick = await showCategoryPicker(context);
    if (pick == null) return;
    final n = await ref.read(transactionClassifierServiceProvider).setCategory(ids, pick.categoryId);
    _selection.clear();
    if (context.mounted) showInfoSnack(context, s.setCategoryCount(n));
  }
}

/// The Edit account form, pre-filled from [account] (the live row). Owns its
/// text controllers and disposes them only once the dialog is gone: disposing
/// them as soon as the dialog returned broke its closing animation, which
/// still rebuilds the fields. Saves at most once: Save is off while it runs.
class _EditAccountDialog extends ConsumerStatefulWidget {
  final Account account;
  const _EditAccountDialog({required this.account});

  @override
  ConsumerState<_EditAccountDialog> createState() => _EditAccountDialogState();
}

class _EditAccountDialogState extends ConsumerState<_EditAccountDialog> {
  late final _nameCtrl = TextEditingController(text: widget.account.name);
  late final _currencyCtrl = TextEditingController(text: widget.account.currency);
  late final _institutionCtrl = TextEditingController(text: widget.account.institution);
  late var _isActive = widget.account.isActive;
  bool _saving = false;

  @override
  void dispose() {
    _nameCtrl.dispose();
    _currencyCtrl.dispose();
    _institutionCtrl.dispose();
    super.dispose();
  }

  Future<void> _save() async {
    if (_saving || _nameCtrl.text.trim().isEmpty) return;
    setState(() => _saving = true);
    try {
      await ref
          .read(accountServiceProvider)
          .update(
            widget.account.id,
            AccountsCompanion(
              name: Value(_nameCtrl.text.trim()),
              currency: Value(_currencyCtrl.text.trim()),
              institution: Value(_institutionCtrl.text.trim()),
              isActive: Value(_isActive),
              updatedAt: Value(DateTime.now()),
            ),
          );
      if (mounted) Navigator.pop(context);
    } finally {
      if (mounted) setState(() => _saving = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final s = ref.watch(appStringsProvider);
    return AlertDialog(
      title: Text(s.editAccountTitle),
      content: SingleChildScrollView(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            TextField(
              controller: _nameCtrl,
              decoration: InputDecoration(labelText: s.name),
            ),
            const SizedBox(height: 8),
            TextField(
              controller: _currencyCtrl,
              decoration: InputDecoration(labelText: s.currency, hintText: 'EUR'),
            ),
            const SizedBox(height: 8),
            TextField(
              controller: _institutionCtrl,
              decoration: InputDecoration(labelText: s.institution),
            ),
            const SizedBox(height: 8),
            SwitchListTile(
              title: Text(s.active),
              value: _isActive,
              onChanged: (v) => setState(() => _isActive = v),
              contentPadding: EdgeInsets.zero,
            ),
          ],
        ),
      ),
      actions: [
        TextButton(onPressed: () => Navigator.pop(context), child: Text(s.cancel)),
        FilledButton(onPressed: _saving ? null : _save, child: Text(s.save)),
      ],
    );
  }
}
