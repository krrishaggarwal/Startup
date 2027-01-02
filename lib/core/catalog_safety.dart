/// Prevents deleting an item that would leave a saved document, return, or
/// stock movement referring to a product that no longer exists.
bool productHasHistory(Map<String, dynamic> data, String productId) {
  if ((data['priceLists'] as List? ?? const []).whereType<Map>().any(
    (row) => (row['prices'] as Map? ?? const {}).containsKey(productId),
  )) {
    return true;
  }
  if ((data['customerPrices'] as List? ?? const []).whereType<Map>().any(
    (row) => row['productId'] == productId,
  )) {
    return true;
  }
  for (final collection in [
    'sales',
    'purchases',
    'returns',
    'stockMovements',
    'quotations',
    'proformas',
  ]) {
    for (final raw in data[collection] as List? ?? const []) {
      if (raw is! Map) continue;
      if ('${raw['productId'] ?? ''}' == productId) return true;
      final items = raw['items'];
      if (items is List &&
          items.whereType<Map>().any(
            (item) => '${item['productId'] ?? ''}' == productId,
          )) {
        return true;
      }
    }
  }
  return false;
}

bool productHasOnHandStock(Map product) {
  final raw = product['stock'];
  final stock = raw is num ? raw.toDouble() : double.tryParse('$raw') ?? 0;
  return stock != 0;
}
