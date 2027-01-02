import 'dart:convert';

import 'audit_changes.dart';

class SelectedPrice {
  const SelectedPrice(this.price, this.source);
  final double price;
  final String source;
}

SelectedPrice resolveSalePrice(
  Map<String, dynamic> data, {
  required String customerId,
  required String productId,
  required DateTime at,
}) {
  _customer(data, customerId);
  final product = _product(data, productId);
  final today = DateTime(at.year, at.month, at.day);
  final rates =
      (data['customerPrices'] as List? ?? const [])
          .whereType<Map>()
          .where(
            (row) =>
                row['customerId'] == customerId &&
                row['productId'] == productId &&
                _active(row, today),
          )
          .toList()
        ..sort((a, b) {
          final byDate = '${b['validFrom']}'.compareTo('${a['validFrom']}');
          return byDate != 0 ? byDate : '${a['id']}'.compareTo('${b['id']}');
        });
  if (rates.isNotEmpty) {
    return SelectedPrice(
      (rates.first['price'] as num).toDouble(),
      'Customer price',
    );
  }
  final assignments =
      (data['customerPriceListAssignments'] as List? ?? const [])
          .whereType<Map>()
          .where((row) => row['customerId'] == customerId)
          .toList();
  final listId = assignments.isEmpty
      ? ''
      : '${assignments.first['listId'] ?? ''}';
  if (listId.isNotEmpty) {
    final lists = (data['priceLists'] as List? ?? const [])
        .whereType<Map>()
        .where((row) => row['id'] == listId && _active(row, today))
        .toList();
    if (lists.length == 1) {
      final prices = lists.single['prices'] as Map? ?? const {};
      if (prices[productId] is num) {
        return SelectedPrice(
          (prices[productId] as num).toDouble(),
          'Price list: ${lists.single['name']}',
        );
      }
    }
  }
  final defaultPrice = product['price'];
  return SelectedPrice(
    defaultPrice is num ? defaultPrice.toDouble() : 0,
    'Product default',
  );
}

Map<String, dynamic> upsertPriceList(
  Map<String, dynamic> source, {
  required String id,
  required String name,
  required String validFrom,
  required String? validUntil,
  required Map<String, num> prices,
  required String actor,
  required DateTime at,
}) {
  if (id.trim().isEmpty || name.trim().isEmpty || prices.isEmpty) {
    throw const FormatException(
      'Enter a list name and at least one product price.',
    );
  }
  _period(validFrom, validUntil);
  for (final entry in prices.entries) {
    _product(source, entry.key);
    _price(entry.value);
  }
  final existing = (source['priceLists'] as List? ?? const []).whereType<Map>();
  if (existing.any(
    (row) =>
        row['id'] != id &&
        '${row['name']}'.toLowerCase() == name.trim().toLowerCase(),
  )) {
    throw const FormatException('A price list with that name already exists.');
  }
  final data = _copy(source);
  final lists = data.putIfAbsent('priceLists', () => <dynamic>[]) as List;
  final index = lists.indexWhere((row) => row is Map && row['id'] == id);
  final record = {
    'id': id,
    'name': name.trim(),
    'validFrom': validFrom,
    'validUntil': validUntil ?? '',
    'prices': prices,
  };
  if (index < 0) {
    lists.add(record);
  } else {
    lists[index] = record;
  }
  _audit(
    data,
    source,
    index < 0 ? 'Price list created' : 'Price list updated',
    name.trim(),
    actor,
    at,
  );
  return data;
}

Map<String, dynamic> assignCustomerPriceList(
  Map<String, dynamic> source, {
  required String customerId,
  required String? listId,
  required String actor,
  required DateTime at,
}) {
  _customer(source, customerId);
  if (listId != null &&
      listId.isNotEmpty &&
      !(source['priceLists'] as List? ?? const []).whereType<Map>().any(
        (row) => row['id'] == listId,
      )) {
    throw const FormatException('Price list not found.');
  }
  final data = _copy(source);
  final assignments = data.putIfAbsent(
    'customerPriceListAssignments',
    () => <dynamic>[],
  ) as List;
  assignments.removeWhere(
    (row) => row is Map && row['customerId'] == customerId,
  );
  if (listId != null && listId.isNotEmpty) {
    assignments.add({
      'id': customerId,
      'customerId': customerId,
      'listId': listId,
    });
  }
  _audit(data, source, 'Customer price list assigned', customerId, actor, at);
  return data;
}

