import 'dart:convert';

import 'tally_invoice_replay.dart';
import 'tally_voucher_import.dart';

class TallyStockReplayPlan {
  const TallyStockReplayPlan({
    required this.blockers,
    required this.period,
    required this.voucherCount,
    required this.productCount,
    required this.valueIncrease,
    required this.valueDecrease,
    this.data,
  });

  final List<String> blockers;
  final TallyInvoiceReplayPeriod period;
  final int voucherCount;
  final int productCount;
  final double valueIncrease;
  final double valueDecrease;
  final Map<String, dynamic>? data;

  bool get canReplay => blockers.isEmpty && data != null;
}

List<TallyInvoiceReplayPeriod> tallyStockReplayPeriods(
  Map<String, dynamic> data,
) {
  final periods = <String, TallyInvoiceReplayPeriod>{};
  for (final raw in data['tallyVoucherImportBatches'] as List? ?? const []) {
    if (raw is! Map || raw['kind'] != 'Physical Stock') continue;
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

TallyStockReplayPlan prepareTallyStockReplay({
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
  if (invoiceReplayId.isEmpty) {
    block('The invoice replay for ${period.label} has no ID.');
  }
  if ('${invoiceReplay['returnReplayId'] ?? ''}'.isEmpty ||
      '${invoiceReplay['physicalStockReplayId'] ?? ''}'.isNotEmpty ||
      '${invoiceReplay['stockJournalReplayId'] ?? ''}'.isNotEmpty ||
      '${invoiceReplay['stockReplayId'] ?? ''}'.isNotEmpty) {
    block(
      'Replay Tally settlements and returns for ${period.label} before stock counts.',
    );
  }
  final settlementReplayId = '${invoiceReplay['settlementReplayId'] ?? ''}';
  final settlementReplays =
      (source['tallySettlementReplays'] as List? ?? const [])
          .whereType<Map>()
          .where((replay) => '${replay['id'] ?? ''}' == settlementReplayId)
          .toList();
  if (settlementReplayId.isEmpty || settlementReplays.length != 1) {
    block('The Tally settlement replay for ${period.label} is missing.');
  } else if (settlementReplays.single['periodFrom'] != period.from ||
      settlementReplays.single['periodThrough'] != period.through ||
      '${settlementReplays.single['invoiceReplayId'] ?? ''}' !=
          invoiceReplayId) {
    block('The Tally settlement replay does not match this invoice period.');
  }
  final returnReplayId = '${invoiceReplay['returnReplayId'] ?? ''}';
  final returnReplays = (source['tallyReturnReplays'] as List? ?? const [])
      .whereType<Map>()
      .where((replay) => '${replay['id'] ?? ''}' == returnReplayId)
      .toList();
  if (returnReplayId.isNotEmpty && returnReplays.length == 1) {
    final replay = returnReplays.single;
    if (replay['periodFrom'] != period.from ||
        replay['periodThrough'] != period.through ||
        '${replay['invoiceReplayId'] ?? ''}' != invoiceReplayId ||
        '${replay['settlementReplayId'] ?? ''}' != settlementReplayId) {
      block('The Tally return replay does not match this invoice period.');
    }
  } else {
    block('The Tally return replay for ${period.label} is missing.');
  }

  final batches = (source['tallyVoucherImportBatches'] as List? ?? const [])
      .whereType<Map>()
      .toList();
  void verifyReplayedBatch(String kind, String id) {
    final matches = batches
        .where(
          (candidate) =>
              candidate['kind'] == kind && '${candidate['id'] ?? ''}' == id,
        )
        .toList();
    if (id.isEmpty || matches.length != 1) {
      block('The replayed $kind batch for ${period.label} is missing.');
      return;
    }
    final candidate = matches.single;
    if (!_controlMatches(candidate, period) ||
        candidate['replayedAt'] == null ||
        _integer(candidate['replayedCount']) !=
            _integer(candidate['importedCount'])) {
      block(
        'The replayed $kind batch for ${period.label} is no longer complete.',
      );
    }
  }

  verifyReplayedBatch('Sales', '${invoiceReplay['salesBatchId'] ?? ''}');
  verifyReplayedBatch(
    'Purchases',
    '${invoiceReplay['purchasesBatchId'] ?? ''}',
  );
  if (settlementReplays.length == 1) {
    verifyReplayedBatch(
      'Receipts',
      '${settlementReplays.single['receiptBatchId'] ?? ''}',
    );
    verifyReplayedBatch(
      'Payments',
      '${settlementReplays.single['paymentBatchId'] ?? ''}',
    );
  }
  if (returnReplays.length == 1) {
    verifyReplayedBatch(
      'Credit notes',
      '${returnReplays.single['creditNoteBatchId'] ?? ''}',
    );
    verifyReplayedBatch(
      'Debit notes',
      '${returnReplays.single['debitNoteBatchId'] ?? ''}',
    );
  }
  final batchMatches = batches
      .where(
        (batch) =>
            batch['kind'] == 'Physical Stock' &&
            _controlPeriodMatches(batch, period),
      )
      .toList();
  final eligibleBatches = batchMatches
      .where(
        (batch) =>
            batch['replayedAt'] == null &&
            _integer(batch['skippedCount']) == 0 &&
            _controlMatches(batch, period),
      )
      .toList();
  if (eligibleBatches.length != 1) {
    block(
      eligibleBatches.isEmpty
          ? 'Import and reconcile one unreplayed Physical Stock batch for ${period.label}.'
          : 'More than one eligible Physical Stock batch exists for ${period.label}; resolve the ambiguity.',
    );
  }
  final batch = eligibleBatches.length == 1
      ? eligibleBatches.single
      : const <String, dynamic>{};
  final batchId = '${batch['id'] ?? ''}';
  if (batchId.isEmpty) block('The Physical Stock batch has no ID.');
  final allBatchIds = batches.map((raw) => '${raw['id'] ?? ''}').toList();
  if (allBatchIds.where((id) => id == batchId).length != 1) {
    block('Tally import batches contain a duplicate Physical Stock batch ID.');
  }

  final rows = (source['legacyVoucherHistory'] as List? ?? const [])
      .whereType<Map>()
      .where(
        (row) =>
            isTallyPhysicalStockVoucher(row) &&
            '${row['sourceImportBatchId'] ?? ''}' == batchId,
      )
      .toList();
  final control = batch['sourceControl'] as Map? ?? const {};
  if (rows.length != _integer(batch['importedCount']) ||
      rows.length != _integer(control['sourceVoucherCount']) ||
      rows.length != _integer(control['importedVoucherCount'])) {
    block('Physical Stock history does not match its Day Book control count.');
  }
  final archivedAmount = rows.fold<double>(
    0,
    (sum, row) => sum + _amount(row['amount']),
  );
  if ((archivedAmount - _amount(control['sourceAmount'])).abs() > 0.01 ||
      (archivedAmount - _amount(control['importedAmount'])).abs() > 0.01) {
    block('Physical Stock history does not match its Day Book control amount.');
  }
  if (batchId.isNotEmpty && batch['replayedAt'] != null) {
    block(
      'Physical Stock batch was already replayed on ${batch['replayedAt']}.',
    );
  }

  final productRows = (source['products'] as List? ?? const [])
      .whereType<Map>()
      .toList();
  final productsById = <String, Map>{
    for (final product in productRows)
      if ('${product['id'] ?? ''}'.isNotEmpty) '${product['id']}': product,
  };
  final seenVoucherNumbers = <String>{};
  final events =
      <({Map row, String day, String number, Map<String, double> counts})>[];
  for (final row in rows) {
    final number = '${row['sourceVoucherNumber'] ?? ''}'.trim();
    final day = '${row['date'] ?? ''}'.split('T').first;
    if (number.isEmpty ||
        !_validDay(day) ||
        day.compareTo(period.from) < 0 ||
        day.compareTo(period.through) > 0) {
      block(
        'A Physical Stock voucher has a missing number or out-of-period date.',
      );
      continue;
    }
    if (!seenVoucherNumbers.add(number.toLowerCase())) {
      block(
        'Physical Stock voucher number $number is duplicated in its batch.',
      );
    }
    final entries = (row['inventoryEntries'] as List? ?? const [])
        .whereType<Map>()
        .toList();
    if (entries.isEmpty ||
        _integer(row['inventoryEntryCount']) != entries.length ||
        _integer(row['unusableInventoryLineCount']) != 0) {
      block(
        'Physical Stock voucher $number has missing or unusable item lines.',
      );
    }
    final counts = <String, double>{};
    final units = <String, String>{};
    for (final entry in entries) {
      final stockItem = '${entry['stockItem'] ?? ''}'.trim();
      final mappedId = '${entry['productId'] ?? ''}'.trim();
      final nameMatches = productRows
          .where(
            (product) =>
                '${product['name'] ?? ''}'.trim().toLowerCase() ==
                stockItem.toLowerCase(),
          )
          .toList();
      final productId = mappedId.isNotEmpty
          ? mappedId
          : nameMatches.length == 1
          ? '${nameMatches.single['id'] ?? ''}'
          : '';
      if (stockItem.isEmpty ||
          productId.isEmpty ||
          !productsById.containsKey(productId) ||
          nameMatches.length > 1) {
        block(
          'Physical Stock voucher $number has an unmapped or ambiguous stock item.',
        );
        continue;
      }
      if ('${entry['godownName'] ?? ''}'.trim().isNotEmpty ||
          '${entry['batchName'] ?? ''}'.trim().isNotEmpty ||
          _integer(entry['batchAllocationCount']) > 0) {
        block(
          'Physical Stock voucher $number uses a godown or batch; this workspace tracks total stock only.',
        );
        continue;
      }
      final quantityText = '${entry['actualQuantity'] ?? ''}'.trim();
      final quantityMatch = RegExp(
        r'^\s*(-?\d+(?:,\d{3})*(?:\.\d+)?)\s*(.*?)\s*$',
      ).firstMatch(quantityText);
      final quantity = quantityMatch == null
          ? double.nan
          : double.tryParse(quantityMatch.group(1)!.replaceAll(',', '')) ??
                double.nan;
      final unit = (quantityMatch?.group(2) ?? '').trim().toLowerCase();
      if (!quantity.isFinite || quantity < 0) {
        block(
          'Physical Stock voucher $number has an invalid counted quantity.',
        );
        continue;
      }
      final productUnit = '${productsById[productId]!['unit'] ?? ''}'
          .trim()
          .toLowerCase();
      if (unit.isNotEmpty && productUnit.isNotEmpty && unit != productUnit) {
        block(
          'Physical Stock voucher $number uses unit "$unit" for ${productsById[productId]!['name']}, but the product uses "$productUnit".',
        );
        continue;
      }
      if (units.containsKey(productId) && units[productId] != unit) {
        block(
          'Physical Stock voucher $number has mixed units for one product.',
        );
        continue;
      }
      units[productId] = unit;
      counts[productId] = (counts[productId] ?? 0) + quantity;
    }
    events.add((row: row, day: day, number: number, counts: counts));
  }
  events.sort((left, right) {
    final dateOrder = left.day.compareTo(right.day);
    if (dateOrder != 0) return dateOrder;
    return left.number.compareTo(right.number);
  });
  final seenProductDays = <String>{};
  final existingMovements = (source['stockMovements'] as List? ?? const [])
      .whereType<Map>()
      .toList();
  final openingAsOf = '${invoiceReplay['openingAsOf'] ?? ''}';
  var valueIncrease = 0.0;
  var valueDecrease = 0.0;
  var previewStock = <String, double>{};
  var previewCost = <String, double>{};
  for (final event in events) {
    for (final entry in event.counts.entries) {
      final productId = entry.key;
      final product = productsById[productId]!;
      final count = _money(entry.value);
      final productKey = '$productId|${event.day}';
      if (!seenProductDays.add(productKey)) {
        block(
          'More than one Physical Stock voucher counts ${product['name']} on ${event.day}; the count order is ambiguous.',
        );
      }
      if (openingAsOf.isNotEmpty && event.day.compareTo(openingAsOf) <= 0) {
        block(
          'Physical Stock voucher ${event.number} is on or before the opening date.',
        );
      }
      final laterMovement = existingMovements.any((movement) {
        final moveDay = '${movement['date'] ?? ''}'.split('T').first;
        return '${movement['productId'] ?? ''}' == productId &&
            _validDay(moveDay) &&
            moveDay.compareTo(event.day) >= 0;
      });
      if (laterMovement) {
        block(
          'Physical Stock voucher ${event.number} predates a same-day or later stock movement for ${product['name']}; replay invoices, returns, and later stock activity in chronological order first.',
        );
      }
      final currentStock = previewStock[productId] ?? _amount(product['stock']);
      final currentCost = previewCost[productId] ?? _productCost(product);
      if (!currentStock.isFinite ||
          currentStock < 0 ||
          !currentCost.isFinite ||
          currentCost < 0) {
        block('Product ${product['name']} has invalid stock or average cost.');
        continue;
      }
      final delta = _money(count - currentStock);
      final value = _money(delta * currentCost);
      if (delta != 0 && currentCost <= 0) {
        block(
          'Product ${product['name']} needs a positive saved average cost before its physical count can change inventory value.',
        );
      }
      for (final rawEntry
          in (event.row['inventoryEntries'] as List? ?? const [])
              .whereType<Map>()) {
        final rawId = '${rawEntry['productId'] ?? ''}';
        if (rawId != productId) continue;
        final sourceRateText = '${rawEntry['rate'] ?? ''}'.trim();
        final sourceAmountText = '${rawEntry['amount'] ?? ''}'.trim();
        final sourceRate = _firstNumber(sourceRateText);
        final sourceAmount = _firstNumber(sourceAmountText);
        if (sourceRateText.isNotEmpty &&
            sourceRate > 0 &&
            (sourceRate - currentCost).abs() > 0.01) {
          block(
            'Physical Stock voucher ${event.number} uses a rate that differs from the saved average cost for ${product['name']}.',
          );
        }
        final lineQuantity = _firstNumber(
          '${rawEntry['actualQuantity'] ?? ''}',
        );
        if (sourceAmountText.isNotEmpty &&
            sourceAmount > 0 &&
            lineQuantity > 0) {
          final sourceUnitValue = sourceAmount.abs() / lineQuantity.abs();
          if ((sourceUnitValue - currentCost).abs() > 0.01) {
            block(
              'Physical Stock voucher ${event.number} valuation differs from the saved average cost for ${product['name']}.',
            );
          }
        }
      }
      if (delta > 0) valueIncrease += value;
      if (delta < 0) valueDecrease += -value;
      previewStock[productId] = count;
      previewCost[productId] = currentCost;
    }
  }

  final distinctProducts = previewStock.length;
  final voucherCount = rows.length;
  final summaryIncrease = _money(valueIncrease);
  final summaryDecrease = _money(valueDecrease);
  if (blockers.isNotEmpty) {
    return TallyStockReplayPlan(
      blockers: blockers,
      period: period,
      voucherCount: voucherCount,
      productCount: distinctProducts,
      valueIncrease: summaryIncrease,
      valueDecrease: summaryDecrease,
    );
  }

  final draft = (jsonDecode(jsonEncode(source)) as Map).cast<String, dynamic>();
  try {
    final draftProducts = (draft['products'] as List).whereType<Map>().toList();
    final draftProductsById = {
      for (final product in draftProducts) '${product['id']}': product,
    };
    final stockMovements =
        draft.putIfAbsent('stockMovements', () => <dynamic>[]) as List;
    final journals = draft.putIfAbsent('journals', () => <dynamic>[]) as List;
    final audit = draft.putIfAbsent('audit', () => <dynamic>[]) as List;
    final replayedAt = DateTime.now().toIso8601String();
    var movementNumber = 0;
    var valueDeltaTotal = 0.0;
    final replayedProducts = <String>{};
    for (final event in events) {
      final archived = (draft['legacyVoucherHistory'] as List)
          .whereType<Map>()
          .firstWhere(
            (row) => '${row['id'] ?? ''}' == '${event.row['id'] ?? ''}',
          );
      for (final countEntry in event.counts.entries) {
        final product = draftProductsById[countEntry.key]!;
        final before = _money(_amount(product['stock']));
        final after = _money(countEntry.value);
        final averageCost = _productCost(product);
        final delta = _money(after - before);
        final value = _money(delta * averageCost);
        final timestamp = DateTime.parse(event.day).toIso8601String();
        final movementId = 'TALLY-STOCK-$batchId-${movementNumber++}';
        product['stock'] = after;
        stockMovements.insert(0, {
          'id': movementId,
          'productId': countEntry.key,
          'product': product['name'],
          'type': 'Physical Stock Count',
          'quantity': delta.abs(),
          'before': before,
          'after': after,
          'reference': 'Tally Physical Stock · ${event.number}',
          'date': timestamp,
          'user': actor,
          'legacySource': 'Tally',
          'sourceVoucherNumber': event.number,
          'sourceVoucherType': event.row['sourceVoucherType'],
          'sourceImportBatchId': batchId,
        });
        if (value != 0) {
          final entries = <Map<String, dynamic>>[
            if (value > 0)
              {'account': 'Inventory', 'debit': value, 'credit': 0.0}
            else
              {'account': 'Inventory', 'debit': 0.0, 'credit': -value},
            if (value > 0)
              {'account': 'Inventory adjustment', 'debit': 0.0, 'credit': value}
            else
              {
                'account': 'Inventory adjustment',
                'debit': -value,
                'credit': 0.0,
              },
          ];
          final journalId = '$movementId-JOURNAL';
          if (journals.any((raw) => raw is Map && raw['id'] == journalId)) {
            throw StateError('A physical stock journal already exists.');
          }
          journals.insert(0, {
            'id': journalId,
            'reference': 'Tally Physical Stock · ${event.number}',
            'date': timestamp,
            'user': actor,
            'sourceType': 'tallyPhysicalStock',
            'sourceId': movementId,
            'sourceVoucherNumber': event.number,
            'sourceVoucherType': event.row['sourceVoucherType'],
            'sourceImportBatchId': batchId,
            'legacySource': 'Tally',
            'entries': entries,
          });
          valueDeltaTotal += value;
        }
        replayedProducts.add(countEntry.key);
        audit.insert(0, {
          'action': 'Tally physical stock replayed',
          'detail':
              '${event.number} · ${product['name']} · ${before.toStringAsFixed(2)} → ${after.toStringAsFixed(2)}',
          'changes': [
            'physical stock count applied',
            if (value != 0) 'inventory value and stock adjustment posted',
            'stock movement recorded',
          ],
          'user': actor,
          'at': replayedAt,
        });
      }
      archived['replayedFromHistory'] = true;
      archived['stockReplayStatus'] = 'Physical count posted';
      archived['replayedAt'] = replayedAt;
      archived['replayedBy'] = actor;
    }

    final batchIndex = (draft['tallyVoucherImportBatches'] as List).indexWhere(
      (raw) => raw is Map && '${raw['id'] ?? ''}' == batchId,
    );
    if (batchIndex < 0) {
      return TallyStockReplayPlan(
        blockers: const ['The Physical Stock batch disappeared during replay.'],
        period: period,
        voucherCount: voucherCount,
        productCount: distinctProducts,
        valueIncrease: summaryIncrease,
        valueDecrease: summaryDecrease,
      );
    }
    final updatedBatch = Map<String, dynamic>.from(
      (draft['tallyVoucherImportBatches'] as List)[batchIndex] as Map,
    );
    updatedBatch['replayedAt'] = replayedAt;
    updatedBatch['replayedBy'] = actor;
    updatedBatch['replayedCount'] = _integer(updatedBatch['importedCount']);
    updatedBatch['replayKind'] = 'Physical Stock';
    (draft['tallyVoucherImportBatches'] as List)[batchIndex] = updatedBatch;

    final replayId = 'TALLY-STOCK-${DateTime.now().microsecondsSinceEpoch}';
    (draft.putIfAbsent('tallyStockReplays', () => <dynamic>[]) as List).insert(
      0,
      {
        'id': replayId,
        'periodFrom': period.from,
        'periodThrough': period.through,
        'invoiceReplayId': invoiceReplayId,
        'settlementReplayId': settlementReplayId,
        'returnReplayId': returnReplayId,
        'physicalStockBatchId': batchId,
        'voucherCount': voucherCount,
        'productCount': replayedProducts.length,
        'valueIncrease': summaryIncrease,
        'valueDecrease': summaryDecrease,
        'valueDelta': _money(valueDeltaTotal),
        'replayedAt': replayedAt,
        'replayedBy': actor,
      },
    );
    final invoiceReplayIndex = (draft['tallyInvoiceReplays'] as List)
        .indexWhere(
          (raw) => raw is Map && '${raw['id'] ?? ''}' == invoiceReplayId,
        );
    if (invoiceReplayIndex >= 0) {
      final updated = Map<String, dynamic>.from(
        (draft['tallyInvoiceReplays'] as List)[invoiceReplayIndex] as Map,
      );
      updated['physicalStockReplayId'] = replayId;
      updated['stockReplayedAt'] = replayedAt;
      updated['stockReplayedBy'] = actor;
      (draft['tallyInvoiceReplays'] as List)[invoiceReplayIndex] = updated;
    }

    return TallyStockReplayPlan(
      blockers: const [],
      period: period,
      voucherCount: voucherCount,
      productCount: replayedProducts.length,
      valueIncrease: summaryIncrease,
      valueDecrease: summaryDecrease,
      data: draft,
    );
  } catch (error) {
    block(
      'Replay stopped without saving any changes: ${error.toString().replaceFirst('FormatException: ', '')}',
    );
    return TallyStockReplayPlan(
      blockers: blockers,
      period: period,
      voucherCount: voucherCount,
      productCount: distinctProducts,
      valueIncrease: summaryIncrease,
      valueDecrease: summaryDecrease,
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
      _integer(control['duplicateSourceVoucherCount']) == 0 &&
      _integer(batch['skippedCount']) == 0;
}

bool _validDay(String value) {
  if (!RegExp(r'^\d{4}-\d{2}-\d{2}$').hasMatch(value)) return false;
  final date = DateTime.tryParse(value);
  return date != null &&
      date.year.toString().padLeft(4, '0') == value.substring(0, 4) &&
      date.month.toString().padLeft(2, '0') == value.substring(5, 7) &&
      date.day.toString().padLeft(2, '0') == value.substring(8, 10);
}

double _firstNumber(String value) {
  final match = RegExp(r'-?\d+(?:,\d{3})*(?:\.\d+)?').firstMatch(value);
  return double.tryParse(match?.group(0)?.replaceAll(',', '') ?? '') ?? 0;
}

double _amount(dynamic value) => value is num
    ? value.toDouble()
    : double.tryParse('$value'.replaceAll(',', '').trim()) ?? 0;

double _productCost(Map product) {
  final averageCost = _amount(product['averageCost']);
  return averageCost > 0 ? averageCost : _amount(product['cost']);
}

int _integer(dynamic value) =>
    value is num ? value.toInt() : int.tryParse('$value') ?? 0;

double _money(double value) => (value * 100).roundToDouble() / 100;
