import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:startup_app/core/workspace_search.dart';
import 'package:startup_app/ui/workspace_search_delegate.dart';

void main() {
  testWidgets(
    'search supports empty feedback, correction, selection and closing',
    (tester) async {
      WorkspaceSearchResult? selected;
      await tester.pumpWidget(
        MaterialApp(
          home: Builder(
            builder: (context) => Scaffold(
              body: TextButton(
                child: const Text('Search'),
                onPressed: () async {
                  selected = await showSearch<WorkspaceSearchResult?>(
                    context: context,
                    delegate: WorkspaceSearchDelegate(
                      search: (query) => query == 'tea'
                          ? const [
                              WorkspaceSearchResult(
                                'products',
                                'p',
                                'Tea',
                                'Product',
                              ),
                            ]
                          : [],
                    ),
                  );
                },
              ),
            ),
          ),
        ),
      );
      await tester.tap(find.text('Search'));
      await tester.pumpAndSettle();
      expect(
        find.text('Enter a product, person or document number.'),
        findsOneWidget,
      );
      await tester.enterText(find.byType(TextField), 'none');
      await tester.pumpAndSettle();
      expect(
        find.text('No matches. Try another name or document number.'),
        findsOneWidget,
      );
      await tester.tap(find.byTooltip('Clear search'));
      await tester.pumpAndSettle();
      await tester.enterText(find.byType(TextField), 'tea');
      await tester.pumpAndSettle();
      await tester.tap(find.text('Tea'));
      await tester.pumpAndSettle();
      expect(selected?.id, 'p');
      await tester.tap(find.text('Search'));
      await tester.pumpAndSettle();
      await tester.tap(find.byTooltip('Close search'));
      await tester.pumpAndSettle();
      expect(selected, isNull);
    },
  );
}
