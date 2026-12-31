import 'package:flutter_test/flutter_test.dart';
import 'package:startup_app/core/budgets.dart';
import 'package:startup_app/core/transactions.dart';

void main() {
  group('budgets and variance', () {
    test(
      'validates account, dates, amount, centre, and duplicate identity',
      () {
        final data = _workspace();
        final budget = buildBudget(
          data: data,
          name: 'North sales',
          account: 'Sales',
          periodStart: DateTime(2026, 1, 1),
          periodEnd: DateTime(2026, 1, 31),
          amount: 1_000,
          costCenterId: 'north',
          id: 'budget-1',
        );
        data['budgets'] = [budget];

        expect(budget['amount'], 1000.0);
        expect(
          () => buildBudget(
            data: data,
            name: 'North sales',
            account: 'Sales',
            periodStart: DateTime(2026, 1, 1),
            periodEnd: DateTime(2026, 1, 31),
            amount: 1_000,
            costCenterId: 'north',
          ),
          throwsFormatException,
        );
        expect(
          () => buildBudget(
            data: data,
            name: 'Cash budget',
            account: 'Cash',
            periodStart: DateTime(2026, 1, 1),
            periodEnd: DateTime(2026, 1, 31),
            amount: 1_000,
          ),
          throwsFormatException,
        );
      },
    );

    test('rejects duplicate budgets even when legacy records have no ID', () {
      final data = _workspace();
      data['budgets'] = [
        {
          'name': 'Cash plan',
          'account': 'Sales',
          'periodStart': '2026-01-01',
          'periodEnd': '2026-01-31',
          'amount': 1_000,
        },
      ];

      expect(
        () => buildBudget(
          data: data,
          name: 'Cash plan',
          account: 'Sales',
          periodStart: DateTime(2026, 1, 1),
          periodEnd: DateTime(2026, 1, 31),
          amount: 1_000,
        ),
        throwsFormatException,
      );
    });

    test('reports pro-rated plan and actual only for the selected centre', () {
      final data = _workspace();
      final sale = createTransaction(
        data,
        TransactionInput(
          kind: 'sale',
          contactId: 'buyer',
          productId: 'item',
          quantity: 1,
          unitPrice: 100,
          paid: 0,
          createdAt: DateTime(2026, 1, 1),
          actor: 'Owner',
          costAllocations: const [
            {'centerId': 'north', 'amount': 60},
            {'centerId': 'south', 'amount': 40},
          ],
        ),
      );
      final budget = buildBudget(
        data: data,
        name: 'North sales',
        account: 'Sales',
        periodStart: DateTime(2026, 1, 1),
        periodEnd: DateTime(2026, 1, 10),
        amount: 100,
        costCenterId: 'north',
        id: 'budget-1',
      );
      final report = budgetVarianceReport({
        ...sale.data,
        'budgets': [budget],
      }, asOf: DateTime(2026, 1, 5));

      expect(report.single['actualToDate'], 60.0);
      expect(report.single['plannedToDate'], 50.0);
      expect(report.single['favorableVariance'], 10.0);
      expect(report.single['status'], 'Ahead of plan');
    });

    test('expense overrun and future budgets receive clear statuses', () {
      final data = _workspace();
      final expense = createExpense(
        data,
        ExpenseInput(
          category: 'Rent',
          amount: 20,
          paymentMode: 'Cash',
          createdAt: DateTime(2026, 1, 1),
          actor: 'Owner',
          costAllocations: const [
            {'centerId': 'north', 'amount': 20},
          ],
        ),
      );
      final expenseBudget = buildBudget(
        data: expense.data,
        name: 'North rent',
        account: 'Expense · Rent',
        periodStart: DateTime(2026, 1, 1),
        periodEnd: DateTime(2026, 1, 10),
        amount: 100,
        costCenterId: 'north',
        id: 'budget-2',
      );
      final futureBudget = buildBudget(
        data: expense.data,
        name: 'Next year rent',
        account: 'Expense · Rent',
        periodStart: DateTime(2027, 1, 1),
        periodEnd: DateTime(2027, 12, 31),
        amount: 1_200,
        id: 'budget-3',
      );
      final report = budgetVarianceReport({
        ...expense.data,
        'budgets': [expenseBudget, futureBudget],
      }, asOf: DateTime(2026, 1, 1));

      expect(report.first['status'], 'Over budget');
      expect(report.first['favorableVariance'], -10.0);
      expect(report.last['status'], 'Not started');
      expect(report.last['actualToDate'], 0.0);
    });

    test(
      'all-centre budgets include unallocated postings; centre budgets do not',
      () {
        final data = _workspace();
        data['journals'] = [
          {
            'date': '2026-01-01T10:00:00',
            'entries': [
              {'account': 'Sales', 'debit': 0, 'credit': 50},
            ],
          },
        ];
        final all = buildBudget(
          data: data,
          name: 'All sales',
          account: 'Sales',
          periodStart: DateTime(2026, 1, 1),
          periodEnd: DateTime(2026, 1, 1),
          amount: 100,
          id: 'budget-4',
        );
        final north = buildBudget(
          data: data,
          name: 'North sales',
          account: 'Sales',
          periodStart: DateTime(2026, 1, 1),
          periodEnd: DateTime(2026, 1, 1),
          amount: 100,
          costCenterId: 'north',
          id: 'budget-5',
        );
        final report = budgetVarianceReport({
          ...data,
          'budgets': [all, north],
        }, asOf: DateTime(2026, 1, 1));

        expect(report.first['actualToDate'], 50.0);
        expect(report.last['actualToDate'], 0.0);
      },
    );

    test(
      'closed budgets include posted actuals and exclude archived history',
      () {
        final data = _workspace();
        data['journals'] = [
          {
            'date': '2026-01-08T10:00:00',
            'entries': [
              {'account': 'Expense · Rent', 'debit': 120, 'credit': 0},
            ],
          },
          {
            'date': '2026-01-09T10:00:00',
            'legacyImported': true,
            'entries': [
              {'account': 'Expense · Rent', 'debit': 500, 'credit': 0},
            ],
          },
        ];
        final budget = buildBudget(
          data: data,
          name: 'January rent',
          account: 'Expense · Rent',
          periodStart: DateTime(2026, 1, 1),
          periodEnd: DateTime(2026, 1, 10),
          amount: 100,
          id: 'rent-budget',
        );

        final report = budgetVarianceReport({
          ...data,
          'budgets': [budget],
        }, asOf: DateTime(2026, 1, 11));

        expect(report.single['actualToDate'], 120.0);
        expect(report.single['favorableVariance'], -20.0);
        expect(report.single['status'], 'Closed · over budget');
      },
    );

    test('invalid centre references stay visible for review', () {
      final data = _workspace();
      final budget = buildBudget(
        data: data,
        name: 'North sales',
        account: 'Sales',
        periodStart: DateTime(2026, 1, 1),
        periodEnd: DateTime(2026, 1, 31),
        amount: 100,
        costCenterId: 'north',
        id: 'north-budget',
      )..['costCenterId'] = 'missing-centre';

      final report = budgetVarianceReport({
        ...data,
        'budgets': [budget],
      }, asOf: DateTime(2026, 1, 15));

      expect(report.single['status'], 'Needs review');
      expect(
        report.single['costCenter'],
        'Unavailable centre (missing-centre)',
      );
      expect(report.single['actualToDate'], 0.0);
    });
  });
}

Map<String, dynamic> _workspace() => {
  'business': <String, dynamic>{},
  'costCategories': [
    {'id': 'region', 'name': 'Region'},
  ],
  'costCenters': [
    {'id': 'north', 'categoryId': 'region', 'name': 'North'},
    {'id': 'south', 'categoryId': 'region', 'name': 'South'},
  ],
  'contacts': [
    {'id': 'buyer', 'name': 'Buyer', 'type': 'Customer', 'balance': 0},
  ],
  'products': [
    {
      'id': 'item',
      'name': 'Item',
      'stock': 10,
      'cost': 10,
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
