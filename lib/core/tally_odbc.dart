import 'dart:convert';

import 'opening_balances.dart';

import 'dart:io';
import 'dart:typed_data';

/// Read-only access to the Tally ODBC server on Windows.
///
/// The SQL statement is selected from a fixed allow-list. No caller-provided
/// SQL or connection-string fragments are passed to the ODBC driver.
class TallyOdbcClient {
  const TallyOdbcClient({this.timeout = const Duration(seconds: 60)});

  final Duration timeout;

  Future<List<Map<String, dynamic>>> readTable({
    required String dsn,
    required String table,
  }) async {
    if (!Platform.isWindows) {
      throw UnsupportedError('Tally ODBC import is available on Windows only.');
    }
    if (!RegExp(r'^TallyODBC(?:64)?_[0-9]{1,5}$').hasMatch(dsn)) {
      throw const FormatException(
        'Use the Tally ODBC data source name, for example TallyODBC64_9000.',
      );
    }
    if (!const {'Ledger', 'StockItem', 'Vouchers'}.contains(table)) {
      throw const FormatException('Unsupported Tally ODBC table.');
    }

    final script = _powershellScript(dsn, table);
    final encoded = base64.encode(_utf16LittleEndian(script));
    final result = await Process.run('powershell.exe', [
      '-NoLogo',
      '-NoProfile',
      '-NonInteractive',
      '-EncodedCommand',
      encoded,
    ], runInShell: false).timeout(timeout);
    if (result.exitCode != 0) {
      final detail = '${result.stderr}'.trim();
      throw FormatException(
        detail.isEmpty
            ? 'Tally ODBC query failed. Confirm Tally is open, ODBC is enabled, and the 64-bit DSN is installed.'
            : 'Tally ODBC query failed: $detail',
      );
    }
    final decoded = jsonDecode('${result.stdout}');
    if (decoded is! List) {
      throw const FormatException('Tally ODBC returned an invalid response.');
    }
    return decoded
        .whereType<Map>()
        .map((row) => row.map((key, value) => MapEntry('$key', value)))
        .toList();
  }
}

/// Maps Tally ODBC rows into the same reviewable import grid as CSV/XML.
List<List<String>> tallyOdbcMasterRows(
  List<Map<String, dynamic>> rows, {
  required String importType,
}) {
  final isProduct = importType == 'Products';
  if (!isProduct && importType != 'Customers' && importType != 'Suppliers') {
    throw const FormatException('Choose Products, Customers, or Suppliers.');
  }
  final headers = isProduct
      ? [
          'Name',
          'SKU',
          'Category',
          'Unit',
          'Cost',
          'Price',
          'Stock',
          'Minimum',
          'Tax',
          'HSN',
        ]
      : [
          'Name',
          'Phone',
          'Address',
          'GSTIN',
          'GST state',
          'Opening balance',
          'Opening balance side',
        ];
  final result = <List<String>>[headers];
  for (final row in rows) {
    final fields = <String, String>{};
    for (final entry in row.entries) {
      final key = _fieldName(entry.key);
      fields.putIfAbsent(key, () => '${entry.value ?? ''}'.trim());
    }
    String value(List<String> keys) {
      for (final key in keys) {
        final candidate = fields[key];
        if (candidate != null && candidate.isNotEmpty) return candidate;
      }
      return '';
    }

    if (isProduct) {
      final name = value(['name', 'stockitemname']);
      if (name.isEmpty) continue;
      result.add([
        name,
        value(['partno', 'sku', 'barcode', 'stockitemcode']),
        value(['parent', 'category', 'stockgroup']),
        value(['baseunits', 'unit', 'uom']),
        value(['openingrate', 'rate', 'cost', 'purchaseprice']),
        value(['salesprice', 'sellingprice', 'price']),
        value([
          'closingbalance',
          'closingqty',
          'closingquantity',
          'openingbalance',
        ]),
        value(['minimumqty', 'minimum', 'minstock']),
        value(['gstrate', 'tax', 'gst']),
        value(['gsthsncode', 'hsncode', 'hsn']),
      ]);
    } else {
      final name = value(['name', 'ledgername']);
      if (name.isEmpty) continue;
      final parent = value(['parent', 'group']).toLowerCase();
      final isCustomer =
          parent.contains('sundry debtor') || parent == 'debtors';
      final isSupplier =
          parent.contains('sundry creditor') || parent == 'creditors';
      if (importType == 'Customers' && !isCustomer) continue;
      if (importType == 'Suppliers' && !isSupplier) continue;
      final openingBalance = parseOpeningBalanceValue(
        value(['closingbalance', 'openingbalance', 'balance']),
        defaultSide: importType == 'Customers' ? 'Dr' : 'Cr',
      );
      result.add([
        name,
        value(['ledgerphone', 'ledgermobile', 'phone', 'mobile']),
        value(['address', 'mailingaddress']),
        value(['partygstin', 'gstin']),
        value(['statename', 'gststate', 'statecode']),
        openingBalance.isValid ? openingBalance.amount.toStringAsFixed(2) : '',
        openingBalance.side,
      ]);
    }
  }
  return result;
}

