import 'dart:convert';

import 'gst_registrations.dart';
import 'transactions.dart';
import 'tally_voucher_import.dart';

const _invoiceKinds = ['Sales', 'Purchases'];
const _settlementKinds = ['Receipts', 'Payments'];
const _returnKinds = ['Credit notes', 'Debit notes'];
const _unsupportedKinds = ['Journals', 'Other vouchers'];
const _deferredStockKinds = ['Physical Stock', 'Stock Journal'];

class TallyInvoiceReplayPeriod {
  const TallyInvoiceReplayPeriod(this.from, this.through);

  final String from;
  final String through;

  String get key => '$from|$through';
  String get label => '$from to $through';
}

class TallyInvoiceReplayPlan {
  const TallyInvoiceReplayPlan({
    required this.blockers,
    required this.period,
    required this.openingAsOf,
    required this.salesCount,
    required this.purchaseCount,
    required this.salesAmount,
    required this.purchaseAmount,
    this.data,
  });

  final List<String> blockers;
  final TallyInvoiceReplayPeriod period;
  final String openingAsOf;
  final int salesCount;
  final int purchaseCount;
  final double salesAmount;
  final double purchaseAmount;
  final Map<String, dynamic>? data;

  bool get canReplay => blockers.isEmpty && data != null;
}

/// Offers periods with both a Tally XML sales and purchase batch.
List<TallyInvoiceReplayPeriod> tallyInvoiceReplayPeriods(
  Map<String, dynamic> data,
) {
  final byKind = <String, Set<String>>{
    for (final kind in _invoiceKinds) kind: <String>{},
  };
  final periodByKey = <String, TallyInvoiceReplayPeriod>{};
  for (final raw in data['tallyVoucherImportBatches'] as List? ?? const []) {
    if (raw is! Map || !byKind.containsKey('${raw['kind']}')) continue;
    final control = raw['sourceControl'];
    if (control is! Map) continue;
    final from = '${control['periodFrom'] ?? ''}';
    final through = '${control['periodThrough'] ?? ''}';
    if (!_validDay(from) ||
        !_validDay(through) ||
        from.compareTo(through) > 0) {
      continue;
    }
    final period = TallyInvoiceReplayPeriod(from, through);
    byKind['${raw['kind']}']!.add(period.key);
    periodByKey[period.key] = period;
  }
  final keys = byKind['Sales']!.intersection(byKind['Purchases']!).toList()
    ..sort();
  return keys.map((key) => periodByKey[key]!).toList();
}

