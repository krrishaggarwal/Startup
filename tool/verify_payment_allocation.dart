import 'package:startup_app/core/transactions.dart';
import 'package:startup_app/core/accounting.dart';
import 'package:startup_app/core/financial_reports.dart';

void check(bool condition, String message) {
  if (!condition) throw StateError(message);
}

void main() {
  final invoices = <Map>[
    {
      'id': 'sale-1',
      'number': 'S-001',
      'contactId': 'customer-1',
      'date': '2026-01-01',
      'amount': 100.0,
      'paid': 0.0,
      'returnedAmount': 0.0,
    },
    {
      'id': 'sale-2',
      'number': 'S-002',
      'contactId': 'customer-1',
      'date': '2026-02-01',
      'amount': 80.0,
      'paid': 20.0,
      'returnedAmount': 0.0,
    },
    {
      'id': 'sale-3',
      'number': 'S-003',
      'contactId': 'customer-1',
      'date': '2026-03-01',
      'amount': 70.0,
      'paid': 0.0,
      'returnedAmount': 0.0,
    },
    {
      'id': 'sale-legacy',
      'number': 'OLD-001',
      'contactId': 'customer-1',
      'date': '2025-12-01',
      'amount': 900.0,
      'paid': 0.0,
      'legacyImported': true,
    },
    {
      'id': 'sale-other',
      'number': 'S-OTHER',
      'contactId': 'customer-2',
      'date': '2025-12-01',
      'amount': 50.0,
      'paid': 0.0,
    },
  ];

  final automatic = allocatePaymentToInvoices(
    invoices: invoices,
    contactId: 'customer-1',
    direction: 'Received',
    amount: 150,
  );
  check(
    automatic.allocations.length == 2 &&
        automatic.allocations[0]['documentId'] == 'sale-1' &&
        automatic.allocations[0]['amount'] == 100 &&
        automatic.allocations[1]['documentId'] == 'sale-2' &&
        automatic.allocations[1]['amount'] == 50 &&
        automatic.unallocated == 0 &&
        invoices[0]['status'] == 'Paid' &&
        invoices[1]['status'] == 'Partial' &&
        invoices[2]['paid'] == 0,
    'Oldest-first allocation did not distribute across multiple open invoices.',
  );

  final selected = allocatePaymentToInvoices(
    invoices: invoices,
    contactId: 'customer-1',
    direction: 'Received',
    amount: 100,
    selectedInvoiceIds: {'sale-3'},
    restrictToSelection: true,
  );
  check(
    selected.allocations.length == 1 &&
        selected.allocations.single['documentId'] == 'sale-3' &&
        selected.allocations.single['amount'] == 70 &&
        selected.unallocated == 30 &&
        invoices[0]['paid'] == 100,
    'Explicit invoice selection spilled into another invoice or lost the excess.',
  );

  final excessReceipt = paymentJournalEntries(
    direction: 'Received',
    amount: 100,
    allocated: 70,
    paymentMode: 'UPI',
  );
  check(
    excessReceipt.any(
          (entry) => entry['account'] == 'Bank' && entry['debit'] == 100,
        ) &&
        excessReceipt.any(
          (entry) =>
              entry['account'] == 'Accounts receivable' &&
              entry['credit'] == 70,
        ) &&
        excessReceipt.any(
          (entry) =>
              entry['account'] == 'Customer advances' && entry['credit'] == 30,
        ),
    'Customer overpayment was not split into receivable and customer advance.',
  );

  final excessSupplierPayment = paymentJournalEntries(
    direction: 'Paid',
    amount: 150,
    allocated: 100,
    paymentMode: 'Cash',
  );
  check(
    excessSupplierPayment.any(
          (entry) =>
              entry['account'] == 'Accounts payable' && entry['debit'] == 100,
        ) &&
        excessSupplierPayment.any(
          (entry) =>
              entry['account'] == 'Supplier advances' && entry['debit'] == 50,
        ) &&
        excessSupplierPayment.any(
          (entry) => entry['account'] == 'Cash' && entry['credit'] == 150,
        ),
    'Supplier advance was not split from the amount paid against payables.',
  );
  check(
    chartOfAccounts({'journals': <dynamic>[]})['Customer advances'] ==
            'Liability' &&
        chartOfAccounts({'journals': <dynamic>[]})['Supplier advances'] ==
            'Asset',
    'Customer and supplier advances have the wrong balance-sheet classes.',
  );
  final customerBalanceSheet = balanceSheet({
    'journals': [
      {
        'date': '2026-01-01T00:00:00.000Z',
        'entries': [
          {'account': 'Accounts receivable', 'debit': 70, 'credit': 0},
          {'account': 'Sales', 'debit': 0, 'credit': 70},
        ],
      },
      {'date': '2026-01-02T00:00:00.000Z', 'entries': excessReceipt},
    ],
  }, asOf: DateTime.utc(2026, 1, 2));
  final supplierBalanceSheet = balanceSheet({
    'journals': [
      {
        'date': '2026-01-01T00:00:00.000Z',
        'entries': [
          {'account': 'Inventory', 'debit': 100, 'credit': 0},
          {'account': 'Accounts payable', 'debit': 0, 'credit': 100},
        ],
      },
      {'date': '2026-01-02T00:00:00.000Z', 'entries': excessSupplierPayment},
    ],
  }, asOf: DateTime.utc(2026, 1, 2));
  check(
    customerBalanceSheet['difference'] == 0 &&
        supplierBalanceSheet['difference'] == 0,
    'Advance journals do not balance the corresponding balance sheets.',
  );

  final customerAdvanceData = <String, dynamic>{
    'sales': <dynamic>[
      {
        'id': 'sale-later',
        'number': 'S-LATER',
        'contactId': 'customer-1',
        'date': '2026-01-02T00:00:00.000Z',
        'amount': 100,
        'paid': 40,
        'returnedAmount': 0,
      },
    ],
    'purchases': <dynamic>[],
    'payments': <dynamic>[
      {
        'id': 'receipt-1',
        'contactId': 'customer-1',
        'contact': 'Customer',
        'type': 'Received',
        'amount': 100,
        'date': '2026-01-01T00:00:00.000Z',
        'unallocated': 60,
        'gstr1ServiceAdvance': {
          'businessGstin': '07ABCDE1234F1Z5',
          'placeOfSupply': '07',
          'taxRate': 18,
          'taxableValue': 50.85,
          'cess': 0,
          'originalGrossValue': 60,
          'adjustments': <dynamic>[],
        },
        'allocations': [
          {'documentId': 'sale-first', 'number': 'S-FIRST', 'amount': 40},
        ],
      },
    ],
    'journals': <dynamic>[
      {
        'date': '2026-01-01T00:00:00.000Z',
        'entries': [
          {'account': 'Accounts receivable', 'debit': 100, 'credit': 0},
          {'account': 'Sales', 'debit': 0, 'credit': 100},
        ],
      },
      {
        'date': '2026-01-02T00:00:00.000Z',
        'entries': paymentJournalEntries(
          direction: 'Received',
          amount: 100,
          allocated: 40,
          paymentMode: 'Bank',
        ),
      },
    ],
  };
  final appliedAdvance = applyPaymentAdvance(
    customerAdvanceData,
    paymentId: 'receipt-1',
    selectedInvoiceIds: {'sale-later'},
    createdAt: DateTime.utc(2026, 1, 3),
    actor: 'Owner',
    journalId: 'advance-apply-1',
  );
  final updatedInvoice = (appliedAdvance.data['sales'] as List).single as Map;
  final updatedPayment =
      (appliedAdvance.data['payments'] as List).single as Map;
  final allocationBalanceSheet = balanceSheet(
    appliedAdvance.data,
    asOf: DateTime.utc(2026, 1, 3),
  );
  check(
    updatedInvoice['paid'] == 100 &&
        updatedPayment['unallocated'] == 0 &&
        (updatedPayment['allocations'] as List).length == 2 &&
        ((updatedPayment['gstr1ServiceAdvance'] as Map)['adjustments'] as List)
                .single['taxableValue'] ==
            50.85 &&
        appliedAdvance.applied == 60 &&
        allocationBalanceSheet['difference'] == 0,
    'Applying a saved customer advance did not update dues, history, or balance sheet consistently.',
  );

  final supplierAdvanceData = <String, dynamic>{
    'sales': <dynamic>[],
    'purchases': <dynamic>[
      {
        'id': 'purchase-later',
        'number': 'P-LATER',
        'contactId': 'supplier-1',
        'date': '2026-01-02T00:00:00.000Z',
        'amount': 80,
        'paid': 0,
        'returnedAmount': 0,
      },
    ],
    'payments': <dynamic>[
      {
        'id': 'prepayment-1',
        'contactId': 'supplier-1',
        'contact': 'Supplier',
        'type': 'Paid',
        'amount': 200,
        'unallocated': 50,
        'allocations': [
          {'documentId': 'purchase-first', 'number': 'P-FIRST', 'amount': 150},
        ],
      },
    ],
    'journals': <dynamic>[
      {
        'date': '2026-01-01T00:00:00.000Z',
        'entries': [
          {'account': 'Inventory', 'debit': 150, 'credit': 0},
          {'account': 'Accounts payable', 'debit': 0, 'credit': 150},
        ],
      },
      {
        'date': '2026-01-01T00:00:00.000Z',
        'entries': paymentJournalEntries(
          direction: 'Paid',
          amount: 200,
          allocated: 150,
          paymentMode: 'Cash',
        ),
      },
      {
        'date': '2026-01-02T00:00:00.000Z',
        'entries': [
          {'account': 'Inventory', 'debit': 80, 'credit': 0},
          {'account': 'Accounts payable', 'debit': 0, 'credit': 80},
        ],
      },
    ],
  };
  final appliedSupplierAdvance = applyPaymentAdvance(
    supplierAdvanceData,
    paymentId: 'prepayment-1',
    selectedInvoiceIds: {'purchase-later'},
    createdAt: DateTime.utc(2026, 1, 3),
    actor: 'Owner',
    journalId: 'supplier-advance-apply-1',
  );
  final supplierInvoice =
      (appliedSupplierAdvance.data['purchases'] as List).single as Map;
  final supplierPayment =
      (appliedSupplierAdvance.data['payments'] as List).single as Map;
  final supplierAllocationBalanceSheet = balanceSheet(
    appliedSupplierAdvance.data,
    asOf: DateTime.utc(2026, 1, 3),
  );
  check(
    supplierInvoice['paid'] == 50 &&
        supplierPayment['unallocated'] == 0 &&
        appliedSupplierAdvance.applied == 50 &&
        supplierAllocationBalanceSheet['difference'] == 0,
    'Applying a saved supplier advance did not update dues, history, or balance sheet consistently.',
  );

  var staleSelectionRejected = false;
  try {
    allocatePaymentToInvoices(
      invoices: invoices,
      contactId: 'customer-1',
      direction: 'Received',
      amount: 10,
      selectedInvoiceIds: {'sale-legacy'},
      restrictToSelection: true,
    );
  } on FormatException {
    staleSelectionRejected = true;
  }
  check(staleSelectionRejected, 'A closed imported invoice was allocatable.');

  final centInvoices = <Map>[
    {
      'id': 'sale-cent',
      'number': 'S-CENT',
      'contactId': 'customer-1',
      'date': '2026-04-01',
      'amount': 10.01,
      'paid': 0,
      'returnedAmount': 0,
    },
  ];
  final centAllocation = allocatePaymentToInvoices(
    invoices: centInvoices,
    contactId: 'customer-1',
    direction: 'Received',
    amount: 1.006,
  );
  check(
    centAllocation.allocations.single['amount'] == 1.01 &&
        centAllocation.unallocated == 0 &&
        centInvoices.single['paid'] == 1.01,
    'Payment allocation did not use consistent cent rounding.',
  );
  var subCentRejected = false;
  try {
    allocatePaymentToInvoices(
      invoices: centInvoices,
      contactId: 'customer-1',
      direction: 'Received',
      amount: 0.001,
    );
  } on FormatException {
    subCentRejected = true;
  }
  check(
    subCentRejected,
    'A sub-cent payment was posted as a zero-value entry.',
  );
  print('Verified multi-invoice, selected, and excess payment allocation.');
}
