import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:finance_copilot/l10n/app_strings.dart';
import 'package:finance_copilot/ui/widgets/selection/selection_action_bar.dart';
import 'package:finance_copilot/ui/widgets/selection/selection_controller.dart';

void main() {
  const s = AppStrings.en;

  Future<void> settle(WidgetTester tester) async {
    for (var i = 0; i < 12; i++) {
      await tester.pump(const Duration(milliseconds: 60));
    }
  }

  Future<void> pumpBar(WidgetTester tester, {Future<void> Function(Set<int> ids)? onDelete}) async {
    final controller = SelectionController<int>()..selectAll([1, 2]);
    addTearDown(controller.dispose);
    await tester.pumpWidget(
      ProviderScope(
        child: MaterialApp(
          home: Scaffold(
            bottomNavigationBar: SelectionActionBar<int>(
              controller: controller,
              visibleIds: const [1, 2, 3],
              onDelete: onDelete,
              extraActions: [IconButton(key: const Key('extra'), icon: const Icon(Icons.label_outline), onPressed: () {})],
            ),
          ),
        ),
      ),
    );
    await settle(tester);
  }

  testWidgets('without onDelete the bar has no delete button, and its extra actions stay', (tester) async {
    await pumpBar(tester);
    expect(find.byTooltip(s.delete), findsNothing);
    expect(find.byKey(const Key('extra')), findsOneWidget);
    expect(find.text(s.nSelected(2)), findsOneWidget);
  });

  testWidgets('with onDelete the bar asks, then deletes the selection', (tester) async {
    final deleted = <Set<int>>[];
    await pumpBar(
      tester,
      onDelete: (ids) async {
        deleted.add(ids);
      },
    );
    expect(find.byTooltip(s.delete), findsOneWidget);
    await tester.tap(find.byTooltip(s.delete));
    await settle(tester);
    await tester.tap(find.descendant(of: find.byType(AlertDialog), matching: find.widgetWithText(FilledButton, s.delete)));
    await settle(tester);
    expect(deleted, [
      {1, 2},
    ]);
  });
}
