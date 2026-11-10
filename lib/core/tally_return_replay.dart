import 'dart:convert';

import 'tally_invoice_replay.dart';
import 'tally_voucher_import.dart';
import 'transactions.dart';

const _returnKinds = ['Credit notes', 'Debit notes'];
const _invoiceKinds = ['Sales', 'Purchases'];
const _againstReferenceTypes = {'agst ref', 'against ref', 'against reference'};

class TallyReturnReplayPlan {
  const TallyReturnReplayPlan({
    required this.blockers,
    required this.period,
    required this.creditNoteCount,
    required this.debitNoteCount,
    required this.creditAmount,
    required this.debitAmount,
    this.data,
  });

  final List<String> blockers;
  final TallyInvoiceReplayPeriod period;
  final int creditNoteCount;
  final int debitNoteCount;
  final double creditAmount;
  final double debitAmount;
  final Map<String, dynamic>? data;

  bool get canReplay => blockers.isEmpty && data != null;
}

/// Lists invoice periods that have completed invoice and settlement replay and
/// have at least one matched Tally credit/debit note batch.
List<TallyInvoiceReplayPeriod> tallyReturnReplayPeriods(
  Map<String, dynamic> data,
) {
  final batches = (data['tallyVoucherImportBatches'] as List? ?? const [])
      .whereType<Map>()
      .toList();
  final settlementReplays =
      (data['tallySettlementReplays'] as List? ?? const [])
          .whereType<Map>()
          .toList();
  final invoiceReplays = (data['tallyInvoiceReplays'] as List? ?? const [])
      .whereType<Map>()
      .toList();
  final periods = <String, TallyInvoiceReplayPeriod>{};
  for (final invoiceReplay in invoiceReplays) {
    final replayId = '${invoiceReplay['settlementReplayId'] ?? ''}';
    if (replayId.isEmpty) continue;
    final settlementReplay = settlementReplays.where(
      (replay) =>
          '${replay['id'] ?? ''}' == replayId &&
          '${replay['periodFrom'] ?? ''}' ==
              '${invoiceReplay['periodFrom'] ?? ''}' &&
          '${replay['periodThrough'] ?? ''}' ==
              '${invoiceReplay['periodThrough'] ?? ''}' &&
          '${replay['invoiceReplayId'] ?? ''}' ==
              '${invoiceReplay['id'] ?? ''}',
    );
    if (settlementReplay.length != 1) continue;
    final from = '${invoiceReplay['periodFrom'] ?? ''}';
    final through = '${invoiceReplay['periodThrough'] ?? ''}';
    if (!_validDay(from) ||
        !_validDay(through) ||
        from.compareTo(through) > 0) {
      continue;
    }
    final hasCreditControl = batches.any(
      (batch) =>
          batch['kind'] == 'Credit notes' &&
          _controlPeriodMatches(batch, from, through),
    );
    final hasDebitControl = batches.any(
      (batch) =>
          batch['kind'] == 'Debit notes' &&
          _controlPeriodMatches(batch, from, through),
    );
    if (hasCreditControl && hasDebitControl) {
      final period = TallyInvoiceReplayPeriod(from, through);
      periods[period.key] = period;
    }
  }
  final keys = periods.keys.toList()..sort();
  return keys.map((key) => periods[key]!).toList();
}

