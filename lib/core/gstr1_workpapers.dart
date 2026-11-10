import 'gst_registrations.dart';
import 'gst_treatment.dart';

/// Builds reviewable GSTR-1 workpapers for the sections supported by Aangan's
/// saved domestic sales and sales-return data. This is not a GSTN upload file.
List<List<String>> buildGstr1WorkpaperReport(
  Map<String, dynamic> data, {
  DateTime? from,
  DateTime? through,
  String? businessGstin,
}) {
  final business = data['business'] as Map? ?? const {};
  final contacts = (data['contacts'] as List? ?? const []).cast<Map>();
  final rows = <List<String>>[
    [
      'Section',
      'Period',
      'Supplier GSTIN',
      'Document number',
      'Document date',
      'Recipient GSTIN',
      'Recipient name',
      'Place of supply',
      'HSN/SAC',
      'Description',
      'Unit',
      'Quantity',
      'GST rate',
      'Taxable value',
      'CGST',
      'SGST',
      'IGST',
      'Cess',
      'Invoice / note value',
      'Review note',
    ],
  ];
  final defaultGstin = '${business['gstin'] ?? ''}'.trim().toUpperCase();
  final selectedGstin = businessGstin?.trim().toUpperCase();
  final salesById = {
    for (final sale in (data['sales'] as List? ?? const []).whereType<Map>())
      '${sale['id']}': sale,
  };
  Map? contactFor(dynamic id) =>
      contacts.where((contact) => contact['id'] == id).firstOrNull;

  for (final sale in (data['sales'] as List? ?? const []).cast<Map>()) {
    final date = _parseDate(sale['date']);
    if (date == null || !_inRange(date, from, through)) continue;
    final supplier = '${sale['businessGstin'] ?? defaultGstin}'
        .trim()
        .toUpperCase();
    if (selectedGstin != null &&
        selectedGstin.isNotEmpty &&
        supplier != selectedGstin) {
      continue;
    }
    final contact = contactFor(sale['contactId']);
    final recipient = '${contact?['gstin'] ?? ''}'.trim().toUpperCase();
    final pos = _state(contact?['gstState'], recipient);
    final issuerState = _state(
      business['gstState'] ?? sale['businessGstState'],
      supplier,
    );
    final interstate =
        issuerState.isNotEmpty && pos.isNotEmpty && issuerState != pos;
    final registered = recipient.isNotEmpty;
    final invoiceValue = _number(sale['amount']);
    // GST Portal applies the INR 1 lakh cutoff from Aug 2024; earlier periods
    // used INR 2.5 lakh for inter-state B2CL classification.
    final b2clThreshold = date.isBefore(DateTime(2024, 8))
        ? 250000.0
        : 100000.0;
    final taxableSection = registered
        ? 'B2B'
        : (interstate && invoiceValue > b2clThreshold ? 'B2CL' : 'B2CS-DETAIL');
    final items = (sale['items'] as List?)?.whereType<Map>().toList() ?? [sale];
    for (final item in items) {
      final treatment = gstTreatment(item);
      final section = treatment == 'Taxable'
          ? taxableSection
          : _table8DetailSection(treatment);
      rows.add(
        _workpaperRow(
          section: section,
          date: date,
          supplier: supplier,
          document: _documentNumber(sale),
          recipient: recipient,
          recipientName: '${contact?['name'] ?? sale['contact'] ?? ''}',
          pos: pos,
          item: item,
          invoiceValue: invoiceValue,
          reviewNote: _reviewNote(supplier, pos, issuerState, item),
        ),
      );
    }
    final ecoGstin = '${sale['eCommerceGstin'] ?? ''}'.trim().toUpperCase();
    final ecoLiability = '${sale['eCommerceLiability'] ?? ''}'.trim();
    if (ecoGstin.isNotEmpty && {'TCS', '9(5)'}.contains(ecoLiability)) {
      for (final item in items) {
        rows.add(
          _workpaperRow(
            section: 'ECO14-$ecoLiability',
            date: date,
            supplier: supplier,
            document: _documentNumber(sale),
            recipient: ecoGstin,
            recipientName: 'E-commerce operator GSTIN',
            pos: pos,
            item: item,
            invoiceValue: invoiceValue,
            reviewNote: 'Reconcile operator summary and credit/debit notes with GSTN Table 14.',
          ),
        );
      }
    }
  }

  for (final note in (data['returns'] as List? ?? const []).cast<Map>()) {
    if (note['kind'] != 'sale') continue;
    final date = _parseDate(note['date']);
    if (date == null || !_inRange(date, from, through)) continue;
    final supplier = '${note['businessGstin'] ?? defaultGstin}'
        .trim()
        .toUpperCase();
    if (selectedGstin != null &&
        selectedGstin.isNotEmpty &&
        supplier != selectedGstin) {
      continue;
    }
    final contact = contactFor(note['contactId']);
    final recipient = '${contact?['gstin'] ?? ''}'.trim().toUpperCase();
    final pos = _state(contact?['gstState'], recipient);
    final section = recipient.isEmpty ? 'CDNUR' : 'CDNR';
    final items =
        (note['items'] as List?)?.whereType<Map>().toList() ?? const [];
    final original = salesById['${note['originalId']}'];
    final ecoGstin = '${original?['eCommerceGstin'] ?? ''}'
        .trim()
        .toUpperCase();
    final ecoLiability = '${original?['eCommerceLiability'] ?? ''}'.trim();
    for (final item in items) {
      final treatment = gstTreatment(item);
      final noteItem = <String, dynamic>{
        ...item,
        'quantity': _number(item['quantity']).abs(),
        'taxable': _number(item['taxable']).abs(),
        'cgst': _number(item['cgst']).abs(),
        'sgst': _number(item['sgst']).abs(),
        'igst': _number(item['igst']).abs(),
        'cess': _number(item['cess']).abs(),
        'amount': _number(item['amount']).abs(),
      };
      rows.add(
        _workpaperRow(
          section: treatment == 'Taxable'
              ? section
              : _table8DetailSection(treatment, creditNote: true),
          date: date,
          supplier: supplier,
          document: '${note['number'] ?? ''}',
          recipient: recipient,
          recipientName: '${contact?['name'] ?? note['contact'] ?? ''}',
          pos: pos,
          item: noteItem,
          invoiceValue: _number(note['amount']).abs(),
          reviewNote: 'Credit note workpaper; verify original reporting period and note type.',
        ),
      );
      if (ecoGstin.isNotEmpty && {'TCS', '9(5)'}.contains(ecoLiability)) {
        final negativeItem = <String, dynamic>{
          ...noteItem,
          for (final field in const [
            'quantity',
            'taxable',
            'cgst',
            'sgst',
            'igst',
            'cess',
            'amount',
          ])
            field: -_number(noteItem[field]),
        };
        rows.add(
          _workpaperRow(
            section: 'ECO14-$ecoLiability',
            date: date,
            supplier: supplier,
            document: '${note['number'] ?? ''}',
            recipient: ecoGstin,
            recipientName: 'E-commerce operator GSTIN',
            pos: pos,
            item: negativeItem,
            invoiceValue: -_number(note['amount']).abs(),
            reviewNote: 'Linked sales return reduces the Table 14 operator summary; reconcile against GSTN.',
          ),
        );
      }
    }
  }

  for (final payment in (data['payments'] as List? ?? const []).cast<Map>()) {
    if (payment['type'] != 'Received') continue;
    final advance = payment['gstr1ServiceAdvance'] as Map?;
    if (advance == null) continue;
    final receiptDate = _parseDate(payment['date']);
    if (receiptDate == null) continue;
    final includeReceipt = _inRange(receiptDate, from, through);
    final supplier = '${advance['businessGstin'] ?? defaultGstin}'
        .trim()
        .toUpperCase();
    if (selectedGstin != null &&
        selectedGstin.isNotEmpty &&
        supplier != selectedGstin) {
      continue;
    }
    final pos = '${advance['placeOfSupply'] ?? ''}'.trim();
    final supplierRegistration = gstRegistrationsForBusiness(business)
        .where((registration) => registration['gstin'] == supplier)
        .firstOrNull;
    final issuer = _state(
      supplierRegistration?['gstState'] ?? business['gstState'],
      supplier,
    );
    final rate = _number(advance['taxRate']);
    final originalTaxable = _number(advance['taxableValue']);
    final originalCess = _number(advance['cess']);
    final adjustments = (advance['adjustments'] as List? ?? const [])
        .whereType<Map>()
        .toList();
    final samePeriodAdjustments = adjustments.where((entry) {
      final date = _parseDate(entry['invoiceDate']);
      return date != null && _samePeriod(date, receiptDate);
    });
    final samePeriodTaxable = samePeriodAdjustments.fold<double>(
      0,
      (sum, entry) => sum + _number(entry['taxableValue']),
    );
    final samePeriodCess = samePeriodAdjustments.fold<double>(
      0,
      (sum, entry) => sum + _number(entry['cess']),
    );
    final reportedAdvance = _money(originalTaxable - samePeriodTaxable);
    if (includeReceipt && reportedAdvance > 0) {
      rows.add(
        _workpaperRow(
          section: 'TABLE11A-DETAIL',
          date: receiptDate,
          supplier: supplier,
          document: '${payment['note'] ?? payment['id'] ?? ''}',
          recipient: '',
          recipientName: '${payment['contact'] ?? ''}',
          pos: pos,
          item: _advanceTaxItem(
            taxable: reportedAdvance,
            rate: rate,
            cess: _money(originalCess - samePeriodCess),
            interstate: issuer.isNotEmpty && pos.isNotEmpty && issuer != pos,
          ),
          invoiceValue: reportedAdvance,
          reviewNote:
              (advance['reviewNote'] ??
                      'Explicitly marked taxable service advance; reconcile time of supply and Table 11 reporting.')
                  .toString(),
        ),
      );
    }
    for (final adjustment in adjustments) {
      final invoiceDate = _parseDate(adjustment['invoiceDate']);
      if (invoiceDate == null ||
          _samePeriod(invoiceDate, receiptDate) ||
          !_inRange(invoiceDate, from, through)) {
        continue;
      }
      final taxable = _number(adjustment['taxableValue']);
      if (taxable <= 0) continue;
      rows.add(
        _workpaperRow(
          section: 'TABLE11B-DETAIL',
          date: invoiceDate,
          supplier: supplier,
          document: '${adjustment['invoiceNumber'] ?? ''}',
          recipient: '',
          recipientName: '${payment['contact'] ?? ''}',
          pos: pos,
          item: _advanceTaxItem(
            taxable: taxable,
            rate: rate,
            cess: _number(adjustment['cess']),
            interstate: issuer.isNotEmpty && pos.isNotEmpty && issuer != pos,
          ),
          invoiceValue: taxable,
          reviewNote:
              'Advance received ${_isoDate(receiptDate)}; adjustment linked to the later invoice.',
        ),
      );
    }
  }

  for (final supply
      in (data['ecommerceOperatorSupplies'] as List? ?? const [])
          .whereType<Map>()) {
    final date = _parseDate(supply['supplyDate']);
    if (date == null || !_inRange(date, from, through)) continue;
    final supplier = '${supply['businessGstin'] ?? defaultGstin}'
        .trim()
        .toUpperCase();
    if (selectedGstin != null &&
        selectedGstin.isNotEmpty &&
        supplier != selectedGstin) {
      continue;
    }
    final row = <String>[
      'TABLE15-${supply['section'] ?? ''}',
      _period(date),
      supplier,
      '${supply['documentNumber'] ?? ''}',
      _isoDate(_parseDate(supply['documentDate']) ?? date),
      '${supply['recipientGstin'] ?? ''}',
      'E-commerce operator supply',
      '${supply['placeOfSupply'] ?? ''}',
      '${supply['hsn'] ?? ''}',
      '${supply['description'] ?? ''}',
      '${supply['unit'] ?? ''}',
      _number(supply['quantity']).toString(),
      _number(supply['taxRate']).toString(),
      _number(supply['taxableValue']).toStringAsFixed(2),
      _number(supply['cgst']).toStringAsFixed(2),
      _number(supply['sgst']).toStringAsFixed(2),
      _number(supply['igst']).toStringAsFixed(2),
      _number(supply['cess']).toStringAsFixed(2),
      _number(supply['documentValue']).toStringAsFixed(2),
      'Table 15 operator-side review workpaper; verify current GSTN classification and template.',
    ];
    rows.add(row);
  }

  rows.addAll(_buildB2csSummary(rows));
  rows.addAll(_buildTable8Summary(rows));
  rows.addAll(_buildTable11Summaries(rows));
  rows.addAll(_buildEcommerceSummary(rows));
  rows.addAll(_buildHsnRows(rows));
  return rows;
}

