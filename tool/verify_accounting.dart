import 'package:startup_app/core/accounting.dart';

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
    'journals': <dynamic>[],
    'chartOfAccounts': <dynamic>[
      {'name': 'Rent', 'type': 'Expense'},
    ],
  };
  final result = createManualJournal(
    source,
    reference: 'Opening adjustment',
    date: DateTime.utc(2026, 10, 23),
    actor: 'Owner',
    id: 'journal-1',
    entries: [
      {'account': 'Cash', 'debit': 100, 'credit': 0},
      {'account': 'Opening balance', 'debit': 0, 'credit': 100},
    ],
  );
  check(result.total == 100, 'Manual journal total is incorrect.');
  check((source['journals'] as List).isEmpty, 'Source was mutated.');
  check((result.data['journals'] as List).length == 1, 'Journal not saved.');

  expectFormatError(
    () => createManualJournal(
      source,
      reference: 'Unbalanced',
      date: DateTime.utc(2026, 10, 23),
      actor: 'Owner',
      id: 'journal-2',
      entries: [
        {'account': 'Cash', 'debit': 10, 'credit': 0},
        {'account': 'Opening balance', 'debit': 0, 'credit': 9},
      ],
    ),
    'Unbalanced journal was accepted.',
  );
  expectFormatError(
    () => createManualJournal(
      source,
      reference: 'Invalid line',
      date: DateTime.utc(2026, 10, 23),
      actor: 'Owner',
      id: 'journal-3',
      entries: [
        {'account': 'Cash', 'debit': 10, 'credit': 1},
        {'account': 'Opening balance', 'debit': 0, 'credit': 9},
      ],
    ),
    'Dual-sided journal line was accepted.',
  );
  print('Accounting verifier passed.');
}
