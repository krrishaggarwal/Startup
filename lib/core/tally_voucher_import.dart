import 'dart:convert';

import 'package:xml/xml.dart';

import 'accounting.dart';

/// Parses supported vouchers from a Tally XML Day Book export. It returns
/// history only; balances and stock are not replayed over opening masters.
List<Map<String, dynamic>> parseTallyVouchers(
  String source, {
  required String kind,
}) => parseTallyVouchersWithDiagnostics(source, kind: kind).vouchers;

class TallyVoucherParseResult {
  const TallyVoucherParseResult({
    required this.vouchers,
    required this.sourceVoucherCount,
    required this.matchingVoucherCount,
    required this.cancelledVoucherCount,
    required this.missingDateCount,
    required this.missingNumberCount,
    required this.missingPartyCount,
    required this.invalidJournalCount,
    required this.invalidPaymentCount,
    required this.missingInventoryCount,
    required this.skippedInventoryLineCount,
  });

  final List<Map<String, dynamic>> vouchers;
  final int sourceVoucherCount;
  final int matchingVoucherCount;
  final int cancelledVoucherCount;
  final int missingDateCount;
  final int missingNumberCount;
  final int missingPartyCount;
  final int invalidJournalCount;
  final int invalidPaymentCount;
  final int missingInventoryCount;
  final int skippedInventoryLineCount;

  int get rejectedVoucherCount =>
      missingDateCount +
      missingNumberCount +
      missingPartyCount +
      invalidJournalCount +
      invalidPaymentCount +
      missingInventoryCount;

  int get ignoredVoucherCount => sourceVoucherCount - matchingVoucherCount;
}

