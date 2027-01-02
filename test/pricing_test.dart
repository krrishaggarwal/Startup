import 'dart:convert';
import 'dart:io';

import 'package:encrypt/encrypt.dart' as enc;
import 'package:flutter_test/flutter_test.dart';
import 'package:startup_app/core/business_store.dart';
import 'package:startup_app/core/pricing.dart';
import 'package:startup_app/core/quotations.dart';
import 'package:startup_app/core/transactions.dart';

import 'transaction_reliability_test.dart' show openingBooks;

void main() {
  test('customer rate takes precedence over dated list and default', () async {
    final base = openingBooks();
    (base['products'] as List).first['price'] = 100;
    final listed = upsertPriceList(
      base,
      id: 'retail',
      name: 'Retail',
      validFrom: '2026-05-01',
      validUntil: '2026-12-31',
      prices: {'Tea': 90},
      actor: 'Owner',
      at: DateTime(2026, 5, 1),
    );
    final assigned = assignCustomerPriceList(
      listed,
      customerId: 'Customer',
      listId: 'retail',
      actor: 'Owner',
      at: DateTime(2026, 5, 1),
    );
    expect(
      (assigned['contacts'] as List).first.containsKey('priceListId'),
      isFalse,
    );
    expect(
      (assigned['customerPriceListAssignments'] as List).single['listId'],
      'retail',
    );
    expect(
      resolveSalePrice(
        assigned,
        customerId: 'Customer',
        productId: 'Tea',
        at: DateTime(2026, 6, 1),
      ).price,
      90,
    );
    expect(
      resolveSalePrice(
        assigned,
        customerId: 'Customer',
        productId: 'Tea',
        at: DateTime(2026, 6, 1),
      ).source,
      'Price list: Retail',
    );
    final specific = upsertCustomerPrice(
      assigned,
      id: 'rate-1',
      customerId: 'Customer',
      productId: 'Tea',
      price: 80,
      validFrom: '2026-06-01',
      validUntil: '2026-06-30',
      actor: 'Owner',
      at: DateTime(2026, 5, 2),
    );
    expect(
      resolveSalePrice(
        specific,
        customerId: 'Customer',
        productId: 'Tea',
        at: DateTime(2026, 6, 1),
      ).price,
      80,
    );
    expect(
      resolveSalePrice(
        specific,
        customerId: 'Customer',
        productId: 'Tea',
        at: DateTime(2026, 6, 1),
      ).source,
      'Customer price',
    );
    expect(
      resolveSalePrice(
        specific,
        customerId: 'Customer',
        productId: 'Tea',
        at: DateTime(2026, 7, 1),
      ).price,
      90,
    );
    expect(
      resolveSalePrice(
        specific,
        customerId: 'Customer',
        productId: 'Tea',
        at: DateTime(2027, 1, 1),
      ).price,
      100,
    );
    expect((specific['audit'] as List).length, 3);
    final root = await Directory.systemTemp.createTemp('aangan-pricing-');
    addTearDown(() => root.delete(recursive: true));
    final key = enc.Key.fromSecureRandom(32);
    await BusinessStore(root, key).save(specific);
    final reopened = await BusinessStore(root, key).load();
    expect(
      resolveSalePrice(
        reopened,
        customerId: 'Customer',
        productId: 'Tea',
        at: DateTime(2026, 6, 1),
      ).price,
      80,
    );
  });

  test(
    'pricing rejects overlaps, bad dates and unauthorized catalog references',
    () {
      final base = openingBooks();
      expect(
        () => upsertPriceList(
          base,
          id: 'bad',
          name: 'Bad',
          validFrom: '2026-02-30',
          validUntil: null,
          prices: {'Tea': 1},
          actor: 'Owner',
          at: DateTime(2026, 5, 1),
        ),
        throwsFormatException,
      );
      expect(
        () => upsertPriceList(
          base,
          id: 'bad',
          name: 'Bad',
          validFrom: '2026-05-01',
          validUntil: null,
          prices: {'missing': 1},
          actor: 'Owner',
          at: DateTime(2026, 5, 1),
        ),
        throwsFormatException,
      );
      final first = upsertCustomerPrice(
        base,
        id: 'a',
        customerId: 'Customer',
        productId: 'Tea',
        price: 80,
        validFrom: '2026-05-01',
        validUntil: '2026-06-30',
        actor: 'Owner',
        at: DateTime(2026, 5, 1),
      );
      expect(
        () => upsertCustomerPrice(
          first,
          id: 'b',
          customerId: 'Customer',
          productId: 'Tea',
          price: 70,
          validFrom: '2026-06-30',
          validUntil: '2026-07-31',
          actor: 'Owner',
          at: DateTime(2026, 5, 2),
        ),
        throwsFormatException,
      );
      expect(base.containsKey('customerPrices'), isFalse);
    },
  );

  test(
    'new quotation uses selected rate while historical amount stays fixed',
    () {
      final base = openingBooks();
      (base['products'] as List).first['price'] = 100;
      final quote = createQuotation(
        base,
        QuotationInput(
          customerId: 'Customer',
          businessGstin: '',
          lines: const [
            TransactionLineInput(productId: 'Tea', quantity: 2, unitPrice: 100),
          ],
          createdAt: DateTime(2026, 5, 1),
          validUntil: DateTime(2026, 6, 1),
          actor: 'Owner',
        ),
        id: 'q1',
      ).data;
      final before = jsonEncode(quote['quotations']);
      final priced = upsertCustomerPrice(
        quote,
        id: 'rate',
        customerId: 'Customer',
        productId: 'Tea',
        price: 80,
        validFrom: '2026-05-02',
        validUntil: null,
        actor: 'Owner',
        at: DateTime(2026, 5, 2),
      );
      expect(jsonEncode(priced['quotations']), before);
      expect(
        resolveSalePrice(
          priced,
          customerId: 'Customer',
          productId: 'Tea',
          at: DateTime(2026, 5, 3),
        ).price,
        80,
      );
    },
  );

  test('selected pricing source is retained on a saved quotation', () {
    final base = openingBooks();
    final created = createQuotation(
      base,
      QuotationInput(
        customerId: 'Customer',
        businessGstin: '',
        lines: const [
          TransactionLineInput(
            productId: 'Tea',
            quantity: 1,
            unitPrice: 80,
            priceSource: 'Customer price',
          ),
        ],
        createdAt: DateTime(2026, 5, 1),
        validUntil: DateTime(2026, 5, 31),
        actor: 'Owner',
      ),
      id: 'priced-q',
    );
    expect(
      (created.data['quotations'] as List).single['items'][0]['priceSource'],
      'Customer price',
    );
  });

  test('selected customer price posts exact sale figures without rewriting pricing rules', () {
    final base = openingBooks();
    (base['products'] as List).first['price'] = 100;
    final priced = upsertCustomerPrice(
      base,
      id: 'rate',
      customerId: 'Customer',
      productId: 'Tea',
      price: 80,
      validFrom: '2026-05-01',
      validUntil: null,
      actor: 'Owner',
      at: DateTime(2026, 5, 1),
    );
    final selected = resolveSalePrice(
      priced,
      customerId: 'Customer',
      productId: 'Tea',
      at: DateTime(2026, 5, 2),
    );
    final posted = createTransaction(
      priced,
      TransactionInput(
        kind: 'sale',
        contactId: 'Customer',
        productId: 'Tea',
        quantity: 2,
        unitPrice: selected.price,
        paid: 0,
        paymentMode: 'Credit',
        lines: [
          TransactionLineInput(
            productId: 'Tea',
            quantity: 2,
            unitPrice: selected.price,
            priceSource: selected.source,
          ),
        ],
        createdAt: DateTime(2026, 5, 2),
        actor: 'Owner',
      ),
    ).data;
    final sale = (posted['sales'] as List).single as Map;
    expect(
      [sale['subtotal'], sale['cgst'], sale['sgst'], sale['amount']],
      [160, 14.4, 14.4, 188.8],
    );
    expect((sale['items'] as List).single['priceSource'], 'Customer price');
    expect((posted['contacts'] as List).first['balance'], 188.8);
    expect((posted['products'] as List).first['stock'], 8);
    final journal = (posted['journals'] as List).last as Map;
    final entries = (journal['entries'] as List).whereType<Map>();
    expect(
      entries.fold<double>(
        0,
        (sum, row) => sum + (row['debit'] as num).toDouble(),
      ),
      entries.fold<double>(
        0,
        (sum, row) => sum + (row['credit'] as num).toDouble(),
      ),
    );
    expect(posted['customerPrices'], priced['customerPrices']);
  });
}
