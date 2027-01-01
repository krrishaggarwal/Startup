import 'dart:io';

import 'package:encrypt/encrypt.dart' as enc;
import 'package:flutter_test/flutter_test.dart';
import 'package:startup_app/core/audit_changes.dart';
import 'package:startup_app/core/business_store.dart';
import 'package:startup_app/core/financial_reports.dart';
import 'package:startup_app/core/orders.dart';
import 'package:startup_app/core/transactions.dart';

import 'transaction_reliability_test.dart' show openingBooks, document;

void main() {
  test('combined books reconcile through payment, return, cancellation, expense and restore', () async {
    var data = createTransaction(
      openingBooks(),
      document(sale: false, cash: false),
    ).data;
    data = createTransaction(data, document(sale: true, cash: false)).data;
    final sale = (data['sales'] as List).single as Map;
    final receiptDate = DateTime(2026, 5, 2).toIso8601String();
    final allocation = allocatePaymentToInvoices(
      invoices: (data['sales'] as List).cast<Map>(),
      contactId: 'Customer',
      direction: 'Received',
      amount: 200,
    );
    final customer = (data['contacts'] as List).singleWhere(
      (row) => row['id'] == 'Customer',
    );
    customer['balance'] = (customer['balance'] as num) - 200;
    (data['payments'] as List).add({
      'id': 'receipt',
      'contactId': 'Customer',
      'type': 'Received',
      'amount': 200,
      'paymentMode': 'Bank',
      'date': receiptDate,
      'allocations': allocation.allocations,
      'unallocated': 0,
    });
    (data['journals'] as List).add({
      'id': 'receipt-journal',
      'reference': 'Receipt',
      'date': receiptDate,
      'sourceType': 'payment',
      'sourceId': 'receipt',
      'entries': paymentJournalEntries(
        direction: 'Received',
        amount: 200,
        allocated: 200,
        paymentMode: 'Bank',
      ),
    });
    (data['audit'] as List).add({
      'action': 'Payment received',
      'user': 'Owner',
      'at': receiptDate,
    });
    data = createReturn(
      source: data,
      kind: 'sale',
      originalId: sale['id'] as String,
      returnedQuantities: const {'Tea': 1},
      createdAt: DateTime(2026, 5, 3),
      actor: 'Owner',
    ).data;
    data = createOrder(
      data,
      OrderInput(
        kind: 'sale',
        contactId: 'Customer',
        createdAt: DateTime(2026, 5, 3),
        expectedDate: null,
        actor: 'Owner',
        lines: const [
          TransactionLineInput(productId: 'Tea', quantity: 3, unitPrice: 100),
        ],
      ),
      id: 'open-order',
    ).data;
    data = cancelOrder(
      source: data,
      orderId: 'open-order',
      actor: 'Owner',
      cancelledAt: DateTime(2026, 5, 4),
    ).data;
    final beforeExpense = data;
    data = createExpense(
      data,
      ExpenseInput(
        category: 'Rent',
        amount: 100,
        paymentMode: 'Cash',
        createdAt: DateTime(2026, 5, 4),
        actor: 'Owner',
      ),
    ).data;
    (data['audit'] as List).add({
      'action': 'Expense recorded',
      'user': 'Owner',
      'at': '2026-05-04T00:00:00.000',
      'changes': summarizeAuditChanges(beforeExpense, data),
    });

    void reconcile(Map books) {
      final balances = accountBalancesAsOf(books);
      expect(balances['Inventory'], 970);
      expect(balances['Accounts receivable'], 390);
      expect(balances['Accounts payable'], -944);
      expect(balances['Cash'], 900);
      expect(balances['Bank'], 200);
      expect(balances['GST input CGST'], 72);
      expect(balances['GST input SGST'], 72);
      expect(balances['GST output CGST'], -45);
      expect(balances['GST output SGST'], -45);
      expect(
        profitAndLoss(
          books,
          from: DateTime(2026, 4, 1),
          through: DateTime(2026, 5, 31),
        )['netProfit'],
        170,
      );
      expect(
        trialBalanceReport(books, through: DateTime(2026, 5, 31))['difference'],
        0,
      );
      expect(
        accountingIntegrityReport(
          books,
          through: DateTime(2026, 5, 31),
        )['warnings'],
        isEmpty,
      );
      expect(
        {
          for (final product in books['products'])
            product['id']: product['stock'],
        },
        {'Tea': 17, 'Coffee': 3},
      );
      expect((books['orders'] as List).single['status'], 'Cancelled');
      expect((books['sales'] as List).single['paid'], 200);
      expect((books['sales'] as List).single['returnedAmount'], 118);
      expect(
        (books['audit'] as List).map((row) => row['action']),
        containsAll([
          'Purchase recorded',
          'Sale created',
          'Payment received',
          'Sales return recorded',
          'Order cancelled',
          'Expense recorded',
        ]),
      );
    }

    reconcile(data);
    final root = await Directory.systemTemp.createTemp('aangan-phase-one-');
    addTearDown(() => root.delete(recursive: true));
    final key = enc.Key.fromSecureRandom(32);
    final source = BusinessStore(Directory('${root.path}/live'), key);
    await source.save(data);
    reconcile(await BusinessStore(source.directory, key).load());
    final backup = File('${root.path}/backups/books.enc');
    await source.exportBackup(backup);
    final isolated = BusinessStore(Directory('${root.path}/restore'), key);
    await isolated.restoreFromBackup(backup);
    final restored = await BusinessStore(isolated.directory, key).load();
    reconcile(restored);
    for (final collection in [
      'products',
      'contacts',
      'sales',
      'purchases',
      'payments',
      'returns',
      'orders',
      'expenses',
      'journals',
      'audit',
    ]) {
      expect(restored[collection], data[collection], reason: collection);
    }
    final corrupt = File('${root.path}/backups/corrupt.enc');
    await corrupt.writeAsString('corrupt');
    await expectLater(
      isolated.restoreFromBackup(corrupt),
      throwsFormatException,
    );
    reconcile(await isolated.load());
  });
}
