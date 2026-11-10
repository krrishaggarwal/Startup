import 'gst_treatment.dart';

/// Builds a GSTR-3B reconciliation workpaper from saved transactions.
/// It deliberately separates invoices and credit notes and never labels
/// recorded purchase tax as eligible ITC.
List<List<String>> buildGstr3bWorkpaperReport(
  Map<String, dynamic> data, {
  DateTime? from,
  DateTime? through,
  String? businessGstin,
}) {
  final business = data['business'] as Map? ?? const {};
  final defaultGstin = '${business['gstin'] ?? ''}'.trim().toUpperCase();
  final selectedGstin = businessGstin?.trim().toUpperCase();
  final groups = <String, Map<String, dynamic>>{};
  final sales = (data['sales'] as List? ?? const []).cast<Map>().toList();
  final salesById = {for (final sale in sales) '${sale['id'] ?? ''}': sale};

  void addDocument({
    required Map document,
    required String category,
    required double sign,
    required bool includeInwardTax,
  }) {
    final date = DateTime.tryParse('${document['date'] ?? ''}');
    if (date == null || !_inRange(date, from, through)) return;
    final gstin = '${document['businessGstin'] ?? defaultGstin}'
        .trim()
        .toUpperCase();
    if (selectedGstin != null &&
        selectedGstin.isNotEmpty &&
        gstin != selectedGstin) {
      return;
    }
    final month =
        '${date.year.toString().padLeft(4, '0')}-${date.month.toString().padLeft(2, '0')}';
    final items =
        (document['items'] as List?)?.whereType<Map>().toList() ?? [document];
    final touchedGroups = <Map>{};
    for (final item in items) {
      final taxRate = _number(item['taxRate']);
      final treatment = gstTreatment(item);
      var itemCategory = category;
      if (!includeInwardTax && treatment != 'Taxable') {
        final creditNote = category.startsWith('Sales credit notes');
        if (treatment == 'Non-GST') {
          itemCategory = creditNote
              ? 'Sales credit notes — non-GST adjustment · GSTR-3B 3.1(e)'
              : 'Outward non-GST supplies — GSTR-1 Table 8 / GSTR-3B 3.1(e)';
        } else {
          itemCategory = creditNote
              ? 'Sales credit notes — nil-rated/exempt adjustment · GSTR-3B 3.1(c)'
              : 'Outward nil-rated/exempt supplies — GSTR-1 Table 8 / GSTR-3B 3.1(c)';
        }
      }
      final key = '$month|$gstin|$itemCategory';
      final group = groups.putIfAbsent(
        key,
        () => {
          'month': month,
          'gstin': gstin,
          'category': itemCategory,
          'taxable': 0.0,
          'cgst': 0.0,
          'sgst': 0.0,
          'igst': 0.0,
          'cess': 0.0,
          'documents': <String>{},
          'notes': <String>{},
        },
      );
      touchedGroups.add(group);
      if (taxRate == 0) {
        (group['notes'] as Set<String>).add(
          includeInwardTax
              ? 'Recorded supplier-line treatment: $treatment; review against the source invoice; no ITC eligibility is inferred.'
              : 'Recorded outward treatment: $treatment; confirm the applicable return classification and source values.',
        );
      }
      if (itemCategory.startsWith('E-commerce 9(5) supplier')) {
        (group['notes'] as Set<String>).add(
          'Supplier reports this value in GSTR-1 Table 14(b), which maps to GSTR-3B Table 3.1.1(ii); the ECO pays the tax. Do not include it in the supplier tax payable total.',
        );
      }
      if (includeInwardTax && '${item['taxType'] ?? ''}' == 'Unclassified') {
        (group['notes'] as Set<String>).add(
          'Unclassified tax split; reconcile against the supplier invoice.',
        );
      }
      group['taxable'] = _number(group['taxable']) + sign * _taxable(item);
      group['cgst'] = _number(group['cgst']) + sign * _number(item['cgst']);
      group['sgst'] = _number(group['sgst']) + sign * _number(item['sgst']);
      group['igst'] = _number(group['igst']) + sign * _number(item['igst']);
      group['cess'] = _number(group['cess']) + sign * _number(item['cess']);
    }
    for (final group in touchedGroups) {
      (group['documents'] as Set<String>).add(
        '${document['id'] ?? document['number'] ?? document['date']}',
      );
    }
  }

  for (final sale in sales) {
    final operatorPaysTax =
        '${sale['eCommerceLiability'] ?? ''}'.trim() == '9(5)' &&
        '${sale['eCommerceGstin'] ?? ''}'.trim().isNotEmpty;
    addDocument(
      document: sale,
      category: operatorPaysTax
          ? 'E-commerce 9(5) supplier supplies — GSTR-1 Table 14(b) / GSTR-3B 3.1.1(ii)'
          : 'Outward invoices — reconcile to GSTR-1 and table 3.1(a)',
      sign: 1,
      includeInwardTax: false,
    );
  }
  for (final purchase in (data['purchases'] as List? ?? const []).cast<Map>()) {
    addDocument(
      document: purchase,
      category: 'Recorded purchase tax — reconciliation only, not eligible ITC',
      sign: 1,
      includeInwardTax: true,
    );
  }
  for (final note in (data['returns'] as List? ?? const []).cast<Map>()) {
    final isSaleReturn = note['kind'] == 'sale';
    final originalSale = salesById['${note['originalId'] ?? ''}'];
    final operatorPaysTax =
        isSaleReturn &&
        '${originalSale?['eCommerceLiability'] ?? ''}'.trim() == '9(5)' &&
        '${originalSale?['eCommerceGstin'] ?? ''}'.trim().isNotEmpty;
    addDocument(
      document: note,
      category: isSaleReturn
          ? operatorPaysTax
                ? 'E-commerce 9(5) supplier credit notes — GSTR-1 Table 14(b) / GSTR-3B 3.1.1(ii)'
                : 'Sales credit notes — review adjustment to outward tax'
          : 'Purchase returns — review adjustment to recorded input tax',
      sign: -1,
      includeInwardTax: !isSaleReturn,
    );
  }

  // Operator-side e-commerce liabilities are sourced from the separate
  // Table 15 register. Keep them apart from supplier sales under section 9(5).
  for (final supply
      in (data['ecommerceOperatorSupplies'] as List? ?? const [])
          .whereType<Map>()) {
    final date = DateTime.tryParse('${supply['supplyDate'] ?? ''}');
    if (date == null || !_inRange(date, from, through)) continue;
    final gstin = '${supply['businessGstin'] ?? defaultGstin}'
        .trim()
        .toUpperCase();
    if (selectedGstin != null &&
        selectedGstin.isNotEmpty &&
        gstin != selectedGstin) {
      continue;
    }
    final month =
        '${date.year.toString().padLeft(4, '0')}-${date.month.toString().padLeft(2, '0')}';
    final category =
        'E-commerce operator liability · Table 15 ${supply['section'] ?? ''} / GSTR-3B 3.1.1(i)';
    final key = '$month|$gstin|$category';
    final group = groups.putIfAbsent(
      key,
      () => {
        'month': month,
        'gstin': gstin,
        'category': category,
        'taxable': 0.0,
        'cgst': 0.0,
        'sgst': 0.0,
        'igst': 0.0,
        'cess': 0.0,
        'documents': <String>{},
        'notes': <String>{},
      },
    );
    group['taxable'] =
        _number(group['taxable']) + _number(supply['taxableValue']);
    group['igst'] = _number(group['igst']) + _number(supply['igst']);
    group['cgst'] = _number(group['cgst']) + _number(supply['cgst']);
    group['sgst'] = _number(group['sgst']) + _number(supply['sgst']);
    group['cess'] = _number(group['cess']) + _number(supply['cess']);
    (group['documents'] as Set<String>).add(
      '${supply['documentNumber'] ?? supply['id'] ?? ''}',
    );
    (group['notes'] as Set<String>).add(
      'Operator-side Table 15 review entry; reconcile liability and tax heads with current GSTN instructions and source records.',
    );
  }

  // A GSTR-2B statement supplies the portal-side source totals for review.
  // Keep it separate from purchase entries and never treat it as claimed ITC.
  for (final portalRow
      in (data['gst2bRecords'] as List? ?? const []).whereType<Map>().where(
        (row) => (row['statementType'] ?? 'GSTR-2B') == 'GSTR-2B',
      )) {
    final period = '${portalRow['statementPeriod'] ?? ''}';
    final match = RegExp(r'^(\d{4})-(0[1-9]|1[0-2])$').firstMatch(period);
    if (match == null || !_periodInRange(period, from, through)) continue;
    final businessGstin = '${portalRow['businessGstin'] ?? defaultGstin}'
        .trim()
        .toUpperCase();
    if (selectedGstin != null &&
        selectedGstin.isNotEmpty &&
        businessGstin != selectedGstin) {
      continue;
    }
    final month = period;
    final type = '${portalRow['documentType'] ?? 'Invoice'}'.toLowerCase();
    final category = type.contains('credit') || type == 'cn' || type == 'crn'
        ? 'GSTR-2B credit notes — portal adjustment, verify ITC treatment'
        : type.contains('debit') || type == 'dn' || type == 'dbn'
        ? 'GSTR-2B debit notes — portal adjustment, verify ITC treatment'
        : 'GSTR-2B invoices — portal-reported tax, not eligible ITC';
    final key = '$month|$businessGstin|$category';
    final group = groups.putIfAbsent(
      key,
      () => {
        'month': month,
        'gstin': businessGstin,
        'category': category,
        'taxable': 0.0,
        'cgst': 0.0,
        'sgst': 0.0,
        'igst': 0.0,
        'cess': 0.0,
        'documents': <String>{},
        'notes': <String>{},
      },
    );
    group['taxable'] =
        _number(group['taxable']) + _number(portalRow['taxable']);
    group['cgst'] = _number(group['cgst']) + _number(portalRow['cgst']);
    group['sgst'] = _number(group['sgst']) + _number(portalRow['sgst']);
    group['igst'] = _number(group['igst']) + _number(portalRow['igst']);
    group['cess'] = _number(group['cess']) + _number(portalRow['cess']);
    (group['documents'] as Set<String>).add(
      '${portalRow['supplierGstin']}|${portalRow['documentType']}|${portalRow['documentNumber']}',
    );
    (group['notes'] as Set<String>).add(
      'Imported portal statement only; reconcile against purchases and assess eligibility separately.',
    );
  }

  final sorted = groups.values.toList()
    ..sort((a, b) {
      final month = '${a['month']}'.compareTo('${b['month']}');
      if (month != 0) return month;
      final gstin = '${a['gstin']}'.compareTo('${b['gstin']}');
      return gstin != 0
          ? gstin
          : '${a['category']}'.compareTo('${b['category']}');
    });
  final rows = <List<String>>[
    [
      'Return month',
      'Business GSTIN',
      'Workpaper category',
      'Taxable / supply value',
      'IGST',
      'CGST',
      'SGST/UTGST',
      'Cess',
      'Document count',
      'Review notes',
    ],
    for (final group in sorted)
      [
        '${group['month']}',
        '${group['gstin']}',
        '${group['category']}',
        _number(group['taxable']).toStringAsFixed(2),
        _number(group['igst']).toStringAsFixed(2),
        _number(group['cgst']).toStringAsFixed(2),
        _number(group['sgst']).toStringAsFixed(2),
        _number(group['cess']).toStringAsFixed(2),
        '${(group['documents'] as Set<String>).length}',
        (group['notes'] as Set<String>).join(' '),
      ],
  ];
  rows.addAll([
    [
      'Coverage',
      '',
      'Not calculated',
      '',
      '',
      '',
      '',
      '',
      '',
      'Exports and zero-rated supplies; reverse-charge liability; e-commerce operator Table 15/15A records; ITC eligibility, reversals, import/ISD and the GSTR-2B-to-claimed-ITC adjustment; interest, late fees and cash-ledger offsets.',
    ],
    [
      'Coverage',
      '',
      'Not calculated',
      '',
      '',
      '',
      '',
      '',
      '',
      'The app does not generate a GSTR-3B filing payload. Confirm the final figures and tax-head treatment against GST Portal data and source records.',
    ],
  ]);
  return rows;
}

double _taxable(Map item) {
  final explicit = item['taxable'];
  if (explicit != null) return _number(explicit);
  return _number(item['amount']) - _number(item['tax']);
}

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

bool _periodInRange(String period, DateTime? from, DateTime? through) {
  final parts = period.split('-');
  if (parts.length != 2) return false;
  final year = int.tryParse(parts[0]);
  final month = int.tryParse(parts[1]);
  if (year == null || month == null || month < 1 || month > 12) return false;
  final first = DateTime(year, month);
  final last = DateTime(year, month + 1, 0);
  if (from != null &&
      last.isBefore(DateTime(from.year, from.month, from.day))) {
    return false;
  }
  if (through != null &&
      first.isAfter(DateTime(through.year, through.month, through.day))) {
    return false;
  }
  return true;
}

double _number(dynamic value) => value is num
    ? value.toDouble()
    : double.tryParse('${value ?? ''}'.replaceAll(',', '').trim()) ?? 0;
