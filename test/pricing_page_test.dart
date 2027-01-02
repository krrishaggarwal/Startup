import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:startup_app/ui/pricing_page.dart';
import 'package:startup_app/ui/quotation_page.dart';
import 'package:startup_app/core/pricing.dart';

import 'transaction_reliability_test.dart' show openingBooks;

void main() {
  testWidgets('pricing management requires settings permission', (
    tester,
  ) async {
    final data = openingBooks();
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: PricingPage(
            data: data,
            canManage: false,
            onSaveList: (_, _, _, _, _, _) => fail('Restricted list change'),
            onAssignList: (_, _) => fail('Restricted assignment'),
            onSaveCustomerPrice: (_, _, _, _, _, _) =>
                fail('Restricted rate change'),
          ),
        ),
      ),
    );
    expect(find.text('Price lists & customer prices'), findsOneWidget);
    expect(find.text('Save price list'), findsNothing);
    expect(find.text('Assign list'), findsNothing);
    expect(find.text('Save customer price'), findsNothing);
  });

  testWidgets('quotation editor shows selected and manual pricing source', (
    tester,
  ) async {
    final base = openingBooks();
    (base['products'] as List).first['price'] = 100;
    final priced = upsertCustomerPrice(
      base,
      id: 'rate',
      customerId: 'Customer',
      productId: 'Tea',
      price: 80,
      validFrom: '2026-01-01',
      validUntil: null,
      actor: 'Owner',
      at: DateTime(2026, 1, 1),
    );
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: QuotationEditor(data: priced, actor: 'Owner'),
        ),
      ),
    );
    expect(find.text('Price source: Customer price'), findsOneWidget);
    await tester.enterText(find.widgetWithText(TextField, 'Unit price'), '75');
    await tester.pump();
    expect(find.text('Price source: Manual override'), findsOneWidget);
  });
}
