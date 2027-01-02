import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:startup_app/core/quotations.dart';
import 'package:startup_app/ui/quotation_page.dart';

import 'transaction_reliability_test.dart' show openingBooks;

void main() {
  testWidgets(
    'accepted quotation conversion requires sales permission and disappears after linking',
    (tester) async {
      final quote = <String, dynamic>{
        'id': 'q1',
        'number': 'Q-0001',
        'contact': 'Customer',
        'status': 'Accepted',
        'validUntil': '2026-12-31',
        'amount': 212.4,
        'items': <dynamic>[],
      };
      var conversions = 0;
      Widget page(bool canManage) => MaterialApp(
        home: Scaffold(
          body: QuotationPage(
            quotations: [quote],
            canManage: canManage,
            onCreate: () {},
            onEdit: (_) {},
            onStatus: (_, _) {},
            onConvert: (_) => conversions++,
          ),
        ),
      );
      await tester.pumpWidget(page(false));
      expect(find.byTooltip('Quotation actions'), findsNothing);
      await tester.pumpWidget(page(true));
      await tester.tap(find.byTooltip('Quotation actions'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Convert to sales order'));
      expect(conversions, 1);
      quote['convertedOrderId'] = 'order-1';
      await tester.pumpWidget(page(true));
      expect(find.byTooltip('Quotation actions'), findsNothing);
    },
  );

  testWidgets('PDF actions require export permission and pass saved quote', (
    tester,
  ) async {
    final quote = <String, dynamic>{
      'id': 'q1',
      'number': 'Q-0001',
      'contact': 'Customer',
      'status': 'Draft',
      'validUntil': '2026-12-31',
      'amount': 212.4,
      'items': <dynamic>[],
    };
    var exports = 0;
    var shares = 0;
    Widget page(bool allowed) => MaterialApp(
      home: Scaffold(
        body: QuotationPage(
          quotations: [quote],
          canManage: false,
          canExport: allowed,
          onCreate: () {},
          onEdit: (_) {},
          onStatus: (_, _) {},
          onExport: (selected) {
            expect(selected['id'], 'q1');
            exports++;
          },
          onPrint: (_) {},
          onShareWhatsApp: (selected) {
            expect(selected['id'], 'q1');
            shares++;
          },
        ),
      ),
    );
    await tester.pumpWidget(page(false));
    expect(find.byTooltip('Quotation actions'), findsNothing);
    await tester.pumpWidget(page(true));
    await tester.tap(find.byTooltip('Quotation actions'));
    await tester.pumpAndSettle();
    expect(find.text('Export PDF'), findsOneWidget);
    expect(find.text('Print PDF'), findsOneWidget);
    expect(find.text('Share via WhatsApp'), findsOneWidget);
    await tester.tap(find.text('Export PDF'));
    expect(exports, 1);
    await tester.pumpAndSettle();
    await tester.tap(find.byTooltip('Quotation actions'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Share via WhatsApp'));
    expect(shares, 1);
  });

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
