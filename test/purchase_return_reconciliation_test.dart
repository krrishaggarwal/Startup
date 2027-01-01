import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:startup_app/core/financial_reports.dart';
import 'package:startup_app/core/transactions.dart';

import 'transaction_reliability_test.dart' show openingBooks;

void main() {
  for (final (openingCost, carrying, variance, inventory) in [
    (40.0, 50.0, -50.0, 550.0),
    (100.0, 100.0, 0.0, 1100.0),
    (200.0, 183.33, 83.33, 2016.67),
  ]) {
    test(
      'purchase return reconciliation honors saved variance, opening cost=$openingCost',
      () {
        final source = openingBooks();
        (source['products'] as List).first['cost'] = openingCost;
        (source['journals'] as List).first['entries'] = [
          {'account': 'Inventory', 'debit': openingCost * 10, 'credit': 0},
          {'account': 'Cash', 'debit': 1000, 'credit': 0},
          {'account': 'Capital', 'debit': 0, 'credit': openingCost * 10 + 1000},
        ];
        final purchased = createTransaction(
          source,
          TransactionInput(
            kind: 'purchase',
            contactId: 'Supplier',
            productId: 'Tea',
            quantity: 2,
            unitPrice: 100,
            paid: 0,
            createdAt: DateTime(2026, 5, 1),
            actor: 'Owner',
          ),
        ).data;
        final returned = createReturn(
          source: purchased,
          kind: 'purchase',
          originalId: '${(purchased['purchases'] as List).single['id']}',
          returnedQuantities: const {'Tea': 1},
          createdAt: DateTime(2026, 5, 2),
          actor: 'Owner',
        ).data;
        final saved = jsonEncode(returned);
        final balances = accountBalancesAsOf(returned);
        expect(balances['Inventory'], inventory);
        final returnJournal = (returned['journals'] as List).first;
        expect(
          (returnJournal['entries'] as List).singleWhere(
            (entry) => entry['account'] == 'Inventory',
          )['credit'],
          carrying,
        );
        expect(balances['Purchase price variance'] ?? 0, variance);
        expect(balances['Accounts payable'], -118);
        expect(
          accountingIntegrityReport(
            returned,
            through: DateTime(2026, 5, 31),
          )['warnings'],
          isEmpty,
        );
        expect(jsonEncode(returned), saved);

        final journal = (returned['journals'] as List).first as Map;
        final inventoryEntry = (journal['entries'] as List).singleWhere(
          (entry) => entry['account'] == 'Inventory',
        );
        inventoryEntry['credit'] = (inventoryEntry['credit'] as num) + 1;
        expect(
          accountingIntegrityReport(
            returned,
            through: DateTime(2026, 5, 31),
          )['warnings'],
          isNotEmpty,
        );
      },
    );
  }
}
