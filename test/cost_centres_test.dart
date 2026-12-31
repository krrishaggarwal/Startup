import 'package:flutter_test/flutter_test.dart';
import 'package:startup_app/core/accounting.dart';
import 'package:startup_app/core/cost_centres.dart';
import 'package:startup_app/core/financial_reports.dart';
import 'package:startup_app/core/sync.dart';
import 'package:startup_app/core/transactions.dart';

void main() {
  group('cost centre allocations', () {
    test('requires distinct active centres and an exact amount split', () {
      final data = _workspace();
      final rows = validateCostAllocations(data, [
        {'centerId': 'cc-1', 'amount': 60},
        {'centerId': 'cc-2', 'amount': 40},
      ], 100);

      expect(rows, [
        {'centerId': 'cc-1', 'amount': 60.0},
        {'centerId': 'cc-2', 'amount': 40.0},
      ]);
      expect(
        () => validateCostAllocations(data, [
          {'centerId': 'cc-1', 'amount': 60},
          {'centerId': 'cc-1', 'amount': 40},
        ], 100),
        throwsFormatException,
      );
      expect(
        () => validateCostAllocations(data, [
          {'centerId': 'cc-inactive', 'amount': 100},
        ], 100),
        throwsFormatException,
      );
      expect(
        () => validateCostAllocations(data, [
          {'centerId': 'cc-1', 'amount': 99.99},
        ], 100),
        throwsFormatException,
      );
    });

    test('scaling preserves split proportions and rounds to the target', () {
      final scaled = scaleCostAllocations([
        {'centerId': 'cc-1', 'amount': 1},
        {'centerId': 'cc-2', 'amount': 2},
      ], targetAmount: 10);

      expect(scaled, [
        {'centerId': 'cc-1', 'amount': 3.33},
        {'centerId': 'cc-2', 'amount': 6.67},
      ]);
    });

    test('sales income and cost of goods sold split across centres', () {
      final sale = _sale(
        _workspace(),
        costAllocations: [
          {'centerId': 'cc-1', 'amount': 60},
          {'centerId': 'cc-2', 'amount': 40},
        ],
      );
      final report = costCenterProfitAndLoss(
        sale.data,
        from: DateTime(2026, 1, 1),
        through: DateTime(2026, 12, 31),
      );

      expect(report, [
        {
          'centerId': 'cc-1',
          'center': 'North',
          'categoryId': 'cat-1',
          'category': 'Region',
          'income': 60.0,
          'expenses': 12.0,
          'netProfit': 48.0,
        },
        {
          'centerId': 'cc-2',
          'center': 'South',
          'categoryId': 'cat-1',
          'category': 'Region',
          'income': 40.0,
          'expenses': 8.0,
          'netProfit': 32.0,
        },
      ]);
    });

    test('expense and manual income allocations appear in the report', () {
      final data = _workspace();
      final expense = createExpense(
        data,
        ExpenseInput(
          category: 'Rent',
          amount: 10,
          paymentMode: 'Cash',
          createdAt: DateTime(2026, 2, 1),
          actor: 'Owner',
          costAllocations: [
            {'centerId': 'cc-2', 'amount': 10},
          ],
        ),
      );
      final journal = createManualJournal(
        expense.data,
        reference: 'Other income',
        date: DateTime(2026, 2, 2),
        actor: 'Owner',
        id: 'manual-1',
        entries: [
          {'account': 'Cash', 'debit': 5, 'credit': 0},
          {
            'account': 'Sales',
            'debit': 0,
            'credit': 5,
            'costAllocations': [
              {'centerId': 'cc-1', 'amount': 5},
            ],
          },
        ],
      );
      final report = costCenterProfitAndLoss(
        journal.data,
        from: DateTime(2026, 1, 1),
        through: DateTime(2026, 12, 31),
      );

      expect(report.first['income'], 5.0);
      expect(report.last['expenses'], 10.0);
      expect(report.last['netProfit'], -10.0);
    });

    test('sales return reverses the original centre allocation', () {
      final sale = _sale(
        _workspace(),
        costAllocations: [
          {'centerId': 'cc-1', 'amount': 60},
          {'centerId': 'cc-2', 'amount': 40},
        ],
      );
      final invoice = (sale.data['sales'] as List).first as Map;
      final returned = createReturn(
        source: sale.data,
        kind: 'sale',
        originalId: '${invoice['id']}',
        returnedQuantities: const {'p-1': 1},
        createdAt: DateTime(2026, 2, 1),
        actor: 'Owner',
      );
      final report = costCenterProfitAndLoss(
        returned.data,
        from: DateTime(2026, 1, 1),
        through: DateTime(2026, 12, 31),
      );

      expect(report, hasLength(2));
      expect(report.first['income'], 0.0);
      expect(report.first['expenses'], 0.0);
      expect(report.last['income'], 0.0);
      expect(report.last['expenses'], 0.0);
    });

    test('manual journal only allows income or expense allocation', () {
      expect(
        () => createManualJournal(
          _workspace(),
          reference: 'Bad allocation',
          date: DateTime(2026, 1, 1),
          actor: 'Owner',
          id: 'manual-2',
          entries: [
            {
              'account': 'Cash',
              'debit': 10,
              'credit': 0,
              'costAllocations': [
                {'centerId': 'cc-1', 'amount': 10},
              ],
            },
            {'account': 'Sales', 'debit': 0, 'credit': 10},
          ],
        ),
        throwsFormatException,
      );
    });

    test('cost categories and centres are synchronized as master records', () {
      final before = _workspace();
      final after = Map<String, dynamic>.from(_workspace())
        ..['costCategories'] = [
          {'id': 'cat-2', 'name': 'Channel'},
        ]
        ..['costCenters'] = [
          {'id': 'cc-3', 'categoryId': 'cat-2', 'name': 'Online'},
        ];
      appendSyncChanges(
        before: before,
        after: after,
        deviceId: 'device-1',
        changedAt: DateTime(2026, 3, 1),
      );

      final events = (after['syncEvents'] as List).cast<Map>();
      expect(
        events.map((event) => event['collection']),
        contains('costCategories'),
      );
      expect(
        events.map((event) => event['collection']),
        contains('costCenters'),
      );
    });
  });
}

