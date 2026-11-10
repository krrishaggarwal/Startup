import 'package:startup_app/core/gstr1_workpapers.dart';

void check(bool condition, String message) {
  if (!condition) throw StateError(message);
}

void main() {
  final data = <String, dynamic>{
    'business': {'gstin': '07ABCDE1234F1Z5', 'gstState': '07'},
    'ecommerceOperatorSupplies': [
      {
        'id': 'table15-1',
        'businessGstin': '07ABCDE1234F1Z5',
        'section': 'URP2B',
        'supplyDate': '2026-10-15',
        'documentNumber': 'ECO-15',
        'documentDate': '2026-10-15',
        'recipientGstin': '27ABCDE1234F1Z5',
        'placeOfSupply': '27',
        'hsn': '9964',
        'description': 'Passenger service',
        'unit': 'OTH',
        'quantity': 1,
        'taxRate': 18,
        'taxableValue': 100,
        'igst': 18,
        'cgst': 0,
        'sgst': 0,
        'cess': 0,
        'documentValue': 118,
      },
    ],
    'contacts': [
      {
        'id': 'registered',
        'name': 'Registered',
        'gstin': '29ABCDE1234F1Z5',
        'gstState': '29',
      },
      {'id': 'consumer', 'name': 'Consumer', 'gstState': '29'},
      {'id': 'local', 'name': 'Local', 'gstState': '07'},
    ],
    'sales': [
      {
        'id': 'b2b',
        'number': 'INV-01',
        'date': '2026-10-01',
        'contactId': 'registered',
        'eCommerceGstin': '27ABCDE1234F1Z5',
        'eCommerceLiability': 'TCS',
        'amount': 112,
        'items': [
          {
            'product': 'Rice',
            'hsn': '1006',
            'unit': 'kg',
            'quantity': 1,
            'taxRate': 12,
            'taxable': 100,
            'igst': 12,
            'amount': 112,
          },
        ],
      },
      {
        'id': 'exempt',
        'number': 'INV-EXEMPT',
        'date': '2026-10-01',
        'contactId': 'local',
        'amount': 500,
        'items': [
          {
            'product': 'Exempt grain',
            'hsn': '1006',
            'unit': 'kg',
            'quantity': 5,
            'taxRate': 0,
            'gstTreatment': 'Exempt',
            'taxable': 500,
            'amount': 500,
          },
        ],
      },
      {
        'id': 'non-gst',
        'number': 'INV-NONGST',
        'date': '2026-10-01',
        'contactId': 'registered',
        'amount': 800,
        'items': [
          {
            'product': 'Non-GST supply',
            'hsn': '2710',
            'unit': 'L',
            'quantity': 8,
            'taxRate': 0,
            'gstTreatment': 'Non-GST',
            'taxable': 800,
            'amount': 800,
          },
        ],
      },
      {
        'id': 'nil-rated',
        'number': 'INV-NIL',
        'date': '2026-10-01',
        'contactId': 'consumer',
        'amount': 320,
        'items': [
          {
            'product': 'Nil-rated supply',
            'hsn': '1006',
            'unit': 'kg',
            'quantity': 4,
            'taxRate': 0,
            'gstTreatment': 'Nil-rated',
            'taxable': 320,
            'amount': 320,
          },
        ],
      },
      {
        'id': 'b2cl',
        'number': 'INV-02',
        'date': '2026-10-02',
        'contactId': 'consumer',
        'amount': 150000,
        'items': [
          {
            'product': 'Oil',
            'hsn': '1507',
            'unit': 'L',
            'quantity': 100,
            'taxRate': 5,
            'taxable': 142857.14,
            'igst': 7142.86,
            'amount': 150000,
          },
        ],
      },
      {
        'id': 'b2cs',
        'number': 'INV-03',
        'date': '2026-10-03',
        'contactId': 'local',
        'eCommerceGstin': '27ABCDE1234F1Z5',
        'eCommerceLiability': '9(5)',
        'amount': 224,
        'items': [
          {
            'product': 'Rice',
            'hsn': '1006',
            'unit': 'kg',
            'quantity': 2,
            'taxRate': 12,
            'taxable': 200,
            'cgst': 12,
            'sgst': 12,
            'amount': 224,
          },
        ],
      },
      {
        'id': 'old-small',
        'number': 'INV-04',
        'date': '2024-07-15',
        'contactId': 'consumer',
        'amount': 200000,
        'items': [
          {
            'product': 'Oil',
            'hsn': '1507',
            'unit': 'L',
            'quantity': 100,
            'taxRate': 5,
            'taxable': 190476.19,
            'igst': 9523.81,
            'amount': 200000,
          },
        ],
      },
      {
        'id': 'branch-intrastate',
        'number': 'INV-05',
        'date': '2026-10-03',
        'businessGstin': '29ABCDE1234F1Z5',
        'contactId': 'consumer',
        'amount': 1000,
        'items': [
          {
            'product': 'Salt',
            'hsn': '2501',
            'unit': 'kg',
            'quantity': 10,
            'taxRate': 5,
            'taxable': 952.38,
            'cgst': 23.81,
            'sgst': 23.81,
            'amount': 1000,
          },
        ],
      },
    ],
    'payments': [
      {
        'id': 'service-advance-1',
        'contact': 'Registered',
        'type': 'Received',
        'date': '2026-09-20T09:00:00.000Z',
        'gstr1ServiceAdvance': {
          'businessGstin': '07ABCDE1234F1Z5',
          'placeOfSupply': '07',
          'taxRate': 18,
          'taxableValue': 1000,
          'cess': 0,
          'originalGrossValue': 1180,
          'adjustments': [
            {
              'invoiceNumber': 'INV-SAME-PERIOD',
              'invoiceDate': '2026-09-25T09:00:00.000Z',
              'taxableValue': 200,
              'cess': 0,
            },
            {
              'invoiceNumber': 'INV-LATER-PERIOD',
              'invoiceDate': '2026-10-03T09:00:00.000Z',
              'taxableValue': 300,
              'cess': 0,
            },
          ],
        },
      },
    ],
    'returns': [
      {
        'kind': 'sale',
        'number': 'CN-01',
        'originalId': 'b2b',
        'date': '2026-10-04',
        'contactId': 'registered',
        'amount': 112,
        'items': [
          {
            'product': 'Rice',
            'hsn': '1006',
            'unit': 'kg',
            'quantity': 1,
            'taxRate': 12,
            'taxable': 100,
            'igst': 12,
            'amount': 112,
          },
        ],
      },
      {
        'kind': 'sale',
        'number': 'CN-EXEMPT',
        'date': '2026-10-05',
        'contactId': 'local',
        'amount': 200,
        'items': [
          {
            'product': 'Exempt grain',
            'hsn': '1006',
            'unit': 'kg',
            'quantity': 2,
            'taxRate': 0,
            'gstTreatment': 'Exempt',
            'taxable': 200,
            'amount': 200,
          },
        ],
      },
    ],
  };
  final rows = buildGstr1WorkpaperReport(data);
  check(
    rows.any((row) => row[0] == 'TABLE15-URP2B' && row[13] == '100.00'),
    'Table 15 operator-side supplies were not included in GSTR-1 workpapers.',
  );
  final sections = rows.skip(1).map((row) => row[0]).toList();
  check(
    sections.contains('B2B'),
    'Registered invoice was not classified as B2B.',
  );
  check(
    sections.contains('B2CL'),
    'Post-August-2024 large interstate B2C was not classified B2CL.',
  );
  check(
    sections.contains('B2CS-DETAIL'),
    'Small/intrastate B2C detail is missing.',
  );
  check(sections.contains('B2CS-SUMMARY'), 'B2CS consolidation is missing.');
  check(
    sections.contains('ECO14-TCS') && sections.contains('ECO14-TCS-SUMMARY'),
    'E-commerce TCS supply did not appear in the Table 14 workpaper.',
  );
  check(
    rows.any(
      (row) =>
          row[0] == 'ECO14-TCS-SUMMARY' &&
          row[5] == '27ABCDE1234F1Z5' &&
          row[13] == '0.00' &&
          row[16] == '0.00',
    ),
    'Linked sales return was not netted against the Table 14 operator summary.',
  );
  check(
    rows.any(
      (row) =>
          row[0] == 'ECO14-9(5)-SUMMARY' &&
          row[5] == '27ABCDE1234F1Z5' &&
          row[13] == '200.00' &&
          row[14] == '12.00' &&
          row[15] == '12.00',
    ),
    'Table 14 section 9(5) workpaper did not summarize taxable value and tax heads.',
  );
  check(
    rows.any(
          (row) =>
              row[0] == 'TABLE11A-SUMMARY' &&
              row[1] == '2026-09' &&
              row[13] == '800.00' &&
              row[14] == '72.00' &&
              row[15] == '72.00',
        ) &&
        rows.any(
          (row) =>
              row[0] == 'TABLE11B-SUMMARY' &&
              row[1] == '2026-10' &&
              row[13] == '300.00' &&
              row[14] == '27.00' &&
              row[15] == '27.00',
        ),
    'Table 11 receipts were not netted for same-period invoices or adjusted in a later period.',
  );
  final octoberOnly = buildGstr1WorkpaperReport(
    data,
    from: DateTime(2026, 10, 1),
    through: DateTime(2026, 10, 31),
  );
  check(
    octoberOnly.any(
          (row) =>
              row[0] == 'TABLE11B-SUMMARY' &&
              row[1] == '2026-10' &&
              row[13] == '300.00',
        ) &&
        !octoberOnly.any((row) => row[0] == 'TABLE11A-SUMMARY'),
    'A later-period advance adjustment was not exported independently of its receipt period.',
  );
  check(
    rows.any((row) => row[0] == 'B2CS-DETAIL' && row[2] == '29ABCDE1234F1Z5'),
    'Branch GSTIN state was not used for intra/inter-state classification.',
  );
  check(
    sections.contains('CDNR'),
    'Registered customer credit note was not classified.',
  );
  check(
    sections.contains('TABLE8-NILRATED') &&
        sections.contains('TABLE8-EXEMPT') &&
        sections.contains('TABLE8-NONGST'),
    'Nil-rated, exempt, or non-GST supply details were not classified for Table 8.',
  );
  check(
    rows.any(
      (row) =>
          row[0] == 'TABLE8-SUMMARY' &&
          row[3] == 'Intra-state to unregistered person' &&
          row[8] == 'EXEMPT' &&
          row[18] == '300.00',
    ),
    'Table 8 exempt supplies did not net the credit note in the correct supply category.',
  );
  check(
    rows.any(
      (row) =>
          row[0] == 'TABLE8-SUMMARY' &&
          row[3] == 'Inter-state to registered person' &&
          row[8] == 'NONGST' &&
          row[18] == '800.00',
    ),
    'Table 8 non-GST supplies did not preserve their place-of-supply/recipient group.',
  );
  check(
    rows.any(
      (row) =>
          row[0] == 'TABLE8-SUMMARY' &&
          row[3] == 'Inter-state to unregistered person' &&
          row[8] == 'NILRATED' &&
          row[18] == '320.00',
    ),
    'Table 8 nil-rated supplies were not summarized separately.',
  );
  check(
    rows.any((row) => row[0] == 'CDNR' && row[13] == '100.00'),
    'Credit note workpaper should report the note value as a positive document amount.',
  );
  check(
    sections.contains('HSN-B2B') && sections.contains('HSN-B2C'),
    'HSN B2B/B2C summaries are missing.',
  );
  check(
    rows.skip(1).any((row) => row[0] == 'B2CS-SUMMARY' && row[1] == '2024-07'),
    'Pre-August-2024 threshold window was not represented as small B2C.',
  );
  check(
    rows.skip(1).any((row) => row[0] == 'HSN-B2B' && row[8] == '1006'),
    'HSN quantities/taxable values were not summarized for B2B.',
  );
  check(
    rows.any(
      (row) => row[0] == 'HSN-B2B' && row[8] == '1006' && row[11] == '0.0',
    ),
    'HSN summary did not net the reported credit note against outward quantity.',
  );
  check(
    rows.any(
      (row) =>
          row[0] == 'HSN-B2C' &&
          row[8] == '1006' &&
          row[12] == '0.0' &&
          row[11] == '7.0' &&
          row[13] == '620.00',
    ),
    'A Table 8 exempt credit note did not reduce the aggregated unregistered HSN quantity and value.',
  );
  final filtered = buildGstr1WorkpaperReport(
    data,
    from: DateTime(2026, 10),
    through: DateTime(2026, 10, 3),
  );
  check(
    filtered.skip(1).every((row) => row[1] == '2026-10'),
    'Date filtering included a document outside the selected period.',
  );
  final branchRows = buildGstr1WorkpaperReport(
    data,
    businessGstin: '29ABCDE1234F1Z5',
  );
  check(
    branchRows.skip(1).every((row) => row[2] == '29ABCDE1234F1Z5'),
    'Selecting a branch GSTIN leaked another registration into GSTR-1 workpapers.',
  );
  print(
    'GSTR-1 workpaper classification, threshold, credit-note, HSN, date, and GSTIN filters verified.',
  );
}
