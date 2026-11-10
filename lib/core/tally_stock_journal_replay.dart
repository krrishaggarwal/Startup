import 'dart:convert';

import 'tally_invoice_replay.dart';
import 'tally_voucher_import.dart';

class TallyStockJournalReplayPlan {
  const TallyStockJournalReplayPlan({
    required this.blockers,
    required this.period,
    required this.voucherCount,
    required this.transferLineCount,
    required this.productCount,
    required this.transferValue,
    this.data,
  });

  final List<String> blockers;
  final TallyInvoiceReplayPeriod period;
  final int voucherCount;
  final int transferLineCount;
  final int productCount;
  final double transferValue;
  final Map<String, dynamic>? data;

  bool get canReplay => blockers.isEmpty && data != null;
}

/// Offers periods with a controlled Stock Journal batch. The Day Book totals
/// still need to be checked again during preflight before any replay is saved.
List<TallyInvoiceReplayPeriod> tallyStockJournalReplayPeriods(
  Map<String, dynamic> data,
) {
  final periods = <String, TallyInvoiceReplayPeriod>{};
  for (final raw in data['tallyVoucherImportBatches'] as List? ?? const []) {
    if (raw is! Map || raw['kind'] != 'Stock Journal') continue;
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
    periods[period.key] = period;
  }
  final result = periods.values.toList()
    ..sort((left, right) => left.from.compareTo(right.from));
  return result;
}

