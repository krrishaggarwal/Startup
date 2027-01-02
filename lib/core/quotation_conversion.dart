import 'dart:convert';

import 'audit_changes.dart';
import 'orders.dart';
import 'quotations.dart';
import 'transactions.dart';

/// Atomically links an accepted offer to one non-posting sales order.
OrderResult convertAcceptedQuotation(
  Map<String, dynamic> source, {
  required String quotationId,
  required String orderId,
  required DateTime at,
  required String actor,
}) {
  final matches = (source['quotations'] as List? ?? const [])
      .whereType<Map>()
      .where((row) => row['id'] == quotationId)
      .toList();
  if (matches.length != 1) throw const FormatException('Quotation not found.');
  final quote = matches.single;
  final linkedOrders = (source['orders'] as List? ?? const [])
      .whereType<Map>()
      .where((row) => row['sourceQuotationId'] == quotationId)
      .toList();
  final linkedId = '${quote['convertedOrderId'] ?? ''}';
  if (linkedId.isNotEmpty || linkedOrders.isNotEmpty) {
    if (linkedOrders.length != 1 || linkedOrders.single['id'] != linkedId) {
      throw const FormatException('Quotation conversion link is inconsistent.');
    }
    return OrderResult(
      data: source,
      number: '${linkedOrders.single['number']}',
      amount: (linkedOrders.single['amount'] as num).toDouble(),
    );
  }
  if (quotationEffectiveStatus(quote, asOf: at) != 'Accepted') {
    throw const FormatException(
      'Only an accepted quotation can become a sales order.',
    );
  }
  final acceptedAt = DateTime.tryParse('${quote['statusAt'] ?? ''}');
  if (acceptedAt != null && at.isBefore(acceptedAt)) {
    throw const FormatException('Order date cannot precede acceptance.');
  }
  final savedItems = (quote['items'] as List? ?? const [])
      .whereType<Map>()
      .toList();
  if (savedItems.isEmpty) {
    throw const FormatException('Quotation has no items.');
  }
  final input = OrderInput(
    kind: 'sale',
    contactId: '${quote['contactId'] ?? ''}',
    businessGstin: '${quote['businessGstin'] ?? ''}',
    createdAt: at,
    expectedDate: DateTime.tryParse('${quote['validUntil'] ?? ''}'),
    actor: actor,
    note: '${quote['note'] ?? ''}',
    lines: [
      for (final line in savedItems)
        TransactionLineInput(
          productId: '${line['productId'] ?? ''}',
          quantity: (line['quantity'] as num).toDouble(),
          unitPrice: (line['unitPrice'] as num).toDouble(),
          discount: (line['discount'] as num).toDouble(),
        ),
    ],
  );
  final created = createOrder(source, input, id: orderId);
  final data = created.data;
  final order = (data['orders'] as List).whereType<Map>().singleWhere(
    (row) => row['id'] == orderId,
  );
  for (final key in [
    'subtotal',
    'discount',
    'cgst',
    'sgst',
    'igst',
    'tax',
    'amount',
  ]) {
    if ((order[key] as num).toStringAsFixed(2) !=
        (quote[key] as num).toStringAsFixed(2)) {
      throw const FormatException(
        'Saved quotation tax or totals no longer match the current GST setup.',
      );
    }
  }
  final snapshot = jsonDecode(jsonEncode(quote)) as Map;
  order['sourceQuotationId'] = quotationId;
  order['sourceQuotationNumber'] = quote['number'];
  order['sourceQuotationSnapshot'] = snapshot;
  order['contact'] = quote['contact'];
  order['contactGstin'] = quote['contactGstin'];
  order['contactGstState'] = quote['contactGstState'];
  order['businessGstin'] = quote['businessGstin'];
  order['businessGstState'] = quote['businessGstState'];
  order['items'] = [
    for (var index = 0; index < savedItems.length; index++)
      {
        ...savedItems[index],
        'id': '$orderId-line-$index',
        'fulfilledQuantity': 0.0,
        'fulfilledDiscount': 0.0,
      },
  ];
  final converted = (data['quotations'] as List).whereType<Map>().singleWhere(
    (row) => row['id'] == quotationId,
  );
  converted['convertedOrderId'] = orderId;
  converted['convertedOrderNumber'] = order['number'];
  converted['convertedAt'] = at.toIso8601String();
  converted['convertedBy'] = actor;
  final audit = data['audit'] as List;
  if (audit.isNotEmpty && (audit.first as Map)['action'] == 'Order created') {
    audit.removeAt(0);
  }
  audit.insert(0, {
    'action': 'Quotation converted',
    'detail': '${quote['number']} → ${order['number']}',
    'changes': summarizeAuditChanges(source, data),
    'at': at.toIso8601String(),
    'user': actor,
  });
  return OrderResult(
    data: data,
    number: '${order['number']}',
    amount: (order['amount'] as num).toDouble(),
  );
}
