import 'dart:convert';
import 'dart:io';

import 'package:encrypt/encrypt.dart' as enc;
import 'package:flutter_test/flutter_test.dart';
import 'package:startup_app/core/audit_changes.dart';
import 'package:startup_app/core/business_store.dart';
import 'package:startup_app/core/financial_reports.dart';
import 'package:startup_app/core/foreign_exchange.dart';
import 'package:startup_app/core/transactions.dart';

import 'transaction_reliability_test.dart' show openingBooks;

void main() {
  for (final receipt in [true, false]) {
    test(
      '${receipt ? 'Customer receipt' : 'Supplier payment'} reconciles split settlements and advances after reopen',
      () async {
        final directory = await Directory.systemTemp.createTemp(
          'aangan-payments-',
        );
        addTearDown(() => directory.delete(recursive: true));
        final key = enc.Key.fromSecureRandom(32);
        var data = openingBooks();
        final party = receipt ? 'Customer' : 'Supplier';
        final direction = receipt ? 'Received' : 'Paid';
        final documents = receipt ? 'sales' : 'purchases';
        final ledger = receipt ? 'Accounts receivable' : 'Accounts payable';
        final advances = receipt ? 'Customer advances' : 'Supplier advances';
        final sign = receipt ? 1 : -1;
        final prefix = receipt ? 'INV' : 'PUR';
        List<Map> bills() => (data[documents] as List).cast<Map>();
        Map bill(int number) =>
            bills().singleWhere((row) => row['number'] == '$prefix-000$number');

        void postInvoice(int day, double price) {
          data = createTransaction(
            data,
            TransactionInput(
              kind: receipt ? 'sale' : 'purchase',
              contactId: party,
              productId: 'Tea',
              quantity: 1,
              unitPrice: price,
              paid: 0,
              createdAt: DateTime(2026, 5, day),
              actor: 'Owner',
            ),
          ).data;
        }

        Future<void> reopenWithAudit(
          Map<String, dynamic> before,
          String action,
          DateTime date,
        ) async {
          (data['audit'] as List).insert(0, {
            'action': action,
            'at': date.toIso8601String(),
            'user': 'Owner',
            'changes': summarizeAuditChanges(before, data),
          });
          await BusinessStore(directory, key).save(data);
          final loaded = await BusinessStore(directory, key).load();
          for (final field in [
            documents,
            'contacts',
            'payments',
            'journals',
            'audit',
          ]) {
            expect(loaded[field], data[field], reason: field);
          }
          expect((loaded['audit'] as List).first['changes'], isNotEmpty);
          data = loaded;
          expect(
            accountingIntegrityReport(
              data,
              through: DateTime(2026, 5, 31),
            )['warnings'],
            isEmpty,
          );
        }

        // Exercise the allocation and posting functions used by the payment form.
        Future<List<Map<String, dynamic>>> settle(
          int day,
          double amount, {
          Set<String>? selected,
        }) async {
          final before = (jsonDecode(jsonEncode(data)) as Map)
              .cast<String, dynamic>();
          final date = DateTime(2026, 5, day);
          final allocation = allocateForeignPaymentToInvoices(
            invoices: bills(),
            contactId: party,
            direction: direction,
            amount: amount,
            exchangeRate: 1,
            currency: 'INR',
            baseCurrency: 'INR',
            data: data,
            asOf: date,
            selectedInvoiceIds: selected ?? {},
            restrictToSelection: selected != null,
          );
          final allocated = allocation.allocations.fold<double>(
            0,
            (total, row) => total + (row['amount'] as num),
          );
          final contact = (data['contacts'] as List).singleWhere(
            (row) => row['id'] == party,
          );
          contact['balance'] =
              (contact['balance'] as num) -
              sign * (allocated + allocation.unallocated);
          (data['payments'] as List).insert(0, {
            'id': 'payment-$day',
            'contactId': party,
            'type': direction,
            'date': date.toIso8601String(),
            'amount': amount,
            'paymentMode': 'Bank',
            'allocations': allocation.allocations,
            'unallocated': allocation.unallocated,
          });
          (data['journals'] as List).insert(0, {
            'id': 'PAY-$day',
            'reference': 'Payment $day',
            'date': date.toIso8601String(),
            'sourceType': 'payment',
            'sourceId': 'payment-$day',
            'entries': foreignPaymentJournalEntries(
              direction: direction,
              amount: amount,
              allocated: allocated,
              unallocated: allocation.unallocated,
              realizedFxGain: allocation.realizedFxGain,
              paymentMode: 'Bank',
            ),
          });
          await reopenWithAudit(
            before,
            'Payment ${direction.toLowerCase()}',
            date,
          );
          return allocation.allocations;
        }

        void checkBalances(double due, double advance, double bank) {
          final balances = accountBalancesAsOf(data);
          expect(
            bills().fold<double>(
              0,
              (total, row) => total + baseInvoiceOutstanding(row),
            ),
            due,
          );
          expect(balances[ledger], sign * due);
          expect(balances[advances] ?? 0, -sign * advance);
          expect(balances['Bank'], sign * bank);
          expect(
            (data['contacts'] as List).singleWhere(
              (row) => row['id'] == party,
            )['balance'],
            sign * (due - advance),
          );
        }

        postInvoice(1, 100); // ₹118
        postInvoice(2, 50); // ₹59
        final split = await settle(3, 150);
        expect(split.map((row) => [row['documentId'], row['amount']]), [
          [bill(1)['id'], 118],
          [bill(2)['id'], 32],
        ]);
        expect([bill(1)['status'], bill(2)['status']], ['Paid', 'Partial']);
        checkBalances(27, 0, 150);

        final selected = await settle(4, 47, selected: {'${bill(2)['id']}'});
        expect(selected.single['amount'], 27);
        expect(bill(2)['status'], 'Paid');
        expect((data['payments'] as List).first['unallocated'], 20);
        checkBalances(0, 20, 197);

        postInvoice(5, 50);
        checkBalances(59, 20, 197);
        final before = data;
        final date = DateTime(2026, 5, 6);
        final result = applyPaymentAdvance(
          data,
          paymentId: 'payment-4',
          selectedInvoiceIds: {'${bill(3)['id']}'},
          createdAt: date,
          actor: 'Owner',
          journalId: 'apply-advance',
        );
        expect([result.applied, result.remaining], [20, 0]);
        data = result.data;
        await reopenWithAudit(before, 'Payment advance allocated', date);
        final journals = (data['journals'] as List).cast<Map>();
        final original = journals.singleWhere((row) => row['id'] == 'PAY-4');
        final reclassification = journals.singleWhere(
          (row) => row['sourceType'] == 'paymentAllocation',
        );
        expect(reclassification['sourceId'], original['sourceId']);
        expect(
          {
            for (final entry in reclassification['entries'])
              entry['account']: [entry['debit'], entry['credit']],
          },
          receipt
              ? {
                  advances: [20, 0],
                  ledger: [0, 20],
                }
              : {
                  advances: [0, 20],
                  ledger: [20, 0],
                },
        );

        // Later application must not stop the report detecting a damaged
        // original advance posting.
        final advanceEntry = (original['entries'] as List).singleWhere(
          (entry) => entry['account'] == advances,
        );
        final side = receipt ? 'credit' : 'debit';
        advanceEntry[side] = 19;
        expect(
          (accountingIntegrityReport(
                    data,
                    through: DateTime(2026, 5, 31),
                  )['warnings']
                  as List)
              .any((row) => '${row['reason']}'.contains('$advances $side')),
          isTrue,
        );
        advanceEntry[side] = 20;
        expect(bill(3)['status'], 'Partial');
        expect((data['payments'] as List).first['unallocated'], 0);
        checkBalances(39, 0, 197);

        await settle(7, 39);
        expect(bills().map((row) => row['status']), everyElement('Paid'));
        checkBalances(0, 0, 236);
      },
    );
  }
}