/// Parses Tally vouchers while retaining counts for source rows that cannot be
/// imported, so the preview can report omissions instead of implying a full
/// import from a partial parse.
TallyVoucherParseResult parseTallyVouchersWithDiagnostics(
  String source, {
  required String kind,
}) {
  if (!const {
    'Sales',
    'Purchases',
    'Receipts',
    'Payments',
    'Journals',
    'Credit notes',
    'Debit notes',
    'Physical Stock',
    'Stock Journal',
    'Other vouchers',
  }.contains(kind)) {
    throw const FormatException('Choose a supported Tally voucher type.');
  }
  final document = XmlDocument.parse(source);
  final records = <Map<String, dynamic>>[];
  var sourceVoucherCount = 0;
  var matchingVoucherCount = 0;
  var cancelledVoucherCount = 0;
  var missingDateCount = 0;
  var missingNumberCount = 0;
  var missingPartyCount = 0;
  var invalidJournalCount = 0;
  var invalidPaymentCount = 0;
  var missingInventoryCount = 0;
  var skippedInventoryLineCount = 0;
  for (final voucher in document.descendants.whereType<XmlElement>().where(
    (element) => element.name.local.toUpperCase() == 'VOUCHER',
  )) {
    sourceVoucherCount++;
    final voucherType = _childText(voucher, 'VOUCHERTYPENAME').toLowerCase();
    final knownVoucherType =
        const {
          'sale',
          'sales',
          'purchase',
          'purchases',
          'receipt',
          'receipts',
          'payment',
          'payments',
        }.contains(voucherType) ||
        const {'journal', 'journals'}.contains(voucherType) ||
        voucherType.contains('credit note') ||
        voucherType.contains('debit note') ||
        voucherType == 'physical stock' ||
        voucherType == 'stock journal';
    final matches = switch (kind) {
      'Sales' => voucherType == 'sale' || voucherType == 'sales',
      'Purchases' => voucherType == 'purchase' || voucherType == 'purchases',
      'Receipts' => voucherType == 'receipt' || voucherType == 'receipts',
      'Payments' => voucherType == 'payment' || voucherType == 'payments',
      'Journals' => const {'journal', 'journals'}.contains(voucherType),
      'Credit notes' => voucherType.contains('credit note'),
      'Debit notes' => voucherType.contains('debit note'),
      'Physical Stock' => voucherType == 'physical stock',
      'Stock Journal' => voucherType == 'stock journal',
      'Other vouchers' => voucherType.isNotEmpty && !knownVoucherType,
      _ => false,
    };
    if (!matches) continue;
    matchingVoucherCount++;
    if (_isTrue(_childText(voucher, 'ISCANCELLED')) ||
        _isTrue(_childText(voucher, 'ISDELETED'))) {
      cancelledVoucherCount++;
      continue;
    }

    final date = _tallyDate(_childText(voucher, 'DATE'));
    final number = _childText(
      voucher,
      'VOUCHERNUMBER',
    ).ifEmpty(_childText(voucher, 'MASTERID'));
    if (date == null) {
      missingDateCount++;
      continue;
    }
    if (number.isEmpty) {
      missingNumberCount++;
      continue;
    }

    final ledgerEntries = voucher.children
        .whereType<XmlElement>()
        .where(
          (element) => const {
            'ALLLEDGERENTRIES.LIST',
            'LEDGERENTRIES.LIST',
          }.contains(element.name.local.toUpperCase()),
        )
        .toList();
    final partyEntry = ledgerEntries.where((entry) {
      return _isTrue(_childText(entry, 'ISPARTYLEDGER'));
    }).firstOrNull;
    final party = _childText(
      voucher,
      'PARTYLEDGERNAME',
    ).ifEmpty(partyEntry == null ? '' : _childText(partyEntry, 'LEDGERNAME'));
    if (kind == 'Other vouchers' ||
        kind == 'Physical Stock' ||
        kind == 'Stock Journal') {
      final voucherType = _childText(voucher, 'VOUCHERTYPENAME');
      final isPhysicalStock = kind == 'Physical Stock';
      final isStockJournal = kind == 'Stock Journal';
      final inventoryElements = voucher.children
          .whereType<XmlElement>()
          .where(
            (element) => const {
              'ALLINVENTORYENTRIES.LIST',
              'INVENTORYENTRIES.LIST',
              'INVENTORYENTRIESIN.LIST',
              'INVENTORYENTRIESOUT.LIST',
            }.contains(element.name.local.toUpperCase()),
          )
          .toList();
      var unusableInventoryLineCount = 0;
      final inventory = inventoryElements.map((item) {
        final stockItem = _childText(item, 'STOCKITEMNAME');
        final actualQuantity = _childText(item, 'ACTUALQTY');
        final batchAllocations = item.children
            .whereType<XmlElement>()
            .where(
              (child) =>
                  child.name.local.toUpperCase() == 'BATCHALLOCATIONS.LIST',
            )
            .toList();
        if (stockItem.isEmpty ||
            ((isPhysicalStock || isStockJournal) &&
                actualQuantity.trim().isEmpty)) {
          unusableInventoryLineCount++;
        }
        final itemTag = item.name.local.toUpperCase();
        return <String, dynamic>{
          'stockItem': stockItem,
          'actualQuantity': actualQuantity,
          'billedQuantity': _childText(item, 'BILLEDQTY'),
          'rate': _childText(item, 'RATE'),
          'amount': _childText(item, 'AMOUNT'),
          'isDeemedPositive': _childText(item, 'ISDEEMEDPOSITIVE'),
          'godownName': _firstDescendantText(item, 'GODOWNNAME'),
          'destinationGodownName': _firstDescendantText(
            item,
            'DESTINATIONGODOWNNAME',
          ),
          'batchName': _firstDescendantText(item, 'BATCHNAME'),
          'batchAllocationCount': batchAllocations.length,
          'entryDirection': itemTag.contains('ENTRIESIN.')
              ? 'IN'
              : itemTag.contains('ENTRIESOUT.')
              ? 'OUT'
              : '',
          'hasAdditionalCosts': item.descendants.whereType<XmlElement>().any(
            (child) =>
                child.name.local.toUpperCase().contains('ADDITIONALCOST'),
          ),
        };
      }).toList();
      if (isPhysicalStock || isStockJournal) {
        if (inventory.isEmpty) missingInventoryCount++;
        skippedInventoryLineCount += unusableInventoryLineCount;
      }
      final ledgerAmount = ledgerEntries
          .map((entry) => _number(_childText(entry, 'AMOUNT')).abs())
          .fold<double>(
            0,
            (largest, value) => value > largest ? value : largest,
          );
      final inventoryValue = inventory.fold<double>(
        0,
        (sum, entry) => sum + _number('${entry['amount']}').abs(),
      );
      records.add({
        'sourceNumber': number,
        'sourceType': voucherType,
        'date': date,
        'sourceTransport': 'XML',
        'sourceXml': voucher.toXmlString(),
        'contact': party,
        'amount': (isPhysicalStock || isStockJournal) && inventoryValue > 0
            ? _money(inventoryValue)
            : ledgerAmount,
        'reference': _childText(voucher, 'REFERENCE'),
        'narration': _childText(voucher, 'NARRATION'),
        'ledgerEntries': ledgerEntries
            .map(
              (entry) => <String, dynamic>{
                'ledger': _childText(entry, 'LEDGERNAME'),
                'amount': _childText(entry, 'AMOUNT'),
                'isPartyLedger': _childText(entry, 'ISPARTYLEDGER'),
              },
            )
            .toList(),
        'inventoryEntries': inventory,
        if (isPhysicalStock || isStockJournal) ...{
          'inventoryEntryCount': inventoryElements.length,
          'unusableInventoryLineCount': unusableInventoryLineCount,
        },
      });
      continue;
    }
    if (kind == 'Journals') {
      final entries = <Map<String, dynamic>>[];
      var debits = 0.0;
      var credits = 0.0;
      for (final entry in ledgerEntries) {
        final account = _childText(entry, 'LEDGERNAME');
        final amount = _number(_childText(entry, 'AMOUNT'));
        if (account.isEmpty || amount == 0) continue;
        final deemedPositive = _childText(
          entry,
          'ISDEEMEDPOSITIVE',
        ).toLowerCase();
        final isDebit = deemedPositive == 'yes'
            ? true
            : deemedPositive == 'no'
            ? false
            : amount < 0;
        final debit = isDebit ? amount.abs() : 0.0;
        final credit = isDebit ? 0.0 : amount.abs();
        debits += debit;
        credits += credit;
        entries.add({
          'account': account,
          'debit': _money(debit),
          'credit': _money(credit),
        });
      }
      if (entries.length < 2 || (debits - credits).abs() > 0.01) {
        invalidJournalCount++;
        continue;
      }
      records.add({
        'sourceNumber': number,
        'sourceType': _childText(voucher, 'VOUCHERTYPENAME'),
        'date': date,
        'sourceTransport': 'XML',
        'sourceXml': voucher.toXmlString(),
        'entries': entries,
        'narration': _childText(voucher, 'NARRATION'),
      });
      continue;
    }
    if (party.isEmpty) {
      missingPartyCount++;
      continue;
    }

    if (kind == 'Receipts' || kind == 'Payments') {
      final amount = partyEntry == null
          ? _number(_childText(voucher, 'AMOUNT')).abs()
          : _number(_childText(partyEntry, 'AMOUNT')).abs();
      if (amount <= 0) {
        invalidPaymentCount++;
        continue;
      }
      final billAllocations = _tallyBillAllocations(partyEntry);
      final counterpart = ledgerEntries
          .where((entry) => entry != partyEntry)
          .map((entry) => _childText(entry, 'LEDGERNAME'))
          .where((name) => name.isNotEmpty)
          .firstOrNull;
      records.add({
        'sourceNumber': number,
        'sourceType': _childText(voucher, 'VOUCHERTYPENAME'),
        'date': date,
        'sourceTransport': 'XML',
        'sourceXml': voucher.toXmlString(),
        'contact': party,
        'amount': _money(amount),
        'paymentMode': _paymentMode(counterpart ?? ''),
        'reference': _childText(voucher, 'REFERENCE'),
        'narration': _childText(voucher, 'NARRATION'),
        'billAllocations': billAllocations,
      });
      continue;
    }

    var inventoryEntries = voucher.children
        .whereType<XmlElement>()
        .where(
          (element) =>
              element.name.local.toUpperCase() == 'ALLINVENTORYENTRIES.LIST',
        )
        .toList();
    if (inventoryEntries.isEmpty) {
      inventoryEntries = ledgerEntries
          .expand((entry) => entry.children.whereType<XmlElement>())
          .where(
            (entry) =>
                entry.name.local.toUpperCase() == 'INVENTORYALLOCATIONS.LIST',
          )
          .toList();
    }
    final lines = <Map<String, dynamic>>[];
    for (final item in inventoryEntries) {
      final product = _childText(item, 'STOCKITEMNAME');
      if (product.isEmpty) {
        skippedInventoryLineCount++;
        continue;
      }
      final quantity = _quantity(
        _childText(item, 'BILLEDQTY').ifEmpty(_childText(item, 'ACTUALQTY')),
      );
      if (quantity <= 0) {
        skippedInventoryLineCount++;
        continue;
      }
      final amount = _number(_childText(item, 'AMOUNT')).abs();
      final rate = _number(_childText(item, 'RATE')).abs();
      final taxable = amount > 0 ? amount : rate * quantity;
      if (taxable <= 0) {
        skippedInventoryLineCount++;
        continue;
      }
      lines.add({
        'product': product,
        'quantity': quantity,
        'taxable': _money(taxable),
        'unitPrice': _money(taxable / quantity),
        'unit': _unit(_childText(item, 'BILLEDQTY'))
            .ifEmpty(_unit(_childText(item, 'ACTUALQTY'))),
      });
    }
    if (lines.isEmpty) {
      missingInventoryCount++;
      continue;
    }

    final subtotal = lines.fold<double>(
      0,
      (sum, line) => sum + (line['taxable'] as double),
    );
    final partyAmount = partyEntry == null
        ? 0.0
        : _number(_childText(partyEntry, 'AMOUNT')).abs();
    final taxEntries = ledgerEntries.where((entry) {
      final ledger = _childText(entry, 'LEDGERNAME').toLowerCase();
      return ledger.contains('gst') ||
          ledger.contains('cgst') ||
          ledger.contains('sgst') ||
          ledger.contains('igst');
    });
    var cgst = 0.0;
    var sgst = 0.0;
    var igst = 0.0;
    var otherTax = 0.0;
    for (final entry in taxEntries) {
      final ledger = _childText(entry, 'LEDGERNAME').toLowerCase();
      final amount = _number(_childText(entry, 'AMOUNT')).abs();
      if (ledger.contains('cgst')) {
        cgst += amount;
      } else if (ledger.contains('sgst')) {
        sgst += amount;
      } else if (ledger.contains('igst')) {
        igst += amount;
      } else {
        otherTax += amount;
      }
    }
    final tax = _money(cgst + sgst + igst + otherTax);
    final amount = _money(partyAmount > 0 ? partyAmount : subtotal + tax);
    final normalizedSubtotal = _money(subtotal);
    final linesWithTax = lines.map((line) {
      final lineTax = normalizedSubtotal <= 0
          ? 0.0
          : _money(tax * (line['taxable'] as double) / normalizedSubtotal);
      final taxRate = (line['taxable'] as double) <= 0
          ? 0.0
          : _money(lineTax * 100 / (line['taxable'] as double));
      return {
        ...line,
        'taxRate': taxRate,
        'tax': lineTax,
        'cgst': normalizedSubtotal <= 0
            ? 0.0
            : _money(cgst * (line['taxable'] as double) / normalizedSubtotal),
        'sgst': normalizedSubtotal <= 0
            ? 0.0
            : _money(sgst * (line['taxable'] as double) / normalizedSubtotal),
        'igst': normalizedSubtotal <= 0
            ? 0.0
            : _money(igst * (line['taxable'] as double) / normalizedSubtotal),
        'taxType': 'Unclassified',
        'amount': _money((line['taxable'] as double) + lineTax),
      };
    }).toList();
    records.add({
      'sourceNumber': number,
      'sourceType': _childText(voucher, 'VOUCHERTYPENAME'),
      'date': date,
      'sourceTransport': 'XML',
      'sourceXml': voucher.toXmlString(),
      'contact': party,
      'items': linesWithTax,
      'subtotal': normalizedSubtotal,
      'tax': tax,
      'cgst': _money(cgst),
      'sgst': _money(sgst),
      'igst': _money(igst),
      'amount': amount,
      'otherCharges': _money(amount - normalizedSubtotal - tax),
      'narration': _childText(voucher, 'NARRATION'),
      if (kind == 'Credit notes' || kind == 'Debit notes')
        'billAllocations': _tallyBillAllocations(partyEntry),
    });
  }
  return TallyVoucherParseResult(
    vouchers: records,
    sourceVoucherCount: sourceVoucherCount,
    matchingVoucherCount: matchingVoucherCount,
    cancelledVoucherCount: cancelledVoucherCount,
    missingDateCount: missingDateCount,
    missingNumberCount: missingNumberCount,
    missingPartyCount: missingPartyCount,
    invalidJournalCount: invalidJournalCount,
    invalidPaymentCount: invalidPaymentCount,
    missingInventoryCount: missingInventoryCount,
    skippedInventoryLineCount: skippedInventoryLineCount,
  );
}

