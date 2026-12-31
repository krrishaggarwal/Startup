import 'package:flutter_test/flutter_test.dart';
import 'package:startup_app/core/foreign_exchange.dart';
import 'package:startup_app/core/foreign_exchange_revaluation.dart';
import 'package:startup_app/core/sync.dart';
import 'package:startup_app/core/transactions.dart';

void main() {
  group('foreign exchange rates', () {
    test(
      'stores effective dated rates and resolves the latest applicable one',
      () {
        final rates = <Map<String, dynamic>>[];
        final older = saveExchangeRate(
          existing: rates,
          currency: 'usd',
          rate: 82.5,
          effectiveDate: DateTime(2026, 1, 1),
          recordedAt: DateTime(2026, 1, 1, 12),
          actor: 'Owner',
          baseCurrency: 'INR',
        );
        final newer = saveExchangeRate(
          existing: older,
          currency: 'USD',
          rate: 84,
          effectiveDate: DateTime(2026, 2, 1),
          recordedAt: DateTime(2026, 2, 1, 12),
          actor: 'Owner',
          baseCurrency: 'INR',
        );
        final data = {
          'business': {'currency': 'INR'},
          'settings': {'exchangeRates': newer},
        };

        expect(
          exchangeRateForDate(
            data: data,
            currency: 'USD',
            date: DateTime(2026, 1, 31),
          ),
          82.5,
        );
        expect(
          exchangeRateForDate(
            data: data,
            currency: 'USD',
            date: DateTime(2026, 2, 3),
          ),
          84,
        );
        expect(configuredCurrencyCodes(data), ['INR', 'USD']);
        expect(
          convertForeignToBase(
            amount: 10,
            exchangeRate: 84,
            baseCurrency: 'INR',
          ),
          840,
        );
        expect(roundForeignAmount(12.4, 'JPY'), 12);
        expect(
          () => exchangeRateForDate(
            data: data,
            currency: 'EUR',
            date: DateTime(2026, 2, 3),
          ),
          throwsFormatException,
        );
        expect(
          () => saveExchangeRate(
            existing: newer,
            currency: 'INR',
            rate: 1,
            effectiveDate: DateTime(2026, 1, 1),
            recordedAt: DateTime(2026, 1, 1),
            actor: 'Owner',
            baseCurrency: 'INR',
          ),
          throwsFormatException,
        );
      },
    );

    test('exchange-rate changes emit local sync events', () {
      final before = {
        'settings': {'exchangeRates': <dynamic>[]},
        'syncSequence': 0,
        'syncEvents': <dynamic>[],
        'syncVersions': <String, dynamic>{},
        'syncTombstones': <String, dynamic>{},
      };
      final after = {
        'settings': {
          'exchangeRates': [
            {
              'id': 'USD-2026-03-01',
              'currency': 'USD',
              'rate': 83.25,
              'effectiveDate': '2026-03-01',
            },
          ],
        },
        'syncSequence': 0,
        'syncEvents': <dynamic>[],
        'syncVersions': <String, dynamic>{},
        'syncTombstones': <String, dynamic>{},
      };

      appendSyncChanges(
        before: before,
        after: after,
        deviceId: 'device-a',
        changedAt: DateTime(2026, 3, 1),
      );

      expect(after['syncEvents'], hasLength(1));
      expect(
        (after['syncEvents'] as List).single['collection'],
        'exchangeRates',
      );
    });
  });

  group('foreign-currency transaction posting', () {
    test(
      'stores entered currency/rate and posts all accounting in base currency',
      () {
        final source = _workspace();
        final result = createTransaction(
          source,
          TransactionInput(
            kind: 'sale',
            contactId: 'customer-1',
            productId: 'product-1',
            quantity: 2,
            unitPrice: 10,
            paid: 0,
            createdAt: DateTime(2026, 3, 2),
            actor: 'Owner',
            currencyCode: 'USD',
            exchangeRate: 80,
          ),
        );

        final invoice = (result.data['sales'] as List).single as Map;
        expect(invoice['currency'], 'USD');
        expect(invoice['exchangeRate'], 80);
        expect(invoice['foreignSubtotal'], 20);
        expect(invoice['foreignAmount'], 20);
        expect(invoice['subtotal'], 1600);
        expect(invoice['amount'], 1600);
        expect(invoice['items'].single['unitPrice'], 800);
        expect(invoice['items'].single['foreignUnitPrice'], 10);
        expect((result.data['journals'] as List).single['entries'], isNotEmpty);
        expect((source['sales'] as List), isEmpty);
        expect((result.data['products'] as List).single['stock'], 8);
      },
    );

    test('converts foreign line totals before rounding unit prices', () {
      final source = _workspace();
      final line = TransactionLineInput(
        productId: 'product-1',
        quantity: 3,
        unitPrice: 0.01,
      );
      final preview = calculateTransactionPreview(
        data: source,
        kind: 'sale',
        contactId: 'customer-1',
        businessGstin: '',
        lines: [line],
        currencyCode: 'USD',
        exchangeRate: 82.5,
      );
      final sale = createTransaction(
        source,
        TransactionInput(
          kind: 'sale',
          contactId: 'customer-1',
          productId: 'product-1',
          quantity: 3,
          unitPrice: 0.01,
          paid: 0,
          createdAt: DateTime(2026, 3, 2),
          actor: 'Owner',
          currencyCode: 'USD',
          exchangeRate: 82.5,
          lines: [line],
        ),
      );
      final invoice = (sale.data['sales'] as List).single as Map;

      expect(preview.total, 2.48);
      expect(invoice['subtotal'], 2.48);
      expect(invoice['amount'], preview.total);
      expect(invoice['foreignSubtotal'], 0.03);
      expect((invoice['items'] as List).single['unitPrice'], 0.83);
    });

    test('partial and final receipt recognize realized FX gain in a balanced journal', () {
      final sale = createTransaction(
        _workspace(),
        TransactionInput(
          kind: 'sale',
          contactId: 'customer-1',
          productId: 'product-1',
          quantity: 1,
          unitPrice: 10,
          paid: 0,
          createdAt: DateTime(2026, 3, 2),
          actor: 'Owner',
          currencyCode: 'USD',
          exchangeRate: 80,
        ),
      );
      final invoice = (sale.data['sales'] as List).single as Map;
      final first = allocateForeignPaymentToInvoices(
        invoices: [invoice],
        contactId: 'customer-1',
        direction: 'Received',
        amount: 5,
        exchangeRate: 82,
        currency: 'USD',
        baseCurrency: 'INR',
      );
      expect(first.allocations.single['amount'], 400);
      expect(first.allocations.single['foreignAmount'], 5);
      expect(first.realizedFxGain, 10);
      expect(first.foreignUnallocated, 0);
      expect(invoice['foreignPaid'], 5);
      expect(invoice['paid'], 400);

      final entries = foreignPaymentJournalEntries(
        direction: 'Received',
        amount: 410,
        allocated: 400,
        unallocated: 0,
        realizedFxGain: 10,
        paymentMode: 'Bank',
      );
      expect(_debits(entries), _credits(entries));
      expect(_accountAmount(entries, 'Foreign exchange gain', 'credit'), 10);

      final second = allocateForeignPaymentToInvoices(
        invoices: [invoice],
        contactId: 'customer-1',
        direction: 'Received',
        amount: 5,
        exchangeRate: 82,
        currency: 'USD',
        baseCurrency: 'INR',
      );
      expect(second.allocations.single['amount'], 400);
      expect(invoice['status'], 'Paid');
    });

    test('supplier settlement records favorable FX gain and keeps journal balanced', () {
      final purchase = createTransaction(
        _workspace(supplier: true),
        TransactionInput(
          kind: 'purchase',
          contactId: 'supplier-1',
          productId: 'product-1',
          quantity: 1,
          unitPrice: 10,
          paid: 0,
          createdAt: DateTime(2026, 3, 2),
          actor: 'Owner',
          currencyCode: 'USD',
          exchangeRate: 80,
        ),
      );
      final invoice = (purchase.data['purchases'] as List).single as Map;
      final allocation = allocateForeignPaymentToInvoices(
        invoices: [invoice],
        contactId: 'supplier-1',
        direction: 'Paid',
        amount: 10,
        exchangeRate: 78,
        currency: 'USD',
        baseCurrency: 'INR',
      );
      expect(allocation.realizedFxGain, 20);
      final entries = foreignPaymentJournalEntries(
        direction: 'Paid',
        amount: 780,
        allocated: 800,
        unallocated: 0,
        realizedFxGain: allocation.realizedFxGain,
        paymentMode: 'Cash',
      );
      expect(_debits(entries), _credits(entries));
    });

    test(
      'base-currency receipt settles foreign invoice at current saved rate',
      () {
        final source = _workspace()
          ..['settings'] = {
            'exchangeRates': [
              {'currency': 'USD', 'rate': 82.0, 'effectiveDate': '2026-03-01'},
            ],
          };
        final sale = createTransaction(
          source,
          TransactionInput(
            kind: 'sale',
            contactId: 'customer-1',
            productId: 'product-1',
            quantity: 1,
            unitPrice: 10,
            paid: 0,
            createdAt: DateTime(2026, 3, 2),
            actor: 'Owner',
            currencyCode: 'USD',
            exchangeRate: 80,
          ),
        );
        final invoice = (sale.data['sales'] as List).single as Map;
        final allocation = allocateForeignPaymentToInvoices(
          invoices: [invoice],
          contactId: 'customer-1',
          direction: 'Received',
          amount: 820,
          exchangeRate: 1,
          currency: 'INR',
          baseCurrency: 'INR',
          data: sale.data,
          asOf: DateTime(2026, 3, 3),
        );

        expect(allocation.allocations.single['amount'], 800);
        expect(allocation.allocations.single['foreignAmount'], 10);
        expect(allocation.realizedFxGain, 20);
        expect(allocation.unallocated, 0);
        expect(invoice['foreignPaid'], 10);
        expect(invoice['status'], 'Paid');
        final entries = foreignPaymentJournalEntries(
          direction: 'Received',
          amount: 820,
          allocated: 800,
          unallocated: 0,
          realizedFxGain: 20,
          paymentMode: 'Bank',
        );
        expect(_debits(entries), _credits(entries));
      },
    );

    test(
      'different foreign payment currency settles using both effective rates',
      () {
        final source = _workspace()
          ..['settings'] = {
            'exchangeRates': [
              {'currency': 'USD', 'rate': 80.0, 'effectiveDate': '2026-03-01'},
              {'currency': 'EUR', 'rate': 90.0, 'effectiveDate': '2026-03-01'},
            ],
          };
        final sale = createTransaction(
          source,
          TransactionInput(
            kind: 'sale',
            contactId: 'customer-1',
            productId: 'product-1',
            quantity: 1,
            unitPrice: 10,
            paid: 0,
            createdAt: DateTime(2026, 3, 2),
            actor: 'Owner',
            currencyCode: 'USD',
            exchangeRate: 80,
          ),
        );
        final invoice = (sale.data['sales'] as List).single as Map;
        final allocation = allocateForeignPaymentToInvoices(
          invoices: [invoice],
          contactId: 'customer-1',
          direction: 'Received',
          amount: 8.89,
          exchangeRate: 90,
          currency: 'EUR',
          baseCurrency: 'INR',
          data: sale.data,
          asOf: DateTime(2026, 3, 3),
        );

        expect(allocation.allocations.single['amount'], 800);
        expect(allocation.allocations.single['foreignAmount'], 10);
        expect(allocation.settledBase, 800.1);
        expect(allocation.realizedFxGain, 0.1);
        expect(allocation.foreignUnallocated, 0);
        final entries = foreignPaymentJournalEntries(
          direction: 'Received',
          amount: 800.1,
          allocated: 800,
          unallocated: 0,
          realizedFxGain: allocation.realizedFxGain,
          paymentMode: 'Bank',
        );
        expect(_debits(entries), _credits(entries));
      },
    );

    test(
      'base-currency advance applies to a foreign invoice with FX journal',
      () {
        final source = _workspace()
          ..['settings'] = {
            'exchangeRates': [
              {'currency': 'USD', 'rate': 82.0, 'effectiveDate': '2026-03-01'},
            ],
          };
        final sale = createTransaction(
          source,
          TransactionInput(
            kind: 'sale',
            contactId: 'customer-1',
            productId: 'product-1',
            quantity: 1,
            unitPrice: 10,
            paid: 0,
            createdAt: DateTime(2026, 3, 2),
            actor: 'Owner',
            currencyCode: 'USD',
            exchangeRate: 80,
          ),
        );
        final invoice = (sale.data['sales'] as List).single as Map;
        (sale.data['payments'] as List).add({
          'id': 'advance-1',
          'contactId': 'customer-1',
          'contact': 'Customer',
          'type': 'Received',
          'amount': 820.0,
          'currency': 'INR',
          'unallocated': 820.0,
          'date': '2026-03-03T00:00:00.000',
          'allocations': <dynamic>[],
          'paymentMode': 'Bank',
        });
        ((sale.data['contacts'] as List).single as Map)['balance'] = -20.0;

        final result = applyPaymentAdvance(
          sale.data,
          paymentId: 'advance-1',
          selectedInvoiceIds: {'${invoice['id']}'},
          createdAt: DateTime(2026, 3, 4),
          actor: 'Owner',
          journalId: 'ADV-1',
        );

        final updatedInvoice = (result.data['sales'] as List).single as Map;
        final updatedPayment = (result.data['payments'] as List)
            .whereType<Map>()
            .firstWhere((row) => row['id'] == 'advance-1');
        expect(result.applied, 820);
        expect(result.remaining, 0);
        expect(updatedInvoice['paid'], 800);
        expect(updatedInvoice['foreignPaid'], 10);
        expect(updatedPayment['unallocated'], 0);
        expect(((result.data['contacts'] as List).single as Map)['balance'], 0);
        final journal = (result.data['journals'] as List).first as Map;
        final entries = (journal['entries'] as List)
            .cast<Map<String, dynamic>>();
        expect(_debits(entries), _credits(entries));
        final revalued = postForeignCurrencyRevaluation(
          source: result.data,
          asOf: DateTime(2026, 3, 3),
          actor: 'Owner',
        );
        final restatedInvoice = (revalued.data['sales'] as List).single as Map;
        final restatedPayment = (revalued.data['payments'] as List)
            .whereType<Map>()
            .firstWhere((row) => row['id'] == 'advance-1');
        expect(restatedInvoice['paid'], 820);
        expect(restatedInvoice['fxUnrealizedAdjustment'], 20);
        expect(baseInvoiceOutstanding(restatedInvoice), 0);
        expect(restatedPayment['realizedFxGain'], 0);
        final restatedJournal = (revalued.data['journals'] as List)
            .whereType<Map>()
            .firstWhere((row) => row['allocationBatchId'] == 'ADV-1');
        final restatedEntries = (restatedJournal['entries'] as List)
            .cast<Map<String, dynamic>>();
        expect(_debits(restatedEntries), _credits(restatedEntries));
      },
    );

    test('period-end revaluation posts balanced changes and is idempotent', () {
      final source = _workspace()
        ..['settings'] = {
          'exchangeRates': [
            {'currency': 'USD', 'rate': 82.0, 'effectiveDate': '2026-03-01'},
          ],
        };
      final sale = createTransaction(
        source,
        TransactionInput(
          kind: 'sale',
          contactId: 'customer-1',
          productId: 'product-1',
          quantity: 1,
          unitPrice: 10,
          paid: 0,
          createdAt: DateTime(2026, 3, 2),
          actor: 'Owner',
          currencyCode: 'USD',
          exchangeRate: 80,
        ),
      );
      final first = postForeignCurrencyRevaluation(
        source: sale.data,
        asOf: DateTime(2026, 3, 31),
        actor: 'Owner',
      );
      expect(first.rows.single['adjustment'], 20);
      expect(first.totalAdjustment, 20);
      final firstJournal = (first.data['journals'] as List).first as Map;
      final firstEntries = (firstJournal['entries'] as List)
          .cast<Map<String, dynamic>>();
      expect(_debits(firstEntries), _credits(firstEntries));
      expect(
        _accountAmount(firstEntries, 'Foreign exchange gain', 'credit'),
        20,
      );

      final second = postForeignCurrencyRevaluation(
        source: first.data,
        asOf: DateTime(2026, 3, 31),
        actor: 'Owner',
      );
      expect(second.rows, isEmpty);
      expect(second.data['journals'], hasLength(2));
      expect(
        (second.data['sales'] as List).single['fxUnrealizedAdjustment'],
        20,
      );
    });

    test(
      'backdated revaluation restates a later foreign settlement journal',
      () {
        final source = _workspace()
          ..['settings'] = {
            'exchangeRates': [
              {'currency': 'USD', 'rate': 82.0, 'effectiveDate': '2026-03-01'},
            ],
          };
        final sale = createTransaction(
          source,
          TransactionInput(
            kind: 'sale',
            contactId: 'customer-1',
            productId: 'product-1',
            quantity: 1,
            unitPrice: 10,
            paid: 0,
            createdAt: DateTime(2026, 3, 2),
            actor: 'Owner',
            currencyCode: 'USD',
            exchangeRate: 80,
          ),
        );
        final invoice = (sale.data['sales'] as List).single as Map;
        final payment = allocateForeignPaymentToInvoices(
          invoices: [invoice],
          contactId: 'customer-1',
          direction: 'Received',
          amount: 5,
          exchangeRate: 82,
          currency: 'USD',
          baseCurrency: 'INR',
          asOf: DateTime(2026, 3, 5),
        );
        final paymentRecord = <String, dynamic>{
          'id': 'later-payment',
          'contactId': 'customer-1',
          'type': 'Received',
          'amount': 410.0,
          'currency': 'USD',
          'exchangeRate': 82.0,
          'foreignAmount': 5.0,
          'foreignUnallocated': 0.0,
          'unallocated': 0.0,
          'realizedFxGain': payment.realizedFxGain,
          'date': '2026-03-05T00:00:00.000',
          'allocations': payment.allocations,
        };
        (sale.data['payments'] as List).add(paymentRecord);
        ((sale.data['contacts'] as List).single as Map)['balance'] = 400.0;
        (sale.data['journals'] as List).insert(0, {
          'id': 'J-later-payment',
          'reference': 'later-payment',
          'date': '2026-03-05T00:00:00.000',
          'sourceType': 'payment',
          'sourceId': 'later-payment',
          'entries': foreignPaymentJournalEntries(
            direction: 'Received',
            amount: 410,
            allocated: 400,
            unallocated: 0,
            realizedFxGain: payment.realizedFxGain,
            paymentMode: 'Bank',
          ),
        });

        final result = postForeignCurrencyRevaluation(
          source: sale.data,
          asOf: DateTime(2026, 3, 4),
          actor: 'Owner',
        );
        final updatedInvoice = (result.data['sales'] as List).single as Map;
        final updatedPayment = (result.data['payments'] as List)
            .whereType<Map>()
            .firstWhere((row) => row['id'] == 'later-payment');
        final updatedAllocation =
            (updatedPayment['allocations'] as List).single as Map;
        final updatedJournal = (result.data['journals'] as List)
            .whereType<Map>()
            .firstWhere((row) => row['sourceId'] == 'later-payment');
        final entries = (updatedJournal['entries'] as List)
            .cast<Map<String, dynamic>>();
        expect(result.rows.single['adjustment'], 20);
        expect(updatedInvoice['paid'], 410);
        expect(updatedInvoice['fxUnrealizedAdjustment'], 20);
        expect(baseInvoiceOutstanding(updatedInvoice), 410);
        expect(updatedAllocation['amount'], 410);
        expect(updatedAllocation['fxDifference'], 0);
        expect(updatedPayment['realizedFxGain'], 0);
        expect(_debits(entries), _credits(entries));
        expect(
          ((result.data['contacts'] as List).single as Map)['balance'],
          410,
        );
        final settings = Map<String, dynamic>.from(
          result.data['settings'] as Map? ?? const {},
        );
        settings['exchangeRates'] = saveExchangeRate(
          existing: exchangeRatesFor(result.data),
          currency: 'USD',
          rate: 84,
          effectiveDate: DateTime(2026, 3, 6),
          recordedAt: DateTime(2026, 3, 6),
          actor: 'Owner',
          baseCurrency: 'INR',
        );
        result.data['settings'] = settings;
        final nextPeriod = postForeignCurrencyRevaluation(
          source: result.data,
          asOf: DateTime(2026, 3, 31),
          actor: 'Owner',
        );
        expect(nextPeriod.rows.single['adjustment'], 10);
        expect(
          baseInvoiceOutstanding(
            (nextPeriod.data['sales'] as List).single as Map,
          ),
          420,
        );
      },
    );

    test('backdated revaluation restates a later foreign return journal', () {
      final source = _workspace()
        ..['settings'] = {
          'exchangeRates': [
            {'currency': 'USD', 'rate': 82.0, 'effectiveDate': '2026-03-01'},
          ],
        };
      final sale = createTransaction(
        source,
        TransactionInput(
          kind: 'sale',
          contactId: 'customer-1',
          productId: 'product-1',
          quantity: 1,
          unitPrice: 10,
          paid: 0,
          createdAt: DateTime(2026, 3, 2),
          actor: 'Owner',
          currencyCode: 'USD',
          exchangeRate: 80,
        ),
      );
      final invoice = (sale.data['sales'] as List).single as Map;
      final returned = createReturn(
        source: sale.data,
        kind: 'sale',
        originalId: '${invoice['id']}',
        returnedQuantities: const {'product-1': 0.5},
        createdAt: DateTime(2026, 3, 5),
        actor: 'Owner',
      );
      final result = postForeignCurrencyRevaluation(
        source: returned.data,
        asOf: DateTime(2026, 3, 4),
        actor: 'Owner',
      );

      final updatedInvoice = (result.data['sales'] as List).single as Map;
      final returnRecord = (result.data['returns'] as List).single as Map;
      final returnJournal = (result.data['journals'] as List)
          .whereType<Map>()
          .firstWhere((row) => row['sourceId'] == returnRecord['id']);
      final entries = (returnJournal['entries'] as List)
          .cast<Map<String, dynamic>>();
      expect(result.rows.single['adjustment'], 20);
      expect(updatedInvoice['returnedAmount'], 400);
      expect(updatedInvoice['foreignReturnedAmount'], 5);
      expect(updatedInvoice['fxUnrealizedAdjustment'], 10);
      expect(baseInvoiceOutstanding(updatedInvoice), 410);
      expect(returnRecord['fxUnrealizedUnwound'], 10);
      expect(_debits(entries), _credits(entries));
      expect(((result.data['contacts'] as List).single as Map)['balance'], 410);
    });

    test('foreign return reduces both base and foreign outstanding values', () {
      final source = _workspace()
        ..['settings'] = {
          'exchangeRates': [
            {'currency': 'USD', 'rate': 82.0, 'effectiveDate': '2026-03-01'},
          ],
        };
      final sale = createTransaction(
        source,
        TransactionInput(
          kind: 'sale',
          contactId: 'customer-1',
          productId: 'product-1',
          quantity: 1,
          unitPrice: 10,
          paid: 0,
          createdAt: DateTime(2026, 3, 2),
          actor: 'Owner',
          currencyCode: 'USD',
          exchangeRate: 80,
        ),
      );
      final invoice = (sale.data['sales'] as List).single as Map;
      final revalued = postForeignCurrencyRevaluation(
        source: sale.data,
        asOf: DateTime(2026, 3, 2),
        actor: 'Owner',
      );
      final returned = createReturn(
        source: revalued.data,
        kind: 'sale',
        originalId: '${invoice['id']}',
        returnedQuantities: const {'product-1': 1},
        createdAt: DateTime(2026, 3, 3),
        actor: 'Owner',
      );
      final originalAfter = (returned.data['sales'] as List).single as Map;
      final returnRecord = (returned.data['returns'] as List).single as Map;
      expect(originalAfter['returnedAmount'], 800);
      expect(originalAfter['foreignReturnedAmount'], 10);
      expect(originalAfter['fxUnrealizedAdjustment'], 0);
      expect(returnRecord['currency'], 'USD');
      expect(returnRecord['foreignAmount'], 10);
      final returnJournal = (returned.data['journals'] as List).first as Map;
      final returnEntries = (returnJournal['entries'] as List)
          .cast<Map<String, dynamic>>();
      expect(_debits(returnEntries), _credits(returnEntries));
    });
  });
}

