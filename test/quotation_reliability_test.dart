import 'dart:convert';
import 'dart:io';

import 'package:encrypt/encrypt.dart' as enc;
import 'package:flutter_test/flutter_test.dart';
import 'package:startup_app/core/business_store.dart';
import 'package:startup_app/core/catalog_safety.dart';
import 'package:startup_app/core/quotations.dart';
import 'package:startup_app/core/transactions.dart';

import 'transaction_reliability_test.dart' show openingBooks;

void main() {
  QuotationInput input({DateTime? validUntil}) => QuotationInput(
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
    validUntil: validUntil ?? DateTime(2026, 5, 31),
    actor: 'Owner',
  );

  test('local quotation has exact GST and no posting effects', () async {
    final original = openingBooks();
    final protected = {
      for (final key in [
        'products',
        'contacts',
        'sales',
        'purchases',
        'orders',
        'payments',
        'stockMovements',
        'journals',
      ])
        key: jsonEncode(original[key]),
    };
    final result = createQuotation(original, input(), id: 'quote-1');
    final quote = (result.data['quotations'] as List).single as Map;
    expect(quote['number'], 'Q-0001');
    expect(quote['status'], 'Draft');
    expect(quote['validUntil'], '2026-05-31');
    expect(
      [
        quote['subtotal'],
        quote['discount'],
        quote['cgst'],
        quote['sgst'],
        quote['igst'],
        quote['tax'],
        quote['amount'],
      ],
      [180, 20, 16.2, 16.2, 0, 32.4, 212.4],
    );
    expect((quote['items'] as List).single['product'], 'Tea');
    expect(productHasHistory(result.data, 'Tea'), isTrue);
    expect(
      (result.data['audit'] as List).single['action'],
      'Quotation created',
    );
    for (final entry in protected.entries) {
      expect(
        jsonEncode(result.data[entry.key]),
        entry.value,
        reason: entry.key,
      );
    }
    expect(original.containsKey('quotations'), isFalse);

    final root = await Directory.systemTemp.createTemp('aangan-quotation-');
    addTearDown(() => root.delete(recursive: true));
    final key = enc.Key.fromSecureRandom(32);
    final store = BusinessStore(root, key);
    await store.save(result.data);
    final reopened = await BusinessStore(root, key).load();
    expect(reopened['quotations'], result.data['quotations']);
    expect(reopened['journals'], original['journals']);
    final backup = File('${root.path}/quotation-backup.enc');
    await store.exportBackup(backup);
    final isolated = BusinessStore(Directory('${root.path}/restored'), key);
    await isolated.restoreFromBackup(backup);
    expect((await isolated.load())['quotations'], result.data['quotations']);
  });

  test('interstate, invalid input and guarded lifecycle', () {
    final books = openingBooks();
    (books['contacts'] as List).first['gstState'] = '29';
    expect(
      () => createQuotation(
        books,
        input(validUntil: DateTime(2026, 4, 30)),
        id: 'invalid',
      ),
      throwsFormatException,
    );
    expect(books.containsKey('quotations'), isFalse);
    final first = createQuotation(books, input(), id: 'quote-1').data;
    final quote = (first['quotations'] as List).single as Map;
    expect([quote['cgst'], quote['sgst'], quote['igst']], [0, 0, 32.4]);
    expect(
      () => createQuotation(first, input(), id: 'quote-1'),
      throwsFormatException,
    );
    expect(
      () => changeQuotationStatus(
        first,
        id: 'quote-1',
        status: 'Accepted',
        at: DateTime(2026, 5, 2),
        actor: 'Owner',
      ),
      throwsFormatException,
    );
    final sent = changeQuotationStatus(
      first,
      id: 'quote-1',
      status: 'Sent',
      at: DateTime(2026, 5, 2),
      actor: 'Owner',
    );
    final accepted = changeQuotationStatus(
      sent,
      id: 'quote-1',
      status: 'Accepted',
      at: DateTime(2026, 5, 3),
      actor: 'Owner',
    );
    expect((accepted['quotations'] as List).single['status'], 'Accepted');
    expect((accepted['journals'] as List).length, 1);
    expect((accepted['audit'] as List).length, 3);
    expect(
      () => changeQuotationStatus(
        accepted,
        id: 'quote-1',
        status: 'Lost',
        at: DateTime(2026, 5, 4),
        actor: 'Owner',
      ),
      throwsFormatException,
    );
    expect(
      quotationEffectiveStatus(quote, asOf: DateTime(2026, 6, 1)),
      'Expired',
    );
    expect(
      () => changeQuotationStatus(
        first,
        id: 'quote-1',
        status: 'Sent',
        at: DateTime(2026, 6, 1),
        actor: 'Owner',
      ),
      throwsFormatException,
    );
    expect(
      () => reviseQuotation(sent, id: 'quote-1', input: input()),
      throwsFormatException,
    );
  });

  test('draft revision validates line amounts and remains non-posting', () {
    final books = createQuotation(openingBooks(), input(), id: 'quote-1').data;
    final invalid = QuotationInput(
      customerId: 'Customer',
      businessGstin: '',
      lines: const [
        TransactionLineInput(
          productId: 'Tea',
          quantity: 2,
          unitPrice: 100,
          discount: 201,
        ),
      ],
      createdAt: DateTime(2026, 5, 2),
      validUntil: DateTime(2026, 5, 31),
      actor: 'Owner',
    );
    expect(
      () => reviseQuotation(books, id: 'quote-1', input: invalid),
      throwsFormatException,
    );
    expect((books['quotations'] as List).single['amount'], 212.4);
    final edited = reviseQuotation(
      books,
      id: 'quote-1',
      input: QuotationInput(
        customerId: 'Customer',
        businessGstin: '',
        lines: const [
          TransactionLineInput(
            productId: 'Tea',
            quantity: 3,
            unitPrice: 100,
            discount: 30,
          ),
        ],
        createdAt: DateTime(2026, 5, 2),
        validUntil: DateTime(2026, 5, 31),
        actor: 'Owner',
      ),
    );
    expect((edited['quotations'] as List).single['amount'], 318.6);
    expect((edited['journals'] as List).length, 1);
    expect((edited['products'] as List).first['stock'], 10);
  });

  test('multi-line quotation can offer stock not yet on hand', () {
    final source = openingBooks();
    final result = createQuotation(
      source,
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
          TransactionLineInput(productId: 'Coffee', quantity: 1, unitPrice: 50),
        ],
        createdAt: DateTime(2026, 5, 1),
        validUntil: DateTime(2026, 5, 31),
        actor: 'Owner',
      ),
      id: 'multi',
    );
    final quote = (result.data['quotations'] as List).single as Map;
    expect(quote['items'], hasLength(2));
    expect(
      [quote['subtotal'], quote['tax'], quote['amount']],
      [230, 41.4, 271.4],
    );
    expect((result.data['products'] as List)[1]['stock'], 0);
    expect(result.data['journals'], source['journals']);
  });
}
