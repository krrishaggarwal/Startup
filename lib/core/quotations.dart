import 'dart:convert';

import 'audit_changes.dart';
import 'gst_registrations.dart';
import 'gst_treatment.dart';
import 'transactions.dart';

class QuotationInput {
  const QuotationInput({
    required this.customerId,
    required this.businessGstin,
    required this.lines,
    required this.createdAt,
    required this.validUntil,
    required this.actor,
    this.note = '',
  });

  final String customerId;
  final String businessGstin;
  final List<TransactionLineInput> lines;
  final DateTime createdAt;
  final DateTime validUntil;
  final String actor;
  final String note;
}

class QuotationResult {
  const QuotationResult(this.data, this.number, this.amount);
  final Map<String, dynamic> data;
  final String number;
  final double amount;
}

QuotationResult createQuotation(
  Map<String, dynamic> source,
  QuotationInput input, {
  required String id,
}) {
  if (id.trim().isEmpty) {
    throw const FormatException('Quotation ID is missing.');
  }
  if ((source['quotations'] as List? ?? const []).whereType<Map>().any(
    (quote) => quote['id'] == id,
  )) {
    throw const FormatException('That quotation ID already exists.');
  }
  final record = buildQuotationSnapshot(source, input);
  final data = _copy(source);
  final quotes = data.putIfAbsent('quotations', () => <dynamic>[]) as List;
  final number = _nextNumber(quotes);
  quotes.insert(0, {
    ...record,
    'id': id,
    'number': number,
    'date': input.createdAt.toIso8601String(),
    'status': 'Draft',
    'createdBy': input.actor,
  });
  _audit(
    data,
    source,
    'Quotation created',
    '$number · ${record['contact']}',
    input.createdAt,
    input.actor,
  );
  return QuotationResult(data, number, record['amount'] as double);
}

Map<String, dynamic> reviseQuotation(
  Map<String, dynamic> source, {
  required String id,
  required QuotationInput input,
}) {
  final original = _find(source, id);
  final issuedAt = DateTime.tryParse('${original['date'] ?? ''}');
  if (issuedAt != null && input.createdAt.isBefore(issuedAt)) {
    throw const FormatException('A revision cannot precede its quotation.');
  }
  if (quotationEffectiveStatus(original, asOf: input.createdAt) != 'Draft') {
    throw const FormatException(
      'Only a current draft quotation can be edited.',
    );
  }
  final updated = buildQuotationSnapshot(source, input);
  final data = _copy(source);
  final quotes = data['quotations'] as List;
  final index = quotes.indexWhere((quote) => quote is Map && quote['id'] == id);
  quotes[index] = {
    ...original,
    ...updated,
    'updatedAt': input.createdAt.toIso8601String(),
    'updatedBy': input.actor,
  };
  _audit(
    data,
    source,
    'Quotation revised',
    '${original['number']}',
    input.createdAt,
    input.actor,
  );
  return data;
}

Map<String, dynamic> changeQuotationStatus(
  Map<String, dynamic> source, {
  required String id,
  required String status,
  required DateTime at,
  required String actor,
}) {
  final original = _find(source, id);
  final issuedAt = DateTime.tryParse('${original['date'] ?? ''}');
  if (issuedAt != null && at.isBefore(issuedAt)) {
    throw const FormatException(
      'A status change cannot precede its quotation.',
    );
  }
  final current = quotationEffectiveStatus(original, asOf: at);
  final allowed = switch (current) {
    'Draft' => const {'Sent', 'Lost'},
    'Sent' => const {'Accepted', 'Lost'},
    _ => const <String>{},
  };
  if (!allowed.contains(status)) {
    throw FormatException('Cannot change a $current quotation to $status.');
  }
  final data = _copy(source);
  final quotes = data['quotations'] as List;
  final index = quotes.indexWhere((quote) => quote is Map && quote['id'] == id);
  quotes[index] = {
    ...original,
    'status': status,
    'statusAt': at.toIso8601String(),
    'statusBy': actor,
  };
  _audit(data, source, 'Quotation $status', '${original['number']}', at, actor);
  return data;
}

String quotationEffectiveStatus(Map quote, {required DateTime asOf}) {
  final status = '${quote['status'] ?? 'Draft'}';
  if (status != 'Draft' && status != 'Sent') return status;
  final valid = DateTime.tryParse('${quote['validUntil'] ?? ''}');
  if (valid == null) return status;
  return _day(asOf).isAfter(_day(valid)) ? 'Expired' : status;
}

