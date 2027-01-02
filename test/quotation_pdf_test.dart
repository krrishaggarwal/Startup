import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:image/image.dart' as img;
import 'package:startup_app/core/quotation_pdf.dart';
import 'package:startup_app/core/quotations.dart';
import 'package:startup_app/core/transactions.dart';

import 'transaction_reliability_test.dart' show openingBooks;

void main() {
  test('saved GST quotation renders as a separate valid PDF without posting', () async {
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
        ],
        createdAt: DateTime(2026, 5, 1),
        validUntil: DateTime(2026, 5, 31),
        actor: 'Owner',
        note: 'Deliver in June',
      ),
      id: 'pdf-quote',
    );
    final quote =
        (result.data['quotations'] as List).single as Map<String, dynamic>;
    expect(
      [
        quote['subtotal'],
        quote['cgst'],
        quote['sgst'],
        quote['tax'],
        quote['amount'],
      ],
      [180, 16.2, 16.2, 32.4, 212.4],
    );
    final bytes = await const QuotationPdf().build(
      business: Map<String, dynamic>.from(source['business'] as Map),
      quotation: quote,
    );
    expect(latin1.decode(bytes.take(8).toList()), startsWith('%PDF-'));
    expect(bytes.length, greaterThan(1000));
    if (!Platform.isWindows && File('/usr/bin/pdftotext').existsSync()) {
      final file = await File(
        '${Directory.systemTemp.path}/aangan-quote-${DateTime.now().microsecondsSinceEpoch}.pdf',
      ).writeAsBytes(bytes);
      try {
        final extracted = await Process.run('pdftotext', [file.path, '-']);
        expect(extracted.exitCode, 0);
        final body = extracted.stdout as String;
        for (final value in [
          'QUOTATION',
          'Q-0001',
          '2026-05-31',
          'Tea',
          '180.00',
          '16.20',
          '32.40',
          '212.40',
          'Deliver in June',
        ]) {
          expect(body, contains(value));
        }
      } finally {
        await file.delete();
      }
    }
    expect(result.data['sales'], source['sales']);
    expect(result.data['journals'], source['journals']);
    expect(result.data['stockMovements'], source['stockMovements']);
  });

  test('quotation PDF rejects missing lines and malformed logo', () async {
    final quote = <String, dynamic>{'items': <dynamic>[]};
    await expectLater(
      const QuotationPdf().build(business: const {}, quotation: quote),
      throwsFormatException,
    );
    expect(() => decodeBusinessLogo('not base64'), throwsFormatException);
  });

  test('quotation PDF embeds a configured PNG logo', () async {
    final encoded = base64Encode(img.encodePng(img.Image(width: 2, height: 2)));
    expect(decodeBusinessLogo(encoded), isNotEmpty);
    final bytes = await const QuotationPdf().build(
      business: {'name': 'Business', 'logoPng': encoded},
      quotation: {
        'number': 'Q-LOGO',
        'contact': 'Customer',
        'validUntil': '2026-12-31',
        'items': [
          {
            'product': 'Tea',
            'quantity': 1,
            'unitPrice': 100,
            'taxable': 100,
            'amount': 100,
          },
        ],
        'subtotal': 100,
        'amount': 100,
      },
    );
    expect(latin1.decode(bytes.take(8).toList()), startsWith('%PDF-'));
    expect(bytes.length, greaterThan(1000));
  });
}