Map<String, dynamic> _advanceTaxItem({
  required double taxable,
  required double rate,
  required double cess,
  required bool interstate,
}) {
  final totalTax = _money(taxable * rate / 100);
  final cgst = interstate ? 0.0 : _money(totalTax / 2);
  final sgst = interstate ? 0.0 : _money(totalTax - cgst);
  return {
    'product': 'Service advance',
    'unit': '',
    'quantity': 0,
    'taxRate': rate,
    'taxable': taxable,
    'cgst': cgst,
    'sgst': sgst,
    'igst': interstate ? totalTax : 0.0,
    'cess': cess,
    'amount': _money(taxable + totalTax + cess),
  };
}

List<List<String>> _buildTable11Summaries(List<List<String>> source) {
  final groups = <String, Map<String, dynamic>>{};
  for (final row in source.skip(1)) {
    if (row[0] != 'TABLE11A-DETAIL' && row[0] != 'TABLE11B-DETAIL') continue;
    final summarySection = row[0].replaceFirst('-DETAIL', '-SUMMARY');
    final key = [summarySection, row[1], row[2], row[7], row[12]].join('|');
    final group = groups.putIfAbsent(
      key,
      () => {
        'section': summarySection,
        'period': row[1],
        'supplier': row[2],
        'pos': row[7],
        'rate': row[12],
        'taxable': 0.0,
        'cgst': 0.0,
        'sgst': 0.0,
        'igst': 0.0,
        'cess': 0.0,
      },
    );
    for (final field in const <(String, int)>[
      ('taxable', 13),
      ('cgst', 14),
      ('sgst', 15),
      ('igst', 16),
      ('cess', 17),
    ]) {
      group[field.$1] = _number(group[field.$1]) + _number(row[field.$2]);
    }
  }
  return [
    for (final group in groups.values)
      [
        '${group['section']}',
        '${group['period']}',
        '${group['supplier']}',
        '',
        '',
        '',
        '',
        '${group['pos']}',
        '',
        'Taxable service advances',
        '',
        '',
        '${group['rate']}',
        for (final field in const ['taxable', 'cgst', 'sgst', 'igst', 'cess'])
          _number(group[field]).toStringAsFixed(2),
        '',
        'Aangan working summary for GSTR-1 Table 11; validate against time-of-supply records.',
      ],
  ];
}

