import 'dart:convert';

import 'package:startup_app/core/tally_invoice_replay.dart';
import 'package:startup_app/core/tally_payment_replay.dart';
import 'package:startup_app/core/tally_voucher_import.dart';

const _from = '2026-07-01';
const _through = '2026-07-31';
const _opening = '2026-06-30';

void main() {
  final sale = <String, dynamic>{
    'sourceNumber': 'S-101',
    'sourceType': 'Sales',
    'date': '2026-07-02',
    'contact': 'Acme Retail',
    'sourceTransport': 'XML',
    'sourceXml': '<VOUCHER>S-101</VOUCHER>',
    'items': [
      {
        'product': 'Widget',
        'quantity': 2.0,
        'unit': 'pcs',
        'unitPrice': 50.0,
        'taxable': 100.0,
        'taxRate': 12.0,
        'tax': 12.0,
        'cgst': 0.0,
        'sgst': 0.0,
        'igst': 12.0,
        'amount': 112.0,
      },
    ],
    'subtotal': 100.0,
    'tax': 12.0,
    'cgst': 0.0,
    'sgst': 0.0,
    'igst': 12.0,
    'amount': 112.0,
  };
  final purchase = <String, dynamic>{
    'sourceNumber': 'P-204',
    'sourceType': 'Purchase',
    'date': '2026-07-01',
    'contact': 'Acme Supply',
    'sourceTransport': 'XML',
    'sourceXml': '<VOUCHER>P-204</VOUCHER>',
    'items': [
      {
        'product': 'Widget',
        'quantity': 2.0,
        'unit': 'pcs',
        'unitPrice': 100.0,
        'taxable': 200.0,
        'taxRate': 12.0,
        'tax': 24.0,
        'cgst': 12.0,
        'sgst': 12.0,
        'igst': 0.0,
        'amount': 224.0,
      },
    ],
    'subtotal': 200.0,
    'tax': 24.0,
    'cgst': 12.0,
    'sgst': 12.0,
    'igst': 0.0,
    'amount': 224.0,
  };
  final receipt = <String, dynamic>{
    'sourceNumber': 'R-301',
    'sourceType': 'Receipt',
    'date': '2026-07-10',
    'contact': 'Acme Retail',
    'amount': 50.0,
    'paymentMode': 'Bank',
    'reference': 'UPI-301',
    'narration': 'Part payment',
    'sourceTransport': 'XML',
    'sourceXml': '<VOUCHER>R-301</VOUCHER>',
    'billAllocations': [
      {'reference': 'S-101', 'billType': 'Agst Ref', 'amount': 50.0},
    ],
  };
  final advanceReceipt = <String, dynamic>{
    'sourceNumber': 'R-302',
    'sourceType': 'Receipt',
    'date': '2026-07-11',
    'contact': 'Acme Retail',
    'amount': 10.0,
    'paymentMode': 'Cash',
    'reference': 'ADV-302',
    'narration': 'Advance',
    'sourceTransport': 'XML',
    'sourceXml': '<VOUCHER>R-302</VOUCHER>',
    'billAllocations': [
      {'reference': 'New bill', 'billType': 'New Ref', 'amount': 10.0},
    ],
  };
  final payment = <String, dynamic>{
    'sourceNumber': 'P-401',
    'sourceType': 'Payment',
    'date': '2026-07-12',
    'contact': 'Acme Supply',
    'amount': 75.0,
    'paymentMode': 'Cash',
    'reference': 'CASH-401',
    'narration': 'Part payment',
    'sourceTransport': 'XML',
    'sourceXml': '<VOUCHER>P-401</VOUCHER>',
    'billAllocations': [
      {'reference': 'P-204', 'billType': 'Against Reference', 'amount': 75.0},
    ],
  };

  final opening = <String, dynamic>{
    'business': {
      'name': 'Aangan Test',
      'gstin': '07ABCDE1234F1Z5',
      'gstState': '07',
    },
    'products': [
      {
        'id': 'widget-id',
        'name': 'Widget',
        'unit': 'pcs',
        'stock': 17.0,
        'cost': 70.0,
        'averageCost': 70.0,
        'tax': 12.0,
        'gstTreatment': 'Taxable',
      },
    ],
    'contacts': [
      {
        'id': 'customer-id',
        'name': 'Acme Retail',
        'type': 'Customer',
        'gstState': '29',
        'gstin': '29ABCDE1234F1Z5',
        'balance': 250.0,
      },
      {
        'id': 'supplier-id',
        'name': 'Acme Supply',
        'type': 'Supplier',
        'gstState': '07',
        'gstin': '07ABCDE1234F1Z6',
        'balance': -400.0,
      },
    ],
    'sales': <dynamic>[],
    'purchases': <dynamic>[],
    'payments': <dynamic>[],
    'returns': <dynamic>[],
    'journals': [
      {
        'id': 'opening-stock-journal',
        'reference': 'Opening stock · Widget',
        'date': '2026-10-25T12:00:00.000',
        'entries': const [],
      },
      {
        'id': 'opening-contact-journal',
        'reference': 'Opening balance · Acme Retail',
        'date': '2026-10-25T12:00:00.000',
        'entries': const [],
      },
    ],
    'stockMovements': [
      {
        'id': 'opening-stock-movement',
        'productId': 'widget-id',
        'type': 'Opening stock',
        'quantity': 17.0,
        'before': 0.0,
        'after': 17.0,
        'date': '2026-10-25T12:00:00.000',
      },
    ],
    'audit': <dynamic>[],
  };

  var data = opening;
  data = _importBatch(data, 'Sales', [sale], 112, 'sales-batch');
  data = _importBatch(data, 'Purchases', [purchase], 224, 'purchase-batch');
  data = _importBatch(
    data,
    'Receipts',
    [receipt, advanceReceipt],
    60,
    'receipts-batch',
  );
  data = _importBatch(data, 'Payments', [payment], 75, 'payments-batch');
  data = _importBatch(
    data,
    'Stock Journal',
    [
      {
        'sourceNumber': 'SJ-100',
        'sourceType': 'Stock Journal',
        'date': '2026-07-20',
        'amount': 100.0,
        'inventoryEntryCount': 1,
        'unusableInventoryLineCount': 0,
        'inventoryEntries': [
          {
            'stockItem': 'Widget',
            'productId': 'widget-id',
            'actualQuantity': '2 pcs',
            'rate': '50/pcs',
            'amount': '100',
            'godownName': 'Main',
            'destinationGodownName': 'Back',
            'batchAllocationCount': 0,
            'hasAdditionalCosts': false,
          },
        ],
        'ledgerEntries': <dynamic>[],
      },
    ],
    100,
    'stock-journal-batch',
  );
  for (final kind in const [
    'Journals',
    'Credit notes',
    'Debit notes',
    'Other vouchers',
  ]) {
    data = _importBatch(
      data,
      kind,
      const [],
      0,
      'zero-${kind.toLowerCase().replaceAll(' ', '-')}-batch',
    );
  }

  final period = tallyInvoiceReplayPeriods(data).single;
  final invoicePlan = prepareTallyInvoiceReplay(
    source: data,
    period: period,
    openingAsOf: _opening,
    openingBalancesConfirmed: true,
    actor: 'Owner',
  );
  if (!invoicePlan.canReplay) {
    throw StateError(
      'Invoice replay should permit reconciled nonzero settlements: ${invoicePlan.blockers.join(' ')}',
    );
  }
  data = invoicePlan.data!;
  (data['legacyVoucherHistory'] as List).add({
    'id': 'physical-stock-history',
    'historyKind': 'Physical Stock',
    'sourceVoucherNumber': 'PS-100',
    'sourceVoucherType': 'Physical Stock',
    'sourceImportBatchId': 'physical-stock-batch',
    'legacySource': 'Tally',
    'legacyImported': true,
    'date': '2026-07-15T00:00:00.000',
  });

  final periods = tallySettlementReplayPeriods(data);
  if (periods.length != 1 || periods.single.key != period.key) {
    throw StateError('The eligible settlement period was not offered.');
  }
  final before = jsonEncode(data);
  final plan = prepareTallySettlementReplay(
    source: data,
    period: period,
    actor: 'Owner',
  );
  if (!plan.canReplay) {
    throw StateError('Settlement replay failed: ${plan.blockers.join(' ')}');
  }
  if (jsonEncode(data) != before) {
    throw StateError(
      'Settlement simulation mutated source data before commit.',
    );
  }
  data = plan.data!;

  final customer = (data['contacts'] as List).cast<Map>().singleWhere(
    (contact) => contact['id'] == 'customer-id',
  );
  final supplier = (data['contacts'] as List).cast<Map>().singleWhere(
    (contact) => contact['id'] == 'supplier-id',
  );
  final liveSale = (data['sales'] as List).cast<Map>().singleWhere(
    (invoice) => invoice['sourceVoucherNumber'] == 'S-101',
  );
  final livePurchase = (data['purchases'] as List).cast<Map>().singleWhere(
    (invoice) => invoice['sourceVoucherNumber'] == 'P-204',
  );
  final livePayments = (data['payments'] as List)
      .cast<Map>()
      .where((record) => record['replayedFromHistory'] == true)
      .toList();
  final settlementJournals = (data['journals'] as List)
      .cast<Map>()
      .where((record) => record['sourceType'] == 'payment')
      .toList();
  if (plan.receiptCount != 2 ||
      plan.paymentCount != 1 ||
      plan.receivedAmount != 60 ||
      plan.paidAmount != 75 ||
      liveSale['paid'] != 50.0 ||
      liveSale['status'] != 'Partial' ||
      livePurchase['paid'] != 75.0 ||
      livePurchase['status'] != 'Partial' ||
      customer['balance'] != 312.0 ||
      supplier['balance'] != -549.0 ||
      livePayments.length != 3 ||
      settlementJournals.length != 3) {
    throw StateError(
      'Settlement replay did not update live dues and balances.',
    );
  }
  final advance = livePayments.singleWhere(
    (record) => record['sourceVoucherNumber'] == 'R-302',
  );
  final advanceJournal = settlementJournals.singleWhere(
    (record) => record['sourceId'] == advance['id'],
  );
  if (advance['unallocated'] != 10.0 ||
      (advanceJournal['entries'] as List).whereType<Map>().every(
        (entry) => entry['account'] != 'Customer advances',
      )) {
    throw StateError(
      'On-account receipt was not posted as a customer advance.',
    );
  }
  if (livePayments.any((record) => record['legacyImported'] == true) ||
      livePayments.any((record) => record['sourceVoucherNumber'] == null) ||
      settlementJournals.any(
        (record) => record['sourceImportBatchId'] == null,
      )) {
    throw StateError('Source payment provenance was not preserved.');
  }
  final settlementAudit = (data['audit'] as List)
      .whereType<Map>()
      .where(
        (event) =>
            event['action'] == 'Receipt recorded' ||
            event['action'] == 'Payment recorded',
      )
      .toList();
  final replayMetadata = (data['tallySettlementReplays'] as List)
      .cast<Map>()
      .single;
  if (settlementAudit.length != 3 ||
      settlementAudit.any(
        (event) => event['at'] != replayMetadata['replayedAt'],
      )) {
    throw StateError('The posting audit does not show the actual replay time.');
  }

  final repeated = prepareTallySettlementReplay(
    source: data,
    period: period,
    actor: 'Owner',
  );
  if (repeated.canReplay ||
      !repeated.blockers.any((issue) => issue.contains('already replayed'))) {
    throw StateError('Repeated settlement replay was not blocked.');
  }

  final missingReference = (jsonDecode(jsonEncode(invoicePlan.data)) as Map)
      .cast<String, dynamic>();
  final missingReferencePayment = (missingReference['payments'] as List)
      .cast<Map>()
      .singleWhere((record) => record['sourceVoucherNumber'] == 'R-301');
  ((missingReferencePayment['sourceAllocations'] as List).single
          as Map)['reference'] =
      'NOT-IMPORTED';
  final blockedReference = prepareTallySettlementReplay(
    source: missingReference,
    period: period,
    actor: 'Owner',
  );
  if (blockedReference.canReplay ||
      !blockedReference.blockers.any(
        (issue) => issue.contains('does not match a replayed invoice'),
      )) {
    throw StateError('An unresolved against-reference was not blocked.');
  }

  final tooLarge = (jsonDecode(jsonEncode(invoicePlan.data)) as Map)
      .cast<String, dynamic>();
  final tooLargePayment = (tooLarge['payments'] as List)
      .cast<Map>()
      .singleWhere((record) => record['sourceVoucherNumber'] == 'R-301');
  ((tooLargePayment['sourceAllocations'] as List).single as Map)['amount'] =
      500.0;
  final blockedAmount = prepareTallySettlementReplay(
    source: tooLarge,
    period: period,
    actor: 'Owner',
  );
  if (blockedAmount.canReplay ||
      !blockedAmount.blockers.any(
        (issue) => issue.contains('greater than its payment amount'),
      )) {
    throw StateError('An over-allocated settlement was not blocked.');
  }

  print(
    'Verified Tally receipts and payments replay, matched controls, source invoice allocations, advance accounting, live balance updates, audit provenance, atomic preflight, and repeat-replay protection.',
  );
}

Map<String, dynamic> _importBatch(
  Map<String, dynamic> data,
  String kind,
  List<Map<String, dynamic>> vouchers,
  double amount,
  String id,
) {
  final control = compareTallyVoucherSourceControl(
    vouchers: vouchers,
    importedAmount: amount,
    periodFrom: _from,
    periodThrough: _through,
    sourceVoucherCount: vouchers.length,
    sourceAmount: amount,
  );
  return mergeTallyVoucherHistory(
    data,
    vouchers: vouchers,
    kind: kind,
    actor: 'Owner',
    createId: () => id,
    sourceControlCheck: control,
  ).data;
}
