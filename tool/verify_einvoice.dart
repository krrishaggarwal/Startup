import 'package:startup_app/core/einvoice.dart';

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
  final business = <String, dynamic>{
    'name': 'Aangan Traders',
    'gstin': '07ABCDE1234F1Z5',
    'gstState': '07',
    'address': '12 Main Road',
    'location': 'New Delhi',
    'pincode': '110001',
  };
  final buyer = <String, dynamic>{
    'name': 'Buyer Limited',
    'gstin': '29ABCDE1234F1Z5',
    'gstState': '29',
    'address': '45 Market Road',
    'location': 'Bengaluru',
    'pincode': '560001',
    'phone': '9876543210',
  };
  final invoice = <String, dynamic>{
    'number': 'INV-0001',
    'date': '2026-10-05T10:00:00',
    'businessGstin': '07ABCDE1234F1Z5',
    'businessGstState': '07',
    'businessAddress': '12 Main Road',
    'businessLocation': 'New Delhi',
    'businessPincode': '110001',
    'amount': 112.0,
    'items': [
      {
        'product': 'Rice',
        'quantity': 1.0,
        'unit': 'kg',
        'unitPrice': 100.0,
        'discount': 0.0,
        'taxable': 100.0,
        'taxRate': 12.0,
        'hsn': '1006',
        'taxType': 'Inter-state',
        'cgst': 0.0,
        'sgst': 0.0,
        'igst': 12.0,
      },
    ],
  };
  final payload = buildIrpInvoicePayload(
    business: business,
    invoice: invoice,
    buyer: buyer,
  );
  final doc = payload['DocDtls'] as Map;
  final seller = payload['SellerDtls'] as Map;
  final recipient = payload['BuyerDtls'] as Map;
  final item = (payload['ItemList'] as List).single as Map;
  final values = payload['ValDtls'] as Map;
  check(
    payload['Version'] == '1.1' &&
        (payload['TranDtls'] as Map)['SupTyp'] == 'B2B' &&
        doc['Typ'] == 'INV' &&
        doc['No'] == 'INV-0001' &&
        doc['Dt'] == '05/10/2026',
    'IRP document header fields were not generated correctly.',
  );
  check(
    seller['Gstin'] == business['gstin'] &&
        seller['Pin'] == 110001 &&
        recipient['Gstin'] == buyer['gstin'] &&
        recipient['Pos'] == '29',
    'IRP seller or buyer registration fields were not generated.',
  );
  check(
    item['HsnCd'] == '1006' &&
        item['Unit'] == 'KGS' &&
        item['AssAmt'] == 100.0 &&
        item['IgstAmt'] == 12.0 &&
        values['TotInvVal'] == 112.0,
    'IRP item or total values were not generated.',
  );
  final creditNotePayload = buildIrpInvoicePayload(
    business: business,
    invoice: {
      'id': 'return-1',
      'number': 'SRT-0001',
      'date': '2026-10-06T10:00:00',
      'businessGstin': business['gstin'],
      'businessGstState': business['gstState'],
      'businessAddress': business['address'],
      'businessLocation': business['location'],
      'businessPincode': business['pincode'],
      'amount': 56.0,
      'items': [
        {
          'productId': 'p1',
          'product': 'Rice',
          'quantity': 0.5,
          'unitPrice': 100.0,
          'taxable': 50.0,
          'taxRate': 12.0,
          'hsn': '1006',
          'taxType': 'Inter-state',
          'cgst': 0.0,
          'sgst': 0.0,
          'igst': 6.0,
        },
      ],
    },
    buyer: buyer,
    products: [
      {'id': 'p1', 'unit': 'kg'},
    ],
    documentType: 'CRN',
  );
  check(
    (creditNotePayload['DocDtls'] as Map)['Typ'] == 'CRN' &&
        (creditNotePayload['DocDtls'] as Map)['No'] == 'SRT-0001' &&
        ((creditNotePayload['ItemList'] as List).single as Map)['Unit'] ==
            'KGS',
    'IRP credit note payload or product-unit lookup was not generated.',
  );
  expectFormatError(
    () => buildIrpInvoicePayload(
      business: business,
      invoice: {...invoice, 'legacyImported': true},
      buyer: buyer,
    ),
    'Historical invoice was accepted for IRN generation.',
  );
  expectFormatError(
    () => buildIrpInvoicePayload(
      business: business,
      invoice: invoice,
      buyer: {...buyer, 'pincode': ''},
    ),
    'A buyer without a postal code was accepted.',
  );
  expectFormatError(
    () => buildIrpInvoicePayload(
      business: business,
      invoice: {
        ...invoice,
        'items': [
          {...(invoice['items'] as List).single as Map, 'hsn': ''},
        ],
      },
      buyer: buyer,
    ),
    'An item without HSN was accepted.',
  );
  expectFormatError(
    () => buildIrpInvoicePayload(
      business: business,
      invoice: invoice,
      buyer: buyer,
      existingDocuments: [
        {
          'id': 'prior',
          'number': 'inv-0001',
          'date': '2026-07-01',
          'businessGstin': business['gstin'],
        },
      ],
    ),
    'An invoice number already used in the same financial year was accepted.',
  );
  print(
    'Verified IRP 1.1 B2B invoice and credit-note payloads plus field rejection.',
  );
}
