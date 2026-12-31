import 'package:flutter_test/flutter_test.dart';
import 'package:flutter/material.dart';
import 'package:startup_app/main.dart' show PaymentsPage;
import 'package:startup_app/core/transactions.dart';
import 'package:startup_app/core/cheque_printing.dart';

void main() {
  group('cheque printing', () {
    test('supplier cheque credits Bank for both bills and advances', () {
      final lines = foreignPaymentJournalEntries(direction: 'Paid', amount: 250,
        allocated: 200, unallocated: 50, realizedFxGain: 0, paymentMode: 'Cheque');
      expect(lines.singleWhere((line) => line['account'] == 'Bank')['credit'], 250);
      expect(lines.singleWhere((line) => line['account'] == 'Accounts payable')['debit'], 200);
      expect(lines.singleWhere((line) => line['account'] == 'Supplier advances')['debit'], 50);
    });

    testWidgets('reprint uses the existing supplier payment in the register', (tester) async {
      final payment = {'id':'p1', 'contact':'Supplier', 'type':'Paid',
        'date':'2026-12-06', 'note':'Invoice 1', 'amount':250.0, 'chequePayee':'Supplier',
        'chequeDate':'2026-12-06','chequeNumber':'000123','paymentMode':'Cheque'};
      Map? printed;
      await tester.pumpWidget(MaterialApp(home: Scaffold(body: PaymentsPage(
        data: {'payments':[payment], 'sales':[], 'purchases':[]},
        onAdd: () => fail('Reprint tried to create a payment'),
        onAllocate: (_) => fail('Reprint tried to allocate funds'),
        canAllocate: true, canPrintCheques: true, onPrintCheque: (row) => printed = row,
      ))));
      final button = find.text('Print / reprint');
      await tester.ensureVisible(button);
      await tester.tap(button);
      expect(printed, same(payment));
    });
    test('writes Indian rupee amounts in words including paise', () {
      expect(
        chequeAmountInWords(12345.67),
        'Rupees Twelve Thousand Three Hundred Forty Five and Sixty Seven Paise Only',
      );
      expect(chequeAmountInWords(100000), 'Rupees One Lakh Only');
      expect(chequeAmountInWords(0), 'Rupees Zero Only');
      expect(
        chequeAmountInWords(101.5, currencyCode: 'USD'),
        'Dollars One Hundred One and Fifty Cents Only',
      );
    });

    test('validates and normalizes cheque details and prevents duplicate numbers', () {
      final now = DateTime(2026, 12, 6, 10);
      final accepted = validateChequeDetails(
        chequeNumber: ' 009871 ',
        payee: 'Supplier One',
        amount: 1250.5,
        chequeDate: '2026-12-06',
        existingPayments: const [],
        now: now,
      );
      expect(accepted['chequeNumber'], '009871');
      expect(accepted['chequePayee'], 'Supplier One');
      expect(accepted['chequeDate'], '2026-12-06T00:00:00.000');

      expect(
        () => validateChequeDetails(
          chequeNumber: '009871',
          payee: 'Another supplier',
          amount: 100,
          chequeDate: '2026-12-06',
          existingPayments: const [
            {'paymentMode': 'Cheque', 'chequeNumber': '009871'},
          ],
          now: now,
        ),
        throwsFormatException,
      );
    });

    test('rejects missing values, invalid numbers and future-dated cheques', () {
      final now = DateTime(2026, 12, 6);
      for (final input in [
        {'chequeNumber': '123', 'payee': 'Supplier', 'amount': 10, 'date': '2026-02-30'},
        {'chequeNumber': '123', 'payee': 'Supplier', 'amount': 0.001, 'date': '2026-12-06'},
        {'chequeNumber': '', 'payee': 'Supplier', 'amount': 10, 'date': '2026-12-06'},
        {'chequeNumber': '12*3', 'payee': 'Supplier', 'amount': 10, 'date': '2026-12-06'},
        {'chequeNumber': '123', 'payee': ' ', 'amount': 10, 'date': '2026-12-06'},
        {'chequeNumber': '123', 'payee': 'Supplier', 'amount': 0, 'date': '2026-12-06'},
        {'chequeNumber': '123', 'payee': 'Supplier', 'amount': 10, 'date': '2026-12-07'},
      ]) {
        expect(
          () => validateChequeDetails(
            chequeNumber: '${input['chequeNumber']}',
            payee: '${input['payee']}',
            amount: (input['amount'] as num).toDouble(),
            chequeDate: '${input['date']}',
            existingPayments: const [],
            now: now,
          ),
          throwsFormatException,
        );
      }
    });

    test('validates paper dimensions and alignment offsets', () {
      final defaults = normalizedChequeLayout(null);
      expect(defaults['widthMm'], 203.2);
      expect(defaults['heightMm'], 101.6);
      expect(
        () => normalizedChequeLayout({'widthMm': 80, 'heightMm': 30}),
        throwsFormatException,
      );
      expect(
        () => normalizedChequeLayout({'payeeX': 200}),
        throwsFormatException,
      );
    });

    test('builds a single custom-sized printable cheque PDF', () async {
      final bytes = await buildChequePrintPdf(
        business: const {'currency': 'INR'},
        payment: const {
          'paymentMode': 'Cheque',
          'chequeNumber': '012345',
          'chequePayee': 'Supplier One',
          'chequeDate': '2026-12-06T00:00:00.000',
          'amount': 1250.5,
        },
        layout: const {},
      );
      expect(bytes.take(4).toList(), [0x25, 0x50, 0x44, 0x46]);
    });

    test('rejects an overflowing field instead of truncating cheque data', () async {
      await expectLater(buildChequePrintPdf(
        business: const {'currency': 'INR'},
        payment: {'chequeNumber':'123', 'chequePayee': List.filled(20, 'Supplier').join(' '),
          'chequeDate':'2026-12-06', 'amount':100.0},
        layout: const {'payeeX':180},
      ), throwsFormatException);
    });
  });
}
