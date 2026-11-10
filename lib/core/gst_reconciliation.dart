/// Matches the app's purchase register against normalized GSTN document
/// rows. This is a reconciliation aid; it does not decide ITC eligibility.
List<List<String>> buildGstr2bReconciliationReport(
  Map<String, dynamic> data, {
  List<Map<String, dynamic>>? portalRows,
  double tolerance = 0.50,
  DateTime? from,
  DateTime? through,
}) => buildGstrPurchaseReconciliationReport(
  data,
  statementType: 'GSTR-2B',
  portalRows: portalRows,
  tolerance: tolerance,
  from: from,
  through: through,
);

/// Reconciles purchases against one imported GSTN statement source at a time.
/// Older saved rows without a source marker are treated as GSTR-2B.
List<List<String>> buildGstrPurchaseReconciliationReport(
  Map<String, dynamic> data, {
  required String statementType,
  List<Map<String, dynamic>>? portalRows,
  double tolerance = 0.50,
  DateTime? from,
  DateTime? through,
}) {
  if (!{'GSTR-2A', 'GSTR-2B'}.contains(statementType)) {
    throw ArgumentError.value(statementType, 'statementType');
  }
  if (!tolerance.isFinite || tolerance < 0 || tolerance > 10) {
    throw const FormatException('Tax tolerance must be from 0 to 10.');
  }
  if (from != null && through != null && from.isAfter(through)) {
    throw const FormatException('The start date must not follow the end date.');
  }
  final contacts = (data['contacts'] as List? ?? const []).whereType<Map>();
  final contactsById = {
    for (final contact in contacts) '${contact['id']}': contact,
  };
  final defaultBusinessGstin = _cleanGstin(
    (data['business'] as Map?)?['gstin'],
  );
  final purchaseDocs = (data['purchases'] as List? ?? const [])
      .whereType<Map>()
      .where((doc) => doc['legacyImported'] != true)
      .where((doc) => _withinDateRange(doc['date'], from, through))
      .map((doc) => _purchaseDocument(doc, contactsById, defaultBusinessGstin))
      .toList();
  final imported =
      portalRows ??
      (data['gst2bRecords'] as List? ?? const [])
          .whereType<Map>()
          .map((row) => Map<String, dynamic>.from(row))
          .where((row) => (row['statementType'] ?? 'GSTR-2B') == statementType)
          .toList();
  final statementLabel = statementType;
  final rows = <List<String>>[
    [
      'Result',
      'Purchase number',
      '$statementLabel document number',
      'Supplier GSTIN',
      'Purchase date',
      '$statementLabel date',
      '$statementLabel period',
      'Purchase taxable value',
      '$statementLabel taxable value',
      'Tax differences (IGST / CGST / SGST / cess)',
      'Details',
      'Business GSTIN',
    ],
  ];
  final usedPortalRows = <int>{};
  final normalizedPortal = imported
      .where(
        (row) =>
            _withinDateRange(row['documentDate'] ?? row['date'], from, through),
      )
      .map((row) => _portalDocument(row, defaultBusinessGstin))
      .toList();
  final bySupplierAndNumber = <String, List<int>>{};
  final byNumber = <String, List<int>>{};
  final bySupplierDate = <String, List<int>>{};
  for (var i = 0; i < normalizedPortal.length; i++) {
    final portal = normalizedPortal[i];
    if (portal.normalizedNumber.isNotEmpty) {
      byNumber
          .putIfAbsent(
            '${portal.businessGstin}|${portal.normalizedNumber}',
            () => [],
          )
          .add(i);
      if (portal.gstin.isNotEmpty) {
        bySupplierAndNumber
            .putIfAbsent(
              '${portal.businessGstin}|${portal.gstin}|${portal.normalizedNumber}',
              () => [],
            )
            .add(i);
      }
    }
    if (portal.gstin.isNotEmpty && portal.date.isNotEmpty) {
      bySupplierDate
          .putIfAbsent(
            '${portal.businessGstin}|${portal.gstin}|${portal.date}',
            () => [],
          )
          .add(i);
    }
  }

  for (final purchase in purchaseDocs) {
    final candidates = <({int index, int score, List<String> differences})>[];
    final possibleIndices = <int>{
      ...?bySupplierAndNumber['${purchase.businessGstin}|${purchase.gstin}|${purchase.normalizedNumber}'],
      ...?byNumber['${purchase.businessGstin}|${purchase.normalizedNumber}'],
      ...?bySupplierDate['${purchase.businessGstin}|${purchase.gstin}|${purchase.date}'],
    };
    for (final i in possibleIndices) {
      if (usedPortalRows.contains(i)) continue;
      final portal = normalizedPortal[i];
      final comparison = _compare(purchase, portal, tolerance);
      final sameSupplierAndNumber =
          purchase.gstin.isNotEmpty &&
          purchase.gstin == portal.gstin &&
          purchase.normalizedNumber.isNotEmpty &&
          purchase.normalizedNumber == portal.normalizedNumber;
      if (comparison.score >= 4 || sameSupplierAndNumber) {
        candidates.add((
          index: i,
          score: comparison.score,
          differences: comparison.differences,
        ));
      }
    }
    candidates.sort((a, b) => b.score.compareTo(a.score));
    if (candidates.isEmpty ||
        (candidates.length > 1 && candidates[0].score == candidates[1].score)) {
      rows.add([
        'Purchase register not in $statementLabel',
        purchase.number,
        '',
        purchase.gstin,
        purchase.date,
        '',
        '',
        _money(purchase.taxable),
        '',
        '',
        candidates.isEmpty
            ? 'No likely supplier document was found.'
            : 'More than one $statementLabel row is a possible match; review manually.',
        purchase.businessGstin,
      ]);
      continue;
    }

    final match = candidates.first;
    final portal = normalizedPortal[match.index];
    usedPortalRows.add(match.index);
    final status = _matchLabel(match.score, match.differences);
    rows.add([
      status,
      purchase.number,
      portal.number,
      purchase.gstin,
      purchase.date,
      portal.date,
      portal.period,
      _money(purchase.taxable),
      _money(portal.taxable),
      '${_money(portal.igst - purchase.igst)} / ${_money(portal.cgst - purchase.cgst)} / ${_money(portal.sgst - purchase.sgst)} / ${_money(portal.cess - purchase.cess)}',
      match.differences.isEmpty
          ? 'All matching fields agree.'
          : match.differences.join('; '),
      purchase.businessGstin,
    ]);
  }

  for (var i = 0; i < normalizedPortal.length; i++) {
    if (usedPortalRows.contains(i)) continue;
    final portal = normalizedPortal[i];
    rows.add([
      '$statementLabel not in purchase register',
      '',
      portal.number,
      portal.gstin,
      '',
      portal.date,
      portal.period,
      '',
      _money(portal.taxable),
      '',
      'Check whether the document is missing from the purchase register or belongs to another period/entity.',
      portal.businessGstin,
    ]);
  }
  return rows;
}

