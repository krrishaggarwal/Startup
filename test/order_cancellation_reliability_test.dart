import 'package:flutter_test/flutter_test.dart';
import 'package:startup_app/core/orders.dart';
import 'package:startup_app/core/transactions.dart';

import 'transaction_reliability_test.dart' show openingBooks;

void main() {
  for (final sale in [true, false]) {
    for (final partial in [true, false]) {
      test(
        '${sale ? 'Sales' : 'Purchase'} order cancellation preserves posted records, partial=$partial',
        () {
          var data = createOrder(
            openingBooks(),
            OrderInput(
              kind: sale ? 'sale' : 'purchase',
              contactId: sale ? 'Customer' : 'Supplier',
              createdAt: DateTime(2026, 5, 1),
              expectedDate: DateTime(2026, 5, 3),
              actor: 'Owner',
              lines: const [
                TransactionLineInput(
                  productId: 'Tea',
                  quantity: 4,
                  unitPrice: 100,
                ),
              ],
            ),
            id: 'order-1',
          ).data;
          if (partial) {
            data = fulfillOrder(
              source: data,
              orderId: 'order-1',
              fulfilledByLineId: {'order-1-line-0': 1},
              paid: 0,
              paymentMode: 'Credit',
              actor: 'Owner',
              createdAt: DateTime(2026, 5, 2),
              dueDate: DateTime(2026, 5, 20),
            ).data;
          }
          final cancelled = cancelOrder(
            source: data,
            orderId: 'order-1',
            actor: 'Owner',
            cancelledAt: DateTime(2026, 5, 3),
          ).data;
          for (final collection in [
            'sales',
            'purchases',
            'journals',
            'contacts',
            'products',
            'stockMovements',
          ]) {
            expect(cancelled[collection], data[collection], reason: collection);
          }
          final order = (cancelled['orders'] as List).single;
          expect(order['status'], 'Cancelled');
          expect(
            order['cancelledQuantities'].single['quantity'],
            partial ? 3 : 4,
          );
          expect(
            (cancelled['audit'] as List).first['action'],
            'Order cancelled',
          );
          expect(
            () => cancelOrder(
              source: cancelled,
              orderId: 'order-1',
              actor: 'Owner',
            ),
            throwsFormatException,
          );
          expect(
            () => fulfillOrder(
              source: cancelled,
              orderId: 'order-1',
              fulfilledByLineId: {'order-1-line-0': 1},
              paid: 0,
              paymentMode: 'Credit',
              actor: 'Owner',
              createdAt: DateTime(2026, 5, 4),
              dueDate: DateTime(2026, 5, 20),
            ),
            throwsFormatException,
          );
        },
      );
    }
  }
}
