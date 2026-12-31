import 'package:flutter_test/flutter_test.dart';
import 'package:startup_app/core/scenarios.dart';
import 'package:startup_app/core/sync.dart';
import 'package:startup_app/core/transactions.dart';

void main() {
  group('scenario accounting', () {
    test('validates unique scenario names and voucher type selection', () {
      final data = _workspace();
      final scenario = buildScenario(
        data: data,
        name: 'Cash forecast',
        includeActuals: true,
        includedVoucherTypes: const ['Optional', 'Reversing Journal'],
        id: 'scenario-1',
      );
      data['scenarios'] = [scenario];

      expect(scenario['includedVoucherTypes'], [
        'Optional',
        'Reversing Journal',
      ]);
      expect(
        () => buildScenario(
          data: data,
          name: 'cash forecast',
          includeActuals: true,
          includedVoucherTypes: const ['Optional'],
          id: 'scenario-2',
        ),
        throwsFormatException,
      );
      expect(
        () => buildScenario(
          data: data,
          name: 'Invalid',
          includeActuals: true,
          includedVoucherTypes: const ['Optional', 'Optional'],
          id: 'scenario-3',
        ),
        throwsFormatException,
      );
    });

    test(
      'optional voucher projects into comparison without changing actual books',
      () {
        final data = _workspace();
        data['scenarios'] = [
          buildScenario(
            data: data,
            name: 'Optional rent',
            includeActuals: true,
            includedVoucherTypes: const ['Optional'],
            id: 'scenario-1',
          ),
        ];
        final actualJournalCount = (data['journals'] as List).length;
        final voucher = buildScenarioVoucher(
          data: data,
          scenarioId: 'scenario-1',
          voucherType: 'Optional',
          reference: 'Possible rent',
          date: DateTime(2026, 1, 10),
          entries: const [
            {'account': 'Rent', 'debit': 50, 'credit': 0},
            {'account': 'Cash', 'debit': 0, 'credit': 50},
          ],
          actor: 'Owner',
          id: 'voucher-1',
        );

        final withVoucher = {
          ...data,
          'scenarioVouchers': [voucher],
        };
        final report = scenarioFinancialComparison(
          withVoucher,
          'scenario-1',
          from: DateTime(2026, 1, 1),
          through: DateTime(2026, 1, 31),
        );

        expect((data['journals'] as List).length, actualJournalCount);
        expect((withVoucher['journals'] as List).length, actualJournalCount);
        expect((report['actual'] as Map)['netProfit'], 100.0);
        expect((report['projected'] as Map)['netProfit'], 50.0);
        expect((report['variance'] as Map)['netProfit'], -50.0);
      },
    );

    test(
      'reversing journal is visible through its applicable date, then reverses',
      () {
        final data = _workspace();
        data['scenarios'] = [
          buildScenario(
            data: data,
            name: 'Accrued rent',
            includeActuals: true,
            includedVoucherTypes: const ['Reversing Journal'],
            id: 'scenario-1',
          ),
        ];
        final voucher = buildScenarioVoucher(
          data: data,
          scenarioId: 'scenario-1',
          voucherType: 'Reversing Journal',
          reference: 'January accrual',
          date: DateTime(2026, 1, 31),
          applicableUntil: DateTime(2026, 2, 15),
          entries: const [
            {'account': 'Rent', 'debit': 30, 'credit': 0},
            {'account': 'Payables', 'debit': 0, 'credit': 30},
          ],
          actor: 'Owner',
          id: 'voucher-2',
        );
        final withVoucher = {
          ...data,
          'scenarioVouchers': [voucher],
        };

        final beforeExpiry = scenarioFinancialComparison(
          withVoucher,
          'scenario-1',
          from: DateTime(2026, 1, 1),
          through: DateTime(2026, 2, 15),
        );
        final afterExpiry = scenarioFinancialComparison(
          withVoucher,
          'scenario-1',
          from: DateTime(2026, 1, 1),
          through: DateTime(2026, 2, 16),
        );

        expect((beforeExpiry['projected'] as Map)['expenses'], 30.0);
        expect((afterExpiry['projected'] as Map)['expenses'], 0.0);
        expect((afterExpiry['projected'] as Map)['liabilities'], 0.0);
      },
    );

    test(
      'scenario selection excludes disabled voucher types and optional actuals',
      () {
        final data = _workspace();
        data['scenarios'] = [
          buildScenario(
            data: data,
            name: 'Only projections',
            includeActuals: false,
            includedVoucherTypes: const ['Memorandum'],
            id: 'scenario-1',
          ),
        ];
        final optional = buildScenarioVoucher(
          data: data,
          scenarioId: 'scenario-1',
          voucherType: 'Optional',
          reference: 'Excluded optional entry',
          date: DateTime(2026, 1, 10),
          entries: const [
            {'account': 'Rent', 'debit': 50, 'credit': 0},
            {'account': 'Cash', 'debit': 0, 'credit': 50},
          ],
          actor: 'Owner',
          id: 'voucher-3',
        );
        final withVoucher = {
          ...data,
          'scenarioVouchers': [optional],
        };

        final report = scenarioFinancialComparison(
          withVoucher,
          'scenario-1',
          from: DateTime(2026, 1, 1),
          through: DateTime(2026, 1, 31),
        );

        expect((report['actual'] as Map)['netProfit'], 100.0);
        expect((report['projected'] as Map)['netProfit'], 0.0);
        expect((report['projected'] as Map)['income'], 0.0);
      },
    );

    test(
      'reversing journals require an applicable date and balanced entries',
      () {
        final data = _workspace();
        data['scenarios'] = [
          buildScenario(
            data: data,
            name: 'Accruals',
            includeActuals: true,
            includedVoucherTypes: const ['Reversing Journal'],
            id: 'scenario-1',
          ),
        ];

        expect(
          () => buildScenarioVoucher(
            data: data,
            scenarioId: 'scenario-1',
            voucherType: 'Reversing Journal',
            reference: 'Missing expiry',
            date: DateTime(2026, 1, 31),
            entries: const [
              {'account': 'Rent', 'debit': 10, 'credit': 0},
              {'account': 'Payables', 'debit': 0, 'credit': 10},
            ],
            actor: 'Owner',
            id: 'voucher-4',
          ),
          throwsFormatException,
        );
        expect(
          () => buildScenarioVoucher(
            data: data,
            scenarioId: 'scenario-1',
            voucherType: 'Optional',
            reference: 'Unbalanced',
            date: DateTime(2026, 1, 31),
            entries: const [
              {'account': 'Rent', 'debit': 10, 'credit': 0},
              {'account': 'Cash', 'debit': 0, 'credit': 9},
            ],
            actor: 'Owner',
            id: 'voucher-5',
          ),
          throwsFormatException,
        );
      },
    );

    test('scenario masters and vouchers generate local sync events', () {
      final before = {
        'scenarios': <dynamic>[],
        'scenarioVouchers': <dynamic>[],
        'syncSequence': 0,
        'syncEvents': <dynamic>[],
        'syncVersions': <String, dynamic>{},
        'syncTombstones': <String, dynamic>{},
      };
      final after = {
        ...before,
        'scenarios': [
          {'id': 'scenario-1', 'name': 'Forecast'},
        ],
        'scenarioVouchers': [
          {'id': 'voucher-1', 'scenarioId': 'scenario-1'},
        ],
      };

      final updated = appendSyncChanges(
        before: before,
        after: after,
        deviceId: 'device-1',
        changedAt: DateTime(2026, 1, 1),
      );
      final events = (updated['syncEvents'] as List).whereType<Map>().toList();

      expect(events.map((event) => event['collection']).toSet(), {
        'scenarios',
        'scenarioVouchers',
      });
    });

    test('scenario sale projects stock, receivable, and accounting only', () {
      final data = _transactionWorkspace();
      (data['products'] as List).add({
        'id': 'product-2',
        'name': 'Second product',
        'stock': 4,
        'averageCost': 7,
        'cost': 7,
        'price': 15,
        'taxRate': 0,
        'unit': 'pcs',
      });
      data['scenarios'] = [
        buildScenario(
          data: data,
          name: 'Sales forecast',
          includeActuals: true,
          includedVoucherTypes: const ['Optional'],
          id: 'scenario-sale',
        ),
      ];
      final voucher = buildScenarioTransaction(
        data: data,
        scenarioId: 'scenario-sale',
        voucherType: 'Optional',
        input: _transactionInput(
          kind: 'sale',
          lines: const [
            TransactionLineInput(
              productId: 'product-1',
              quantity: 2,
              unitPrice: 20,
            ),
            TransactionLineInput(
              productId: 'product-2',
              quantity: 1,
              unitPrice: 15,
            ),
          ],
        ),
        id: 'scenario-sale-voucher',
      );
      final withVoucher = {
        ...data,
        'scenarioVouchers': [voucher],
      };

      final view = scenarioWorkspaceView(
        withVoucher,
        'scenario-sale',
        through: DateTime(2026, 1, 31),
      );
      final report = scenarioFinancialComparison(
        withVoucher,
        'scenario-sale',
        from: DateTime(2026, 1, 1),
        through: DateTime(2026, 1, 31),
      );

      expect(data['sales'], isEmpty);
      expect(data['journals'], hasLength(1));
      expect(
        (data['products'] as List).whereType<Map>().firstWhere(
          (product) => product['id'] == 'product-1',
        )['stock'],
        10,
      );
      expect((data['contacts'] as List).first['balance'], 5);
      expect(view['sales'], hasLength(1));
      expect(view['journals'], hasLength(2));
      final projectedProducts = (view['products'] as List).whereType<Map>();
      expect(
        projectedProducts.firstWhere(
          (product) => product['id'] == 'product-1',
        )['stock'],
        8,
      );
      expect(
        projectedProducts.firstWhere(
          (product) => product['id'] == 'product-2',
        )['stock'],
        3,
      );
      expect((view['contacts'] as List).first['balance'], 60);
      expect((report['variance'] as Map)['receivables'], 55.0);
      expect((report['variance'] as Map)['inventoryValue'], -17.0);
      expect((report['variance'] as Map)['netProfit'], 38.0);
    });

    test('scenario purchase projects stock value and supplier payable', () {
      final data = _transactionWorkspace();
      data['scenarios'] = [
        buildScenario(
          data: data,
          name: 'Purchasing plan',
          includeActuals: true,
          includedVoucherTypes: const ['Memorandum'],
          id: 'scenario-purchase',
        ),
      ];
      final voucher = buildScenarioTransaction(
        data: data,
        scenarioId: 'scenario-purchase',
        voucherType: 'Memorandum',
        input: _transactionInput(kind: 'purchase'),
        id: 'scenario-purchase-voucher',
      );
      final withVoucher = {
        ...data,
        'scenarioVouchers': [voucher],
      };
      final view = scenarioWorkspaceView(
        withVoucher,
        'scenario-purchase',
        through: DateTime(2026, 1, 31),
      );
      final report = scenarioFinancialComparison(
        withVoucher,
        'scenario-purchase',
        from: DateTime(2026, 1, 1),
        through: DateTime(2026, 1, 31),
      );

      expect(data['purchases'], isEmpty);
      expect((data['products'] as List).single['stock'], 10);
      expect((data['contacts'] as List)[1]['balance'], 0);
      expect(view['purchases'], hasLength(1));
      expect((view['products'] as List).single['stock'], 13);
      expect((view['contacts'] as List)[1]['balance'], -30);
      expect((report['variance'] as Map)['payables'], 30.0);
      expect((report['variance'] as Map)['inventoryValue'], 30.0);
    });

    test('scenario receipt settles only the projected customer balance', () {
      final data = _transactionWorkspace();
      data['scenarios'] = [
        buildScenario(
          data: data,
          name: 'Receipt plan',
          includeActuals: true,
          includedVoucherTypes: const ['Optional'],
          id: 'scenario-receipt',
        ),
      ];
      final sale = buildScenarioTransaction(
        data: data,
        scenarioId: 'scenario-receipt',
        voucherType: 'Optional',
        input: _transactionInput(kind: 'sale'),
        id: 'scenario-sale-for-receipt',
      );
      final withSale = {
        ...data,
        'scenarioVouchers': [sale],
      };
      final receipt = buildScenarioSettlement(
        data: withSale,
        scenarioId: 'scenario-receipt',
        voucherType: 'Optional',
        kind: 'receipt',
        contactId: 'customer-1',
        amount: 10,
        paymentMode: 'UPI',
        date: DateTime(2026, 1, 15),
        actor: 'Owner',
        id: 'scenario-receipt-1',
      );
      final withReceipt = {
        ...withSale,
        'scenarioVouchers': [receipt, sale],
      };
      final view = scenarioWorkspaceView(
        withReceipt,
        'scenario-receipt',
        through: DateTime(2026, 1, 31),
      );
      final report = scenarioFinancialComparison(
        withReceipt,
        'scenario-receipt',
        from: DateTime(2026, 1, 1),
        through: DateTime(2026, 1, 31),
      );

      expect(data['journals'], hasLength(1));
      expect((data['contacts'] as List).first['balance'], 5);
      expect((view['contacts'] as List).first['balance'], 35);
      expect(((view['sales'] as List).single as Map)['paid'], 10.0);
      expect(view['payments'], hasLength(1));
      expect((report['variance'] as Map)['receivables'], 30.0);
      expect((report['variance'] as Map)['closingCashAndBank'], 10.0);
      final excessReceipt = buildScenarioSettlement(
        data: withSale,
        scenarioId: 'scenario-receipt',
        voucherType: 'Optional',
        kind: 'receipt',
        contactId: 'customer-1',
        amount: 46,
        paymentMode: 'Cash',
        date: DateTime(2026, 1, 15),
        actor: 'Owner',
        id: 'scenario-excess-receipt',
      );
      expect((excessReceipt['payment'] as Map)['unallocated'], 6.0);
    });

    test('scenario payment reduces only the projected supplier payable', () {
      final data = _transactionWorkspace();
      data['scenarios'] = [
        buildScenario(
          data: data,
          name: 'Payment plan',
          includeActuals: true,
          includedVoucherTypes: const ['Memorandum'],
          id: 'scenario-payment',
        ),
      ];
      final purchase = buildScenarioTransaction(
        data: data,
        scenarioId: 'scenario-payment',
        voucherType: 'Memorandum',
        input: _transactionInput(kind: 'purchase'),
        id: 'scenario-purchase-for-payment',
      );
      final withPurchase = {
        ...data,
        'scenarioVouchers': [purchase],
      };
      final payment = buildScenarioSettlement(
        data: withPurchase,
        scenarioId: 'scenario-payment',
        voucherType: 'Memorandum',
        kind: 'payment',
        contactId: 'supplier-1',
        amount: 10,
        paymentMode: 'Bank',
        date: DateTime(2026, 1, 15),
        actor: 'Owner',
        id: 'scenario-payment-1',
      );
      final withPayment = {
        ...withPurchase,
        'scenarioVouchers': [payment, purchase],
      };
      final view = scenarioWorkspaceView(
        withPayment,
        'scenario-payment',
        through: DateTime(2026, 1, 31),
      );
      final report = scenarioFinancialComparison(
        withPayment,
        'scenario-payment',
        from: DateTime(2026, 1, 1),
        through: DateTime(2026, 1, 31),
      );

      expect(data['journals'], hasLength(1));
      expect((data['contacts'] as List)[1]['balance'], 0);
      expect((view['contacts'] as List)[1]['balance'], -20);
      expect(((view['purchases'] as List).single as Map)['paid'], 10.0);
      expect(view['payments'], hasLength(1));
      expect((report['variance'] as Map)['payables'], 20.0);
      expect((report['variance'] as Map)['closingCashAndBank'], -10.0);
    });

    test('scenario settlements can target selected open invoices only', () {
      final data = _transactionWorkspace();
      data['scenarios'] = [
        buildScenario(
          data: data,
          name: 'Selected bill plan',
          includeActuals: true,
          includedVoucherTypes: const ['Optional'],
          id: 'scenario-selected-bills',
        ),
      ];
      final firstSale = buildScenarioTransaction(
        data: data,
        scenarioId: 'scenario-selected-bills',
        voucherType: 'Optional',
        input: _transactionInput(
          kind: 'sale',
          createdAt: DateTime(2026, 1, 10),
        ),
        id: 'first-sale',
      );
      final withFirstSale = {
        ...data,
        'scenarioVouchers': [firstSale],
      };
      final secondSale = buildScenarioTransaction(
        data: withFirstSale,
        scenarioId: 'scenario-selected-bills',
        voucherType: 'Optional',
        input: _transactionInput(
          kind: 'sale',
          createdAt: DateTime(2026, 1, 11),
        ),
        id: 'second-sale',
      );
      final withSales = {
        ...withFirstSale,
        'scenarioVouchers': [secondSale, firstSale],
      };
      final receipt = buildScenarioSettlement(
        data: withSales,
        scenarioId: 'scenario-selected-bills',
        voucherType: 'Optional',
        kind: 'receipt',
        contactId: 'customer-1',
        amount: 10,
        paymentMode: 'Cash',
        date: DateTime(2026, 1, 15),
        actor: 'Owner',
        id: 'selected-receipt',
        selectedInvoiceIds: {'scenario-second-sale'},
        restrictToSelection: true,
      );
      final dataWithReceipt = {
        ...withSales,
        'scenarioVouchers': [receipt, secondSale, firstSale],
      };
      final view = scenarioWorkspaceView(
        dataWithReceipt,
        'scenario-selected-bills',
        through: DateTime(2026, 1, 31),
      );
      final projectedSales = (view['sales'] as List).whereType<Map>();

      expect(
        projectedSales.firstWhere(
          (invoice) => invoice['id'] == 'scenario-first-sale',
        )['paid'],
        0,
      );
      expect(
        projectedSales.firstWhere(
          (invoice) => invoice['id'] == 'scenario-second-sale',
        )['paid'],
        10,
      );
      expect(
        ((receipt['payment'] as Map)['allocations'] as List)
            .single['documentId'],
        'scenario-second-sale',
      );
    });

    test('backdated purchase revalues a later projected sale cost', () {
      final data = _transactionWorkspace();
      final scenario = buildScenario(
        data: data,
        name: 'Ordered scenario',
        includeActuals: true,
        includedVoucherTypes: const ['Optional'],
        id: 'scenario-ordered',
      );
      data['scenarios'] = [scenario];
      final laterSale = buildScenarioTransaction(
        data: data,
        scenarioId: 'scenario-ordered',
        voucherType: 'Optional',
        input: _transactionInput(
          kind: 'sale',
          createdAt: DateTime(2026, 1, 20),
        ),
        id: 'scenario-later-sale',
      );
      final withLaterSale = {
        ...data,
        'scenarioVouchers': [laterSale],
      };
      final earlierPurchase = buildScenarioTransaction(
        data: withLaterSale,
        scenarioId: 'scenario-ordered',
        voucherType: 'Optional',
        input: _transactionInput(
          kind: 'purchase',
          createdAt: DateTime(2026, 1, 19),
        ),
        id: 'scenario-earlier-purchase',
      );
      final reordered = {
        ...withLaterSale,
        'scenarioVouchers': [earlierPurchase, laterSale],
      };
      final view = scenarioWorkspaceView(
        reordered,
        'scenario-ordered',
        through: DateTime(2026, 1, 31),
      );
      final saleDocument = (view['sales'] as List).whereType<Map>().firstWhere(
        (record) => record['id'] == 'scenario-scenario-later-sale',
      );
      final saleJournal = (view['journals'] as List)
          .whereType<Map>()
          .firstWhere(
            (record) => record['reference'] == laterSale['reference'],
          );
      final cogs = (saleJournal['entries'] as List).whereType<Map>().firstWhere(
        (entry) => entry['account'] == 'Cost of goods sold',
      );

      expect(
        (saleDocument['items'] as List).first['unitCost'],
        closeTo(80 / 13, 0.00001),
      );
      expect(cogs['debit'], 12.31);
      expect((view['products'] as List).first['stock'], 11);
      expect((data['products'] as List).first['stock'], 10);
    });

    test(
      'backdated sale is rejected if a later scenario sale overdraws stock',
      () {
        final data = _transactionWorkspace();
        data['scenarios'] = [
          buildScenario(
            data: data,
            name: 'Stock limit',
            includeActuals: true,
            includedVoucherTypes: const ['Optional'],
            id: 'scenario-stock-limit',
          ),
        ];
        final laterSale = buildScenarioTransaction(
          data: data,
          scenarioId: 'scenario-stock-limit',
          voucherType: 'Optional',
          input: TransactionInput(
            kind: 'sale',
            contactId: 'customer-1',
            productId: 'product-1',
            quantity: 8,
            unitPrice: 20,
            paid: 0,
            createdAt: DateTime(2026, 1, 20),
            actor: 'Owner',
          ),
          id: 'scenario-later-stock-sale',
        );
        final withLaterSale = {
          ...data,
          'scenarioVouchers': [laterSale],
        };
        expect(
          () => buildScenarioTransaction(
            data: withLaterSale,
            scenarioId: 'scenario-stock-limit',
            voucherType: 'Optional',
            input: TransactionInput(
              kind: 'sale',
              contactId: 'customer-1',
              productId: 'product-1',
              quantity: 3,
              unitPrice: 20,
              paid: 0,
              createdAt: DateTime(2026, 1, 19),
              actor: 'Owner',
            ),
            id: 'scenario-earlier-stock-sale',
          ),
          throwsFormatException,
        );
      },
    );
  });
}

