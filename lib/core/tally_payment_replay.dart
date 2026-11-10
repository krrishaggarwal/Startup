import 'dart:convert';

import 'tally_invoice_replay.dart';
import 'tally_voucher_import.dart';
import 'transactions.dart';

const _settlementKinds = ['Receipts', 'Payments'];
const _invoiceKinds = ['Sales', 'Purchases'];
const _returnKinds = ['Credit notes', 'Debit notes'];
const _nonSettlementKinds = ['Journals', 'Other vouchers'];
const _againstReferenceTypes = {'agst ref', 'against ref', 'against reference'};

class TallySettlementReplayPlan {
  const TallySettlementReplayPlan({
    required this.blockers,
    required this.period,
    required this.receiptCount,
    required this.paymentCount,
    required this.receivedAmount,
    required this.paidAmount,
    this.data,
  });

  final List<String> blockers;
  final TallyInvoiceReplayPeriod period;
  final int receiptCount;
  final int paymentCount;
  final double receivedAmount;
  final double paidAmount;
  final Map<String, dynamic>? data;

  bool get canReplay => blockers.isEmpty && data != null;
}

/// Lists periods whose Tally invoices have already been replayed and which
/// also have receipt and payment Day Book control batches available.
List<TallyInvoiceReplayPeriod> tallySettlementReplayPeriods(
  Map<String, dynamic> data,
) {
  final batches = (data['tallyVoucherImportBatches'] as List? ?? const [])
      .whereType<Map>()
      .toList();
  final replays = (data['tallyInvoiceReplays'] as List? ?? const [])
      .whereType<Map>()
      .toList();
  final periods = <String, TallyInvoiceReplayPeriod>{};
  for (final replay in replays) {
    final from = '${replay['periodFrom'] ?? ''}';
    final through = '${replay['periodThrough'] ?? ''}';
    if (!_validDay(from) ||
        !_validDay(through) ||
        from.compareTo(through) > 0) {
      continue;
    }
    final hasReceiptControl = batches.any(
      (batch) =>
          batch['kind'] == 'Receipts' &&
          _controlPeriodMatches(batch, from, through),
    );
    final hasPaymentControl = batches.any(
      (batch) =>
          batch['kind'] == 'Payments' &&
          _controlPeriodMatches(batch, from, through),
    );
    if (hasReceiptControl && hasPaymentControl) {
      final period = TallyInvoiceReplayPeriod(from, through);
      periods[period.key] = period;
    }
  }
  final keys = periods.keys.toList()..sort();
  return keys.map((key) => periods[key]!).toList();
}

