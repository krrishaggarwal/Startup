import 'gst_registrations.dart';
import 'gst_treatment.dart';

/// Builds a GST outward-supplies working register from recorded invoices and
/// sales returns. It is a reconciliation aid, not a GSTN filing payload.
List<List<String>> buildGstOutwardRegister(
  Map<String, dynamic> data, {
  DateTime? from,
  DateTime? through,
}) {
  final business = data['business'] as Map? ?? const {};
  final contacts = (data['contacts'] as List? ?? const []).cast<Map>();
  final rows = <List<String>>[
    [
      'Record type',
      'Document number',
      'Document date',
      'Original invoice',
      'Supplier GSTIN',
      'Recipient GSTIN',
      'Recipient name',
      'Place of supply state',
      'Recipient category',
      'Tax classification',
      'HSN/SAC',
      'Description',
      'Quantity',
      'Unit',
      'GST rate',
      'Taxable value',
      'CGST',
      'SGST',
      'IGST',
      'Line value including tax',
      'Status',
    ],
  ];
  final defaultSupplierGstin = '${business['gstin'] ?? ''}';
  Map? contactFor(dynamic id, dynamic fallbackName) =>
      contacts.where((contact) => contact['id'] == id).firstOrNull ??
      {'name': fallbackName};

  for (final sale in (data['sales'] as List? ?? const []).cast<Map>().where(
    (sale) => _withinDateRange(sale['date'], from, through),
  )) {
    final supplierGstin = '${sale['businessGstin'] ?? defaultSupplierGstin}'
        .trim();
    final contact = contactFor(sale['contactId'], sale['contact'])!;
    final items = (sale['items'] as List?)?.cast<Map>() ?? [sale];
    for (final item in items) {
      rows.add([
        'Sale invoice',
        _gstDocumentNumber(sale),
        _date(sale['date']),
        '',
        supplierGstin,
        '${contact['gstin'] ?? ''}',
        '${contact['name'] ?? ''}',
        _state(contact['gstState'], contact['gstin']),
        '${contact['gstin'] ?? ''}'.trim().isEmpty
            ? 'Unregistered'
            : 'Registered',
        '${item['taxType'] ?? sale['taxType'] ?? 'Unclassified'}',
        '${item['hsn'] ?? ''}',
        '${item['product'] ?? sale['product'] ?? ''}',
        _number(item['quantity'] ?? sale['quantity']).toString(),
        '${item['unit'] ?? ''}',
        _number(item['taxRate'] ?? 0).toString(),
        _number(
          item['taxable'] ?? _number(item['amount']) - _number(item['tax']),
        ).toStringAsFixed(2),
        _number(item['cgst'] ?? 0).toStringAsFixed(2),
        _number(item['sgst'] ?? 0).toStringAsFixed(2),
        _number(item['igst'] ?? 0).toStringAsFixed(2),
        _number(item['amount'] ?? sale['amount']).toStringAsFixed(2),
        '${sale['status'] ?? 'Historical'}',
      ]);
    }
  }
  for (final note in (data['returns'] as List? ?? const []).cast<Map>().where(
    (record) =>
        record['kind'] == 'sale' &&
        _withinDateRange(record['date'], from, through),
  )) {
    final supplierGstin = '${note['businessGstin'] ?? defaultSupplierGstin}'
        .trim();
    final contact = contactFor(note['contactId'], note['contact'])!;
    for (final item in (note['items'] as List? ?? const []).cast<Map>()) {
      rows.add([
        'Sales return / credit note',
        '${note['number'] ?? ''}',
        _date(note['date']),
        '${note['originalNumber'] ?? ''}',
        supplierGstin,
        '${contact['gstin'] ?? ''}',
        '${contact['name'] ?? ''}',
        _state(contact['gstState'], contact['gstin']),
        '${contact['gstin'] ?? ''}'.trim().isEmpty
            ? 'Unregistered'
            : 'Registered',
        '${item['taxType'] ?? 'Unclassified'}',
        '${item['hsn'] ?? ''}',
        '${item['product'] ?? ''}',
        (-_number(item['quantity'])).toString(),
        '${item['unit'] ?? ''}',
        _number(item['taxRate']).toString(),
        (-_number(item['taxable'])).toStringAsFixed(2),
        (-_number(item['cgst'])).toStringAsFixed(2),
        (-_number(item['sgst'])).toStringAsFixed(2),
        (-_number(item['igst'])).toStringAsFixed(2),
        (-_number(item['amount'])).toStringAsFixed(2),
        'Returned',
      ]);
    }
  }
  return rows;
}

