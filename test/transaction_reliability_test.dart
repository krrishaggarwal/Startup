import 'dart:convert';
import 'dart:io';

import 'package:encrypt/encrypt.dart' as enc;
import 'package:flutter_test/flutter_test.dart';
import 'package:startup_app/core/business_store.dart';
import 'package:startup_app/core/financial_reports.dart';
import 'package:startup_app/core/transactions.dart';

Map<String, dynamic> openingBooks() => {
  for (final field in [
    'sales',
    'purchases',
    'payments',
    'stockMovements',
    'audit',
    'expenses',
    'returns',
  ])
    field: <dynamic>[],
  'business': {'name': 'Fixture', 'gstState': '27'},
  'contacts': [
    for (final type in ['Customer', 'Supplier'])
      {'id': type, 'type': type, 'name': type, 'balance': 0, 'gstState': '27'},
  ],
  'products': [
    for (final id in ['Tea', 'Coffee'])
      {
        'id': id,
        'name': id,
        'stock': id == 'Tea' ? 10 : 0,
        'cost': 40,
        'tax': 18,
        'gstTreatment': 'Taxable',
        'unit': 'kg',
      },
  ],
  'journals': [
    {
      'id': 'opening',
      'reference': 'Opening',
      'date': '2026-04-01T00:00:00',
      'entries': [
        {'account': 'Inventory', 'debit': 400, 'credit': 0},
        {'account': 'Cash', 'debit': 1000, 'credit': 0},
        {'account': 'Capital', 'debit': 0, 'credit': 1400},
      ],
    },
  ],
};

TransactionInput document({
  required bool sale,
  required bool cash,
  double coffee = 2,
}) => TransactionInput(
  kind: sale ? 'sale' : 'purchase',
  contactId: sale ? 'Customer' : 'Supplier',
  productId: 'Tea',
  quantity: sale ? 4 : 10,
  unitPrice: sale ? 110 : 62,
  lines: [
    TransactionLineInput(
      productId: 'Tea',
      quantity: sale ? 4 : 10,
      unitPrice: sale ? 110 : 62,
      discount: sale ? 40 : 20,
    ),
    TransactionLineInput(
      productId: 'Coffee',
      quantity: sale ? coffee : 5,
      unitPrice: sale ? 100 : 40,
    ),
  ],
  paid: cash ? (sale ? 708 : 944) : 0,
  paymentMode: cash ? 'Cash' : 'Credit',
  createdAt: sale ? DateTime(2026, 5, 1) : DateTime(2026, 4, 30),
  actor: 'Owner',
);

