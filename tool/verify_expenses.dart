import 'package:startup_app/core/transactions.dart';

void check(bool condition, String message) {
  if (!condition) throw StateError(message);
}

void expectFormatError(void Function() action, String message) {
  try {
    action();
  } on FormatException {
    return;
  }
  throw StateError(message);
}

void main() {
  final source = <String, dynamic>{
    'expenses': <dynamic>[],
    'journals': <dynamic>[],
    'audit': <dynamic>[],
  };
  for (final mode in ['Cash', 'Bank', 'UPI']) {
    final result = createExpense(
      source,
      ExpenseInput(
        category: 'Rent',
        amount: 1250.25,
        paymentMode: mode,
        createdAt: DateTime.utc(2026, 10, 24),
        actor: 'Owner',
      ),
    );
    final expense = (result.data['expenses'] as List).single as Map;
    final journal = (result.data['journals'] as List).single as Map;
    final entries = (journal['entries'] as List).cast<Map>();
    final paymentAccount = mode == 'Cash' ? 'Cash' : 'Bank';
    final paymentLine = entries.singleWhere(
      (entry) => entry['account'] == paymentAccount,
    );
    final debits = entries.fold<double>(
      0,
      (sum, entry) => sum + (entry['debit'] as num).toDouble(),
    );
    final credits = entries.fold<double>(
      0,
      (sum, entry) => sum + (entry['credit'] as num).toDouble(),
    );
    check(expense['paymentMode'] == mode, '$mode was not saved.');
    check(paymentLine['credit'] == 1250.25, '$mode used the wrong ledger.');
    check(debits == credits, '$mode expense journal is unbalanced.');
    check(
      (source['expenses'] as List).isEmpty &&
          (source['journals'] as List).isEmpty,
      'Creating an expense mutated the source snapshot.',
    );
  }

  expectFormatError(
    () => createExpense(
      source,
      ExpenseInput(
        category: 'Rent',
        amount: double.nan,
        paymentMode: 'Cash',
        createdAt: DateTime.utc(2026, 10, 24),
        actor: 'Owner',
      ),
    ),
    'A non-finite expense amount was accepted.',
  );
  expectFormatError(
    () => createExpense(
      source,
      ExpenseInput(
        category: 'Rent',
        amount: 12,
        paymentMode: 'Cheque',
        createdAt: DateTime.utc(2026, 10, 24),
        actor: 'Owner',
      ),
    ),
    'An unsupported expense payment method was accepted.',
  );
  print('Expense validation and cash/bank journal posting verified.');
}
