import 'package:startup_app/core/gst_reconciliation.dart';

void check(bool condition, String message) {
  if (!condition) throw StateError(message);
}

void main() {
  final supplierGstin = '29ABCDE1234F1Z5';
  final data = <String, dynamic>{
    'business': {'gstin': '07ABCDE1234F1Z5'},
    'contacts': [
      {
        'id': 'supplier-1',
        'name': 'Supplier A',
        'type': 'Supplier',
        'gstin': supplierGstin,
      },
    ],
    'purchases': [
      {
        'id': 'purchase-1',
        'number': 'ABC/2026/1',
        'contactId': 'supplier-1',
        'date': '2026-02-03T10:00:00',
        'items': [
          {
            'taxable': 100.0,
            'cgst': 9.0,
            'sgst': 9.0,
            'igst': 0.0,
            'cess': 0.0,
          },
        ],
      },
      {
        'id': 'purchase-2',
        'number': 'LOCAL-2',
        'contactId': 'supplier-1',
        'date': '2026-02-10T10:00:00',
        'items': [
          {'taxable': 50.0, 'cgst': 4.5, 'sgst': 4.5},
        ],
      },
      {
        'id': 'purchase-branch',
        'number': 'ABC/2026/1',
        'contactId': 'supplier-1',
        'businessGstin': '27ABCDE1234F1Z5',
        'date': '2026-02-03T10:00:00',
        'items': [
          {
            'taxable': 100.0,
            'cgst': 9.0,
            'sgst': 9.0,
            'igst': 0.0,
            'cess': 0.0,
          },
        ],
      },
    ],
    'gst2bRecords': [
      {
        'statementType': 'GSTR-2A',
        'supplierGstin': supplierGstin,
        'documentType': 'Invoice',
        'documentNumber': 'ABC/2026/1',
        'documentDate': '2026-02-03',
        'statementPeriod': '2026-02',
        'taxable': 100.0,
        'cgst': 9.0,
        'sgst': 9.0,
      },
      {
        'supplierGstin': supplierGstin,
        'documentType': 'Invoice',
        'documentNumber': 'ABC 2026/1',
        'documentDate': '03/02/2026',
        'statementPeriod': '2026-02',
        'taxable': 100.0,
        'cgst': 9.0,
        'sgst': 9.0,
        'igst': 0.0,
        'cess': 0.0,
      },
      {
        'supplierGstin': supplierGstin,
        'documentType': 'Invoice',
        'documentNumber': 'OTHER-1',
        'documentDate': '2026-02-11',
        'statementPeriod': '2026-02',
        'taxable': 25.0,
        'cgst': 2.25,
        'sgst': 2.25,
      },
      {
        'businessGstin': '27ABCDE1234F1Z5',
        'supplierGstin': supplierGstin,
        'documentType': 'Invoice',
        'documentNumber': 'ABC/2026/1',
        'documentDate': '2026-02-03',
        'statementPeriod': '2026-02',
        'taxable': 100.0,
        'cgst': 9.0,
        'sgst': 9.0,
        'igst': 0.0,
        'cess': 0.0,
      },
    ],
  };
  final report = buildGstr2bReconciliationReport(data);
  check(
    report.length == 5,
    'Expected two matches, one branch match, and two unmatched documents.',
  );
  check(report[1][0] == 'Exact match', 'Exact GSTN-style match was missed.');
  check(
    report[1][7] == '100.00' && report[1][8] == '100.00',
    'Matched taxable values are incorrect.',
  );
  check(
    report.any(
      (row) =>
          row[0] == 'Exact match' &&
          row[1] == 'ABC/2026/1' &&
          row.last == '27ABCDE1234F1Z5',
    ),
    'A branch purchase was matched to another registration\'s GSTR-2B rows.',
  );
  check(
    report.any((row) => row[0] == 'Purchase register not in GSTR-2B'),
    'A purchase missing from GSTR-2B was not identified.',
  );
  check(
    report.any((row) => row[0] == 'GSTR-2B not in purchase register'),
    'A portal-only document was not identified.',
  );
  final gstr2aReport = buildGstrPurchaseReconciliationReport(
    data,
    statementType: 'GSTR-2A',
  );
  check(
    gstr2aReport[1][0] == 'Exact match' &&
        gstr2aReport[1][2] == 'ABC/2026/1' &&
        gstr2aReport.every((row) => !row[0].contains('GSTR-2B')),
    'GSTR-2A matching mixed records from the GSTR-2B source.',
  );
  final periodReport = buildGstr2bReconciliationReport(
    data,
    from: DateTime(2026, 2, 10),
    through: DateTime(2026, 2, 28),
  );
  check(
    periodReport.any((row) => row[0] == 'Purchase register not in GSTR-2B') &&
        periodReport.every((row) => row[1] != 'ABC/2026/1'),
    'Purchase reconciliation ignored its selected date range.',
  );

  final mismatch = buildGstr2bReconciliationReport(
    data,
    portalRows: [
      {
        'supplierGstin': supplierGstin,
        'documentType': 'Invoice',
        'documentNumber': 'ABC/2026/1',
        'documentDate': '2026-02-04',
        'taxable': 102.0,
        'cgst': 9.18,
        'sgst': 9.18,
        'statementPeriod': '2026-02',
      },
    ],
  );
  check(
    mismatch[1][0] == 'Mismatch' && mismatch[1][10].contains('differs'),
    'A purchase with changed date and values was not flagged as a mismatch.',
  );
  var toleranceRejected = false;
  try {
    buildGstr2bReconciliationReport(data, tolerance: 11);
  } on FormatException {
    toleranceRejected = true;
  }
  check(toleranceRejected, 'Out-of-range tax tolerance was accepted.');
  print(
    'GSTR-2B exact, unmatched, mismatch, date, and tolerance checks passed.',
  );
}