Map<String, dynamic> _workspace() => {
  'business': <String, dynamic>{},
  'costCategories': [
    {'id': 'cat-1', 'name': 'Region'},
  ],
  'costCenters': [
    {'id': 'cc-1', 'categoryId': 'cat-1', 'name': 'North', 'active': true},
    {'id': 'cc-2', 'categoryId': 'cat-1', 'name': 'South', 'active': true},
    {
      'id': 'cc-inactive',
      'categoryId': 'cat-1',
      'name': 'Closed',
      'active': false,
    },
  ],
  'contacts': [
    {'id': 'buyer', 'name': 'Buyer', 'type': 'Customer', 'balance': 0},
  ],
  'products': [
    {
      'id': 'p-1',
      'name': 'Item',
      'stock': 10,
      'cost': 20,
      'price': 100,
      'tax': 0,
      'gstTreatment': 'Nil-rated',
      'unit': 'pcs',
    },
  ],
  'sales': <dynamic>[],
  'purchases': <dynamic>[],
  'expenses': <dynamic>[],
  'payments': <dynamic>[],
  'journals': <dynamic>[],
  'returns': <dynamic>[],
  'audit': <dynamic>[],
  'stockMovements': <dynamic>[],
};

TransactionResult _sale(
  Map<String, dynamic> data, {
  required List<Map<String, dynamic>> costAllocations,
}) => createTransaction(
  data,
  TransactionInput(
    kind: 'sale',
    contactId: 'buyer',
    productId: 'p-1',
    quantity: 1,
    unitPrice: 100,
    paid: 0,
    createdAt: DateTime(2026, 1, 1),
    actor: 'Owner',
    costAllocations: costAllocations,
  ),
);
