import 'package:startup_app/core/gstr1_offline_csv.dart';
import 'package:startup_app/core/gstr1_workpapers.dart';
import 'package:startup_app/core/ecommerce_operator_supplies.dart';

void check(bool condition, String message) {
  if (!condition) throw StateError(message);
}

void main() {
  final data = <String, dynamic>{
    'business': {'gstin': '07ABCDE1234F1Z5', 'gstState': '07'},
    'contacts': [
      {'id': 'registered', 'name': 'Buyer, "One"', 'gstin': '29ABCDE1234F1Z5'},
      {'id': 'consumer', 'name': 'Walk-in', 'gstState': '29'},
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
          {
            'product': 'Packing',
            'hsn': '4819',
            'unit': 'piece',
            'quantity': 1,
            'taxRate': 0,
            'taxable': 0,
            'amount': 0,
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
            'unit': 'litre',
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
    ],
    'payments': [
      {
        'id': 'service-advance-1',
        'contact': 'Walk-in',
        'type': 'Received',
        'date': '2026-10-01T09:00:00.000Z',
        'gstr1ServiceAdvance': {
          'businessGstin': '07ABCDE1234F1Z5',
          'placeOfSupply': '07',
          'taxRate': 18,
          'taxableValue': 500,
          'cess': 0,
          'originalGrossValue': 590,
          'adjustments': [
            {
              'invoiceNumber': 'INV-ADV-ADJ',
              'invoiceDate': '2026-11-02T09:00:00.000Z',
              'taxableValue': 200,
              'cess': 0,
            },
          ],
        },
      },
    ],
    'returns': [
      {
        'id': 'cn1',
        'kind': 'sale',
        'number': 'CN-01',
        'originalId': 'b2cl',
        'date': '2026-10-04',
        'contactId': 'consumer',
        'amount': 112,
        'items': [
          {
            'product': 'Oil',
            'hsn': '1507',
            'unit': 'litre',
            'quantity': 1,
            'taxRate': 5,
            'taxable': 100,
            'igst': 12,
            'amount': 112,
          },
        ],
      },
      {
        'id': 'cn2',
        'kind': 'sale',
        'number': 'CN-02',
        'originalId': 'b2b',
        'date': '2026-10-05',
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
    ],
  };
  final workpaper = buildGstr1WorkpaperReport(data);
  final table15Review = buildEcommerceOperatorSupplyWorkpaper([
    {
      'section': 'URP2C',
      'supplyDate': '2026-10-04',
      'businessGstin': '07ABCDE1234F1Z5',
      'supplierGstin': '',
      'recipientGstin': '',
      'placeOfSupply': '27',
      'description': 'Passenger transport service',
      'hsn': '9964',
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
  ], businessGstin: '07ABCDE1234F1Z5');
  final export = buildGstr1OfflineCsvExport(
    workpaper,
    unregisteredCreditNoteTypes: {'CN-01': 'B2CL'},
    table15ReviewWorkpaper: table15Review,
  );
  check(export.files.containsKey('b2b,sez,de.csv'), 'B2B CSV is missing.');
  check(
    export.files['table15-review.csv']?.length == 2 &&
        export.files['table15-review.csv']![1][0] == 'URP2C' &&
        export.files['table15-review.csv']![1][13] == '100.00',
    'Table 15 review CSV was not included with the selected return export.',
  );
  check(
    export.files['at.csv']?.length == 2 &&
        export.files['at.csv']![1][0] == '07-Delhi' &&
        export.files['at.csv']![1][2] == '500.00' &&
        export.files['at.csv']![1][4] == '45.00' &&
        export.files['at.csv']![1][5] == '45.00' &&
        export.files['atadj.csv']?.length == 2 &&
        export.files['atadj.csv']![1][2] == '200.00',
    'Table 11 advance receipt or adjustment CSV is incorrect.',
  );
  check(
    export.files['eco.csv']?.length == 3 &&
        export.files['eco.csv']!.any(
          (row) =>
              row[0] == 'TCS' &&
              row[1] == '27ABCDE1234F1Z5' &&
              row[2] == '0.00' &&
              row[3] == '0.00',
        ) &&
        export.files['eco.csv']!.any(
          (row) =>
              row[0] == '9(5)' &&
              row[1] == '27ABCDE1234F1Z5' &&
              row[2] == '200.00' &&
              row[4] == '12.00' &&
              row[5] == '12.00',
        ),
    'Table 14 TCS/section 9(5) summaries or return netting were incorrect.',
  );
  check(
    export.files['b2b,sez,de.csv']!.first.length == 13,
    'B2B header differs from GSTN section template.',
  );
  check(
    export.files['b2b,sez,de.csv']![1][5] == '29-Karnataka',
    'Place of supply was not rendered as GSTN state code/name.',
  );
  check(
    export.files['b2b,sez,de.csv']![1][3] == '1-Oct-2026',
    'GSTN date format is incorrect.',
  );
  check(
    export.files['b2cl.csv']!.length == 2,
    'B2CL invoice was not exported.',
  );
  check(
    export.files['b2cs.csv']!.length == 2 &&
        export.files['b2cs.csv']![1][0] == 'OE',
    'B2CS summary was not exported as other outward supplies.',
  );
  check(
    export.files['cdnur.csv']![1][0] == 'B2CL',
    'Unregistered credit note original section was not retained.',
  );
  check(
    export.files['cdnr.csv']!.length == 2,
    'Registered credit note was not exported.',
  );
  final invoiceSummary = export.files['docs.csv']!
      .skip(1)
      .firstWhere((row) => row[0] == 'Invoices for outward supply');
  check(
    invoiceSummary[3] == '3' && invoiceSummary[4] == '0',
    'Document summary did not deduplicate item rows or report the active document count.',
  );
  check(
    export.files['hsn(b2b).csv']![1][2] == 'KGS-KILOGRAMS',
    'Known unit was not mapped to GSTN UQC.',
  );
  final explicitUqcWorkpaper = [
    for (final row in workpaper) [...row],
  ];
  final hsnB2bRow = explicitUqcWorkpaper.firstWhere(
    (row) => row[0] == 'HSN-B2B',
  );
  hsnB2bRow[10] = 'KGS-KILOGRAMS';
  final explicitUqc = buildGstr1OfflineCsvExport(
    explicitUqcWorkpaper,
    unregisteredCreditNoteTypes: {'CN-01': 'B2CL'},
  );
  check(
    explicitUqc.files['hsn(b2b).csv']![1][2] == 'KGS-KILOGRAMS' &&
        !explicitUqc.issues.any((issue) => issue.contains('KGS-KILOGRAMS')),
    'A user-supplied GSTN UQC code was not retained.',
  );
  final csv = encodeGstr1Csv(export.files['b2b,sez,de.csv']!);
  check(
    csv.contains('"Buyer, ""One"""'),
    'CSV quoting did not escape quotes and commas.',
  );
  check(
    csv.startsWith('\uFEFF"GSTIN/UIN of Recipient"'),
    'CSV is missing UTF-8 BOM and quoted header.',
  );

  final unknownUnit = <String, dynamic>{
    ...data,
    'sales': [
      {
        'id': 'bad-unit',
        'number': 'INV-U',
        'date': '2026-10-01',
        'contactId': 'local',
        'amount': 10,
        'items': [
          {
            'product': 'Sample',
            'hsn': '1234',
            'unit': 'crate',
            'quantity': 1,
            'taxRate': 0,
            'gstTreatment': 'Exempt',
            'taxable': 10,
            'amount': 10,
          },
        ],
      },
    ],
    'returns': const [],
  };
  final unknown = buildGstr1OfflineCsvExport(
    buildGstr1WorkpaperReport(unknownUnit),
  );
  check(
    unknown.issues.any((issue) => issue.contains('map it to a GSTN UQC')),
    'Unknown UQC did not produce a validation issue.',
  );
  final malformedHsnRows = [
    for (final row in buildGstr1WorkpaperReport(unknownUnit)) [...row],
  ];
  malformedHsnRows.firstWhere((row) => row[0] == 'HSN-B2C')[8] = 'ABC';
  final malformedHsn = buildGstr1OfflineCsvExport(malformedHsnRows);
  check(
    malformedHsn.issues.any((issue) => issue.contains('4, 6, or 8 digit code')),
    'Malformed HSN/SAC code did not produce a validation issue.',
  );
  print(
    'Verified GSTN section headers, invoice classification, date/POS mapping, credit-note type, UQC mapping, and CSV escaping.',
  );
}
