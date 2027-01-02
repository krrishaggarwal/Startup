import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:startup_app/core/quotations.dart';
import 'package:startup_app/ui/quotation_page.dart';

import 'transaction_reliability_test.dart' show openingBooks;

void main() {
  testWidgets('quotation actions follow sales permission', (tester) async {
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: QuotationPage(
            quotations: const [],
            canManage: false,
            onCreate: () => fail('Restricted user created a quotation.'),
            onEdit: (_) => fail('Restricted user edited a quotation.'),
            onStatus: (_, _) => fail('Restricted user changed a quotation.'),
          ),
        ),
      ),
    );
    expect(find.text('New quotation'), findsNothing);
    expect(find.textContaining('No quotations yet'), findsOneWidget);
  });

  testWidgets('editor retains invalid amounts and saves corrected lines', (
    tester,
  ) async {
    QuotationInput? submitted;
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: Builder(
            builder: (context) => FilledButton(
              onPressed: () async {
                submitted = await showDialog<QuotationInput>(
                  context: context,
                  builder: (_) =>
                      QuotationEditor(data: openingBooks(), actor: 'Owner'),
                );
              },
              child: const Text('Open editor'),
            ),
          ),
        ),
      ),
    );
    await tester.tap(find.text('Open editor'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Save draft'));
    await tester.pumpAndSettle();
    expect(find.text('Add at least one product.'), findsOneWidget);
    await tester.enterText(find.widgetWithText(TextField, 'Quantity'), '2');
    await tester.enterText(find.widgetWithText(TextField, 'Unit price'), '100');
    await tester.enterText(
      find.widgetWithText(TextField, 'Line discount'),
      '201',
    );
    await tester.tap(find.text('Add product'));
    await tester.pumpAndSettle();
    expect(find.textContaining('valid price and discount'), findsOneWidget);
    expect(find.widgetWithText(TextField, 'Line discount'), findsOneWidget);
    await tester.enterText(
      find.widgetWithText(TextField, 'Line discount'),
      '20',
    );
    await tester.tap(find.text('Add product'));
    await tester.pumpAndSettle();
    expect(find.textContaining('Total ₹212.40'), findsOneWidget);
    await tester.tap(find.text('Save draft'));
    await tester.pumpAndSettle();
    expect(submitted, isNotNull);
    expect(submitted!.lines.single.quantity, 2);
    expect(submitted!.lines.single.discount, 20);
  });
}