/// Converts summary-only ODBC voucher rows into archived historical documents.
/// ODBC voucher tables can omit Tally's nested inventory allocations, so this
/// deliberately never posts stock, payments, dues, or journal entries.
List<Map<String, dynamic>> tallyOdbcVoucherRows(
  List<Map<String, dynamic>> rows, {
  required String kind,
}) {
  if (!const {
    'Sales',
    'Purchases',
    'Receipts',
    'Payments',
    'Journals',
    'Credit notes',
    'Debit notes',
    'Other vouchers',
  }.contains(kind)) {
    throw const FormatException('Choose a supported Tally voucher type.');
  }
  final records = <Map<String, dynamic>>[];
  for (final row in rows) {
    final fields = <String, String>{};
    for (final entry in row.entries) {
      fields.putIfAbsent(
        _fieldName(entry.key),
        () => '${entry.value ?? ''}'.trim(),
      );
    }
    String value(List<String> keys) {
      for (final key in keys) {
        final candidate = fields[key];
        if (candidate != null && candidate.isNotEmpty) return candidate;
      }
      return '';
    }

    final type = value(['vouchertypename', 'vouchertype', 'type']);
    if (_isTrue(value(['iscancelled', 'cancelled'])) ||
        _isTrue(value(['isdeleted', 'deleted']))) {
      continue;
    }
    if (!_matchesVoucherKind(kind, type)) continue;
    final number = value(['vouchernumber', 'number', 'masterid']);
    final date = _normalizeTallyDate(value(['date', 'voucherdate']));
    final amount = _parseAmount(value(['amount', 'totalamount', 'baseamount']));
    if (number.isEmpty || date.isEmpty) continue;
    records.add({
      'sourceNumber': number,
      'sourceType': type,
      'date': date,
      'sourceFields': {for (final entry in row.entries) entry.key: entry.value},
      'contact': value(['partyledgername', 'ledgername', 'partyname']),
      'amount': amount,
      'narration': value(['narration', 'remarks']),
    });
  }
  return records;
}

class TallyOdbcVoucherMergeResult {
  const TallyOdbcVoucherMergeResult({
    required this.data,
    required this.imported,
    required this.skipped,
  });

  final Map<String, dynamic> data;
  final int imported;
  final int skipped;
}

TallyOdbcVoucherMergeResult mergeTallyOdbcVoucherHistory(
  Map<String, dynamic> source, {
  required List<Map<String, dynamic>> vouchers,
  required String kind,
  required String actor,
  required String Function() createId,
}) {
  final data = (jsonDecode(jsonEncode(source)) as Map).cast<String, dynamic>();
  final target =
      data.putIfAbsent('legacyVoucherHistory', () => <dynamic>[]) as List;
  final existing = <Map>[];
  for (final key in const [
    'sales',
    'purchases',
    'payments',
    'journals',
    'legacyVoucherHistory',
  ]) {
    existing.addAll((data[key] as List? ?? const []).whereType<Map>());
  }
  var imported = 0;
  var skipped = 0;
  for (final voucher in vouchers) {
    final number = '${voucher['sourceNumber'] ?? ''}';
    final type = '${voucher['sourceType'] ?? ''}';
    final date = '${voucher['date'] ?? ''}';
    if (number.isEmpty ||
        date.isEmpty ||
        existing.any(
          (record) =>
              record['legacySource'] == 'Tally' &&
              record['sourceVoucherNumber'] == number &&
              record['sourceVoucherType'] == type &&
              record['date'] == date,
        )) {
      skipped++;
      continue;
    }
    final record = <String, dynamic>{
      'id': createId(),
      'historyKind': kind,
      'sourceVoucherNumber': number,
      'sourceVoucherType': type,
      'legacySource': 'Tally',
      'legacyImported': true,
      'sourceTransport': 'ODBC',
      'date': date,
      'contact': '${voucher['contact'] ?? ''}',
      'amount': _parseAmount('${voucher['amount'] ?? 0}'),
      'narration': '${voucher['narration'] ?? ''}',
      'sourceFields': voucher['sourceFields'] ?? const <String, dynamic>{},
      'user': '$actor (Tally historical import)',
      'summaryOnly': true,
    };
    target.insert(0, record);
    existing.add(record);
    imported++;
  }
  return TallyOdbcVoucherMergeResult(
    data: data,
    imported: imported,
    skipped: skipped,
  );
}

