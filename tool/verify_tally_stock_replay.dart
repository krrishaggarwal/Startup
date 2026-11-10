import 'dart:convert';

import 'package:startup_app/core/financial_reports.dart';
import 'package:startup_app/core/tally_invoice_replay.dart';
import 'package:startup_app/core/tally_stock_replay.dart';
import 'package:startup_app/core/tally_voucher_import.dart';

const _from = '2026-07-01';
const _through = '2026-07-31';

const _physicalXml = '''
<ENVELOPE><BODY><DATA><TALLYMESSAGE>
  <VOUCHER>
    <DATE>20260715</DATE><VOUCHERTYPENAME>Physical Stock</VOUCHERTYPENAME>
    <VOUCHERNUMBER>PS-100</VOUCHERNUMBER>
    <ALLINVENTORYENTRIES.LIST>
      <STOCKITEMNAME>Widget</STOCKITEMNAME><ACTUALQTY>12 pcs</ACTUALQTY>
      <RATE>5/pcs</RATE><AMOUNT>60</AMOUNT>
    </ALLINVENTORYENTRIES.LIST>
  </VOUCHER>
</TALLYMESSAGE></DATA></BODY></ENVELOPE>
''';

void main() {
  final parsed = parseTallyVouchersWithDiagnostics(
    _physicalXml,
    kind: 'Physical Stock',
  );
  if (parsed.vouchers.length != 1 ||
      parsed.matchingVoucherCount != 1 ||
      parsed.rejectedVoucherCount != 0 ||
      parsed.vouchers.single['sourceType'] != 'Physical Stock' ||
      parsed.vouchers.single['amount'] != 60.0 ||
      (parsed.vouchers.single['inventoryEntries'] as List)
              .single['actualQuantity'] !=
          '12 pcs') {
    throw StateError('Physical Stock XML was not parsed as a count voucher.');
  }
  if (parseTallyVouchers(_physicalXml, kind: 'Other vouchers').isNotEmpty) {
    throw StateError('Physical Stock was not separated from other vouchers.');
  }
  final imported = _fixture();
  final sourceBeforePreview = jsonEncode(imported);
  final period = const TallyInvoiceReplayPeriod(_from, _through);
  final plan = prepareTallyStockReplay(
    source: imported,
    period: period,
    actor: 'Owner',
  );
  if (!plan.canReplay ||
      plan.voucherCount != 1 ||
      plan.productCount != 1 ||
      plan.valueIncrease != 10 ||
      plan.valueDecrease != 0) {
    throw StateError(
      'A valid physical count did not pass preflight. ${plan.blockers}',
    );
  }
  if (jsonEncode(imported) != sourceBeforePreview) {
    throw StateError('Physical stock preview mutated the source workspace.');
  }
  final posted = plan.data!;
  if (posted['products'][0]['stock'] != 12.0 ||
      (posted['stockMovements'] as List).first['type'] !=
          'Physical Stock Count' ||
      (posted['journals'] as List).single['entries'][0]['account'] !=
          'Inventory' ||
      (posted['journals'] as List).single['entries'][0]['debit'] != 10.0 ||
      (posted['journals'] as List).single['entries'][1]['account'] !=
          'Inventory adjustment' ||
      (posted['journals'] as List).single['entries'][1]['credit'] != 10.0 ||
      accountBalancesAsOf(posted, asOf: DateTime(2026, 7, 31))['Inventory'] !=
          10.0 ||
      profitAndLoss(
            posted,
            from: DateTime(2026, 7, 1),
            through: DateTime(2026, 7, 31),
          )['totalExpenses'] !=
          -10.0 ||
      (posted['audit'] as List).isEmpty ||
      (posted['legacyVoucherHistory'] as List).single['stockReplayStatus'] !=
          'Physical count posted' ||
      posted['tallyVoucherImportBatches'][0]['replayedAt'] == null) {
    throw StateError(
      'Physical count stock, accounting, audit, or replay state failed.',
    );
  }
  final repeated = prepareTallyStockReplay(
    source: posted,
    period: period,
    actor: 'Owner',
  );
  if (repeated.canReplay ||
      !repeated.blockers.any(
        (issue) => issue.contains('unreplayed Physical Stock'),
      )) {
    throw StateError(
      'A completed Physical Stock batch could be replayed twice.',
    );
  }

  final lowerCount = prepareTallyStockReplay(
    source: _fixture(quantity: 8),
    period: period,
    actor: 'Owner',
  );
  if (!lowerCount.canReplay || lowerCount.valueDecrease != 10) {
    throw StateError('A stock loss did not pass valuation preflight.');
  }
  final lossPosted = lowerCount.data!;
  final lossEntries =
      (lossPosted['journals'] as List).single['entries'] as List;
  if (lossPosted['products'][0]['stock'] != 8.0 ||
      lossEntries[0]['account'] != 'Inventory' ||
      lossEntries[0]['credit'] != 10.0 ||
      lossEntries[1]['account'] != 'Inventory adjustment' ||
      lossEntries[1]['debit'] != 10.0 ||
      profitAndLoss(
            lossPosted,
            from: DateTime(2026, 7, 1),
            through: DateTime(2026, 7, 31),
          )['totalExpenses'] !=
          10.0) {
    throw StateError('A stock loss did not post balanced accounting entries.');
  }

  final laterMoveSource = _fixture();
  (laterMoveSource['stockMovements'] as List).add({
    'productId': 'widget-id',
    'date': '2026-07-20T00:00:00.000',
  });
  final laterMove = prepareTallyStockReplay(
    source: laterMoveSource,
    period: period,
    actor: 'Owner',
  );
  if (laterMove.canReplay ||
      !laterMove.blockers.any((issue) => issue.contains('same-day or later'))) {
    throw StateError('A physical count ignored later stock activity.');
  }

  final locatedSource = _fixture();
  (locatedSource['legacyVoucherHistory'] as List)
          .single['inventoryEntries'][0]['godownName'] =
      'Main Location';
  final located = prepareTallyStockReplay(
    source: locatedSource,
    period: period,
    actor: 'Owner',
  );
  if (located.canReplay ||
      !located.blockers.any((issue) => issue.contains('godown or batch'))) {
    throw StateError('A godown-specific count was applied to aggregate stock.');
  }

  final rateMismatchSource = _fixture();
  (rateMismatchSource['legacyVoucherHistory'] as List)
          .single['inventoryEntries'][0]['rate'] =
      '7/pcs';
  final rateMismatch = prepareTallyStockReplay(
    source: rateMismatchSource,
    period: period,
    actor: 'Owner',
  );
  if (rateMismatch.canReplay ||
      !rateMismatch.blockers.any(
        (issue) => issue.contains('differs from the saved average cost'),
      )) {
    throw StateError('A mismatched source valuation was accepted.');
  }

  final missingReturnSource = _fixture()..remove('tallyReturnReplays');
  final missingReturn = prepareTallyStockReplay(
    source: missingReturnSource,
    period: period,
    actor: 'Owner',
  );
  if (missingReturn.canReplay ||
      !missingReturn.blockers.any((issue) => issue.contains('return replay'))) {
    throw StateError('Stock replay skipped the required return replay.');
  }
  print(
    'Verified Tally Physical Stock parsing, control and prior-replay checks, safe quantity valuation, balanced inventory journals, audit provenance, repeat protection, and blockers for later moves, locations, mismatched rates, and incomplete replay sequence.',
  );
}

