import 'package:startup_app/core/financial_reports.dart';
import 'package:startup_app/core/transaction_posting_integrity.dart';
import 'package:startup_app/core/transactions.dart';

void check(bool condition, String message) {
  if (!condition) throw StateError(message);
}

Map<String, dynamic> sourceData() => {
  'business': {'gstin': '27ABCDE1234F1Z5', 'gstState': '27'},
  'contacts': [
    {
      'id': 'customer-1',
      'name': 'Buyer',
      'type': 'Customer',
      'gstin': '27BCDEF1234G1Z4',
      'gstState': '27',
      'balance': 0.0,
    },
    {
      'id': 'supplier-1',
      'name': 'Supplier',
      'type': 'Supplier',
      'gstin': '27CDEFG1234H1Z3',
      'gstState': '27',
      'balance': 0.0,
    },
  ],
  'products': [
    {
      'id': 'product-1',
      'name': 'Tea',
      'stock': 10.0,
      'cost': 5.0,
      'price': 10.0,
      'tax': 18.0,
      'gstTreatment': 'Taxable',
      'unit': 'kg',
    },
  ],
  'sales': <dynamic>[],
  'purchases': <dynamic>[],
  'payments': <dynamic>[],
  'expenses': <dynamic>[],
  'returns': <dynamic>[],
  'stockMovements': <dynamic>[],
  'journals': <dynamic>[],
  'audit': <dynamic>[],
};

Map<String, dynamic> copyForJournalEdit(Map<String, dynamic> data) => {
  ...data,
  'journals': (data['journals'] as List)
      .map(
        (journal) => <String, dynamic>{
          ...(journal as Map).cast<String, dynamic>(),
          'entries': (journal['entries'] as List)
              .map((entry) => Map<String, dynamic>.from(entry as Map))
              .toList(),
        },
      )
      .toList(),
};

