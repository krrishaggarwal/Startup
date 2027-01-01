import 'package:flutter_test/flutter_test.dart';
import 'package:startup_app/core/interest_calculations.dart';

void main() {
  for (final customer in [true, false]) {
    test('non-cash credit preserves dated interest, customer=$customer', () {
      final direction = customer ? 'Received' : 'Paid';
      final documents = customer ? 'sales' : 'purchases';
      final earlier = {
        'contactId': 'c',
        'type': direction,
        'date': '2026-01-06',
        'allocations': [
          {'documentId': 'invoice', 'amount': 400},
        ],
      };
      final data = <String, dynamic>{
        'contacts': [
          {
            'id': 'c',
            'name': 'Party',
            'type': customer ? 'Customer' : 'Supplier',
            'interestSettings': {
              'enabled': true,
              'annualRate': 36,
              'graceDays': 0,
              'dayBasis': 360,
            },
          },
        ],
        documents: [
          {
            'id': 'invoice',
            'number': 'DOC-1',
            'contactId': 'c',
            'date': '2025-12-01',
            'dueDate': '2026-01-01',
            'amount': 1000,
            'paid': 1000,
          },
        ],
        'payments': [
          earlier,
          {
            'contactId': 'c',
            'type': direction,
            'date': '2026-01-11',
            'allocations': [
              {'documentId': 'invoice', 'amount': 600},
            ],
          },
        ],
      };
      final cashHistory = interestCalculationRows(
        data,
        asOf: DateTime(2026, 1, 10),
      );
      (data['payments'] as List).removeAt(0);
      data['journals'] = [
        {
          'id': 'credit-use',
          'sourceType': 'returnCreditApplication',
          'sourceId': 'return',
          'invoiceId': 'invoice',
          'contactId': 'c',
          'settlementDirection': direction,
          'date': '2026-01-06',
          'allocations': earlier['allocations'],
        },
      ];
      final creditHistory = interestCalculationRows(
        data,
        asOf: DateTime(2026, 1, 10),
      );
      expect(creditHistory, cashHistory);
      expect(creditHistory.single['principal'], 600);
      expect(creditHistory.single['interest'], 7);
      expect(data['payments'], hasLength(1));
      final journal = (data['journals'] as List).single as Map;
      journal.remove('allocations');
      journal.remove('contactId');
      journal.remove('settlementDirection');
      journal['entries'] = [
        {
          'account': customer ? 'Accounts receivable' : 'Accounts payable',
          'debit': customer ? 0 : 400,
          'credit': customer ? 400 : 0,
        },
      ];
      expect(
        interestCalculationRows(data, asOf: DateTime(2026, 1, 10)),
        cashHistory,
      );
      expect(journal.containsKey('allocations'), isFalse);
    });
  }
}
