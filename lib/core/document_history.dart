/// Returns searchable sale or purchase documents together with their related
/// returns, newest first. The source records are never mutated.
List<Map<String, dynamic>> documentHistory(
  Map<String, dynamic> data, {
  required String collection,
}) {
  if (collection != 'sales' && collection != 'purchases') {
    throw const FormatException('Choose sales or purchases history.');
  }
  final returnKind = collection == 'sales' ? 'sale' : 'purchase';
  final entries = <Map<String, dynamic>>[
    for (final record in data[collection] as List? ?? const [])
      if (record is Map)
        {...Map<String, dynamic>.from(record), '_historyEntryType': 'document'},
    for (final record in data['returns'] as List? ?? const [])
      if (record is Map && record['kind'] == returnKind)
        {...Map<String, dynamic>.from(record), '_historyEntryType': 'return'},
  ];
  entries.sort((a, b) {
    final left = DateTime.tryParse('${a['date'] ?? ''}');
    final right = DateTime.tryParse('${b['date'] ?? ''}');
    if (left == null) return right == null ? 0 : 1;
    if (right == null) return -1;
    return right.compareTo(left);
  });
  return entries;
}