Map<String, dynamic> _workspace({bool supplier = false}) => {
  'business': {'currency': 'INR'},
  'settings': <String, dynamic>{},
  'contacts': [
    {
      'id': supplier ? 'supplier-1' : 'customer-1',
      'name': supplier ? 'Supplier' : 'Customer',
      'type': supplier ? 'Supplier' : 'Customer',
      'balance': 0.0,
    },
  ],
  'products': [
    {
      'id': 'product-1',
      'name': 'Item',
      'stock': 10.0,
      'cost': 40.0,
      'averageCost': 40.0,
      'price': 100.0,
      'tax': 0,
      'gstTreatment': 'Nil-rated',
      'unit': 'pcs',
    },
  ],
  'sales': <dynamic>[],
  'purchases': <dynamic>[],
  'returns': <dynamic>[],
  'journals': <dynamic>[],
  'payments': <dynamic>[],
  'stockMovements': <dynamic>[],
  'audit': <dynamic>[],
};

double _debits(List<Map<String, dynamic>> entries) => entries.fold<double>(
  0,
  (sum, entry) => sum + (entry['debit'] as num).toDouble(),
);

double _credits(List<Map<String, dynamic>> entries) => entries.fold<double>(
  0,
  (sum, entry) => sum + (entry['credit'] as num).toDouble(),
);

double _accountAmount(
  List<Map<String, dynamic>> entries,
  String account,
  String side,
) => entries
    .where((entry) => entry['account'] == account)
    .fold<double>(0, (sum, entry) => sum + (entry[side] as num).toDouble());
