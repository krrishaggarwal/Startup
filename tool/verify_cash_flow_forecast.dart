import 'package:startup_app/core/cash_flow.dart';

void check(bool condition, String message) {
  if (!condition) throw StateError(message);
}

void main() {
  final result = cashFlowForecast({
    'payments': [
      {'date': '2026-08-05T10:00:00', 'type': 'Received', 'amount': 300},
      {'date': '2026-08-07T10:00:00', 'type': 'Paid', 'amount': 100},
      {'date': '2026-09-03T10:00:00', 'type': 'Received', 'amount': 600},
      {'date': '2026-09-04T10:00:00', 'type': 'Paid', 'amount': 100},
    ],
    'expenses': [
      {'date': '2026-08-15T10:00:00', 'amount': 50},
      {'date': '2026-09-15T10:00:00', 'amount': 100},
    ],
    'sales': [
      {
        'id': 'sale-november',
        'amount': 400,
        'paid': 100,
        'returnedAmount': 0,
        'dueDate': '2026-11-15T10:00:00',
      },
      {
        'id': 'sale-overdue',
        'amount': 100,
        'paid': 0,
        'returnedAmount': 0,
        'dueDate': '2026-10-01T10:00:00',
      },
      {
        'id': 'sale-december',
        'amount': 200,
        'paid': 0,
        'returnedAmount': 0,
        'dueDate': '2026-12-15T10:00:00',
      },
      {
        'id': 'sale-after-horizon',
        'amount': 900,
        'paid': 0,
        'returnedAmount': 0,
        'dueDate': '2027-03-15T10:00:00',
      },
    ],
    'purchases': [
      {
        'id': 'purchase-november',
        'amount': 80,
        'paid': 30,
        'returnedAmount': 0,
        'dueDate': '2026-11-25T10:00:00',
      },
    ],
    'journals': [
      {
        'entries': [
          {'account': 'Cash', 'debit': 1200, 'credit': 200},
          {'account': 'Bank', 'debit': 100, 'credit': 100},
        ],
      },
    ],
  }, now: DateTime(2026, 10, 23));

  check(
    (result['basisMonths'] as List).join(',') == '2026-07,2026-08,2026-09',
    'Forecast did not use the last three closed months.',
  );
  check(
    result['currentRecordedCash'] == 1000,
    'Cash/bank ledger balance is wrong.',
  );
  check(
    ((result['averageMonthlyNet'] as double) - 550 / 3).abs() < 0.001,
    'Average net cash run rate is wrong.',
  );
  final projections = (result['forecast'] as List).cast<Map>();
  check(projections.length == 3, 'Forecast horizon is not three months.');
  check(
    projections.first['month'] == '2026-11',
    'First forecast month is wrong.',
  );
  check(
    projections.first['expectedReceiptsByDueDate'] == 400 &&
        projections.first['expectedSupplierPaymentsByDueDate'] == 50 &&
        projections.first['projectedNet'] == (550 / 3) + 350 &&
        projections[1]['expectedReceiptsByDueDate'] == 200 &&
        result['openReceivablesIncluded'] == 600 &&
        result['openPayablesIncluded'] == 50,
    'Open invoices were not added to the forecast by due month and remaining balance.',
  );
  check(
    ((projections.last['projectedEndingCash'] as double) - 2100).abs() < 0.001,
    'Projected ending balance is wrong.',
  );
  final empty = cashFlowForecast({
    'payments': <dynamic>[],
    'expenses': <dynamic>[],
    'journals': <dynamic>[],
  }, now: DateTime(2026, 10, 23));
  check(
    empty['forecastAvailable'] == false && (empty['forecast'] as List).isEmpty,
    'Forecast was shown without transaction history.',
  );
  final duesOnly = cashFlowForecast({
    'sales': [
      {
        'id': 'opening-sale',
        'amount': 125,
        'paid': 25,
        'dueDate': '2026-11-05',
      },
    ],
  }, now: DateTime(2026, 10, 23));
  check(
    duesOnly['forecastAvailable'] == true &&
        (duesOnly['forecast'] as List).first['expectedReceiptsByDueDate'] ==
            100,
    'A due-only workspace did not expose an expected collection forecast.',
  );
  print('Cash flow forecast verifier passed.');
}