class _GstDocument {
  const _GstDocument({
    required this.gstin,
    required this.businessGstin,
    required this.type,
    required this.number,
    required this.date,
    required this.period,
    required this.taxable,
    required this.igst,
    required this.cgst,
    required this.sgst,
    required this.cess,
  });

  final String gstin, businessGstin, type, number, date, period;
  final double taxable, igst, cgst, sgst, cess;

  String get normalizedNumber =>
      number.toUpperCase().replaceAll(RegExp(r'[^A-Z0-9]'), '');
}

_GstDocument _purchaseDocument(
  Map doc,
  Map<String, Map> contacts,
  String defaultBusinessGstin,
) {
  final supplier = contacts['${doc['contactId']}'];
  final items = (doc['items'] as List? ?? const []).whereType<Map>();
  final taxable = items.fold<double>(
    0,
    (sum, item) =>
        sum +
        _num(item['taxable'] ?? (_num(item['amount']) - _num(item['tax']))),
  );
  final cgst = items.fold<double>(0, (sum, item) => sum + _num(item['cgst']));
  final sgst = items.fold<double>(0, (sum, item) => sum + _num(item['sgst']));
  final igst = items.fold<double>(0, (sum, item) => sum + _num(item['igst']));
  final cess = items.fold<double>(0, (sum, item) => sum + _num(item['cess']));
  final date = DateTime.tryParse('${doc['date'] ?? ''}');
  return _GstDocument(
    gstin: _cleanGstin(supplier?['gstin']),
    businessGstin: _cleanGstin(doc['businessGstin'] ?? defaultBusinessGstin),
    type: _docType(doc['documentType']),
    number: '${doc['number'] ?? ''}'.trim(),
    date: date == null ? '' : _isoDate(date),
    period: '',
    taxable: taxable,
    igst: igst,
    cgst: cgst,
    sgst: sgst,
    cess: cess,
  );
}

_GstDocument _portalDocument(Map row, String defaultBusinessGstin) {
  final date = _parseDate(row['documentDate'] ?? row['date']);
  return _GstDocument(
    gstin: _cleanGstin(row['supplierGstin'] ?? row['gstin']),
    businessGstin: _cleanGstin(row['businessGstin'] ?? defaultBusinessGstin),
    type: _docType(row['documentType'] ?? row['type']),
    number: '${row['documentNumber'] ?? row['number'] ?? ''}'.trim(),
    date: date == null ? '' : _isoDate(date),
    period: '${row['statementPeriod'] ?? ''}',
    taxable: _num(row['taxable']),
    igst: _num(row['igst']),
    cgst: _num(row['cgst']),
    sgst: _num(row['sgst']),
    cess: _num(row['cess']),
  );
}

