import 'package:startup_app/core/document_history.dart';

void check(bool condition, String message) {
  if (!condition) throw StateError(message);
}

void main() {
  final originalSale = {
    'id': 's1',
    'number': 'INV-1',
    'date': '2026-10-20T10:00:00.000',
    'amount': 200,
  };
  final salesReturn = {
    'id': 'r1',
    'kind': 'sale',
    'originalId': 's1',
    'originalNumber': 'INV-1',
    'number': 'SRT-1',
    'date': '2026-10-23T10:00:00.000',
    'amount': 50,
  };
  final data = <String, dynamic>{
    'sales': [originalSale],
    'purchases': [
      {
        'id': 'p1',
        'number': 'PUR-1',
        'date': '2026-10-21T10:00:00.000',
        'amount': 300,
      },
    ],
    'returns': [
      salesReturn,
      {
        'id': 'r2',
        'kind': 'purchase',
        'originalId': 'p1',
        'number': 'PRT-1',
        'date': '2026-10-24T10:00:00.000',
        'amount': 75,
      },
    ],
  };
  final sales = documentHistory(data, collection: 'sales');
  final purchases = documentHistory(data, collection: 'purchases');
  check(
    sales.length == 2 &&
        sales.first['number'] == 'SRT-1' &&
        sales.first['_historyEntryType'] == 'return',
    'Sales history did not include and sort the credit note.',
  );
  check(
    purchases.length == 2 &&
        purchases.first['number'] == 'PRT-1' &&
        purchases.first['_historyEntryType'] == 'return',
    'Purchase history did not include and sort the debit note.',
  );
  check(
    originalSale['_historyEntryType'] == null &&
        salesReturn['_historyEntryType'] == null,
    'Building history mutated the saved source records.',
  );
  var rejectedUnsupportedCollection = false;
  try {
    documentHistory(data, collection: 'payments');
  } on FormatException {
    rejectedUnsupportedCollection = true;
  }
  check(rejectedUnsupportedCollection, 'Unsupported collection was accepted.');
  print('Searchable sales and purchase return history verified.');
}
