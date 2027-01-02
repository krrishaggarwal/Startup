import 'dart:convert';
import 'dart:io';

import 'package:encrypt/encrypt.dart' as enc;
import 'package:flutter_test/flutter_test.dart';
import 'package:startup_app/core/business_store.dart';
import 'package:startup_app/core/quotations.dart';
import 'package:startup_app/core/quotation_conversion.dart';
import 'package:startup_app/core/transactions.dart';

import 'transaction_reliability_test.dart' show openingBooks;

void main() {
  Map<String, dynamic> acceptedBooks() {
    final base = openingBooks();
    final created = createQuotation(
      base,
      QuotationInput(
        customerId: 'Customer',
        businessGstin: '',
        lines: const [
          TransactionLineInput(
            productId: 'Tea',
            quantity: 2,
            unitPrice: 100,
            discount: 20,
          ),
        ],
        createdAt: DateTime(2026, 5, 1),
        validUntil: DateTime(2026, 5, 31),
        actor: 'Owner',
      ),
      id: 'quote-1',
    ).data;
    final sent = changeQuotationStatus(
      created,
      id: 'quote-1',
      status: 'Sent',
      at: DateTime(2026, 5, 2),
      actor: 'Owner',
    );
    return changeQuotationStatus(
      sent,
      id: 'quote-1',
      status: 'Accepted',
      at: DateTime(2026, 5, 3),
      actor: 'Owner',
    );
  }

  test(
    'accepted quote converts once with exact saved tax and no posting',
    () async {
      final source = acceptedBooks();
      final preserved = {
        for (final key in [
          'sales',
          'purchases',
          'payments',
          'stockMovements',
          'journals',
        ])
          key: jsonEncode(source[key]),
      };
      final result = convertAcceptedQuotation(
        source,
        quotationId: 'quote-1',
        orderId: 'order-1',
        at: DateTime(2026, 5, 4),
        actor: 'Owner',
      );
      final quote = (result.data['quotations'] as List).single as Map;
      final order = (result.data['orders'] as List).single as Map;
      expect(quote['convertedOrderId'], 'order-1');
      expect(order['sourceQuotationId'], 'quote-1');
      expect(order['sourceQuotationSnapshot'], source['quotations'][0]);
      expect(
        [
          order['subtotal'],
          order['discount'],
          order['cgst'],
          order['sgst'],
          order['igst'],
          order['tax'],
          order['amount'],
        ],
        [180, 20, 16.2, 16.2, 0, 32.4, 212.4],
      );
      expect((order['items'] as List).single['taxRate'], 18);
      for (final entry in preserved.entries) {
        expect(
          jsonEncode(result.data[entry.key]),
          entry.value,
          reason: entry.key,
        );
      }
      expect(
        (result.data['audit'] as List).first['action'],
        'Quotation converted',
      );
      final retried = convertAcceptedQuotation(
        result.data,
        quotationId: 'quote-1',
        orderId: 'different-id',
        at: DateTime(2026, 5, 5),
        actor: 'Owner',
      );
      expect(jsonEncode(retried.data), jsonEncode(result.data));
      final root = await Directory.systemTemp.createTemp('aangan-conversion-');
      addTearDown(() => root.delete(recursive: true));
      final key = enc.Key.fromSecureRandom(32);
      await BusinessStore(root, key).save(result.data);
      final reopened = await BusinessStore(root, key).load();
      expect(
        (reopened['orders'] as List).single['sourceQuotationId'],
        'quote-1',
      );
      expect(
        (reopened['quotations'] as List).single['convertedOrderId'],
        'order-1',
      );
    },
  );

  test('draft or broken links reject conversion without changing source', () {
    final accepted = acceptedBooks();
    final draft = jsonDecode(jsonEncode(accepted)) as Map<String, dynamic>;
    (draft['quotations'] as List).single['status'] = 'Draft';
    expect(
      () => convertAcceptedQuotation(
        draft,
        quotationId: 'quote-1',
        orderId: 'o1',
        at: DateTime(2026, 5, 4),
        actor: 'Owner',
      ),
      throwsFormatException,
    );
    (accepted['quotations'] as List).single['convertedOrderId'] = 'missing';
    expect(
      () => convertAcceptedQuotation(
        accepted,
        quotationId: 'quote-1',
        orderId: 'o1',
        at: DateTime(2026, 5, 4),
        actor: 'Owner',
      ),
      throwsFormatException,
    );
    expect(accepted['orders'], isNull);
  });

  test('conversion rejects changed GST calculation instead of altering accepted offer', () {
    final accepted = acceptedBooks();
    (accepted['products'] as List).first['tax'] = 12;
    final original = jsonEncode(accepted);
    expect(
      () => convertAcceptedQuotation(
        accepted,
        quotationId: 'quote-1',
        orderId: 'order-1',
        at: DateTime(2026, 5, 4),
        actor: 'Owner',
      ),
      throwsFormatException,
    );
    expect(jsonEncode(accepted), original);
  });
}