bool _samePeriod(DateTime first, DateTime second) =>
    first.year == second.year && first.month == second.month;

double _money(double amount) => (amount * 100).roundToDouble() / 100;

List<List<String>> _buildEcommerceSummary(List<List<String>> source) {
  final groups = <String, Map<String, dynamic>>{};
  for (final row in source.skip(1)) {
    if (row[0] != 'ECO14-TCS' && row[0] != 'ECO14-9(5)') continue;
    final key = [row[0], row[1], row[2], row[5]].join('|');
    final group = groups.putIfAbsent(
      key,
      () => {
        'section': row[0],
        'period': row[1],
        'supplier': row[2],
        'operator': row[5],
        'taxable': 0.0,
        'cgst': 0.0,
        'sgst': 0.0,
        'igst': 0.0,
        'cess': 0.0,
      },
    );
    for (final field in const <(String, int)>[
      ('taxable', 13),
      ('cgst', 14),
      ('sgst', 15),
      ('igst', 16),
      ('cess', 17),
    ]) {
      group[field.$1] = _number(group[field.$1]) + _number(row[field.$2]);
    }
  }
  return [
    for (final group in groups.values)
      [
        '${group['section']}-SUMMARY',
        '${group['period']}',
        '${group['supplier']}',
        '',
        '',
        '${group['operator']}',
        'E-commerce operator GSTIN',
        '',
        '',
        'GSTR-1 Table 14 supplies',
        '',
        '',
        '',
        for (final field in const ['taxable', 'cgst', 'sgst', 'igst', 'cess'])
          _number(group[field]).toStringAsFixed(2),
        '',
        'Summary by operator GSTIN; reconcile against operator statements and GSTN before filing.',
      ],
  ];
}

