import 'dart:convert';

import 'package:startup_app/core/tally_invoice_replay.dart';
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
  final salesControl = compareTallyVoucherSourceControl(
    vouchers: [sale],
    importedAmount: 112,
    periodFrom: _from,
    periodThrough: _through,
    sourceVoucherCount: 1,
    sourceAmount: 112,
  );
  final saleImport = mergeTallyVoucherHistory(
    data,
    vouchers: [sale],
    kind: 'Sales',
    actor: 'Owner',
    createId: () => 'sales-batch',
    sourceControlCheck: salesControl,
  );
  data = saleImport.data;
  final purchaseControl = compareTallyVoucherSourceControl(
    vouchers: [purchase],
    importedAmount: 224,
    periodFrom: _from,
    periodThrough: _through,
    sourceVoucherCount: 1,
    sourceAmount: 224,
  );
  final purchaseImport = mergeTallyVoucherHistory(
    data,
    vouchers: [purchase],
    kind: 'Purchases',
    actor: 'Owner',
    createId: () => 'purchase-batch',
    sourceControlCheck: purchaseControl,
  );
  data = purchaseImport.data;

  for (final kind in const [
    'Receipts',
    'Payments',
    'Journals',
    'Credit notes',
    'Debit notes',
    'Other vouchers',
  ]) {
    final control = compareTallyVoucherSourceControl(
      vouchers: const [],
      importedAmount: 0,
      periodFrom: _from,
      periodThrough: _through,
      sourceVoucherCount: 0,
      sourceAmount: 0,
    );
    data = mergeTallyVoucherHistory(
      data,
      vouchers: const [],
      kind: kind,
      actor: 'Owner',
      createId: () => 'zero-${kind.toLowerCase().replaceAll(' ', '-')}-batch',
      sourceControlCheck: control,
    ).data;
  }

  final period = tallyInvoiceReplayPeriods(data).single;
  if (period.from != _from || period.through != _through) {
    throw StateError('A matched Tally invoice period was not offered.');
  }
  final physicalCountVoucher = <String, dynamic>{
    'sourceNumber': 'PS-100',
    'sourceType': 'Physical Stock',
    'date': '2026-07-15T00:00:00.000',
    'amount': 0.0,
    'inventoryEntryCount': 1,
    'unusableInventoryLineCount': 0,
    'inventoryEntries': [
      {
        'stockItem': 'Widget',
        'actualQuantity': '12 pcs',
        'productId': 'widget-id',
      },
    ],
  };
  final physicalStockImport = mergeTallyVoucherHistory(
    data,
    vouchers: [physicalCountVoucher],
    kind: 'Physical Stock',
    actor: 'Owner',
    createId: () => 'physical-stock-batch',
    sourceControlCheck: compareTallyVoucherSourceControl(
      vouchers: [physicalCountVoucher],
      importedAmount: 0,
      periodFrom: _from,
      periodThrough: _through,
      sourceVoucherCount: 1,
      sourceAmount: 0,
    ),
  );
  final invoiceWithPhysicalCount = prepareTallyInvoiceReplay(
    source: physicalStockImport.data,
    period: period,
    openingAsOf: _opening,
    openingBalancesConfirmed: true,
    actor: 'Owner',
  );
  if (!invoiceWithPhysicalCount.canReplay) {
    throw StateError(
      'Invoice replay could not defer physical stock counts: ${invoiceWithPhysicalCount.blockers.join(' | ')}',
    );
  }
  final requiresAttestation = prepareTallyInvoiceReplay(
    source: data,
    period: period,
    openingAsOf: _opening,
    openingBalancesConfirmed: false,
    actor: 'Owner',
  );
  if (requiresAttestation.canReplay ||
      !requiresAttestation.blockers.any((issue) => issue.contains('Confirm'))) {
    throw StateError('Replay proceeded without opening-balance attestation.');
  }

  final plan = prepareTallyInvoiceReplay(
    source: data,
    period: period,
    openingAsOf: _opening,
    openingBalancesConfirmed: true,
    actor: 'Owner',
  );
  if (!plan.canReplay || plan.salesCount != 1 || plan.purchaseCount != 1) {
    throw StateError(
      'A balanced, fully controlled invoice batch did not replay: ${plan.blockers.join(' | ')}',
    );
  }
  final replayed = plan.data!;
  final liveSale = (replayed['sales'] as List).single as Map;
  final livePurchase = (replayed['purchases'] as List).single as Map;
  final product = (replayed['products'] as List).single as Map;
  final customer = (replayed['contacts'] as List).firstWhere(
    (contact) => contact['id'] == 'customer-id',
  ) as Map;
  final supplier = (replayed['contacts'] as List).firstWhere(
    (contact) => contact['id'] == 'supplier-id',
  ) as Map;
  if (liveSale['legacyImported'] == true ||
      livePurchase['legacyImported'] == true ||
      liveSale['replayedFromHistory'] != true ||
      livePurchase['replayedFromHistory'] != true ||
      liveSale['sourceVoucherNumber'] != 'S-101' ||
      livePurchase['sourceVoucherNumber'] != 'P-204' ||
      liveSale['sourceXml'] != '<VOUCHER>S-101</VOUCHER>' ||
      product['stock'] != 17 ||
      (customer['balance'] as num).toDouble() != 362 ||
      (supplier['balance'] as num).toDouble() != -624) {
    throw StateError(
      'Replay did not preserve source references or update live balances.',
    );
  }
  final replayTimestamp =
      '${((replayed['tallyInvoiceReplays'] as List).single as Map)['replayedAt']}';
  final sourceAuditRows = (replayed['audit'] as List)
      .whereType<Map>()
      .where((audit) => '${audit['detail']}'.contains('Tally'))
      .toList();
  if (sourceAuditRows.length != 2 ||
      sourceAuditRows.any((audit) => audit['at'] != replayTimestamp) ||
      !sourceAuditRows.any((audit) => '${audit['detail']}'.contains('S-101')) ||
      !sourceAuditRows.any((audit) => '${audit['detail']}'.contains('P-204'))) {
    throw StateError(
      'Replay audit entries do not show the actual posting time and source vouchers.',
    );
  }
  final datedOpenings = (replayed['journals'] as List).whereType<Map>().where(
    (journal) => '${journal['reference']}'.startsWith('Opening '),
  );
  if (datedOpenings.any(
        (journal) => '${journal['date']}'.substring(0, 10) != _opening,
      ) ||
      (replayed['stockMovements'] as List)
          .whereType<Map>()
          .where((movement) => movement['type'] == 'Opening stock')
          .any(
            (movement) => '${movement['date']}'.substring(0, 10) != _opening,
          )) {
    throw StateError(
      'Opening stock and balance ledgers were not dated to the cutoff.',
    );
  }
  final repeat = prepareTallyInvoiceReplay(
    source: replayed,
    period: period,
    openingAsOf: _opening,
    openingBalancesConfirmed: true,
    actor: 'Owner',
  );
  if (repeat.canReplay ||
      !repeat.blockers.any((issue) => issue.contains('already replayed'))) {
    throw StateError('Replaying the same import batches was not blocked.');
  }

  final badTax = <String, dynamic>{
    ...data,
    'products': [
      {...((data['products'] as List).single as Map), 'tax': 5.0},
    ],
  };
  final taxMismatch = prepareTallyInvoiceReplay(
    source: badTax,
    period: period,
    openingAsOf: _opening,
    openingBalancesConfirmed: true,
    actor: 'Owner',
  );
  if (taxMismatch.canReplay ||
      !taxMismatch.blockers.any(
        (issue) => issue.contains('posting calculation'),
      ) ||
      ((data['products'] as List).single as Map)['stock'] != 17) {
    throw StateError('Tax mismatch was not blocked atomically.');
  }

  final missingOtherControl = (jsonDecode(jsonEncode(data)) as Map)
      .cast<String, dynamic>();
  (missingOtherControl['tallyVoucherImportBatches'] as List).removeWhere(
    (batch) => batch is Map && batch['kind'] == 'Other vouchers',
  );
  final missingControlsPlan = prepareTallyInvoiceReplay(
    source: missingOtherControl,
    period: period,
    openingAsOf: _opening,
    openingBalancesConfirmed: true,
    actor: 'Owner',
  );
  if (missingControlsPlan.canReplay ||
      !missingControlsPlan.blockers.any(
        (issue) => issue.contains('Other vouchers'),
      )) {
    throw StateError(
      'Replay proceeded without controls for every voucher type.',
    );
  }

  final nonzeroReceipts = (jsonDecode(jsonEncode(data)) as Map)
      .cast<String, dynamic>();
  final receiptBatch = (nonzeroReceipts['tallyVoucherImportBatches'] as List)
      .cast<Map>()
      .singleWhere((batch) => batch['kind'] == 'Receipts');
  receiptBatch['importedCount'] = 1;
  final receiptControl = receiptBatch['sourceControl'] as Map;
  receiptControl['sourceVoucherCount'] = 1;
  receiptControl['importedVoucherCount'] = 1;
  receiptControl['sourceAmount'] = 50.0;
  receiptControl['importedAmount'] = 50.0;
  receiptControl['voucherCountMatches'] = true;
  receiptControl['amountMatches'] = true;
  final nonzeroReceiptPlan = prepareTallyInvoiceReplay(
    source: nonzeroReceipts,
    period: period,
    openingAsOf: _opening,
    openingBalancesConfirmed: true,
    actor: 'Owner',
  );
  if (nonzeroReceiptPlan.canReplay ||
      !nonzeroReceiptPlan.blockers.any((issue) => issue.contains('Receipts'))) {
    throw StateError(
      'Replay proceeded while receipts still needed settlement posting.',
    );
  }

  final sameDayTransactions = (jsonDecode(jsonEncode(data)) as Map)
      .cast<String, dynamic>();
  final archivedSales = (sameDayTransactions['sales'] as List).cast<Map>();
  archivedSales.single['date'] = '2026-07-01';
  final sameDayPlan = prepareTallyInvoiceReplay(
    source: sameDayTransactions,
    period: period,
    openingAsOf: _opening,
    openingBalancesConfirmed: true,
    actor: 'Owner',
  );
  if (sameDayPlan.canReplay ||
      !sameDayPlan.blockers.any((issue) => issue.contains('same date'))) {
    throw StateError('Ambiguous same-day stock order was not blocked.');
  }

  print(
    'Verified Tally sales and purchase replay, matched controls, opening-balance attestation, exact tax totals, live balance/stock postings, cutoff dating, and repeat-replay protection.',
  );
}
