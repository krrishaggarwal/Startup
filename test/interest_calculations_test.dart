import 'package:flutter_test/flutter_test.dart';
import 'package:startup_app/core/interest_calculations.dart';
import 'package:startup_app/core/sync.dart';
import 'package:startup_app/core/transactions.dart';

void main() {
  group('bill-wise interest calculations', () {
    test(
      'calculates simple annual interest on the remaining overdue amount',
      () {
        final data = {
          'contacts': [
            {
              'id': 'customer-1',
              'name': 'Customer One',
              'type': 'Customer',
              'interestSettings': {
                'enabled': true,
                'annualRate': 12,
                'graceDays': 2,
                'dayBasis': 365,
                'calculateFrom': 'Due date',
              },
            },
          ],
          'sales': [
            {
              'id': 'sale-1',
              'number': 'INV-1',
              'contactId': 'customer-1',
              'date': '2026-01-01T10:00:00',
              'dueDate': '2026-01-31T10:00:00',
              'amount': 1000,
              'returnedAmount': 100,
              'paid': 200,
            },
          ],
          'purchases': <dynamic>[],
        };

        final rows = interestCalculationRows(data, asOf: DateTime(2026, 2, 10));

        expect(rows, hasLength(1));
        expect(rows.single['principal'], 700);
        expect(rows.single['days'], 8);
        expect(rows.single['interest'], 1.84);
        expect(totalCalculatedInterest(rows), 1.84);
      },
    );

    test(
      'uses invoice date when selected and applies the configured day basis',
      () {
        final data = {
          'contacts': [
            {
              'id': 'customer-1',
              'name': 'Customer One',
              'type': 'Customer',
              'interestSettings': {
                'enabled': true,
                'annualRate': 36,
                'graceDays': 0,
                'dayBasis': 360,
                'calculateFrom': 'Invoice date',
              },
            },
          ],
          'sales': [
            {
              'id': 'sale-1',
              'contactId': 'customer-1',
              'date': '2026-02-01T12:00:00',
              'dueDate': '2026-02-20T12:00:00',
              'amount': 1000,
              'paid': 0,
            },
          ],
          'purchases': <dynamic>[],
        };

        final rows = interestCalculationRows(data, asOf: DateTime(2026, 2, 10));

        expect(rows.single['days'], 9);
        expect(rows.single['interest'], 9);
      },
    );

    test('recalculates bill interest around dated partial payments', () {
      final data = {
        'contacts': [
          {
            'id': 'customer-1',
            'name': 'Customer One',
            'type': 'Customer',
            'interestSettings': {
              'enabled': true,
              'annualRate': 36,
              'graceDays': 0,
              'dayBasis': 360,
            },
          },
        ],
        'sales': [
          {
            'id': 'sale-1',
            'number': 'INV-1',
            'contactId': 'customer-1',
            'date': '2025-12-01',
            'dueDate': '2026-01-01',
            'amount': 1000,
            'paid': 1000,
          },
        ],
        'purchases': <dynamic>[],
        'payments': [
          {
            'contactId': 'customer-1',
            'type': 'Received',
            'date': '2026-01-06',
            'allocations': [
              {'documentId': 'sale-1', 'amount': 400},
            ],
          },
          {
            'contactId': 'customer-1',
            'type': 'Received',
            'date': '2026-01-11',
            'allocations': [
              {'documentId': 'sale-1', 'amount': 600},
            ],
          },
        ],
        'returns': <dynamic>[],
      };

      final rows = interestCalculationRows(data, asOf: DateTime(2026, 1, 10));

      expect(rows.single['principal'], 600);
      expect(rows.single['days'], 9);
      expect(rows.single['interest'], 7);
      expect(rows.single['historyComplete'], isTrue);
    });

    test('reduces the bill principal from the dated return', () {
      final data = {
        'contacts': [
          {
            'id': 'customer-1',
            'name': 'Customer One',
            'type': 'Customer',
            'interestSettings': {
              'enabled': true,
              'annualRate': 36,
              'graceDays': 0,
              'dayBasis': 360,
            },
          },
        ],
        'sales': [
          {
            'id': 'sale-1',
            'number': 'INV-1',
            'contactId': 'customer-1',
            'date': '2025-12-01',
            'dueDate': '2026-01-01',
            'amount': 1000,
            'returnedAmount': 400,
            'paid': 0,
          },
        ],
        'purchases': <dynamic>[],
        'payments': <dynamic>[],
        'returns': [
          {'originalId': 'sale-1', 'date': '2026-01-06', 'amount': 400},
        ],
      };

      final rows = interestCalculationRows(data, asOf: DateTime(2026, 1, 10));

      expect(rows.single['principal'], 600);
      expect(rows.single['days'], 9);
      expect(rows.single['interest'], 7);
      expect(rows.single['historyComplete'], isTrue);
    });

    test('calculates supplier dues and excludes settled, archived and disabled data', () {
      final data = {
        'contacts': [
          {
            'id': 'supplier-1',
            'name': 'Supplier One',
            'type': 'Supplier',
            'interestSettings': {
              'enabled': true,
              'annualRate': 18,
              'graceDays': 0,
              'dayBasis': 365,
            },
          },
          {
            'id': 'supplier-2',
            'name': 'Disabled Supplier',
            'type': 'Supplier',
            'interestSettings': {'enabled': false, 'annualRate': 18},
          },
        ],
        'sales': <dynamic>[],
        'purchases': [
          {
            'id': 'purchase-open',
            'contactId': 'supplier-1',
            'date': '2026-01-01',
            'dueDate': '2026-01-01',
            'amount': 1000,
            'paid': 500,
          },
          {
            'id': 'purchase-settled',
            'contactId': 'supplier-1',
            'date': '2026-01-01',
            'dueDate': '2026-01-01',
            'amount': 1000,
            'paid': 1000,
          },
          {
            'id': 'purchase-history',
            'contactId': 'supplier-1',
            'legacyImported': true,
            'date': '2026-01-01',
            'dueDate': '2026-01-01',
            'amount': 1000,
            'paid': 0,
          },
          {
            'id': 'purchase-disabled',
            'contactId': 'supplier-2',
            'date': '2026-01-01',
            'dueDate': '2026-01-01',
            'amount': 1000,
            'paid': 0,
          },
        ],
      };

      final rows = interestCalculationRows(data, asOf: DateTime(2026, 1, 11));

      expect(rows, hasLength(1));
      expect(rows.single['contactType'], 'Supplier');
      expect(rows.single['documentId'], 'purchase-open');
      expect(rows.single['principal'], 500);
      expect(rows.single['days'], 10);
      expect(rows.single['interest'], 2.47);
    });

    test('does not calculate interest before the start date or when terms are invalid', () {
      final data = {
        'contacts': [
          {
            'id': 'customer-1',
            'name': 'Customer One',
            'type': 'Customer',
            'interestSettings': {
              'enabled': true,
              'annualRate': 12,
              'graceDays': 10,
              'dayBasis': 365,
            },
          },
          {
            'id': 'customer-invalid',
            'name': 'Invalid Terms',
            'type': 'Customer',
            'interestSettings': {
              'enabled': true,
              'annualRate': 12,
              'graceDays': 0,
              'dayBasis': 300,
            },
          },
        ],
        'sales': [
          {
            'id': 'sale-1',
            'contactId': 'customer-1',
            'date': '2026-01-01',
            'dueDate': '2026-01-01',
            'amount': 1000,
            'paid': 0,
          },
          {
            'id': 'sale-invalid',
            'contactId': 'customer-invalid',
            'date': '2026-01-01',
            'dueDate': '2026-01-01',
            'amount': 1000,
            'paid': 0,
          },
        ],
        'purchases': <dynamic>[],
      };

      final rows = interestCalculationRows(data, asOf: DateTime(2026, 1, 10));

      expect(rows, hasLength(1));
      expect(rows.single['documentId'], 'sale-1');
      expect(rows.single['days'], 0);
      expect(rows.single['interest'], 0);
    });

    test('applies effective-date rate changes to the correct days', () {
      final data = {
        'contacts': [
          {
            'id': 'customer-1',
            'name': 'Customer One',
            'type': 'Customer',
            'interestSettings': {
              'enabled': true,
              'annualRate': 36,
              'ratePeriods': [
                {'from': '2026-01-06', 'annualRate': 18},
              ],
              'graceDays': 0,
              'dayBasis': 360,
            },
          },
        ],
        'sales': [
          {
            'id': 'sale-1',
            'contactId': 'customer-1',
            'date': '2026-01-01',
            'dueDate': '2026-01-01',
            'amount': 1000,
            'paid': 0,
          },
        ],
        'purchases': <dynamic>[],
      };

      final row = interestCalculationRows(
        data,
        asOf: DateTime(2026, 1, 10),
      ).single;

      expect(row['days'], 9);
      expect(row['annualRate'], 18);
      expect(row['interest'], 6.5);
    });

    test('parses and validates rate schedules', () {
      expect(parseInterestRatePeriods('2026-04-01=15; 2026-01-01=12'), [
        {'from': '2026-01-01', 'annualRate': 12.0},
        {'from': '2026-04-01', 'annualRate': 15.0},
      ]);
      expect(
        interestRatePeriodsText([
          {'from': '2026-04-01', 'annualRate': 15},
          {'from': '2026-01-01', 'annualRate': 12},
        ]),
        '2026-01-01=12.0; 2026-04-01=15.0',
      );
      expect(
        () => parseInterestRatePeriods('2026-02-30=12'),
        throwsFormatException,
      );
      expect(
        () => parseInterestRatePeriods('2026-01-01=12; 2026-01-01=15'),
        throwsFormatException,
      );
      expect(
        () => parseInterestRatePeriods('2026-01-01=1001'),
        throwsFormatException,
      );
    });

    test('records a customer charge once and settles it through payment allocation', () {
      final source = {
        'contacts': [
          {
            'id': 'customer-1',
            'name': 'Customer One',
            'type': 'Customer',
            'balance': 0.0,
            'interestSettings': {
              'enabled': true,
              'annualRate': 36,
              'graceDays': 0,
              'dayBasis': 360,
            },
          },
        ],
        'sales': [
          {
            'id': 'sale-1',
            'number': 'INV-1',
            'contactId': 'customer-1',
            'date': '2026-01-01',
            'dueDate': '2026-01-01',
            'amount': 1000,
            'paid': 0,
          },
        ],
        'purchases': <dynamic>[],
      };
      final recorded = recordInterestCharge(
        source,
        documentId: 'sale-1',
        createdAt: DateTime(2026, 1, 10),
        actor: 'Owner',
        id: 'charge-1',
        number: 'INT-1',
      );
      final charge = (recorded.data['interestCharges'] as List).single as Map;
      final contact = (recorded.data['contacts'] as List).single as Map;
      final journal = (recorded.data['journals'] as List).single as Map;
      final entries = (journal['entries'] as List).cast<Map>();
      expect(recorded.amount, 9);
      expect(contact['balance'], 9);
      expect(
        entries.fold<double>(0, (sum, entry) => sum + (entry['debit'] as num)),
        9,
      );
      expect(
        entries.fold<double>(0, (sum, entry) => sum + (entry['credit'] as num)),
        9,
      );
      expect(
        interestCalculationRows(
          recorded.data,
          asOf: DateTime(2026, 1, 10),
        ).single['unpostedInterest'],
        0,
      );
      expect(
        () => recordInterestCharge(
          recorded.data,
          documentId: 'sale-1',
          createdAt: DateTime(2026, 1, 10),
          actor: 'Owner',
          id: 'charge-2',
          number: 'INT-2',
        ),
        throwsFormatException,
      );

      final withPayment = <String, dynamic>{
        ...recorded.data,
        'payments': [
          {
            'id': 'payment-1',
            'contactId': 'customer-1',
            'type': 'Received',
            'date': '2026-01-11',
            'amount': 5.0,
            'unallocated': 5.0,
            'allocations': <dynamic>[],
          },
        ],
      };
      final settled = applyPaymentAdvance(
        withPayment,
        paymentId: 'payment-1',
        selectedInvoiceIds: {'${charge['id']}'},
        createdAt: DateTime(2026, 1, 11),
        actor: 'Owner',
        journalId: 'alloc-1',
      );
      final settledCharge =
          (settled.data['interestCharges'] as List).single as Map;
      final savedPayment = (settled.data['payments'] as List).single as Map;
      expect(settled.applied, 5);
      expect(settledCharge['paid'], 5);
      expect(settledCharge['status'], 'Partial');
      expect(
        (savedPayment['allocations'] as List).single['documentId'],
        'charge-1',
      );
    });

    test('records supplier interest as payable and interest expense', () {
      final source = {
        'contacts': [
          {
            'id': 'supplier-1',
            'name': 'Supplier One',
            'type': 'Supplier',
            'balance': 0.0,
            'interestSettings': {
              'enabled': true,
              'annualRate': 36,
              'graceDays': 0,
              'dayBasis': 360,
            },
          },
        ],
        'sales': <dynamic>[],
        'purchases': [
          {
            'id': 'purchase-1',
            'number': 'PUR-1',
            'contactId': 'supplier-1',
            'date': '2026-01-01',
            'dueDate': '2026-01-01',
            'amount': 1000,
            'paid': 0,
          },
        ],
      };

      final recorded = recordInterestCharge(
        source,
        documentId: 'purchase-1',
        createdAt: DateTime(2026, 1, 10),
        actor: 'Owner',
        id: 'charge-1',
        number: 'INT-1',
      );

      final contact = (recorded.data['contacts'] as List).single as Map;
      final journal = (recorded.data['journals'] as List).single as Map;
      expect(recorded.amount, 9);
      expect(contact['balance'], -9);
      expect((journal['entries'] as List).first['account'], 'Interest expense');
      expect((journal['entries'] as List).last['account'], 'Accounts payable');
    });

    test('calculates account interest over dated debit balance changes', () {
      final source = {
        'settings': <String, dynamic>{},
        'journals': [
          {
            'id': 'opening-bank',
            'date': '2026-01-01',
            'entries': [
              {'account': 'Bank', 'debit': 1000, 'credit': 0},
            ],
          },
          {
            'id': 'bank-withdrawal',
            'date': '2026-01-06',
            'entries': [
              {'account': 'Bank', 'debit': 0, 'credit': 500},
            ],
          },
        ],
      };
      final configured = saveLedgerInterestRule(
        source,
        id: 'bank-rule',
        values: {
          'account': 'Bank',
          'annualRate': 36,
          'ratePeriods': '2026-01-06=18',
          'balanceType': 'Debit',
          'dayBasis': 360,
          'startDate': '2026-01-01',
          'includeImportedHistory': false,
          'compound': false,
        },
      );

      final row = ledgerInterestRows(
        configured,
        asOf: DateTime(2026, 1, 10),
      ).single;

      expect(row['balance'], 500);
      expect(row['days'], 10);
      expect(row['interest'], 6.25);
      expect(row['annualRate'], 18);
    });

    test(
      'posts account interest once and continues from the saved balance date',
      () {
        final source = {
          'settings': <String, dynamic>{},
          'journals': [
            {
              'id': 'opening-bank',
              'date': '2026-01-01',
              'entries': [
                {'account': 'Bank', 'debit': 1000, 'credit': 0},
              ],
            },
          ],
        };
        final configured = saveLedgerInterestRule(
          source,
          id: 'bank-rule',
          values: {
            'account': 'Bank',
            'annualRate': 36,
            'balanceType': 'Debit',
            'dayBasis': 360,
            'startDate': '2026-01-01',
            'compound': false,
          },
        );
        final posted = recordLedgerInterestCharge(
          configured,
          ruleId: 'bank-rule',
          createdAt: DateTime(2026, 1, 10),
          actor: 'Owner',
          id: 'ledger-charge-1',
          number: 'INTL-1',
        );
        final journal = (posted.data['journals'] as List).first as Map;
        final entries = (journal['entries'] as List).cast<Map>();
        expect(posted.amount, 10);
        expect(journal['sourceType'], 'interestLedgerCharge');
        expect(
          entries.fold<double>(
            0,
            (sum, entry) => sum + (entry['debit'] as num),
          ),
          10,
        );
        expect(
          entries.fold<double>(
            0,
            (sum, entry) => sum + (entry['credit'] as num),
          ),
          10,
        );
        expect(
          ledgerInterestRows(
            posted.data,
            asOf: DateTime(2026, 1, 10),
          ).single['unpostedInterest'],
          0,
        );
        expect(
          ledgerInterestRows(
            posted.data,
            asOf: DateTime(2026, 1, 15),
          ).single['interest'],
          5,
        );
      },
    );

    test('compounds only when the rule explicitly enables compounding', () {
      final configured = saveLedgerInterestRule(
        {
          'settings': <String, dynamic>{},
          'journals': [
            {
              'id': 'opening-bank',
              'date': '2026-01-01',
              'entries': [
                {'account': 'Bank', 'debit': 1000, 'credit': 0},
              ],
            },
          ],
        },
        id: 'compound-rule',
        values: {
          'account': 'Bank',
          'annualRate': 36,
          'balanceType': 'Debit',
          'dayBasis': 360,
          'startDate': '2026-01-01',
          'compound': true,
        },
      );
      final posted = recordLedgerInterestCharge(
        configured,
        ruleId: 'compound-rule',
        createdAt: DateTime(2026, 1, 10),
        actor: 'Owner',
        id: 'compound-charge-1',
        number: 'INTL-C1',
      );

      expect(posted.amount, 10);
      expect(
        ledgerInterestRows(
          posted.data,
          asOf: DateTime(2026, 1, 15),
        ).single['interest'],
        5.05,
      );
    });

    test('posts credit-balance interest to interest expense and liability', () {
      final source = {
        'settings': <String, dynamic>{},
        'journals': [
          {
            'id': 'loan-draw',
            'date': '2026-01-01',
            'entries': [
              {'account': 'Accounts payable', 'debit': 0, 'credit': 2000},
            ],
          },
        ],
      };
      final configured = saveLedgerInterestRule(
        source,
        id: 'loan-rule',
        values: {
          'account': 'Accounts payable',
          'annualRate': 36,
          'balanceType': 'Credit',
          'dayBasis': 360,
          'startDate': '2026-01-01',
        },
      );

      final row = ledgerInterestRows(
        configured,
        asOf: DateTime(2026, 1, 10),
      ).single;
      final posted = recordLedgerInterestCharge(
        configured,
        ruleId: 'loan-rule',
        createdAt: DateTime(2026, 1, 10),
        actor: 'Owner',
        id: 'liability-charge-1',
        number: 'INTL-2',
      );
      final entries =
          ((posted.data['journals'] as List).first as Map)['entries'] as List;

      expect(row['balance'], -2000);
      expect(row['interest'], 20);
      expect(entries.first['account'], 'Interest expense');
      expect(entries.last['account'], 'Accounts payable');
    });

    test('marks skipped imported ledger history as incomplete', () {
      final source = {
        'settings': <String, dynamic>{},
        'journals': [
          {
            'id': 'imported-opening',
            'date': '2025-12-01',
            'legacyImported': true,
            'entries': [
              {'account': 'Bank', 'debit': 1000, 'credit': 0},
            ],
          },
        ],
      };
      final configured = saveLedgerInterestRule(
        source,
        id: 'bank-rule',
        values: {
          'account': 'Bank',
          'annualRate': 12,
          'balanceType': 'Debit',
          'dayBasis': 365,
          'startDate': '2026-01-01',
        },
      );

      final row = ledgerInterestRows(
        configured,
        asOf: DateTime(2026, 1, 10),
      ).single;

      expect(row['historyComplete'], isFalse);
      expect(row['balance'], 0);
      expect(row['interest'], 0);
    });

    test('syncs posted ledger charges as immutable append-only records', () {
      final before = {
        'interestLedgerCharges': <dynamic>[],
        'syncEvents': <dynamic>[],
        'syncSequence': 0,
      };
      final after = {
        'interestLedgerCharges': [
          {
            'id': 'ledger-charge-1',
            'number': 'INTL-1',
            'account': 'Bank',
            'amount': 12.5,
            'date': '2026-01-10T00:00:00',
          },
        ],
        'syncEvents': <dynamic>[],
        'syncSequence': 0,
      };
      appendSyncChanges(
        before: before,
        after: after,
        deviceId: 'device-a',
        changedAt: DateTime(2026, 1, 10),
      );
      final event = (after['syncEvents'] as List).single as Map;
      final deletion = <String, dynamic>{
        ...Map<String, dynamic>.from(event),
        'id': 'device-b:1',
        'deviceId': 'device-b',
        'sequence': 1,
        'operation': 'delete',
        'payload': null,
      };
      final merged = mergeSyncEvents(source: after, incoming: [deletion]);

      expect(event['collection'], 'interestLedgerCharges');
      expect(merged.conflicts, 1);
      expect((merged.data['interestLedgerCharges'] as List), hasLength(1));
    });
  });
}