Map<String, dynamic> _workspace() => {
  'business': <String, dynamic>{},
  'chartOfAccounts': [
    {'name': 'Cash', 'type': 'Asset'},
    {'name': 'Payables', 'type': 'Liability'},
    {'name': 'Sales', 'type': 'Income'},
    {'name': 'Rent', 'type': 'Expense'},
  ],
  'journals': [
    {
      'id': 'actual-sale',
      'date': '2026-01-01T09:00:00',
      'reference': 'Actual sale',
      'entries': [
        {'account': 'Cash', 'debit': 100, 'credit': 0},
        {'account': 'Sales', 'debit': 0, 'credit': 100},
      ],
    },
  ],
  'scenarios': <dynamic>[],
  'scenarioVouchers': <dynamic>[],
};

Map<String, dynamic> _transactionWorkspace() {
  final data = _workspace();
  data['chartOfAccounts'] = [
    {'name': 'Cash', 'type': 'Asset'},
    {'name': 'Bank', 'type': 'Asset'},
    {'name': 'Accounts receivable', 'type': 'Asset'},
    {'name': 'Accounts payable', 'type': 'Liability'},
    {'name': 'Inventory', 'type': 'Asset'},
    {'name': 'Sales', 'type': 'Income'},
    {'name': 'Cost of goods sold', 'type': 'Expense'},
    {'name': 'GST output CGST', 'type': 'Liability'},
    {'name': 'GST output SGST', 'type': 'Liability'},
    {'name': 'GST output IGST', 'type': 'Liability'},
    {'name': 'GST output unclassified', 'type': 'Liability'},
    {'name': 'GST input CGST', 'type': 'Asset'},
    {'name': 'GST input SGST', 'type': 'Asset'},
    {'name': 'GST input IGST', 'type': 'Asset'},
    {'name': 'GST input unclassified', 'type': 'Asset'},
  ];
  data['business'] = <String, dynamic>{};
  data['contacts'] = [
    {'id': 'customer-1', 'name': 'Customer', 'type': 'Customer', 'balance': 5},
    {'id': 'supplier-1', 'name': 'Supplier', 'type': 'Supplier', 'balance': 0},
  ];
  data['products'] = [
    {
      'id': 'product-1',
      'name': 'Sample product',
      'stock': 10,
      'averageCost': 5,
      'cost': 5,
      'taxRate': 0,
      'unit': 'pcs',
    },
  ];
  data['sales'] = <dynamic>[];
  data['purchases'] = <dynamic>[];
  data['payments'] = <dynamic>[];
  data['stockMovements'] = <dynamic>[];
  data['returns'] = <dynamic>[];
  data['expenses'] = <dynamic>[];
  data['journalEntries'] = <dynamic>[];
  return data;
}

TransactionInput _transactionInput({
  required String kind,
  DateTime? createdAt,
  List<TransactionLineInput>? lines,
}) => TransactionInput(
  kind: kind,
  contactId: kind == 'sale' ? 'customer-1' : 'supplier-1',
  productId: 'product-1',
  quantity: kind == 'sale' ? 2 : 3,
  unitPrice: kind == 'sale' ? 20 : 10,
  paid: 0,
  createdAt: createdAt ?? DateTime(2026, 1, 10),
  actor: 'Owner',
  lines: lines,
);