/// Summarizes outward taxable amounts by month, place-of-supply class, and
/// recipient type for preparation/reconciliation with GSTR-3B.
List<List<String>> buildGstr3bOutwardSummary(
  Map<String, dynamic> data, {
  DateTime? from,
  DateTime? through,
}) {
  final register = buildGstOutwardRegister(data, from: from, through: through);
  final groups = <String, Map<String, dynamic>>{};
  for (final row in register.skip(1)) {
    final date = row[2];
    if (date.length < 7) continue;
    final key = [date.substring(0, 7), row[8], row[9], row[14]].join('|');
    final group = groups.putIfAbsent(
      key,
      () => {
        'month': date.substring(0, 7),
        'recipientType': row[8],
        'taxType': row[9],
        'rate': _number(row[14]),
        'taxable': 0.0,
        'cgst': 0.0,
        'sgst': 0.0,
        'igst': 0.0,
        'amount': 0.0,
        'documents': <String>{},
      },
    );
    group['taxable'] = _number(group['taxable']) + _number(row[15]);
    group['cgst'] = _number(group['cgst']) + _number(row[16]);
    group['sgst'] = _number(group['sgst']) + _number(row[17]);
    group['igst'] = _number(group['igst']) + _number(row[18]);
    group['amount'] = _number(group['amount']) + _number(row[19]);
    (group['documents'] as Set<String>).add(row[1]);
  }
  final sorted = groups.values.toList()
    ..sort((a, b) {
      final month = '${a['month']}'.compareTo('${b['month']}');
      if (month != 0) return month;
      final type = '${a['taxType']}'.compareTo('${b['taxType']}');
      return type != 0
          ? type
          : _number(a['rate']).compareTo(_number(b['rate']));
    });
  return [
    [
      'Return month',
      'Recipient type',
      'Tax classification',
      'GST rate',
      'Taxable value',
      'CGST',
      'SGST',
      'IGST',
      'Supply value',
      'Document count',
    ],
    for (final group in sorted)
      [
        '${group['month']}',
        '${group['recipientType']}',
        '${group['taxType']}',
        '${group['rate']}',
        _number(group['taxable']).toStringAsFixed(2),
        _number(group['cgst']).toStringAsFixed(2),
        _number(group['sgst']).toStringAsFixed(2),
        _number(group['igst']).toStringAsFixed(2),
        _number(group['amount']).toStringAsFixed(2),
        '${(group['documents'] as Set).length}',
      ],
  ];
}