/// Simulates posting a fully reconciled Tally sales/purchase period into the
/// live books. No result is returned unless the entire replay can be applied
/// with the current product tax setup and opening positions.
TallyInvoiceReplayPlan prepareTallyInvoiceReplay({
  required Map<String, dynamic> source,
  required TallyInvoiceReplayPeriod period,
  required String openingAsOf,
  required bool openingBalancesConfirmed,
  required String actor,
  String businessGstin = '',
}) {
  final blockers = <String>[];
  void block(String message) {
    if (!blockers.contains(message)) blockers.add(message);
  }

  if (!_validDay(period.from) ||
      !_validDay(period.through) ||
      period.from.compareTo(period.through) > 0) {
    block('The Tally control period is invalid.');
  }
  if (!_validDay(openingAsOf) ||
      !_validDay(period.from) ||
      _dayBefore(period.from) != openingAsOf) {
    block(
      'The opening position date must be the day before the imported period.',
    );
  }
  if (!openingBalancesConfirmed) {
    block(
      'Confirm that product stock and average costs, customer balances, and supplier balances match Tally as of the opening position date.',
    );
  }

  final rawBatches = (source['tallyVoucherImportBatches'] as List? ?? const [])
      .whereType<Map>()
      .toList();
  final selectedBatches = <String, Map>{};
  for (final kind in [
    ..._invoiceKinds,
    ..._settlementKinds,
    ..._returnKinds,
    ..._unsupportedKinds,
    ..._deferredStockKinds,
  ]) {
    final matches = rawBatches.where((batch) {
      if ('${batch['kind']}' != kind) return false;
      final control = batch['sourceControl'];
      return control is Map &&
          '${control['periodFrom'] ?? ''}' == period.from &&
          '${control['periodThrough'] ?? ''}' == period.through;
    }).toList();
    if (_deferredStockKinds.contains(kind) && matches.isEmpty) continue;
    var selected = matches;
    if ((_invoiceKinds.contains(kind) ||
            _settlementKinds.contains(kind) ||
            _returnKinds.contains(kind)) &&
        matches.length > 1) {
      selected = matches.where((batch) {
        return _controlMatches(batch, period) &&
            _integer(batch['skippedCount']) == 0 &&
            batch['replayedAt'] == null;
      }).toList();
    }
    if (selected.length != 1) {
      block(
        selected.isEmpty
            ? 'Import and reconcile one $kind batch for ${period.label}.'
            : 'More than one eligible $kind batch exists for ${period.label}; resolve the ambiguity before replay.',
      );
      continue;
    }
    final batch = selected.single;
    selectedBatches[kind] = batch;
    if ('${batch['id'] ?? ''}'.trim().isEmpty) {
      block('$kind import batch has no ID and cannot be replayed safely.');
    }
    if (!_controlMatches(batch, period)) {
      block(
        '$kind Day Book controls do not match a complete import for ${period.label}.',
      );
    }
    if (_integer(batch['skippedCount']) != 0) {
      block(
        '$kind has skipped or duplicate vouchers. Reimport and reconcile the full batch before replay.',
      );
    }
    if (batch['replayedAt'] != null) {
      block('$kind batch was already replayed on ${batch['replayedAt']}.');
    }
    if (_unsupportedKinds.contains(kind) &&
        (_integer(batch['importedCount']) != 0 ||
            _integer(batch['skippedCount']) != 0 ||
            _integer((batch['sourceControl'] as Map)['sourceVoucherCount']) !=
                0 ||
            _amount((batch['sourceControl'] as Map)['sourceAmount']) != 0)) {
      block('$kind contains transactions that this replay cannot post yet.');
    }
  }

  final selectedBatchIds = selectedBatches.values
      .map((batch) => '${batch['id'] ?? ''}')
      .toList();
  if (selectedBatchIds.toSet().length != selectedBatchIds.length) {
    block('Tally import batches have duplicate IDs; replay is blocked.');
  }

  for (final kind in _deferredStockKinds) {
    final stockBatch = selectedBatches[kind];
    if (stockBatch == null) continue;
    final batchId = '${stockBatch['id'] ?? ''}';
    final rows = (source['legacyVoucherHistory'] as List? ?? const [])
        .whereType<Map>()
        .where(
          (row) =>
              (kind == 'Physical Stock'
                  ? isTallyPhysicalStockVoucher(row)
                  : isTallyStockJournalVoucher(row)) &&
              '${row['sourceImportBatchId'] ?? ''}' == batchId,
        )
        .toList();
    final control = stockBatch['sourceControl'] as Map? ?? const {};
    if (rows.length != _integer(stockBatch['importedCount']) ||
        rows.length != _integer(control['sourceVoucherCount']) ||
        rows.length != _integer(control['importedVoucherCount'])) {
      block('$kind history does not match its Tally control batch.');
    }
    final archivedAmount = rows.fold<double>(
      0,
      (sum, row) => sum + _amount(row['amount']),
    );
    if ((archivedAmount - _amount(control['sourceAmount'])).abs() > 0.01) {
      block('$kind history amount does not match its Tally controls.');
    }
  }

  final batchRows = <String, List<Map>>{};
  for (final kind in [..._invoiceKinds, ..._settlementKinds, ..._returnKinds]) {
    final batch = selectedBatches[kind];
    if (batch == null) continue;
    final batchId = '${batch['id'] ?? ''}';
    final collection = switch (kind) {
      'Sales' => 'sales',
      'Purchases' => 'purchases',
      'Credit notes' || 'Debit notes' => 'legacyVoucherHistory',
      _ => 'payments',
    };
    final rows = (source[collection] as List? ?? const [])
        .whereType<Map>()
        .where(
          (row) =>
              row['legacyImported'] == true &&
              row['legacySource'] == 'Tally' &&
              '${row['sourceImportBatchId'] ?? ''}' == batchId &&
              (kind == 'Credit notes' || kind == 'Debit notes'
                  ? row['historyKind'] == kind
                  : kind == 'Receipts'
                  ? row['type'] == 'Received'
                  : kind == 'Payments'
                  ? row['type'] == 'Paid'
                  : true),
        )
        .toList();
    batchRows[kind] = rows;
    if (rows.length != _integer(batch['importedCount']) ||
        rows.length !=
            _integer((batch['sourceControl'] as Map)['sourceVoucherCount']) ||
        rows.length !=
            _integer((batch['sourceControl'] as Map)['importedVoucherCount'])) {
      block('$kind archived voucher count does not match its control batch.');
    }
    final archiveAmount = rows.fold<double>(
      0,
      (sum, row) => sum + _amount(row['amount']),
    );
    final expectedAmount = _amount(
      (batch['sourceControl'] as Map)['sourceAmount'],
    );
    if ((archiveAmount - expectedAmount).abs() > 0.01) {
      block('$kind archived amount does not match its Day Book control total.');
    }
  }

  for (final collection in ['sales', 'purchases']) {
    final expectedBatchId =
        '${selectedBatches[collection == 'sales' ? 'Sales' : 'Purchases']?['id'] ?? ''}';
    for (final raw in source[collection] as List? ?? const []) {
      if (raw is! Map || !_within(raw['date'], period)) continue;
      final isExpectedArchive =
          raw['legacyImported'] == true &&
          raw['legacySource'] == 'Tally' &&
          '${raw['sourceImportBatchId'] ?? ''}' == expectedBatchId;
      if (!isExpectedArchive) {
        block(
          'Existing $collection records already fall inside ${period.label}. Resolve them before replay to prevent duplicate postings.',
        );
      }
    }
  }
  final expectedPaymentBatchIds = {
    for (final kind in _settlementKinds)
      '${selectedBatches[kind]?['id'] ?? ''}',
  };
  for (final raw in source['payments'] as List? ?? const []) {
    if (raw is! Map || !_within(raw['date'], period)) continue;
    final isExpectedArchive =
        raw['legacyImported'] == true &&
        raw['legacySource'] == 'Tally' &&
        expectedPaymentBatchIds.contains('${raw['sourceImportBatchId'] ?? ''}');
    if (!isExpectedArchive) {
      block(
        'Existing payments history falls inside ${period.label}; this replay cannot safely account for it yet.',
      );
    }
  }
  for (final raw in source['returns'] as List? ?? const []) {
    if (raw is Map && _within(raw['date'], period)) {
      block(
        'Existing return history falls inside ${period.label}; resolve it before replay to prevent duplicate postings.',
      );
    }
  }
  final expectedHistoryBatchIds = {
    for (final kind in _returnKinds)
      if (selectedBatches[kind] != null) '${selectedBatches[kind]!['id']}',
    for (final kind in _deferredStockKinds)
      if (selectedBatches[kind] != null) '${selectedBatches[kind]!['id']}',
  };
  for (final raw in source['legacyVoucherHistory'] as List? ?? const []) {
    if (raw is! Map || !_within(raw['date'], period)) continue;
    final isExpectedArchive =
        raw['legacyImported'] == true &&
        raw['legacySource'] == 'Tally' &&
        (_returnKinds.contains('${raw['historyKind']}') ||
            isTallyPhysicalStockVoucher(raw) ||
            isTallyStockJournalVoucher(raw)) &&
        expectedHistoryBatchIds.contains('${raw['sourceImportBatchId'] ?? ''}');
    if (!isExpectedArchive) {
      block(
        'Existing Tally voucher history falls inside ${period.label}; this replay cannot safely account for it yet.',
      );
    }
  }
  for (final raw in source['journals'] as List? ?? const []) {
    if (raw is! Map || !_within(raw['date'], period)) continue;
    final reference = '${raw['reference'] ?? ''}'.toLowerCase();
    if (raw['legacyImported'] == true ||
        raw['importedPosted'] == true ||
        '${raw['sourceVoucherNumber'] ?? ''}'.isNotEmpty ||
        reference.startsWith('tally ')) {
      block(
        'Tally journal activity exists inside ${period.label}; resolve it before replay.',
      );
    }
  }

  final products = (source['products'] as List? ?? const [])
      .whereType<Map>()
      .toList();
  final contacts = (source['contacts'] as List? ?? const [])
      .whereType<Map>()
      .toList();
  for (final kind in _invoiceKinds) {
    final rows = batchRows[kind] ?? const <Map>[];
    for (final row in rows) {
      final number = '${row['sourceVoucherNumber'] ?? ''}';
      final date = '${row['date'] ?? ''}'.split('T').first;
      if (!_validDay(date) ||
          date.compareTo(period.from) < 0 ||
          date.compareTo(period.through) > 0 ||
          date.compareTo(openingAsOf) <= 0) {
        block(
          '${kind.substring(0, kind.length - 1)} $number has an invalid or out-of-period date.',
        );
      }
      final expectedContact = kind == 'Sales' ? 'Customer' : 'Supplier';
      final contactMatches = contacts.where(
        (contact) =>
            '${contact['id'] ?? ''}' == '${row['contactId'] ?? ''}' &&
            contact['type'] == expectedContact,
      );
      if (row['contactId'] == null || contactMatches.length != 1) {
        block('$kind voucher $number has no unique mapped $expectedContact.');
      }
      final lines = (row['items'] as List? ?? const [])
          .whereType<Map>()
          .toList();
      if (lines.isEmpty) {
        block('$kind voucher $number has no mapped product lines.');
      }
      for (final line in lines) {
        final productMatches = products.where(
          (product) => '${product['id'] ?? ''}' == '${line['productId'] ?? ''}',
        );
        if (line['productId'] == null || productMatches.length != 1) {
          block(
            '$kind voucher $number contains a product line without a unique product mapping.',
          );
        }
      }
    }
  }

  final sales = batchRows['Sales'] ?? const <Map>[];
  final purchases = batchRows['Purchases'] ?? const <Map>[];
  final saleProductDays = <String>{};
  for (final sale in sales) {
    final date = '${sale['date'] ?? ''}'.split('T').first;
    for (final line in (sale['items'] as List? ?? const []).whereType<Map>()) {
      saleProductDays.add('$date|${line['productId']}');
    }
  }
  if (purchases.any((purchase) {
    final date = '${purchase['date'] ?? ''}'.split('T').first;
    return (purchase['items'] as List? ?? const []).whereType<Map>().any(
      (line) => saleProductDays.contains('$date|${line['productId']}'),
    );
  })) {
    block(
      'A product has both sales and purchases on the same date. Tally does not provide enough event order here to calculate stock cost reliably.',
    );
  }

  if (sales.isEmpty && purchases.isEmpty) {
    block(
      'The reconciled period contains no sales or purchase vouchers to replay.',
    );
  }

  final openingTimestamp =
      '$openingAsOf'
      'T00:00:00.000';
  var draft = (jsonDecode(jsonEncode(source)) as Map).cast<String, dynamic>();
  final salesAmount = sales.fold<double>(
    0,
    (sum, row) => sum + _amount(row['amount']),
  );
  final purchaseAmount = purchases.fold<double>(
    0,
    (sum, row) => sum + _amount(row['amount']),
  );
  final replayedAt = DateTime.now().toIso8601String();
  if (blockers.isNotEmpty) {
    return TallyInvoiceReplayPlan(
      blockers: blockers,
      period: period,
      openingAsOf: openingAsOf,
      salesCount: sales.length,
      purchaseCount: purchases.length,
      salesAmount: salesAmount,
      purchaseAmount: purchaseAmount,
    );
  }

  for (final movement in draft['stockMovements'] as List? ?? const []) {
    if (movement is Map && movement['type'] == 'Opening stock') {
      movement['date'] = openingTimestamp;
    }
  }
  for (final journal in draft['journals'] as List? ?? const []) {
    if (journal is! Map) continue;
    final reference = '${journal['reference'] ?? ''}';
    if (reference.startsWith('Opening balance ·') ||
        reference.startsWith('Opening stock ·')) {
      journal['date'] = openingTimestamp;
    }
  }

  final ordered =
      <({String kind, Map row, Map batch})>[
        for (final row in sales)
          (kind: 'Sales', row: row, batch: selectedBatches['Sales']!),
        for (final row in purchases)
          (kind: 'Purchases', row: row, batch: selectedBatches['Purchases']!),
      ]..sort((a, b) {
        final dateOrder = '${a.row['date']}'.compareTo('${b.row['date']}');
        if (dateOrder != 0) return dateOrder;
        final kindOrder = a.kind.compareTo(b.kind);
        if (kindOrder != 0) return kindOrder;
        return '${a.row['sourceVoucherNumber']}'.compareTo(
          '${b.row['sourceVoucherNumber']}',
        );
      });

  try {
    final business = (draft['business'] as Map?) ?? const {};
    final registrations = gstRegistrationsForBusiness(business);
    if (businessGstin.isNotEmpty &&
        !registrations.any(
          (registration) => registration['gstin'] == businessGstin,
        )) {
      throw const FormatException(
        'The selected business GST registration is not saved in this workspace.',
      );
    }
    for (final entry in ordered) {
      final sourceRow = entry.row;
      final target = entry.kind == 'Sales' ? 'sales' : 'purchases';
      final rawLines = (sourceRow['items'] as List? ?? const [])
          .whereType<Map>()
          .toList();
      final date = DateTime.parse('${sourceRow['date']}'.split('T').first);
      final lines = rawLines
          .map(
            (line) => TransactionLineInput(
              productId: '${line['productId']}',
              quantity: _amount(line['quantity']),
              unitPrice: _amount(line['unitPrice']),
              discount: 0,
            ),
          )
          .toList();
      final transaction = createTransaction(
        draft,
        TransactionInput(
          kind: entry.kind == 'Sales' ? 'sale' : 'purchase',
          contactId: '${sourceRow['contactId']}',
          productId: lines.first.productId,
          quantity: lines.first.quantity,
          unitPrice: lines.first.unitPrice,
          lines: lines,
          paid: 0,
          paymentMode: 'Credit',
          createdAt: date,
          dueDate: DateTime.tryParse('${sourceRow['dueDate'] ?? ''}') ?? date,
          actor: actor,
          businessGstin: businessGstin,
          enforceCreditLimit: false,
        ),
      );
      final liveCollection = transaction.data[target] as List;
      final live = liveCollection.cast<Map>().firstWhere(
        (record) => record['number'] == transaction.number,
      );
      _verifyTotals(sourceRow, live, entry.kind);
      final auditAction = entry.kind == 'Sales'
          ? 'Sale created'
          : 'Purchase recorded';
      for (final audit in transaction.data['audit'] as List? ?? const []) {
        if (audit is Map &&
            audit['action'] == auditAction &&
            '${audit['detail'] ?? ''}'.startsWith('${transaction.number} ·')) {
          audit['at'] = replayedAt;
          audit['detail'] =
              '${transaction.number} · Tally ${sourceRow['sourceVoucherType']} ${sourceRow['sourceVoucherNumber']} · ${sourceRow['contact']} · ₹${_amount(sourceRow['amount']).toStringAsFixed(2)}';
        }
      }
      live['legacySource'] = 'Tally';
      live['sourceVoucherNumber'] = sourceRow['sourceVoucherNumber'];
      live['sourceVoucherType'] = sourceRow['sourceVoucherType'];
      live['sourceImportBatchId'] = sourceRow['sourceImportBatchId'];
      live['sourceTransport'] = sourceRow['sourceTransport'] ?? 'XML';
      live['sourceXml'] = sourceRow['sourceXml'] ?? '';
      live['replayedFromHistory'] = true;
      for (final journal in transaction.data['journals'] as List? ?? const []) {
        if (journal is Map && journal['sourceId'] == live['id']) {
          journal['legacySource'] = 'Tally';
          journal['sourceVoucherNumber'] = sourceRow['sourceVoucherNumber'];
          journal['sourceVoucherType'] = sourceRow['sourceVoucherType'];
          journal['sourceImportBatchId'] = sourceRow['sourceImportBatchId'];
        }
      }
      for (final movement
          in transaction.data['stockMovements'] as List? ?? const []) {
        if (movement is Map && movement['reference'] == transaction.number) {
          movement['legacySource'] = 'Tally';
          movement['sourceVoucherNumber'] = sourceRow['sourceVoucherNumber'];
          movement['sourceVoucherType'] = sourceRow['sourceVoucherType'];
          movement['sourceImportBatchId'] = sourceRow['sourceImportBatchId'];
        }
      }
      (transaction.data[target] as List).removeWhere(
        (record) => record is Map && record['id'] == sourceRow['id'],
      );
      draft = transaction.data;
    }
  } catch (error) {
    block(
      'Replay stopped without saving any changes: ${error.toString().replaceFirst('FormatException: ', '')}',
    );
  }

  if (blockers.isNotEmpty) {
    return TallyInvoiceReplayPlan(
      blockers: blockers,
      period: period,
      openingAsOf: openingAsOf,
      salesCount: sales.length,
      purchaseCount: purchases.length,
      salesAmount: salesAmount,
      purchaseAmount: purchaseAmount,
    );
  }

  for (final kind in _invoiceKinds) {
    final batch = selectedBatches[kind]!;
    final id = '${batch['id']}';
    final index = (draft['tallyVoucherImportBatches'] as List).indexWhere(
      (raw) => raw is Map && '${raw['id']}' == id,
    );
    if (index >= 0) {
      final updated = Map<String, dynamic>.from(
        (draft['tallyVoucherImportBatches'] as List)[index] as Map,
      );
      updated['replayedAt'] = replayedAt;
      updated['replayedBy'] = actor;
      updated['replayedCount'] = _integer(updated['importedCount']);
      updated['openingAsOf'] = openingAsOf;
      (draft['tallyVoucherImportBatches'] as List)[index] = updated;
    }
  }
  final replays =
      draft.putIfAbsent('tallyInvoiceReplays', () => <dynamic>[]) as List;
  replays.insert(0, {
    'id': 'TALLY-REPLAY-${DateTime.now().microsecondsSinceEpoch}',
    'periodFrom': period.from,
    'periodThrough': period.through,
    'openingAsOf': openingAsOf,
    'salesBatchId': selectedBatches['Sales']!['id'],
    'purchasesBatchId': selectedBatches['Purchases']!['id'],
    'salesCount': sales.length,
    'purchaseCount': purchases.length,
    'salesAmount': _money(salesAmount),
    'purchaseAmount': _money(purchaseAmount),
    'businessGstin': businessGstin,
    'replayedAt': replayedAt,
    'replayedBy': actor,
  });
  return TallyInvoiceReplayPlan(
    blockers: const [],
    period: period,
    openingAsOf: openingAsOf,
    salesCount: sales.length,
    purchaseCount: purchases.length,
    salesAmount: salesAmount,
    purchaseAmount: purchaseAmount,
    data: draft,
  );
}

