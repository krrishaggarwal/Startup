import 'dart:convert';

import 'audit_changes.dart';
import 'gst_registrations.dart';
import 'gst_treatment.dart';
import 'transactions.dart';

class OrderInput {
  const OrderInput({
    required this.kind,
    required this.contactId,
    required this.createdAt,
    required this.expectedDate,
    required this.actor,
    required this.lines,
    this.businessGstin,
    this.note = '',
  });

  final String kind; // sale | purchase
  final String contactId;
  final DateTime createdAt;
  final DateTime? expectedDate;
  final String actor;
  final String? businessGstin;
  final String note;
  final List<TransactionLineInput> lines;
}

class OrderResult {
  const OrderResult({
    required this.data,
    required this.number,
    required this.amount,
  });

  final Map<String, dynamic> data;
  final String number;
  final double amount;
}

/// Creates an order without changing stock, contact balances, or accounting.
OrderResult createOrder(
  Map<String, dynamic> source,
  OrderInput input, {
  required String id,
}) {
  if (input.kind != 'sale' && input.kind != 'purchase') {
    throw const FormatException('Choose a sales or purchase order.');
  }
  if (id.trim().isEmpty) throw const FormatException('Order ID is missing.');
  if (input.lines.isEmpty) {
    throw const FormatException('Add at least one product to the order.');
  }
  final business = source['business'] as Map? ?? const {};
  final registrations = gstRegistrationsForBusiness(business);
  final requestedGstin = (input.businessGstin ?? '').trim().toUpperCase();
  final registration = requestedGstin.isEmpty
      ? registrations.firstOrNull
      : registrations
            .where((item) => item['gstin'] == requestedGstin)
            .firstOrNull;
  if (requestedGstin.isNotEmpty && registration == null) {
    throw const FormatException('Choose a saved business GST registration.');
  }
  final String selectedGstin = '${registration?['gstin'] ?? ''}';
  final preview = calculateTransactionPreview(
    data: source,
    kind: input.kind,
    contactId: input.contactId,
    businessGstin: selectedGstin,
    lines: input.lines,
    enforceAvailableStock: false,
  );
  final data = (jsonDecode(jsonEncode(source)) as Map).cast<String, dynamic>();
  final orders = data.putIfAbsent('orders', () => <dynamic>[]) as List;
  if (orders.whereType<Map>().any((order) => order['id'] == id)) {
    throw const FormatException('That order ID already exists.');
  }
  final contact = (data['contacts'] as List).cast<Map>().firstWhere(
    (candidate) => candidate['id'] == input.contactId,
  );
  final products = (data['products'] as List).cast<Map>();
  final lines = <Map<String, dynamic>>[];
  for (var index = 0; index < input.lines.length; index++) {
    final line = input.lines[index];
    final product = products.firstWhere(
      (candidate) => candidate['id'] == line.productId,
    );
    lines.add({
      'id': '$id-line-$index',
      'productId': line.productId,
      'product': '${product['name'] ?? ''}',
      'sku': '${product['sku'] ?? ''}',
      'unit': '${product['unit'] ?? ''}',
      'quantity': line.quantity,
      'fulfilledQuantity': 0.0,
      'fulfilledDiscount': 0.0,
      'unitPrice': line.unitPrice,
      if (line.priceSource != null) 'priceSource': line.priceSource,
      'discount': line.discount,
      'gstTreatment': gstTreatment(product),
      'taxRate': effectiveGstRate(product),
    });
  }
  final timestamp = input.createdAt.toIso8601String();
  final number = _nextOrderNumber(orders, input.kind == 'sale' ? 'SO' : 'PO');
  orders.insert(0, {
    'id': id,
    'number': number,
    'kind': input.kind,
    'contactId': input.contactId,
    'contact': '${contact['name'] ?? ''}',
    'contactGstin': '${contact['gstin'] ?? ''}',
    'contactGstState': '${contact['gstState'] ?? ''}',
    'businessGstin': selectedGstin,
    'businessGstState': '${registration?['gstState'] ?? ''}',
    'items': lines,
    'subtotal': preview.subtotal,
    'discount': preview.discount,
    'tax': preview.tax,
    'cgst': preview.cgst,
    'sgst': preview.sgst,
    'igst': preview.igst,
    'amount': preview.total,
    'date': timestamp,
    if (input.expectedDate != null)
      'expectedDate': _dateOnly(input.expectedDate!),
    'note': input.note.trim(),
    'status': 'Open',
    'createdBy': input.actor,
  });
  _audit(
    data,
    'Order created',
    '$number · ${input.kind} · ${contact['name']} · ${preview.total.toStringAsFixed(2)}',
    timestamp,
    input.actor,
    summarizeAuditChanges(source, data),
  );
  return OrderResult(data: data, number: number, amount: preview.total);
}

