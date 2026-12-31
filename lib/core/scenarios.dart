import 'accounting.dart';
import 'financial_reports.dart';
import 'transactions.dart';

const scenarioVoucherTypes = <String>[
  'Optional',
  'Memorandum',
  'Reversing Journal',
];

Map<String, dynamic> buildScenario({
  required Map data,
  required String name,
  required bool includeActuals,
  required List<String> includedVoucherTypes,
  required String id,
  String? excludeId,
}) {
  final cleanName = name.trim();
  if (cleanName.isEmpty) {
    throw const FormatException('Enter a scenario name.');
  }
  final types = includedVoucherTypes.toSet();
  if (types.length != includedVoucherTypes.length ||
      types.any((type) => !scenarioVoucherTypes.contains(type))) {
    throw const FormatException(
      'Choose valid, distinct scenario voucher types.',
    );
  }
  final duplicate = (data['scenarios'] as List? ?? const [])
      .whereType<Map>()
      .any((scenario) {
        if (excludeId != null && '${scenario['id'] ?? ''}' == excludeId) {
          return false;
        }
        return '${scenario['name'] ?? ''}'.trim().toLowerCase() ==
            cleanName.toLowerCase();
      });
  if (duplicate) {
    throw const FormatException('A scenario with this name already exists.');
  }
  return {
    'id': id,
    'name': cleanName,
    'includeActuals': includeActuals,
    'includedVoucherTypes': scenarioVoucherTypes.where(types.contains).toList(),
    'active': true,
  };
}

Map<String, dynamic> buildScenarioVoucher({
  required Map<String, dynamic> data,
  required String scenarioId,
  required String voucherType,
  required String reference,
  required DateTime date,
  required List<Map<String, dynamic>> entries,
  required String actor,
  required String id,
  DateTime? applicableUntil,
}) {
  final scenario = (data['scenarios'] as List? ?? const [])
      .whereType<Map>()
      .where((record) => '${record['id'] ?? ''}' == scenarioId)
      .firstOrNull;
  if (scenario == null || scenario['active'] == false) {
    throw const FormatException('Choose an active scenario.');
  }
  if (!scenarioVoucherTypes.contains(voucherType)) {
    throw const FormatException('Choose a supported scenario voucher type.');
  }
  final cleanReference = reference.trim();
  if (cleanReference.isEmpty) {
    throw const FormatException('Enter a voucher description or reference.');
  }
  if (voucherType == 'Reversing Journal') {
    if (applicableUntil == null || _day(applicableUntil).isBefore(_day(date))) {
      throw const FormatException(
        'Choose an applicable-through date on or after the voucher date.',
      );
    }
  } else if (applicableUntil != null) {
    throw const FormatException(
      'Only reversing journals have an applicable-through date.',
    );
  }

  final validation = createManualJournal(
    data,
    reference: cleanReference,
    date: date,
    entries: entries,
    actor: actor,
    id: 'scenario-validation-$id',
  );
  final journal = (validation.data['journals'] as List).first as Map;
  return {
    'id': id,
    'scenarioId': scenarioId,
    'voucherType': voucherType,
    'reference': cleanReference,
    'date': journal['date'],
    if (applicableUntil != null) 'applicableUntil': _dayString(applicableUntil),
    'user': actor,
    'entries': (journal['entries'] as List)
        .map((entry) => Map<String, dynamic>.from(entry as Map))
        .toList(),
    'active': true,
    'createdAt': DateTime.now().toIso8601String(),
  };
}