({int score, List<String> differences}) _compare(
  _GstDocument purchase,
  _GstDocument portal,
  double tolerance,
) {
  final differences = <String>[];
  var score = 0;
  void compare(bool matches, String label) {
    if (matches) {
      score++;
    } else {
      differences.add(label);
    }
  }

  compare(
    purchase.gstin.isNotEmpty && purchase.gstin == portal.gstin,
    'Supplier GSTIN differs',
  );
  compare(purchase.type == portal.type, 'Document type differs');
  compare(
    purchase.normalizedNumber.isNotEmpty &&
        purchase.normalizedNumber == portal.normalizedNumber,
    'Document number differs',
  );
  compare(
    purchase.date.isNotEmpty && purchase.date == portal.date,
    'Document date differs',
  );
  compare(
    (purchase.taxable - portal.taxable).abs() <= tolerance,
    'Taxable value differs',
  );
  final taxDiffers =
      (purchase.igst - portal.igst).abs() > tolerance ||
      (purchase.cgst - portal.cgst).abs() > tolerance ||
      (purchase.sgst - portal.sgst).abs() > tolerance ||
      (purchase.cess - portal.cess).abs() > tolerance;
  compare(!taxDiffers, 'Tax heads differ');
  // The GSTN utility compares total tax separately from its head-wise split.
  compare(
    ((purchase.igst + purchase.cgst + purchase.sgst + purchase.cess) -
                (portal.igst + portal.cgst + portal.sgst + portal.cess))
            .abs() <=
        tolerance,
    'Total tax differs',
  );
  return (score: score, differences: differences);
}

String _matchLabel(int score, List<String> differences) {
  if (score == 7) return 'Exact match';
  if (score == 6 &&
      differences.any(
        (item) =>
            item == 'Supplier GSTIN differs' || item == 'Document type differs',
      )) {
    return 'Probable match';
  }
  if (score == 6) return 'Partial match';
  return 'Mismatch';
}

String _docType(dynamic value) {
  final type = '${value ?? 'Invoice'}'.trim().toLowerCase();
  if (type.contains('credit') || type == 'crn' || type == 'cn') {
    return 'Credit note';
  }
  if (type.contains('debit') || type == 'dbn' || type == 'dn') {
    return 'Debit note';
  }
  if (type.isEmpty || type.contains('invoice') || type == 'inv') {
    return 'Invoice';
  }
  return type
      .split(RegExp(r'\s+'))
      .map(
        (part) => part.isEmpty
            ? part
            : '${part[0].toUpperCase()}${part.substring(1)}',
      )
      .join(' ');
}

DateTime? _parseDate(dynamic value) {
  final text = '${value ?? ''}'.trim();
  final iso = DateTime.tryParse(text);
  if (iso != null) return iso;
  final excelSerial = double.tryParse(text);
  if (excelSerial != null && excelSerial >= 1 && excelSerial < 100000) {
    return DateTime.utc(1899, 12, 30).add(Duration(days: excelSerial.floor()));
  }
  final match = RegExp(r'^(\d{1,2})[/-](\d{1,2})[/-](\d{4})$').firstMatch(text);
  if (match == null) return null;
  final first = int.parse(match.group(1)!);
  final second = int.parse(match.group(2)!);
  final year = int.parse(match.group(3)!);
  // GST portal exports commonly show DD/MM/YYYY; ISO-like slash dates are
  // ambiguous, so prefer the Indian display convention unless impossible.
  final day = first <= 31 ? first : second;
  final month = first <= 31 ? second : first;
  if (month < 1 || month > 12 || day < 1 || day > 31) return null;
  final result = DateTime(year, month, day);
  return result.year == year && result.month == month && result.day == day
      ? result
      : null;
}

String _isoDate(DateTime date) =>
    '${date.year.toString().padLeft(4, '0')}-${date.month.toString().padLeft(2, '0')}-${date.day.toString().padLeft(2, '0')}';

String? normalizeGstrDocumentDate(dynamic value) {
  final date = _parseDate(value);
  return date == null ? null : _isoDate(date);
}

bool _withinDateRange(dynamic value, DateTime? from, DateTime? through) {
  if (from == null && through == null) return true;
  final parsed = _parseDate(value);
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

String _cleanGstin(dynamic value) => '${value ?? ''}'.trim().toUpperCase();

String _money(double value) => value.toStringAsFixed(2);

double _num(dynamic value) => value is num
    ? value.toDouble()
    : double.tryParse('${value ?? ''}'.replaceAll(',', '').trim()) ?? 0;