/// Produces a pre-filing review checklist from the app's recorded outward
/// invoices and sales returns. This is a data-quality aid, not a GSTN return.
List<List<String>> buildGstFilingReadinessReport(
  Map<String, dynamic> data, {
  DateTime? from,
  DateTime? through,
}) {
  final business = data['business'] as Map? ?? const {};
  final defaultGstin = '${business['gstin'] ?? ''}'.trim().toUpperCase();
  final contacts = (data['contacts'] as List? ?? const []).cast<Map>();
  final rows = <List<String>>[
    ['Scope', 'Document', 'Severity', 'Finding', 'Detail', 'Suggested action'],
  ];
  final registrations = <String>{
    for (final registration in gstRegistrationsForBusiness(business))
      '${registration['gstin']}',
  };
  if (registrations.isEmpty) {
    rows.add([
      'Business',
      '',
      'Blocking',
      'No valid business GSTIN is configured',
      'GSTR-1 is for registered taxpayers.',
      'Add the correct GSTIN under Business settings.',
    ]);
  }

  final allDocs = <Map>[];
  allDocs.addAll((data['sales'] as List? ?? const []).cast<Map>());
  allDocs.addAll(
    (data['returns'] as List? ?? const []).cast<Map>().where(
      (record) => record['kind'] == 'sale',
    ),
  );
  final duplicateCounts = <String, int>{};
  for (final doc in allDocs) {
    final date = DateTime.tryParse('${doc['date'] ?? ''}');
    final issuer = '${doc['businessGstin'] ?? defaultGstin}'
        .trim()
        .toUpperCase();
    final number = _gstDocumentNumber(doc).trim().toUpperCase();
    if (date == null || issuer.isEmpty || number.isEmpty) continue;
    final financialYearStart = date.month >= 4 ? date.year : date.year - 1;
    final key = '$issuer|$financialYearStart|$number';
    duplicateCounts[key] = (duplicateCounts[key] ?? 0) + 1;
  }
  final docs = allDocs
      .where((doc) => _withinDateRange(doc['date'], from, through))
      .toList();
  Map? contactFor(dynamic id) =>
      contacts.where((contact) => contact['id'] == id).firstOrNull;

  for (final doc in docs) {
    final isReturn = doc['kind'] == 'sale';
    final number = _gstDocumentNumber(doc).trim();
    final label = '${isReturn ? 'Credit note' : 'Invoice'} $number'.trim();
    final supplier = '${doc['businessGstin'] ?? defaultGstin}'
        .trim()
        .toUpperCase();
    final recipient = contactFor(doc['contactId']);
    final recipientGstin = '${recipient?['gstin'] ?? ''}'.trim().toUpperCase();
    final date = DateTime.tryParse('${doc['date'] ?? ''}');
    void finding(String severity, String title, String detail, String action) {
      rows.add(['Outward document', label, severity, title, detail, action]);
    }

    if (number.isEmpty) {
      finding(
        'Blocking',
        'Document number is missing',
        '',
        'Assign a unique invoice or credit-note number.',
      );
    } else if (number.length > 16 ||
        !RegExp(r'^[A-Za-z0-9/-]+$').hasMatch(number)) {
      finding(
        'Blocking',
        'Document number does not meet GST serial format',
        number,
        'Use a consecutive serial number of at most 16 characters with letters, numbers, hyphens, or slashes.',
      );
    }
    if (date == null) {
      finding(
        'Blocking',
        'Document date is invalid',
        '${doc['date'] ?? ''}',
        'Correct the document date before preparing a return.',
      );
    }
    if (!isValidGstin(supplier)) {
      finding(
        'Blocking',
        'Issuer GSTIN is invalid',
        supplier,
        'Select a valid GST registration for this document.',
      );
    } else if (!registrations.contains(supplier)) {
      finding(
        'Review',
        'Issuer GSTIN is not in business registrations',
        supplier,
        'Add or correct the branch GST registration.',
      );
    }
    if (date != null && number.isNotEmpty && supplier.isNotEmpty) {
      final financialYearStart = date.month >= 4 ? date.year : date.year - 1;
      final duplicateKey =
          '$supplier|$financialYearStart|${number.toUpperCase()}';
      if ((duplicateCounts[duplicateKey] ?? 0) > 1) {
        finding(
          'Blocking',
          'Duplicate document number in financial year',
          '$number · FY $financialYearStart-${financialYearStart + 1}',
          'Assign a unique invoice or credit/debit note number for this GSTIN and financial year.',
        );
      }
    }
    if (recipient == null) {
      finding(
        'Review',
        'Customer record is missing',
        '${doc['contactId'] ?? ''}',
        'Reconnect the invoice to the correct customer.',
      );
    } else if (recipientGstin.isNotEmpty && !isValidGstin(recipientGstin)) {
      finding(
        'Blocking',
        'Recipient GSTIN is invalid',
        recipientGstin,
        'Correct the customer GSTIN or clear it if the customer is unregistered.',
      );
    }

    final items =
        (doc['items'] as List?)?.whereType<Map>().toList() ??
        (isReturn ? <Map>[] : <Map>[doc]);
    if (items.isEmpty) {
      finding(
        'Blocking',
        'Document has no item lines',
        '',
        'Add at least one valid product/service line.',
      );
      continue;
    }
    for (final item in items) {
      final itemName = '${item['product'] ?? 'unnamed item'}';
      final classification = '${item['taxType'] ?? doc['taxType'] ?? ''}';
      final treatment = gstTreatment(item);
      final rate = _number(item['taxRate'] ?? 0);
      final taxable = _number(
        item['taxable'] ?? (_number(item['amount']) - _number(item['tax'])),
      );
      final cgst = _number(item['cgst']);
      final sgst = _number(item['sgst']);
      final igst = _number(item['igst']);
      if (treatment != 'Taxable' && rate != 0) {
        finding(
          'Blocking',
          'GST treatment conflicts with the tax rate',
          '$itemName: $treatment at ${rate.toStringAsFixed(2)}%',
          'Use a 0% rate for nil-rated, exempt, and non-GST products; record taxable products with a positive GST rate.',
        );
      }
      if ('${item['hsn'] ?? ''}'.trim().isEmpty) {
        finding(
          'Review',
          'HSN/SAC is missing',
          itemName,
          'Add the correct HSN/SAC code; required detail depends on applicable rules.',
        );
      }
      if (classification.isEmpty || classification == 'Unclassified') {
        finding(
          'Blocking',
          'Place-of-supply tax is unclassified',
          itemName,
          'Set the supplier and customer state, then correct the tax split.',
        );
      } else if (classification == 'Inter-state' &&
          (cgst.abs() > .01 || sgst.abs() > .01)) {
        finding(
          'Blocking',
          'Inter-state line contains CGST/SGST',
          itemName,
          'Review place of supply and tax split.',
        );
      } else if (classification == 'Intra-state' &&
          (igst.abs() > .01 || (cgst - sgst).abs() > .01)) {
        finding(
          'Blocking',
          'Intra-state line has an inconsistent tax split',
          itemName,
          'Review place of supply and ensure CGST and SGST are consistent.',
        );
      }
      final actualTax = cgst + sgst + igst;
      final expectedTax = taxable * rate / 100;
      if ((actualTax - expectedTax).abs() > .02) {
        finding(
          'Review',
          'Tax total differs from taxable value and rate',
          '$itemName: expected ${expectedTax.toStringAsFixed(2)}, recorded ${actualTax.toStringAsFixed(2)}',
          'Verify discounts, tax rate, and tax amounts against the source invoice.',
        );
      }
    }
  }

  for (final omitted in [
    'Exports and SEZ supplies',
    'B2C state summaries and threshold classification',
    'Advances and advance adjustments',
    'E-commerce operator supplies',
    'Amendments to previously reported documents',
    'Recipient UIN cases and GSTN HSN-master validation',
    'GSTR-3B filing and return submission',
    'E-invoice IRN generation and e-way bill generation',
  ]) {
    rows.add([
      'Return coverage',
      '',
      'Not supported',
      omitted,
      'This app does not collect or calculate these return sections.',
      'Review and complete this section in the GST Portal or current GSTN Returns Offline Tool.',
    ]);
  }
  if (rows.length == 1) {
    rows.add([
      'Outward documents',
      '',
      'Ready for review',
      'No data-quality findings',
      'No supported outward-document issues were detected.',
      'Compare all return sections with source records and validate in GSTN tools.',
    ]);
  }
  return rows;
}

