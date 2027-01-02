import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:startup_app/ui/collections_page.dart';
import 'package:startup_app/core/collections.dart';

import 'collections_test.dart' show collectionBooks;

void main() {
  testWidgets(
    'collections shows invoice dues and hides promise action without permission',
    (tester) async {
      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: CollectionsPage(
              data: collectionBooks(),
              canRecordPromise: false,
              onRecordPromise: (_) => fail('Promise action must be hidden'),
            ),
          ),
        ),
      );
      expect(find.text('Customer collections'), findsOneWidget);
      expect(find.text('Open invoices: ₹109.00'), findsOneWidget);
      expect(find.text('Record promise'), findsNothing);
      await tester.enterText(
        find.widgetWithText(TextField, 'Search customer or invoice'),
        'missing',
      );
      await tester.pump();
      expect(
        find.text('No invoices match the current search or filters.'),
        findsOneWidget,
      );
    },
  );

  testWidgets('authorized collection editor can select an invoice promise', (
    tester,
  ) async {
    String? selected;
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: CollectionsPage(
            data: collectionBooks(),
            canRecordPromise: true,
            onRecordPromise: (row) => selected = row.invoiceId,
          ),
        ),
      ),
    );
    final action = find.text('Record promise').first;
    await tester.ensureVisible(action);
    await tester.tap(action);
    expect(selected, isNotNull);
  });

  testWidgets('advance-only customer remains visible without invoice dues', (
    tester,
  ) async {
    final data = collectionBooks();
    data['sales'] = <dynamic>[];
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: CollectionsPage(
            data: data,
            canRecordPromise: false,
            onRecordPromise: (_) {},
          ),
        ),
      ),
    );
    expect(find.text('Open invoices: ₹0.00'), findsOneWidget);
    expect(
      find.text('Unapplied advances and return credits: ₹10.00'),
      findsOneWidget,
    );
  });

  testWidgets('promise history identifies a missed recorded date', (
    tester,
  ) async {
    final data = recordPaymentPromise(
      collectionBooks(),
      id: 'promise-1',
      invoiceId: 's1',
      amount: 40,
      dueDate: '2026-05-25',
      note: 'Call again',
      actor: 'Owner',
      at: DateTime(2026, 5, 16),
    );
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: CollectionsPage(
            data: data,
            canRecordPromise: false,
            onRecordPromise: (_) {},
          ),
        ),
      ),
    );
    expect(find.textContaining('Missed at due date'), findsOneWidget);
  });
}