/// Builds an optional or memorandum sale/purchase in an isolated snapshot and
/// stores only its projected accounting and inventory effects. The source
/// workspace is never modified.
Map<String, dynamic> buildScenarioTransaction({
  required Map<String, dynamic> data,
  required String scenarioId,
  required String voucherType,
  required TransactionInput input,
  required String id,
  String? excludeVoucherId,
}) {
  final scenario = (data['scenarios'] as List? ?? const [])
      .whereType<Map>()
      .where((record) => '${record['id'] ?? ''}' == scenarioId)
      .firstOrNull;
  if (scenario == null || scenario['active'] == false) {
    throw const FormatException('Choose an active scenario.');
  }
  if (!{'Optional', 'Memorandum'}.contains(voucherType)) {
    throw const FormatException(
      'Sales and purchase scenario vouchers must be Optional or Memorandum.',
    );
  }
  if (input.kind != 'sale' && input.kind != 'purchase') {
    throw const FormatException('Choose a scenario sale or purchase.');
  }
  final projectedBase = scenarioWorkspaceView(
    data,
    scenarioId,
    through: input.createdAt,
    excludeVoucherId: excludeVoucherId,
  );
  final result = createTransaction(projectedBase, input);
  final isSale = input.kind == 'sale';
  final key = isSale ? 'sales' : 'purchases';
  final document = (result.data[key] as List)
      .whereType<Map>()
      .where((record) => record['number'] == result.number)
      .first;
  final originalId = '${document['id']}';
  final scenarioNumber = 'SCN-${result.number}-$id';
  final savedDocument = Map<String, dynamic>.from(document)
    ..['id'] = 'scenario-$id'
    ..['number'] = scenarioNumber
    ..['scenarioVoucher'] = true;
  final journal = (result.data['journals'] as List)
      .whereType<Map>()
      .where((record) => record['sourceId'] == originalId)
      .first;
  final savedJournal = Map<String, dynamic>.from(journal)
    ..['id'] = 'scenario-journal-$id'
    ..['reference'] = scenarioNumber
    ..['sourceId'] = savedDocument['id']
    ..['scenarioVoucher'] = true;
  final stockMovements = (result.data['stockMovements'] as List)
      .whereType<Map>()
      .where((movement) => movement['reference'] == result.number)
      .map(
        (movement) => Map<String, dynamic>.from(movement)
          ..['id'] = 'scenario-stock-$id-${movement['productId']}'
          ..['reference'] = scenarioNumber
          ..['scenarioVoucher'] = true,
      )
      .toList();
  final payment = (result.data['payments'] as List)
      .whereType<Map>()
      .where((record) => record['sourceDocumentId'] == originalId)
      .firstOrNull;
  Map<String, dynamic>? savedPayment;
  if (payment != null) {
    savedPayment = Map<String, dynamic>.from(payment)
      ..['id'] = 'scenario-payment-$id'
      ..['sourceDocumentId'] = savedDocument['id']
      ..['note'] = scenarioNumber
      ..['scenarioVoucher'] = true;
  }
  final beforeContact = (projectedBase['contacts'] as List)
      .whereType<Map>()
      .where((record) => record['id'] == input.contactId)
      .first;
  final afterContact = (result.data['contacts'] as List)
      .whereType<Map>()
      .where((record) => record['id'] == input.contactId)
      .first;
  final voucher = <String, dynamic>{
    'id': id,
    'scenarioId': scenarioId,
    'voucherType': voucherType,
    'documentType': isSale ? 'Sale' : 'Purchase',
    'reference': scenarioNumber,
    'date': savedDocument['date'],
    'user': input.actor,
    'document': savedDocument,
    'journal': savedJournal,
    'stockMovements': stockMovements,
    'payment': ?savedPayment,
    'contactBalanceDelta':
        _number(afterContact['balance']) - _number(beforeContact['balance']),
    'active': true,
    'createdAt': DateTime.now().toIso8601String(),
  };
  final priorVoucher = (data['scenarioVouchers'] as List? ?? const [])
      .whereType<Map>()
      .where((record) => '${record['id'] ?? ''}' == id)
      .firstOrNull;
  voucher['active'] = priorVoucher?['active'] != false;
  final candidateData = Map<String, dynamic>.from(data)
    ..['scenarioVouchers'] = [
      voucher,
      for (final existingVoucher
          in (data['scenarioVouchers'] as List? ?? const [])
              .whereType<Map>()
              .where((record) => '${record['id'] ?? ''}' != id))
        existingVoucher,
    ];
  final candidateView = scenarioWorkspaceView(
    candidateData,
    scenarioId,
    through: DateTime(2100, 12, 31),
  );
  final overdrawnProduct = (candidateView['products'] as List? ?? const [])
      .whereType<Map>()
      .where((product) => _number(product['stock']) < -0.009)
      .firstOrNull;
  if (overdrawnProduct != null) {
    throw FormatException(
      'This dated transaction would make ${overdrawnProduct['name'] ?? 'a product'} stock go below zero in the scenario.',
    );
  }
  return voucher;
}

