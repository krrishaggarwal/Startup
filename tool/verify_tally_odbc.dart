import 'package:startup_app/core/tally_odbc.dart';
import 'package:startup_app/core/tally_voucher_import.dart';

void main() async {
  const client = TallyOdbcClient();
  try {
    await client.readTable(dsn: 'other-data-source', table: 'Ledger');
    throw StateError('ODBC DSN validation accepted an unapproved name.');
  } on FormatException {
    // User-controlled text must not be able to alter the connection string.
  }
  try {
    await client.readTable(dsn: 'TallyODBC64_9000', table: 'Users');
    throw StateError('ODBC table allow-list accepted a non-import table.');
  } on FormatException {
    // Query table names are fixed to the three supported Tally collections.
  }

  final products = tallyOdbcMasterRows([
    {
      r'$Name': 'Widget',
      r'$PartNo': 'W-1',
      r'$Parent': 'Finished Goods',
      r'$BaseUnits': 'pcs',
      r'$OpeningRate': '12.50',
      r'$ClosingBalance': '8 pcs',
      r'$GSTHSNCode': '1234',
    },
  ], importType: 'Products');
  if (products.length != 2 ||
      products[1][0] != 'Widget' ||
      products[1][1] != 'W-1' ||
      products[1][6] != '8 pcs' ||
      products[1][9] != '1234') {
    throw StateError('ODBC stock item columns were not mapped correctly.');
  }

  final customers = tallyOdbcMasterRows([
    {
      r'$Name': 'Acme Retail',
      r'$Parent': 'Sundry Debtors',
      r'$LedgerPhone': '9876543210',
      r'$PartyGSTIN': '27ABCDE1234F1Z5',
      r'$ClosingBalance': '1500.00 Dr',
    },
    {r'$Name': 'Acme Supply', r'$Parent': 'Sundry Creditors'},
  ], importType: 'Customers');
  if (customers.length != 2 ||
      customers[1][0] != 'Acme Retail' ||
      customers[1][1] != '9876543210' ||
      customers[1][5] != '1500.00' ||
      customers[1][6] != 'Dr') {
    throw StateError('ODBC customer ledger filtering or mapping failed.');
  }

  final vouchers = tallyOdbcVoucherRows([
    {
      r'$VoucherTypeName': 'Sales',
      r'$VoucherNumber': 'S-10',
      r'$Date': '20261001',
      r'$PartyLedgerName': 'Acme Retail',
      r'$Amount': '-125.50',
      r'$Narration': 'Cash sale',
      r'$Reference': 'Order 14',
    },
    {
      r'$VoucherTypeName': 'Purchase',
      r'$VoucherNumber': 'P-11',
      r'$Date': '20261002',
      r'$Amount': '10',
    },
  ], kind: 'Sales');
  if (vouchers.length != 1 ||
      vouchers.single['date'] != '2026-10-01' ||
      vouchers.single['amount'] != 125.5) {
    throw StateError('ODBC voucher type, date, or amount mapping failed.');
  }
  final otherVouchers = tallyOdbcVoucherRows([
    {
      r'$VoucherTypeName': 'Stock Journal',
      r'$VoucherNumber': 'SJ-12',
      r'$Date': '20261003',
      r'$Amount': '0',
      r'$Narration': 'Warehouse transfer',
    },
    {
      r'$VoucherTypeName': 'Sales',
      r'$VoucherNumber': 'S-13',
      r'$Date': '20261004',
      r'$Amount': '10',
    },
    {
      r'$VoucherTypeName': 'Stock Journal',
      r'$VoucherNumber': 'SJ-CANCELLED',
      r'$Date': '20261005',
      r'$Amount': '0',
      r'$IsCancelled': 'Yes',
    },
  ], kind: 'Other vouchers');
  if (otherVouchers.length != 1 ||
      otherVouchers.single['sourceType'] != 'Stock Journal') {
    throw StateError('ODBC other-voucher filtering failed.');
  }
  final archivedOther = mergeTallyOdbcVoucherHistory(
    {'legacyVoucherHistory': <dynamic>[]},
    vouchers: otherVouchers,
    kind: 'Other vouchers',
    actor: 'Owner',
    createId: () => 'odbc-other',
  );
  if (archivedOther.imported != 1 ||
      (archivedOther.data['legacyVoucherHistory'] as List)
              .single['summaryOnly'] !=
          true) {
    throw StateError('ODBC other voucher was not archived as history.');
  }
  var id = 0;
  final imported = mergeTallyOdbcVoucherHistory(
    {'sales': <dynamic>[], 'legacyVoucherHistory': <dynamic>[]},
    vouchers: vouchers,
    kind: 'Sales',
    actor: 'Owner',
    createId: () => 'odbc-${++id}',
  );
  final history = imported.data['legacyVoucherHistory'] as List;
  if (imported.imported != 1 ||
      history.single['summaryOnly'] != true ||
      history.single['sourceTransport'] != 'ODBC' ||
      '${history.single['sourceFields'][r'$Reference']}' != 'Order 14' ||
      (imported.data['sales'] as List).isNotEmpty) {
    throw StateError('ODBC history was posted instead of archived.');
  }
  final exportedOdbc = buildTallyVoucherHistoryExportRows(history.cast<Map>());
  if (!exportedOdbc[1][9].contains('Order 14') ||
      exportedOdbc[1][6] != 'ODBC') {
    throw StateError('ODBC voucher fields were lost from the history export.');
  }
  final duplicate = mergeTallyOdbcVoucherHistory(
    imported.data,
    vouchers: vouchers,
    kind: 'Sales',
    actor: 'Owner',
    createId: () => 'duplicate',
  );
  if (duplicate.imported != 0 ||
      duplicate.skipped != 1 ||
      (duplicate.data['legacyVoucherHistory'] as List).length != 1) {
    throw StateError('Repeated Tally voucher import was not deduplicated.');
  }

  final csv = tallyOdbcRowsAsCsv([
    ['Name', 'Address'],
    ['A, B Traders', 'Shop "One"'],
  ]);
  if (!csv.contains('"A, B Traders"') || !csv.contains('"Shop ""One"""')) {
    throw StateError('ODBC row CSV quoting failed.');
  }
  print('Tally ODBC mapping and safe history checks passed.');
}