Map<String, dynamic> upsertCustomerPrice(
  Map<String, dynamic> source, {
  required String id,
  required String customerId,
  required String productId,
  required num price,
  required String validFrom,
  required String? validUntil,
  required String actor,
  required DateTime at,
}) {
  if (id.trim().isEmpty) throw const FormatException('Price ID is missing.');
  _customer(source, customerId);
  _product(source, productId);
  _price(price);
  final (start, end) = _period(validFrom, validUntil);
  for (final row
      in (source['customerPrices'] as List? ?? const []).whereType<Map>()) {
    if (row['id'] == id) continue;
    if (row['customerId'] == customerId && row['productId'] == productId) {
      final (otherStart, otherEnd) = _period(
        '${row['validFrom']}',
        '${row['validUntil']}',
      );
      if (!end.isBefore(otherStart) && !otherEnd.isBefore(start)) {
        throw const FormatException(
          'Customer prices for this product cannot overlap.',
        );
      }
    }
  }
  final data = _copy(source);
  final rates = data.putIfAbsent('customerPrices', () => <dynamic>[]) as List;
  final index = rates.indexWhere((row) => row is Map && row['id'] == id);
  final record = {
    'id': id,
    'customerId': customerId,
    'productId': productId,
    'price': price.toDouble(),
    'validFrom': validFrom,
    'validUntil': validUntil ?? '',
  };
  if (index < 0) {
    rates.add(record);
  } else {
    rates[index] = record;
  }
  _audit(
    data,
    source,
    index < 0 ? 'Customer price created' : 'Customer price updated',
    '$customerId · $productId',
    actor,
    at,
  );
  return data;
}

Map _customer(Map<String, dynamic> data, String id) {
  final matches = (data['contacts'] as List? ?? const [])
      .whereType<Map>()
      .where((row) => row['id'] == id && row['type'] == 'Customer')
      .toList();
  if (matches.length != 1) throw const FormatException('Customer not found.');
  return matches.single;
}

Map _product(Map<String, dynamic> data, String id) {
  final matches = (data['products'] as List? ?? const [])
      .whereType<Map>()
      .where((row) => row['id'] == id)
      .toList();
  if (matches.length != 1) throw const FormatException('Product not found.');
  return matches.single;
}

void _price(num value) {
  if (!value.isFinite || value < 0) {
    throw const FormatException('Enter a non-negative finite price.');
  }
}

(DateTime, DateTime) _period(String from, String? until) {
  final start = _date(from);
  final end = until == null || until.isEmpty
      ? DateTime(9999, 12, 31)
      : _date(until);
  if (end.isBefore(start)) {
    throw const FormatException('Price end date precedes start date.');
  }
  return (start, end);
}

DateTime _date(String value) {
  if (!RegExp(r'^\d{4}-\d{2}-\d{2}$').hasMatch(value)) {
    throw const FormatException('Use a YYYY-MM-DD price date.');
  }
  final parsed = DateTime.tryParse(value);
  if (parsed == null ||
      '${parsed.year.toString().padLeft(4, '0')}-${parsed.month.toString().padLeft(2, '0')}-${parsed.day.toString().padLeft(2, '0')}' !=
          value) {
    throw const FormatException('Enter a valid price date.');
  }
  return parsed;
}

bool _active(Map row, DateTime day) {
  final (from, until) = _period(
    '${row['validFrom']}',
    '${row['validUntil'] ?? ''}',
  );
  return !day.isBefore(from) && !day.isAfter(until);
}

Map<String, dynamic> _copy(Map<String, dynamic> source) =>
    (jsonDecode(jsonEncode(source)) as Map).cast<String, dynamic>();

void _audit(
  Map<String, dynamic> data,
  Map<String, dynamic> source,
  String action,
  String detail,
  String actor,
  DateTime at,
) {
  (data.putIfAbsent('audit', () => <dynamic>[]) as List).insert(0, {
    'action': action,
    'detail': detail,
    'changes': summarizeAuditChanges(source, data),
    'at': at.toIso8601String(),
    'user': actor,
  });
}
