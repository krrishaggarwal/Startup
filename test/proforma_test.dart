import 'dart:convert';
import 'dart:io';

import 'package:encrypt/encrypt.dart' as enc;
import 'package:flutter_test/flutter_test.dart';
import 'package:startup_app/core/business_store.dart';
import 'package:startup_app/core/proformas.dart';
import 'package:startup_app/core/quotation_pdf.dart';
import 'package:startup_app/core/quotations.dart';
import 'package:startup_app/core/transactions.dart';

import 'transaction_reliability_test.dart' show openingBooks;

void main() {
  QuotationInput input({double quantity = 2, DateTime? validUntil}) =>
      QuotationInput(
        customerId: 'Customer',
        businessGstin: '',
        lines: [
          TransactionLineInput(
            productId: 'Tea',
            quantity: quantity,
            unitPrice: 100,
            discount: 20,
          ),
        ],
        createdAt: DateTime(2026, 5, 1),
        validUntil: validUntil ?? DateTime(2026, 5, 31),
        actor: 'Owner',
        note: 'Delivery in June',
      );

  test(
    'proforma saves exact GST offer without stock, dues or journal changes',
    () async {
      final source = openingBooks();
      final protected = {
        for (final key in [
          'sales',
          'purchases',
          'orders',
          'payments',
          'stockMovements',
          'journals',
          'contacts',
          'products',
        ])
          key: jsonEncode(source[key]),
      };
      final result = createProforma(source, input(), id: 'pf-1');
      final document = (result.data['proformas'] as List).single as Map;
      expect(document['number'], 'PF-0001');
      expect(document['status'], 'Draft');
      expect(document['validUntil'], '2026-05-31');
      expect(
        [
          document['subtotal'],
          document['discount'],
          document['cgst'],
          document['sgst'],
          document['igst'],
          document['tax'],
          document['amount'],
        ],
        [180, 20, 16.2, 16.2, 0, 32.4, 212.4],
      );
      for (final entry in protected.entries) {
        expect(
          jsonEncode(result.data[entry.key]),
          entry.value,
          reason: entry.key,
        );
      }
      expect(
        (result.data['audit'] as List).first['action'],
        'Proforma created',
      );
      final root = await Directory.systemTemp.createTemp('aangan-proforma-');
      addTearDown(() => root.delete(recursive: true));
      final key = enc.Key.fromSecureRandom(32);
      await BusinessStore(root, key).save(result.data);
      final reopened = await BusinessStore(root, key).load();
      expect(reopened['proformas'], result.data['proformas']);
    },
  );

  test('proforma validation and revisions retain one document', () {
    final source = openingBooks();
    expect(
      () => createProforma(
        source,
        input(validUntil: DateTime(2026, 4, 30)),
        id: 'bad',
      ),
      throwsFormatException,
    );
    final first = createProforma(source, input(), id: 'pf-1');
    expect(
      () => createProforma(first.data, input(), id: 'pf-1'),
      throwsFormatException,
    );
    final edited = reviseProforma(
      first.data,
      id: 'pf-1',
      input: input(quantity: 3),
    );
    expect((edited['proformas'] as List).length, 1);
    expect((edited['proformas'] as List).single['amount'], 330.4);
    expect((edited['audit'] as List).first['action'], 'Proforma revised');
  });

  test('proforma PDF is labelled and contains saved totals and validity', () async {
    final source = openingBooks();
    final document =
        (createProforma(source, input(), id: 'pf-1').data['proformas'] as List)
                .single
            as Map<String, dynamic>;
    final bytes = await const QuotationPdf().build(
      business: Map<String, dynamic>.from(source['business'] as Map),
      quotation: document,
      proforma: true,
    );
    expect(latin1.decode(bytes.take(8).toList()), startsWith('%PDF-'));
    if (!Platform.isWindows && File('/usr/bin/pdftotext').existsSync()) {
      final file = await File(
        '${Directory.systemTemp.path}/aangan-pf-${DateTime.now().microsecondsSinceEpoch}.pdf',
      ).writeAsBytes(bytes);
      try {
        final extracted = await Process.run('pdftotext', [file.path, '-']);
        expect(extracted.exitCode, 0);
        final body = extracted.stdout as String;
        for (final value in [
          'PROFORMA INVOICE',
          'PF-0001',
          'Customer',
          'Tea',
          '2026-05-31',
          '180.00',
          '16.20',
          '32.40',
          '212.40',
        ]) {
          expect(body, contains(value));
        }
        expect(body, contains('not a tax invoice'));
      } finally {
        await file.delete();
      }
    }
  });
}
