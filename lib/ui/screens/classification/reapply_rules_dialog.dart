import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import 'package:finance_copilot/services/classification/transaction_classifier_service.dart';
import 'package:finance_copilot/services/providers/providers.dart';
import 'package:finance_copilot/ui/widgets/category_ui.dart';
import 'package:finance_copilot/utils/dialogs.dart';

/// Asks before the rules are re-applied to everything. [unmatched] are the
/// categorized transactions no rule matches (see
/// [TransactionClassifierService.categorizedWithoutRule]): their groups are
/// listed, and the ones ticked keep their category; the others lose it, as
/// re-applying makes every category the rules'. Answers the ids of the
/// transactions to clear (none when every category has a rule behind it),
/// or null when cancelled.
Future<Set<int>?> showReapplyRulesDialog(BuildContext context, WidgetRef ref, List<UnmatchedGroup> unmatched) async {
  if (unmatched.isEmpty) {
    final s = ref.read(appStringsProvider);
    final ok = await showConfirmDialog(
      context,
      title: s.reclassifyEverythingTitle,
      content: s.reclassifyEverythingBody,
      confirmLabel: s.reclassifyEverything,
      cancelLabel: s.cancel,
    );
    return ok ? const <int>{} : null;
  }
  return showDialog<Set<int>>(
    context: context,
    builder: (_) => _ReapplyRulesDialog(unmatched: unmatched),
  );
}

class _ReapplyRulesDialog extends ConsumerStatefulWidget {
  final List<UnmatchedGroup> unmatched;
  const _ReapplyRulesDialog({required this.unmatched});

  @override
  ConsumerState<_ReapplyRulesDialog> createState() => _ReapplyRulesDialogState();
}

class _ReapplyRulesDialogState extends ConsumerState<_ReapplyRulesDialog> {
  /// Indexes of the groups that keep their category.
  final _kept = <int>{};

  @override
  Widget build(BuildContext context) {
    final s = ref.watch(appStringsProvider);
    final byId = ref.watch(categoriesByIdProvider);
    final theme = Theme.of(context);
    final groups = widget.unmatched;
    final rows = groups.fold<int>(0, (n, g) => n + g.ids.length);
    final allKept = _kept.length == groups.length;

    return AlertDialog(
      title: Text(s.reclassifyEverythingTitle),
      content: SizedBox(
        width: 480,
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Text(s.reclassifyEverythingBody),
            const SizedBox(height: 12),
            Text(s.categorizedWithoutRuleIntro(rows), key: const Key('reapplyUnmatchedIntro')),
            const SizedBox(height: 8),
            if (groups.length > 1)
              CheckboxListTile(
                key: const Key('reapplyKeepAll'),
                tristate: true,
                value: allKept ? true : (_kept.isEmpty ? false : null),
                onChanged: (_) => setState(() {
                  if (allKept) {
                    _kept.clear();
                  } else {
                    _kept.addAll([for (var i = 0; i < groups.length; i++) i]);
                  }
                }),
                title: Text(s.keepAllCategories),
                controlAffinity: ListTileControlAffinity.leading,
                contentPadding: EdgeInsets.zero,
                dense: true,
              ),
            Flexible(
              child: ListView.builder(
                shrinkWrap: true,
                itemCount: groups.length,
                itemBuilder: (_, i) {
                  final g = groups[i];
                  return CheckboxListTile(
                    key: ValueKey('reapplyKeep_$i'),
                    value: _kept.contains(i),
                    onChanged: (v) => setState(() => v == true ? _kept.add(i) : _kept.remove(i)),
                    title: Text(g.label, maxLines: 1, overflow: TextOverflow.ellipsis),
                    subtitle: Row(
                      children: [
                        Flexible(child: CategoryChip(category: byId[g.categoryId])),
                        const SizedBox(width: 8),
                        Text(s.transactionCount(g.ids.length), style: theme.textTheme.bodySmall),
                      ],
                    ),
                    controlAffinity: ListTileControlAffinity.leading,
                    contentPadding: EdgeInsets.zero,
                    dense: true,
                  );
                },
              ),
            ),
          ],
        ),
      ),
      actions: [
        TextButton(onPressed: () => Navigator.pop(context), child: Text(s.cancel)),
        FilledButton(
          key: const Key('reapplyConfirm'),
          onPressed: () => Navigator.pop(context, {
            for (var i = 0; i < groups.length; i++)
              if (!_kept.contains(i)) ...groups[i].ids,
          }),
          child: Text(s.reclassifyEverything),
        ),
      ],
    );
  }
}
