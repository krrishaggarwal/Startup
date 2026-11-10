import 'dart:convert';

import 'package:startup_app/core/einvoice.dart';
import 'package:startup_app/core/irp_response.dart';

void check(bool condition, String message) {
  if (!condition) throw StateError(message);
}

void expectFormatError(void Function() action, String message) {
  try {
    action();
  } on FormatException {
    return;
  }
  throw StateError(message);
}

void main() {
  final invoiceDate = DateTime(2026, 10, 24);
  const gstin = '07ABCDE1234F1Z5';
  const number = 'INV-0001';
  final irn = expectedIrn(
    supplierGstin: gstin,
    documentType: 'INV',
    documentNumber: number,
    documentDate: invoiceDate,
  );
  final response = {
    'Status': '1',
    'Data': {
      'AckNo': '1826',
      'AckDt': '2026-10-24T10:30:00',
      'Irn': irn,
      'SignedInvoice': 'opaque-signed-invoice-content',
      'SignedQRCode': 'opaque-signed-qr-content',
      'Status': 'ACT',
    },
  };
  final imported = parseIrpResponse(
    source: jsonEncode(response),
    supplierGstin: gstin,
    documentType: 'INV',
    documentNumber: number,
    documentDate: invoiceDate,
  );
  check(imported['irn'] == irn, 'The IRN was not imported.');
  check(
    imported['ackNumber'] == '1826',
    'The acknowledgement was not imported.',
  );
  check(
    imported['status'] == 'Active',
    'The active status was not normalized.',
  );
  expectFormatError(
    () => parseIrpResponse(
      source: jsonEncode({
        ...response,
        'Data': {...response['Data'] as Map, 'Irn': '0' * 64},
      }),
      supplierGstin: gstin,
      documentType: 'INV',
      documentNumber: number,
      documentDate: invoiceDate,
    ),
    'A response for a different invoice was accepted.',
  );
  expectFormatError(
    () => buildIrpInvoicePayload(
      business: {
        'name': 'Seller',
        'gstin': gstin,
        'gstState': '07',
        'address': '1 Road',
        'location': 'New Delhi',
        'pincode': '110001',
      },
      invoice: {'number': 'inv-1', 'date': invoiceDate.toIso8601String()},
      buyer: {'gstin': '29ABCDE1234F1Z5'},
    ),
    'A lowercase IRP document number was accepted.',
  );
  print(
    'Verified IRP response matching, metadata extraction, and doc-number rules.',
  );
}
