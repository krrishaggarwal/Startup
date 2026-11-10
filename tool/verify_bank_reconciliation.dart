import 'dart:convert';

import 'package:startup_app/core/bank_reconciliation.dart';

void main() {
  final source = <String, dynamic>{
    'bankStatementRows': <dynamic>[],
    'bankStatementBatches': <dynamic>[],
    'journals': [
      {
        'id': 'receipt-journal',
        'reference': 'Receipt R-001',
        'date': '2026-10-02T10:00:00.000',
        'entries': [
          {'account': 'Bank', 'debit': 50.0, 'credit': 0.0},
          {'account': 'Accounts receivable', 'debit': 0.0, 'credit': 50.0},
        ],
      },
      {
        'id': 'legacy-journal',
        'legacyImported': true,
        'reference': 'Receipt R-002',
        'date': '2026-10-02T10:00:00.000',
        'entries': [
          {'account': 'Bank', 'debit': 25.0, 'credit': 0.0},
        ],
      },
    ],
    'chartOfAccounts': [
      {'name': 'Bank fees', 'type': 'Expense'},
      {'name': 'Interest income', 'type': 'Income'},
    ],
    'audit': <dynamic>[],
  };
  final rows = <Map<String, dynamic>>[
    {
      'date': '02/10/2026',
      'description': 'NEFT CUSTOMER PAYMENT',
      'reference': 'R-001',
      'debit': '',
      'credit': '50.00',
      'balance': '150.00',
    },
    {
      'date': '2026-10-03',
      'description': 'MONTHLY BANK FEE',
      'reference': 'FEE-1',
      'amount': '(10.00)',
      'balance': '140.00',
    },
    {'date': 'invalid', 'description': 'Bad date', 'amount': '5.00'},
  ];
  final sourceBeforePreview = jsonEncode(source);
  var generatedId = 0;
  final plan = prepareBankStatementImport(
    source: source,
    rows: rows,
    batchId: 'statement-batch-1',
    sourceName: 'october.csv',
    actor: 'Owner',
    createId: () => 'bank-row-${generatedId++}',
  );
  if (!plan.canImport ||
      plan.importedCount != 2 ||
      plan.rejectedCount != 1 ||
      (plan.data!['bankStatementRows'] as List)[0]['amount'] != 50.0 ||
      (plan.data!['bankStatementRows'] as List)[1]['amount'] != -10.0) {
    throw StateError('Valid bank statement rows were not parsed safely.');
  }
  if (jsonEncode(source) != sourceBeforePreview) {
    throw StateError('Bank statement import preview mutated the source.');
  }
  final duplicatePlan = prepareBankStatementImport(
    source: plan.data!,
    rows: rows.take(2).toList(),
    batchId: 'statement-batch-2',
    sourceName: 'october.csv',
    actor: 'Owner',
    createId: () => 'unused-id',
  );
  if (duplicatePlan.canImport || duplicatePlan.duplicateCount != 2) {
    throw StateError('A repeated statement import was not deduplicated.');
  }

  final creditRow = (plan.data!['bankStatementRows'] as List)
      .whereType<Map>()
      .singleWhere((row) => row['reference'] == 'R-001');
  final suggestions = suggestBankStatementMatches(
    plan.data!,
    statementRowId: '${creditRow['id']}',
  );
  if (suggestions.length != 1 ||
      suggestions.single.journalId != 'receipt-journal' ||
      suggestions.single.confidence != 'Reference and amount' ||
      creditRow['status'] != 'Unmatched') {
    throw StateError(
      'The bank match suggestion was incorrect or auto-applied: '
      'count=${suggestions.length}, row=${creditRow['status']}, '
      'matches=${suggestions.map((match) => '${match.journalId}/${match.confidence}').toList()}, '
      'statement=$creditRow, journals=${plan.data!['journals']}.',
    );
  }
  final matched = reconcileBankStatementRow(
    source: plan.data!,
    statementRowId: '${creditRow['id']}',
    journalId: suggestions.single.journalId,
    entryIndex: suggestions.single.entryIndex,
    bankAccount: 'Bank',
    actor: 'Owner',
    reconciledAt: DateTime(2026, 10, 4),
  );
  final matchedRow = (matched['bankStatementRows'] as List)
      .whereType<Map>()
      .singleWhere((row) => row['id'] == creditRow['id']);
  if (matchedRow['status'] != 'Reconciled' ||
      matchedRow['matchedJournalId'] != 'receipt-journal' ||
      (matched['journals'] as List).length != 2) {
    throw StateError(
      'Confirming a match changed or failed to link accounting.',
    );
  }

  final feeRow = (plan.data!['bankStatementRows'] as List)
      .whereType<Map>()
      .singleWhere((row) => row['reference'] == 'FEE-1');
  final feePosted = postBankStatementCategoryJournal(
    source: plan.data!,
    statementRowId: '${feeRow['id']}',
    categoryAccount: 'Bank fees',
    actor: 'Owner',
    journalId: 'bank-fee-journal',
    postedAt: DateTime(2026, 10, 3),
  );
  final feeJournal = (feePosted['journals'] as List)
      .whereType<Map>()
      .singleWhere((journal) => journal['id'] == 'bank-fee-journal');
  final feeEntries = (feeJournal['entries'] as List).cast<Map>();
  if (feeEntries[0]['account'] != 'Bank fees' ||
      feeEntries[0]['debit'] != 10.0 ||
      feeEntries[1]['account'] != 'Bank' ||
      feeEntries[1]['credit'] != 10.0 ||
      (feePosted['bankStatementRows'] as List).whereType<Map>().singleWhere(
            (row) => row['id'] == feeRow['id'],
          )['status'] !=
          'Reconciled') {
    throw StateError('Bank fee journal was not balanced and reconciled.');
  }

  final interestSource = prepareBankStatementImport(
    source: source,
    rows: [
      {
        'date': '2026-10-05',
        'description': 'SAVINGS INTEREST',
        'amount': '20.00 CR',
      },
    ],
    batchId: 'interest-batch',
    sourceName: 'interest.csv',
    actor: 'Owner',
    createId: () => 'interest-row-id',
  );
  Map<String, dynamic> invalidClassification() =>
      postBankStatementCategoryJournal(
        source: interestSource.data!,
        statementRowId: 'interest-row-id',
        categoryAccount: 'Bank fees',
        actor: 'Owner',
        journalId: 'wrong-side-journal',
      );
  var blockedWrongSide = false;
  try {
    invalidClassification();
  } on FormatException {
    blockedWrongSide = true;
  }
  if (!blockedWrongSide) {
    throw StateError('A bank credit was posted to an expense account.');
  }
  final interestPosted = postBankStatementCategoryJournal(
    source: interestSource.data!,
    statementRowId: 'interest-row-id',
    categoryAccount: 'Interest income',
    actor: 'Owner',
    journalId: 'interest-journal',
  );
  final interestEntries =
      ((interestPosted['journals'] as List).first as Map)['entries'] as List;
  if (interestEntries[0]['account'] != 'Bank' ||
      interestEntries[0]['debit'] != 20.0 ||
      interestEntries[1]['account'] != 'Interest income' ||
      interestEntries[1]['credit'] != 20.0) {
    throw StateError(
      'Bank interest journal was not posted with correct signs.',
    );
  }

  var blockedMismatch = false;
  try {
    reconcileBankStatementRow(
      source: plan.data!,
      statementRowId: '${creditRow['id']}',
      journalId: 'receipt-journal',
      entryIndex: 1,
      bankAccount: 'Bank',
      actor: 'Owner',
    );
  } on FormatException {
    blockedMismatch = true;
  }
  if (!blockedMismatch) {
    throw StateError('A non-bank journal line could be reconciled.');
  }

  print(
    'Verified bank CSV-row normalization, date and amount validation, duplicate protection, non-mutating import preview, exact match suggestions, manual confirmation, one-time bank-fee and interest journals, and blockers for wrong account direction or non-bank lines.',
  );
}
