import 'dart:convert';

import 'package:startup_app/core/sync.dart';

import 'dart:io';

import 'package:encrypt/encrypt.dart' as enc;
import 'package:startup_app/core/business_store.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:startup_app/core/financial_reports.dart';
import 'package:startup_app/core/foreign_exchange.dart';
import 'package:startup_app/core/transactions.dart';

import 'transaction_reliability_test.dart' show openingBooks;

void main() {
  for (final sale in [true, false]) {
    test(
      '${sale ? 'Sales' : 'Purchase'} return preserves a partly settled document and records excess credit',
      () async {
        final party = sale ? 'Customer' : 'Supplier';
        final kind = sale ? 'sale' : 'purchase';
        final key = sale ? 'sales' : 'purchases';
        final posted = createTransaction(
          openingBooks(),
          TransactionInput(
            kind: kind,
            contactId: party,
            productId: 'Tea',
            quantity: 2,
            unitPrice: 100,
            paid: 177,
            paymentMode: 'Bank',
            actor: 'Owner',
            createdAt: DateTime(2026, 5, 1),
          ),
        ).data;
        final original = (posted[key] as List).single as Map;
        final returnResult = createReturn(
          source: posted,
          kind: kind,
          originalId: original['id'] as String,
          returnedQuantities: const {'Tea': 1},
          actor: 'Owner',
          createdAt: DateTime(2026, 5, 2),
        );
        expect(returnResult.total, 118);
        expect(returnResult.tax, 18);
        final returned = returnResult.data;
        final updated = (returned[key] as List).single as Map;
        expect(
          [updated['id'], updated['amount'], updated['paid']],
          [original['id'], 236, 177],
        );
        expect(baseInvoiceOutstanding(updated), 0);
        final ledger = accountBalancesAsOf(returned);
        expect(ledger[sale ? 'Accounts receivable' : 'Accounts payable'], 0);
        expect(
          ledger[sale ? 'Customer advances' : 'Supplier advances'],
          sale ? -59 : 59,
        );
        expect(ledger['Inventory'], sale ? 360 : 550);
        expect((returned['products'] as List).first['stock'], sale ? 9 : 11);
        expect(
          ledger[sale ? 'GST output CGST' : 'GST input CGST'],
          sale ? -9 : 9,
        );
        expect(
          ledger[sale ? 'GST output SGST' : 'GST input SGST'],
          sale ? -9 : 9,
        );
        expect(ledger['Bank'], sale ? 177 : -177);
        expect(
          (returned['audit'] as List).first['action'],
          sale ? 'Sales return recorded' : 'Purchase return recorded',
        );

        expect(
          availableReturnCredit(
            returned,
            '${(returned['returns'] as List).single['id']}',
          ),
          59,
        );
        final returnId = '${(returned['returns'] as List).single['id']}';
        final fullRefund = consumeReturnCredit(
          returned,
          returnId: returnId,
          operationId: 'full-refund',
          amount: 59,
          createdAt: DateTime(2026, 5, 3),
          actor: 'Owner',
        );
        expect(availableReturnCredit(fullRefund, returnId), 0);
        final fullReturn = createReturn(
          source: returned,
          kind: kind,
          originalId: original['id'] as String,
          returnedQuantities: const {'Tea': 1},
          actor: 'Owner',
          createdAt: DateTime(2026, 5, 3),
        ).data;
        expect((fullReturn[key] as List).single['status'], 'Returned');
        expect((fullReturn['returns'] as List), hasLength(2));
        expect(
          () => createReturn(
            source: fullReturn,
            kind: kind,
            originalId: original['id'] as String,
            returnedQuantities: const {'Tea': 1},
            actor: 'Owner',
            createdAt: DateTime(2026, 5, 4),
          ),
          throwsFormatException,
        );
        var used = consumeReturnCredit(
          returned,
          returnId: returnId,
          operationId: 'refund-1',
          amount: 10,
          createdAt: DateTime(2026, 5, 3),
          actor: 'Owner',
        );
        expect(availableReturnCredit(used, returnId), 49);
        expect(accountBalancesAsOf(used)['Bank'], sale ? 167 : -167);
        expect(
          () => consumeReturnCredit(
            used,
            returnId: returnId,
            operationId: 'refund-1',
            amount: 10,
            createdAt: DateTime(2026, 5, 3),
            actor: 'Owner',
          ),
          throwsFormatException,
        );
        expect(
          () => consumeReturnCredit(
            used,
            returnId: returnId,
            operationId: 'over',
            amount: 50,
            createdAt: DateTime(2026, 5, 3),
            actor: 'Owner',
          ),
          throwsFormatException,
        );
        used = createTransaction(
          used,
          TransactionInput(
            kind: kind,
            contactId: party,
            productId: 'Tea',
            quantity: 1,
            unitPrice: 100,
            paid: 0,
            createdAt: DateTime(2026, 5, 4),
            actor: 'Owner',
          ),
        ).data;
        final target = '${(used[key] as List).first['id']}';
        final fullyApplied = consumeReturnCredit(
          used,
          returnId: returnId,
          operationId: 'full-apply',
          amount: 49,
          invoiceId: target,
          createdAt: DateTime(2026, 5, 5),
          actor: 'Owner',
        );
        expect(availableReturnCredit(fullyApplied, returnId), 0);
        expect(
          baseInvoiceOutstanding((fullyApplied[key] as List).first as Map),
          69,
        );
        used = consumeReturnCredit(
          used,
          returnId: returnId,
          operationId: 'apply-1',
          amount: 20,
          invoiceId: target,
          createdAt: DateTime(2026, 5, 5),
          actor: 'Owner',
        );
        expect(availableReturnCredit(used, returnId), 29);
        expect(baseInvoiceOutstanding((used[key] as List).first as Map), 98);
        used = consumeReturnCredit(
          used,
          returnId: returnId,
          operationId: 'refund-2',
          amount: 29,
          createdAt: DateTime(2026, 5, 6),
          actor: 'Owner',
        );
        expect(availableReturnCredit(used, returnId), 0);
        final local = consumeReturnCredit(
          returned,
          returnId: returnId,
          operationId: 'local',
          amount: 40,
          createdAt: DateTime(2026, 5, 7),
          actor: 'Owner',
        );
        final remote = consumeReturnCredit(
          returned,
          returnId: returnId,
          operationId: 'remote',
          amount: 40,
          createdAt: DateTime(2026, 5, 7),
          actor: 'Owner',
        );
        appendSyncChanges(
          before: returned,
          after: remote,
          deviceId: 'remote',
          changedAt: DateTime(2026, 5, 7),
        );
        final snapshot = jsonEncode(local);
        expect(
          () => mergeSyncEvents(
            source: local,
            incoming: (remote['syncEvents'] as List)
                .cast<Map>()
                .map((row) => Map<String, dynamic>.from(row))
                .toList(),
          ),
          throwsFormatException,
        );
        expect(jsonEncode(local), snapshot);
        final directory = await Directory.systemTemp.createTemp(
          'return-credit-',
        );
        addTearDown(() => directory.delete(recursive: true));
        final encryptionKey = enc.Key.fromSecureRandom(32);
        await BusinessStore(directory, encryptionKey).save(used);
        final loaded = await BusinessStore(directory, encryptionKey).load();
        expect(availableReturnCredit(loaded, returnId), 0);
        expect(loaded['journals'], used['journals']);
        expect(loaded['audit'], used['audit']);
        expect(loaded['payments'], returned['payments']);
        expect(accountBalancesAsOf(loaded)['Bank'], sale ? 138 : -138);
        // The return credit is in the ledger and party balance. The existing
        // payment allocation action has no unallocated payment to apply.
        expect(
          (returned['contacts'] as List).singleWhere(
            (row) => row['id'] == party,
          )['balance'],
          sale ? -59 : 59,
        );
        expect(
          (returned['payments'] as List).where(
            (row) => (row['unallocated'] as num? ?? 0) > 0,
          ),
          isEmpty,
        );
      },
    );
  }
}