class TallyVoucherImportResult {
  const TallyVoucherImportResult({
    required this.data,
    required this.imported,
    required this.skipped,
    required this.batchId,
  });

  final Map<String, dynamic> data;
  final int imported;
  final int skipped;
  final String batchId;
}

class TallyVoucherImportAssessment {
  const TallyVoucherImportAssessment({
    required this.voucherCount,
    required this.duplicateCount,
    required this.fromDate,
    required this.throughDate,
    required this.amountTotal,
    required this.unmatchedContactCount,
    required this.unmatchedProductLineCount,
    required this.unresolvedBillReferenceCount,
  });

  final int voucherCount;
  final int duplicateCount;
  final String? fromDate;
  final String? throughDate;
  final double amountTotal;
  final int unmatchedContactCount;
  final int unmatchedProductLineCount;
  final int unresolvedBillReferenceCount;

  /// The XML itself has no reliable export-period manifest or control total.
  String get coverageStatus => 'Source coverage is unverified';
}

/// A user-entered comparison against Tally's Day Book control totals.
/// Matching these totals is useful audit evidence, but it cannot prove that
/// the XML export is complete or that opening balances are aligned.
class TallyVoucherSourceControlCheck {
  const TallyVoucherSourceControlCheck({
    required this.status,
    this.periodFrom,
    this.periodThrough,
    this.sourceVoucherCount,
    this.sourceAmount,
    this.importedVoucherCount,
    this.importedAmount,
    this.periodValid = false,
    this.voucherCountMatches = false,
    this.amountMatches = false,
    this.outOfRangeVoucherCount = 0,
    this.rejectedVoucherCount = 0,
    this.unusableInventoryLineCount = 0,
    this.duplicateSourceVoucherCount = 0,
  });

  final String status;
  final String? periodFrom;
  final String? periodThrough;
  final int? sourceVoucherCount;
  final double? sourceAmount;
  final int? importedVoucherCount;
  final double? importedAmount;
  final bool periodValid;
  final bool voucherCountMatches;
  final bool amountMatches;
  final int outOfRangeVoucherCount;
  final int rejectedVoucherCount;
  final int unusableInventoryLineCount;
  final int duplicateSourceVoucherCount;

  bool get matches =>
      status == 'matched' &&
      periodValid &&
      voucherCountMatches &&
      amountMatches &&
      outOfRangeVoucherCount == 0 &&
      rejectedVoucherCount == 0 &&
      unusableInventoryLineCount == 0 &&
      duplicateSourceVoucherCount == 0;

  factory TallyVoucherSourceControlCheck.notProvided() =>
      const TallyVoucherSourceControlCheck(status: 'not supplied');

  Map<String, dynamic> toJson() => {
    'status': status,
    'periodFrom': periodFrom,
    'periodThrough': periodThrough,
    'sourceVoucherCount': sourceVoucherCount,
    'sourceAmount': sourceAmount,
    'importedVoucherCount': importedVoucherCount,
    'importedAmount': importedAmount,
    'periodValid': periodValid,
    'voucherCountMatches': voucherCountMatches,
    'amountMatches': amountMatches,
    'outOfRangeVoucherCount': outOfRangeVoucherCount,
    'rejectedVoucherCount': rejectedVoucherCount,
    'unusableInventoryLineCount': unusableInventoryLineCount,
    'duplicateSourceVoucherCount': duplicateSourceVoucherCount,
    'meaning': 'A match compares user-entered Day Book controls only. It does not prove complete export coverage or aligned opening balances and does not authorize replay.',
  };
}

TallyVoucherSourceControlCheck compareTallyVoucherSourceControl({
  required List<Map<String, dynamic>> vouchers,
  required double importedAmount,
  required String periodFrom,
  required String periodThrough,
  required int sourceVoucherCount,
  required double sourceAmount,
  int rejectedVoucherCount = 0,
  int unusableInventoryLineCount = 0,
}) {
  bool validDay(String value) {
    if (!RegExp(r'^\d{4}-\d{2}-\d{2}$').hasMatch(value)) return false;
    final parsed = DateTime.tryParse(value);
    return parsed != null && parsed.toIso8601String().substring(0, 10) == value;
  }

  final periodValid =
      validDay(periodFrom) &&
      validDay(periodThrough) &&
      periodFrom.compareTo(periodThrough) <= 0;
  final outOfRange = periodValid
      ? vouchers.where((voucher) {
          final date = '${voucher['date'] ?? ''}'.split('T').first;
          return !validDay(date) ||
              date.compareTo(periodFrom) < 0 ||
              date.compareTo(periodThrough) > 0;
        }).length
      : vouchers.length;
  final sourceIdentities = <String>{};
  var duplicateSourceVoucherCount = 0;
  for (final voucher in vouchers) {
    final identity = [
      '${voucher['sourceType'] ?? ''}'.trim().toLowerCase(),
      '${voucher['sourceNumber'] ?? ''}'.trim().toLowerCase(),
      '${voucher['date'] ?? ''}'.split('T').first,
    ].join('|');
    if (!sourceIdentities.add(identity)) duplicateSourceVoucherCount++;
  }
  final countMatches =
      sourceVoucherCount >= 0 && sourceVoucherCount == vouchers.length;
  final amountMatches =
      sourceAmount.isFinite &&
      sourceAmount >= 0 &&
      importedAmount.isFinite &&
      importedAmount >= 0 &&
      (sourceAmount - importedAmount).abs() <= 0.01;
  final matches =
      periodValid &&
      countMatches &&
      amountMatches &&
      outOfRange == 0 &&
      rejectedVoucherCount == 0 &&
      unusableInventoryLineCount == 0 &&
      duplicateSourceVoucherCount == 0;
  return TallyVoucherSourceControlCheck(
    status: matches ? 'matched' : 'mismatch',
    periodFrom: periodFrom,
    periodThrough: periodThrough,
    sourceVoucherCount: sourceVoucherCount,
    sourceAmount: sourceAmount,
    importedVoucherCount: vouchers.length,
    importedAmount: importedAmount,
    periodValid: periodValid,
    voucherCountMatches: countMatches,
    amountMatches: amountMatches,
    outOfRangeVoucherCount: outOfRange,
    rejectedVoucherCount: rejectedVoucherCount,
    unusableInventoryLineCount: unusableInventoryLineCount,
    duplicateSourceVoucherCount: duplicateSourceVoucherCount,
  );
}

