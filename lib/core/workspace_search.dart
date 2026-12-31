class WorkspaceSearchResult {
  const WorkspaceSearchResult(
    this.collection,
    this.id,
    this.title,
    this.subtitle,
  );
  final String collection;
  final String id;
  final String title;
  final String subtitle;
}

List<WorkspaceSearchResult> searchWorkspace(
  Map data,
  Set<String> permissions,
  String query,
) {
  final needle = query.trim().toLowerCase();
  if (needle.isEmpty) return const [];
  const sources = [
    ('products', 'products', 'Product', ['name', 'sku', 'barcode']),
    ('contacts', 'contacts', 'Person', ['name', 'phone', 'city']),
    ('sales', 'sales', 'Sale', ['number', 'contact', 'product']),
    ('purchases', 'purchases', 'Purchase', ['number', 'contact', 'product']),
  ];
  final results = <WorkspaceSearchResult>[];
  for (final source in sources) {
    if (!permissions.contains(source.$2)) continue;
    if ({'sales', 'purchases'}.contains(source.$1) &&
        !permissions.contains('reports')) {
      continue;
    }
    for (final record
        in (data[source.$1] as List? ?? const []).whereType<Map>()) {
      final id = '${record['id'] ?? ''}';
      if (id.isEmpty) continue;
      final text = source.$4
          .map((field) => '${record[field] ?? ''}')
          .join(' ')
          .toLowerCase();
      if (!text.contains(needle)) continue;
      results.add(
        WorkspaceSearchResult(
          source.$1,
          id,
          '${record['name'] ?? record['number'] ?? id}',
          source.$3,
        ),
      );
      if (results.length == 100) return results;
    }
  }
  return results;
}