Map<String, dynamic> buildQuotationSnapshot(
  Map<String, dynamic> source,
  QuotationInput input,
) {
  if (_day(input.validUntil).isBefore(_day(input.createdAt))) {
    throw const FormatException(
      'Validity must not end before the quotation date.',
    );
  }
  final preview = calculateTransactionPreview(
    data: source,
    kind: 'sale',
    contactId: input.customerId,
    businessGstin: input.businessGstin,
    lines: input.lines,
    enforceAvailableStock: false,
  );
  final business = source['business'] as Map? ?? const {};
  final contact = (source['contacts'] as List? ?? const [])
      .whereType<Map>()
      .singleWhere((row) => row['id'] == input.customerId);
  final registration = gstRegistrationsForBusiness(business)
      .where((row) => row['gstin'] == input.businessGstin)
      .firstOrNull;
  final products = (source['products'] as List? ?? const []).whereType<Map>();
  final items = <Map<String, dynamic>>[];
  for (final line in input.lines) {
    final product = products.singleWhere((row) => row['id'] == line.productId);
    final linePreview = calculateTransactionPreview(
      data: source,
      kind: 'sale',
      contactId: input.customerId,
      businessGstin: input.businessGstin,
      lines: [line],
      enforceAvailableStock: false,
    );
    items.add({
      'productId': line.productId,
      'product': '${product['name'] ?? ''}',
      'sku': '${product['sku'] ?? ''}',
      'unit': '${product['unit'] ?? ''}',
      'quantity': line.quantity,
      'unitPrice': line.unitPrice,
      if (line.priceSource != null) 'priceSource': line.priceSource,
      'discount': line.discount,
      'gstTreatment': gstTreatment(product),
      'taxRate': effectiveGstRate(product),
      'taxable': linePreview.subtotal,
      'cgst': linePreview.cgst,
      'sgst': linePreview.sgst,
      'igst': linePreview.igst,
      'tax': linePreview.tax,
      'amount': linePreview.total,
    });
  }
  return {
    'contactId': input.customerId,
    'contact': '${contact['name'] ?? ''}',
    'contactAddress': '${contact['address'] ?? ''}',
    'contactGstin': '${contact['gstin'] ?? ''}',
    'contactGstState': '${contact['gstState'] ?? ''}',
    'business': '${business['name'] ?? ''}',
    'businessGstin': '${registration?['gstin'] ?? business['gstin'] ?? ''}',
    'businessGstState':
        '${registration?['gstState'] ?? business['gstState'] ?? ''}',
    'validUntil': _dateText(input.validUntil),
    'note': input.note.trim(),
    'items': items,
    'subtotal': preview.subtotal,
    'discount': preview.discount,
    'cgst': preview.cgst,
    'sgst': preview.sgst,
    'igst': preview.igst,
    'tax': preview.tax,
    'amount': preview.total,
  };
}

Map _find(Map<String, dynamic> source, String id) {
  final matches = (source['quotations'] as List? ?? const [])
      .whereType<Map>()
      .where((quote) => quote['id'] == id)
      .toList();
  if (matches.length != 1) throw const FormatException('Quotation not found.');
  return matches.single;
}

Map<String, dynamic> _copy(Map<String, dynamic> source) =>
    (jsonDecode(jsonEncode(source)) as Map).cast<String, dynamic>();

String _nextNumber(List quotes) {
  var largest = 0;
  for (final quote in quotes.whereType<Map>()) {
    final match = RegExp(r'^Q-(\d+)$').firstMatch('${quote['number'] ?? ''}');
    if (match != null) {
      final value = int.tryParse(match.group(1)!) ?? 0;
      if (value > largest) largest = value;
    }
  }
  return 'Q-${(largest + 1).toString().padLeft(4, '0')}';
}

DateTime _day(DateTime value) => DateTime(value.year, value.month, value.day);

String _dateText(DateTime value) =>
    '${value.year.toString().padLeft(4, '0')}-${value.month.toString().padLeft(2, '0')}-${value.day.toString().padLeft(2, '0')}';

void _audit(
  Map<String, dynamic> data,
  Map<String, dynamic> source,
  String action,
  String detail,
  DateTime at,
  String actor,
) {
  final changes = summarizeAuditChanges(source, data);
  (data.putIfAbsent('audit', () => <dynamic>[]) as List).insert(0, {
    'action': action,
    'detail': detail,
    'changes': changes,
    'at': at.toIso8601String(),
    'user': actor,
  });
}