/// Converts a selected quantity from an order into a normal posted invoice or
/// purchase. Stock, balances, payment, and journals use the existing posting
/// rules; the source order is advanced atomically in the returned snapshot.
OrderResult fulfillOrder({
  required Map<String, dynamic> source,
  required String orderId,
  required Map<String, double> fulfilledByLineId,
  required double paid,
  required String paymentMode,
  required DateTime createdAt,
  required DateTime dueDate,
  required String actor,
  List<Map<String, dynamic>> costAllocations = const [],
}) {
  if (!paid.isFinite || paid < 0) {
    throw const FormatException('Enter a valid amount paid now.');
  }
  final orders = (source['orders'] as List? ?? const []).whereType<Map>();
  final matches = orders.where((order) => order['id'] == orderId).toList();
  if (matches.length != 1) {
    throw const FormatException('The order could not be found.');
  }
  final order = matches.single;
  final kind = '${order['kind'] ?? ''}';
  if (kind != 'sale' && kind != 'purchase') {
    throw const FormatException('This order type cannot be fulfilled.');
  }
  if (order['status'] == 'Cancelled' || order['status'] == 'Completed') {
    throw const FormatException('This order is already closed.');
  }
  if (fulfilledByLineId.isEmpty) {
    throw const FormatException('Enter a quantity to fulfill.');
  }
  final contact = (source['contacts'] as List? ?? const [])
      .whereType<Map>()
      .where((candidate) => candidate['id'] == order['contactId']);
  if (contact.length != 1 ||
      '${contact.single['gstin'] ?? ''}' != '${order['contactGstin'] ?? ''}' ||
      '${contact.single['gstState'] ?? ''}' !=
          '${order['contactGstState'] ?? ''}') {
    throw const FormatException(
      'The contact tax registration changed after this order. Review it before fulfillment.',
    );
  }
  final registrations = gstRegistrationsForBusiness(
    source['business'] as Map? ?? const {},
  );
  if ('${order['businessGstin'] ?? ''}'.isEmpty && registrations.isNotEmpty) {
    throw const FormatException(
      'The business added a GST registration after this order. Review it before fulfillment.',
    );
  }
  final issuer =
      order['businessGstin'] == null || '${order['businessGstin']}'.isEmpty
      ? null
      : registrations.where((item) => item['gstin'] == order['businessGstin']);
  if (issuer != null &&
      (issuer.length != 1 ||
          '${issuer.single['gstState'] ?? ''}' !=
              '${order['businessGstState'] ?? ''}')) {
    throw const FormatException(
      'The business GST registration changed after this order. Review it before fulfillment.',
    );
  }
  final items = (order['items'] as List? ?? const []).whereType<Map>();
  final lineById = <String, Map>{
    for (final line in items) '${line['id'] ?? ''}': line,
  };
  if (fulfilledByLineId.keys.any((id) => !lineById.containsKey(id))) {
    throw const FormatException('An order line no longer exists.');
  }
  final lines = <TransactionLineInput>[];
  final allocations = <Map<String, dynamic>>[];
  final updatedFulfilled = <String, double>{};
  final updatedDiscounts = <String, double>{};
  final products = (source['products'] as List? ?? const []).whereType<Map>();
  for (final entry in fulfilledByLineId.entries) {
    final quantity = entry.value;
    final orderLine = lineById[entry.key]!;
    final ordered = _number(orderLine['quantity']);
    final alreadyFulfilled = _number(orderLine['fulfilledQuantity']);
    final remaining = ordered - alreadyFulfilled;
    if (!quantity.isFinite || quantity <= 0 || quantity > remaining + 1e-8) {
      throw FormatException(
        'Fulfillment for ${orderLine['product']} must be above zero and at most ${_text(remaining)}.',
      );
    }
    final product = products.where(
      (candidate) => candidate['id'] == orderLine['productId'],
    );
    if (product.length != 1) {
      throw FormatException(
        'Product ${orderLine['product']} no longer exists.',
      );
    }
    final currentProduct = product.single;
    if (gstTreatment(currentProduct) != orderLine['gstTreatment'] ||
        (effectiveGstRate(currentProduct) - _number(orderLine['taxRate']))
                .abs() >
            1e-8) {
      throw FormatException(
        'GST settings changed for ${orderLine['product']}. Review the order before invoicing it.',
      );
    }
    if ('${currentProduct['unit'] ?? ''}' != '${orderLine['unit'] ?? ''}') {
      throw FormatException(
        'The unit for ${orderLine['product']} changed after this order. Review it before fulfillment.',
      );
    }
    final cumulative = alreadyFulfilled + quantity;
    final totalDiscount = _number(orderLine['discount']);
    final cumulativeDiscount = cumulative + 1e-8 >= ordered
        ? totalDiscount
        : _money(totalDiscount * cumulative / ordered);
    final discountForThisFulfillment = _money(
      cumulativeDiscount - _number(orderLine['fulfilledDiscount']),
    );
    lines.add(
      TransactionLineInput(
        productId: '${orderLine['productId']}',
        quantity: quantity,
        unitPrice: _number(orderLine['unitPrice']),
        discount: discountForThisFulfillment,
      ),
    );
    updatedFulfilled[entry.key] = _money(alreadyFulfilled + quantity);
    updatedDiscounts[entry.key] = cumulativeDiscount;
    allocations.add({'orderLineId': entry.key, 'quantity': quantity});
  }
  final transaction = createTransaction(
    source,
    TransactionInput(
      kind: kind,
      contactId: '${order['contactId'] ?? ''}',
      productId: lines.first.productId,
      quantity: lines.first.quantity,
      unitPrice: lines.first.unitPrice,
      paid: paid,
      createdAt: createdAt,
      actor: actor,
      lines: lines,
      paymentMode: paid > 0 ? paymentMode : 'Credit',
      dueDate: dueDate,
      businessGstin: '${order['businessGstin'] ?? ''}',
      costAllocations: kind == 'sale' ? costAllocations : const [],
    ),
  );
  final newOrder = (transaction.data['orders'] as List)
      .whereType<Map>()
      .singleWhere((candidate) => candidate['id'] == orderId);
  for (final entry in updatedFulfilled.entries) {
    final orderLine = (newOrder['items'] as List).whereType<Map>().singleWhere(
      (line) => line['id'] == entry.key,
    );
    orderLine['fulfilledQuantity'] = entry.value;
    orderLine['fulfilledDiscount'] = updatedDiscounts[entry.key] ?? 0.0;
  }
  final allComplete = (newOrder['items'] as List).whereType<Map>().every(
    (line) =>
        _number(line['fulfilledQuantity']) + 1e-8 >= _number(line['quantity']),
  );
  newOrder['status'] = allComplete ? 'Completed' : 'Partially fulfilled';
  newOrder['lastFulfilledAt'] = createdAt.toIso8601String();
  newOrder['lastFulfilledBy'] = actor;
  final postedRecord =
      (transaction.data[kind == 'sale' ? 'sales' : 'purchases'] as List)
          .cast<Map>()
          .firstWhere((record) => record['number'] == transaction.number);
  postedRecord['sourceOrderId'] = orderId;
  postedRecord['sourceOrderNumber'] = order['number'];
  postedRecord['orderLineAllocations'] = allocations;
  _audit(
    transaction.data,
    'Order fulfilled',
    '${order['number']} · ${transaction.number} · ${transaction.total.toStringAsFixed(2)}',
    createdAt.toIso8601String(),
    actor,
    summarizeAuditChanges(source, transaction.data),
  );
  return OrderResult(
    data: transaction.data,
    number: transaction.number,
    amount: transaction.total,
  );
}