Map<String, dynamic> _fixture({double quantity = 12}) {
  final parsed = parseTallyVouchers(
    _physicalXml
        .replaceFirst('12 pcs', '${quantity.toStringAsFixed(0)} pcs')
        .replaceFirst(
          '60</AMOUNT>',
          '${(quantity * 5).toStringAsFixed(0)}</AMOUNT>',
        ),
    kind: 'Physical Stock',
  );
  final control = compareTallyVoucherSourceControl(
    vouchers: parsed,
    importedAmount: quantity * 5,
    periodFrom: _from,
    periodThrough: _through,
    sourceVoucherCount: 1,
    sourceAmount: quantity * 5,
  );
  var idIndex = 0;
  final base = <String, dynamic>{
    'products': [
      {
        'id': 'widget-id',
        'name': 'Widget',
        'unit': 'pcs',
        'stock': 10.0,
        'averageCost': 5.0,
        'cost': 5.0,
      },
    ],
    'sales': <dynamic>[],
    'purchases': <dynamic>[],
    'payments': <dynamic>[],
    'returns': <dynamic>[],
    'journals': <dynamic>[],
    'stockMovements': [
      {
        'id': 'opening-stock',
        'productId': 'widget-id',
        'type': 'Opening stock',
        'date': '2026-06-30T00:00:00.000',
      },
    ],
    'audit': <dynamic>[],
  };
  final imported = mergeTallyVoucherHistory(
    base,
    vouchers: parsed,
    kind: 'Physical Stock',
    actor: 'Owner',
    createId: () => 'stock-id-${idIndex++}',
    sourceControlCheck: control,
  );
  final batchId = imported.batchId;
  final batches = imported.data['tallyVoucherImportBatches'] as List;
  final physicalBatch = batches.single;
  final priorBatches = [
    for (final item in [
      ('Sales', 'sales-batch'),
      ('Purchases', 'purchases-batch'),
      ('Receipts', 'receipts-batch'),
      ('Payments', 'payments-batch'),
      ('Credit notes', 'credit-batch'),
      ('Debit notes', 'debit-batch'),
    ])
      {
        'id': item.$2,
        'kind': item.$1,
        'importedCount': 0,
        'skippedCount': 0,
        'replayedCount': 0,
        'replayedAt': '2026-08-01T00:00:00.000',
        'sourceControl': _control(0),
      },
  ];
  physicalBatch['id'] = batchId;
  imported.data['tallyVoucherImportBatches'] = [physicalBatch, ...priorBatches];
  imported.data['tallyInvoiceReplays'] = [
    {
      'id': 'invoice-replay',
      'periodFrom': _from,
      'periodThrough': _through,
      'openingAsOf': '2026-06-30',
      'salesBatchId': 'sales-batch',
      'purchasesBatchId': 'purchases-batch',
      'settlementReplayId': 'settlement-replay',
      'returnReplayId': 'return-replay',
    },
  ];
  imported.data['tallySettlementReplays'] = [
    {
      'id': 'settlement-replay',
      'periodFrom': _from,
      'periodThrough': _through,
      'invoiceReplayId': 'invoice-replay',
      'receiptBatchId': 'receipts-batch',
      'paymentBatchId': 'payments-batch',
    },
  ];
  imported.data['tallyReturnReplays'] = [
    {
      'id': 'return-replay',
      'periodFrom': _from,
      'periodThrough': _through,
      'invoiceReplayId': 'invoice-replay',
      'settlementReplayId': 'settlement-replay',
      'creditNoteBatchId': 'credit-batch',
      'debitNoteBatchId': 'debit-batch',
    },
  ];
  return imported.data;
}

Map<String, dynamic> _control(int count) => {
  'status': 'matched',
  'periodFrom': _from,
  'periodThrough': _through,
  'sourceVoucherCount': count,
  'importedVoucherCount': count,
  'sourceAmount': 0,
  'importedAmount': 0,
  'periodValid': true,
  'voucherCountMatches': true,
  'amountMatches': true,
  'outOfRangeVoucherCount': 0,
  'rejectedVoucherCount': 0,
  'unusableInventoryLineCount': 0,
  'duplicateSourceVoucherCount': 0,
};
