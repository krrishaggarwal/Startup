import 'package:startup_app/core/financial_reports.dart';

void check(bool value, String message) {
  if (!value) throw StateError(message);
}

void main() {
  final data = <String, dynamic>{
    'journals': [
      {
        'date': '2026-01-01T12:00:00',
        'reference': 'Opening capital',
        'entries': [
          {'account': 'Cash', 'debit': 1000, 'credit': 0},
          {'account': 'Opening balance', 'debit': 0, 'credit': 1000},
        ],
      },
      {
        'date': '2026-02-10T12:00:00',
        'reference': 'Purchase',
        'entries': [
          {'account': 'Inventory', 'debit': 600, 'credit': 0},
          {'account': 'Cash', 'debit': 0, 'credit': 600},
        ],
      },
      {
        'date': '2026-02-11T12:00:00',
        'reference': 'Sale',
        'entries': [
          {'account': 'Cash', 'debit': 500, 'credit': 0},
          {'account': 'Accounts receivable', 'debit': 500, 'credit': 0},
          {'account': 'Sales', 'debit': 0, 'credit': 1000},
          {'account': 'Cost of goods sold', 'debit': 600, 'credit': 0},
          {'account': 'Inventory', 'debit': 0, 'credit': 600},
        ],
      },
      {
        'date': '2026-03-01T12:00:00',
        'reference': 'Later sale',
        'entries': [
          {'account': 'Cash', 'debit': 100, 'credit': 0},
          {'account': 'Sales', 'debit': 0, 'credit': 100},
        ],
      },
    ],
  };
  final pnl = profitAndLoss(
    data,
    from: DateTime(2026, 2),
    through: DateTime(2026, 2, 28),
  );
  check(pnl['totalIncome'] == 1000, 'Period income is wrong.');
  check(pnl['totalExpenses'] == 600, 'Period expense is wrong.');
  check(pnl['netProfit'] == 400, 'Period profit is wrong.');

  final sheet = balanceSheet(data, asOf: DateTime(2026, 2, 28));
  check(sheet['totalAssets'] == 1400, 'Balance sheet assets are wrong.');
  check(sheet['totalEquity'] == 1400, 'Retained earnings were not included.');
  check(
    sheet['difference'] == 0,
    'Balanced journals produced an unbalanced sheet.',
  );

  final trialBalance = trialBalanceReport(data, through: DateTime(2026, 2, 28));
  check(
    trialBalance['debitTotal'] == 2000 &&
        trialBalance['creditTotal'] == 2000 &&
        trialBalance['difference'] == 0,
    'Trial balance totals do not agree for balanced journals.',
  );
  check(
    (trialBalance['warnings'] as List).isEmpty,
    'Balanced posted journals were incorrectly reported as warnings.',
  );
  final unbalancedTrialBalance = trialBalanceReport({
    'journals': [
      {
        'date': '2026-02-12T12:00:00',
        'reference': 'Unbalanced source',
        'entries': [
          {'account': 'Cash', 'debit': 10, 'credit': 0},
        ],
      },
      {
        'date': '2026-02-13T12:00:00',
        'reference': 'Tally history only',
        'legacyImported': true,
        'entries': [
          {'account': 'Cash', 'debit': 900, 'credit': 0},
        ],
      },
    ],
  });
  check(
    unbalancedTrialBalance['difference'] == 10 &&
        (unbalancedTrialBalance['warnings'] as List).length == 1 &&
        (unbalancedTrialBalance['warnings'] as List).first['reference'] ==
            'Unbalanced source',
    'Trial balance did not flag an unbalanced live journal or included archived history.',
  );

  final cash = cashMovement(
    data,
    from: DateTime(2026, 2),
    through: DateTime(2026, 2, 28),
  );
  check(cash['openingCashAndBank'] == 1000, 'Cash opening is wrong.');
  check(cash['inflows'] == 500, 'Cash inflows are wrong.');
  check(cash['outflows'] == 600, 'Cash outflows are wrong.');
  check(cash['closingCashAndBank'] == 900, 'Cash closing is wrong.');

  final ledger = accountLedger(
    data,
    account: 'Cash',
    from: DateTime(2026, 2),
    through: DateTime(2026, 2, 28),
  );
  check(ledger['openingBalance'] == 1000, 'Ledger opening balance is wrong.');
  check(ledger['debits'] == 500, 'Ledger debits are wrong.');
  check(ledger['credits'] == 600, 'Ledger credits are wrong.');
  check(ledger['closingBalance'] == 900, 'Ledger closing balance is wrong.');
  check(
    (ledger['entries'] as List).length == 2,
    'Ledger date filtering failed.',
  );
  print('Financial statement and account ledger verifier passed.');
}
