import 'dart:convert';

/// Parses an issued GSTN E-Way Bill response export and checks any returned
/// document identity against the request. The generate response may contain
/// only the EWB number and validity, so the caller must confirm attachment to
/// the selected invoice when no identity fields are present.
Map<String, String> parseIssuedEWayBillResponse({
  required String source,
  required Map<String, dynamic> draftPayload,
}) {
  dynamic root;
  try {
    root = jsonDecode(source);
  } on FormatException {
    throw const FormatException(
      'The selected E-Way Bill response is not valid JSON.',
    );
  }
  final maps = <Map>[];
  _collectMaps(root, maps, 0);
  for (final map in maps) {
    final status = _field(map, ['status', 'ewbStatus']);
    if (_isFailure(status) || _hasError(map)) {
      throw const FormatException(
        'The GSTN response indicates that E-Way Bill generation failed.',
      );
    }
    final number = _field(map, ['ewayBillNo', 'ewbNo', 'eWayBillNumber']);
    if (number.isEmpty) continue;
    if (!RegExp(r'^\d{12}$').hasMatch(number)) {
      throw const FormatException(
        'The response does not contain a valid 12-digit E-Way Bill number.',
      );
    }
    final dateText = _field(map, ['ewayBillDate', 'ewbDate', 'generatedDate']);
    final validUntilText = _field(map, [
      'validUpto',
      'validUntil',
      'validityDate',
    ]);
    final date = _parseGstDate(dateText);
    final validUntil = _parseGstDate(validUntilText);
    if (date == null || validUntil == null || !validUntil.isAfter(date)) {
      throw const FormatException(
        'The E-Way Bill issue date or validity end date is invalid.',
      );
    }
    final returnedDocNumber = _field(map, [
      'docNo',
      'documentNumber',
      'invoiceNumber',
    ]);
    final returnedDocDate = _field(map, ['docDate', 'documentDate']);
    final returnedSupplierGstin = _field(map, [
      'fromGstin',
      'supplierGstin',
      'gstin',
    ]);
    final requestNumber = '${draftPayload['docNo'] ?? ''}'.trim();
    final requestDate = '${draftPayload['docDate'] ?? ''}'.trim();
    final requestGstin = '${draftPayload['fromGstin'] ?? ''}'
        .trim()
        .toUpperCase();
    if (returnedDocNumber.isNotEmpty &&
        returnedDocNumber.toUpperCase() != requestNumber.toUpperCase()) {
      throw const FormatException(
        'This response names a different invoice number than the selected E-Way Bill draft.',
      );
    }
    if (returnedDocDate.isNotEmpty &&
        _dateKey(returnedDocDate) != _dateKey(requestDate)) {
      throw const FormatException(
        'This response names a different invoice date than the selected E-Way Bill draft.',
      );
    }
    if (returnedSupplierGstin.isNotEmpty &&
        returnedSupplierGstin.toUpperCase() != requestGstin) {
      throw const FormatException(
        'This response names a different supplier GSTIN than the selected E-Way Bill draft.',
      );
    }
    return {
      'ewayBillNo': number,
      'ewayBillDate': dateText,
      'ewayBillDateIso': date.toIso8601String(),
      'validUpto': validUntilText,
      'validUptoIso': validUntil.toIso8601String(),
      if (returnedDocNumber.isNotEmpty) 'responseDocNo': returnedDocNumber,
      if (returnedDocDate.isNotEmpty) 'responseDocDate': returnedDocDate,
      if (returnedSupplierGstin.isNotEmpty)
        'responseFromGstin': returnedSupplierGstin.toUpperCase(),
    };
  }
  throw const FormatException(
    'No issued E-Way Bill was found. Import a successful GSTN JSON response containing ewayBillNo, ewayBillDate, and validUpto.',
  );
}

String _dateKey(String value) {
  final parsed = _parseGstDate(value);
  if (parsed != null) {
    return '${parsed.year.toString().padLeft(4, '0')}-${parsed.month.toString().padLeft(2, '0')}-${parsed.day.toString().padLeft(2, '0')}';
  }
  final match = RegExp(r'^(\d{1,2})/(\d{1,2})/(\d{4})$').firstMatch(value);
  if (match != null) {
    return '${match[3]}-${match[2]!.padLeft(2, '0')}-${match[1]!.padLeft(2, '0')}';
  }
  return value;
}

void _collectMaps(dynamic value, List<Map> result, int depth) {
  if (depth > 8) return;
  if (value is Map) {
    result.add(value);
    for (final child in value.values) {
      _collectMaps(child, result, depth + 1);
    }
  } else if (value is List) {
    for (final child in value) {
      _collectMaps(child, result, depth + 1);
    }
  } else if (value is String) {
    final text = value.trim();
    if (text.isEmpty) return;
    if (text.startsWith('{') || text.startsWith('[')) {
      try {
        _collectMaps(jsonDecode(text), result, depth + 1);
        return;
      } on FormatException {
        // Continue: GSTN may Base64-encode the response data element.
      }
    }
    try {
      final decoded = utf8.decode(
        base64Decode(text.replaceAll(RegExp(r'\s'), '')),
        allowMalformed: false,
      );
      if (decoded.trim().startsWith('{') || decoded.trim().startsWith('[')) {
        _collectMaps(jsonDecode(decoded), result, depth + 1);
      }
    } on FormatException {
      // Opaque encrypted data cannot be read without the GSP session key.
    }
  }
}

String _field(Map map, List<String> aliases) {
  String normalize(String value) =>
      value.toLowerCase().replaceAll(RegExp(r'[^a-z0-9]'), '');
  final normalized = {for (final alias in aliases) normalize(alias)};
  for (final entry in map.entries) {
    if (normalized.contains(normalize('${entry.key}'))) {
      return '${entry.value ?? ''}'.trim();
    }
  }
  return '';
}

bool _isFailure(String value) {
  final normalized = value.trim().toLowerCase();
  return normalized == '0' ||
      normalized == 'failed' ||
      normalized == 'failure' ||
      normalized == 'rejected';
}

bool _hasError(Map map) {
  for (final entry in map.entries) {
    if ('${entry.key}'.toLowerCase() == 'error') {
      return entry.value != null && '${entry.value}'.trim().isNotEmpty;
    }
  }
  return false;
}

DateTime? _parseGstDate(String raw) {
  final iso = DateTime.tryParse(raw);
  if (iso != null) return iso;
  final match = RegExp(
    r'^(\d{1,2})/(\d{1,2})/(\d{4})\s+(\d{1,2})[.:](\d{2}):(\d{2})(?:\s*(AM|PM))?$',
    caseSensitive: false,
  ).firstMatch(raw.trim());
  if (match == null) return null;
  final day = int.parse(match[1]!);
  final month = int.parse(match[2]!);
  final year = int.parse(match[3]!);
  var hour = int.parse(match[4]!);
  final minute = int.parse(match[5]!);
  final second = int.parse(match[6]!);
  final meridiem = match[7]?.toUpperCase();
  if (meridiem != null) {
    if (hour < 1 || hour > 12) return null;
    if (meridiem == 'AM') {
      hour = hour == 12 ? 0 : hour;
    } else {
      hour = hour == 12 ? 12 : hour + 12;
    }
  }
  if (hour > 23 || minute > 59 || second > 59) return null;
  final value = DateTime(year, month, day, hour, minute, second);
  if (value.year != year || value.month != month || value.day != day) {
    return null;
  }
  return value;
}