String _table8DetailSection(String treatment, {bool creditNote = false}) =>
    'TABLE8-${creditNote ? 'CREDIT-' : ''}${treatment.toUpperCase().replaceAll('-', '')}';

List<List<String>> _buildTable8Summary(List<List<String>> source) {
  final groups = <String, Map<String, dynamic>>{};
  for (final row in source.skip(1)) {
    final section = row[0];
    final isCredit = section.startsWith('TABLE8-CREDIT-');
    if (!section.startsWith('TABLE8-')) continue;
    final treatment = section
        .replaceFirst('TABLE8-CREDIT-', '')
        .replaceFirst('TABLE8-', '');
    final recipientRegistered = row[5].trim().isNotEmpty;
    final supplierState = row[2].length >= 2 ? row[2].substring(0, 2) : '';
    final placeOfSupply = row[7].trim();
    final supplySide = supplierState.isEmpty || placeOfSupply.isEmpty
        ? 'Place of supply needs review'
        : supplierState == placeOfSupply
        ? 'Intra-state'
        : 'Inter-state';
    final registration = recipientRegistered ? 'registered' : 'unregistered';
    final category = supplySide == 'Place of supply needs review'
        ? supplySide
        : '$supplySide to $registration person';
    final key = [row[1], row[2], row[7], treatment, category].join('|');
    final group = groups.putIfAbsent(
      key,
      () => {
        'period': row[1],
        'supplier': row[2],
        'pos': row[7],
        'treatment': treatment,
        'category': category,
        'value': 0.0,
      },
    );
    group['value'] =
        _number(group['value']) + (isCredit ? -1 : 1) * _number(row[13]);
  }
  return [
    for (final group in groups.values)
      [
        'TABLE8-SUMMARY',
        '${group['period']}',
        '${group['supplier']}',
        '${group['category']}',
        '',
        '',
        '',
        '${group['pos']}',
        '${group['treatment']}',
        'Table 8 no-liability supplies',
        '',
        '',
        '0',
        '0.00',
        '0.00',
        '0.00',
        '0.00',
        '0.00',
        _number(group['value']).toStringAsFixed(2),
        'Net of recorded sales credit notes; confirm classification before filing.',
      ],
  ];
}