/// Simulates matched Tally receipts and payments against already replayed
/// Tally invoices. Explicit against-reference amounts must resolve to one
/// invoice for the same contact. Tally on-account amounts remain advances.
TallySettlementReplayPlan prepareTallySettlementReplay({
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
    block('The Tally settlement period is invalid.');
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
          ? 'Post and reconcile Tally sales and purchases for ${period.label} first.'
          : 'More than one invoice replay exists for ${period.label}; resolve the ambiguity before settlement replay.',
    );
  }
  final invoiceReplay = invoiceReplays.length == 1
      ? invoiceReplays.single
      : const <String, dynamic>{};
  if (invoiceReplay['settlementReplayId'] != null) {
    block('Tally settlements for ${period.label} were already replayed.');
  }
  if (invoiceReplay['physicalStockReplayId'] != null ||
      invoiceReplay['stockJournalReplayId'] != null ||
      invoiceReplay['stockReplayId'] != null) {
    block('Tally stock counts for ${period.label} were already replayed.');
  }
  final priorSettlementReplays =
      (source['tallySettlementReplays'] as List? ?? const [])
          .whereType<Map>()
          .where(
            (replay) =>
                replay['periodFrom'] == period.from &&
                replay['periodThrough'] == period.through,
          );
  if (priorSettlementReplays.isNotEmpty) {
    block('Tally settlements for ${period.label} were already replayed.');
  }

  final selectedBatches = <String, Map>{};
  for (final kind in _invoiceKinds) {
    final id =
        '${invoiceReplay[kind == 'Sales' ? 'salesBatchId' : 'purchasesBatchId'] ?? ''}';
    final matches = batches
        .where((batch) => batch['kind'] == kind && '${batch['id'] ?? ''}' == id)
        .toList();
    if (id.isEmpty || matches.length != 1) {
      block('The replayed $kind control batch for ${period.label} is missing.');
      continue;
    }
    final batch = matches.single;
    selectedBatches[kind] = batch;
    if (!_controlMatches(batch, period) ||
        batch['replayedAt'] == null ||
        _integer(batch['replayedCount']) != _integer(batch['importedCount'])) {
      block('The $kind invoice batch is not fully reconciled and replayed.');
    }
  }

  for (final kind in _settlementKinds) {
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
              _controlMatches(batch, period) &&
              _integer(batch['skippedCount']) == 0 &&
              batch['replayedAt'] == null,
        )
        .toList();
    if (eligible.length != 1) {
      block(
        eligible.isEmpty
            ? 'Import and reconcile one unreplayed $kind batch for ${period.label}.'
            : 'More than one eligible $kind batch exists for ${period.label}; resolve the ambiguity before replay.',
      );
      continue;
    }
    final batch = eligible.single;
    selectedBatches[kind] = batch;
    if ('${batch['id'] ?? ''}'.trim().isEmpty) {
      block('$kind import batch has no ID and cannot be replayed safely.');
    }
    if (_integer(batch['skippedCount']) != 0) {
      block('$kind contains skipped or duplicate vouchers. Reimport it first.');
    }
  }

  for (final kind in _nonSettlementKinds) {
    final matches = batches
        .where(
          (batch) =>
              batch['kind'] == kind &&
              _controlPeriodMatches(batch, period.from, period.through),
        )
        .toList();
    if (matches.length != 1) {
      block(
        matches.isEmpty
            ? 'Import and reconcile one $kind control batch for ${period.label}.'
            : 'More than one $kind control batch exists for ${period.label}; resolve the ambiguity before replay.',
      );
      continue;
    }
    final batch = matches.single;
    final control = batch['sourceControl'];
    if (!_controlMatches(batch, period) ||
        _integer(batch['skippedCount']) != 0) {
      block('$kind Day Book controls are not a complete matched import.');
    }
    if (control is Map &&
        (_integer(batch['importedCount']) != 0 ||
            _integer(control['sourceVoucherCount']) != 0 ||
            _amount(control['sourceAmount']) != 0 ||
            _integer(batch['skippedCount']) != 0)) {
      block('$kind contains transactions that settlement replay cannot post.');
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
    if (matches.length != 1) {
      block(
        matches.isEmpty
            ? 'Import and reconcile one $kind control batch for ${period.label}.'
            : 'More than one $kind control batch exists for ${period.label}; resolve the ambiguity before replay.',
      );
      continue;
    }
    final batch = matches.single;
    final control = batch['sourceControl'] as Map? ?? const {};
    returnBatches[kind] = batch;
    if (!_controlMatches(batch, period) ||
        _integer(batch['skippedCount']) != 0 ||
        batch['replayedAt'] != null) {
      block('$kind Day Book controls are not a complete unreplayed import.');
    }
    final rows = (source['legacyVoucherHistory'] as List? ?? const [])
        .whereType<Map>()
        .where(
          (row) =>
              row['legacySource'] == 'Tally' &&
              row['legacyImported'] == true &&
              row['historyKind'] == kind &&
              '${row['sourceImportBatchId'] ?? ''}' == '${batch['id'] ?? ''}',
        )
        .toList();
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

  final ids = selectedBatches.values
      .map((batch) => '${batch['id'] ?? ''}')
      .followedBy(returnBatches.values.map((batch) => '${batch['id'] ?? ''}'))
      .toList();
  if (ids.toSet().length != ids.length) {
    block('Tally import batches have duplicate IDs; replay is blocked.');
  }

  final paymentRows = <String, List<Map>>{};
  for (final kind in _settlementKinds) {
    final batch = selectedBatches[kind];
    if (batch == null) continue;
    final batchId = '${batch['id'] ?? ''}';
    final expectedType = kind == 'Receipts' ? 'Received' : 'Paid';
    final rows = (source['payments'] as List? ?? const [])
        .whereType<Map>()
        .where(
          (payment) =>
              payment['legacyImported'] == true &&
              payment['legacySource'] == 'Tally' &&
              '${payment['sourceImportBatchId'] ?? ''}' == batchId &&
              payment['type'] == expectedType,
        )
        .toList();
    paymentRows[kind] = rows;
    final control = batch['sourceControl'] as Map? ?? const {};
    if (rows.length != _integer(batch['importedCount']) ||
        rows.length != _integer(control['sourceVoucherCount']) ||
        rows.length != _integer(control['importedVoucherCount'])) {
      block('$kind archived voucher count does not match its control batch.');
    }
    final archivedAmount = rows.fold<double>(
      0,
      (sum, row) => sum + _amount(row['amount']),
    );
    final sourceAmount = _amount(control['sourceAmount']);
    final importedAmount = _amount(control['importedAmount']);
    if ((archivedAmount - sourceAmount).abs() > 0.01 ||
        (archivedAmount - importedAmount).abs() > 0.01) {
      block('$kind archived amount does not match its Day Book control total.');
    }
  }

  final expectedPaymentBatchIds = {
    for (final kind in _settlementKinds)
      if (selectedBatches[kind] != null)
        '${selectedBatches[kind]!['id'] ?? ''}',
  };
  for (final raw in source['payments'] as List? ?? const []) {
    if (raw is! Map || !_within(raw['date'], period)) continue;
    final expectedArchive =
        raw['legacyImported'] == true &&
        raw['legacySource'] == 'Tally' &&
        expectedPaymentBatchIds.contains('${raw['sourceImportBatchId'] ?? ''}');
    if (!expectedArchive) {
      block(
        'Existing payment activity falls inside ${period.label}; resolve it before replay to prevent duplicate postings.',
      );
    }
  }

  final replayedInvoiceIds = <String>{};
  final replayedInvoices = <Map>[];
  for (final kind in _invoiceKinds) {
    final batch = selectedBatches[kind];
    if (batch == null) continue;
    final collection = kind == 'Sales' ? 'sales' : 'purchases';
    final batchId = '${batch['id'] ?? ''}';
    final matching = (source[collection] as List? ?? const [])
        .whereType<Map>()
        .where(
          (invoice) =>
              invoice['legacySource'] == 'Tally' &&
              invoice['replayedFromHistory'] == true &&
              '${invoice['sourceImportBatchId'] ?? ''}' == batchId,
        )
        .toList();
    if (matching.length != _integer(batch['replayedCount']) ||
        matching.any((invoice) => !_within(invoice['date'], period))) {
      block('$kind live invoices no longer match the replayed batch.');
    }
    replayedInvoices.addAll(matching);
    replayedInvoiceIds.addAll(matching.map((invoice) => '${invoice['id']}'));
  }
  for (final collection in ['sales', 'purchases']) {
    for (final invoice in source[collection] as List? ?? const []) {
      if (invoice is! Map || !_within(invoice['date'], period)) continue;
      if (!replayedInvoiceIds.contains('${invoice['id'] ?? ''}')) {
        block(
          'Existing $collection activity falls inside ${period.label}; resolve it before replay to prevent duplicate postings.',
        );
      }
    }
  }
  for (final raw in source['returns'] as List? ?? const []) {
    if (raw is Map && _within(raw['date'], period)) {
      block(
        'Return activity falls inside ${period.label}; replay cannot safely settle invoices after returns.',
      );
    }
  }
  for (final raw in source['journals'] as List? ?? const []) {
    if (raw is! Map || !_within(raw['date'], period)) continue;
    final isReplayedInvoiceJournal =
        {'sale', 'purchase'}.contains('${raw['sourceType']}') &&
        replayedInvoiceIds.contains('${raw['sourceId'] ?? ''}');
    final isTallyVoucherJournal =
        raw['legacyImported'] == true ||
        raw['importedPosted'] == true ||
        '${raw['sourceVoucherNumber'] ?? ''}'.isNotEmpty ||
        '${raw['reference'] ?? ''}'.toLowerCase().startsWith('tally ');
    if (!isReplayedInvoiceJournal && isTallyVoucherJournal) {
      block(
        'Tally journal activity exists inside ${period.label}; resolve it before settlement replay.',
      );
    }
  }
  final expectedReturnBatchIds = {
    for (final batch in returnBatches.values) '${batch['id'] ?? ''}',
  };
  for (final raw in source['legacyVoucherHistory'] as List? ?? const []) {
    if (raw is! Map || !_within(raw['date'], period)) continue;
    final expectedArchive =
        raw['legacyImported'] == true &&
        raw['legacySource'] == 'Tally' &&
        ((_returnKinds.contains('${raw['historyKind']}') &&
                expectedReturnBatchIds.contains(
                  '${raw['sourceImportBatchId'] ?? ''}',
                )) ||
            isTallyPhysicalStockVoucher(raw) ||
            isTallyStockJournalVoucher(raw));
    if (!expectedArchive) {
      block(
        'Existing Tally voucher history falls inside ${period.label}; resolve it before settlement replay.',
      );
    }
  }
  if (replayedInvoiceIds.isEmpty) {
    block('No replayed Tally invoices were found for ${period.label}.');
  }
  final receiptRows = paymentRows['Receipts'] ?? const <Map>[];
  final paymentRowsForPeriod = paymentRows['Payments'] ?? const <Map>[];
  final receiptTotal = receiptRows.fold<double>(
    0,
    (sum, payment) => sum + _amount(payment['amount']),
  );
  final paidTotal = paymentRowsForPeriod.fold<double>(
    0,
    (sum, payment) => sum + _amount(payment['amount']),
  );
  final contacts = (source['contacts'] as List? ?? const [])
      .whereType<Map>()
      .toList();
  for (final kind in _settlementKinds) {
    final expectedContactType = kind == 'Receipts' ? 'Customer' : 'Supplier';
    for (final payment in paymentRows[kind] ?? const <Map>[]) {
      final voucher = '${payment['sourceVoucherNumber'] ?? ''}'.trim();
      final date = '${payment['date'] ?? ''}'.split('T').first;
      final contactMatches = contacts.where(
        (contact) =>
            '${contact['id'] ?? ''}' == '${payment['contactId'] ?? ''}' &&
            contact['type'] == expectedContactType,
      );
      if (voucher.isEmpty ||
          !_validDay(date) ||
          date.compareTo(period.from) < 0 ||
          date.compareTo(period.through) > 0) {
        block('$kind voucher $voucher has an invalid or out-of-period date.');
      }
      if (payment['contactId'] == null || contactMatches.length != 1) {
        block(
          '$kind voucher $voucher has no unique mapped $expectedContactType.',
        );
      }
      final amount = _positiveAmount(payment['amount']);
      if (amount == null) {
        block('$kind voucher $voucher has an invalid amount.');
      }
      if (!{'Cash', 'Bank', 'UPI'}.contains(payment['paymentMode'])) {
        block('$kind voucher $voucher has an unsupported payment mode.');
      }
    }
  }

  if (blockers.isNotEmpty) {
    return TallySettlementReplayPlan(
      blockers: blockers,
      period: period,
      receiptCount: receiptRows.length,
      paymentCount: paymentRowsForPeriod.length,
      receivedAmount: _money(receiptTotal),
      paidAmount: _money(paidTotal),
    );
  }

  final draft = (jsonDecode(jsonEncode(source)) as Map).cast<String, dynamic>();
  final draftContacts = (draft['contacts'] as List).whereType<Map>().toList();
  final draftInvoices = <String, List<Map>>{
    'Received': (draft['sales'] as List).whereType<Map>().toList(),
    'Paid': (draft['purchases'] as List).whereType<Map>().toList(),
  };
  final replayedAt = DateTime.now().toIso8601String();
  final events =
      <({String kind, Map archived})>[
        for (final payment in receiptRows)
          (kind: 'Receipts', archived: payment),
        for (final payment in paymentRowsForPeriod)
          (kind: 'Payments', archived: payment),
      ]..sort((left, right) {
        final dateOrder = '${left.archived['date']}'.compareTo(
          '${right.archived['date']}',
        );
        if (dateOrder != 0) return dateOrder;
        final numberOrder = '${left.archived['sourceVoucherNumber']}'.compareTo(
          '${right.archived['sourceVoucherNumber']}',
        );
        if (numberOrder != 0) return numberOrder;
        return left.kind.compareTo(right.kind);
      });

  try {
    final allPayments = (draft['payments'] as List).whereType<Map>().toList();
    final allJournals = (draft['journals'] as List).whereType<Map>().toList();
    final audit = draft.putIfAbsent('audit', () => <dynamic>[]) as List;
    for (var index = 0; index < events.length; index++) {
      final event = events[index];
      final archived = event.archived;
      final direction = event.kind == 'Receipts' ? 'Received' : 'Paid';
      final voucherNumber = '${archived['sourceVoucherNumber']}';
      final batchId = '${archived['sourceImportBatchId']}';
      final contact = draftContacts.singleWhere(
        (item) => '${item['id']}' == '${archived['contactId']}',
      );
      final paymentAmount = _positiveAmount(archived['amount'])!;
      final paymentDate = DateTime.parse(
        '${archived['date']}'.split('T').first,
      );
      final invoices = draftInvoices[direction]!;
      final rawAllocations =
          (archived['sourceAllocations'] as List? ?? const [])
              .whereType<Map>()
              .toList();
      final postedSourceAllocations = <Map<String, dynamic>>[];
      final paymentAllocations = <Map<String, dynamic>>[];
      var allocated = 0.0;
      var sourceAllocationTotal = 0.0;
      for (final raw in rawAllocations) {
        final reference = '${raw['reference'] ?? ''}'.trim();
        final billType = '${raw['billType'] ?? ''}'.trim();
        final amount = _positiveAmount(raw['amount']);
        if (reference.isEmpty || billType.isEmpty || amount == null) {
          throw FormatException(
            '$direction Tally voucher $voucherNumber has an invalid bill allocation.',
          );
        }
        sourceAllocationTotal = _money(sourceAllocationTotal + amount);
        if (sourceAllocationTotal > paymentAmount + 0.009) {
          throw FormatException(
            '$direction Tally voucher $voucherNumber has bill allocations greater than its payment amount.',
          );
        }
        final item = Map<String, dynamic>.from(raw);
        if (!_againstReferenceTypes.contains(billType.toLowerCase())) {
          item['status'] = 'Posted as an on-account advance';
          postedSourceAllocations.add(item);
          continue;
        }
        final candidates = invoices.where((invoice) {
          return invoice['legacySource'] == 'Tally' &&
              invoice['replayedFromHistory'] == true &&
              '${invoice['contactId'] ?? ''}' == '${contact['id']}' &&
              '${invoice['sourceVoucherNumber'] ?? ''}'.trim().toLowerCase() ==
                  reference.toLowerCase();
        }).toList();
        if (candidates.length != 1) {
          throw FormatException(
            '$direction Tally voucher $voucherNumber reference "$reference" ${candidates.isEmpty ? 'does not match a replayed invoice for ${contact['name']}' : 'matches more than one replayed invoice'}.',
          );
        }
        final invoice = candidates.single;
        final invoiceDate = DateTime.tryParse('${invoice['date'] ?? ''}');
        if (invoiceDate == null ||
            DateTime(
              invoiceDate.year,
              invoiceDate.month,
              invoiceDate.day,
            ).isAfter(
              DateTime(paymentDate.year, paymentDate.month, paymentDate.day),
            )) {
          throw FormatException(
            '$direction Tally voucher $voucherNumber settles invoice "$reference" before its invoice date.',
          );
        }
        final grossOutstanding = _money(
          _amount(invoice['amount']) -
              _amount(invoice['returnedAmount']) -
              _amount(invoice['paid']),
        );
        if (amount > grossOutstanding + 0.009) {
          throw FormatException(
            '$direction Tally voucher $voucherNumber allocates more to "$reference" than its remaining invoice balance.',
          );
        }
        invoice['paid'] = _money(_amount(invoice['paid']) + amount);
        final netAmount = _money(
          _amount(invoice['amount']) - _amount(invoice['returnedAmount']),
        );
        invoice['status'] = netAmount <= 0
            ? 'Returned'
            : _amount(invoice['paid']) >= netAmount
            ? 'Paid'
            : 'Partial';
        final allocation = <String, dynamic>{
          'documentId': invoice['id'],
          'number': invoice['number'],
          'amount': amount,
          'sourceVoucherNumber': reference,
        };
        paymentAllocations.add(allocation);
        allocated = _money(allocated + amount);
        item['documentId'] = invoice['id'];
        item['documentNumber'] = invoice['number'];
        item['status'] = 'Posted against Tally invoice';
        postedSourceAllocations.add(item);
      }
      final unallocated = _money(paymentAmount - allocated);
      final contactBalance = _amount(contact['balance']);
      contact['balance'] = _money(
        contactBalance + (direction == 'Received' ? -allocated : allocated),
      );
      final paymentId =
          'TALLY-SETTLEMENT-$batchId-${_safeId(voucherNumber)}-${index + 1}';
      if (allPayments.any((payment) => '${payment['id'] ?? ''}' == paymentId)) {
        throw FormatException(
          'Tally voucher $voucherNumber has already been posted.',
        );
      }
      final payment = <String, dynamic>{
        'id': paymentId,
        'contactId': contact['id'],
        'contact': contact['name'],
        'type': direction,
        'amount': paymentAmount,
        'date': archived['date'],
        'note':
            'Tally replay · ${archived['sourceVoucherType']} $voucherNumber · ${archived['narration'] ?? ''}',
        'paymentMode': archived['paymentMode'],
        'reference': archived['reference'] ?? '',
        'sourceXml': archived['sourceXml'] ?? '',
        'allocations': paymentAllocations,
        'unallocated': unallocated,
        'sourceAllocations': postedSourceAllocations,
        'sourceAllocated': allocated,
        'sourceUnallocated': unallocated,
        'sourceAllocationStatus': rawAllocations.isEmpty
            ? 'No bill references; posted as an advance'
            : unallocated == 0
            ? 'All source allocations posted'
            : 'Partly applied; remainder posted as an advance',
        'createdBy': actor,
        'legacySource': 'Tally',
        'sourceVoucherNumber': voucherNumber,
        'sourceVoucherType': archived['sourceVoucherType'],
        'sourceImportBatchId': batchId,
        'sourceTransport': archived['sourceTransport'] ?? 'XML',
        'replayedFromHistory': true,
      };
      (draft['payments'] as List).removeWhere(
        (raw) => raw is Map && raw['id'] == archived['id'],
      );
      (draft['payments'] as List).insert(0, payment);
      allPayments.add(payment);
      final journalId = '$paymentId-JOURNAL';
      if (allJournals.any((journal) => '${journal['id'] ?? ''}' == journalId)) {
        throw FormatException(
          'Tally voucher $voucherNumber already has a payment journal.',
        );
      }
      final journal = <String, dynamic>{
        'id': journalId,
        'reference': 'Tally ${archived['sourceVoucherType']} · $voucherNumber',
        'date': archived['date'],
        'user': actor,
        'sourceType': 'payment',
        'sourceId': paymentId,
        'sourceVoucherNumber': voucherNumber,
        'sourceVoucherType': archived['sourceVoucherType'],
        'sourceImportBatchId': batchId,
        'legacySource': 'Tally',
        'entries': paymentJournalEntries(
          direction: direction,
          amount: paymentAmount,
          allocated: allocated,
          paymentMode: '${archived['paymentMode']}',
        ),
      };
      (draft['journals'] as List).insert(0, journal);
      allJournals.add(journal);
      audit.insert(0, {
        'action': direction == 'Received'
            ? 'Receipt recorded'
            : 'Payment recorded',
        'detail':
            'Tally ${archived['sourceVoucherType']} $voucherNumber · ${contact['name']} · ₹${paymentAmount.toStringAsFixed(2)}',
        'changes': [
          'payment posted',
          if (allocated > 0) 'invoice balances updated',
          if (unallocated > 0) 'advance recorded',
          'accounting journal created',
        ],
        'user': actor,
        'at': replayedAt,
      });
    }
  } catch (error) {
    block(
      'Replay stopped without saving any changes: ${error.toString().replaceFirst('FormatException: ', '')}',
    );
  }

  if (blockers.isNotEmpty) {
    return TallySettlementReplayPlan(
      blockers: blockers,
      period: period,
      receiptCount: receiptRows.length,
      paymentCount: paymentRowsForPeriod.length,
      receivedAmount: _money(receiptTotal),
      paidAmount: _money(paidTotal),
    );
  }

  final receiptBatch = selectedBatches['Receipts']!;
  final paymentBatch = selectedBatches['Payments']!;
  for (final kind in _settlementKinds) {
    final batch = selectedBatches[kind]!;
    final batchId = '${batch['id']}';
    final index = (draft['tallyVoucherImportBatches'] as List).indexWhere(
      (raw) => raw is Map && '${raw['id']}' == batchId,
    );
    if (index >= 0) {
      final updated = Map<String, dynamic>.from(
        (draft['tallyVoucherImportBatches'] as List)[index] as Map,
      );
      updated['replayedAt'] = replayedAt;
      updated['replayedBy'] = actor;
      updated['replayedCount'] = _integer(updated['importedCount']);
      updated['replayKind'] = 'Settlement';
      (draft['tallyVoucherImportBatches'] as List)[index] = updated;
    }
  }
  final replayId = 'TALLY-SETTLEMENT-${DateTime.now().microsecondsSinceEpoch}';
  (draft.putIfAbsent('tallySettlementReplays', () => <dynamic>[]) as List)
      .insert(0, {
        'id': replayId,
        'periodFrom': period.from,
        'periodThrough': period.through,
        'invoiceReplayId': invoiceReplay['id'],
        'receiptBatchId': receiptBatch['id'],
        'paymentBatchId': paymentBatch['id'],
        'receiptCount': receiptRows.length,
        'paymentCount': paymentRowsForPeriod.length,
        'receivedAmount': _money(receiptTotal),
        'paidAmount': _money(paidTotal),
        'replayedAt': replayedAt,
        'replayedBy': actor,
      });
  final replayIndex = (draft['tallyInvoiceReplays'] as List).indexWhere(
    (raw) => raw is Map && '${raw['id']}' == '${invoiceReplay['id']}',
  );
  if (replayIndex >= 0) {
    final updated = Map<String, dynamic>.from(
      (draft['tallyInvoiceReplays'] as List)[replayIndex] as Map,
    );
    updated['settlementReplayId'] = replayId;
    updated['settlementsReplayedAt'] = replayedAt;
    updated['settlementsReplayedBy'] = actor;
    (draft['tallyInvoiceReplays'] as List)[replayIndex] = updated;
  }
  return TallySettlementReplayPlan(
    blockers: const [],
    period: period,
    receiptCount: receiptRows.length,
    paymentCount: paymentRowsForPeriod.length,
    receivedAmount: _money(receiptTotal),
    paidAmount: _money(paidTotal),
    data: draft,
  );
}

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

String _safeId(String value) =>
    value.replaceAll(RegExp(r'[^A-Za-z0-9_-]'), '_');
