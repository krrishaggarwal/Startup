import 'dart:convert';

const _ignoredRootKeys = <String>{
  'audit',
  'syncEvents',
  'syncVersions',
  'syncTombstones',
  'syncConflicts',
  'syncSequence',
  'syncDeviceId',
  'syncServerPort',
  'syncServerSecret',
};

/// Describes data changes without copying any old or new field values into the
/// audit trail. Existing entries can continue using their user-facing detail.
List<String> summarizeAuditChanges(
  Map<String, dynamic> before,
  Map<String, dynamic> after,
) {
  final summary = <String>[];
  final keys = {...before.keys, ...after.keys}.toList()..sort();
  for (final key in keys) {
    if (_ignoredRootKeys.contains(key)) continue;
    final oldValue = before[key];
    final newValue = after[key];
    if (oldValue == null && !before.containsKey(key)) {
      summary.add('$key added');
    } else if (newValue == null && !after.containsKey(key)) {
      summary.add('$key removed');
    } else if (oldValue is List && newValue is List) {
      summary.addAll(_summarizeListChange(key, oldValue, newValue));
    } else if (oldValue is Map && newValue is Map) {
      summary.addAll(_summarizeMapChange(key, oldValue, newValue));
    } else if (!_same(oldValue, newValue)) {
      summary.add('$key changed');
    }
  }
  return summary;
}

List<String> _summarizeListChange(String path, List before, List after) {
  final oldById = _byId(before);
  final newById = _byId(after);
  if (oldById == null || newById == null) {
    return _same(before, after) ? const [] : ['$path list changed'];
  }

  final ids = {...oldById.keys, ...newById.keys};
  var added = 0;
  var removed = 0;
  var edited = 0;
  final fields = <String>{};
  for (final id in ids) {
    final oldRecord = oldById[id];
    final newRecord = newById[id];
    if (oldRecord == null) {
      added++;
    } else if (newRecord == null) {
      removed++;
    } else {
      final changedFields = <String>{};
      _collectChangedFields(oldRecord, newRecord, '', changedFields);
      if (changedFields.isNotEmpty) {
        edited++;
        fields.addAll(changedFields);
      }
    }
  }
  if (added == 0 && removed == 0 && edited == 0) return const [];
  final counts = <String>[];
  if (added > 0) counts.add('$added added');
  if (edited > 0) counts.add('$edited edited');
  if (removed > 0) counts.add('$removed removed');
  return [
    '$path records: ${counts.join(', ')}',
    if (fields.isNotEmpty) '$path fields changed: ${fields.toList()..sort()}',
  ];
}

List<String> _summarizeMapChange(String path, Map before, Map after) {
  final fields = <String>{};
  _collectChangedFields(before, after, path, fields);
  return [for (final field in fields.toList()..sort()) '$field changed'];
}

void _collectChangedFields(
  Map before,
  Map after,
  String path,
  Set<String> output,
) {
  final keys = {...before.keys, ...after.keys}.toList()
    ..sort((a, b) => '$a'.compareTo('$b'));
  for (final rawKey in keys) {
    final key = '$rawKey';
    if (path.isEmpty && key == 'id') continue;
    final childPath = path.isEmpty ? key : '$path.$key';
    final oldValue = before[rawKey];
    final newValue = after[rawKey];
    if (!before.containsKey(rawKey) || !after.containsKey(rawKey)) {
      output.add(childPath);
    } else if (oldValue is Map && newValue is Map) {
      _collectChangedFields(oldValue, newValue, childPath, output);
    } else if (!_same(oldValue, newValue)) {
      output.add(childPath);
    }
  }
}

Map<String, Map>? _byId(List records) {
  final result = <String, Map>{};
  for (final record in records) {
    if (record is! Map || record['id'] == null) return null;
    final id = '${record['id']}';
    if (result.containsKey(id)) return null;
    result[id] = record;
  }
  return result;
}

bool _same(Object? before, Object? after) {
  try {
    return jsonEncode(before) == jsonEncode(after);
  } on Object {
    return identical(before, after);
  }
}
