import 'package:startup_app/core/foreign_exchange_revaluation.dart';

import 'dart:convert';
import 'dart:io';

import 'package:encrypt/encrypt.dart' as enc;
import 'package:flutter_test/flutter_test.dart';
import 'package:startup_app/core/business_store.dart';
import 'package:startup_app/core/financial_reports.dart';
import 'package:startup_app/core/transactions.dart';

import 'transaction_reliability_test.dart' show openingBooks;

void main() {
  for (final sale in [true, false]) {
    for (final quantity in [1.0, 2.0]) {
      test(
        'return credit settles foreign invoice with saved rates, sale=$sale, quantity=$quantity',
        () async {
          final party = sale ? 'Customer' : 'Supplier';
          final kind = sale ? 'sale' : 'purchase';
          final documents = sale ? 'sales' : 'purchases';
          var data = createTransaction(
            openingBooks(),
            TransactionInput(
              kind: kind,
              contactId: party,
              productId: 'Tea',
              quantity: 2,
              unitPrice: 100,
              paid: 236,
              paymentMode: 'Bank',
              createdAt: DateTime(2026, 5, 1),
              actor: 'Owner',
            ),
          ).data;
          final original = (data[documents] as List).first as Map;
          data = createReturn(
            source: data,
            kind: kind,
            originalId: original['id'] as String,
            returnedQuantities: const {'Tea': 1},
            createdAt: DateTime(2026, 5, 2),
            actor: 'Owner',
          ).data;
          final returnId = '${(data['returns'] as List).single['id']}';
          (data['products'] as List).first['tax'] = 0;
          (data['products'] as List).first['gstTreatment'] = 'Nil-rated';
          data = createTransaction(
            data,
            TransactionInput(
              kind: kind,
              contactId: party,
              productId: 'Tea',
              quantity: quantity,
              unitPrice: 1,
              paid: 0,
              currencyCode: 'USD',
              exchangeRate: 80,
              createdAt: DateTime(2026, 5, 3),
              actor: 'Owner',
            ),
          ).data;
          final invoiceId = '${(data[documents] as List).first['id']}';
          final before = jsonEncode(data);
          expect(
            () => consumeReturnCredit(
              data,
              returnId: returnId,
              operationId: 'missing-rate',
              amount: 100,
              invoiceId: invoiceId,
              createdAt: DateTime(2026, 5, 6),
              actor: 'Owner',
            ),
            throwsFormatException,
          );
          expect(jsonEncode(data), before);
          data['settings'] = {
            'exchangeRates': [
              {'currency': 'USD', 'rate': 100.0, 'effectiveDate': '2026-05-05'},
            ],
          };
          final bank = accountBalancesAsOf(data)['Bank'];
          final used = consumeReturnCredit(
            data,
            returnId: returnId,
            operationId: 'fx-apply',
            amount: 100,
            invoiceId: invoiceId,
            createdAt: DateTime(2026, 5, 6),
            actor: 'Owner',
          );
          expect(availableReturnCredit(used, returnId), 18);
          final invoice = (used[documents] as List).first;
          expect(
            [invoice['paid'], invoice['foreignPaid'], invoice['status']],
            [80, 1, quantity == 1 ? 'Paid' : 'Partial'],
          );
          final balances = accountBalancesAsOf(used);
          expect(balances['Bank'], bank);
          expect(
            trialBalanceReport(
              used,
              through: DateTime(2026, 5, 31),
            )['difference'],
            0,
          );
          expect(
            balances[sale ? 'Accounts receivable' : 'Accounts payable'],
            (quantity - 1) * (sale ? 80 : -80),
          );
          expect(
            balances[sale ? 'Foreign exchange gain' : 'Foreign exchange loss'],
            sale ? -20 : 20,
          );
          expect(
            (used['contacts'] as List).singleWhere(
              (row) => row['id'] == party,
            )['balance'],
            sale ? -18 + (quantity - 1) * 80 : 18 - (quantity - 1) * 80,
          );
          (used['settings'] as Map)['exchangeRates'].add({
            'currency': 'USD',
            'rate': 90.0,
            'effectiveDate': '2026-05-04',
          });
          final revalued = postForeignCurrencyRevaluation(
            source: used,
            asOf: DateTime(2026, 5, 4),
            actor: 'Owner',
          ).data;
          final restated = (revalued[documents] as List).first;
          expect(restated['paid'], 90);
          expect(restated['foreignPaid'], 1);
          expect(availableReturnCredit(revalued, returnId), 18);
          expect(
            trialBalanceReport(
              revalued,
              through: DateTime(2026, 5, 31),
            )['difference'],
            0,
          );
          final directory = await Directory.systemTemp.createTemp(
            'aangan-return-fx-',
          );
          addTearDown(() => directory.delete(recursive: true));
          final key = enc.Key.fromSecureRandom(32);
          await BusinessStore(directory, key).save(used);
          final loaded = await BusinessStore(directory, key).load();
          expect(loaded['journals'], used['journals']);
          expect(loaded[documents], used[documents]);
          expect(availableReturnCredit(loaded, returnId), 18);
        },
      );
    }
  }
}
