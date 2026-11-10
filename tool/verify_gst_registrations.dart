import 'package:startup_app/core/gst_registrations.dart';
import 'package:startup_app/core/transactions.dart';

void check(bool condition, String message) {
  if (!condition) throw StateError(message);
}

void main() {
  final registrations = gstRegistrationsForBusiness({
    'gstin': '07ABCDE1234F1Z5',
    'gstState': '07',
    'address': 'Main branch',
    'location': 'New Delhi',
    'pincode': '110001',
    'gstRegistrations': [
      {
        'id': 'branch-1',
        'name': 'South branch',
        'gstin': '29abcde1234f1z5',
        'gstState': '29',
      },
      {'id': 'duplicate', 'gstin': '07ABCDE1234F1Z5'},
      {'id': 'invalid', 'gstin': 'not-a-gstin'},
    ],
  });
  check(registrations.length == 2, 'Duplicate or invalid GSTIN was retained.');
  check(
    registrations.first['primary'] == true,
    'Primary registration missing.',
  );
  check(
    registrations.last['gstin'] == '29ABCDE1234F1Z5',
    'GSTIN was not normalized.',
  );
  check(!isValidGstin('07ABCDE1234F1ZZ5'), 'Malformed GSTIN was accepted.');

  Map<String, dynamic> workspace() => {
    'business': {
      'gstin': '07ABCDE1234F1Z5',
      'gstState': '07',
      'gstRegistrations': [
        {
          'id': 'branch-1',
          'name': 'South branch',
          'gstin': '29ABCDE1234F1Z5',
          'gstState': '29',
          'address': 'South address',
          'location': 'Bengaluru',
          'pincode': '560001',
        },
      ],
    },
    'contacts': [
      {
        'id': 'c1',
        'name': 'Buyer',
        'type': 'Customer',
        'gstin': '29ABCDE1234F1Z5',
        'gstState': '29',
        'balance': 0,
      },
    ],
    'products': [
      {
        'id': 'p1',
        'name': 'Rice',
        'stock': 10,
        'minimum': 1,
        'cost': 50,
        'price': 100,
        'tax': 18,
      },
    ],
    'sales': <dynamic>[],
    'purchases': <dynamic>[],
    'payments': <dynamic>[],
    'returns': <dynamic>[],
    'stockMovements': <dynamic>[],
    'journals': <dynamic>[],
    'audit': <dynamic>[],
  };
  TransactionResult makeSale(String gstin) => createTransaction(
    workspace(),
    TransactionInput(
      kind: 'sale',
      contactId: 'c1',
      productId: 'p1',
      quantity: 1,
      unitPrice: 100,
      paid: 0,
      createdAt: DateTime(2026, 10, 23),
      actor: 'Owner',
      businessGstin: gstin,
    ),
  );
  final interstate = makeSale('07ABCDE1234F1Z5').data['sales'].first;
  final intrastate = makeSale('29ABCDE1234F1Z5').data['sales'].first;
  check(interstate['igst'] == 18, 'Primary GSTIN tax split is incorrect.');
  check(
    intrastate['cgst'] == 9 && intrastate['sgst'] == 9,
    'Branch GSTIN did not select its own state tax split.',
  );
  check(
    intrastate['businessGstin'] == '29ABCDE1234F1Z5' &&
        intrastate['businessAddress'] == 'South address' &&
        intrastate['businessLocation'] == 'Bengaluru' &&
        intrastate['businessPincode'] == '560001',
    'Invoice did not retain the issuing branch details.',
  );
  var unknownBranchRejected = false;
  try {
    makeSale('33ABCDE1234F1Z5');
  } on FormatException {
    unknownBranchRejected = true;
  }
  check(unknownBranchRejected, 'An unregistered branch was accepted.');
  print('GST branch registration verifier passed.');
}