/// Summarizes a Tally XML import before the user confirms it. This checks the
/// current contact/product matches and duplicates without changing the source
/// workspace. The observed span and amount are comparison aids, not proof that
/// the XML contains every voucher from the selected Tally period.
TallyVoucherImportAssessment assessTallyVoucherImport({
  required Map<String, dynamic> data,
  required List<Map<String, dynamic>> vouchers,
  required String kind,
  bool postJournals = false,
}) {
  final targetKey = _tallyTargetKey(kind);
  final target = (data[targetKey] as List? ?? const [])
      .whereType<Map>()
      .toList();
  final contacts = (data['contacts'] as List? ?? const [])
      .whereType<Map>()
      .toList();
  final products = (data['products'] as List? ?? const [])
      .whereType<Map>()
      .toList();
  final isJournal = kind == 'Journals';
  final isPayment = kind == 'Receipts' || kind == 'Payments';
  final expectedContactType = switch (kind) {
    'Sales' || 'Receipts' || 'Credit notes' => 'Customer',
    'Purchases' || 'Payments' || 'Debit notes' => 'Supplier',
    _ => null,
  };
  var duplicates = 0;
  var unmatchedContacts = 0;
  var unmatchedProductLines = 0;
  var unresolvedBillReferences = 0;
  var amountTotal = 0.0;
  final dates = <String>[];

  for (final voucher in vouchers) {
    final date = '${voucher['date'] ?? ''}';
    final existing = target.where(
      (record) => _sameTallyVoucher(record, voucher),
    );
    final archivedJournalCanBePosted =
        isJournal &&
        postJournals &&
        existing.any((record) => record['legacyImported'] == true);
    if (existing.isNotEmpty && !archivedJournalCanBePosted) duplicates++;
    if (date.isNotEmpty) dates.add(date.split('T').first);

    final amount = _number('${voucher['amount'] ?? 0}');
    if (amount.isFinite && amount > 0) {
      amountTotal += amount;
    } else if (isJournal) {
      final entries = (voucher['entries'] as List? ?? const [])
          .whereType<Map>();
      var debits = 0.0;
      var credits = 0.0;
      for (final entry in entries) {
        debits += _number('${entry['debit'] ?? 0}');
        credits += _number('${entry['credit'] ?? 0}');
      }
      amountTotal += debits > credits ? debits : credits;
    }

    if (expectedContactType != null) {
      final contactName = '${voucher['contact'] ?? ''}'.trim().toLowerCase();
      final matches = contacts.where(
        (contact) =>
            '${contact['name']}'.trim().toLowerCase() == contactName &&
            contact['type'] == expectedContactType,
      );
      if (contactName.isEmpty || matches.length != 1) unmatchedContacts++;
    }

    if (const {
      'Sales',
      'Purchases',
      'Credit notes',
      'Debit notes',
    }.contains(kind)) {
      for (final line
          in (voucher['items'] as List? ?? const []).whereType<Map>()) {
        final productName = '${line['product'] ?? ''}'.trim().toLowerCase();
        final matches = products.where(
          (product) => '${product['name']}'.trim().toLowerCase() == productName,
        );
        if (productName.isEmpty || matches.length != 1) {
          unmatchedProductLines++;
        }
      }
    }
    if (kind == 'Physical Stock' || kind == 'Stock Journal') {
      for (final line
          in (voucher['inventoryEntries'] as List? ?? const [])
              .whereType<Map>()) {
        final productName = '${line['stockItem'] ?? ''}'.trim().toLowerCase();
        final matches = products.where(
          (product) => '${product['name']}'.trim().toLowerCase() == productName,
        );
        if (productName.isEmpty || matches.length != 1) {
          unmatchedProductLines++;
        }
      }
    }

    if (isPayment || kind == 'Credit notes' || kind == 'Debit notes') {
      final contactName = '${voucher['contact'] ?? ''}'.trim().toLowerCase();
      final contactCandidates = contacts.where(
        (contact) =>
            '${contact['name']}'.trim().toLowerCase() == contactName &&
            contact['type'] == expectedContactType,
      );
      final contact = contactCandidates.length == 1
          ? contactCandidates.single
          : null;
      final invoiceKind = kind == 'Receipts' || kind == 'Credit notes'
          ? 'sales'
          : 'purchases';
      final invoices = (data[invoiceKind] as List? ?? const [])
          .whereType<Map>()
          .toList();
      for (final allocation
          in (voucher['billAllocations'] as List? ?? const [])
              .whereType<Map>()) {
        final billType = '${allocation['billType'] ?? ''}'.trim().toLowerCase();
        if (!{
          'agst ref',
          'against ref',
          'against reference',
        }.contains(billType)) {
          continue;
        }
        final reference = '${allocation['reference'] ?? ''}'.trim();
        final matches = invoices.where((invoice) {
          final sameReference =
              '${invoice['sourceVoucherNumber'] ?? ''}'.trim().toLowerCase() ==
              reference.toLowerCase();
          final sameContact =
              contact != null &&
              '${invoice['contactId'] ?? ''}' == '${contact['id']}' &&
              invoice['legacySource'] == 'Tally';
          return sameReference && sameContact && reference.isNotEmpty;
        });
        if (matches.length != 1) unresolvedBillReferences++;
      }
    }
  }

  dates.sort();
  return TallyVoucherImportAssessment(
    voucherCount: vouchers.length,
    duplicateCount: duplicates,
    fromDate: dates.firstOrNull,
    throughDate: dates.lastOrNull,
    amountTotal: _money(amountTotal),
    unmatchedContactCount: unmatchedContacts,
    unmatchedProductLineCount: unmatchedProductLines,
    unresolvedBillReferenceCount: unresolvedBillReferences,
  );
}

String _tallyTargetKey(String kind) {
  final isSale = kind == 'Sales';
  final isPayment = kind == 'Receipts' || kind == 'Payments';
  final isJournal = kind == 'Journals';
  final isLegacyNote = kind == 'Credit notes' || kind == 'Debit notes';
  final isOther =
      kind == 'Other vouchers' ||
      kind == 'Physical Stock' ||
      kind == 'Stock Journal';
  return isJournal
      ? 'journals'
      : isLegacyNote
      ? 'legacyVoucherHistory'
      : isPayment
      ? 'payments'
      : isSale
      ? 'sales'
      : isOther
      ? 'legacyVoucherHistory'
      : 'purchases';
}

