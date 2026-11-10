import 'package:startup_app/core/opening_balances.dart';

void main() {
  final customerDue = parseOpeningBalanceValue(
    '1,250.00 Dr',
    defaultSide: 'Dr',
  );
  final customerAdvance = parseOpeningBalanceValue(
    '250.00 Cr',
    defaultSide: 'Dr',
  );
  final signedCredit = parseOpeningBalanceValue('-300.00', defaultSide: 'Dr');
  final supplierDue = parseOpeningBalanceValue('700.00', defaultSide: 'Cr');
  final supplierAdvance = parseOpeningBalanceValue(
    '80.00',
    side: 'Debit',
    defaultSide: 'Cr',
  );
  final invalidSide = parseOpeningBalanceValue(
    '100.00',
    side: 'Unknown',
    defaultSide: 'Dr',
  );
  final contradictory = parseOpeningBalanceValue(
    '-100.00 Dr',
    defaultSide: 'Dr',
  );
  final separateCredit = parseOpeningBalanceColumns(
    amount: '',
    debit: '0',
    credit: '425.50',
    defaultSide: 'Dr',
  );
  final bothSides = parseOpeningBalanceColumns(
    amount: '',
    debit: '10',
    credit: '10',
    defaultSide: 'Dr',
  );
  if (!customerDue.isValid ||
      customerDue.signedAmount != 1250 ||
      customerAdvance.signedAmount != -250 ||
      signedCredit.signedAmount != -300 ||
      supplierDue.signedAmount != -700 ||
      supplierAdvance.signedAmount != 80 ||
      separateCredit.signedAmount != -425.50 ||
      invalidSide.isValid ||
      contradictory.isValid ||
      bothSides.isValid) {
    throw StateError('Opening balance amount or Dr/Cr side was misread.');
  }

  final cases = [
    ('Customer', 1250.0, 'Accounts receivable', 'Opening balance'),
    ('Customer', -250.0, 'Opening balance', 'Customer advances'),
    ('Supplier', -700.0, 'Opening balance', 'Accounts payable'),
    ('Supplier', 80.0, 'Supplier advances', 'Opening balance'),
  ];
  for (final (type, balance, expectedDebit, expectedCredit) in cases) {
    final entries = contactOpeningBalanceEntries(
      contactType: type,
      signedBalance: balance,
    );
    if (entries.length != 2 ||
        entries[0]['account'] != expectedDebit ||
        entries[1]['account'] != expectedCredit ||
        entries[0]['debit'] != entries[1]['credit']) {
      throw StateError('Opening journal was wrong for $type / $balance.');
    }
  }
  print('Verified Dr/Cr opening balances and balanced party journals.');
}