List<String> _workpaperRow({
  required String section,
  required DateTime date,
  required String supplier,
  required String document,
  required String recipient,
  required String recipientName,
  required String pos,
  required Map item,
  required double invoiceValue,
  required String reviewNote,
}) => [
  section,
  '${date.year.toString().padLeft(4, '0')}-${date.month.toString().padLeft(2, '0')}',
  supplier,
  document,
  _isoDate(date),
  recipient,
  recipientName,
  pos,
  '${item['hsn'] ?? ''}',
  '${item['product'] ?? ''}',
  '${item['unit'] ?? ''}',
  _number(item['quantity']).toString(),
  _number(item['taxRate']).toString(),
  _number(item['taxable'] ?? (_number(item['amount']) - _number(item['tax'])))
      .toStringAsFixed(2),
  _number(item['cgst']).toStringAsFixed(2),
  _number(item['sgst']).toStringAsFixed(2),
  _number(item['igst']).toStringAsFixed(2),
  _number(item['cess']).toStringAsFixed(2),
  invoiceValue.toStringAsFixed(2),
  reviewNote,
];

List<List<String>> _buildHsnRows(List<List<String>> source) {
  final groups = <String, Map<String, dynamic>>{};
  for (final row in source.skip(1)) {
    if (row[0] == 'HSN-B2B' ||
        row[0] == 'HSN-B2C' ||
        row[0] == 'B2CS-SUMMARY' ||
        row[0] == 'TABLE8-SUMMARY' ||
        row[0].startsWith('TABLE11-') ||
        row[0].startsWith('ECO14-')) {
      continue;
    }
    final hsn = row[8].trim();
    if (hsn.isEmpty) continue;
    final section = row[5].trim().isNotEmpty ? 'HSN-B2B' : 'HSN-B2C';
    final key = [section, row[1], row[2], row[8], row[10], row[12]].join('|');
    final group = groups.putIfAbsent(
      key,
      () => {
        'section': section,
        'period': row[1],
        'supplier': row[2],
        'hsn': row[8],
        'unit': row[10],
        'quantity': 0.0,
        'rate': _number(row[12]),
        'taxable': 0.0,
        'cgst': 0.0,
        'sgst': 0.0,
        'igst': 0.0,
        'cess': 0.0,
      },
    );
    final isCreditNote =
        row[0] == 'CDNR' ||
        row[0] == 'CDNUR' ||
        row[0].startsWith('TABLE8-CREDIT-');
    final sign = isCreditNote ? -1 : 1;
    group['quantity'] = _number(group['quantity']) + sign * _number(row[11]);
    for (final field in ['taxable', 'cgst', 'sgst', 'igst', 'cess']) {
      final index = {
        'taxable': 13,
        'cgst': 14,
        'sgst': 15,
        'igst': 16,
        'cess': 17,
      }[field]!;
      group[field] = _number(group[field]) + sign * _number(row[index]);
    }
  }
  return [
    for (final group in groups.values)
      [
        '${group['section']}',
        '${group['period']}',
        '${group['supplier']}',
        '',
        '',
        '',
        '',
        '',
        '${group['hsn']}',
        'HSN summary',
        '${group['unit']}',
        _number(group['quantity']).toString(),
        _number(group['rate']).toString(),
        _number(group['taxable']).toStringAsFixed(2),
        _number(group['cgst']).toStringAsFixed(2),
        _number(group['sgst']).toStringAsFixed(2),
        _number(group['igst']).toStringAsFixed(2),
        _number(group['cess']).toStringAsFixed(2),
        '',
        'Aggregated from recorded documents; reconcile with applicable HSN rules.',
      ],
  ];
}

