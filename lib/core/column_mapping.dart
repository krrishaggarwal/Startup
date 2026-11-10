/// Suggests a source column for each destination field using normalized
/// aliases. Unmatched fields receive -1 and can be selected in the wizard.
Map<String, int> suggestColumnMapping(
  List<String> normalizedHeaders,
  Map<String, List<String>> fieldAliases,
) => {
  for (final field in fieldAliases.entries)
    field.key: normalizedHeaders.indexWhere(field.value.contains),
};

/// Copies selected source cells into every legacy alias the importer accepts.
Map<String, String> mapImportRow({
  required List<String> cells,
  required Map<String, List<String>> fieldAliases,
  required Map<String, int> mapping,
}) {
  final row = <String, String>{};
  for (final entry in mapping.entries) {
    final index = entry.value;
    if (index < 0 || index >= cells.length) continue;
    for (final alias in fieldAliases[entry.key] ?? const <String>[]) {
      row[alias] = cells[index].trim();
    }
  }
  return row;
}