/// Simulates Tally credit/debit notes as live sales/purchase returns after
/// their invoice and settlement history has been replayed. A note must have a
/// single against-reference to one same-contact invoice. For accurate average
/// costing, it also requires that note to occur after every later stock move
/// for each returned product.
TallyReturnReplayPlan prepareTallyReturnReplay({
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
    block('The Tally return period is invalid.');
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
  final settlementReplayId = '${invoiceReplay['settlementReplayId'] ?? ''}';
  final settlementReplays =
      (source['tallySettlementReplays'] as List? ?? const [])
          .whereType<Map>()
          .where((replay) => '${replay['id'] ?? ''}' == settlementReplayId)
          .toList();
  if (settlementReplayId.isEmpty || settlementReplays.length != 1) {
    block(
      'Replay Tally receipts and payments for ${period.label} before returns.',
    );
  }
  final settlementReplay = settlementReplays.length == 1
      ? settlementReplays.single
      : const <String, dynamic>{};
  if (settlementReplay['periodFrom'] != period.from ||
      settlementReplay['periodThrough'] != period.through ||
      '${settlementReplay['invoiceReplayId'] ?? ''}' !=
          '${invoiceReplay['id'] ?? ''}') {
    block('The settlement replay does not match this invoice period.');
  }
  final priorReturnReplays = (source['tallyReturnReplays'] as List? ?? const [])
      .whereType<Map>()
      .where(
        (replay) =>
            replay['periodFrom'] == period.from &&
            replay['periodThrough'] == period.through,
      );
  if (priorReturnReplays.isNotEmpty ||
      invoiceReplay['returnReplayId'] != null) {
    block('Tally returns for ${period.label} were already replayed.');
  }
  if (invoiceReplay['physicalStockReplayId'] != null ||
      invoiceReplay['stockJournalReplayId'] != null ||
      invoiceReplay['stockReplayId'] != null) {
    block('Tally stock adjustments for ${period.label} were already replayed.');
  }

  final selectedBatches = <String, Map>{};
  for (final kind in _invoiceKinds) {
    final batchId =
        '${invoiceReplay[kind == 'Sales' ? 'salesBatchId' : 'purchasesBatchId'] ?? ''}';
    final matches = batches
        .where(
          (batch) => batch['kind'] == kind && '${batch['id'] ?? ''}' == batchId,
        )
        .toList();
    if (batchId.isEmpty || matches.length != 1) {
      block('The replayed $kind batch for ${period.label} is missing.');
      continue;
    }
    selectedBatches[kind] = matches.single;
    if (matches.single['replayedAt'] == null ||
        !_controlMatches(matches.single, period) ||
        _integer(matches.single['replayedCount']) !=
            _integer(matches.single['importedCount'])) {
      block('The $kind invoice batch is no longer fully replayed.');
    }
  }
  for (final kind in const ['Receipts', 'Payments']) {
    final batchId =
        '${settlementReplay[kind == 'Receipts' ? 'receiptBatchId' : 'paymentBatchId'] ?? ''}';
    final matches = batches
        .where(
          (batch) => batch['kind'] == kind && '${batch['id'] ?? ''}' == batchId,
        )
        .toList();
    if (batchId.isEmpty || matches.length != 1) {
      block('The replayed $kind batch for ${period.label} is missing.');
      continue;
    }
    selectedBatches[kind] = matches.single;
    if (matches.single['replayedAt'] == null ||
        !_controlMatches(matches.single, period) ||
        _integer(matches.single['replayedCount']) !=
            _integer(matches.single['importedCount'])) {
      block('The $kind batch is no longer fully replayed.');
    }
  }

  final returnBatches = <String, Map>{};
  for (final kind in _returnKinds) {
    final matches = batches
        .where(
          (batch) =>
              batch['kind'] == kind &&
              _controlPeriodMatches(batch, period.from, period.through),
        )
        .toList();
    final eligible = matches
        .where(
          (batch) =>
              batch['replayedAt'] == null &&
              _integer(batch['skippedCount']) == 0 &&
              _controlMatches(batch, period),
        )
        .toList();
    if (eligible.length != 1) {
      block(
        eligible.isEmpty
            ? 'Import and reconcile one unreplayed $kind batch for ${period.label}.'
            : 'More than one eligible $kind batch exists for ${period.label}; resolve the ambiguity.',
      );
      continue;
    }
    final batch = eligible.single;
    returnBatches[kind] = batch;
    final control = batch['sourceControl'] as Map? ?? const {};
    final rows = _noteRows(source, kind, '${batch['id'] ?? ''}');
    final amount = rows.fold<double>(
      0,
      (sum, row) => sum + _amount(row['amount']),
    );
    if (rows.length != _integer(batch['importedCount']) ||
        rows.length != _integer(control['sourceVoucherCount']) ||
        rows.length != _integer(control['importedVoucherCount']) ||
        (amount - _amount(control['sourceAmount'])).abs() > 0.01 ||
        (amount - _amount(control['importedAmount'])).abs() > 0.01) {
      block('$kind archived voucher history does not match its control batch.');
    }
  }
  final allBatchIds = [
    ...selectedBatches.values.map((batch) => '${batch['id'] ?? ''}'),
    ...returnBatches.values.map((batch) => '${batch['id'] ?? ''}'),
  ];
  if (allBatchIds.toSet().length != allBatchIds.length) {
    block('Tally import batches have duplicate IDs; replay is blocked.');
  }

  final notes = <String, List<Map>>{
    for (final kind in _returnKinds)
      kind: returnBatches[kind] == null
          ? const <Map>[]
          : _noteRows(source, kind, '${returnBatches[kind]!['id']}'),
  };
  final creditNotes = notes['Credit notes']!;
  final debitNotes = notes['Debit notes']!;
  final creditAmount = creditNotes.fold<double>(
    0,
    (sum, note) => sum + _amount(note['amount']),
  );
  final debitAmount = debitNotes.fold<double>(
    0,
    (sum, note) => sum + _amount(note['amount']),
  );
  final eventRows =
      <({String kind, Map note})>[
        for (final note in creditNotes) (kind: 'Credit notes', note: note),
        for (final note in debitNotes) (kind: 'Debit notes', note: note),
      ]..sort((left, right) {
        final dateOrder = '${left.note['date']}'.compareTo(
          '${right.note['date']}',
        );
        if (dateOrder != 0) return dateOrder;
        return '${left.note['sourceVoucherNumber']}'.compareTo(
          '${right.note['sourceVoucherNumber']}',
        );
      });

  final contacts = (source['contacts'] as List? ?? const [])
      .whereType<Map>()
      .toList();
  final invoicesByKind = {
    'Credit notes': (source['sales'] as List? ?? const [])
        .whereType<Map>()
        .toList(),
    'Debit notes': (source['purchases'] as List? ?? const [])
        .whereType<Map>()
        .toList(),
  };
  final noteProductsByDay = <String>{};
  final latestItemMovementByProduct = <String, String>{};
  final invoiceCollections = ['sales', 'purchases'];
  for (final collection in invoiceCollections) {
    final expectedBatchId =
        '${selectedBatches[collection == 'sales' ? 'Sales' : 'Purchases']?['id'] ?? ''}';
    for (final invoice in source[collection] as List? ?? const []) {
      if (invoice is! Map || !_within(invoice['date'], period)) continue;
      final isExpected =
          invoice['legacySource'] == 'Tally' &&
          invoice['replayedFromHistory'] == true &&
          '${invoice['sourceImportBatchId'] ?? ''}' == expectedBatchId;
      if (!isExpected) {
        block(
          'Existing $collection activity falls inside ${period.label}; resolve it before replay.',
        );
      }
      for (final line
          in (invoice['items'] as List? ?? const []).whereType<Map>()) {
        final productId = '${line['productId'] ?? ''}';
        if (productId.isNotEmpty) {
          final day = '${invoice['date']}'.split('T').first;
          final prior = latestItemMovementByProduct[productId];
          if (prior == null || prior.compareTo(day) < 0) {
            latestItemMovementByProduct[productId] = day;
          }
        }
      }
    }
  }
  for (final kind in _invoiceKinds) {
    final batch = selectedBatches[kind];
    if (batch == null) continue;
    final collection = kind == 'Sales' ? 'sales' : 'purchases';
    final matching = (source[collection] as List? ?? const [])
        .whereType<Map>()
        .where(
          (invoice) =>
              '${invoice['sourceImportBatchId'] ?? ''}' == '${batch['id']}' &&
              invoice['legacySource'] == 'Tally' &&
              invoice['replayedFromHistory'] == true,
        );
    if (matching.length != _integer(batch['replayedCount'])) {
      block('$kind live invoice rows no longer match their replayed batch.');
    }
  }
  final expectedSettlementBatchIds = {
    for (final kind in const ['Receipts', 'Payments'])
      if (selectedBatches[kind] != null) '${selectedBatches[kind]!['id']}',
  };
  for (final kind in const ['Receipts', 'Payments']) {
    final batch = selectedBatches[kind];
    if (batch == null) continue;
    final matching = (source['payments'] as List? ?? const [])
        .whereType<Map>()
        .where(
          (payment) =>
              '${payment['sourceImportBatchId'] ?? ''}' == '${batch['id']}' &&
              payment['legacySource'] == 'Tally' &&
              payment['replayedFromHistory'] == true,
        );
    if (matching.length != _integer(batch['replayedCount'])) {
      block('$kind payment rows no longer match their replayed batch.');
    }
  }
  for (final raw in source['payments'] as List? ?? const []) {
    if (raw is! Map || !_within(raw['date'], period)) continue;
    if (raw['legacySource'] != 'Tally' ||
        raw['replayedFromHistory'] != true ||
        !expectedSettlementBatchIds.contains(
          '${raw['sourceImportBatchId'] ?? ''}',
        )) {
      block(
        'Existing payment activity falls inside ${period.label}; resolve it before return replay.',
      );
    }
  }
  for (final raw in source['returns'] as List? ?? const []) {
    if (raw is Map && _within(raw['date'], period)) {
      block(
        'Existing return activity falls inside ${period.label}; resolve it before replay to prevent duplicate postings.',
      );
    }
  }
  final expectedNoteBatchIds = {
    for (final batch in returnBatches.values) '${batch['id'] ?? ''}',
  };
  for (final raw in source['legacyVoucherHistory'] as List? ?? const []) {
    if (raw is! Map || !_within(raw['date'], period)) continue;
    final expectedArchive =
        raw['legacySource'] == 'Tally' &&
        raw['legacyImported'] == true &&
        ((_returnKinds.contains('${raw['historyKind']}') &&
                expectedNoteBatchIds.contains(
                  '${raw['sourceImportBatchId'] ?? ''}',
                )) ||
            isTallyPhysicalStockVoucher(raw) ||
            isTallyStockJournalVoucher(raw));
    if (!expectedArchive) {
      block(
        'Other Tally voucher history falls inside ${period.label}; resolve it before return replay.',
      );
    }
  }
  final allowedInvoiceIds = <String>{
    for (final collection in invoiceCollections)
      for (final invoice in source[collection] as List? ?? const [])
        if (invoice is Map &&
            _within(invoice['date'], period) &&
            invoice['legacySource'] == 'Tally' &&
            invoice['replayedFromHistory'] == true)
          '${invoice['id']}',
  };
  for (final raw in source['journals'] as List? ?? const []) {
    if (raw is! Map || !_within(raw['date'], period)) continue;
    final invoiceJournal =
        {'sale', 'purchase'}.contains('${raw['sourceType']}') &&
        allowedInvoiceIds.contains('${raw['sourceId'] ?? ''}');
    final paymentJournal =
        raw['sourceType'] == 'payment' &&
        raw['legacySource'] == 'Tally' &&
        '${raw['sourceVoucherNumber'] ?? ''}'.isNotEmpty;
    if (!invoiceJournal && !paymentJournal) {
      block(
        'Unmatched accounting activity exists inside ${period.label}; resolve it before return replay.',
      );
    }
  }

  final stockMovements = (source['stockMovements'] as List? ?? const [])
      .whereType<Map>()
      .toList();
  for (final event in eventRows) {
    final note = event.note;
    final voucher = '${note['sourceVoucherNumber'] ?? ''}'.trim();
    final day = '${note['date'] ?? ''}'.split('T').first;
    final expectedContactType = event.kind == 'Credit notes'
        ? 'Customer'
        : 'Supplier';
    final contactCandidates = contacts.where(
      (contact) =>
          '${contact['id'] ?? ''}' == '${note['contactId'] ?? ''}' &&
          contact['type'] == expectedContactType,
    );
    if (voucher.isEmpty ||
        !_validDay(day) ||
        day.compareTo(period.from) < 0 ||
        day.compareTo(period.through) > 0) {
      block(
        '${event.kind} voucher $voucher has an invalid or out-of-period date.',
      );
    }
    if (contactCandidates.length != 1) {
      block(
        '${event.kind} voucher $voucher has no unique mapped $expectedContactType.',
      );
    }
    final sourceAllocations = (note['sourceAllocations'] as List? ?? const [])
        .whereType<Map>()
        .toList();
    if (sourceAllocations.length != 1) {
      block(
        '${event.kind} voucher $voucher must have exactly one Tally against-reference to an original invoice.',
      );
    }
    final amount = _positiveAmount(note['amount']);
    if (amount == null) {
      block('${event.kind} voucher $voucher has an invalid amount.');
    }
    if (sourceAllocations.length == 1) {
      final allocation = sourceAllocations.single;
      final reference = '${allocation['reference'] ?? ''}'.trim();
      final allocationType = '${allocation['billType'] ?? ''}'.trim();
      final allocationAmount = _positiveAmount(allocation['amount']);
      if (reference.isEmpty ||
          !_againstReferenceTypes.contains(allocationType.toLowerCase()) ||
          allocationAmount == null ||
          amount == null ||
          (allocationAmount - amount).abs() > 0.01) {
        block(
          '${event.kind} voucher $voucher must allocate its full amount to one Against Ref.',
        );
      }
      final contactId = contactCandidates.length == 1
          ? '${contactCandidates.single['id']}'
          : '';
      final invoices = invoicesByKind[event.kind]!;
      final invoiceMatches = invoices.where(
        (invoice) =>
            invoice['legacySource'] == 'Tally' &&
            invoice['replayedFromHistory'] == true &&
            '${invoice['contactId'] ?? ''}' == contactId &&
            '${invoice['sourceVoucherNumber'] ?? ''}'.trim().toLowerCase() ==
                reference.toLowerCase(),
      );
      if (invoiceMatches.length != 1) {
        block(
          '${event.kind} voucher $voucher reference "$reference" ${invoiceMatches.isEmpty ? 'does not match a replayed invoice for the same contact' : 'matches more than one replayed invoice'}.',
        );
      } else {
        final original = invoiceMatches.single;
        final originalDate = DateTime.tryParse('${original['date'] ?? ''}');
        final noteDate = DateTime.tryParse(day);
        if (originalDate == null ||
            noteDate == null ||
            DateTime(
              originalDate.year,
              originalDate.month,
              originalDate.day,
            ).isAfter(DateTime(noteDate.year, noteDate.month, noteDate.day))) {
          block(
            '${event.kind} voucher $voucher predates its referenced invoice.',
          );
        }
        final noteLines = (note['items'] as List? ?? const [])
            .whereType<Map>()
            .toList();
        final originalLines = (original['items'] as List? ?? const [])
            .whereType<Map>()
            .toList();
        if (noteLines.isEmpty ||
            noteLines.any((line) => '${line['productId'] ?? ''}'.isEmpty) ||
            noteLines.map((line) => '${line['productId']}').toSet().length !=
                noteLines.length) {
          block(
            '${event.kind} voucher $voucher has missing, ambiguous, or repeated product mappings.',
          );
        }
        for (final line in noteLines) {
          final productId = '${line['productId'] ?? ''}';
          final originalProductLines = originalLines
              .where((item) => '${item['productId'] ?? ''}' == productId)
              .toList();
          final quantity = _positiveAmount(line['quantity']);
          if (originalProductLines.length != 1 || quantity == null) {
            block(
              '${event.kind} voucher $voucher product ${line['product'] ?? productId} does not map to one original invoice line.',
            );
          }
          final latestInvoiceDay = latestItemMovementByProduct[productId];
          if (latestInvoiceDay != null &&
              latestInvoiceDay.compareTo(day) >= 0) {
            block(
              '${event.kind} voucher $voucher must be dated after the last replayed stock movement for product ${line['product'] ?? productId} to preserve weighted-average cost.',
            );
          }
          final laterStockMoves = stockMovements.where((movement) {
            final movementDay = '${movement['date'] ?? ''}'.split('T').first;
            return '${movement['productId'] ?? ''}' == productId &&
                _validDay(movementDay) &&
                movementDay.compareTo(day) >= 0;
          });
          if (laterStockMoves.isNotEmpty) {
            block(
              '${event.kind} voucher $voucher predates a stock movement on or after its date for product ${line['product'] ?? productId}; weighted-average cost cannot be replayed safely.',
            );
          }
          final movementKey = '$productId|$day';
          if (!noteProductsByDay.add(movementKey)) {
            block(
              'More than one Tally return changes the same product on $day; source event ordering is unavailable.',
            );
          }
        }
      }
    }
  }

  if (blockers.isNotEmpty) {
    return TallyReturnReplayPlan(
      blockers: blockers,
      period: period,
      creditNoteCount: creditNotes.length,
      debitNoteCount: debitNotes.length,
      creditAmount: _money(creditAmount),
      debitAmount: _money(debitAmount),
    );
  }

  var draft = (jsonDecode(jsonEncode(source)) as Map).cast<String, dynamic>();
  final replayedAt = DateTime.now().toIso8601String();
  for (var index = 0; index < eventRows.length; index++) {
    final event = eventRows[index];
    final note = event.note;
    final allocation = (note['sourceAllocations'] as List)
        .whereType<Map>()
        .single;
    final reference = '${allocation['reference']}';
    final collection = event.kind == 'Credit notes' ? 'sales' : 'purchases';
    final original = (draft[collection] as List).cast<Map>().singleWhere(
      (invoice) =>
          invoice['legacySource'] == 'Tally' &&
          invoice['replayedFromHistory'] == true &&
          '${invoice['contactId'] ?? ''}' == '${note['contactId'] ?? ''}' &&
          '${invoice['sourceVoucherNumber'] ?? ''}'.trim().toLowerCase() ==
              reference.trim().toLowerCase(),
    );
    final noteLines = (note['items'] as List).whereType<Map>().toList();
    final quantities = <String, double>{
      for (final line in noteLines)
        '${line['productId']}': _amount(line['quantity']),
    };
    final baseDate = DateTime.parse('${note['date']}'.split('T').first);
    final createdAt = baseDate.add(Duration(microseconds: index + 1));
    try {
      final result = createReturn(
        source: draft,
        kind: event.kind == 'Credit notes' ? 'sale' : 'purchase',
        originalId: '${original['id']}',
        returnedQuantities: quantities,
        createdAt: createdAt,
        actor: actor,
      );
      final returns = result.data['returns'] as List;
      final liveReturn = returns.cast<Map>().singleWhere(
        (record) => record['number'] == result.number,
      );
      _verifyNoteTotals(note, liveReturn, event.kind);
      liveReturn['legacySource'] = 'Tally';
      liveReturn['sourceVoucherNumber'] = note['sourceVoucherNumber'];
      liveReturn['sourceVoucherType'] = note['sourceVoucherType'];
      liveReturn['sourceImportBatchId'] = note['sourceImportBatchId'];
      liveReturn['sourceXml'] = note['sourceXml'] ?? '';
      liveReturn['sourceTransport'] = note['sourceTransport'] ?? 'XML';
      liveReturn['replayedFromHistory'] = true;
      liveReturn['note'] =
          'Tally ${note['sourceVoucherType']} ${note['sourceVoucherNumber']} · Original ${original['sourceVoucherNumber']}';
      for (final journal in result.data['journals'] as List? ?? const []) {
        if (journal is Map && journal['sourceId'] == liveReturn['id']) {
          journal['legacySource'] = 'Tally';
          journal['sourceVoucherNumber'] = note['sourceVoucherNumber'];
          journal['sourceVoucherType'] = note['sourceVoucherType'];
          journal['sourceImportBatchId'] = note['sourceImportBatchId'];
        }
      }
      for (final movement
          in result.data['stockMovements'] as List? ?? const []) {
        if (movement is Map &&
            movement['reference'] == original['number'] &&
            movement['type'] ==
                (event.kind == 'Credit notes'
                    ? 'Sales return'
                    : 'Purchase return') &&
            movement['date'] == createdAt.toIso8601String()) {
          movement['legacySource'] = 'Tally';
          movement['sourceVoucherNumber'] = note['sourceVoucherNumber'];
          movement['sourceVoucherType'] = note['sourceVoucherType'];
          movement['sourceImportBatchId'] = note['sourceImportBatchId'];
        }
      }
      for (final audit in result.data['audit'] as List? ?? const []) {
        if (audit is Map &&
            audit['action'] ==
                (event.kind == 'Credit notes'
                    ? 'Sales return recorded'
                    : 'Purchase return recorded') &&
            '${audit['detail'] ?? ''}'.startsWith('${result.number} ·')) {
          audit['at'] = replayedAt;
          audit['detail'] =
              '${result.number} · Tally ${note['sourceVoucherType']} ${note['sourceVoucherNumber']} · Original ${original['sourceVoucherNumber']} · ₹${_amount(note['amount']).toStringAsFixed(2)}';
        }
      }
      (result.data['legacyVoucherHistory'] as List).removeWhere(
        (raw) => raw is Map && raw['id'] == note['id'],
      );
      draft = result.data;
    } catch (error) {
      block(
        'Replay stopped without saving any changes: ${error.toString().replaceFirst('FormatException: ', '')}',
      );
      break;
    }
  }

  if (blockers.isNotEmpty) {
    return TallyReturnReplayPlan(
      blockers: blockers,
      period: period,
      creditNoteCount: creditNotes.length,
      debitNoteCount: debitNotes.length,
      creditAmount: _money(creditAmount),
      debitAmount: _money(debitAmount),
    );
  }

  for (final kind in _returnKinds) {
    final batch = returnBatches[kind]!;
    final index = (draft['tallyVoucherImportBatches'] as List).indexWhere(
      (raw) => raw is Map && '${raw['id']}' == '${batch['id']}',
    );
    if (index >= 0) {
      final updated = Map<String, dynamic>.from(
        (draft['tallyVoucherImportBatches'] as List)[index] as Map,
      );
      updated['replayedAt'] = replayedAt;
      updated['replayedBy'] = actor;
      updated['replayedCount'] = _integer(updated['importedCount']);
      updated['replayKind'] = 'Return';
      (draft['tallyVoucherImportBatches'] as List)[index] = updated;
    }
  }
  final replayId = 'TALLY-RETURNS-${DateTime.now().microsecondsSinceEpoch}';
  (draft.putIfAbsent('tallyReturnReplays', () => <dynamic>[]) as List).insert(
    0,
    {
      'id': replayId,
      'periodFrom': period.from,
      'periodThrough': period.through,
      'invoiceReplayId': invoiceReplay['id'],
      'settlementReplayId': settlementReplay['id'],
      'creditNoteBatchId': returnBatches['Credit notes']!['id'],
      'debitNoteBatchId': returnBatches['Debit notes']!['id'],
      'creditNoteCount': creditNotes.length,
      'debitNoteCount': debitNotes.length,
      'creditAmount': _money(creditAmount),
      'debitAmount': _money(debitAmount),
      'replayedAt': replayedAt,
      'replayedBy': actor,
    },
  );
  final invoiceReplayIndex = (draft['tallyInvoiceReplays'] as List).indexWhere(
    (raw) => raw is Map && '${raw['id']}' == '${invoiceReplay['id']}',
  );
  if (invoiceReplayIndex >= 0) {
    final updated = Map<String, dynamic>.from(
      (draft['tallyInvoiceReplays'] as List)[invoiceReplayIndex] as Map,
    );
    updated['returnReplayId'] = replayId;
    updated['returnsReplayedAt'] = replayedAt;
    updated['returnsReplayedBy'] = actor;
    (draft['tallyInvoiceReplays'] as List)[invoiceReplayIndex] = updated;
  }
  return TallyReturnReplayPlan(
    blockers: const [],
    period: period,
    creditNoteCount: creditNotes.length,
    debitNoteCount: debitNotes.length,
    creditAmount: _money(creditAmount),
    debitAmount: _money(debitAmount),
    data: draft,
  );
}

List<Map> _noteRows(Map<String, dynamic> source, String kind, String batchId) =>
    (source['legacyVoucherHistory'] as List? ?? const [])
        .whereType<Map>()
        .where(
          (row) =>
              row['legacySource'] == 'Tally' &&
              row['legacyImported'] == true &&
              row['historyKind'] == kind &&
              '${row['sourceImportBatchId'] ?? ''}' == batchId,
        )
        .toList();

bool _controlPeriodMatches(Map batch, String from, String through) {
  final control = batch['sourceControl'];
  return control is Map &&
      control['periodFrom'] == from &&
      control['periodThrough'] == through;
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

void _verifyNoteTotals(Map note, Map liveReturn, String kind) {
  final fields = ['tax', 'cgst', 'sgst', 'igst', 'amount'];
  for (final field in fields) {
    if ((_amount(note[field]) - _amount(liveReturn[field])).abs() > 0.02) {
      throw FormatException(
        '$kind voucher ${note['sourceVoucherNumber']} has a $field total that does not match the app return calculation.',
      );
    }
  }
  final noteSubtotal = _amount(note['subtotal']);
  final liveSubtotal =
      _amount(liveReturn['amount']) - _amount(liveReturn['tax']);
  if ((noteSubtotal - liveSubtotal).abs() > 0.02 ||
      (_amount(note['otherCharges'])).abs() > 0.02) {
    throw FormatException(
      '$kind voucher ${note['sourceVoucherNumber']} has a subtotal or extra charge that cannot be represented by the app return.',
    );
  }
  final noteLines = (note['items'] as List? ?? const [])
      .whereType<Map>()
      .toList();
  final liveLines = (liveReturn['items'] as List? ?? const [])
      .whereType<Map>()
      .toList();
  if (noteLines.length != liveLines.length) {
    throw FormatException(
      '$kind voucher ${note['sourceVoucherNumber']} has a different returned line count.',
    );
  }
  final liveByProduct = {
    for (final line in liveLines) '${line['productId']}': line,
  };
  for (final noteLine in noteLines) {
    final liveLine = liveByProduct['${noteLine['productId']}'];
    if (liveLine == null ||
        (_amount(noteLine['quantity']) - _amount(liveLine['quantity'])).abs() >
            0.000001 ||
        (_amount(noteLine['taxable']) - _amount(liveLine['taxable'])).abs() >
            0.02 ||
        (_amount(noteLine['tax']) - _amount(liveLine['tax'])).abs() > 0.02 ||
        (_amount(noteLine['amount']) - _amount(liveLine['amount'])).abs() >
            0.02) {
      throw FormatException(
        '$kind voucher ${note['sourceVoucherNumber']} has a line that does not match the original invoice and current return calculation.',
      );
    }
  }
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

int _integer(dynamic value) =>
    value is num ? value.toInt() : int.tryParse('$value') ?? 0;

double _amount(dynamic value) {
  final parsed = value is num ? value.toDouble() : double.tryParse('$value');
  return parsed != null && parsed.isFinite ? parsed : 0;
}

double? _positiveAmount(dynamic value) {
  final parsed = value is num ? value.toDouble() : double.tryParse('$value');
  if (parsed == null || !parsed.isFinite || parsed <= 0) return null;
  final rounded = _money(parsed);
  return rounded > 0 ? rounded : null;
}

double _money(double value) => (value * 100).roundToDouble() / 100;