String _gstDocumentNumber(Map document) =>
    '${document['sourceVoucherNumber'] ?? document['number'] ?? ''}';

String _date(dynamic value) {
  final date = DateTime.tryParse('${value ?? ''}');
  if (date == null) return '${value ?? ''}';
  return '${date.year.toString().padLeft(4, '0')}-${date.month.toString().padLeft(2, '0')}-${date.day.toString().padLeft(2, '0')}';
}

bool _withinDateRange(dynamic value, DateTime? from, DateTime? through) {
  if (from == null && through == null) return true;
  final parsed = DateTime.tryParse('${value ?? ''}');
  if (parsed == null) return false;
  final date = DateTime(parsed.year, parsed.month, parsed.day);
  if (from != null &&
      date.isBefore(DateTime(from.year, from.month, from.day))) {
    return false;
  }
  if (through != null &&
      date.isAfter(DateTime(through.year, through.month, through.day))) {
    return false;
  }
  return true;
}

String _state(dynamic state, dynamic gstin) {
  final value = '${state ?? ''}'.trim();
  if (RegExp(r'^\d{2}$').hasMatch(value)) return value;
  final number = '${gstin ?? ''}';
  return number.length >= 2 &&
          RegExp(r'^\d{2}$').hasMatch(number.substring(0, 2))
      ? number.substring(0, 2)
      : '';
}

double _number(dynamic value) => value is num
    ? value.toDouble()
    : double.tryParse('${value ?? ''}'.replaceAll(',', '').trim()) ?? 0;