/// Builds an optional or memorandum receipt/payment against the projected
/// party balance. It uses the ordinary double-entry journal rules but stores
/// its journal and payment only inside the scenario voucher.
Map<String, dynamic> buildScenarioSettlement({
  required Map<String, dynamic> data,
  required String scenarioId,
  required String voucherType,
  required String kind,
  required String contactId,
  required double amount,
  required String paymentMode,
  required DateTime date,
  required String actor,
  required String id,
  Set<String> selectedInvoiceIds = const {},
  bool restrictToSelection = false,
  String? excludeVoucherId,
}) {
  final scenario = (data['scenarios'] as List? ?? const [])
      .whereType<Map>()
      .where((record) => '${record['id'] ?? ''}' == scenarioId)
      .firstOrNull;
  if (scenario == null || scenario['active'] == false) {
    throw const FormatException('Choose an active scenario.');
  }
  if (!{'Optional', 'Memorandum'}.contains(voucherType)) {
    throw const FormatException(
      'Scenario receipts and payments must be Optional or Memorandum.',
    );
  }
  if (kind != 'receipt' && kind != 'payment') {
    throw const FormatException('Choose a receipt or payment.');
  }
  if (!amount.isFinite || amount <= 0) {
    throw const FormatException('Enter an amount greater than zero.');
  }
  final roundedAmount = _money(amount);
  if (roundedAmount <= 0) {
    throw const FormatException('Amount must be at least one paisa.');
  }
  final mode = paymentMode.trim().toLowerCase();
  if (!{'cash', 'bank', 'upi'}.contains(mode)) {
    throw const FormatException('Choose Cash, Bank, or UPI.');
  }
  final projected = scenarioWorkspaceView(
    data,
    scenarioId,
    through: date,
    excludeVoucherId: excludeVoucherId,
  );
  final contact = (projected['contacts'] as List? ?? const [])
      .whereType<Map>()
      .where((record) => '${record['id'] ?? ''}' == contactId)
      .firstOrNull;
  final expectedType = kind == 'receipt' ? 'Customer' : 'Supplier';
  if (contact == null || contact['type'] != expectedType) {
    throw FormatException('Choose a valid $expectedType.');
  }
  final direction = kind == 'receipt' ? 'Received' : 'Paid';
  final invoiceKey = kind == 'receipt' ? 'sales' : 'purchases';
  final throughDate = _endOfDay(date);
  final allocation = allocatePaymentToInvoices(
    invoices: (projected[invoiceKey] as List? ?? const [])
        .whereType<Map>()
        .where((invoice) {
          final invoiceDate = DateTime.tryParse('${invoice['date'] ?? ''}');
          return invoiceDate != null && !invoiceDate.isAfter(throughDate);
        })
        .toList(),
    contactId: contactId,
    direction: direction,
    amount: roundedAmount,
    selectedInvoiceIds: selectedInvoiceIds,
    restrictToSelection: restrictToSelection,
  );
  final displayMode = mode == 'upi'
      ? 'UPI'
      : mode == 'bank'
      ? 'Bank'
      : 'Cash';
  final entries = paymentJournalEntries(
    direction: direction,
    amount: roundedAmount,
    allocated: roundedAmount - allocation.unallocated,
    paymentMode: displayMode,
  );
  final reference = 'SCN-${kind == 'receipt' ? 'RCT' : 'PAY'}-$id';
  final journalResult = createManualJournal(
    projected,
    reference: reference,
    date: date,
    entries: entries,
    actor: actor,
    id: 'scenario-journal-$id',
  );
  final payment = <String, dynamic>{
    'id': 'scenario-payment-$id',
    'contactId': contact['id'],
    'contact': contact['name'],
    'type': direction,
    'amount': roundedAmount,
    'date': date.toIso8601String(),
    'paymentMode': displayMode,
    'note': reference,
    'allocations': allocation.allocations,
    'unallocated': allocation.unallocated,
    'scenarioVoucher': true,
  };
  return {
    'id': id,
    'scenarioId': scenarioId,
    'voucherType': voucherType,
    'documentType': kind == 'receipt' ? 'Receipt' : 'Payment',
    'reference': reference,
    'date': date.toIso8601String(),
    'user': actor,
    'payment': payment,
    'journal': (journalResult.data['journals'] as List).first,
    'settlementInput': {
      'kind': kind,
      'contactId': contactId,
      'amount': roundedAmount,
      'paymentMode': displayMode,
      'date': date.toIso8601String(),
      'actor': actor,
      'selectedInvoiceIds': selectedInvoiceIds.toList(),
      'restrictToSelection': restrictToSelection,
    },
    'contactId': contactId,
    'contactBalanceDelta': kind == 'receipt' ? -roundedAmount : roundedAmount,
    'active': true,
    'createdAt': DateTime.now().toIso8601String(),
  };
}

