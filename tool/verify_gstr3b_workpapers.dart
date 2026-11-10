import 'package:startup_app/core/gstr3b_workpapers.dart';

void check(bool condition, String message) {
  if (!condition) throw StateError(message);
}

void main() {
  final data = <String, dynamic>{
    'business': {'gstin': '07ABCDE1234F1Z5'},
    'ecommerceOperatorSupplies': [
      {
        'id': 'table15-1',
        'businessGstin': '07ABCDE1234F1Z5',
        'section': 'URP2B',
        'supplyDate': '2026-10-13',
        'documentNumber': 'ECO-15',
        'taxableValue': 100,
        'igst': 18,
        'cgst': 0,
        'sgst': 0,
        'cess': 0,
      },
    ],
    'sales': [
      {
        'id': 'sale-1',
        'date': '2026-10-05',
        'amount': 118,
        'items': [
          {'taxable': 100, 'cgst': 9, 'sgst': 9, 'taxRate': 18},
        ],
      },
      {
        'id': 'branch-sale',
        'businessGstin': '27ABCDE1234F1Z5',
        'date': '2026-10-12',
        'amount': 118,
        'items': [
          {'taxable': 100, 'igst': 18, 'taxRate': 18},
        ],
      },
      {
        'id': 'operator-tax-sale',
        'date': '2026-10-07',
        'amount': 118,
        'eCommerceGstin': '27ABCDE1234F1Z5',
        'eCommerceLiability': '9(5)',
        'items': [
          {'taxable': 100, 'cgst': 9, 'sgst': 9, 'taxRate': 18},
        ],
      },
      {
        'id': 'exempt-sale',
        'date': '2026-10-05',
        'amount': 300,
        'items': [
          {
            'taxable': 300,
            'cgst': 0,
            'sgst': 0,
            'igst': 0,
            'taxRate': 0,
            'gstTreatment': 'Exempt',
          },
        ],
      },
      {
        'id': 'non-gst-sale',
        'date': '2026-10-05',
        'amount': 100,
        'items': [
          {
            'taxable': 100,
            'cgst': 0,
            'sgst': 0,
            'igst': 0,
            'taxRate': 0,
            'gstTreatment': 'Non-GST',
          },
        ],
      },
    ],
    'purchases': [
      {
        'id': 'purchase-1',
        'date': '2026-10-06',
        'amount': 236,
        'items': [
          {
            'taxable': 200,
            'cgst': 18,
            'sgst': 18,
            'taxRate': 18,
            'taxType': 'Intra-state',
          },
        ],
      },
    ],
    'returns': [
      {
        'id': 'sale-return-1',
        'kind': 'sale',
        'date': '2026-10-10',
        'items': [
          {'taxable': 20, 'cgst': 1.8, 'sgst': 1.8, 'taxRate': 18},
        ],
      },
      {
        'id': 'operator-tax-return',
        'kind': 'sale',
        'originalId': 'operator-tax-sale',
        'date': '2026-10-11',
        'items': [
          {'taxable': 20, 'cgst': 1.8, 'sgst': 1.8, 'taxRate': 18},
        ],
      },
      {
        'id': 'exempt-return',
        'kind': 'sale',
        'date': '2026-10-10',
        'items': [
          {
            'taxable': 50,
            'cgst': 0,
            'sgst': 0,
            'igst': 0,
            'taxRate': 0,
            'gstTreatment': 'Exempt',
          },
        ],
      },
      {
        'id': 'purchase-return-1',
        'kind': 'purchase',
        'date': '2026-10-11',
        'items': [
          {
            'taxable': 50,
            'cgst': 4.5,
            'sgst': 4.5,
            'taxRate': 18,
            'taxType': 'Intra-state',
          },
        ],
      },
    ],
    'gst2bRecords': [
      {
        'statementType': 'GSTR-2B',
        'businessGstin': '27ABCDE1234F1Z5',
        'supplierGstin': '29ABCDE1234F1Z5',
        'documentType': 'Invoice',
        'documentNumber': 'SUP-01',
        'statementPeriod': '2026-10',
        'taxable': 300,
        'cgst': 0,
        'sgst': 0,
        'igst': 54,
        'cess': 0,
      },
      {
        'statementType': 'GSTR-2A',
        'businessGstin': '27ABCDE1234F1Z5',
        'supplierGstin': '29ABCDE1234F1Z5',
        'documentType': 'Invoice',
        'documentNumber': 'IGNORE-2A',
        'statementPeriod': '2026-10',
        'taxable': 1000,
        'igst': 180,
      },
      {
        'statementType': 'GSTR-2B',
        'supplierGstin': '29ABCDE1234F1Z5',
        'documentType': 'Invoice',
        'documentNumber': 'PRIOR-PERIOD',
        'statementPeriod': '2026-09',
        'taxable': 500,
        'igst': 90,
      },
    ],
  };
  final rows = buildGstr3bWorkpaperReport(data);
  final outward = rows.firstWhere(
    (row) => row[2].startsWith('Outward invoices'),
  );
  final table15 = rows.firstWhere(
    (row) => row[2].startsWith('E-commerce operator liability · Table 15'),
  );
  check(
    table15[3] == '100.00' && table15[4] == '18.00' && table15[8] == '1',
    'Table 15 operator liability was not included in its separate GSTR-3B reconciliation category.',
  );
  final credit = rows.firstWhere(
    (row) => row[2].startsWith('Sales credit notes — review'),
  );
  final purchase = rows.firstWhere(
    (row) => row[2].startsWith('Recorded purchase tax'),
  );
  final purchaseReturn = rows.firstWhere(
    (row) => row[2].startsWith('Purchase returns'),
  );
  check(
    outward[3] == '100.00' && outward[6] == '9.00',
    'Outward tax heads incorrectly include supplies where the ECO pays tax.',
  );
  final operatorTax = rows.firstWhere(
    (row) => row[2].startsWith('E-commerce 9(5) supplier credit notes'),
  );
  check(
    operatorTax[3] == '-20.00' &&
        operatorTax[5] == '-1.80' &&
        operatorTax[6] == '-1.80' &&
        operatorTax.last.contains('Table 14(b)') &&
        operatorTax.last.contains('ECO pays the tax'),
    'Section 9(5) supplier sales returns were not isolated from supplier tax liability: $operatorTax',
  );
  final operatorTaxSale = rows.firstWhere(
    (row) => row[2].startsWith('E-commerce 9(5) supplier supplies'),
  );
  check(
    operatorTaxSale[3] == '100.00' &&
        operatorTaxSale[5] == '9.00' &&
        operatorTaxSale[6] == '9.00' &&
        operatorTaxSale.last.contains('Table 3.1.1(ii)'),
    'Section 9(5) supplier supplies were not isolated in the GSTR-3B workpaper.',
  );
  check(
    credit[3] == '-20.00' && credit[6] == '-1.80',
    'Sales credit note adjustment is incorrect.',
  );
  check(
    purchase[3] == '200.00' && purchase[5] == '18.00',
    'Purchase tax was not recorded by head.',
  );
  check(
    purchaseReturn[3] == '-50.00' && purchaseReturn[5] == '-4.50',
    'Purchase return adjustment is incorrect.',
  );
  check(
    purchase[2].contains('not eligible ITC'),
    'Purchase tax must never be represented as eligible ITC.',
  );
  final exemptOutward = rows.firstWhere(
    (row) => row[2].startsWith('Outward nil-rated/exempt supplies'),
  );
  final nonGstOutward = rows.firstWhere(
    (row) => row[2].startsWith('Outward non-GST supplies'),
  );
  final exemptCredit = rows.firstWhere(
    (row) => row[2].startsWith('Sales credit notes — nil-rated/exempt'),
  );
  check(
    exemptOutward[3] == '300.00' &&
        exemptCredit[3] == '-50.00' &&
        exemptOutward.last.contains('Exempt') &&
        exemptCredit[2].contains('3.1(c)'),
    'Exempt outward supplies or sales credit notes were not classified for GSTR-3B 3.1(c).',
  );
  check(
    nonGstOutward[3] == '100.00' && nonGstOutward[2].contains('3.1(e)'),
    'Non-GST outward supplies were not classified for GSTR-3B 3.1(e).',
  );
  final portal2b = rows.firstWhere(
    (row) => row[0] == '2026-10' && row[2].startsWith('GSTR-2B invoices'),
  );
  check(
    portal2b[1] == '27ABCDE1234F1Z5' &&
        portal2b[3] == '300.00' &&
        portal2b[4] == '54.00' &&
        portal2b[2].contains('not eligible ITC') &&
        portal2b.last.contains('reconcile against purchases'),
    'Imported GSTR-2B tax was not included as a separate, registration-specific source total.',
  );
  check(
    !rows.any((row) => row[0] == '2026-10' && row[3] == '1000.00'),
    'GSTR-2A records leaked into the GSTR-3B workpaper.',
  );
  check(
    rows.any((row) => row[0] == 'Coverage' && row.last.contains('reversals')),
    'Unsupported table coverage was not disclosed.',
  );
  final filtered = buildGstr3bWorkpaperReport(
    data,
    from: DateTime(2026, 10, 6),
    through: DateTime(2026, 10, 10),
  );
  check(
    filtered
        .skip(1)
        .where((row) => row[0] != 'Coverage')
        .every((row) => row[0] == '2026-10' && row[8] == '1'),
    'Date range did not exclude out-of-range transactions.',
  );
  final branchRows = buildGstr3bWorkpaperReport(
    data,
    businessGstin: '27ABCDE1234F1Z5',
  );
  final branchDocuments = branchRows
      .skip(1)
      .where((row) => row[0] != 'Coverage');
  check(
    branchDocuments.isNotEmpty &&
        branchDocuments.every((row) => row[1] == '27ABCDE1234F1Z5') &&
        branchDocuments.any((row) => row[2].startsWith('Outward invoices')) &&
        branchDocuments.any((row) => row[2].startsWith('GSTR-2B invoices')),
    'Selecting a branch GSTIN did not isolate its ledgers and imported statement totals.',
  );
  print(
    'GSTR-3B tax workpaper, returns, eligibility labels, date, and GSTIN filters verified.',
  );
}