String tallyOdbcRowsAsCsv(List<List<String>> rows) => rows
    .map(
      (row) => row.map((cell) => '"${cell.replaceAll('"', '""')}"').join(','),
    )
    .join('\r\n');

String _fieldName(String key) =>
    key.replaceAll(r'$', '').toLowerCase().replaceAll(RegExp(r'[^a-z0-9]'), '');

bool _matchesVoucherKind(String kind, String type) {
  final value = type.toLowerCase();
  return switch (kind) {
    'Sales' => value == 'sale' || value == 'sales',
    'Purchases' => value == 'purchase' || value == 'purchases',
    'Receipts' => value == 'receipt' || value == 'receipts',
    'Payments' => value == 'payment' || value == 'payments',
    'Journals' => const {'journal', 'journals'}.contains(value),
    'Credit notes' => value.contains('credit note'),
    'Debit notes' => value.contains('debit note'),
    'Other vouchers' => value.isNotEmpty && !_isKnownVoucherType(value),
    _ => false,
  };
}

bool _isKnownVoucherType(String value) =>
    const {
      'sale',
      'sales',
      'purchase',
      'purchases',
      'receipt',
      'receipts',
      'payment',
      'payments',
    }.contains(value) ||
    const {'journal', 'journals'}.contains(value) ||
    value.contains('credit note') ||
    value.contains('debit note');

bool _isTrue(String value) =>
    value.toLowerCase() == 'yes' ||
    value.toLowerCase() == 'true' ||
    value == '1';

String _normalizeTallyDate(String value) {
  final clean = value.trim();
  if (RegExp(r'^\d{8}$').hasMatch(clean)) {
    return '${clean.substring(0, 4)}-${clean.substring(4, 6)}-${clean.substring(6, 8)}';
  }
  final parsed = DateTime.tryParse(clean);
  if (parsed == null) return '';
  return '${parsed.year.toString().padLeft(4, '0')}-${parsed.month.toString().padLeft(2, '0')}-${parsed.day.toString().padLeft(2, '0')}';
}

double _parseAmount(String value) {
  final clean = value.replaceAll(',', '').replaceAll(RegExp(r'[^0-9.\-]'), '');
  final parsed = double.tryParse(clean);
  return parsed != null && parsed.isFinite ? parsed.abs() : 0;
}

String _powershellScript(String dsn, String table) =>
    r'''
$ErrorActionPreference = 'Stop'
try {
  Add-Type -AssemblyName System.Data
  $connection = New-Object System.Data.Odbc.OdbcConnection
  $connection.ConnectionString = 'DSN=DSN_VALUE;'
  $connection.Open()
  $command = $connection.CreateCommand()
  $command.CommandText = 'SELECT * FROM TABLE_VALUE'
  $reader = $command.ExecuteReader()
  $rows = New-Object System.Collections.Generic.List[object]
  while ($reader.Read()) {
    if ($rows.Count -ge 50000) { throw 'More than 50000 rows; narrow the Tally export before importing.' }
    $row = [ordered]@{}
    for ($i = 0; $i -lt $reader.FieldCount; $i++) {
      $row[$reader.GetName($i)] = if ($reader.IsDBNull($i)) { '' } else { [Convert]::ToString($reader.GetValue($i), [Globalization.CultureInfo]::InvariantCulture) }
    }
    $rows.Add([pscustomobject]$row)
  }
  $reader.Close()
  $connection.Close()
  ConvertTo-Json -InputObject @($rows) -Depth 5 -Compress
} catch {
  [Console]::Error.WriteLine($_.Exception.Message)
  exit 2
}
'''
        .replaceFirst('DSN_VALUE', dsn)
        .replaceFirst('TABLE_VALUE', table);

Uint8List _utf16LittleEndian(String text) {
  final output = Uint8List(text.length * 2);
  for (var i = 0; i < text.length; i++) {
    final unit = text.codeUnitAt(i);
    output[i * 2] = unit & 0xff;
    output[i * 2 + 1] = unit >> 8;
  }
  return output;
}
