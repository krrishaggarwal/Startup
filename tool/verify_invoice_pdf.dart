import 'dart:convert';

import 'package:pdf/pdf.dart' show PdfPageFormat;

import 'package:startup_app/core/invoice_pdf.dart';

Future<void> main() async {
  const generator = InvoicePdf();
  final business = {
    'name': 'Aangan Sample Traders',
    'address': 'Test Road, Jaipur',
    'phone': '9000000000',
    'gstin': '08ABCDE1234F1Z5',
  };
  final document = {
    'number': 'INV-0001',
    'date': DateTime.utc(2026, 10, 22).toIso8601String(),
    'items': [
      {
        'product': 'Sample item',
        'hsn': '1234',
        'quantity': 2,
        'unit': 'pcs',
        'unitPrice': 100,
        'discount': 0,
        'taxRate': 5,
        'tax': 10,
        'amount': 210,
      },
    ],
    'subtotal': 200,
    'discount': 0,
    'cgst': 5,
    'sgst': 5,
    'igst': 0,
    'tax': 10,
    'amount': 210,
    'paid': 100,
    'returnedAmount': 0,
    'irnResponse': {
      'irn': 'a' * 64,
      'ackNumber': '1826',
      'ackDate': '2026-10-22T10:00:00',
      'signedQrCode': 'opaque-signed-qr-payload',
      'signatureVerifiedLocally': false,
    },
    'ewayBillDetails': {
      'ewayBillNo': '123456789012',
      'ewayBillDate': '24/10/2026 09:00:00 AM',
      'validUpto': '25/10/2026 11:59:00 PM',
    },
    'paymentMode': 'UPI',
    'status': 'Partial',
  };
  final contact = {'name': 'Sample Customer', 'address': 'Market Road'};
  final narrowFormat = thermalInvoicePageFormat(widthMm: 58, marginMm: 3);
  if ((narrowFormat.width - 58 * PdfPageFormat.mm).abs() > 0.01 ||
      (narrowFormat.marginLeft - 3 * PdfPageFormat.mm).abs() > 0.01) {
    throw StateError('Thermal receipt width or margin was not applied.');
  }
  final clampedFormat = thermalInvoicePageFormat(widthMm: 99, marginMm: 20);
  if ((clampedFormat.width - 80 * PdfPageFormat.mm).abs() > 0.01 ||
      (clampedFormat.marginLeft - 8 * PdfPageFormat.mm).abs() > 0.01) {
    throw StateError(
      'Thermal receipt settings did not enforce supported limits.',
    );
  }
  final creditNote = {
    'number': 'SRT-0001',
    'originalNumber': 'INV-0001',
    'date': DateTime.utc(2026, 10, 23).toIso8601String(),
    'items': [
      {
        'product': 'Sample item',
        'hsn': '1234',
        'quantity': 1,
        'unit': 'pcs',
        'unitPrice': 100,
        'taxable': 100,
        'taxRate': 5,
        'tax': 5,
        'cgst': 2.5,
        'sgst': 2.5,
        'igst': 0,
        'amount': 105,
      },
    ],
    'amount': 105,
    'tax': 5,
    'cgst': 2.5,
    'sgst': 2.5,
    'igst': 0,
    'irnResponse': {
      'irn': 'b' * 64,
      'ackNumber': '1827',
      'ackDate': '2026-10-23T10:00:00',
      'signedQrCode': 'opaque-signed-credit-note-qr',
      'signatureVerifiedLocally': false,
    },
  };
  final debitNote = {
    'number': 'PRT-0001',
    'originalNumber': 'PUR-0001',
    'kind': 'purchase',
    'date': DateTime.utc(2026, 10, 23).toIso8601String(),
    'items': [
      {
        'product': 'Sample item',
        'hsn': '1234',
        'quantity': 1,
        'unit': 'pcs',
        'unitPrice': 100,
        'taxable': 100,
        'taxRate': 5,
        'tax': 5,
        'cgst': 2.5,
        'sgst': 2.5,
        'igst': 0,
        'amount': 105,
      },
    ],
    'amount': 105,
    'tax': 5,
    'cgst': 2.5,
    'sgst': 2.5,
    'igst': 0,
  };
  for (final thermal in [false, true]) {
    final bytes = await generator.build(
      business: business,
      document: document,
      contact: contact,
      documentKind: 'Sale',
      currency: 'INR',
      thermal: thermal,
    );
    final header = utf8.decode(bytes.take(8).toList());
    if (!header.startsWith('%PDF-') || bytes.length < 500) {
      throw StateError('Invoice ${thermal ? 'thermal' : 'A4'} PDF is invalid.');
    }
    final noteBytes = await generator.build(
      business: business,
      document: creditNote,
      contact: contact,
      documentKind: 'Credit note',
      currency: 'INR',
      thermal: thermal,
    );
    final noteHeader = utf8.decode(noteBytes.take(8).toList());
    if (!noteHeader.startsWith('%PDF-') || noteBytes.length < 500) {
      throw StateError(
        'Credit note ${thermal ? 'thermal' : 'A4'} PDF is invalid.',
      );
    }
    final debitNoteBytes = await generator.build(
      business: business,
      document: debitNote,
      contact: {'name': 'Sample Supplier'},
      documentKind: 'Debit note',
      currency: 'INR',
      thermal: thermal,
    );
    final debitHeader = utf8.decode(debitNoteBytes.take(8).toList());
    if (!debitHeader.startsWith('%PDF-') || debitNoteBytes.length < 500) {
      throw StateError(
        'Debit note ${thermal ? 'thermal' : 'A4'} PDF is invalid.',
      );
    }
  }
  final narrowReceipt = await generator.build(
    business: business,
    document: document,
    contact: contact,
    documentKind: 'Sale',
    currency: 'INR',
    thermal: true,
    thermalWidthMm: 58,
    thermalMarginMm: 2,
  );
  if (!utf8.decode(narrowReceipt.take(8).toList()).startsWith('%PDF-') ||
      narrowReceipt.length < 500) {
    throw StateError('58 mm thermal receipt PDF is invalid.');
  }
  print(
    'Verified A4 and thermal invoice, credit-note, and debit-note PDF generation.',
  );
}
