import 'package:startup_app/core/tally_voucher_import.dart';
import 'package:startup_app/core/accounting.dart';
import 'package:startup_app/core/financial_reports.dart';

void main() {
  const xml = '''
<ENVELOPE><BODY><DATA><TALLYMESSAGE>
  <VOUCHER>
    <DATE>20260701</DATE><VOUCHERTYPENAME>Sales</VOUCHERTYPENAME>
    <VOUCHERNUMBER>S-101</VOUCHERNUMBER><PARTYLEDGERNAME>Acme Retail</PARTYLEDGERNAME>
    <LEDGERENTRIES.LIST><LEDGERNAME>Acme Retail</LEDGERNAME><ISPARTYLEDGER>Yes</ISPARTYLEDGER><AMOUNT>-112</AMOUNT></LEDGERENTRIES.LIST>
    <LEDGERENTRIES.LIST><LEDGERNAME>Sales</LEDGERNAME><AMOUNT>100</AMOUNT>
      <INVENTORYALLOCATIONS.LIST><STOCKITEMNAME>Widget</STOCKITEMNAME><RATE>50.00/pcs</RATE><AMOUNT>100</AMOUNT><ACTUALQTY>2 pcs</ACTUALQTY><BILLEDQTY>2 pcs</BILLEDQTY></INVENTORYALLOCATIONS.LIST>
    </LEDGERENTRIES.LIST>
    <LEDGERENTRIES.LIST><LEDGERNAME>Output IGST</LEDGERNAME><AMOUNT>12</AMOUNT></LEDGERENTRIES.LIST>
  </VOUCHER>
  <VOUCHER>
    <DATE>20260702</DATE><VOUCHERTYPENAME>Purchase</VOUCHERTYPENAME>
    <VOUCHERNUMBER>P-204</VOUCHERNUMBER><PARTYLEDGERNAME>Acme Supply</PARTYLEDGERNAME>
    <ALLLEDGERENTRIES.LIST><LEDGERNAME>Acme Supply</LEDGERNAME><ISPARTYLEDGER>Yes</ISPARTYLEDGER><AMOUNT>224</AMOUNT></ALLLEDGERENTRIES.LIST>
    <ALLLEDGERENTRIES.LIST><LEDGERNAME>Input CGST</LEDGERNAME><AMOUNT>-12</AMOUNT></ALLLEDGERENTRIES.LIST>
    <ALLLEDGERENTRIES.LIST><LEDGERNAME>Input SGST</LEDGERNAME><AMOUNT>-12</AMOUNT></ALLLEDGERENTRIES.LIST>
    <ALLINVENTORYENTRIES.LIST><STOCKITEMNAME>Widget</STOCKITEMNAME><RATE>100/pcs</RATE><AMOUNT>200</AMOUNT><ACTUALQTY>2 pcs</ACTUALQTY></ALLINVENTORYENTRIES.LIST>
  </VOUCHER>
  <VOUCHER>
    <DATE>20260704</DATE><VOUCHERTYPENAME>Receipt</VOUCHERTYPENAME>
    <VOUCHERNUMBER>R-301</VOUCHERNUMBER><PARTYLEDGERNAME>Acme Retail</PARTYLEDGERNAME>
    <ALLLEDGERENTRIES.LIST><LEDGERNAME>Acme Retail</LEDGERNAME><ISPARTYLEDGER>Yes</ISPARTYLEDGER><AMOUNT>-50</AMOUNT><BILLALLOCATIONS.LIST><NAME>S-101</NAME><BILLTYPE>Agst Ref</BILLTYPE><AMOUNT>-50</AMOUNT></BILLALLOCATIONS.LIST></ALLLEDGERENTRIES.LIST>
    <ALLLEDGERENTRIES.LIST><LEDGERNAME>HDFC Bank</LEDGERNAME><AMOUNT>50</AMOUNT></ALLLEDGERENTRIES.LIST>
  </VOUCHER>
  <VOUCHER>
    <DATE>20260705</DATE><VOUCHERTYPENAME>Payment</VOUCHERTYPENAME>
    <VOUCHERNUMBER>PAY-302</VOUCHERNUMBER><PARTYLEDGERNAME>Acme Supply</PARTYLEDGERNAME>
    <ALLLEDGERENTRIES.LIST><LEDGERNAME>Acme Supply</LEDGERNAME><ISPARTYLEDGER>Yes</ISPARTYLEDGER><AMOUNT>75</AMOUNT><BILLALLOCATIONS.LIST><NAME>P-204</NAME><BILLTYPE>Agst Ref</BILLTYPE><AMOUNT>75</AMOUNT></BILLALLOCATIONS.LIST></ALLLEDGERENTRIES.LIST>
    <ALLLEDGERENTRIES.LIST><LEDGERNAME>Cash</LEDGERNAME><AMOUNT>-75</AMOUNT></ALLLEDGERENTRIES.LIST>
  </VOUCHER>
  <VOUCHER>
    <DATE>20260706</DATE><VOUCHERTYPENAME>Journal</VOUCHERTYPENAME>
    <VOUCHERNUMBER>J-303</VOUCHERNUMBER><NARRATION>Monthly rent adjustment</NARRATION>
    <ALLLEDGERENTRIES.LIST><LEDGERNAME>Rent</LEDGERNAME><ISDEEMEDPOSITIVE>Yes</ISDEEMEDPOSITIVE><AMOUNT>-25</AMOUNT></ALLLEDGERENTRIES.LIST>
    <ALLLEDGERENTRIES.LIST><LEDGERNAME>Cash</LEDGERNAME><ISDEEMEDPOSITIVE>No</ISDEEMEDPOSITIVE><AMOUNT>25</AMOUNT></ALLLEDGERENTRIES.LIST>
  </VOUCHER>
  <VOUCHER>
    <DATE>20260708</DATE><VOUCHERTYPENAME>Credit Note</VOUCHERTYPENAME>
    <VOUCHERNUMBER>CN-304</VOUCHERNUMBER><PARTYLEDGERNAME>Acme Retail</PARTYLEDGERNAME>
    <ALLLEDGERENTRIES.LIST><LEDGERNAME>Acme Retail</LEDGERNAME><ISPARTYLEDGER>Yes</ISPARTYLEDGER><AMOUNT>56</AMOUNT><BILLALLOCATIONS.LIST><NAME>S-101</NAME><BILLTYPE>Agst Ref</BILLTYPE><AMOUNT>56</AMOUNT></BILLALLOCATIONS.LIST></ALLLEDGERENTRIES.LIST>
    <ALLLEDGERENTRIES.LIST><LEDGERNAME>Output IGST</LEDGERNAME><AMOUNT>-6</AMOUNT></ALLLEDGERENTRIES.LIST>
    <ALLINVENTORYENTRIES.LIST><STOCKITEMNAME>Widget</STOCKITEMNAME><RATE>50/pcs</RATE><AMOUNT>50</AMOUNT><ACTUALQTY>1 pcs</ACTUALQTY></ALLINVENTORYENTRIES.LIST>
  </VOUCHER>
  <VOUCHER>
    <DATE>20260709</DATE><VOUCHERTYPENAME>Debit Note</VOUCHERTYPENAME>
    <VOUCHERNUMBER>DN-305</VOUCHERNUMBER><PARTYLEDGERNAME>Acme Supply</PARTYLEDGERNAME>
    <ALLLEDGERENTRIES.LIST><LEDGERNAME>Acme Supply</LEDGERNAME><ISPARTYLEDGER>Yes</ISPARTYLEDGER><AMOUNT>-112</AMOUNT><BILLALLOCATIONS.LIST><NAME>P-204</NAME><BILLTYPE>Agst Ref</BILLTYPE><AMOUNT>112</AMOUNT></BILLALLOCATIONS.LIST></ALLLEDGERENTRIES.LIST>
    <ALLLEDGERENTRIES.LIST><LEDGERNAME>Input CGST</LEDGERNAME><AMOUNT>-6</AMOUNT></ALLLEDGERENTRIES.LIST>
    <ALLLEDGERENTRIES.LIST><LEDGERNAME>Input SGST</LEDGERNAME><AMOUNT>-6</AMOUNT></ALLLEDGERENTRIES.LIST>
    <ALLINVENTORYENTRIES.LIST><STOCKITEMNAME>Widget</STOCKITEMNAME><RATE>100/pcs</RATE><AMOUNT>100</AMOUNT><ACTUALQTY>1 pcs</ACTUALQTY></ALLINVENTORYENTRIES.LIST>
  </VOUCHER>
  <VOUCHER>
    <DATE>20260710</DATE><VOUCHERTYPENAME>Stock Journal</VOUCHERTYPENAME>
    <VOUCHERNUMBER>SJ-306</VOUCHERNUMBER><NARRATION>Warehouse transfer</NARRATION>
    <ALLLEDGERENTRIES.LIST><LEDGERNAME>Inventory</LEDGERNAME><AMOUNT>0</AMOUNT></ALLLEDGERENTRIES.LIST>
    <ALLINVENTORYENTRIES.LIST><STOCKITEMNAME>Widget</STOCKITEMNAME><ACTUALQTY>2 pcs</ACTUALQTY><AMOUNT>100</AMOUNT></ALLINVENTORYENTRIES.LIST>
  </VOUCHER>
  <VOUCHER>
    <DATE>20260707</DATE><VOUCHERTYPENAME>Journal</VOUCHERTYPENAME>
    <VOUCHERNUMBER>J-INVALID</VOUCHERNUMBER>
    <ALLLEDGERENTRIES.LIST><LEDGERNAME>Rent</LEDGERNAME><ISDEEMEDPOSITIVE>Yes</ISDEEMEDPOSITIVE><AMOUNT>-25</AMOUNT></ALLLEDGERENTRIES.LIST>
    <ALLLEDGERENTRIES.LIST><LEDGERNAME>Cash</LEDGERNAME><ISDEEMEDPOSITIVE>No</ISDEEMEDPOSITIVE><AMOUNT>20</AMOUNT></ALLLEDGERENTRIES.LIST>
  </VOUCHER>
  <VOUCHER><DATE>20260703</DATE><VOUCHERTYPENAME>Sales</VOUCHERTYPENAME><VOUCHERNUMBER>CANCELLED</VOUCHERNUMBER><ISCANCELLED>Yes</ISCANCELLED></VOUCHER>
</TALLYMESSAGE></DATA></BODY></ENVELOPE>
''';

  final sales = parseTallyVouchers(xml, kind: 'Sales');
  final purchases = parseTallyVouchers(xml, kind: 'Purchases');
  final receipts = parseTallyVouchers(xml, kind: 'Receipts');
  final payments = parseTallyVouchers(xml, kind: 'Payments');
  final journals = parseTallyVouchers(xml, kind: 'Journals');
  final creditNotes = parseTallyVouchers(xml, kind: 'Credit notes');
  final debitNotes = parseTallyVouchers(xml, kind: 'Debit notes');
  final stockJournals = parseTallyVouchers(xml, kind: 'Stock Journal');
  final otherVouchers = parseTallyVouchers(xml, kind: 'Other vouchers');
  const diagnosticXml = '''
<ENVELOPE><BODY><DATA>
<TALLYMESSAGE><VOUCHER><VOUCHERTYPENAME>Sales</VOUCHERTYPENAME><DATE>not-a-date</DATE><VOUCHERNUMBER>BAD-DATE</VOUCHERNUMBER></VOUCHER></TALLYMESSAGE>
<TALLYMESSAGE><VOUCHER><VOUCHERTYPENAME>Sales</VOUCHERTYPENAME><DATE>20260701</DATE><PARTYLEDGERNAME>Customer</PARTYLEDGERNAME></VOUCHER></TALLYMESSAGE>
<TALLYMESSAGE><VOUCHER><VOUCHERTYPENAME>Sales</VOUCHERTYPENAME><DATE>20260701</DATE><VOUCHERNUMBER>NO-PARTY</VOUCHERNUMBER></VOUCHER></TALLYMESSAGE>
<TALLYMESSAGE><VOUCHER><VOUCHERTYPENAME>Sales</VOUCHERTYPENAME><DATE>20260701</DATE><VOUCHERNUMBER>NO-ITEMS</VOUCHERNUMBER><PARTYLEDGERNAME>Customer</PARTYLEDGERNAME></VOUCHER></TALLYMESSAGE>
<TALLYMESSAGE><VOUCHER><VOUCHERTYPENAME>Sales</VOUCHERTYPENAME><DATE>20260701</DATE><VOUCHERNUMBER>CANCELLED</VOUCHERNUMBER><ISCANCELLED>Yes</ISCANCELLED></VOUCHER></TALLYMESSAGE>
</DATA></BODY></ENVELOPE>
''';
  final diagnostics = parseTallyVouchersWithDiagnostics(
    diagnosticXml,
    kind: 'Sales',
  );
  if (diagnostics.sourceVoucherCount != 5 ||
      diagnostics.matchingVoucherCount != 5 ||
      diagnostics.vouchers.isNotEmpty ||
      diagnostics.cancelledVoucherCount != 1 ||
      diagnostics.missingDateCount != 1 ||
      diagnostics.missingNumberCount != 1 ||
      diagnostics.missingPartyCount != 1 ||
      diagnostics.missingInventoryCount != 1 ||
      diagnostics.rejectedVoucherCount != 4) {
    throw StateError('Tally XML parse omissions were not reported accurately.');
  }
  const invalidJournalXml = '''
<ENVELOPE><BODY><DATA><TALLYMESSAGE><VOUCHER>
<VOUCHERTYPENAME>Journal</VOUCHERTYPENAME><DATE>20260701</DATE><VOUCHERNUMBER>J-1</VOUCHERNUMBER>
</VOUCHER></TALLYMESSAGE></DATA></BODY></ENVELOPE>
''';
  final invalidJournal = parseTallyVouchersWithDiagnostics(
    invalidJournalXml,
    kind: 'Journals',
  );
  const invalidReceiptXml = '''
<ENVELOPE><BODY><DATA><TALLYMESSAGE><VOUCHER>
<VOUCHERTYPENAME>Receipt</VOUCHERTYPENAME><DATE>20260701</DATE><VOUCHERNUMBER>R-0</VOUCHERNUMBER><PARTYLEDGERNAME>Customer</PARTYLEDGERNAME><AMOUNT>0</AMOUNT>
</VOUCHER></TALLYMESSAGE></DATA></BODY></ENVELOPE>
''';
  final invalidReceipt = parseTallyVouchersWithDiagnostics(
    invalidReceiptXml,
    kind: 'Receipts',
  );
  if (invalidJournal.invalidJournalCount != 1 ||
      invalidReceipt.invalidPaymentCount != 1) {
    throw StateError('Tally invalid journal/payment rows were not reported.');
  }
  if (sales.length != 1 || purchases.length != 1) {
    throw StateError('Expected one active sale and one purchase voucher.');
  }
  if ('${sales.single['sourceXml']}'.isEmpty ||
      !'${journals.single['sourceXml']}'.contains('Monthly rent adjustment')) {
    throw StateError('Tally XML vouchers did not retain their source payload.');
  }
  if (sales.single['contact'] != 'Acme Retail' ||
      sales.single['sourceNumber'] != 'S-101' ||
      sales.single['amount'] != 112 ||
      sales.single['tax'] != 12 ||
      (sales.single['items'] as List).single['quantity'] != 2) {
    throw StateError('Sales voucher fields or tax were not parsed correctly.');
  }
  if (purchases.single['contact'] != 'Acme Supply' ||
      purchases.single['amount'] != 224 ||
      purchases.single['cgst'] != 12 ||
      purchases.single['sgst'] != 12) {
    throw StateError(
      'Purchase voucher fields or tax were not parsed correctly.',
    );
  }
  if (receipts.single['amount'] != 50 ||
      receipts.single['paymentMode'] != 'Bank' ||
      (receipts.single['billAllocations'] as List).single['reference'] !=
          'S-101' ||
      (receipts.single['billAllocations'] as List).single['billType'] !=
          'Agst Ref' ||
      payments.single['amount'] != 75 ||
      payments.single['paymentMode'] != 'Cash' ||
      (payments.single['billAllocations'] as List).single['reference'] !=
          'P-204') {
    throw StateError('Receipt or payment voucher fields were not parsed.');
  }
  final journalEntries = journals.single['entries'] as List;
  if (journalEntries.length != 2 ||
      journalEntries[0]['debit'] != 25 ||
      journalEntries[1]['credit'] != 25) {
    throw StateError('Tally journal debit/credit signs were not parsed.');
  }
  if (creditNotes.single['contact'] != 'Acme Retail' ||
      debitNotes.single['contact'] != 'Acme Supply' ||
      creditNotes.single['amount'] != 56 ||
      debitNotes.single['amount'] != 112 ||
      (creditNotes.single['billAllocations'] as List).single['reference'] !=
          'S-101' ||
      (debitNotes.single['billAllocations'] as List).single['reference'] !=
          'P-204' ||
      creditNotes.single['tax'] != 6 ||
      debitNotes.single['tax'] != 12) {
    throw StateError('Tally credit/debit note history was not parsed.');
  }
  if (stockJournals.length != 1 ||
      stockJournals.single['sourceType'] != 'Stock Journal' ||
      (stockJournals.single['inventoryEntries'] as List).single['stockItem'] !=
          'Widget' ||
      otherVouchers.isNotEmpty) {
    throw StateError('Stock Journals were not separated from other vouchers.');
  }
  final opening = <String, dynamic>{
    'products': [
      {'id': 'widget-id', 'name': 'Widget', 'stock': 17.0, 'cost': 70.0},
    ],
    'contacts': [
      {
        'id': 'customer-id',
        'name': 'Acme Retail',
        'type': 'Customer',
        'balance': 250.0,
      },
      {
        'id': 'supplier-id',
        'name': 'Acme Supply',
        'type': 'Supplier',
        'balance': -400.0,
      },
    ],
    'sales': <dynamic>[],
    'purchases': <dynamic>[],
    'stockMovements': <dynamic>[],
    'journals': <dynamic>[],
    'payments': <dynamic>[],
  };
  final salesAssessment = assessTallyVoucherImport(
    data: opening,
    vouchers: sales,
    kind: 'Sales',
  );
  if (salesAssessment.voucherCount != 1 ||
      salesAssessment.fromDate != '2026-07-01' ||
      salesAssessment.throughDate != '2026-07-01' ||
      salesAssessment.amountTotal != 112 ||
      salesAssessment.duplicateCount != 0 ||
      salesAssessment.unmatchedContactCount != 0 ||
      salesAssessment.unmatchedProductLineCount != 0 ||
      salesAssessment.coverageStatus != 'Source coverage is unverified') {
    throw StateError('Tally import coverage and mapping assessment was wrong.');
  }
  final matchedSourceControl = compareTallyVoucherSourceControl(
    vouchers: sales,
    importedAmount: salesAssessment.amountTotal,
    periodFrom: '2026-07-01',
    periodThrough: '2026-07-31',
    sourceVoucherCount: 1,
    sourceAmount: 112,
  );
  final mismatchedSourceControl = compareTallyVoucherSourceControl(
    vouchers: sales,
    importedAmount: salesAssessment.amountTotal,
    periodFrom: '2026-07-01',
    periodThrough: '2026-07-31',
    sourceVoucherCount: 2,
    sourceAmount: 113,
  );
  final rejectedSourceControl = compareTallyVoucherSourceControl(
    vouchers: sales,
    importedAmount: salesAssessment.amountTotal,
    periodFrom: '2026-07-01',
    periodThrough: '2026-07-31',
    sourceVoucherCount: 1,
    sourceAmount: 112,
    rejectedVoucherCount: 1,
  );
  final duplicateSourceControl = compareTallyVoucherSourceControl(
    vouchers: [sales.single, sales.single],
    importedAmount: 224,
    periodFrom: '2026-07-01',
    periodThrough: '2026-07-31',
    sourceVoucherCount: 2,
    sourceAmount: 224,
  );
  if (!matchedSourceControl.matches ||
      matchedSourceControl.status != 'matched' ||
      mismatchedSourceControl.matches ||
      mismatchedSourceControl.status != 'mismatch' ||
      rejectedSourceControl.matches ||
      rejectedSourceControl.rejectedVoucherCount != 1 ||
      duplicateSourceControl.matches ||
      duplicateSourceControl.duplicateSourceVoucherCount != 1 ||
      !'${matchedSourceControl.toJson()['meaning']}'.contains(
        'does not prove complete export coverage',
      )) {
    throw StateError(
      'Tally Day Book source controls were not assessed safely.',
    );
  }
  final zeroVoucherControl = compareTallyVoucherSourceControl(
    vouchers: const [],
    importedAmount: 0,
    periodFrom: '2026-07-01',
    periodThrough: '2026-07-31',
    sourceVoucherCount: 0,
    sourceAmount: 0,
  );
  final zeroVoucherBatch = mergeTallyVoucherHistory(
    opening,
    vouchers: const [],
    kind: 'Sales',
    actor: 'Owner',
    createId: () => 'zero-voucher-batch',
    sourceControlCheck: zeroVoucherControl,
  );
  final savedZeroBatch =
      (zeroVoucherBatch.data['tallyVoucherImportBatches'] as List).single
          as Map;
  if (!zeroVoucherControl.matches ||
      zeroVoucherBatch.imported != 0 ||
      (zeroVoucherBatch.data['sales'] as List).isNotEmpty ||
      savedZeroBatch['importedCount'] != 0 ||
      (savedZeroBatch['sourceControl'] as Map)['status'] != 'matched') {
    throw StateError(
      'A zero-voucher Tally control batch was not saved safely.',
    );
  }
  final zeroVoucherMismatch = compareTallyVoucherSourceControl(
    vouchers: const [],
    importedAmount: 0,
    periodFrom: '2026-07-01',
    periodThrough: '2026-07-31',
    sourceVoucherCount: 1,
    sourceAmount: 25,
  );
  final zeroVoucherMismatchBatch = mergeTallyVoucherHistory(
    opening,
    vouchers: const [],
    kind: 'Sales',
    actor: 'Owner',
    createId: () => 'zero-voucher-mismatch-batch',
    sourceControlCheck: zeroVoucherMismatch,
  );
  final savedZeroMismatch =
      (zeroVoucherMismatchBatch.data['tallyVoucherImportBatches'] as List)
              .single
          as Map;
  if (zeroVoucherMismatch.matches ||
      (savedZeroMismatch['sourceControl'] as Map)['status'] != 'mismatch') {
    throw StateError('A zero-voucher Tally control mismatch was not retained.');
  }
  final ambiguousProducts = <String, dynamic>{
    ...opening,
    'products': [
      ...(opening['products'] as List),
      {'id': 'widget-duplicate', 'name': 'Widget', 'stock': 0.0, 'cost': 0.0},
    ],
  };
  final ambiguousAssessment = assessTallyVoucherImport(
    data: ambiguousProducts,
    vouchers: sales,
    kind: 'Sales',
  );
  final ambiguousProductImport = mergeTallyVoucherHistory(
    ambiguousProducts,
    vouchers: sales,
    kind: 'Sales',
    actor: 'Owner',
    createId: () => 'ambiguous-product-import',
  );
  if (ambiguousAssessment.unmatchedProductLineCount != 1 ||
      (ambiguousProductImport.data['sales'] as List)
              .single['items'][0]['productId'] !=
          null) {
    throw StateError('An ambiguous Tally product name was linked arbitrarily.');
  }
  final withSale = mergeTallyVoucherHistory(
    opening,
    vouchers: sales,
    kind: 'Sales',
    actor: 'Owner',
    createId: () => 'legacy-sale-id',
    sourceControlCheck: matchedSourceControl,
  );
  final savedSourceControl =
      ((withSale.data['tallyVoucherImportBatches'] as List).single
              as Map)['sourceControl']
          as Map;
  final sourceControlExport = buildTallyVoucherImportControlExportRows(
    (withSale.data['tallyVoucherImportBatches'] as List)
        .whereType<Map>()
        .toList(),
  );
  if (savedSourceControl['status'] != 'matched' ||
      savedSourceControl['sourceVoucherCount'] != 1 ||
      savedSourceControl['sourceAmount'] != 112 ||
      sourceControlExport.length != 2 ||
      sourceControlExport[1][6] != 'matched') {
    throw StateError(
      'Tally source control history was not persisted/exported.',
    );
  }
  final withPurchase = mergeTallyVoucherHistory(
    withSale.data,
    vouchers: purchases,
    kind: 'Purchases',
    actor: 'Owner',
    createId: () => 'legacy-purchase-id',
  );
  final withReceipt = mergeTallyVoucherHistory(
    withPurchase.data,
    vouchers: receipts,
    kind: 'Receipts',
    actor: 'Owner',
    createId: () => 'legacy-receipt-id',
  );
  final withPayment = mergeTallyVoucherHistory(
    withReceipt.data,
    vouchers: payments,
    kind: 'Payments',
    actor: 'Owner',
    createId: () => 'legacy-payment-id',
  );
  final settledSale = (withReceipt.data['sales'] as List).single as Map;
  final settledReceipt = (withReceipt.data['payments'] as List).single as Map;
  final settledPurchase = (withPayment.data['purchases'] as List).single as Map;
  final settledSupplierPayment = (withPayment.data['payments'] as List)
      .cast<Map>()
      .singleWhere((payment) => payment['sourceVoucherNumber'] == 'PAY-302');
  if (settledSale['sourcePaid'] != 50 ||
      settledSale['paid'] != 0 ||
      settledReceipt['sourceAllocated'] != 50 ||
      settledReceipt['sourceUnallocated'] != 0 ||
      settledReceipt['sourceAllocationStatus'] !=
          'All source allocations linked' ||
      settledPurchase['sourcePaid'] != 75 ||
      settledPurchase['paid'] != 0 ||
      settledSupplierPayment['sourceAllocated'] != 75 ||
      settledSupplierPayment['sourceUnallocated'] != 0) {
    throw StateError(
      'Tally bill references did not reconcile only within source history.',
    );
  }
  final receiptAssessment = assessTallyVoucherImport(
    data: withSale.data,
    vouchers: receipts,
    kind: 'Receipts',
  );
  final duplicateAssessment = assessTallyVoucherImport(
    data: withSale.data,
    vouchers: sales,
    kind: 'Sales',
  );
  if (receiptAssessment.unresolvedBillReferenceCount != 0 ||
      duplicateAssessment.duplicateCount != 1 ||
      withSale.batchId != 'legacy-sale-id' ||
      (withSale.data['sales'] as List).single['sourceImportBatchId'] !=
          withSale.batchId) {
    throw StateError('Tally batch preview or source lineage was not retained.');
  }
  final paymentHistoryRows = buildTallyVoucherHistoryExportRowsForWorkspace(
    withPayment.data,
  );
  final receiptExport = paymentHistoryRows.singleWhere(
    (row) => row[2] == 'R-301',
  );
  if (!receiptExport[14].contains('S-101') ||
      receiptExport[15] != '50.0' ||
      receiptExport[16] != '0.0' ||
      receiptExport[17] != 'All source allocations linked' ||
      receiptExport[18] != withReceipt.batchId) {
    throw StateError(
      'Tally payment settlement references were omitted from history export.',
    );
  }
  final receiptImportedFirst = mergeTallyVoucherHistory(
    opening,
    vouchers: receipts,
    kind: 'Receipts',
    actor: 'Owner',
    createId: () => 'receipt-first-id',
  );
  final saleImportedAfterReceipt = mergeTallyVoucherHistory(
    receiptImportedFirst.data,
    vouchers: sales,
    kind: 'Sales',
    actor: 'Owner',
    createId: () => 'sale-after-receipt-id',
  );
  if ((saleImportedAfterReceipt.data['sales'] as List).single['sourcePaid'] !=
          50 ||
      (saleImportedAfterReceipt.data['payments'] as List)
              .single['sourceAllocationStatus'] !=
          'All source allocations linked') {
    throw StateError(
      'Tally payment references did not resolve when the invoice was imported later.',
    );
  }
  final onAccountXml = xml.replaceFirst(
    '<BILLTYPE>Agst Ref</BILLTYPE>',
    '<BILLTYPE>New Ref</BILLTYPE>',
  );
  final onAccountReceipt = mergeTallyVoucherHistory(
    withSale.data,
    vouchers: parseTallyVouchers(onAccountXml, kind: 'Receipts'),
    kind: 'Receipts',
    actor: 'Owner',
    createId: () => 'on-account-receipt-id',
  );
  final onAccountPayment =
      (onAccountReceipt.data['payments'] as List).single as Map;
  if (onAccountPayment['sourceAllocated'] != 0 ||
      onAccountPayment['sourceUnallocated'] != 50 ||
      onAccountPayment['sourceAllocationStatus'] !=
          'On account; not invoice-linked' ||
      (onAccountReceipt.data['sales'] as List).single['sourcePaid'] != 0) {
    throw StateError('Tally on-account receipts were linked to an invoice.');
  }
  final duplicateCustomerOpening = <String, dynamic>{
    ...opening,
    'contacts': [
      {
        'id': 'customer-duplicate-1',
        'name': 'Acme Retail',
        'type': 'Customer',
        'balance': 100,
      },
      {
        'id': 'customer-duplicate-2',
        'name': 'Acme Retail',
        'type': 'Customer',
        'balance': 200,
      },
      opening['contacts'][1],
    ],
  };
  final ambiguousSale = mergeTallyVoucherHistory(
    duplicateCustomerOpening,
    vouchers: sales,
    kind: 'Sales',
    actor: 'Owner',
    createId: () => 'ambiguous-sale-id',
  );
  final ambiguousReceipt = mergeTallyVoucherHistory(
    ambiguousSale.data,
    vouchers: receipts,
    kind: 'Receipts',
    actor: 'Owner',
    createId: () => 'ambiguous-receipt-id',
  );
  if ((ambiguousReceipt.data['sales'] as List).single['contactId'] != null ||
      (ambiguousReceipt.data['sales'] as List).single['sourcePaid'] != 0 ||
      (ambiguousReceipt.data['payments'] as List).single['contactId'] != null ||
      (ambiguousReceipt.data['payments'] as List).single['sourceUnallocated'] !=
          50) {
    throw StateError(
      'Ambiguous Tally contact names were silently assigned to a source invoice.',
    );
  }
  final withJournal = mergeTallyVoucherHistory(
    withPayment.data,
    vouchers: journals,
    kind: 'Journals',
    actor: 'Owner',
    createId: () => 'legacy-journal-id',
  );
  final withCreditNote = mergeTallyVoucherHistory(
    withJournal.data,
    vouchers: creditNotes,
    kind: 'Credit notes',
    actor: 'Owner',
    createId: () => 'legacy-credit-note-id',
  );
  final withDebitNote = mergeTallyVoucherHistory(
    withCreditNote.data,
    vouchers: debitNotes,
    kind: 'Debit notes',
    actor: 'Owner',
    createId: () => 'legacy-debit-note-id',
  );
  final withOtherVoucher = mergeTallyVoucherHistory(
    withDebitNote.data,
    vouchers: otherVouchers,
    kind: 'Other vouchers',
    actor: 'Owner',
    createId: () => 'legacy-other-voucher-id',
  );
  final withStockJournal = mergeTallyVoucherHistory(
    withOtherVoucher.data,
    vouchers: stockJournals,
    kind: 'Stock Journal',
    actor: 'Owner',
    createId: () => 'legacy-stock-journal-id',
  );
  final exportedHistory = buildTallyVoucherHistoryExportRows(
    (withStockJournal.data['legacyVoucherHistory'] as List).cast<Map>(),
  );
  final otherExport = exportedHistory.firstWhere((row) => row[2] == 'SJ-306');
  final journalExport = exportedHistory.firstWhere((row) => row[2] == 'J-303');
  if (otherExport[6] != 'XML' ||
      otherExport[7] != 'true' ||
      !otherExport[10].contains('Inventory') ||
      !otherExport[11].contains('Widget') ||
      otherExport[18] != withStockJournal.batchId ||
      journalExport[6] != 'XML' ||
      journalExport[7] != 'false' ||
      !journalExport[13].contains('Rent') ||
      !journalExport[13].contains('25')) {
    throw StateError('Tally history export dropped archived voucher details.');
  }
  final allImportedHistory = buildTallyVoucherHistoryExportRowsForWorkspace(
    withStockJournal.data,
  );
  final importedVoucherNumbers = allImportedHistory
      .skip(1)
      .map((row) => row[2])
      .toSet();
  final filteredHistory = buildTallyVoucherHistoryExportRowsForWorkspace(
    withStockJournal.data,
    from: DateTime(2026, 7, 4),
    through: DateTime(2026, 7, 4),
  );
  if (allImportedHistory.length != 9 ||
      !importedVoucherNumbers.containsAll([
        'S-101',
        'P-204',
        'R-301',
        'PAY-302',
        'J-303',
        'CN-304',
        'DN-305',
        'SJ-306',
      ]) ||
      filteredHistory.length != 2 ||
      filteredHistory[1][2] != 'R-301' ||
      !allImportedHistory
          .firstWhere((row) => row[2] == 'S-101')[8]
          .contains('<VOUCHER')) {
    throw StateError(
      'Combined Tally voucher history export omitted data or ignored date filters.',
    );
  }
  if (withSale.imported != 1 ||
      withSale.data['sales'][0]['profitabilityCostUnknown'] != true ||
      withSale.data['sales'][0]['items'][0]['profitabilityCostUnknown'] !=
          true ||
      withPurchase.imported != 1 ||
      withReceipt.imported != 1 ||
      withPayment.imported != 1 ||
      withJournal.imported != 1 ||
      withCreditNote.imported != 1 ||
      withDebitNote.imported != 1 ||
      withPurchase.data['products'][0]['stock'] != 17.0 ||
      withPurchase.data['contacts'][0]['balance'] != 250.0 ||
      withPurchase.data['contacts'][1]['balance'] != -400.0 ||
      (withPurchase.data['journals'] as List).isNotEmpty ||
      (withPurchase.data['stockMovements'] as List).isNotEmpty ||
      (withPurchase.data['payments'] as List).isNotEmpty ||
      withPayment.data['contacts'][0]['balance'] != 250.0 ||
      withPayment.data['contacts'][1]['balance'] != -400.0 ||
      (withPayment.data['journals'] as List).isNotEmpty ||
      (withPayment.data['stockMovements'] as List).isNotEmpty) {
    throw StateError(
      'Tally history import changed live opening balances or stock.',
    );
  }
  if ((withStockJournal.data['legacyVoucherHistory'] as List).length != 4 ||
      withStockJournal.data['legacyVoucherHistory'][0]['summaryOnly'] != true ||
      (withStockJournal.data['stockMovements'] as List).length !=
          (withDebitNote.data['stockMovements'] as List).length ||
      (withStockJournal.data['journals'] as List).length !=
          (withDebitNote.data['journals'] as List).length ||
      (withStockJournal.data['returns'] as List? ?? const []).isNotEmpty ||
      withStockJournal.data['products'][0]['stock'] != 17.0 ||
      withStockJournal.data['contacts'][0]['balance'] != 250.0 ||
      withStockJournal.data['contacts'][1]['balance'] != -400.0 ||
      (withDebitNote.data['returns'] as List? ?? const []).isNotEmpty ||
      (withDebitNote.data['sales'] as List).length != 1 ||
      (withDebitNote.data['purchases'] as List).length != 1 ||
      withDebitNote.data['products'][0]['stock'] != 17.0 ||
      withDebitNote.data['contacts'][0]['balance'] != 250.0 ||
      withDebitNote.data['contacts'][1]['balance'] != -400.0) {
    throw StateError('Historical Tally notes changed live stock or balances.');
  }
  final importedJournal = (withJournal.data['journals'] as List).single;
  final liveBalances = accountBalancesAsOf(
    withJournal.data,
    asOf: DateTime(2026, 7, 6),
  );
  if (importedJournal['legacyImported'] != true ||
      liveBalances['Cash'] != 0 ||
      chartOfAccounts(withJournal.data).containsKey('Rent') ||
      (profitAndLoss(
                withJournal.data,
                from: DateTime(2026, 7, 1),
                through: DateTime(2026, 7, 31),
              )['totalExpenses']
              as double) !=
          0 ||
      (cashMovement(
                withJournal.data,
                from: DateTime(2026, 7, 1),
                through: DateTime(2026, 7, 31),
              )['netMovement']
              as double) !=
          0) {
    throw StateError(
      'Historical journal import changed the live chart or financial reports.',
    );
  }
  final postedJournal = mergeTallyVoucherHistory(
    opening,
    vouchers: journals,
    kind: 'Journals',
    actor: 'Owner',
    createId: () => 'posted-journal',
    postJournals: true,
    journalAccountTypes: const {'Rent': 'Expense'},
  );
  final postedJournalRecord = (postedJournal.data['journals'] as List).single;
  final postedPnl = profitAndLoss(
    postedJournal.data,
    from: DateTime(2026, 7, 1),
    through: DateTime(2026, 7, 31),
  );
  if (postedJournal.imported != 1 ||
      postedJournal.skipped != 0 ||
      postedJournalRecord['legacyImported'] == true ||
      postedJournalRecord['importedPosted'] != true ||
      chartOfAccounts(postedJournal.data)['Rent'] != 'Expense' ||
      (postedJournal.data['legacyVoucherHistory'] as List).length != 1 ||
      postedPnl['totalExpenses'] != 25 ||
      postedJournal.data['products'][0]['stock'] != 17.0 ||
      postedJournal.data['contacts'][0]['balance'] != 250.0 ||
      postedJournal.data['contacts'][1]['balance'] != -400.0) {
    throw StateError(
      'Posting a balanced Tally journal did not update accounting safely.',
    );
  }
  final duplicatePostedJournal = mergeTallyVoucherHistory(
    postedJournal.data,
    vouchers: journals,
    kind: 'Journals',
    actor: 'Owner',
    createId: () => 'unused-posted-journal',
    postJournals: true,
  );
  if (duplicatePostedJournal.imported != 0 ||
      duplicatePostedJournal.skipped != 1 ||
      (duplicatePostedJournal.data['journals'] as List).length != 1 ||
      profitAndLoss(
            duplicatePostedJournal.data,
            from: DateTime(2026, 7, 1),
            through: DateTime(2026, 7, 31),
          )['totalExpenses'] !=
          25) {
    throw StateError('Reposting a Tally journal duplicated accounting impact.');
  }
  final promotedJournal = mergeTallyVoucherHistory(
    withJournal.data,
    vouchers: journals,
    kind: 'Journals',
    actor: 'Owner',
    createId: () => 'promoted-journal',
    postJournals: true,
    journalAccountTypes: const {'Rent': 'Expense'},
  );
  if (promotedJournal.imported != 1 ||
      (promotedJournal.data['journals'] as List).length != 1 ||
      (promotedJournal.data['journals'] as List).single['legacyImported'] ==
          true ||
      (promotedJournal.data['legacyVoucherHistory'] as List).length != 1) {
    throw StateError(
      'An archived Tally journal could not be promoted to a single posting.',
    );
  }
  final unclassifiedJournal = mergeTallyVoucherHistory(
    opening,
    vouchers: journals,
    kind: 'Journals',
    actor: 'Owner',
    createId: () => 'unclassified-journal',
    postJournals: true,
  );
  if (unclassifiedJournal.imported != 0 ||
      unclassifiedJournal.skipped != 1 ||
      (unclassifiedJournal.data['journals'] as List).isNotEmpty ||
      chartOfAccounts(unclassifiedJournal.data).containsKey('Rent')) {
    throw StateError(
      'A Tally journal with an unclassified account was posted or mutated the chart.',
    );
  }
  final importedSale = (withSale.data['sales'] as List).single;
  if (importedSale['contactId'] != 'customer-id' ||
      importedSale['items'][0]['productId'] != 'widget-id' ||
      importedSale['legacyImported'] != true ||
      importedSale['paid'] != 0) {
    throw StateError('Historical voucher mapping or settlement marker failed.');
  }
  final duplicateImport = mergeTallyVoucherHistory(
    withSale.data,
    vouchers: sales,
    kind: 'Sales',
    actor: 'Owner',
    createId: () => 'unused',
  );
  if (duplicateImport.imported != 0 || duplicateImport.skipped != 1) {
    throw StateError('Reimporting Tally vouchers was not idempotent.');
  }
  final duplicateReceipt = mergeTallyVoucherHistory(
    withReceipt.data,
    vouchers: receipts,
    kind: 'Receipts',
    actor: 'Owner',
    createId: () => 'unused-payment',
  );
  if (duplicateReceipt.imported != 0 ||
      duplicateReceipt.skipped != 1 ||
      (duplicateReceipt.data['sales'] as List).single['sourcePaid'] != 50 ||
      (duplicateReceipt.data['payments'] as List).single['sourceUnallocated'] !=
          0) {
    throw StateError('Reimporting Tally receipts was not idempotent.');
  }
  final duplicateJournal = mergeTallyVoucherHistory(
    withJournal.data,
    vouchers: journals,
    kind: 'Journals',
    actor: 'Owner',
    createId: () => 'unused-journal',
  );
  if (duplicateJournal.imported != 0 ||
      duplicateJournal.skipped != 1 ||
      (duplicateJournal.data['legacyVoucherHistory'] as List).length !=
          (withJournal.data['legacyVoucherHistory'] as List).length) {
    throw StateError('Reimporting Tally journals was not idempotent.');
  }
  final duplicateNote = mergeTallyVoucherHistory(
    withDebitNote.data,
    vouchers: creditNotes,
    kind: 'Credit notes',
    actor: 'Owner',
    createId: () => 'unused-note',
  );
  if (duplicateNote.imported != 0 || duplicateNote.skipped != 1) {
    throw StateError('Reimporting Tally notes was not idempotent.');
  }
  print(
    'Verified Tally sales, purchases, receipts, payments, journals, credit/debit notes, Stock Journals, and other voucher history with safe balance handling and duplicate protection.',
  );
}