bool _controlMatches(Map batch, TallyInvoiceReplayPeriod period) {
  final control = batch['sourceControl'];
  if (control is! Map) return false;
  return control['status'] == 'matched' &&
      control['periodValid'] == true &&
      control['voucherCountMatches'] == true &&
      control['amountMatches'] == true &&
      control['periodFrom'] == period.from &&
      control['periodThrough'] == period.through &&
      _integer(control['sourceVoucherCount']) ==
          _integer(control['importedVoucherCount']) &&
      (_amount(control['sourceAmount']) - _amount(control['importedAmount']))
              .abs() <=
          0.01 &&
      _integer(control['outOfRangeVoucherCount']) == 0 &&
      _integer(control['rejectedVoucherCount']) == 0 &&
      _integer(control['unusableInventoryLineCount']) == 0 &&
      _integer(control['duplicateSourceVoucherCount']) == 0;
}

bool _within(dynamic value, TallyInvoiceReplayPeriod period) {
  final day = '$value'.split('T').first;
  return _validDay(day) &&
      day.compareTo(period.from) >= 0 &&
      day.compareTo(period.through) <= 0;
}

bool _validDay(String value) {
  if (!RegExp(r'^\d{4}-\d{2}-\d{2}$').hasMatch(value)) return false;
  final parsed = DateTime.tryParse(value);
  return parsed != null && parsed.toIso8601String().substring(0, 10) == value;
}