/// Returns a temporary report view. Scenario entries are never written to the
/// actual journal collection; reversing entries cancel after their applicable
/// date only in this projected view.
Map<String, dynamic> scenarioWorkspaceView(
  Map<String, dynamic> data,
  String scenarioId, {
  required DateTime through,
  String? excludeVoucherId,
}) {
  final scenario = (data['scenarios'] as List? ?? const [])
      .whereType<Map>()
      .where((record) => '${record['id'] ?? ''}' == scenarioId)
      .firstOrNull;
  if (scenario == null || scenario['active'] == false) {
    throw const FormatException('Choose an active scenario.');
  }
  // Scenario effects live in a temporary snapshot. Keep every collection that
  // can be changed here isolated from the posted workspace.
  final projected = Map<String, dynamic>.from(data);
  for (final key in [
    'sales',
    'purchases',
    'payments',
    'stockMovements',
    'contacts',
    'products',
  ]) {
    projected[key] = (data[key] as List? ?? const [])
        .whereType<Map>()
        .map((record) => Map<String, dynamic>.from(record))
        .toList();
  }
  final journals = (projected['journals'] as List? ?? <dynamic>[])
      .whereType<Map>()
      .map((journal) => Map<String, dynamic>.from(journal))
      .toList();
  final includeActuals = scenario['includeActuals'] != false;
  if (!includeActuals) {
    journals.clear();
    for (final key in ['sales', 'purchases', 'payments', 'stockMovements']) {
      (projected[key] as List).clear();
    }
  }
  projected['journals'] = journals;
  final includedTypes = (scenario['includedVoucherTypes'] as List? ?? const [])
      .map((type) => '$type')
      .toSet();
  final cutoff = _endOfDay(through);
  for (final voucher
      in (projected['scenarioVouchers'] as List? ?? const [])
          .whereType<Map>()
          .where(
            (voucher) =>
                voucher['active'] != false &&
                '${voucher['scenarioId'] ?? ''}' == scenarioId &&
                '${voucher['id'] ?? ''}' != (excludeVoucherId ?? '') &&
                includedTypes.contains('${voucher['voucherType'] ?? ''}'),
          )
          .toList()
        ..sort(_compareScenarioVouchers)) {
    final date = DateTime.tryParse('${voucher['date'] ?? ''}');
    if (date == null || date.isAfter(cutoff)) continue;
    if (voucher['document'] is Map && voucher['journal'] is Map) {
      _projectScenarioTransaction(projected, journals, voucher);
      continue;
    }
    if (voucher['journal'] is Map &&
        const {'Receipt', 'Payment'}.contains(voucher['documentType'])) {
      final settlement = voucher['settlementInput'] is Map
          ? _rebuildScenarioSettlement(projected, voucher)
          : {
              'journal': Map<String, dynamic>.from(voucher['journal'] as Map),
              'payment': voucher['payment'],
              'contactBalanceDelta': voucher['contactBalanceDelta'],
            };
      journals.add(settlement['journal'] as Map<String, dynamic>);
      final payment = settlement['payment'];
      if (payment is Map) {
        (projected['payments'] as List).insert(0, payment);
        if (settlement['allocationsApplied'] != true) {
          _applyScenarioAllocations(projected, payment);
        }
      }
      final contact = (projected['contacts'] as List)
          .whereType<Map>()
          .where((record) => record['id'] == voucher['contactId'])
          .firstOrNull;
      if (contact != null) {
        contact['balance'] = _money(
          _number(contact['balance']) +
              _number(settlement['contactBalanceDelta']),
        );
      }
      continue;
    }
    final entries = (voucher['entries'] as List? ?? const [])
        .whereType<Map>()
        .map((entry) => Map<String, dynamic>.from(entry))
        .toList();
    journals.add({
      'id': 'scenario-${voucher['id']}',
      'reference': voucher['reference'],
      'date': voucher['date'],
      'user': voucher['user'],
      'scenarioVoucherType': voucher['voucherType'],
      'entries': entries,
    });
    if (voucher['voucherType'] != 'Reversing Journal') continue;
    final expires = DateTime.tryParse('${voucher['applicableUntil'] ?? ''}');
    if (expires == null || cutoff.isBefore(_endOfDay(expires))) continue;
    final reversalDate = DateTime(expires.year, expires.month, expires.day + 1);
    journals.add({
      'id': 'scenario-reversal-${voucher['id']}',
      'reference': 'Reversal · ${voucher['reference'] ?? ''}',
      'date': reversalDate.toIso8601String(),
      'user': voucher['user'],
      'scenarioVoucherType': 'Reversing Journal reversal',
      'entries': [
        for (final entry in entries)
          {
            'account': entry['account'],
            'debit': entry['credit'],
            'credit': entry['debit'],
            if (entry['costAllocations'] is List)
              'costAllocations': entry['costAllocations'],
          },
      ],
    });
  }
  projected['journals'] = journals;
  return projected;
}

