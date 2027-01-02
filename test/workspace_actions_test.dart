import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:startup_app/ui/workspace_actions.dart';

void main() {
  testWidgets(
    'common actions expose only permitted workflows and dispatch selection',
    (tester) async {
      final selected = <String>[];
      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: WorkspaceActions(
              permissions: const {'sales', 'payments'},
              onSelected: selected.add,
            ),
          ),
        ),
      );
      await tester.tap(find.byTooltip('Create or record'));
      await tester.pumpAndSettle();
      expect(find.text('New sale'), findsOneWidget);
      expect(find.text('New quotation'), findsOneWidget);
      expect(find.text('Record payment'), findsOneWidget);
      expect(find.text('New purchase'), findsNothing);
      expect(find.text('Record expense'), findsNothing);
      expect(find.text('Add product'), findsNothing);
      await tester.tap(find.text('Record payment'));
      await tester.pumpAndSettle();
      expect(selected, ['payment']);
    },
  );
  testWidgets('no permitted actions hides the menu', (tester) async {
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: WorkspaceActions(permissions: const {}, onSelected: (_) {}),
        ),
      ),
    );
    expect(find.byTooltip('Create or record'), findsNothing);
  });
}
