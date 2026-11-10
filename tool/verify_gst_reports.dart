import 'package:startup_app/core/gst_reports.dart';

void check(bool condition, String message) {
  if (!condition) throw StateError(message);
}

void main() {
  final data = <String, dynamic>{
    'business': {'gstin': '07ABCDE1234F1Z5', 'gstState': '07'},
    'contacts': [
      {
        'id': 'c1',
        'name': 'Buyer Ltd',
        'type': 'Customer',
        'gstin': '29ABCDE1234F1Z5',
        'gstState': '29',
      },
    ],
    'sales': [
      {
        'id': 's1',
        'number': 'INV-001',
        'date': '2026-10-05T10:00:00',
        'contactId': 'c1',
        'contact': 'Buyer Ltd',
        'amount': 322,
        'status': 'Paid',
        'items': [
          {
            'product': 'Rice',
            'quantity': 1,
            'unit': 'kg',
            'taxRate': 12,
            'taxable': 100,
            'tax': 12,
            'igst': 12,
            'amount': 112,
            'taxType': 'Inter-state',
            'hsn': '1006',
          },
          {
            'product': 'Oil',
            'quantity': 2,
            'unit': 'L',
            'taxRate': 5,
            'taxable': 200,
            'tax': 10,
            'igst': 10,
            'amount': 210,
            'taxType': 'Inter-state',
            'hsn': '1507',
          },
        ],
      },
    ],
    'returns': [
      {
        'number': 'SRT-001',
        'originalNumber': 'INV-001',
        'date': '2026-10-15T10:00:00',
        'contactId': 'c1',
        'contact': 'Buyer Ltd',
        'kind': 'sale',
        'items': [
          {
            'product': 'Rice',
            'quantity': 1,
            'taxRate': 12,
            'taxable': 100,
            'cgst': 0,
            'sgst': 0,
            'igst': 12,
            'amount': 112,
            'taxType': 'Inter-state',
          },
        ],
      },
    ],
  };
  final register = buildGstOutwardRegister(data);
  check(register.length == 4, 'Register must have a header and three lines.');
  check(register[1][4] == '07ABCDE1234F1Z5', 'Supplier GSTIN missing.');
  check(register[1][1] == 'INV-001', 'Outward document number is incorrect.');
  check(register[1][5] == '29ABCDE1234F1Z5', 'Recipient GSTIN missing.');
  check(register[1][9] == 'Inter-state', 'Tax classification missing.');
  check(register[3][0].contains('credit note'), 'Sales return was not shown.');
  check(
    register[3][15] == '-100.00',
    'Credit note taxable value is not negative.',
  );
  final periodRegister = buildGstOutwardRegister(
    data,
    from: DateTime(2026, 10, 10),
    through: DateTime(2026, 10, 20),
  );
  check(
    periodRegister.length == 2 && periodRegister[1][1] == 'SRT-001',
    'Outward register ignored the inclusive report date range.',
  );
  final summary = buildGstr3bOutwardSummary(data);
  check(summary.length == 3, 'Monthly tax summary grouping is incorrect.');
  final twelvePercent = summary.skip(1).firstWhere((row) => row[3] == '12.0');
  check(
    twelvePercent[4] == '0.00' && twelvePercent[7] == '0.00',
    'Return did not offset its outward tax.',
  );
  final fivePercent = summary.skip(1).firstWhere((row) => row[3] == '5.0');
  check(
    fivePercent[4] == '200.00' && fivePercent[7] == '10.00',
    'Outward tax aggregation is incorrect.',
  );
  final periodSummary = buildGstr3bOutwardSummary(
    data,
    from: DateTime(2026, 10, 10),
    through: DateTime(2026, 10, 20),
  );
  check(
    periodSummary.length == 2 && periodSummary[1][4] == '-100.00',
    'GSTR-3B working summary ignored its date range.',
  );
  final readiness = buildGstFilingReadinessReport(data);
  check(
    readiness.first.length == 6 &&
        readiness.any((row) => row[2] == 'Not supported') &&
        readiness.any(
          (row) =>
              row[1] == 'Credit note SRT-001' && row[3] == 'HSN/SAC is missing',
        ),
    'GST filing-readiness report did not identify missing fields and unsupported sections.',
  );
  final duplicateData = Map<String, dynamic>.from(data)
    ..['sales'] = [
      ...(data['sales'] as List),
      {
        ...((data['sales'] as List).first as Map),
        'id': 's2',
        'date': '2026-11-02',
      },
    ];
  check(
    buildGstFilingReadinessReport(duplicateData)
        .any((row) => row[3] == 'Duplicate document number in financial year'),
    'GST readiness report did not flag a duplicate annual document number.',
  );
  final tallyNumberData = Map<String, dynamic>.from(data)
    ..['sales'] = [
      {
        ...((data['sales'] as List).first as Map),
        'number': 'TALLY-S-101-2026',
        'sourceVoucherNumber': 'S-101',
        'legacyImported': true,
      },
    ];
  check(
    buildGstOutwardRegister(tallyNumberData)[1][1] == 'S-101',
    'Tally outward register did not use the original voucher number.',
  );
  final invalidNumberData = Map<String, dynamic>.from(data)
    ..['sales'] = [
      {
        ...((data['sales'] as List).first as Map),
        'number': 'INVOICE_NUMBER_TOO_LONG',
      },
    ];
  check(
    buildGstFilingReadinessReport(
      invalidNumberData,
    ).any((row) => row[3] == 'Document number does not meet GST serial format'),
    'GST readiness report did not flag an invalid document serial.',
  );
  final periodReadiness = buildGstFilingReadinessReport(
    data,
    from: DateTime(2026, 10, 10),
    through: DateTime(2026, 10, 20),
  );
  check(
    periodReadiness.any((row) => row[1] == 'Credit note SRT-001') &&
        periodReadiness.every((row) => row[1] != 'Invoice INV-001'),
    'GST readiness report did not respect the selected date range.',
  );
  final incomplete = Map<String, dynamic>.from(data)
    ..['business'] = <String, dynamic>{};
  check(
    buildGstFilingReadinessReport(incomplete)
        .any((row) => row[0] == 'Business' && row[2] == 'Blocking'),
    'GST readiness report did not flag a missing business GSTIN.',
  );
  print('GST outward, monthly summary, and filing-readiness reports verified.');
}