void _projectScenarioTransaction(
  Map<String, dynamic> projected,
  List<Map<String, dynamic>> journals,
  Map voucher,
) {
  final isSale = voucher['documentType'] == 'Sale';
  final document = Map<String, dynamic>.from(voucher['document'] as Map);
  final items = (document['items'] as List? ?? const [])
      .whereType<Map>()
      .map((item) => Map<String, dynamic>.from(item))
      .toList();
  document['items'] = items;
  final effects = <String, Map<String, dynamic>>{};
  var rawSaleCost = 0.0;
  for (final item in items) {
    final productId = '${item['productId'] ?? ''}';
    final product = (projected['products'] as List)
        .whereType<Map>()
        .where((record) => '${record['id'] ?? ''}' == productId)
        .firstOrNull;
    final quantity = _number(item['quantity']);
    final unitCost = product == null
        ? _number(item['unitCost'])
        : _number(product['averageCost'] ?? product['cost']);
    if (isSale) {
      item['unitCost'] = unitCost;
      final lineCost = quantity * unitCost;
      rawSaleCost += lineCost;
      if (product == null) continue;
      final effect = effects.putIfAbsent(
        productId,
        () => {
          'product': product,
          'beforeQuantity': _number(product['stock']),
          'beforeCost': unitCost,
          'quantity': 0.0,
          'rawValue': 0.0,
        },
      );
      effect['quantity'] = _number(effect['quantity']) + quantity;
      effect['rawValue'] = _number(effect['rawValue']) + lineCost;
    } else if (product != null) {
      final effect = effects.putIfAbsent(
        productId,
        () => {
          'product': product,
          'beforeQuantity': _number(product['stock']),
          'beforeCost': unitCost,
          'quantity': 0.0,
          'rawValue': 0.0,
        },
      );
      effect['quantity'] = _number(effect['quantity']) + quantity;
      effect['rawValue'] =
          _number(effect['rawValue']) + _number(item['taxable']);
    }
  }
  final totalSaleCost = isSale ? _money(rawSaleCost) : 0.0;
  var allocatedSaleCost = 0.0;
  final effectEntries = effects.entries.toList();
  for (var index = 0; index < effectEntries.length; index++) {
    final entry = effectEntries[index];
    final effect = entry.value;
    final product = effect['product'] as Map;
    final beforeQuantity = _number(effect['beforeQuantity']);
    final beforeCost = _number(effect['beforeCost']);
    final quantity = _number(effect['quantity']);
    final valueDelta = isSale
        ? index == effectEntries.length - 1
              ? _money(totalSaleCost - allocatedSaleCost)
              : _money(_number(effect['rawValue']))
        : _money(_number(effect['rawValue']));
    allocatedSaleCost += isSale ? valueDelta : 0;
    final afterQuantity = _money(
      beforeQuantity + (isSale ? -quantity : quantity),
    );
    final afterValue =
        beforeQuantity * beforeCost + (isSale ? -valueDelta : valueDelta);
    product['stock'] = afterQuantity;
    product['averageCost'] = afterQuantity > 0
        ? afterValue / afterQuantity
        : 0.0;
    effect['afterQuantity'] = afterQuantity;
    effect['valueDelta'] = valueDelta;
  }

  final journal = Map<String, dynamic>.from(voucher['journal'] as Map);
  final journalEntries = (journal['entries'] as List? ?? const [])
      .whereType<Map>()
      .map((entry) => Map<String, dynamic>.from(entry))
      .toList();
  if (isSale) {
    final adjustedEntries = <Map<String, dynamic>>[];
    for (final entry in journalEntries) {
      if (entry['account'] == 'Cost of goods sold') {
        if (totalSaleCost <= 0) continue;
        entry['debit'] = totalSaleCost;
        entry['credit'] = 0.0;
      } else if (entry['account'] == 'Inventory' &&
          _number(entry['credit']) > 0) {
        if (totalSaleCost <= 0) continue;
        entry['credit'] = totalSaleCost;
        entry['debit'] = 0.0;
      }
      adjustedEntries.add(entry);
    }
    journal['entries'] = adjustedEntries;
  }
  journals.add(journal);

  final key = isSale ? 'sales' : 'purchases';
  (projected[key] as List).insert(0, document);
  final payment = voucher['payment'];
  if (payment is Map) {
    (projected['payments'] as List).insert(
      0,
      Map<String, dynamic>.from(payment),
    );
  }
  for (final rawMovement
      in (voucher['stockMovements'] as List? ?? const []).whereType<Map>()) {
    final movement = Map<String, dynamic>.from(rawMovement);
    final effect = effects['${movement['productId'] ?? ''}'];
    if (effect != null) {
      movement['before'] = effect['beforeQuantity'];
      movement['after'] = effect['afterQuantity'];
      movement['quantity'] = _number(effect['quantity']);
    }
    (projected['stockMovements'] as List).insert(0, movement);
  }
  final contact = (projected['contacts'] as List)
      .whereType<Map>()
      .where((record) => record['id'] == document['contactId'])
      .firstOrNull;
  if (contact != null) {
    contact['balance'] = _money(
      _number(contact['balance']) + _number(voucher['contactBalanceDelta']),
    );
  }
}