bool _sameTallyVoucher(Map record, Map voucher) =>
    record['legacySource'] == 'Tally' &&
    '${record['sourceVoucherNumber'] ?? ''}'.trim().toLowerCase() ==
        '${voucher['sourceNumber'] ?? ''}'.trim().toLowerCase() &&
    '${record['sourceVoucherType'] ?? ''}'.trim().toLowerCase() ==
        '${voucher['sourceType'] ?? ''}'.trim().toLowerCase() &&
    '${record['date'] ?? ''}'.split('T').first ==
        '${voucher['date'] ?? ''}'.split('T').first;

bool isTallyPhysicalStockVoucher(Map record) =>
    record['legacySource'] == 'Tally' &&
    record['legacyImported'] == true &&
    record['historyKind'] == 'Physical Stock' &&
    '${record['sourceVoucherType'] ?? ''}'.trim().toLowerCase() ==
        'physical stock';

bool isTallyStockJournalVoucher(Map record) =>
    record['legacySource'] == 'Tally' &&
    record['legacyImported'] == true &&
    record['historyKind'] == 'Stock Journal' &&
    '${record['sourceVoucherType'] ?? ''}'.trim().toLowerCase() ==
        'stock journal';

/// Adds imported voucher documents as historical records, without replaying
/// their stock, party balances, payments, or journals over opening masters.
TallyVoucherImportResult mergeTallyVoucherHistory(
  Map<String, dynamic> source, {
  required List<Map<String, dynamic>> vouchers,
  required String kind,
  required String actor,
  required String Function() createId,
  bool postJournals = false,
  Map<String, String> journalAccountTypes = const {},
  TallyVoucherSourceControlCheck? sourceControlCheck,
}) {
  if (!const {
    'Sales',
    'Purchases',
    'Receipts',
    'Payments',
    'Journals',
    'Credit notes',
    'Debit notes',
    'Physical Stock',
    'Stock Journal',
    'Other vouchers',
  }.contains(kind)) {
    throw const FormatException('Choose a supported Tally voucher type.');
  }
  final data = (jsonDecode(jsonEncode(source)) as Map).cast<String, dynamic>();
  final isSale = kind == 'Sales';
  final isPayment = kind == 'Receipts' || kind == 'Payments';
  final isJournal = kind == 'Journals';
  if (postJournals && !isJournal) {
    throw const FormatException(
      'Only balanced Tally journal vouchers can be posted from this import.',
    );
  }
  final isLegacyNote = kind == 'Credit notes' || kind == 'Debit notes';
  final isOther =
      kind == 'Other vouchers' ||
      kind == 'Physical Stock' ||
      kind == 'Stock Journal';
  final targetKey = _tallyTargetKey(kind);
  final batchId = createId();
  data.putIfAbsent(targetKey, () => <dynamic>[]);
  final target = data[targetKey] as List;
  final contacts = (data['contacts'] as List? ?? const []).cast<Map>();
  final products = (data['products'] as List? ?? const []).cast<Map>();
  var imported = 0;
  var skipped = 0;
  for (final voucher in vouchers) {
    final sourceNumber = '${voucher['sourceNumber'] ?? ''}';
    final sourceType = '${voucher['sourceType'] ?? ''}';
    final date = '${voucher['date'] ?? ''}';
    bool sameVoucher(Map record) => _sameTallyVoucher(record, voucher);
    final existing = target.cast<Map>().where(sameVoucher).firstOrNull;
    final promoteArchivedJournal =
        isJournal && postJournals && existing?['legacyImported'] == true;
    if (sourceNumber.trim().isEmpty ||
        date.isEmpty ||
        (existing != null && !promoteArchivedJournal)) {
      skipped++;
      continue;
    }
    if (isOther) {
      final inventoryEntries =
          (voucher['inventoryEntries'] as List? ?? const [])
              .whereType<Map>()
              .map((raw) {
                final entry = Map<String, dynamic>.from(raw);
                if (kind == 'Physical Stock' || kind == 'Stock Journal') {
                  final itemName = '${entry['stockItem'] ?? ''}'.trim();
                  final matches = products.where(
                    (product) =>
                        '${product['name'] ?? ''}'.trim().toLowerCase() ==
                        itemName.toLowerCase(),
                  );
                  entry['productId'] = matches.length == 1
                      ? matches.first['id']
                      : null;
                }
                return entry;
              })
              .toList();
      target.insert(0, {
        'id': createId(),
        'historyKind': kind,
        'sourceVoucherNumber': sourceNumber,
        'sourceVoucherType': sourceType,
        'legacySource': 'Tally',
        'sourceImportBatchId': batchId,
        'legacyImported': true,
        'sourceTransport': voucher['sourceTransport'] ?? 'XML',
        'date': date,
        'contact': '${voucher['contact'] ?? ''}',
        'amount': _number('${voucher['amount'] ?? 0}'),
        'reference': '${voucher['reference'] ?? ''}',
        'narration': '${voucher['narration'] ?? ''}',
        'sourceXml': voucher['sourceXml'] ?? '',
        'ledgerEntries': voucher['ledgerEntries'] ?? <dynamic>[],
        'inventoryEntries': inventoryEntries,
        if (kind == 'Physical Stock' || kind == 'Stock Journal') ...{
          'inventoryEntryCount':
              voucher['inventoryEntryCount'] ?? inventoryEntries.length,
          'unusableInventoryLineCount':
              voucher['unusableInventoryLineCount'] ?? 0,
        },
        'summaryOnly': true,
        'user': '$actor (Tally historical import)',
      });
      imported++;
      continue;
    }
    if (isJournal) {
      final rawEntries = (voucher['entries'] as List? ?? const [])
          .whereType<Map>()
          .toList();
      final existingAccounts = chartOfAccounts(data);
      final canonicalAccounts = <String, String>{
        for (final name in existingAccounts.keys) name.toLowerCase(): name,
      };
      final normalizedAccountTypes = <String, String>{
        for (final entry in journalAccountTypes.entries)
          if (accountTypes.contains(entry.value) && entry.key.trim().isNotEmpty)
            entry.key.trim().toLowerCase(): entry.value,
      };
      final entries = <Map<String, dynamic>>[];
      final accountsToAdd = <String, String>{};
      var invalidEntry = false;
      for (final raw in rawEntries) {
        final account = '${raw['account'] ?? ''}'.trim();
        final debit = _number('${raw['debit'] ?? 0}');
        final credit = _number('${raw['credit'] ?? 0}');
        if (account.isEmpty ||
            !debit.isFinite ||
            !credit.isFinite ||
            debit < 0 ||
            credit < 0 ||
            (debit > 0 && credit > 0) ||
            (debit == 0 && credit == 0)) {
          invalidEntry = true;
          break;
        }
        var canonical = canonicalAccounts[account.toLowerCase()];
        if (canonical == null) {
          if (postJournals) {
            final accountType = normalizedAccountTypes[account.toLowerCase()];
            if (accountType == null) {
              invalidEntry = true;
              break;
            }
            accountsToAdd[account] = accountType;
          }
          canonical = account;
          canonicalAccounts[account.toLowerCase()] = canonical;
        }
        entries.add({
          'account': canonical,
          'debit': _money(debit),
          'credit': _money(credit),
        });
      }
      if (invalidEntry || entries.length < 2) {
        skipped++;
        continue;
      }
      final debits = entries.fold<double>(
        0,
        (sum, entry) => sum + _number('${entry['debit'] ?? 0}'),
      );
      final credits = entries.fold<double>(
        0,
        (sum, entry) => sum + _number('${entry['credit'] ?? 0}'),
      );
      if ((debits - credits).abs() > 0.01) {
        skipped++;
        continue;
      }
      if (postJournals) {
        final accounts =
            data.putIfAbsent('chartOfAccounts', () => <dynamic>[]) as List;
        for (final entry in accountsToAdd.entries) {
          accounts.add({
            'name': entry.key,
            'type': entry.value,
            'createdAt': DateTime.now().toIso8601String(),
            'importedFrom': 'Tally XML journal import',
          });
        }
      }
      if (promoteArchivedJournal) target.remove(existing);
      target.insert(0, {
        'id': createId(),
        'reference': 'Tally $sourceType · $sourceNumber',
        'sourceVoucherNumber': sourceNumber,
        'sourceVoucherType': sourceType,
        'legacySource': 'Tally',
        'sourceImportBatchId': batchId,
        if (!postJournals) 'legacyImported': true,
        if (postJournals) 'importedPosted': true,
        'sourceTransport': voucher['sourceTransport'] ?? 'XML',
        'date': date,
        'user': postJournals ? actor : 'Tally (historical import)',
        'manual': false,
        'narration': voucher['narration'] ?? '',
        'sourceXml': voucher['sourceXml'] ?? '',
        'entries': entries,
      });
      final history =
          data.putIfAbsent('legacyVoucherHistory', () => <dynamic>[]) as List;
      if (!history.cast<Map>().any(sameVoucher)) {
        history.insert(0, {
          'id': createId(),
          'historyKind': kind,
          'sourceVoucherNumber': sourceNumber,
          'sourceVoucherType': sourceType,
          'legacySource': 'Tally',
          'sourceImportBatchId': batchId,
          'legacyImported': true,
          'sourceTransport': voucher['sourceTransport'] ?? 'XML',
          'date': date,
          'amount': _money(debits),
          'narration': voucher['narration'] ?? '',
          'sourceXml': voucher['sourceXml'] ?? '',
          'entries': entries,
          'summaryOnly': false,
          'user': '$actor (Tally historical import)',
        });
      }
      imported++;
      continue;
    }
    final contactName = '${voucher['contact'] ?? ''}';
    final contactCandidates = contacts.where((person) {
      final sameName =
          '${person['name']}'.trim().toLowerCase() ==
          contactName.trim().toLowerCase();
      final expectedType =
          kind == 'Sales' || kind == 'Receipts' || kind == 'Credit notes'
          ? 'Customer'
          : 'Supplier';
      return sameName && person['type'] == expectedType;
    }).toList();
    final contact = contactCandidates.length == 1
        ? contactCandidates.single
        : null;
    if (isPayment) {
      final amount = _number('${voucher['amount'] ?? 0}');
      if (amount <= 0) {
        skipped++;
        continue;
      }
      target.insert(0, {
        'id': createId(),
        'sourceVoucherNumber': sourceNumber,
        'sourceVoucherType': sourceType,
        'legacySource': 'Tally',
        'sourceImportBatchId': batchId,
        'legacyImported': true,
        'sourceTransport': voucher['sourceTransport'] ?? 'XML',
        'contactId': contact?['id'],
        'contact': contactName,
        'type': kind == 'Receipts' ? 'Received' : 'Paid',
        'amount': amount,
        'date': date,
        'note':
            'Tally imported · $sourceType $sourceNumber · ${voucher['narration'] ?? ''}',
        'paymentMode': voucher['paymentMode'] ?? 'Bank',
        'reference': voucher['reference'] ?? '',
        'sourceXml': voucher['sourceXml'] ?? '',
        'allocations': <dynamic>[],
        'unallocated': 0.0,
        'sourceAllocations': (voucher['billAllocations'] as List? ?? const [])
            .whereType<Map>()
            .map(
              (allocation) => <String, dynamic>{
                'reference': '${allocation['reference'] ?? ''}'.trim(),
                'billType': '${allocation['billType'] ?? ''}'.trim(),
                'amount': _money(_number('${allocation['amount'] ?? 0}')),
              },
            )
            .toList(),
        'sourceAllocated': 0.0,
        'sourceUnallocated': amount,
        'sourceAllocationStatus': 'Pending reconciliation',
        'sourceAllocationReview': <String>[],
        'settlementMigrated': false,
        'createdBy': actor,
      });
      imported++;
      continue;
    }
    final lines = (voucher['items'] as List? ?? const []).cast<Map>().map((
      line,
    ) {
      final name = '${line['product'] ?? ''}';
      final matchingProducts = products
          .where(
            (candidate) =>
                '${candidate['name']}'.trim().toLowerCase() ==
                name.trim().toLowerCase(),
          )
          .toList();
      final product = matchingProducts.length == 1
          ? matchingProducts.single
          : null;
      return <String, dynamic>{
        ...line,
        'productId': product?['id'],
        'unitCost': isSale ? 0 : _number('${product?['cost'] ?? 0}'),
        if (isSale) 'profitabilityCostUnknown': true,
        'taxType': 'Unclassified',
      };
    }).toList();
    if (lines.isEmpty) {
      skipped++;
      continue;
    }
    final amount = _number('${voucher['amount'] ?? 0}');
    target.insert(0, {
      'id': createId(),
      'number': 'TALLY-$sourceNumber-${date.substring(0, 4)}',
      'sourceVoucherNumber': sourceNumber,
      'sourceVoucherType': sourceType,
      if (isLegacyNote) 'historyKind': kind,
      'legacySource': 'Tally',
      'sourceImportBatchId': batchId,
      'legacyImported': true,
      'sourceTransport': voucher['sourceTransport'] ?? 'XML',
      if (isSale) 'profitabilityCostUnknown': true,
      'contactId': contact?['id'],
      'contact': contactName,
      'items': lines,
      'subtotal': voucher['subtotal'],
      'tax': voucher['tax'],
      'cgst': voucher['cgst'],
      'sgst': voucher['sgst'],
      'igst': voucher['igst'],
      'otherCharges': voucher['otherCharges'],
      'amount': amount,
      'sourceXml': voucher['sourceXml'] ?? '',
      if (isLegacyNote)
        'sourceAllocations': (voucher['billAllocations'] as List? ?? const [])
            .whereType<Map>()
            .map(
              (allocation) => <String, dynamic>{
                'reference': '${allocation['reference'] ?? ''}'.trim(),
                'billType': '${allocation['billType'] ?? ''}'.trim(),
                'amount': _money(_number('${allocation['amount'] ?? 0}')),
              },
            )
            .toList(),
      'paid': 0,
      'returnedAmount': 0,
      if (!isLegacyNote) 'sourcePaid': 0.0,
      if (!isLegacyNote) 'sourceSettlementAllocations': <dynamic>[],
      'status': 'Imported history · settlement not migrated',
      'dueDate': date,
      'date': date,
      'note': voucher['narration'],
      if (isLegacyNote) 'legacyVoucherHistory': true,
      'createdBy': actor,
    });
    imported++;
  }
  _reconcileTallySettlementHistory(data);
  if (imported > 0 || sourceControlCheck != null) {
    final batches = data.putIfAbsent(
      'tallyVoucherImportBatches',
      () => <dynamic>[],
    ) as List;
    batches.insert(0, {
      'id': batchId,
      'kind': kind,
      'actor': actor,
      'createdAt': DateTime.now().toIso8601String(),
      'importedCount': imported,
      'skippedCount': skipped,
      'sourceControl':
          (sourceControlCheck ?? TallyVoucherSourceControlCheck.notProvided())
              .toJson(),
    });
  }
  return TallyVoucherImportResult(
    data: data,
    imported: imported,
    skipped: skipped,
    batchId: batchId,
  );
}

