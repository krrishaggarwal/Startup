import 'dart:convert';

import 'package:startup_app/core/tally_invoice_replay.dart';
import 'package:startup_app/core/tally_stock_journal_replay.dart';
import 'package:startup_app/core/tally_voucher_import.dart';

const _from = '2026-07-01';
const _through = '2026-07-31';
const _xml = '''
<ENVELOPE><BODY><DATA><TALLYMESSAGE>
  <VOUCHER>
    <DATE>20260715</DATE><VOUCHERTYPENAME>Stock Journal</VOUCHERTYPENAME>
    <VOUCHERNUMBER>SJ-100</VOUCHERNUMBER>
    <ALLINVENTORYENTRIES.LIST>
      <STOCKITEMNAME>Widget</STOCKITEMNAME><ACTUALQTY>2 pcs</ACTUALQTY>
      <RATE>5/pcs</RATE><AMOUNT>10</AMOUNT>
      <GODOWNNAME>Warehouse A</GODOWNNAME>
      <DESTINATIONGODOWNNAME>Warehouse B</DESTINATIONGODOWNNAME>
    </ALLINVENTORYENTRIES.LIST>
  </VOUCHER>
</TALLYMESSAGE></DATA></BODY></ENVELOPE>
''';

void main() {
  final parsed = parseTallyVouchersWithDiagnostics(_xml, kind: 'Stock Journal');
  if (parsed.vouchers.length != 1 ||
      parsed.vouchers.single['amount'] != 10.0 ||
      parsed.vouchers.single['inventoryEntryCount'] != 1 ||
      parsed.vouchers.single['inventoryEntries'].single['godownName'] !=
          'Warehouse A' ||
      parsed
              .vouchers
              .single['inventoryEntries']
              .single['destinationGodownName'] !=
          'Warehouse B' ||
      parseTallyVouchers(_xml, kind: 'Other vouchers').isNotEmpty) {
    throw StateError('Stock Journal XML was not parsed as a dedicated type.');
  }

  final period = const TallyInvoiceReplayPeriod(_from, _through);
  final source = _fixture();
  final beforePreview = jsonEncode(source);
  final plan = prepareTallyStockJournalReplay(
    source: source,
    period: period,
    actor: 'Owner',
  );
  if (!plan.canReplay ||
      plan.voucherCount != 1 ||
      plan.transferLineCount != 1 ||
      plan.productCount != 1 ||
      plan.transferValue != 10) {
    throw StateError('A valid internal transfer was blocked: ${plan.blockers}');
  }
  if (jsonEncode(source) != beforePreview) {
    throw StateError('Stock Journal preview mutated the source workspace.');
  }
  final posted = plan.data!;
  if (posted['products'][0]['stock'] != 10.0 ||
      (posted['journals'] as List).isNotEmpty ||
      (posted['stockMovements'] as List).isNotEmpty ||
      (posted['audit'] as List).isEmpty ||
      posted['tallyVoucherImportBatches'][0]['replayedAt'] == null ||
      posted['legacyVoucherHistory'][0]['stockReplayStatus'] !=
          'Internal transfer verified; total stock unchanged' ||
      posted['tallyStockJournalReplays'][0]['aggregateStockChanged'] != false ||
      posted['tallyInvoiceReplays'][0]['stockJournalReplayId'] == null) {
    throw StateError(
      'Replay changed aggregate stock/accounting or did not record provenance.',
    );
  }
  final repeated = prepareTallyStockJournalReplay(
    source: posted,
    period: period,
    actor: 'Owner',
  );
  if (repeated.canReplay ||
      !repeated.blockers.any((issue) => issue.contains('already replayed'))) {
    throw StateError('A Stock Journal batch could be replayed twice.');
  }

  for (final blockedXml in [
    _xml.replaceFirst(
      '<DESTINATIONGODOWNNAME>Warehouse B</DESTINATIONGODOWNNAME>',
      '<DESTINATIONGODOWNNAME>Warehouse A</DESTINATIONGODOWNNAME>',
    ),
    _xml.replaceFirst('<AMOUNT>10</AMOUNT>', '<AMOUNT>12</AMOUNT>'),
    _xml.replaceFirst(
      '<GODOWNNAME>Warehouse A</GODOWNNAME>',
      '<GODOWNNAME>Warehouse A</GODOWNNAME><ADDITIONALCOST>yes</ADDITIONALCOST>',
    ),
    _xml.replaceFirst(
      '</VOUCHER>',
      '<ALLLEDGERENTRIES.LIST><LEDGERNAME>Freight</LEDGERNAME><AMOUNT>2</AMOUNT></ALLLEDGERENTRIES.LIST></VOUCHER>',
    ),
  ]) {
    final blocked = prepareTallyStockJournalReplay(
      source: _fixture(xml: blockedXml),
      period: period,
      actor: 'Owner',
    );
    if (blocked.canReplay) {
      throw StateError('An unsupported Stock Journal shape was accepted.');
    }
  }

  final beforePhysical = _fixture()
    ..['tallyVoucherImportBatches'].add({
      'id': 'physical-batch',
      'kind': 'Physical Stock',
      'sourceControl': _control(1, 10),
    });
  final physicalNotReplayed = prepareTallyStockJournalReplay(
    source: beforePhysical,
    period: period,
    actor: 'Owner',
  );
  if (physicalNotReplayed.canReplay ||
      !physicalNotReplayed.blockers.any(
        (issue) => issue.contains('Physical Stock batch'),
      )) {
    throw StateError(
      'Stock Journal replay did not require physical counts first.',
    );
  }

  final controlsMismatch = _fixture();
  controlsMismatch['tallyVoucherImportBatches'][0]['sourceControl']['status'] =
      'mismatch';
  final mismatch = prepareTallyStockJournalReplay(
    source: controlsMismatch,
    period: period,
    actor: 'Owner',
  );
  if (mismatch.canReplay ||
      !mismatch.blockers.any((issue) => issue.contains('controls'))) {
    throw StateError('A mismatched Day Book control was accepted.');
  }

  print(
    'Verified Tally Stock Journal XML separation, matched-control and replay-order checks, safe transfer validation, audit/provenance recording, no aggregate stock/accounting changes, repeat protection, and blockers for unsupported costs or godown/value mismatches.',
  );
}