Map<String, dynamic> _rebuildScenarioSettlement(
  Map<String, dynamic> projected,
  Map voucher,
) {
  final input = Map<String, dynamic>.from(voucher['settlementInput'] as Map);
  final kind = '${input['kind'] ?? ''}';
  final direction = kind == 'receipt' ? 'Received' : 'Paid';
  final contactId = '${input['contactId'] ?? ''}';
  final amount = _number(input['amount']);
  final paymentMode = '${input['paymentMode'] ?? 'Cash'}';
  final invoiceKey = kind == 'receipt' ? 'sales' : 'purchases';
  final settlementDate = DateTime.tryParse(
    '${input['date'] ?? voucher['date'] ?? ''}',
  );
  final throughDate = settlementDate == null
      ? DateTime(2100, 12, 31, 23, 59, 59, 999)
      : _endOfDay(settlementDate);
  final allocation = allocatePaymentToInvoices(
    invoices: (projected[invoiceKey] as List? ?? const [])
        .whereType<Map>()
        .where((invoice) {
          final invoiceDate = DateTime.tryParse('${invoice['date'] ?? ''}');
          return invoiceDate != null && !invoiceDate.isAfter(throughDate);
        })
        .toList(),
    contactId: contactId,
    direction: direction,
    amount: amount,
    selectedInvoiceIds: (input['selectedInvoiceIds'] as List? ?? const [])
        .map((id) => '$id')
        .toSet(),
    restrictToSelection: input['restrictToSelection'] == true,
  );
  final reference = '${voucher['reference'] ?? ''}';
  final date = '${input['date'] ?? voucher['date'] ?? ''}';
  final entries = paymentJournalEntries(
    direction: direction,
    amount: amount,
    allocated: amount - allocation.unallocated,
    paymentMode: paymentMode,
  );
  return {
    'journal': {
      'id': 'scenario-journal-${voucher['id']}',
      'reference': reference,
      'date': date,
      'user': input['actor'] ?? voucher['user'],
      'manual': true,
      'scenarioVoucher': true,
      'entries': entries,
    },
    'payment': {
      'id': 'scenario-payment-${voucher['id']}',
      'contactId': contactId,
      'contact': (projected['contacts'] as List? ?? const [])
          .whereType<Map>()
          .where((contact) => '${contact['id'] ?? ''}' == contactId)
          .firstOrNull?['name'],
      'type': direction,
      'amount': amount,
      'date': date,
      'paymentMode': paymentMode,
      'note': reference,
      'allocations': allocation.allocations,
      'unallocated': allocation.unallocated,
      'scenarioVoucher': true,
    },
    'contactBalanceDelta': kind == 'receipt' ? -amount : amount,
    'allocationsApplied': true,
  };
}