List<List<String>> buildTallyVoucherImportControlExportRows(
  List<Map> batches,
) => [
  [
    'Batch ID',
    'Voucher type',
    'Imported by',
    'Imported at',
    'Imported count',
    'Skipped count',
    'Control status',
    'Control period from',
    'Control period through',
    'Source voucher count',
    'Imported voucher count',
    'Source amount',
    'Imported amount',
    'Period valid',
    'Count matches',
    'Amount matches',
    'Out-of-range vouchers',
    'Rejected vouchers',
    'Unusable inventory lines',
    'Duplicate source vouchers',
    'Meaning',
  ],
  ...batches.map((batch) {
    final control = (batch['sourceControl'] as Map?) ?? const {};
    return [
      '${batch['id'] ?? ''}',
      '${batch['kind'] ?? ''}',
      '${batch['actor'] ?? ''}',
      '${batch['createdAt'] ?? ''}',
      '${batch['importedCount'] ?? 0}',
      '${batch['skippedCount'] ?? 0}',
      '${control['status'] ?? 'not supplied'}',
      '${control['periodFrom'] ?? ''}',
      '${control['periodThrough'] ?? ''}',
      '${control['sourceVoucherCount'] ?? ''}',
      '${control['importedVoucherCount'] ?? ''}',
      '${control['sourceAmount'] ?? ''}',
      '${control['importedAmount'] ?? ''}',
      '${control['periodValid'] ?? ''}',
      '${control['voucherCountMatches'] ?? ''}',
      '${control['amountMatches'] ?? ''}',
      '${control['outOfRangeVoucherCount'] ?? ''}',
      '${control['rejectedVoucherCount'] ?? 0}',
      '${control['unusableInventoryLineCount'] ?? 0}',
      '${control['duplicateSourceVoucherCount'] ?? 0}',
      '${control['meaning'] ?? 'No source Day Book control totals were entered.'}',
    ];
  }),
];

