import 'package:flutter_test/flutter_test.dart';
import 'package:startup_app/core/credit_limits.dart';
import 'package:startup_app/core/transactions.dart';

void main() {
  group('party credit limits', () {
    test('zero or missing limit means unlimited credit', () {
      final missing = assessPartyCreditLimit({
        'type': 'Customer',
        'balance': 500,
      }, additionalOutstanding: 10_000);
      final zero = assessPartyCreditLimit({
        'type': 'Supplier',
        'balance': -500,
        'creditLimit': 0,
      }, additionalOutstanding: 10_000);

      expect(missing.limit, isNull);
      expect(missing.exceedsLimit, isFalse);
      expect(zero.limit, isNull);
      expect(zero.exceedsLimit, isFalse);
    });

    test('customer credit uses receivable exposure and allows exact limit', () {
      final result = assessPartyCreditLimit({
        'type': 'Customer',
        'balance': 80,
        'creditLimit': 100,
      }, additionalOutstanding: 20);

      expect(result.currentExposure, 80);
      expect(result.projectedExposure, 100);
      expect(result.availableCredit, 0);
      expect(result.exceedsLimit, isFalse);
    });

    test('customer advance offsets receivable exposure', () {
      final result = assessPartyCreditLimit({
        'type': 'Customer',
        'balance': -50,
        'creditLimit': 100,
      }, additionalOutstanding: 150);

      expect(result.currentExposure, 0);
      expect(result.projectedExposure, 100);
      expect(result.exceedsLimit, isFalse);
    });

    test(
      'supplier limit uses payable exposure and supplier advances offset it',
      () {
        final result = assessPartyCreditLimit({
          'type': 'Supplier',
          'balance': 20,
          'creditLimit': 100,
        }, additionalOutstanding: 120);

        expect(result.currentExposure, 0);
        expect(result.projectedExposure, 100);
        expect(result.exceedsLimit, isFalse);
      },
    );

    test('invalid and negative limits are rejected', () {
      expect(
        () => assessPartyCreditLimit({
          'type': 'Customer',
          'balance': 0,
          'creditLimit': -1,
        }, additionalOutstanding: 1),
        throwsFormatException,
      );
      expect(
        () => assessPartyCreditLimit({
          'type': 'Customer',
          'balance': 0,
          'creditLimit': 'bad',
        }, additionalOutstanding: 1),
        throwsFormatException,
      );
    });

    test(
      'sale enforcement rejects over-limit credit without changing source',
      () {
        final source = _workspace(
          type: 'Customer',
          balance: 80,
          creditLimit: 100,
        );
        expect(
          () => _create(source, kind: 'sale', price: 20.01),
          throwsA(
            isA<FormatException>().having(
              (error) => error.message,
              'message',
              contains('projected receivable: 100.01'),
            ),
          ),
        );
        expect(source['contacts'][0]['balance'], 80);
        expect(source['products'][0]['stock'], 10);
        expect(source['sales'], isEmpty);
      },
    );

    test(
      'fully paid sale does not increase exposure or block on an exceeded cap',
      () {
        final source = _workspace(
          type: 'Customer',
          balance: 120,
          creditLimit: 100,
        );
        final result = _create(
          source,
          kind: 'sale',
          price: 20,
          paid: 20,
          paymentMode: 'Cash',
        );

        expect((result.data['sales'] as List), hasLength(1));
        expect((result.data['contacts'] as List).first['balance'], 120);
      },
    );

    test('purchase enforcement checks the supplier payable cap', () {
      final source = _workspace(
        type: 'Supplier',
        balance: -95,
        creditLimit: 100,
      );

      expect(
        () => _create(source, kind: 'purchase', price: 10),
        throwsA(
          isA<FormatException>().having(
            (error) => error.message,
            'message',
            contains('projected payable: 105.00'),
          ),
        ),
      );
      expect(source['contacts'][0]['balance'], -95);
      expect(source['products'][0]['stock'], 10);
    });

    test('historical replay can bypass current credit limits', () {
      final source = _workspace(
        type: 'Customer',
        balance: 120,
        creditLimit: 100,
      );
      final result = createTransaction(
        source,
        TransactionInput(
          kind: 'sale',
          contactId: 'c-1',
          productId: 'p-1',
          quantity: 1,
          unitPrice: 20,
          paid: 0,
          createdAt: DateTime(2026, 1, 1),
          actor: 'Owner',
          enforceCreditLimit: false,
        ),
      );

      expect(result.data['sales'], hasLength(1));
    });
  });
}

Map<String, dynamic> _workspace({
  required String type,
  required double balance,
  required double creditLimit,
}) => {
  'business': <String, dynamic>{},
  'contacts': [
    {
      'id': 'c-1',
      'name': 'Party',
      'type': type,
      'balance': balance,
      'creditLimit': creditLimit,
    },
  ],
  'products': [
    {
      'id': 'p-1',
      'name': 'Item',
      'stock': 10,
      'cost': 5,
      'price': 20,
      'tax': 0,
      'gstTreatment': 'Nil-rated',
      'unit': 'pcs',
    },
  ],
  'sales': <dynamic>[],
  'purchases': <dynamic>[],
  'journals': <dynamic>[],
  'payments': <dynamic>[],
  'audit': <dynamic>[],
  'stockMovements': <dynamic>[],
  'returns': <dynamic>[],
};

TransactionResult _create(
  Map<String, dynamic> source, {
  required String kind,
  required double price,
  double paid = 0,
  String paymentMode = 'Credit',
}) => createTransaction(
  source,
  TransactionInput(
    kind: kind,
    contactId: 'c-1',
    productId: 'p-1',
    quantity: 1,
    unitPrice: price,
    paid: paid,
    paymentMode: paymentMode,
    createdAt: DateTime(2026, 1, 1),
    actor: 'Owner',
  ),
);
