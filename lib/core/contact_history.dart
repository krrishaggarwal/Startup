/// Builds a contact's dated transaction history, including sales and purchase
/// returns. ID matching takes precedence; name matching is only for legacy
/// records that do not have a contact ID.
List<Map<String, dynamic>> contactTransactionHistory(
  Map contact,
  Map<String, dynamic> data,
) {
  final result = <Map<String, dynamic>>[];
  bool belongs(Map record) {
    final recordId = record['contactId'];
    if (recordId != null && '$recordId'.isNotEmpty) {
      return '$recordId' == '${contact['id'] ?? ''}';
    }
    return record['contact'] == contact['name'];
  }

  void append(String collection, String type) {
    for (final raw in data[collection] as List? ?? const []) {
      if (raw is! Map || !belongs(raw)) continue;
      result.add({
        'type': type,
        'reference': raw['number'] ?? raw['note'] ?? 'Payment',
        'date': raw['date'],
        'amount': _number(raw['amount']),
      });
    }
  }

  append('sales', 'Sale');
  append('purchases', 'Purchase');
  append('interestCharges', 'Interest charge');
  for (final raw in data['orders'] as List? ?? const []) {
    if (raw is! Map || !belongs(raw)) continue;
    result.add({
      'type': '${raw['kind']}' == 'sale'
          ? 'Sales order · ${raw['status']}'
          : 'Purchase order · ${raw['status']}',
      'reference': raw['number'] ?? 'Order',
      'date': raw['date'],
      'amount': _number(raw['amount']),
      'status': raw['status'],
    });
  }
  for (final raw in data['payments'] as List? ?? const []) {
    if (raw is! Map || !belongs(raw)) continue;
    result.add({
      'type': '${raw['type'] ?? 'Payment'}',
      'reference': raw['number'] ?? raw['note'] ?? 'Payment',
      'date': raw['date'],
      'amount': _number(raw['amount']),
    });
  }
  for (final raw in data['returns'] as List? ?? const []) {
    if (raw is! Map || !belongs(raw)) continue;
    final isSaleReturn = raw['kind'] == 'sale';
    result.add({
      'type': isSaleReturn ? 'Sales return' : 'Purchase return',
      'reference': raw['number'] ?? 'Return',
      'date': raw['date'],
      'amount': _number(raw['amount']),
    });
  }
  for (final raw in data['legacyVoucherHistory'] as List? ?? const []) {
    if (raw is! Map || !belongs(raw)) continue;
    final kind = '${raw['historyKind'] ?? ''}';
    final type = switch (kind) {
      'Sales' => 'Sale (Tally history)',
      'Purchases' => 'Purchase (Tally history)',
      'Receipts' => 'Received payment (Tally history)',
      'Payments' => 'Paid payment (Tally history)',
      'Credit notes' => 'Sales credit note (Tally history)',
      'Debit notes' => 'Purchase debit note (Tally history)',
      _ => '${raw['sourceVoucherType'] ?? kind}'.trim().ifEmpty(
        'Tally voucher history',
      ),
    };
    result.add({
      'type': type,
      'reference':
          raw['sourceVoucherNumber'] ?? raw['number'] ?? 'Tally voucher',
      'date': raw['date'],
      'amount': _number(raw['amount']),
    });
  }
  result.sort((a, b) {
    final left = DateTime.tryParse('${a['date'] ?? ''}');
    final right = DateTime.tryParse('${b['date'] ?? ''}');
    if (left == null) return right == null ? 0 : 1;
    if (right == null) return -1;
    return right.compareTo(left);
  });
  return result;
}

double _number(dynamic value) => value is num
    ? value.toDouble()
    : double.tryParse(value?.toString() ?? '') ?? 0;

extension on String {
  String ifEmpty(String replacement) => isEmpty ? replacement : this;
}