List<List<String>> buildTallyVoucherHistoryExportRows(List<Map> records) => [
  [
    'Date',
    'Voucher type',
    'Voucher number',
    'Contact',
    'Amount',
    'Narration',
    'Import transport',
    'Summary only',
    'Source XML',
    'Source fields (JSON)',
    'Ledger entries (JSON)',
    'Inventory entries (JSON)',
    'Items (JSON)',
    'Journal entries (JSON)',
    'Source bill allocations (JSON)',
    'Source allocated',
    'Source unallocated',
    'Source allocation status',
    'Source import batch ID',
  ],
  for (final record in records)
    [
      '${record['date'] ?? ''}',
      '${record['sourceVoucherType'] ?? record['historyKind'] ?? ''}',
      '${record['sourceVoucherNumber'] ?? ''}',
      '${record['contact'] ?? ''}',
      '${record['amount'] ?? 0}',
      '${record['note'] ?? record['narration'] ?? ''}',
      '${record['sourceTransport'] ?? ''}',
      '${record['summaryOnly'] == true}',
      '${record['sourceXml'] ?? ''}',
      record['sourceFields'] is Map ? jsonEncode(record['sourceFields']) : '',
      jsonEncode(record['ledgerEntries'] ?? const []),
      jsonEncode(record['inventoryEntries'] ?? const []),
      jsonEncode(record['items'] ?? const []),
      jsonEncode(record['entries'] ?? const []),
      jsonEncode(record['sourceAllocations'] ?? const []),
      '${record['sourceAllocated'] ?? record['sourcePaid'] ?? ''}',
      '${record['sourceUnallocated'] ?? ''}',
      '${record['sourceAllocationStatus'] ?? ''}',
      '${record['sourceImportBatchId'] ?? ''}',
    ],
];

/// Combines the structured Tally imports and archived voucher types into one
/// deduplicated history export. Imported rows stay outside live accounting.
List<List<String>> buildTallyVoucherHistoryExportRowsForWorkspace(
  Map data, {
  DateTime? from,
  DateTime? through,
}) {
  final records = <Map>[];
  final seen = <String>{};
  for (final key in const [
    'sales',
    'purchases',
    'payments',
    'journals',
    'legacyVoucherHistory',
  ]) {
    for (final record in (data[key] as List? ?? const []).whereType<Map>()) {
      if (record['legacyImported'] != true ||
          record['legacySource'] != 'Tally') {
        continue;
      }
      final dateText = '${record['date'] ?? ''}';
      final date = DateTime.tryParse(dateText);
      if (date == null) continue;
      final day = DateTime(date.year, date.month, date.day);
      if (from != null &&
          day.isBefore(DateTime(from.year, from.month, from.day))) {
        continue;
      }
      if (through != null &&
          day.isAfter(DateTime(through.year, through.month, through.day))) {
        continue;
      }
      final sourceNumber = '${record['sourceVoucherNumber'] ?? ''}';
      final sourceType = '${record['sourceVoucherType'] ?? ''}';
      final identity = '$sourceType|$sourceNumber|$dateText';
      if (sourceNumber.isEmpty || !seen.add(identity)) continue;
      records.add(record);
    }
  }
  records.sort((a, b) {
    final dateOrder = '${b['date'] ?? ''}'.compareTo('${a['date'] ?? ''}');
    if (dateOrder != 0) return dateOrder;
    return '${a['sourceVoucherNumber'] ?? ''}'.compareTo(
      '${b['sourceVoucherNumber'] ?? ''}',
    );
  });
  return buildTallyVoucherHistoryExportRows(records);
}

String _childText(XmlElement element, String name) =>
    element.children
        .whereType<XmlElement>()
        .where((child) => child.name.local.toUpperCase() == name)
        .map((child) => child.innerText.trim())
        .firstOrNull ??
    '';

String _firstDescendantText(XmlElement element, String name) =>
    element.descendants
        .whereType<XmlElement>()
        .where((child) => child.name.local.toUpperCase() == name)
        .map((child) => child.innerText.trim())
        .firstOrNull ??
    '';

String? _tallyDate(String value) {
  final match = RegExp(r'^(\d{4})(\d{2})(\d{2})$').firstMatch(value.trim());
  if (match == null) return DateTime.tryParse(value)?.toIso8601String();
  final date = DateTime.tryParse('${match[1]}-${match[2]}-${match[3]}');
  return date?.toIso8601String();
}

String _unit(String value) {
  final match = RegExp(r'^\s*-?\d+(?:\.\d+)?\s+(.+?)\s*$').firstMatch(value);
  return match?.group(1) ?? '';
}

String _paymentMode(String ledger) {
  final value = ledger.toLowerCase();
  if (value.contains('upi')) return 'UPI';
  if (value.contains('cash')) return 'Cash';
  return 'Bank';
}

List<Map<String, dynamic>> _tallyBillAllocations(XmlElement? partyEntry) {
  if (partyEntry == null) return const [];
  return partyEntry.children
      .whereType<XmlElement>()
      .where(
        (element) => element.name.local.toUpperCase() == 'BILLALLOCATIONS.LIST',
      )
      .map(
        (allocation) => <String, dynamic>{
          'reference': _childText(allocation, 'NAME'),
          'billType': _childText(allocation, 'BILLTYPE'),
          'amount': _money(_number(_childText(allocation, 'AMOUNT')).abs()),
        },
      )
      .toList();
}

