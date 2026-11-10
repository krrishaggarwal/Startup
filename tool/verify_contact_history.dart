import 'package:startup_app/core/contact_history.dart';

void check(bool condition, String message) {
  if (!condition) throw StateError(message);
}

void main() {
  final customer = {'id': 'c1', 'name': 'Same Name'};
  final data = <String, dynamic>{
    'sales': [
      {
        'id': 'sale-c2',
        'contactId': 'c2',
        'contact': 'Same Name',
        'number': 'INV-2',
        'date': '2026-10-24T12:00:00.000',
        'amount': 900,
      },
      {
        'id': 'legacy-sale',
        'contact': 'Same Name',
        'number': 'INV-1',
        'date': '2026-10-20T12:00:00.000',
        'amount': 300,
      },
    ],
    'purchases': <dynamic>[
      {
        'contactId': 'c1',
        'number': 'PUR-1',
        'date': '2026-10-22T12:00:00.000',
        'amount': 500,
      },
    ],
    'payments': <dynamic>[
      {
        'contactId': 'c1',
        'type': 'Received',
        'note': 'Bank transfer',
        'date': '2026-10-21T12:00:00.000',
        'amount': 100,
      },
    ],
    'returns': [
      {
        'contactId': 'c1',
        'kind': 'sale',
        'number': 'SRT-1',
        'date': '2026-10-23T12:00:00.000',
        'amount': 60,
      },
      {
        'contactId': 'c1',
        'kind': 'purchase',
        'number': 'PRT-1',
        'date': '2026-10-19T12:00:00.000',
        'amount': 40,
      },
    ],
    'legacyVoucherHistory': [
      {
        'historyKind': 'Credit notes',
        'sourceVoucherNumber': 'CN-TALLY-1',
        'contactId': 'c1',
        'date': '2026-10-25T12:00:00.000',
        'amount': 60,
      },
      {
        'historyKind': 'Receipts',
        'sourceVoucherNumber': 'R-ODBC-1',
        'contact': 'Same Name',
        'date': '2026-10-18T12:00:00.000',
        'amount': 70,
      },
      {
        'historyKind': 'Sales',
        'sourceVoucherNumber': 'WRONG-CONTACT',
        'contactId': 'c2',
        'contact': 'Same Name',
        'date': '2026-10-26T12:00:00.000',
        'amount': 999,
      },
    ],
  };

  final history = contactTransactionHistory(customer, data);
  check(
    history.length == 7,
    'The contact history omitted a record or included a same-name contact.',
  );
  check(
    history.first['type'] == 'Sales credit note (Tally history)' &&
        history.first['reference'] == 'CN-TALLY-1' &&
        history.first['amount'] == 60,
    'An imported Tally credit note was not included as the newest activity.',
  );
  check(
    history.any(
      (record) =>
          record['type'] == 'Purchase return' && record['reference'] == 'PRT-1',
    ),
    'The purchase return was not included in the supplier transaction history.',
  );
  check(
    history.any((record) => record['reference'] == 'INV-1') &&
        history.every(
          (record) =>
              record['reference'] != 'INV-2' &&
              record['reference'] != 'WRONG-CONTACT',
        ),
    'Legacy name matching or ID-first matching is incorrect.',
  );
  check(
    history.any(
          (record) =>
              record['type'] == 'Received payment (Tally history)' &&
              record['reference'] == 'R-ODBC-1',
        ) &&
        history.any(
          (record) =>
              record['type'] == 'Sales return' &&
              record['reference'] == 'SRT-1',
        ),
    'Archived voucher history or a normal sales return was omitted.',
  );
  print('Contact profiles include sorted transactions and both return types.');
}