/// Verifies and records only explicit internal transfers that preserve both
/// product quantity and inventory value. The workspace does not track godowns,
/// so replay creates provenance and audit records without changing total stock.
TallyStockJournalReplayPlan prepareTallyStockJournalReplay({
  required Map<String, dynamic> source,
  required TallyInvoiceReplayPeriod period,
  required String actor,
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

  final batches = (source['tallyVoucherImportBatches'] as List? ?? const [])
      .whereType<Map>()
      .toList();
  final invoiceReplays = (source['tallyInvoiceReplays'] as List? ?? const [])
      .whereType<Map>()
      .where(
        (replay) =>
            replay['periodFrom'] == period.from &&
            replay['periodThrough'] == period.through,
      )
      .toList();
  if (invoiceReplays.length != 1) {
    block(
      invoiceReplays.isEmpty
          ? 'Replay Tally invoices for ${period.label} first.'
          : 'More than one invoice replay exists for ${period.label}; resolve the ambiguity.',
    );
  }
  final invoiceReplay = invoiceReplays.length == 1
      ? invoiceReplays.single
      : const <String, dynamic>{};
  final invoiceReplayId = '${invoiceReplay['id'] ?? ''}';
  if (invoiceReplayId.isEmpty) block('The invoice replay has no ID.');

  final settlementReplayId = '${invoiceReplay['settlementReplayId'] ?? ''}';
  final settlementReplays =
      (source['tallySettlementReplays'] as List? ?? const [])
          .whereType<Map>()
          .where((replay) => '${replay['id'] ?? ''}' == settlementReplayId)
          .toList();
  if (settlementReplayId.isEmpty || settlementReplays.length != 1) {
    block('Replay Tally settlements for ${period.label} first.');
  } else if (!_replayMatches(
    settlementReplays.single,
    period,
    invoiceReplayId,
  )) {
    block('The Tally settlement replay does not match this invoice period.');
  }

  final returnReplayId = '${invoiceReplay['returnReplayId'] ?? ''}';
  final returnReplays = (source['tallyReturnReplays'] as List? ?? const [])
      .whereType<Map>()
      .where((replay) => '${replay['id'] ?? ''}' == returnReplayId)
      .toList();
  if (returnReplayId.isEmpty || returnReplays.length != 1) {
    block('Replay Tally returns for ${period.label} first.');
  } else if (!_replayMatches(
    returnReplays.single,
    period,
    invoiceReplayId,
    settlementReplayId: settlementReplayId,
  )) {
    block('The Tally return replay does not match this invoice period.');
  }

  if ('${invoiceReplay['stockJournalReplayId'] ?? ''}'.isNotEmpty ||
      (source['tallyStockJournalReplays'] as List? ?? const [])
          .whereType<Map>()
          .any(
            (replay) =>
                replay['periodFrom'] == period.from &&
                replay['periodThrough'] == period.through,
          )) {
    block('Tally Stock Journals for ${period.label} were already replayed.');
  }

  // Physical counts change aggregate stock; apply them before treating a
  // location-only transfer as reconciled.
  final physicalBatches = batches
      .where(
        (batch) =>
            batch['kind'] == 'Physical Stock' &&
            _controlPeriodMatches(batch, period),
      )
      .toList();
  if (physicalBatches.length > 1) {
    block('More than one Physical Stock batch exists for ${period.label}.');
  } else if (physicalBatches.length == 1) {
    final physicalBatch = physicalBatches.single;
    final physicalReplayId = '${invoiceReplay['physicalStockReplayId'] ?? ''}';
    final physicalReplays = (source['tallyStockReplays'] as List? ?? const [])
        .whereType<Map>()
        .where(
          (replay) =>
              '${replay['id'] ?? ''}' == physicalReplayId &&
              '${replay['physicalStockBatchId'] ?? ''}' ==
                  '${physicalBatch['id'] ?? ''}' &&
              '${replay['invoiceReplayId'] ?? ''}' == invoiceReplayId &&
              replay['periodFrom'] == period.from &&
              replay['periodThrough'] == period.through,
        )
        .toList();
    if (physicalReplayId.isEmpty ||
        physicalBatch['replayedAt'] == null ||
        physicalBatch['replayKind'] != 'Physical Stock' ||
        physicalReplays.length != 1) {
      block(
        'Replay the matched Physical Stock batch for ${period.label} before Stock Journals.',
      );
    }
  } else if ('${invoiceReplay['physicalStockReplayId'] ?? ''}'.isNotEmpty) {
    block('The replayed Physical Stock batch for ${period.label} is missing.');
  }

  final eligibleBatches = batches
      .where(
        (batch) =>
            batch['kind'] == 'Stock Journal' &&
            _controlPeriodMatches(batch, period),
      )
      .toList();
  if (eligibleBatches.length != 1) {
    block(
      eligibleBatches.isEmpty
          ? 'Import and reconcile one Tally Stock Journal batch for ${period.label}.'
          : 'More than one Stock Journal batch exists for ${period.label}; resolve the ambiguity.',
    );
  }
  final batch = eligibleBatches.length == 1
      ? eligibleBatches.single
      : const <String, dynamic>{};
  final batchId = '${batch['id'] ?? ''}';
  if (batchId.isEmpty) block('The Stock Journal batch has no ID.');
  if (batches
          .where((candidate) => '${candidate['id'] ?? ''}' == batchId)
          .length !=
      1) {
    block('Tally import batches contain a duplicate Stock Journal batch ID.');
  }
  if (!_controlMatches(batch, period)) {
    block('Stock Journal Day Book controls are not a complete matched import.');
  }
  final control = batch['sourceControl'] as Map? ?? const {};
  if (batch['replayedAt'] != null) {
    block(
      'The Stock Journal batch was already replayed on ${batch['replayedAt']}.',
    );
  }

  final rows = (source['legacyVoucherHistory'] as List? ?? const [])
      .whereType<Map>()
      .where(
        (row) =>
            isTallyStockJournalVoucher(row) &&
            '${row['sourceImportBatchId'] ?? ''}' == batchId,
      )
      .toList();
  if (rows.length != _integer(batch['importedCount']) ||
      rows.length != _integer(control['sourceVoucherCount']) ||
      rows.length != _integer(control['importedVoucherCount'])) {
    block('Stock Journal history does not match its Day Book control count.');
  }
  final archivedAmount = rows.fold<double>(
    0,
    (sum, row) => sum + _amount(row['amount']),
  );
  if ((archivedAmount - _amount(control['sourceAmount'])).abs() > 0.01 ||
      (archivedAmount - _amount(control['importedAmount'])).abs() > 0.01) {
    block('Stock Journal history does not match its Day Book control amount.');
  }
  if (rows.isEmpty) {
    block('The Stock Journal batch has no replayable vouchers.');
  }

  final products = (source['products'] as List? ?? const [])
      .whereType<Map>()
      .toList();
  final productById = <String, Map>{
    for (final product in products)
      if ('${product['id'] ?? ''}'.isNotEmpty) '${product['id']}': product,
  };
  final voucherNumbers = <String>{};
  final productIds = <String>{};
  var transferLineCount = 0;
  var transferValue = 0.0;
  for (final row in rows) {
    final number = '${row['sourceVoucherNumber'] ?? ''}'.trim();
    final day = '${row['date'] ?? ''}'.split('T').first;
    if (number.isEmpty ||
        !_validDay(day) ||
        day.compareTo(period.from) < 0 ||
        day.compareTo(period.through) > 0 ||
        '${row['sourceVoucherType'] ?? ''}'.trim().toLowerCase() !=
            'stock journal') {
      block(
        'A Stock Journal voucher has a missing identity or out-of-period date.',
      );
      continue;
    }
    if (!voucherNumbers.add(number.toLowerCase())) {
      block('Stock Journal voucher number $number is duplicated in its batch.');
    }
    final entries = (row['inventoryEntries'] as List? ?? const [])
        .whereType<Map>()
        .toList();
    if (entries.isEmpty ||
        _integer(row['inventoryEntryCount']) != entries.length ||
        _integer(row['unusableInventoryLineCount']) != 0) {
      block(
        'Stock Journal voucher $number has missing or unusable item lines.',
      );
    }
    final ledgerEntries = (row['ledgerEntries'] as List? ?? const [])
        .whereType<Map>()
        .toList();
    if (ledgerEntries.any((entry) => _number(entry['amount']).abs() > 0.01)) {
      block(
        'Stock Journal voucher $number has ledger charges or accounting entries; replay supports only value-neutral transfers.',
      );
    }
    for (final entry in entries) {
      final productName = '${entry['stockItem'] ?? ''}'.trim();
      final productId = '${entry['productId'] ?? ''}'.trim();
      final mappedProduct = productById[productId];
      final nameMatches = products
          .where(
            (product) =>
                '${product['name'] ?? ''}'.trim().toLowerCase() ==
                productName.toLowerCase(),
          )
          .toList();
      if (productName.isEmpty ||
          mappedProduct == null ||
          nameMatches.length != 1 ||
          '${nameMatches.single['id'] ?? ''}' != productId) {
        block(
          'Stock Journal voucher $number has an unmapped or ambiguous stock item.',
        );
        continue;
      }
      productIds.add(productId);
      if (_integer(entry['batchAllocationCount']) != 0) {
        block(
          'Stock Journal voucher $number uses batch allocations; this workspace tracks total stock only.',
        );
      }
      if (entry['hasAdditionalCosts'] == true) {
        block(
          'Stock Journal voucher $number has unsupported additional costs.',
        );
      }
      final sourceGodown = '${entry['godownName'] ?? ''}'.trim();
      final destinationGodown = '${entry['destinationGodownName'] ?? ''}'
          .trim();
      if (sourceGodown.isEmpty ||
          destinationGodown.isEmpty ||
          sourceGodown.toLowerCase() == destinationGodown.toLowerCase()) {
        block(
          'Stock Journal voucher $number does not identify two distinct source and destination godowns.',
        );
      }
      final parsedQuantity = _quantity('${entry['actualQuantity'] ?? ''}');
      final rate = _firstNumber('${entry['rate'] ?? ''}');
      final amount = _firstNumber('${entry['amount'] ?? ''}').abs();
      if (parsedQuantity == null ||
          !parsedQuantity.value.isFinite ||
          parsedQuantity.value == 0 ||
          !rate.isFinite ||
          rate <= 0 ||
          !amount.isFinite ||
          amount <= 0) {
        block(
          'Stock Journal voucher $number needs a positive quantity, rate, and value for every transfer line.',
        );
        continue;
      }
      if (parsedQuantity.unit.isEmpty ||
          parsedQuantity.unit.toLowerCase() !=
              '${mappedProduct['unit'] ?? ''}'.trim().toLowerCase()) {
        block(
          'Stock Journal voucher $number uses a missing or mismatched unit for ${mappedProduct['name']}.',
        );
      }
      if ((_money(parsedQuantity.value.abs() * rate) - amount).abs() > 0.02) {
        block(
          'Stock Journal voucher $number has a line value that does not match quantity × rate.',
        );
      }
      transferLineCount++;
      transferValue += amount;
    }
  }

  if (blockers.isNotEmpty) {
    return TallyStockJournalReplayPlan(
      blockers: blockers,
      period: period,
      voucherCount: rows.length,
      transferLineCount: transferLineCount,
      productCount: productIds.length,
      transferValue: _money(transferValue),
    );
  }

  final draft = (jsonDecode(jsonEncode(source)) as Map).cast<String, dynamic>();
  try {
    final replayedAt = DateTime.now().toIso8601String();
    final replayId =
        'TALLY-STOCK-JOURNAL-${DateTime.now().microsecondsSinceEpoch}';
    final audit = draft.putIfAbsent('audit', () => <dynamic>[]) as List;
    final archivedRows = (draft['legacyVoucherHistory'] as List)
        .whereType<Map>()
        .where(
          (row) =>
              isTallyStockJournalVoucher(row) &&
              '${row['sourceImportBatchId'] ?? ''}' == batchId,
        )
        .toList();
    for (final archived in archivedRows) {
      archived['replayedFromHistory'] = true;
      archived['stockReplayStatus'] =
          'Internal transfer verified; total stock unchanged';
      archived['stockJournalReplayId'] = replayId;
      archived['replayedAt'] = replayedAt;
      archived['replayedBy'] = actor;
      audit.insert(0, {
        'action': 'Tally Stock Journal replayed',
        'detail':
            '${archived['sourceVoucherNumber']} · internal stock transfer verified · ${_money(_amount(archived['amount'])).toStringAsFixed(2)}',
        'changes': [
          'Stock Journal transfer validated against the mapped product and distinct godowns',
          'aggregate stock and accounting unchanged',
        ],
        'user': actor,
        'at': replayedAt,
      });
    }
    final batchIndex = (draft['tallyVoucherImportBatches'] as List).indexWhere(
      (raw) => raw is Map && '${raw['id'] ?? ''}' == batchId,
    );
    if (batchIndex < 0) {
      throw StateError('The Stock Journal batch disappeared during replay.');
    }
    final updatedBatch = Map<String, dynamic>.from(
      (draft['tallyVoucherImportBatches'] as List)[batchIndex] as Map,
    );
    updatedBatch['replayedAt'] = replayedAt;
    updatedBatch['replayedBy'] = actor;
    updatedBatch['replayedCount'] = _integer(updatedBatch['importedCount']);
    updatedBatch['replayKind'] = 'Stock Journal';
    (draft['tallyVoucherImportBatches'] as List)[batchIndex] = updatedBatch;

    (draft.putIfAbsent('tallyStockJournalReplays', () => <dynamic>[]) as List)
        .insert(0, {
          'id': replayId,
          'periodFrom': period.from,
          'periodThrough': period.through,
          'invoiceReplayId': invoiceReplayId,
          'settlementReplayId': settlementReplayId,
          'returnReplayId': returnReplayId,
          'stockJournalBatchId': batchId,
          'voucherCount': rows.length,
          'transferLineCount': transferLineCount,
          'productCount': productIds.length,
          'transferValue': _money(transferValue),
          'aggregateStockChanged': false,
          'accountingChanged': false,
          'replayedAt': replayedAt,
          'replayedBy': actor,
        });
    final invoiceReplayIndex = (draft['tallyInvoiceReplays'] as List)
        .indexWhere(
          (raw) => raw is Map && '${raw['id'] ?? ''}' == invoiceReplayId,
        );
    if (invoiceReplayIndex < 0) {
      throw StateError('The invoice replay disappeared during replay.');
    }
    final updatedInvoiceReplay = Map<String, dynamic>.from(
      (draft['tallyInvoiceReplays'] as List)[invoiceReplayIndex] as Map,
    );
    updatedInvoiceReplay['stockJournalReplayId'] = replayId;
    (draft['tallyInvoiceReplays'] as List)[invoiceReplayIndex] =
        updatedInvoiceReplay;

    return TallyStockJournalReplayPlan(
      blockers: const [],
      period: period,
      voucherCount: rows.length,
      transferLineCount: transferLineCount,
      productCount: productIds.length,
      transferValue: _money(transferValue),
      data: draft,
    );
  } catch (error) {
    return TallyStockJournalReplayPlan(
      blockers: [
        'Replay stopped without saving any changes: ${error.toString().replaceFirst('FormatException: ', '')}',
      ],
      period: period,
      voucherCount: rows.length,
      transferLineCount: transferLineCount,
      productCount: productIds.length,
      transferValue: _money(transferValue),
    );
  }
}

bool _controlPeriodMatches(Map batch, TallyInvoiceReplayPeriod period) {
  final control = batch['sourceControl'];
  return control is Map &&
      control['periodFrom'] == period.from &&
      control['periodThrough'] == period.through;
}

bool _controlMatches(Map batch, TallyInvoiceReplayPeriod period) {
  final control = batch['sourceControl'];
  return control is Map &&
      control['status'] == 'matched' &&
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
      _integer(control['duplicateSourceVoucherCount']) == 0 &&
      _integer(batch['skippedCount']) == 0;
}

bool _replayMatches(
  Map replay,
  TallyInvoiceReplayPeriod period,
  String invoiceReplayId, {
  String? settlementReplayId,
}) =>
    replay['periodFrom'] == period.from &&
    replay['periodThrough'] == period.through &&
    '${replay['invoiceReplayId'] ?? ''}' == invoiceReplayId &&
    (settlementReplayId == null ||
        '${replay['settlementReplayId'] ?? ''}' == settlementReplayId);

({double value, String unit})? _quantity(String raw) {
  final match = RegExp(r'^\s*([+-]?\s*\d+(?:,\d{3})*(?:\.\d+)?)\s*(.*?)\s*$')
      .firstMatch(raw);
  if (match == null) return null;
  final value = double.tryParse(
    match.group(1)!.replaceAll(',', '').replaceAll(RegExp(r'\s+'), ''),
  );
  if (value == null || !value.isFinite) return null;
  return (value: value, unit: match.group(2)!.trim());
}

double _firstNumber(String value) {
  final match = RegExp(r'-?\d+(?:,\d{3})*(?:\.\d+)?').firstMatch(value);
  return double.tryParse(match?.group(0)?.replaceAll(',', '') ?? '') ?? 0;
}

double _amount(dynamic value) => value is num
    ? value.toDouble()
    : double.tryParse('$value'.replaceAll(',', '').trim()) ?? 0;

double _number(dynamic value) => _amount(value);

int _integer(dynamic value) =>
    value is num ? value.toInt() : int.tryParse('$value') ?? 0;

double _money(double value) => (value * 100).roundToDouble() / 100;

bool _validDay(String value) {
  if (!RegExp(r'^\d{4}-\d{2}-\d{2}$').hasMatch(value)) return false;
  final date = DateTime.tryParse(value);
  return date != null && date.toIso8601String().substring(0, 10) == value;
}