/// Links Tally bill allocations only when the source explicitly names one
/// unique imported invoice for the same contact. These links enrich imported
/// history; they never alter live invoice payment, contact balances, or journals.
void _reconcileTallySettlementHistory(Map<String, dynamic> data) {
  final sales = (data['sales'] as List? ?? const []).whereType<Map>().where(
    (invoice) =>
        invoice['legacySource'] == 'Tally' &&
        invoice['legacyImported'] == true &&
        invoice['historyKind'] == null,
  );
  final purchases = (data['purchases'] as List? ?? const [])
      .whereType<Map>()
      .where(
        (invoice) =>
            invoice['legacySource'] == 'Tally' &&
            invoice['legacyImported'] == true &&
            invoice['historyKind'] == null,
      );
  final saleInvoices = sales.toList();
  final purchaseInvoices = purchases.toList();
  for (final invoice in [...saleInvoices, ...purchaseInvoices]) {
    invoice['sourcePaid'] = 0.0;
    invoice['sourceSettlementAllocations'] = <dynamic>[];
  }
  final payments =
      (data['payments'] as List? ?? const [])
          .whereType<Map>()
          .where(
            (payment) =>
                payment['legacySource'] == 'Tally' &&
                payment['legacyImported'] == true,
          )
          .toList()
        ..sort((left, right) {
          final dateOrder = '${left['date'] ?? ''}'.compareTo(
            '${right['date'] ?? ''}',
          );
          if (dateOrder != 0) return dateOrder;
          return '${left['sourceVoucherNumber'] ?? ''}'.compareTo(
            '${right['sourceVoucherNumber'] ?? ''}',
          );
        });

  for (final payment in payments) {
    final direction = '${payment['type'] ?? ''}';
    final invoices = direction == 'Received'
        ? saleInvoices
        : direction == 'Paid'
        ? purchaseInvoices
        : const <Map>[];
    final rawAllocations = (payment['sourceAllocations'] as List? ?? const [])
        .whereType<Map>()
        .toList();
    final review = <String>[];
    var linked = 0.0;
    var remainingPayment = _money(_number('${payment['amount'] ?? 0}'));
    for (final raw in rawAllocations) {
      final reference = '${raw['reference'] ?? ''}'.trim();
      final billType = '${raw['billType'] ?? ''}'.trim().toLowerCase();
      final amount = _money(_number('${raw['amount'] ?? 0}'));
      final allocation = Map<String, dynamic>.from(raw);
      raw.remove('documentId');
      raw.remove('documentNumber');
      allocation.remove('documentId');
      allocation.remove('documentNumber');
      if (!const {
        'agst ref',
        'against ref',
        'against reference',
      }.contains(billType)) {
        allocation['status'] = 'On account';
        review.add('$reference is on account, not linked to an invoice.');
        raw['status'] = allocation['status'];
        continue;
      }
      if (reference.isEmpty || !amount.isFinite || amount <= 0) {
        allocation['status'] = 'Invalid source allocation';
        review.add(
          'A source bill allocation is missing a valid reference or amount.',
        );
        raw['status'] = allocation['status'];
        continue;
      }
      if (amount > remainingPayment + 0.009) {
        allocation['status'] = 'Exceeds payment amount';
        review.add('$reference allocation exceeds the source payment amount.');
        raw['status'] = allocation['status'];
        continue;
      }
      final paymentContactId = '${payment['contactId'] ?? ''}'.trim();
      final candidates = invoices.where((invoice) {
        final sourceNumber = '${invoice['sourceVoucherNumber'] ?? ''}'
            .trim()
            .toLowerCase();
        final invoiceNumber = '${invoice['number'] ?? ''}'.trim().toLowerCase();
        if (sourceNumber != reference.toLowerCase() &&
            invoiceNumber != reference.toLowerCase()) {
          return false;
        }
        final invoiceContactId = '${invoice['contactId'] ?? ''}'.trim();
        return paymentContactId.isNotEmpty &&
            invoiceContactId.isNotEmpty &&
            paymentContactId == invoiceContactId;
      }).toList();
      if (candidates.length != 1) {
        allocation['status'] = candidates.isEmpty
            ? 'Invoice not imported or contact mismatch'
            : 'Ambiguous invoice reference';
        review.add('$reference could not be matched to one imported invoice.');
        raw['status'] = allocation['status'];
        continue;
      }
      final invoice = candidates.single;
      final invoiceDate = DateTime.tryParse('${invoice['date'] ?? ''}');
      final paymentDate = DateTime.tryParse('${payment['date'] ?? ''}');
      if (invoiceDate == null ||
          paymentDate == null ||
          DateTime(
            invoiceDate.year,
            invoiceDate.month,
            invoiceDate.day,
          ).isAfter(
            DateTime(paymentDate.year, paymentDate.month, paymentDate.day),
          )) {
        allocation['status'] = 'Invoice date after payment or invalid date';
        review.add('$reference has an invalid date order and was not linked.');
        raw['status'] = allocation['status'];
        continue;
      }
      final remainingInvoice = _money(
        _number('${invoice['amount'] ?? 0}') -
            _number('${invoice['returnedAmount'] ?? 0}') -
            _number('${invoice['sourcePaid'] ?? 0}'),
      );
      if (amount > remainingInvoice + 0.009) {
        allocation['status'] = 'Exceeds source invoice balance';
        review.add(
          '$reference allocation exceeds the remaining source invoice balance.',
        );
        raw['status'] = allocation['status'];
        continue;
      }
      invoice['sourcePaid'] = _money(
        _number('${invoice['sourcePaid'] ?? 0}') + amount,
      );
      final linkedAllocation = <String, dynamic>{
        'paymentId': payment['id'],
        'sourcePaymentNumber': payment['sourceVoucherNumber'],
        'paymentDate': payment['date'],
        'documentId': invoice['id'],
        'documentNumber': invoice['sourceVoucherNumber'] ?? invoice['number'],
        'amount': amount,
      };
      (invoice['sourceSettlementAllocations'] as List).add(linkedAllocation);
      linked += amount;
      remainingPayment = _money(remainingPayment - amount);
      raw['documentId'] = invoice['id'];
      raw['documentNumber'] = linkedAllocation['documentNumber'];
      raw['status'] = 'Linked by Tally bill reference';
    }
    final total = _money(_number('${payment['amount'] ?? 0}'));
    final unallocated = _money(
      (total - linked).clamp(0, double.infinity).toDouble(),
    );
    payment['sourceAllocated'] = linked;
    payment['sourceUnallocated'] = unallocated;
    payment['sourceAllocationStatus'] = rawAllocations.isEmpty
        ? 'No bill references provided'
        : review.isEmpty && unallocated == 0
        ? 'All source allocations linked'
        : linked > 0
        ? 'Partially linked; review required'
        : review.every((item) => item.contains('on account'))
        ? 'On account; not invoice-linked'
        : 'Review required';
    payment['sourceAllocationReview'] = review;
  }
}

double _quantity(String value) => _number(value).abs();

double _number(String value) {
  final match = RegExp(r'-?\d+(?:,\d{3})*(?:\.\d+)?').firstMatch(value);
  return double.tryParse(match?.group(0)?.replaceAll(',', '') ?? '') ?? 0;
}

double _money(double value) => (value * 100).roundToDouble() / 100;

bool _isTrue(String value) => value.toLowerCase() == 'yes' || value == '1';

extension on String {
  String ifEmpty(String fallback) => isEmpty ? fallback : this;
}
