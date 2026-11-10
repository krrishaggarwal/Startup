import 'package:startup_app/core/ewaybill.dart';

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
    'address': '12 Main Road, Market Area',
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
  };
  final invoice = <String, dynamic>{
    'id': 'sale-1',
    'number': 'INV-0001',
    'date': '2026-10-05T10:00:00',
    'businessGstin': '07ABCDE1234F1Z5',
    'businessGstState': '07',
    'businessAddress': '12 Main Road, Market Area',
    'businessLocation': 'New Delhi',
    'businessPincode': '110001',
    'amount': 112.0,
    'items': [
      {
        'product': 'Rice',
        'quantity': 1.0,
        'unit': 'kg',
        'taxable': 100.0,
        'taxRate': 12.0,
        'hsn': '1006',
        'cgst': 0.0,
        'sgst': 0.0,
        'igst': 12.0,
      },
    ],
  };
  final payload = buildOutwardEWayBillDraft(
    business: business,
    invoice: invoice,
    buyer: buyer,
    transportMode: '1',
    distanceKm: '0',
    vehicleNumber: 'DL1AB1234',
    now: DateTime(2026, 10, 24),
  );
  final item = (payload['itemList'] as List).single as Map;
  check(
    payload['supplyType'] == 'O' &&
        payload['subSupplyType'] == '1' &&
        payload['docNo'] == 'INV-0001' &&
        payload['fromPincode'] == 110001 &&
        payload['toGstin'] == buyer['gstin'] &&
        payload['igstValue'] == 12.0 &&
        payload['transMode'] == '1' &&
        payload['vehicleNo'] == 'DL1AB1234' &&
        item['hsnCode'] == 1006 &&
        item['qtyUnit'] == 'KGS' &&
        item['igstRate'] == 12.0,
    'Outward E-Way Bill JSON fields or totals were incorrect.',
  );

  final intraState = buildOutwardEWayBillDraft(
    business: business,
    invoice: {
      ...invoice,
      'businessGstin': business['gstin'],
      'amount': 112.0,
      'items': [
        {
          ...(invoice['items'] as List).single as Map,
          'taxType': 'Intra-state',
          'cgst': 6.0,
          'sgst': 6.0,
          'igst': 0.0,
        },
      ],
    },
    buyer: {
      ...buyer,
      'gstin': '07ABCDE1234F1Z5',
      'gstState': '07',
      'pincode': '110004',
    },
    transportMode: '1',
    distanceKm: '20',
    vehicleNumber: 'DL1AB1234',
    now: DateTime(2026, 10, 24),
  );
  check(
    intraState['cgstValue'] == 6.0 && intraState['sgstValue'] == 6.0,
    'Intra-state GST split was not preserved.',
  );
  final fractionalRate = buildOutwardEWayBillDraft(
    business: business,
    invoice: {
      ...invoice,
      'amount': 100.26,
      'items': [
        {
          ...(invoice['items'] as List).single as Map,
          'taxRate': 0.25,
          'taxable': 100.0,
          'cgst': 0.13,
          'sgst': 0.13,
          'igst': 0.0,
        },
      ],
    },
    buyer: {
      ...buyer,
      'gstin': '07ABCDE1234F1Z5',
      'gstState': '07',
      'pincode': '110004',
    },
    transportMode: '1',
    distanceKm: '0',
    vehicleNumber: 'DL1AB1234',
    now: DateTime(2026, 10, 24),
  );
  check(
    ((fractionalRate['itemList'] as List).single as Map)['cgstRate'] == 0.125,
    'Three-decimal GST rates were rounded to currency precision.',
  );
  expectFormatError(
    () => buildOutwardEWayBillDraft(
      business: business,
      invoice: {...invoice, 'legacyImported': true},
      buyer: buyer,
      transportMode: '1',
      distanceKm: '0',
      vehicleNumber: 'DL1AB1234',
      now: DateTime(2026, 10, 24),
    ),
    'Imported historic sales were accepted for E-Way Bill preparation.',
  );
  expectFormatError(
    () => buildOutwardEWayBillDraft(
      business: business,
      invoice: {...invoice, 'date': '2026-04-01'},
      buyer: buyer,
      transportMode: '1',
      distanceKm: '0',
      vehicleNumber: 'DL1AB1234',
      now: DateTime(2026, 10, 24),
    ),
    'An invoice older than the GSTN 180-day limit was accepted.',
  );
  expectFormatError(
    () => buildOutwardEWayBillDraft(
      business: business,
      invoice: invoice,
      buyer: buyer,
      transportMode: '2',
      distanceKm: '20',
      transportDocumentNumber: 'RR/123',
      transportDocumentDate: DateTime(2026, 10, 4),
      now: DateTime(2026, 10, 24),
    ),
    'A transport document dated before the invoice was accepted.',
  );
  print('Verified outward E-Way Bill v1.03 draft payloads and validation.');
}