void _applyScenarioAllocations(Map<String, dynamic> projected, Map payment) {
  final invoiceKey = payment['type'] == 'Received' ? 'sales' : 'purchases';
  for (final allocation
      in (payment['allocations'] as List? ?? const []).whereType<Map>()) {
    final invoice = (projected[invoiceKey] as List)
        .whereType<Map>()
        .where((record) => record['id'] == allocation['documentId'])
        .firstOrNull;
    if (invoice == null) continue;
    invoice['paid'] = _money(
      _number(invoice['paid']) + _number(allocation['amount']),
    );
    final netAmount =
        (_number(invoice['amount']) - _number(invoice['returnedAmount']))
            .clamp(0, double.infinity)
            .toDouble();
    invoice['status'] = netAmount == 0
        ? 'Returned'
        : _number(invoice['paid']) >= netAmount
        ? 'Paid'
        : 'Partial';
  }
}

int _compareScenarioVouchers(Map a, Map b) {
  final aDate = DateTime.tryParse('${a['date'] ?? ''}');
  final bDate = DateTime.tryParse('${b['date'] ?? ''}');
  if (aDate != null && bDate != null) {
    final dateOrder = aDate.compareTo(bDate);
    if (dateOrder != 0) return dateOrder;
  } else {
    final dateOrder = '${a['date'] ?? ''}'.compareTo('${b['date'] ?? ''}');
    if (dateOrder != 0) return dateOrder;
  }
  final createdOrder = '${a['createdAt'] ?? ''}'.compareTo(
    '${b['createdAt'] ?? ''}',
  );
  if (createdOrder != 0) return createdOrder;
  return '${a['id'] ?? ''}'.compareTo('${b['id'] ?? ''}');
}

