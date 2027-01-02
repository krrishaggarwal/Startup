import 'dart:io';

import 'package:encrypt/encrypt.dart' as enc;
import 'package:flutter_test/flutter_test.dart';
import 'package:startup_app/core/business_store.dart';
import 'package:startup_app/core/collections.dart';
import 'package:startup_app/core/financial_reports.dart';
import 'package:startup_app/core/transactions.dart';

import 'transaction_reliability_test.dart' show openingBooks;

Map<String, dynamic> collectionBooks() {
  final data = openingBooks();
  data['contacts'] = [
    {'id': 'c1', 'name': 'Customer A', 'type': 'Customer', 'balance': 99.0},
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
  test('posted credit sale and partial receipt reconcile with collections', () {
    final data = createTransaction(
      openingBooks(),
      TransactionInput(
        kind: 'sale',
        contactId: 'Customer',
        productId: 'Tea',
        quantity: 1,
        unitPrice: 100,
        paid: 0,
        createdAt: DateTime(2026, 5, 1),
        actor: 'Owner',
      ),
    ).data;
    final invoice = (data['sales'] as List).single as Map;
    final allocation = allocateForeignPaymentToInvoices(
      invoices: (data['sales'] as List).cast<Map>(),
      contactId: 'Customer',
      direction: 'Received',
      amount: 50,
      exchangeRate: 1,
      currency: 'INR',
      baseCurrency: 'INR',
      data: data,
      asOf: DateTime(2026, 5, 10),
      selectedInvoiceIds: {'${invoice['id']}'},
      restrictToSelection: true,
    );
    (data['contacts'] as List).firstWhere(
      (c) => c['id'] == 'Customer',
    )['balance'] = 68.0;
    (data['payments'] as List).add({
      'id': 'receipt',
      'contactId': 'Customer',
      'type': 'Received',
      'date': '2026-05-10',
      'amount': 50.0,
      'allocations': allocation.allocations,
      'unallocated': 0.0,
    });
    (data['journals'] as List).add({
      'id': 'receipt-journal',
      'reference': 'Receipt',
      'date': '2026-05-10',
      'sourceType': 'payment',
      'sourceId': 'receipt',
      'entries': foreignPaymentJournalEntries(
        direction: 'Received',
        amount: 50,
        allocated: 50,
        unallocated: 0,
        realizedFxGain: 0,
        paymentMode: 'Bank',
      ),
    });
    final report = customerCollectionReport(data, asOf: DateTime(2026, 5, 15));
    expect(report.totalOutstanding, 68.0);
    expect(report.ageing['notDue'], 68.0);
    expect(report.rows.single.outstanding, 68.0);
    expect((data['products'] as List).first['stock'], 9.0);
    final accounts = accountBalancesAsOf(data);
    expect(accounts['Accounts receivable'], 68.0);
    expect(accounts['Bank'], 50.0);
    expect(accounts['Inventory'], 360.0);
  });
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
      expect(
        after.rows.firstWhere((r) => r.invoiceId == 's1').priority,
        'Medium',
      );
      final boundary = customerCollectionReport(
        data,
        asOf: DateTime(2026, 6, 1),
      );
      expect(boundary.ageing['31-60'], 50.0);
      expect(
        boundary.rows.firstWhere((r) => r.invoiceId == 's1').priority,
        'High',
      );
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

  test('historical FX revaluation remains flagged after later reversal', () {
    final data = collectionBooks();
    (data['sales'] as List).first['fxAdjustmentHistory'] = [
      {'date': '2026-05-08', 'amount': 5.0},
      {'date': '2026-05-18', 'amount': -5.0},
    ];
    final report = customerCollectionReport(data, asOf: DateTime(2026, 5, 12));
    expect(
      report.rows.firstWhere((r) => r.invoiceId == 's1').outstanding,
      isNull,
    );
    expect(report.historyComplete, isFalse);
  });

  test('historical foreign advance is excluded when base carrying value is unknown', () {
    final data = collectionBooks();
    (data['payments'] as List).last['currency'] = 'USD';
    final report = customerCollectionReport(data, asOf: DateTime(2026, 5, 7));
    expect(report.unallocatedAdvances['c1'], isNull);
    expect(report.warnings.join(' '), contains('foreign advance'));
  });

  test('opening contact balance without bill detail is disclosed', () {
    final data = collectionBooks();
    data['sales'] = <dynamic>[];
    data['payments'] = <dynamic>[];
    (data['contacts'] as List).single['balance'] = 50.0;
    final report = customerCollectionReport(data, asOf: DateTime.now());
    expect(report.totalOutstanding, 0.0);
    expect(report.historyComplete, isFalse);
    expect(report.warnings.single, contains('not fully represented'));
  });

  test('unapplied posted return credit stays separate from invoice dues', () {
    final data = collectionBooks();
    (data['contacts'] as List).single['balance'] = 89.0;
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

  test('late settlement keeps the missed promise in history', () {
    final data = collectionBooks();
    final promised = recordPaymentPromise(
      data,
      id: 'late',
      invoiceId: 's1',
      amount: 40,
      dueDate: '2026-05-25',
      note: '',
      actor: 'Owner',
      at: DateTime(2026, 5, 16),
    );
    (promised['sales'] as List).first['paid'] = 100.0;
    (promised['payments'] as List).add({
      'id': 'p-late',
      'contactId': 'c1',
      'type': 'Received',
      'date': '2026-05-30',
      'amount': 50.0,
      'unallocated': 0.0,
      'allocations': [
        {'documentId': 's1', 'amount': 50.0},
      ],
    });
    final report = customerCollectionReport(
      promised,
      asOf: DateTime(2026, 6, 1),
    );
    expect(report.rows.where((r) => r.invoiceId == 's1'), isEmpty);
    expect(report.missedPromises.single.unmetAtDue, 40.0);
    expect(report.missedPromises.single.amountRemaining, 0.0);
  });
}