Map<String, dynamic> _fixture({String xml = _xml}) {
  final parsed = parseTallyVouchers(xml, kind: 'Stock Journal');
  final importedAmount = parsed.fold<double>(
    0,
    (sum, voucher) => sum + (voucher['amount'] as num).toDouble(),
  );
  final sourceControl = compareTallyVoucherSourceControl(
    vouchers: parsed,
    importedAmount: importedAmount,
    periodFrom: _from,
    periodThrough: _through,
    sourceVoucherCount: parsed.length,
    sourceAmount: importedAmount,
  );
  var nextId = 0;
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
    'stockMovements': <dynamic>[],
    'legacyVoucherHistory': <dynamic>[],
    'tallyVoucherImportBatches': <dynamic>[],
    'tallyInvoiceReplays': [
      {
        'id': 'invoice-replay',
        'periodFrom': _from,
        'periodThrough': _through,
        'settlementReplayId': 'settlement-replay',
        'returnReplayId': 'return-replay',
      },
    ],
    'tallySettlementReplays': [
      {
        'id': 'settlement-replay',
        'periodFrom': _from,
        'periodThrough': _through,
        'invoiceReplayId': 'invoice-replay',
      },
    ],
    'tallyReturnReplays': [
      {
        'id': 'return-replay',
        'periodFrom': _from,
        'periodThrough': _through,
        'invoiceReplayId': 'invoice-replay',
        'settlementReplayId': 'settlement-replay',
      },
    ],
    'audit': <dynamic>[],
  };
  final imported = mergeTallyVoucherHistory(
    base,
    vouchers: parsed,
    kind: 'Stock Journal',
    actor: 'Owner',
    createId: () => 'stock-journal-${nextId++}',
    sourceControlCheck: sourceControl,
  );
  return imported.data;
}

Map<String, dynamic> _control(int count, double amount) => {
  'status': 'matched',
  'periodFrom': _from,
  'periodThrough': _through,
  'sourceVoucherCount': count,
  'importedVoucherCount': count,
  'sourceAmount': amount,
  'importedAmount': amount,
  'periodValid': true,
  'voucherCountMatches': true,
  'amountMatches': true,
  'outOfRangeVoucherCount': 0,
  'rejectedVoucherCount': 0,
  'unusableInventoryLineCount': 0,
  'duplicateSourceVoucherCount': 0,
};