void main() {
  var data = sourceData();
  final sale = createTransaction(
    data,
    TransactionInput(
      kind: 'sale',
      contactId: 'customer-1',
      productId: 'product-1',
      quantity: 2,
      unitPrice: 10,
      paid: 23.6,
      paymentMode: 'Cash',
      createdAt: DateTime(2026, 10, 1, 10),
      actor: 'Owner',
    ),
  );
  data = sale.data;
  final purchase = createTransaction(
    data,
    TransactionInput(
      kind: 'purchase',
      contactId: 'supplier-1',
      productId: 'product-1',
      quantity: 3,
      unitPrice: 4,
      paid: 0,
      createdAt: DateTime(2026, 10, 2, 10),
      actor: 'Owner',
    ),
  );
  data = purchase.data;
  final returned = createReturn(
    source: data,
    kind: 'sale',
    originalId: (data['sales'] as List).first['id'] as String,
    returnedQuantities: const {'product-1': 1},
    createdAt: DateTime(2026, 10, 3, 10),
    actor: 'Owner',
  );
  data = returned.data;
  final expense = createExpense(
    data,
    ExpenseInput(
      category: 'Rent',
      amount: 7,
      paymentMode: 'Cash',
      createdAt: DateTime(2026, 10, 4, 10),
      actor: 'Owner',
    ),
  );
  data = expense.data;

  final result = transactionPostingIntegrityReport(
    data,
    through: DateTime(2026, 10, 31),
  );
  check(
    result['checked'] == 4 && (result['warnings'] as List).isEmpty,
    'Valid sale, purchase, return, and expense postings should reconcile.',
  );
  final fullIntegrity = accountingIntegrityReport(
    data,
    through: DateTime(2026, 10, 31),
  );
  check(
    (fullIntegrity['warnings'] as List).isEmpty,
    'The accounting integrity report should include clean posting checks.',
  );

  final corrupted = copyForJournalEdit(data);
  final corruptJournal = (corrupted['journals'] as List).cast<Map>().firstWhere(
    (journal) => journal['sourceId'] == (data['sales'] as List).first['id'],
  );
  final salesLine = (corruptJournal['entries'] as List).cast<Map>().firstWhere(
    (entry) => entry['account'] == 'Sales',
  );
  final cashLine = (corruptJournal['entries'] as List).cast<Map>().firstWhere(
    (entry) => entry['account'] == 'Cash',
  );
  salesLine['credit'] = (salesLine['credit'] as num) + 1;
  cashLine['debit'] = (cashLine['debit'] as num) + 1;
  final corruptedResult = accountingIntegrityReport(
    corrupted,
    through: DateTime(2026, 10, 31),
  );
  check(
    (corruptedResult['trialBalance'] as Map)['difference'] == 0 &&
        (corruptedResult['warnings'] as List).any(
          (warning) => '${warning['reason']}'.contains('Sales credit'),
        ),
    'Balanced but misclassified postings must still be caught.',
  );

  final misclassifiedTax = copyForJournalEdit(data);
  final taxJournal = (misclassifiedTax['journals'] as List)
      .cast<Map>()
      .firstWhere(
        (journal) => journal['sourceId'] == (data['sales'] as List).first['id'],
      );
  final taxEntries = taxJournal['entries'] as List;
  final cgstLine = taxEntries.cast<Map>().firstWhere(
    (entry) => entry['account'] == 'GST output CGST',
  );
  cgstLine['credit'] = 0.0;
  taxEntries.add({'account': 'GST output IGST', 'debit': 0.0, 'credit': 1.8});
  final taxResult = accountingIntegrityReport(
    misclassifiedTax,
    through: DateTime(2026, 10, 31),
  );
  check(
    (taxResult['trialBalance'] as Map)['difference'] == 0 &&
        (taxResult['warnings'] as List).any(
          (warning) =>
              '${warning['reason']}'.contains('GST output CGST credit'),
        ),
    'A balanced but incorrect GST-head split must be caught.',
  );

  final missingJournalData = Map<String, dynamic>.from(data)
    ..['journals'] = (data['journals'] as List)
        .where((journal) => journal['sourceId'] != expense.id)
        .toList();
  final missingJournal = transactionPostingIntegrityReport(
    missingJournalData,
    through: DateTime(2026, 10, 31),
  );
  check(
    (missingJournal['warnings'] as List).any(
      (warning) => warning['reference'] == expense.id,
    ),
    'A transaction with a missing journal must be reported: ${missingJournal['warnings']}',
  );

  final directPayment = <String, dynamic>{
    'payments': [
      {
        'id': 'payment-1',
        'type': 'Received',
        'amount': 100.0,
        'unallocated': 40.0,
        'allocations': [
          {'documentId': 'invoice-1', 'amount': 60.0},
        ],
        'paymentMode': 'UPI',
        'date': '2026-10-05T10:00:00',
      },
    ],
    'journals': [
      {
        'id': 'payment-journal',
        'reference': 'Receipt 1',
        'sourceType': 'payment',
        'sourceId': 'payment-1',
        'date': '2026-10-05T10:00:00',
        'entries': [
          {'account': 'Bank', 'debit': 100.0, 'credit': 0.0},
          {'account': 'Accounts receivable', 'debit': 0.0, 'credit': 60.0},
          {'account': 'Customer advances', 'debit': 0.0, 'credit': 40.0},
        ],
      },
    ],
  };
  final paymentResult = transactionPostingIntegrityReport(
    directPayment,
    through: DateTime(2026, 10, 31),
  );
  check(
    (paymentResult['warnings'] as List).isEmpty,
    'A linked partial payment and customer advance should reconcile.',
  );

  final unlinkedPayment = transactionPostingIntegrityReport({
    'payments': [
      {
        'id': 'old-payment',
        'type': 'Received',
        'amount': 100.0,
        'allocations': <dynamic>[],
        'paymentMode': 'Cash',
        'date': '2026-10-06T10:00:00',
        'note': 'Old receipt',
      },
    ],
    'journals': <dynamic>[],
  }, through: DateTime(2026, 10, 31));
  check(
    unlinkedPayment['unverifiedPayments'] == 1 &&
        (unlinkedPayment['warnings'] as List).isNotEmpty,
    'An older payment without an explicit journal link must require review.',
  );

  print('Transaction-to-journal reconciliation verifier passed.');
}