void checkBooks(Map data, {required bool sold, required bool cash}) {
  expect(
    accountingIntegrityReport(data, through: DateTime(2026, 5, 31))['warnings'],
    isEmpty,
  );
  final balances = accountBalancesAsOf(data);
  expect(balances['Inventory'], sold ? 920 : 1200);
  expect(balances['Accounts payable'] ?? 0, cash ? 0 : -944);
  expect(balances['Accounts receivable'] ?? 0, sold && !cash ? 708 : 0);
  expect(balances['Cash'], cash ? (sold ? 764 : 56) : 1000);
  expect(
    {for (final c in data['contacts']) c['id']: c['balance']},
    {'Customer': sold && !cash ? 708 : 0, 'Supplier': cash ? 0 : -944},
  );
  expect(
    {
      for (final p in data['products']) p['id']: [p['stock'], p['averageCost']],
    },
    {
      'Tea': [sold ? 16 : 20, 50],
      'Coffee': [sold ? 3 : 5, 40],
    },
  );
  expect(data['payments'], hasLength(cash ? (sold ? 2 : 1) : 0));
  expect(data['sales'], hasLength(sold ? 1 : 0));
  expect(data['journals'], hasLength(sold ? 3 : 2));
  expect(data['audit'], hasLength(sold ? 2 : 1));
  expect(data['stockMovements'], hasLength(sold ? 4 : 2));
  for (final sale in [false, if (sold) true]) {
    final doc = (data[sale ? 'sales' : 'purchases'] as List).single;
    final number = sale ? 'INV-0001' : 'PUR-0001';
    final amount = sale ? 708 : 944;
    expect(doc['number'], number);
    expect(doc['contactId'], sale ? 'Customer' : 'Supplier');
    expect(doc['items'], hasLength(2));
    if (cash) {
      final payment = (data['payments'] as List).singleWhere(
        (p) => p['sourceDocumentId'] == doc['id'],
      );
      expect(
        [payment['type'], payment['amount'], payment['paymentMode']],
        [sale ? 'Received' : 'Paid', amount, 'Cash'],
      );
    }
    expect([
      doc['subtotal'],
      doc['discount'],
      doc['cgst'],
      doc['sgst'],
      doc['igst'],
      doc['tax'],
      doc['amount'],
    ], sale ? [600, 40, 54, 54, 0, 108, 708] : [800, 20, 72, 72, 0, 144, 944]);
    expect([
      doc['paid'],
      doc['status'],
      doc['paymentMode'],
    ], cash ? [amount, 'Paid', 'Cash'] : [0, 'Due', 'Credit']);
    final journal = (data['journals'] as List).singleWhere(
      (j) => j['reference'] == number,
    );
    expect(journal['sourceId'], doc['id']);
    final entries = journal['entries'] as List;
    final expected = sale
        ? {
            (cash ? 'Cash' : 'Accounts receivable'): [708, 0],
            'Sales': [0, 600],
            'GST output CGST': [0, 54],
            'GST output SGST': [0, 54],
            'Cost of goods sold': [280, 0],
            'Inventory': [0, 280],
          }
        : {
            'Inventory': [800, 0],
            'GST input CGST': [72, 0],
            'GST input SGST': [72, 0],
            (cash ? 'Cash' : 'Accounts payable'): [0, 944],
          };
    expect(entries, hasLength(expected.length));
    expect({
      for (final e in entries) e['account']: [e['debit'], e['credit']],
    }, expected);
    for (final side in ['debit', 'credit']) {
      expect(
        entries.fold<num>(0, (sum, e) => sum + (e[side] as num)),
        sale ? 988 : 944,
      );
    }
    expect(
      {
        for (final m in data['stockMovements'])
          if (m['reference'] == number)
            m['productId']: [m['before'], m['quantity'], m['after']],
      },
      sale
          ? {
              'Tea': [20, 4, 16],
              'Coffee': [5, 2, 3],
            }
          : {
              'Tea': [10, 10, 20],
              'Coffee': [0, 5, 5],
            },
    );
    final audit = (data['audit'] as List).singleWhere(
      (a) => a['action'] == (sale ? 'Sale created' : 'Purchase recorded'),
    );
    expect(audit['user'], 'Owner');
    expect(audit['at'], doc['date']);
    expect(
      audit['detail'],
      '$number · ${sale ? "Customer" : "Supplier"} · ₹$amount.00',
    );
    expect(audit['changes'], isNotEmpty);
  }
}

void main() {
  for (final cash in [false, true]) {
    test(
      '${cash ? "Cash" : "Credit"} purchase and sale reconcile across encrypted monthly saves',
      () async {
        final dir = await Directory.systemTemp.createTemp('aangan-books-');
        addTearDown(() => dir.delete(recursive: true));
        final key = enc.Key.fromSecureRandom(32);
        var data = openingBooks();
        for (final sale in [false, true]) {
          final posted = createTransaction(
            data,
            document(sale: sale, cash: cash),
          ).data;
          checkBooks(posted, sold: sale, cash: cash);
          await BusinessStore(dir, key).save(posted);
          data = await BusinessStore(dir, key).load();
          checkBooks(data, sold: sale, cash: cash);
          for (final field in [
            'purchases',
            'sales',
            'journals',
            'audit',
            'stockMovements',
            'payments',
          ]) {
            expect(data[field], posted[field], reason: field);
          }
        }
      },
    );
  }
  test('insufficient stock on the second line leaves all books untouched', () {
    final data = createTransaction(
      openingBooks(),
      document(sale: false, cash: false),
    ).data;
    final before = jsonEncode(data);
    expect(
      () =>
          createTransaction(data, document(sale: true, cash: false, coffee: 6)),
      throwsFormatException,
    );
    expect(jsonEncode(data), before);
    checkBooks(data, sold: false, cash: false);
  });
}
