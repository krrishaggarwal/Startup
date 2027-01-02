import 'dart:io';

import 'package:encrypt/encrypt.dart' as enc;
import 'package:flutter_test/flutter_test.dart';
import 'package:startup_app/core/business_store.dart';
import 'package:startup_app/core/collections.dart';

import 'transaction_reliability_test.dart' show openingBooks;

Map<String, dynamic> collectionBooks() {
  final data = openingBooks();
  data['contacts'] = [
    {'id': 'c1', 'name': 'Customer A', 'type': 'Customer', 'balance': 109.0},
  ];
  data['sales'] = [
    {
      'id': 's1',
      'number': 'SAL-1',
      'contactId': 'c1',
      'contact': 'Customer A',
      'date': '2026-05-01',
      'dueDate': '2026-05-01',
      'amount': 118.0,
      'paid': 50.0,
      'returnedAmount': 18.0,
    },
    {
      'id': 's2',
      'number': 'SAL-2',
      'contactId': 'c1',
      'contact': 'Customer A',
      'date': '2026-05-01',
      'dueDate': '2026-05-20',
      'amount': 59.0,
      'paid': 0.0,
      'returnedAmount': 0.0,
    },
  ];
  data['payments'] = [
    {
      'id': 'p1',
      'contactId': 'c1',
      'type': 'Received',
      'date': '2026-05-05',
      'amount': 30.0,
      'unallocated': 0.0,
      'allocations': [
        {'documentId': 's1', 'amount': 30.0},
      ],
    },
    {
      'id': 'advance',
      'contactId': 'c1',
      'type': 'Received',
      'date': '2026-05-03',
      'amount': 30.0,
      'unallocated': 10.0,
      'allocations': [
        {'documentId': 's1', 'amount': 20.0, 'allocationBatchId': 'apply-1'},
      ],
    },
  ];
  data['returns'] = [
    {
      'id': 'r1',
      'kind': 'sale',
      'originalId': 's1',
      'date': '2026-05-10',
      'amount': 18.0,
    },
  ];
  data['journals'] = [
    {'id': 'apply-1', 'sourceType': 'paymentAllocation', 'date': '2026-05-15'},
  ];
  return data;
}

void main() {
  test(
    'as-of ageing uses settlement and return dates, not advance receipt date',
    () {
      final data = collectionBooks();
      final beforeReturn = customerCollectionReport(
        data,
        asOf: DateTime(2026, 5, 7),
      );
      expect(beforeReturn.totalOutstanding, 147.0); // 118 - 30 + 59
      expect(
        beforeReturn.rows.firstWhere((r) => r.invoiceId == 's1').outstanding,
        88.0,
      );
      final beforeAdvanceApplication = customerCollectionReport(
        data,
        asOf: DateTime(2026, 5, 12),
      );
      expect(
        beforeAdvanceApplication.totalOutstanding,
        129.0,
      ); // 118 - 30 - 18 + 59
      final after = customerCollectionReport(data, asOf: DateTime(2026, 5, 31));
      expect(after.totalOutstanding, 109.0); // 118 - 50 - 18 + 59
      expect(after.ageing['1-30'], 109.0);
      expect(after.ageing['31-60'], 0.0);
      expect(after.unallocatedAdvances['c1'], 10.0);
      expect(after.customerTotals['c1'], 109.0);
      expect(after.rows.firstWhere((r) => r.invoiceId == 's1').daysOverdue, 30);
      final boundary = customerCollectionReport(
        data,
        asOf: DateTime(2026, 6, 1),
      );
      expect(boundary.ageing['31-60'], 50.0);
      expect(boundary.ageing['1-30'], 59.0);
      expect(data['sales'][0]['paid'], 50.0); // report is read-only
    },
  );

  test('missing dated settlement history is flagged, not guessed', () {
    final data = collectionBooks();
    (data['payments'] as List).clear();
    final historic = customerCollectionReport(
      data,
      asOf: DateTime(2026, 5, 12),
    );
    expect(
      historic.rows.firstWhere((r) => r.invoiceId == 's1').outstanding,
      isNull,
    );
    expect(historic.historyComplete, isFalse);
    expect(historic.warnings, isNotEmpty);
  });

  test('unapplied posted return credit stays separate from invoice dues', () {
    final data = collectionBooks();
    (data['sales'] as List).add({
      'id': 's3',
      'number': 'SAL-3',
      'contactId': 'c1',
      'date': '2026-05-01',
      'dueDate': '2026-05-01',
      'amount': 10.0,
      'paid': 10.0,
      'returnedAmount': 10.0,
    });
    (data['payments'] as List).add({
      'id': 'p3',
      'contactId': 'c1',
      'type': 'Received',
      'date': '2026-05-02',
      'amount': 10.0,
      'unallocated': 0.0,
      'allocations': [
        {'documentId': 's3', 'amount': 10.0},
      ],
    });
    (data['returns'] as List).add({
      'id': 'r3',
      'kind': 'sale',
      'contactId': 'c1',
      'originalId': 's3',
      'date': '2026-05-10',
      'amount': 10.0,
    });
    data['journals'] = <dynamic>[...(data['journals'] as List)];
    (data['journals'] as List).add({
      'id': 'J-r3',
      'sourceType': 'saleReturn',
      'sourceId': 'r3',
      'date': '2026-05-10',
      'entries': [
        {'account': 'Customer advances', 'debit': 0, 'credit': 10.0},
      ],
    });
    final report = customerCollectionReport(data, asOf: DateTime(2026, 5, 31));
    expect(report.totalOutstanding, 109.0);
    expect(report.unallocatedAdvances['c1'], 20.0);
    expect(report.rows.where((r) => r.invoiceId == 's3'), isEmpty);
  });

  test(
    'payment promises are audited, deduplicated and survive encrypted reopen',
    () async {
      final data = collectionBooks();
      final promised = recordPaymentPromise(
        data,
        id: 'promise-1',
        invoiceId: 's1',
        amount: 40,
        dueDate: '2026-05-25',
        note: 'Customer confirmed',
        actor: 'Owner',
        at: DateTime(2026, 5, 16),
      );
      expect(
        (promised['journals'] as List).length,
        (data['journals'] as List).length,
      );
      expect((promised['collectionPromises'] as List).single['amount'], 40.0);
      expect(
        () => recordPaymentPromise(
          promised,
          id: 'promise-1',
          invoiceId: 's1',
          amount: 40,
          dueDate: '2026-05-25',
          note: '',
          actor: 'Owner',
          at: DateTime(2026, 5, 16),
        ),
        throwsFormatException,
      );
      final forecast = customerCollectionReport(
        promised,
        asOf: DateTime(2026, 5, 20),
      );
      expect(forecast.upcomingPromises.single.amountRemaining, 40.0);
      final missed = customerCollectionReport(
        promised,
        asOf: DateTime(2026, 5, 26),
      );
      expect(missed.missedPromises.single.amountRemaining, 40.0);
      final root = await Directory.systemTemp.createTemp('aangan-collections-');
      addTearDown(() => root.delete(recursive: true));
      final key = enc.Key.fromSecureRandom(32);
      await BusinessStore(root, key).save(promised);
      final reopened = await BusinessStore(root, key).load();
      expect(
        (reopened['collectionPromises'] as List).single['id'],
        'promise-1',
      );
      expect(
        (reopened['audit'] as List).first['action'],
        'Payment promise recorded',
      );
    },
  );
}
