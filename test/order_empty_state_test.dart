import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:startup_app/main.dart' as app;

void main() {
  Future<void> showOrders(
    WidgetTester tester, {
    required bool canCreateSale,
    required bool canCreatePurchase,
    List<Map<String, dynamic>> orders = const [],
  }) async {
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: app.OrdersPage(
            orders: orders,
            canCreateSale: canCreateSale,
            canCreatePurchase: canCreatePurchase,
            onCreateSale: () {},
            onCreatePurchase: () {},
            onFulfill: (_) {},
            onCancel: (_) {},
            onOpen: (_) {},
          ),
        ),
      ),
    );
  }

  testWidgets('empty orders guidance follows available creation actions', (
    tester,
  ) async {
    await showOrders(tester, canCreateSale: false, canCreatePurchase: false);
    expect(find.text('No orders yet.'), findsOneWidget);
    expect(
      find.textContaining('Create a sales or purchase order'),
      findsNothing,
    );

    await showOrders(tester, canCreateSale: true, canCreatePurchase: false);
    expect(
      find.text(
        'No orders yet. Create a sales order to track pending quantities.',
      ),
      findsOneWidget,
    );

    await showOrders(tester, canCreateSale: false, canCreatePurchase: true);
    expect(
      find.text(
        'No orders yet. Create a purchase order to track pending quantities.',
      ),
      findsOneWidget,
    );
  });

  testWidgets('a search miss is distinct from an empty order list', (
    tester,
  ) async {
    await showOrders(
      tester,
      canCreateSale: true,
      canCreatePurchase: true,
      orders: [
        {'number': 'SO-1', 'contact': 'Synthetic Customer', 'kind': 'sale'},
      ],
    );
    await tester.enterText(find.byType(TextField), 'missing order');
    await tester.pump();
    expect(find.text('No orders match that search.'), findsOneWidget);
    expect(
      find.textContaining('Create a sales or purchase order'),
      findsNothing,
    );
  });
}
