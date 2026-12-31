import 'package:flutter_test/flutter_test.dart';
import 'package:startup_app/core/bank_reconciliation.dart';

void main() {
  group('bank statement import', () {
    test('imports valid rows without posting accounting entries', () {
      final plan = prepareBankStatementImport(
        source: {'journals': <dynamic>[], 'bankStatementRows': <dynamic>[]},
        rows: [
          {
            'date': '01/03/2026',
            'description': 'Customer transfer',
            'reference': 'UTR-101',
            'credit': '1,250.00',
            'balance': '5,250.00',
          },
        ],
        batchId: 'batch-1',
        sourceName: 'March.csv',
        actor: 'Owner',
        createId: () => 'row-1',
      );

      expect(plan.canImport, isTrue);
      expect(plan.importedCount, 1);
      expect(plan.data!['bankStatementRows'], hasLength(1));
      expect(plan.data!['bankStatementRows'].single['amount'], 1250.0);
      expect(plan.data!['bankStatementRows'].single['status'], 'Unmatched');
      expect(plan.data!['bankStatementRows'].single['date'], '2026-03-01');
      expect(plan.data!['journals'], isEmpty);
      expect(plan.data!['bankStatementBatches'].single['importedBy'], 'Owner');
    });

    test('skips duplicate rows within and across imported batches', () {
      final first = prepareBankStatementImport(
        source: {'bankStatementRows': <dynamic>[]},
        rows: [
          {
            'date': '2026-03-01',
            'description': 'UPI transfer',
            'reference': 'UPI-22',
            'amount': '500.00 CR',
          },
          {
            'date': '2026-03-01',
            'description': ' UPI   transfer ',
            'reference': 'upi-22',
            'amount': '500.00',
          },
        ],
        batchId: 'batch-1',
        sourceName: 'March.csv',
        actor: 'Owner',
        createId: () => 'row-1',
      );
      expect(first.importedCount, 1);
      expect(first.duplicateCount, 1);

      final second = prepareBankStatementImport(
        source: first.data!,
        rows: [
          {
            'date': '2026-03-01',
            'description': 'UPI transfer',
            'reference': 'UPI-22',
            'amount': 500,
          },
        ],
        batchId: 'batch-2',
        sourceName: 'March.csv',
        actor: 'Owner',
        createId: () => 'row-2',
      );
      expect(second.canImport, isFalse);
      expect(second.duplicateCount, 1);
      expect(second.data, isNull);
    });

    test('rejects malformed dates, zero rows, and rows with both sides', () {
      final plan = prepareBankStatementImport(
        source: const {},
        rows: [
          {
            'date': '2026-02-30',
            'description': 'Bad date',
            'amount': 100,
          },
          {
            'date': '2026-03-01',
            'description': 'Both sides',
            'debit': 100,
            'credit': 100,
          },
          {'date': '2026-03-01', 'description': 'Zero', 'amount': 0},
        ],
        batchId: 'batch-1',
        sourceName: 'bad.csv',
        actor: 'Owner',
        createId: () => 'unused',
      );

      expect(plan.canImport, isFalse);
      expect(plan.rejectedCount, 3);
      expect(plan.blockers, contains('No valid statement rows were found.'));
    });
  });

  group('bank statement reconciliation', () {
    final base = <String, dynamic>{
      'journals': <dynamic>[
        {
          'id': 'journal-in',
          'reference': 'Receipt RCPT-10',
          'date': '2026-03-01',
          'entries': [
            {'account': 'Bank', 'debit': 1250.0, 'credit': 0.0},
            {'account': 'Accounts receivable', 'debit': 0.0, 'credit': 1250.0},
          ],
        },
        {
          'id': 'journal-out',
          'reference': 'Bank fee',
          'date': '2026-03-02',
          'entries': [
            {'account': 'Bank charges', 'debit': 25.0, 'credit': 0.0},
            {'account': 'Bank', 'debit': 0.0, 'credit': 25.0},
          ],
        },
        {
          'id': 'legacy',
          'reference': 'Imported old voucher',
          'date': '2026-03-01',
          'legacyImported': true,
          'entries': [
            {'account': 'Bank', 'debit': 1250.0, 'credit': 0.0},
          ],
        },
      ],
      'bankStatementRows': <dynamic>[
        {
          'id': 'statement-in',
          'date': '2026-03-01',
          'description': 'Customer transfer RCPT-10',
          'reference': 'RCPT-10',
          'amount': 1250.0,
          'status': 'Unmatched',
        },
        {
          'id': 'statement-out',
          'date': '2026-03-02',
          'description': 'Monthly bank charge',
          'reference': '',
          'amount': -25.0,
          'status': 'Unmatched',
        },
      ],
      'chartOfAccounts': [
        {'name': 'Bank charges', 'type': 'Expense'},
        {'name': 'Interest income', 'type': 'Income'},
      ],
    };

    test('suggests same-direction exact bank ledger entries first', () {
      final matches = suggestBankStatementMatches(
        base,
        statementRowId: 'statement-in',
      );

      expect(matches, hasLength(1));
      expect(matches.single.journalId, 'journal-in');
      expect(matches.single.entryIndex, 0);
      expect(matches.single.confidence, 'Reference and amount');
      expect(
        suggestBankStatementMatches(base, statementRowId: 'statement-out')
            .single
            .journalId,
        'journal-out',
      );
    });

    test('reconciles a confirmed exact match once with actor and timestamp', () {
      final result = reconcileBankStatementRow(
        source: base,
        statementRowId: 'statement-in',
        journalId: 'journal-in',
        entryIndex: 0,
        bankAccount: 'Bank',
        actor: 'Manager',
        reconciledAt: DateTime(2026, 3, 3),
      );

      final row = result['bankStatementRows'].firstWhere(
        (entry) => entry['id'] == 'statement-in',
      );
      expect(row['status'], 'Reconciled');
      expect(row['reconciledBy'], 'Manager');
      expect(row['matchedJournalId'], 'journal-in');
      expect(row['reconciledAt'], '2026-03-03T00:00:00.000');
      expect(base['bankStatementRows'].first['status'], 'Unmatched');
      expect(() => reconcileBankStatementRow(
            source: result,
            statementRowId: 'statement-out',
            journalId: 'journal-in',
            entryIndex: 0,
            bankAccount: 'Bank',
            actor: 'Manager',
          ), throwsFormatException);
    });

    test('rejects wrong account, amount, direction, or reused statement row', () {
      Map<String, dynamic> reconcile({
        String statementRowId = 'statement-in',
        String journalId = 'journal-in',
        int entryIndex = 0,
        String bankAccount = 'Bank',
      }) => reconcileBankStatementRow(
        source: base,
        statementRowId: statementRowId,
        journalId: journalId,
        entryIndex: entryIndex,
        bankAccount: bankAccount,
        actor: 'Owner',
      );

      expect(() => reconcile(bankAccount: 'Cash'), throwsFormatException);
      expect(() => reconcile(entryIndex: 1), throwsFormatException);
      expect(
        () => reconcile(statementRowId: 'missing'),
        throwsFormatException,
      );
      final once = reconcile();
      expect(
        () => reconcileBankStatementRow(
          source: once,
          statementRowId: 'statement-in',
          journalId: 'journal-in',
          entryIndex: 0,
          bankAccount: 'Bank',
          actor: 'Owner',
        ),
        throwsFormatException,
      );
    });

    test('undoes a match without changing its existing accounting voucher', () {
      final reconciled = reconcileBankStatementRow(
        source: base,
        statementRowId: 'statement-in',
        journalId: 'journal-in',
        entryIndex: 0,
        bankAccount: 'Bank',
        actor: 'Owner',
      );

      final undone = unreconcileBankStatementRow(
        source: reconciled,
        statementRowId: 'statement-in',
      );

      final row = (undone['bankStatementRows'] as List).firstWhere(
        (entry) => entry['id'] == 'statement-in',
      );
      expect(row['status'], 'Unmatched');
      expect(row.containsKey('matchedJournalId'), isFalse);
      expect(undone['journals'], hasLength(3));
      expect(base['bankStatementRows'].first['status'], 'Unmatched');
    });

    test('undoes a statement-created voucher together with its reconciliation', () {
      final posted = postBankStatementCategoryJournal(
        source: base,
        statementRowId: 'statement-out',
        categoryAccount: 'Bank charges',
        actor: 'Owner',
        journalId: 'bank-fee',
      );

      final undone = unreconcileBankStatementRow(
        source: posted,
        statementRowId: 'statement-out',
      );

      final row = (undone['bankStatementRows'] as List).firstWhere(
        (entry) => entry['id'] == 'statement-out',
      );
      expect(row['status'], 'Unmatched');
      expect(undone['journals'], hasLength(3));
      expect(
        (undone['journals'] as List).any((entry) => entry['id'] == 'bank-fee'),
        isFalse,
      );
      expect(base['journals'], hasLength(3));
    });

    test('refuses to undo if a statement-created voucher changed or is missing', () {
      final posted = postBankStatementCategoryJournal(
        source: base,
        statementRowId: 'statement-out',
        categoryAccount: 'Bank charges',
        actor: 'Owner',
        journalId: 'bank-fee',
      );
      (posted['journals'] as List).removeWhere(
        (entry) => entry['id'] == 'bank-fee',
      );

      expect(
        () => unreconcileBankStatementRow(
          source: posted,
          statementRowId: 'statement-out',
        ),
        throwsFormatException,
      );
    });

    test('creates balanced income/expense journals for unbooked bank items', () {
      final income = postBankStatementCategoryJournal(
        source: base,
        statementRowId: 'statement-in',
        categoryAccount: 'Interest income',
        actor: 'Owner',
        journalId: 'bank-interest',
      );
      final incomeJournal = income['journals'].first;
      expect(incomeJournal['sourceType'], 'bankStatement');
      expect(incomeJournal['entries'][0]['account'], 'Bank');
      expect(incomeJournal['entries'][0]['debit'], 1250.0);
      expect(incomeJournal['entries'][1]['account'], 'Interest income');
      expect(incomeJournal['entries'][1]['credit'], 1250.0);
      expect(
        income['bankStatementRows'].first['createdJournalId'],
        'bank-interest',
      );

      final expense = postBankStatementCategoryJournal(
        source: base,
        statementRowId: 'statement-out',
        categoryAccount: 'Bank charges',
        actor: 'Owner',
        journalId: 'bank-fee',
      );
      final expenseJournal = expense['journals'].first;
      expect(expenseJournal['entries'][0]['account'], 'Bank charges');
      expect(expenseJournal['entries'][0]['debit'], 25.0);
      expect(expenseJournal['entries'][1]['account'], 'Bank');
      expect(expenseJournal['entries'][1]['credit'], 25.0);
      expect(base['journals'], hasLength(3));
    });

    test('rejects duplicate voucher IDs and wrong category account types', () {
      expect(
        () => postBankStatementCategoryJournal(
          source: base,
          statementRowId: 'statement-in',
          categoryAccount: 'Bank charges',
          actor: 'Owner',
          journalId: 'new-journal',
        ),
        throwsFormatException,
      );
      expect(
        () => postBankStatementCategoryJournal(
          source: base,
          statementRowId: 'statement-in',
          categoryAccount: 'Interest income',
          actor: 'Owner',
          journalId: 'journal-in',
        ),
        throwsFormatException,
      );
    });
  });
}
