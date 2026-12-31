import 'dart:convert';
import 'dart:io';

import 'package:encrypt/encrypt.dart' as enc;
import 'package:flutter_test/flutter_test.dart';
import 'package:startup_app/core/business_store.dart';
import 'package:startup_app/core/financial_reports.dart';
import 'package:startup_app/core/transactions.dart';

import 'transaction_reliability_test.dart' show openingBooks;

void main() {
  test('expenses reconcile modes, categories, allocations and recovery after failed save', () async {
    final directory = await Directory.systemTemp.createTemp('aangan-expenses-');
    addTearDown(() => directory.delete(recursive: true));
    final key = enc.Key.fromSecureRandom(32);
    final store = BusinessStore(directory, key);
    var data = openingBooks();
    data['costCategories'] = [
      {'id': 'region', 'name': 'Region', 'active': true},
    ];
    data['costCenters'] = [
      {'id': 'north', 'name': 'North', 'categoryId': 'region', 'active': true},
      {'id': 'south', 'name': 'South', 'categoryId': 'region', 'active': true},
    ];
    await store.save(data);
    for (final mode in ['Cash', 'Bank', 'UPI']) {
      final before = jsonEncode(data);
      final draft = createExpense(
        data,
        ExpenseInput(
          category: 'Rent',
          amount: 100,
          paymentMode: mode,
          createdAt: DateTime(2026, 5, 1),
          actor: 'Owner',
          costAllocations: const [
            {'centerId': 'north', 'amount': 60},
            {'centerId': 'south', 'amount': 40},
          ],
        ),
      ).data;
      expect(jsonEncode(data), before);
      if (mode == 'Cash') {
        // A directory at the manifest staging path simulates a write failure.
        final obstruction = Directory(store.tempFile.path);
        await obstruction.create();
        await expectLater(
          store.save(draft),
          throwsA(isA<FileSystemException>()),
        );
        expect(
          (await BusinessStore(directory, key).load())['expenses'],
          isEmpty,
        );
        await obstruction.delete();
      }
      await store.save(draft);
      data = await BusinessStore(directory, key).load();
    }
    final balances = accountBalancesAsOf(data);
    expect(balances['Cash'], 900);
    expect(balances['Bank'], -200);
    expect(balances['Expense · Rent'], 300);
    expect(
      profitAndLoss(
        data,
        from: DateTime(2026, 5, 1),
        through: DateTime(2026, 5, 31),
      )['netProfit'],
      -300,
    );
    final report = costCenterProfitAndLoss(
      data,
      from: DateTime(2026, 5, 1),
      through: DateTime(2026, 5, 31),
    );
    expect(
      {for (final row in report) row['centerId']: row['expenses']},
      {'north': 180, 'south': 120},
    );
    expect(
      accountingIntegrityReport(
        data,
        through: DateTime(2026, 5, 31),
      )['warnings'],
      isEmpty,
    );

    for (final amount in [0.0, -1.0, double.nan, double.infinity, 0.001]) {
      final before = jsonEncode(data);
      expect(
        () => createExpense(
          data,
          ExpenseInput(
            category: 'Rent',
            amount: amount,
            paymentMode: 'Cash',
            createdAt: DateTime(2026, 5, 1),
            actor: 'Owner',
          ),
        ),
        throwsFormatException,
      );
      expect(jsonEncode(data), before);
    }
    for (final category in [
      'Rent',
      'Salary',
      'Electricity',
      'Transport',
      'Marketing',
      'Other',
    ]) {
      expect(
        createExpense(
          data,
          ExpenseInput(
            category: category,
            amount: 1,
            paymentMode: 'Bank',
            createdAt: DateTime(2026, 5, 1),
            actor: 'Owner',
          ),
        ).category,
        category,
      );
    }
    expect(
      () => createExpense(
        data,
        ExpenseInput(
          category: 'Invalid',
          amount: 1,
          paymentMode: 'Cash',
          createdAt: DateTime(2026, 5, 1),
          actor: 'Owner',
        ),
      ),
      throwsFormatException,
    );
    expect(
      () => createExpense(
        data,
        ExpenseInput(
          category: 'Rent',
          amount: 1,
          paymentMode: 'Credit',
          createdAt: DateTime(2026, 5, 1),
          actor: 'Owner',
        ),
      ),
      throwsFormatException,
    );
  });
}
