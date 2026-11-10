import 'dart:convert';

import 'package:startup_app/core/tally_invoice_replay.dart';
import 'package:startup_app/core/tally_payment_replay.dart';
import 'package:startup_app/core/tally_return_replay.dart';
import 'package:startup_app/core/tally_voucher_import.dart';

const _from = '2026-07-01';
const _through = '2026-07-31';
const _opening = '2026-06-30';

void main() {
  final sale = _invoice(
    number: 'S-101',
    date: '2026-07-02',
    contact: 'Acme Retail',
    quantity: 2,
    unitPrice: 50,
    cgst: 0,
    sgst: 0,
    igst: 12,
  );
  final purchase = _invoice(
    number: 'P-204',
    date: '2026-07-01',
    contact: 'Acme Supply',
    quantity: 2,
    unitPrice: 100,
    cgst: 12,
    sgst: 12,
    igst: 0,
  );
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
  final payment = <String, dynamic>{
    'sourceNumber': 'PAY-302',
    'sourceType': 'Payment',
    'date': '2026-07-11',
    'contact': 'Acme Supply',
    'amount': 75.0,
    'paymentMode': 'Cash',
    'reference': 'CASH-302',
    'narration': 'Part payment',
    'sourceTransport': 'XML',
    'sourceXml': '<VOUCHER>PAY-302</VOUCHER>',
    'billAllocations': [
      {'reference': 'P-204', 'billType': 'Agst Ref', 'amount': 75.0},
    ],
  };
  final creditNote = _note(
    number: 'CN-505',
    type: 'Credit Note',
    date: '2026-07-15',
    contact: 'Acme Retail',
    reference: 'S-101',
    quantity: 1,
    unitPrice: 50,
    cgst: 0,
    sgst: 0,
    igst: 6,
  );
  final debitNote = _note(
    number: 'DN-506',
    type: 'Debit Note',
    date: '2026-07-16',
    contact: 'Acme Supply',
    reference: 'P-204',
    quantity: 1,
    unitPrice: 100,
    cgst: 6,
    sgst: 6,
    igst: 0,
  );

  var data = <String, dynamic>{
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
    'legacyVoucherHistory': <dynamic>[],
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

  data = _import(data, 'Sales', [sale], 112, 'sales-batch');
  data = _import(data, 'Purchases', [purchase], 224, 'purchase-batch');
  data = _import(data, 'Receipts', [receipt], 50, 'receipts-batch');
  data = _import(data, 'Payments', [payment], 75, 'payments-batch');
  data = _import(data, 'Credit notes', [creditNote], 56, 'credit-batch');
  data = _import(data, 'Debit notes', [debitNote], 112, 'debit-batch');
  data = _import(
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
  for (final kind in const ['Journals', 'Other vouchers']) {
    data = _import(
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
      'Invoice replay failed: ${invoicePlan.blockers.join(' ')}',
    );
  }
  data = invoicePlan.data!;
  final settlementPlan = prepareTallySettlementReplay(
    source: data,
    period: period,
    actor: 'Owner',
  );
  if (!settlementPlan.canReplay) {
    throw StateError(
      'Settlement replay failed: ${settlementPlan.blockers.join(' ')}',
    );
  }
  data = settlementPlan.data!;
  (data['legacyVoucherHistory'] as List).add({
    'id': 'physical-stock-history',
    'historyKind': 'Physical Stock',
    'sourceVoucherNumber': 'PS-100',
    'sourceVoucherType': 'Physical Stock',
    'sourceImportBatchId': 'physical-stock-batch',
    'legacySource': 'Tally',
    'legacyImported': true,
    'date': '2026-07-15T00:00:00.000',
    'inventoryEntries': const [],
  });

  final periods = tallyReturnReplayPeriods(data);
  if (periods.length != 1 || periods.single.key != period.key) {
    throw StateError('The eligible return period was not offered.');
  }
  final before = jsonEncode(data);
  final plan = prepareTallyReturnReplay(
    source: data,
    period: period,
    actor: 'Owner',
  );
  if (!plan.canReplay) {
    throw StateError('Return replay failed: ${plan.blockers.join(' ')}');
  }
  if (jsonEncode(data) != before) {
    throw StateError('Return simulation mutated source data before commit.');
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
  final returns = (data['returns'] as List)
      .cast<Map>()
      .where((entry) => entry['replayedFromHistory'] == true)
      .toList();
  final stock = (data['products'] as List).cast<Map>().single['stock'];
  final returnJournals = (data['journals'] as List)
      .cast<Map>()
      .where(
        (entry) =>
            entry['sourceType'] == 'saleReturn' ||
            entry['sourceType'] == 'purchaseReturn',
      )
      .toList();
  if (plan.creditNoteCount != 1 ||
      plan.debitNoteCount != 1 ||
      plan.creditAmount != 56 ||
      plan.debitAmount != 112 ||
      returns.length != 2 ||
      liveSale['returnedAmount'] != 56.0 ||
      livePurchase['returnedAmount'] != 112.0 ||
      liveSale['paid'] != 50.0 ||
      livePurchase['paid'] != 75.0 ||
      liveSale['status'] != 'Partial' ||
      livePurchase['status'] != 'Partial' ||
      customer['balance'] != 256.0 ||
      supplier['balance'] != -437.0 ||
      stock != 17.0 ||
      returnJournals.length != 2) {
    throw StateError('Credit/debit note replay did not post the live returns.');
  }
  if (returns.any(
        (entry) =>
            entry['sourceVoucherNumber'] == null ||
            entry['sourceImportBatchId'] == null ||
            entry['sourceXml'] == null,
      ) ||
      returnJournals.any((journal) => journal['sourceVoucherNumber'] == null) ||
      (data['legacyVoucherHistory'] as List).any(
        (row) =>
            row is Map &&
            (row['historyKind'] == 'Credit notes' ||
                row['historyKind'] == 'Debit notes'),
      )) {
    throw StateError('Return source provenance was not preserved cleanly.');
  }
  final returnReplay = (data['tallyReturnReplays'] as List).cast<Map>().single;
  final returnAudit = (data['audit'] as List)
      .whereType<Map>()
      .where(
        (event) =>
            event['action'] == 'Sales return recorded' ||
            event['action'] == 'Purchase return recorded',
      )
      .toList();
  if (returnAudit.length != 2 ||
      returnAudit.any((event) => event['at'] != returnReplay['replayedAt'])) {
    throw StateError('Return audit entries do not show the replay time.');
  }

  final repeated = prepareTallyReturnReplay(
    source: data,
    period: period,
    actor: 'Owner',
  );
  if (repeated.canReplay ||
      !repeated.blockers.any((issue) => issue.contains('already replayed'))) {
    throw StateError('Repeated return replay was not blocked.');
  }

  final missingReference = (jsonDecode(jsonEncode(settlementPlan.data)) as Map)
      .cast<String, dynamic>();
  final archivedCredit = (missingReference['legacyVoucherHistory'] as List)
      .cast<Map>()
      .singleWhere((row) => row['sourceVoucherNumber'] == 'CN-505');
  ((archivedCredit['sourceAllocations'] as List).single as Map)['reference'] =
      'UNKNOWN';
  final blockedReference = prepareTallyReturnReplay(
    source: missingReference,
    period: period,
    actor: 'Owner',
  );
  if (blockedReference.canReplay ||
      !blockedReference.blockers.any(
        (issue) => issue.contains('does not match a replayed invoice'),
      )) {
    throw StateError('An unresolved return reference was not blocked.');
  }

  final badTax = (jsonDecode(jsonEncode(settlementPlan.data)) as Map)
      .cast<String, dynamic>();
  final badTaxCredit = (badTax['legacyVoucherHistory'] as List)
      .cast<Map>()
      .singleWhere((row) => row['sourceVoucherNumber'] == 'CN-505');
  badTaxCredit['tax'] = 5.0;
  final blockedTax = prepareTallyReturnReplay(
    source: badTax,
    period: period,
    actor: 'Owner',
  );
  if (blockedTax.canReplay ||
      !blockedTax.blockers.any((issue) => issue.contains('tax total'))) {
    throw StateError('A return GST mismatch was not blocked.');
  }

  final laterMovement = (jsonDecode(jsonEncode(settlementPlan.data)) as Map)
      .cast<String, dynamic>();
  (laterMovement['stockMovements'] as List).add({
    'id': 'future-stock-event',
    'productId': 'widget-id',
    'type': 'Purchase',
    'quantity': 1.0,
    'date': '2026-07-20T00:00:00.000',
  });
  final blockedCost = prepareTallyReturnReplay(
    source: laterMovement,
    period: period,
    actor: 'Owner',
  );
  if (blockedCost.canReplay ||
      !blockedCost.blockers.any(
        (issue) => issue.contains('stock movement on or after its date'),
      )) {
    throw StateError('Weighted-average replay ignored later stock movements.');
  }

  print(
    'Verified Tally credit/debit note replay, same-contact invoice matching, exact quantities and GST totals, stock and balance changes, accounting/audit provenance, atomic preflight, weighted-average safeguards, and repeat-replay protection.',
  );
}

Map<String, dynamic> _invoice({
  required String number,
  required String date,
  required String contact,
  required double quantity,
  required double unitPrice,
  required double cgst,
  required double sgst,
  required double igst,
}) {
  final subtotal = quantity * unitPrice;
  final tax = cgst + sgst + igst;
  return {
    'sourceNumber': number,
    'sourceType': number.startsWith('S') ? 'Sales' : 'Purchase',
    'date': date,
    'contact': contact,
    'sourceTransport': 'XML',
    'sourceXml': '<VOUCHER>$number</VOUCHER>',
    'items': [
      {
        'product': 'Widget',
        'quantity': quantity,
        'unit': 'pcs',
        'unitPrice': unitPrice,
        'taxable': subtotal,
        'taxRate': 12.0,
        'tax': tax,
        'cgst': cgst,
        'sgst': sgst,
        'igst': igst,
        'amount': subtotal + tax,
      },
    ],
    'subtotal': subtotal,
    'tax': tax,
    'cgst': cgst,
    'sgst': sgst,
    'igst': igst,
    'amount': subtotal + tax,
  };
}

Map<String, dynamic> _note({
  required String number,
  required String type,
  required String date,
  required String contact,
  required String reference,
  required double quantity,
  required double unitPrice,
  required double cgst,
  required double sgst,
  required double igst,
}) {
  final subtotal = quantity * unitPrice;
  final tax = cgst + sgst + igst;
  return {
    'sourceNumber': number,
    'sourceType': type,
    'date': date,
    'contact': contact,
    'sourceTransport': 'XML',
    'sourceXml': '<VOUCHER>$number</VOUCHER>',
    'items': [
      {
        'product': 'Widget',
        'quantity': quantity,
        'unit': 'pcs',
        'unitPrice': unitPrice,
        'taxable': subtotal,
        'taxRate': 12.0,
        'tax': tax,
        'cgst': cgst,
        'sgst': sgst,
        'igst': igst,
        'amount': subtotal + tax,
      },
    ],
    'subtotal': subtotal,
    'tax': tax,
    'cgst': cgst,
    'sgst': sgst,
    'igst': igst,
    'amount': subtotal + tax,
    'otherCharges': 0.0,
    'billAllocations': [
      {
        'reference': reference,
        'billType': 'Agst Ref',
        'amount': subtotal + tax,
      },
    ],
  };
}

Map<String, dynamic> _import(
  Map<String, dynamic> data,
  String kind,
  List<Map<String, dynamic>> vouchers,
  double amount,
  String batchId,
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
    createId: () => batchId,
    sourceControlCheck: control,
  ).data;
}
