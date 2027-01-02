import 'dart:convert';

import 'audit_changes.dart';
import 'quotations.dart';

class ProformaResult {
  const ProformaResult(this.data, this.number, this.amount);
  final Map<String, dynamic> data;
  final String number;
  final double amount;
}

/// Creates a separately numbered, non-posting proforma in encrypted books.
ProformaResult createProforma(
  Map<String, dynamic> source,
  QuotationInput input, {
  required String id,
}) {
  if (id.trim().isEmpty) throw const FormatException('Proforma ID is missing.');
  final originals = (source['proformas'] as List? ?? const []).whereType<Map>();
  if (originals.any((row) => row['id'] == id)) {
    throw const FormatException('That proforma ID already exists.');
  }
  final snapshot = buildQuotationSnapshot(source, input);
  final data = (jsonDecode(jsonEncode(source)) as Map).cast<String, dynamic>();
  final records = data.putIfAbsent('proformas', () => <dynamic>[]) as List;
  final next =
      records.whereType<Map>().fold<int>(0, (largest, row) {
        final match = RegExp(r'^PF-(\d+)$')
            .firstMatch('${row['number'] ?? ''}');
        final value = match == null ? 0 : int.tryParse(match.group(1)!) ?? 0;
        return value > largest ? value : largest;
      }) +
      1;
  final number = 'PF-${next.toString().padLeft(4, '0')}';
  records.insert(0, {
    ...snapshot,
    'id': id,
    'number': number,
    'date': input.createdAt.toIso8601String(),
    'status': 'Draft',
    'createdBy': input.actor,
  });
  _audit(data, source, 'Proforma created', number, input);
  return ProformaResult(data, number, snapshot['amount'] as double);
}

Map<String, dynamic> reviseProforma(
  Map<String, dynamic> source, {
  required String id,
  required QuotationInput input,
}) {
  final originals = (source['proformas'] as List? ?? const [])
      .whereType<Map>()
      .where((row) => row['id'] == id)
      .toList();
  if (originals.length != 1) throw const FormatException('Proforma not found.');
  final original = originals.single;
  if (original['status'] != 'Draft') {
    throw const FormatException('Only a draft proforma can be revised.');
  }
  final issuedAt = DateTime.tryParse('${original['date'] ?? ''}');
  if (issuedAt != null && input.createdAt.isBefore(issuedAt)) {
    throw const FormatException('Revision cannot precede the proforma date.');
  }
  final snapshot = buildQuotationSnapshot(source, input);
  final data = (jsonDecode(jsonEncode(source)) as Map).cast<String, dynamic>();
  final records = data['proformas'] as List;
  final index = records.indexWhere((row) => row is Map && row['id'] == id);
  records[index] = {
    ...original,
    ...snapshot,
    'updatedAt': input.createdAt.toIso8601String(),
    'updatedBy': input.actor,
  };
  _audit(data, source, 'Proforma revised', '${original['number']}', input);
  return data;
}

void _audit(
  Map<String, dynamic> data,
  Map<String, dynamic> source,
  String action,
  String detail,
  QuotationInput input,
) {
  (data.putIfAbsent('audit', () => <dynamic>[]) as List).insert(0, {
    'action': action,
    'detail': detail,
    'changes': summarizeAuditChanges(source, data),
    'at': input.createdAt.toIso8601String(),
    'user': input.actor,
  });
}