Map<String, dynamic> scenarioFinancialComparison(
  Map<String, dynamic> data,
  String scenarioId, {
  required DateTime from,
  required DateTime through,
}) {
  final view = scenarioWorkspaceView(data, scenarioId, through: through);
  final actualPnl = profitAndLoss(data, from: from, through: through);
  final projectedPnl = profitAndLoss(view, from: from, through: through);
  final actualBalance = balanceSheet(data, asOf: through);
  final projectedBalance = balanceSheet(view, asOf: through);
  final actualCash = cashMovement(data, from: from, through: through);
  final projectedCash = cashMovement(view, from: from, through: through);
  final actualBalances = accountBalancesAsOf(data, asOf: through);
  final projectedBalances = accountBalancesAsOf(view, asOf: through);
  final actualReceivables = _number(actualBalances['Accounts receivable']);
  final projectedReceivables = _number(
    projectedBalances['Accounts receivable'],
  );
  final actualPayables = -_number(actualBalances['Accounts payable']);
  final projectedPayables = -_number(projectedBalances['Accounts payable']);
  final actualInventory = _number(actualBalances['Inventory']);
  final projectedInventory = _number(projectedBalances['Inventory']);
  return {
    'scenario': (data['scenarios'] as List? ?? const [])
        .whereType<Map>()
        .firstWhere((record) => '${record['id'] ?? ''}' == scenarioId),
    'from': _dayString(from),
    'through': _dayString(through),
    'actual': {
      'income': actualPnl['totalIncome'],
      'expenses': actualPnl['totalExpenses'],
      'netProfit': actualPnl['netProfit'],
      'assets': actualBalance['totalAssets'],
      'liabilities': actualBalance['totalLiabilities'],
      'equity': actualBalance['totalEquity'],
      'netCashMovement': actualCash['netMovement'],
      'closingCashAndBank': actualCash['closingCashAndBank'],
      'receivables': _money(actualReceivables),
      'payables': _money(actualPayables),
      'inventoryValue': actualInventory,
    },
    'projected': {
      'income': projectedPnl['totalIncome'],
      'expenses': projectedPnl['totalExpenses'],
      'netProfit': projectedPnl['netProfit'],
      'assets': projectedBalance['totalAssets'],
      'liabilities': projectedBalance['totalLiabilities'],
      'equity': projectedBalance['totalEquity'],
      'netCashMovement': projectedCash['netMovement'],
      'closingCashAndBank': projectedCash['closingCashAndBank'],
      'receivables': _money(projectedReceivables),
      'payables': _money(projectedPayables),
      'inventoryValue': projectedInventory,
    },
    'variance': {
      'income': _money(
        _number(projectedPnl['totalIncome']) -
            _number(actualPnl['totalIncome']),
      ),
      'expenses': _money(
        _number(projectedPnl['totalExpenses']) -
            _number(actualPnl['totalExpenses']),
      ),
      'netProfit': _money(
        _number(projectedPnl['netProfit']) - _number(actualPnl['netProfit']),
      ),
      'assets': _money(
        _number(projectedBalance['totalAssets']) -
            _number(actualBalance['totalAssets']),
      ),
      'liabilities': _money(
        _number(projectedBalance['totalLiabilities']) -
            _number(actualBalance['totalLiabilities']),
      ),
      'equity': _money(
        _number(projectedBalance['totalEquity']) -
            _number(actualBalance['totalEquity']),
      ),
      'netCashMovement': _money(
        _number(projectedCash['netMovement']) -
            _number(actualCash['netMovement']),
      ),
      'closingCashAndBank': _money(
        _number(projectedCash['closingCashAndBank']) -
            _number(actualCash['closingCashAndBank']),
      ),
      'receivables': _money(projectedReceivables - actualReceivables),
      'payables': _money(projectedPayables - actualPayables),
      'inventoryValue': _money(projectedInventory - actualInventory),
    },
  };
}

DateTime _day(DateTime value) => DateTime(value.year, value.month, value.day);
DateTime _endOfDay(DateTime value) =>
    DateTime(value.year, value.month, value.day, 23, 59, 59, 999);
String _dayString(DateTime value) =>
    '${value.year.toString().padLeft(4, '0')}-${value.month.toString().padLeft(2, '0')}-${value.day.toString().padLeft(2, '0')}';
double _number(dynamic value) =>
    value is num ? value.toDouble() : double.tryParse('$value') ?? 0;
double _money(double value) => (value * 100).roundToDouble() / 100;