String _dayBefore(String day) =>
    DateTime.parse(day)
        .subtract(const Duration(days: 1))
        .toIso8601String()
        .substring(0, 10);

void _verifyTotals(Map source, Map live, String kind) {
  const fields = ['subtotal', 'tax', 'cgst', 'sgst', 'igst', 'amount'];
  for (final field in fields) {
    if ((_amount(source[field]) - _amount(live[field])).abs() > 0.02) {
      throw FormatException(
        '$kind voucher ${source['sourceVoucherNumber']} has a $field total that does not match the posting calculation.',
      );
    }
  }
  final sourceLines = (source['items'] as List? ?? const [])
      .whereType<Map>()
      .toList();
  final liveLines = (live['items'] as List? ?? const [])
      .whereType<Map>()
      .toList();
  if (sourceLines.length != liveLines.length) {
    throw FormatException(
      '$kind voucher ${source['sourceVoucherNumber']} has a different posted line count.',
    );
  }
  for (var i = 0; i < sourceLines.length; i++) {
    final expected = sourceLines[i];
    final actual = liveLines[i];
    if ('${expected['productId']}' != '${actual['productId']}' ||
        (_amount(expected['quantity']) - _amount(actual['quantity'])).abs() >
            0.000001 ||
        (_amount(expected['taxable']) - _amount(actual['taxable'])).abs() >
            0.02 ||
        (_amount(expected['tax']) - _amount(actual['tax'])).abs() > 0.02) {
      throw FormatException(
        '$kind voucher ${source['sourceVoucherNumber']} line ${i + 1} does not match the current product and tax setup.',
      );
    }
  }
}

int _integer(dynamic value) =>
    value is num ? value.toInt() : int.tryParse('$value') ?? 0;

double _amount(dynamic value) => value is num
    ? value.toDouble()
    : double.tryParse('${value ?? ''}'.replaceAll(',', '').trim()) ?? 0;

double _money(double value) => (value * 100).roundToDouble() / 100;