List<List<String>> _buildB2csSummary(List<List<String>> source) {
  final groups = <String, Map<String, dynamic>>{};
  for (final row in source.skip(1).where((row) => row[0] == 'B2CS-DETAIL')) {
    final key = [row[1], row[2], row[7], row[12]].join('|');
    final group = groups.putIfAbsent(
      key,
      () => {
        'period': row[1],
        'supplier': row[2],
        'pos': row[7],
        'rate': _number(row[12]),
        'taxable': 0.0,
        'cgst': 0.0,
        'sgst': 0.0,
        'igst': 0.0,
        'cess': 0.0,
        'value': 0.0,
      },
    );
    for (final pair in const <(String, int)>[
      ('taxable', 13),
      ('cgst', 14),
      ('sgst', 15),
      ('igst', 16),
      ('cess', 17),
      ('value', 18),
    ]) {
      group[pair.$1] = _number(group[pair.$1]) + _number(row[pair.$2]);
    }
  }
  return [
    for (final group in groups.values)
      [
        'B2CS-SUMMARY',
        '${group['period']}',
        '${group['supplier']}',
        '',
        '',
        '',
        '',
        '${group['pos']}',
        '',
        'Consolidated taxable outward supplies',
        '',
        '',
        _number(group['rate']).toString(),
        _number(group['taxable']).toStringAsFixed(2),
        _number(group['cgst']).toStringAsFixed(2),
        _number(group['sgst']).toStringAsFixed(2),
        _number(group['igst']).toStringAsFixed(2),
        _number(group['cess']).toStringAsFixed(2),
        _number(group['value']).toStringAsFixed(2),
        'Consolidated by period, supplier, place of supply, and rate.',
      ],
  ];
}

String _reviewNote(String supplier, String pos, String issuerState, Map item) {
  final notes = <String>[];
  if (!isValidGstin(supplier)) notes.add('Supplier GSTIN needs review');
  if (pos.isEmpty || issuerState.isEmpty) {
    notes.add('Place of supply needs review');
  }
  if ('${item['hsn'] ?? ''}'.trim().isEmpty) notes.add('HSN/SAC missing');
  return notes.join('; ');
}

String _state(dynamic value, String gstin) {
  // A branch GSTIN's state code wins over the default business state.
  final fromGstin = gstin.length >= 2 ? gstin.substring(0, 2) : '';
  if (RegExp(r'^\d{2}$').hasMatch(fromGstin)) return fromGstin;
  final explicit = '${value ?? ''}'.trim();
  if (RegExp(r'^\d{2}$').hasMatch(explicit)) return explicit;
  return '';
}

String _documentNumber(Map document) =>
    '${document['sourceVoucherNumber'] ?? document['number'] ?? ''}';

DateTime? _parseDate(dynamic value) => DateTime.tryParse('${value ?? ''}');

bool _inRange(DateTime date, DateTime? from, DateTime? through) {
  final day = DateTime(date.year, date.month, date.day);
  if (from != null && day.isBefore(DateTime(from.year, from.month, from.day))) {
    return false;
  }
  if (through != null &&
      day.isAfter(DateTime(through.year, through.month, through.day))) {
    return false;
  }
  return true;
}

String _isoDate(DateTime date) =>
    '${date.year.toString().padLeft(4, '0')}-${date.month.toString().padLeft(2, '0')}-${date.day.toString().padLeft(2, '0')}';

String _period(DateTime date) =>
    '${date.year.toString().padLeft(4, '0')}-${date.month.toString().padLeft(2, '0')}';

double _number(dynamic value) {
  if (value is num) return value.toDouble();
  return double.tryParse('${value ?? ''}') ?? 0;
}