OrderResult cancelOrder({
  required Map<String, dynamic> source,
  required String orderId,
  required String actor,
  DateTime? cancelledAt,
}) {
  final data = (jsonDecode(jsonEncode(source)) as Map).cast<String, dynamic>();
  final orders = (data['orders'] as List? ?? const []).whereType<Map>();
  final matches = orders.where((order) => order['id'] == orderId).toList();
  if (matches.length != 1) {
    throw const FormatException('The order could not be found.');
  }
  final order = matches.single;
  if (order['status'] == 'Completed' || order['status'] == 'Cancelled') {
    throw const FormatException('This order is already closed.');
  }
  final timestamp = (cancelledAt ?? DateTime.now()).toIso8601String();
  order['status'] = 'Cancelled';
  order['cancelledAt'] = timestamp;
  order['cancelledBy'] = actor;
  order['cancelledQuantities'] = [
    for (final line in (order['items'] as List? ?? const []).whereType<Map>())
      {
        'orderLineId': line['id'],
        'quantity': _money(
          _number(line['quantity']) - _number(line['fulfilledQuantity']),
        ),
      },
  ];
  _audit(
    data,
    'Order cancelled',
    '${order['number']} · ${order['contact']}',
    timestamp,
    actor,
    summarizeAuditChanges(source, data),
  );
  return OrderResult(
    data: data,
    number: '${order['number']}',
    amount: _number(order['amount']),
  );
}

String _nextOrderNumber(List orders, String prefix) {
  var greatest = 0;
  for (final raw in orders) {
    if (raw is! Map) continue;
    final match = RegExp('^${RegExp.escape(prefix)}-(\\d+)\$')
        .firstMatch('${raw['number'] ?? ''}');
    final parsed = int.tryParse(match?.group(1) ?? '');
    if (parsed != null && parsed > greatest) greatest = parsed;
  }
  return '$prefix-${(greatest + 1).toString().padLeft(5, '0')}';
}

void _audit(
  Map<String, dynamic> data,
  String action,
  String detail,
  String timestamp,
  String actor,
  List<String> changes,
) {
  final audit = data.putIfAbsent('audit', () => <dynamic>[]) as List;
  audit.insert(0, {
    'action': action,
    'detail': detail,
    'changes': changes,
    'at': timestamp,
    'user': actor,
  });
}

double _number(dynamic value) =>
    value is num ? value.toDouble() : double.tryParse('$value') ?? 0;

double _money(double value) => (value * 100).roundToDouble() / 100;

String _text(double value) => value == value.roundToDouble()
    ? value.toStringAsFixed(0)
    : value.toStringAsFixed(2);

String _dateOnly(DateTime date) => DateTime(
  date.year,
  date.month,
  date.day,
).toIso8601String().substring(0, 10);
