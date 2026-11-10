import 'dart:convert';

import 'gst_treatment.dart';
import 'gst_registrations.dart';
import 'audit_changes.dart';

class TransactionLineInput {
  const TransactionLineInput({
    required this.productId,
    required this.quantity,
    required this.unitPrice,
    this.discount = 0,
  });

  final String productId;
  final double quantity;
  final double unitPrice;
  final double discount;
}

class TransactionInput {
  const TransactionInput({
    required this.kind,
    required this.contactId,
    required this.productId,
    required this.quantity,
    required this.unitPrice,
    required this.paid,
    required this.createdAt,
    required this.actor,
    this.lines,
    this.paymentMode = 'Credit',
    this.dueDate,
    this.businessGstin,
    this.eCommerceGstin,
    this.eCommerceLiability,
  });

  final String kind; // sale | purchase
  final String contactId;
  // Kept for reading existing code and older invoices.
  final String productId;
  final double quantity;
  final double unitPrice;
  final double paid;
  final DateTime createdAt;
  final String actor;
  final List<TransactionLineInput>? lines;
  final String paymentMode;
  final DateTime? dueDate;
  final String? businessGstin;
  final String? eCommerceGstin;
  final String? eCommerceLiability; // TCS | 9(5)
}

class TransactionResult {
  const TransactionResult(this.data, this.number, this.total, this.tax);
  final Map<String, dynamic> data;
  final String number;
  final double total;
  final double tax;
}

class TransactionPreview {
  const TransactionPreview({
    required this.subtotal,
    required this.discount,
    required this.tax,
    required this.cgst,
    required this.sgst,
    required this.igst,
    required this.total,
  });

  final double subtotal;
  final double discount;
  final double tax;
  final double cgst;
  final double sgst;
  final double igst;
  final double total;
}

/// Calculates the bill summary shown before saving. This is read-only and
/// follows the same line rounding, GST split, and stock checks as posting.
TransactionPreview calculateTransactionPreview({
  required Map<String, dynamic> data,
  required String kind,
  required String contactId,
  required String businessGstin,
  required List<TransactionLineInput> lines,
  bool enforceAvailableStock = true,
}) {
  if (kind != 'sale' && kind != 'purchase') {
    throw const FormatException('Choose a sale or a purchase.');
  }
  if (lines.isEmpty) throw const FormatException('Add at least one product.');
  final isSale = kind == 'sale';
  final contacts = (data['contacts'] as List? ?? const []).cast<Map>();
  final contact = contacts.firstWhere(
    (candidate) => candidate['id'] == contactId,
    orElse: () =>
        throw const FormatException('Choose a valid customer or supplier.'),
  );
  if (contact['type'] != (isSale ? 'Customer' : 'Supplier')) {
    throw FormatException(
      'A $kind needs a ${isSale ? 'Customer' : 'Supplier'}.',
    );
  }
  final business = data['business'] as Map? ?? const {};
  final selectedGstin = businessGstin.trim().toUpperCase();
  final registrations = gstRegistrationsForBusiness(business);
  final registration = selectedGstin.isEmpty
      ? null
      : registrations
            .where((candidate) => candidate['gstin'] == selectedGstin)
            .firstOrNull;
  if (selectedGstin.isNotEmpty && registration == null) {
    throw const FormatException(
      'Choose a GST registration saved in the business profile.',
    );
  }
  final issuerGstin = registration?['gstin'] ?? business['gstin'];
  final issuerState = registration?['gstState'] ?? business['gstState'];
  final issuerStateCode = _stateCode(issuerState, issuerGstin);
  final contactStateCode = _stateCode(contact['gstState'], contact['gstin']);
  final products = (data['products'] as List? ?? const []).cast<Map>();
  final stockChanges = <String, double>{};
  var subtotal = 0.0;
  var discount = 0.0;
  var tax = 0.0;
  var cgst = 0.0;
  var sgst = 0.0;
  var igst = 0.0;
  for (final line in lines) {
    if (!line.quantity.isFinite || line.quantity <= 0) {
      throw const FormatException('Every quantity must be greater than zero.');
    }
    if (!line.unitPrice.isFinite ||
        line.unitPrice < 0 ||
        !line.discount.isFinite ||
        line.discount < 0) {
      throw const FormatException(
        'Price and discount must be valid non-negative amounts.',
      );
    }
    final product = products.firstWhere(
      (candidate) => candidate['id'] == line.productId,
      orElse: () =>
          throw const FormatException('A selected product no longer exists.'),
    );
    final stock = _number(product['stock']);
    final priorChange = stockChanges[line.productId] ?? 0;
    if (enforceAvailableStock &&
        isSale &&
        line.quantity > stock + priorChange) {
      throw FormatException(
        'Only ${_numberText(stock + priorChange)} ${product['unit'] ?? 'units'} of ${product['name']} are in stock.',
      );
    }
    final rate = effectiveGstRate(product);
    if (!rate.isFinite || rate < 0 || rate > 100) {
      throw const FormatException('GST rate must be between 0 and 100%.');
    }
    final gross = _money(line.quantity * line.unitPrice);
    if (!gross.isFinite) {
      throw const FormatException('A line value is larger than supported.');
    }
    if (line.discount > gross) {
      throw const FormatException('A line discount cannot exceed its value.');
    }
    final taxable = _money(gross - line.discount);
    final lineTax = _money(taxable * rate / 100);
    if (!taxable.isFinite || !lineTax.isFinite) {
      throw const FormatException(
        'The selected line produces an amount larger than supported.',
      );
    }
    final taxType = issuerStateCode == null || contactStateCode == null
        ? 'Unclassified'
        : issuerStateCode == contactStateCode
        ? 'Intra-state'
        : 'Inter-state';
    final lineCgst = taxType == 'Intra-state' ? _money(lineTax / 2) : 0.0;
    final lineSgst = taxType == 'Intra-state'
        ? _money(lineTax - lineCgst)
        : 0.0;
    final lineIgst = taxType == 'Inter-state' ? lineTax : 0.0;
    subtotal += taxable;
    discount += line.discount;
    tax += lineTax;
    cgst += lineCgst;
    sgst += lineSgst;
    igst += lineIgst;
    stockChanges[line.productId] =
        priorChange + (isSale ? -line.quantity : line.quantity);
  }
  if ([
    subtotal,
    discount,
    tax,
    cgst,
    sgst,
    igst,
  ].any((value) => !value.isFinite)) {
    throw const FormatException(
      'The transaction total is larger than the supported amount range.',
    );
  }
  subtotal = _money(subtotal);
  discount = _money(discount);
  tax = _money(tax);
  cgst = _money(cgst);
  sgst = _money(sgst);
  igst = _money(igst);
  return TransactionPreview(
    subtotal: subtotal,
    discount: discount,
    tax: tax,
    cgst: cgst,
    sgst: sgst,
    igst: igst,
    total: _money(subtotal + tax),
  );
}

class ExpenseInput {
  const ExpenseInput({
    required this.category,
    required this.amount,
    required this.paymentMode,
    required this.createdAt,
    required this.actor,
    this.note = '',
  });

  final String category;
  final double amount;
  final String paymentMode;
  final DateTime createdAt;
  final String actor;
  final String note;
}

class ExpenseResult {
  const ExpenseResult(this.data, this.id, this.amount, this.category);
  final Map<String, dynamic> data;
  final String id;
  final double amount;
  final String category;
}

/// Records an expense and balances its expense debit against the selected
/// cash, bank, or UPI (bank) payment account.
ExpenseResult createExpense(Map<String, dynamic> source, ExpenseInput input) {
  const categories = {
    'Rent',
    'Salary',
    'Electricity',
    'Transport',
    'Marketing',
    'Other',
  };
  if (!categories.contains(input.category)) {
    throw const FormatException('Choose a valid expense category.');
  }
  if (!input.amount.isFinite || input.amount <= 0) {
    throw const FormatException('Enter an expense amount greater than zero.');
  }
  if (!{'Cash', 'Bank', 'UPI'}.contains(input.paymentMode)) {
    throw const FormatException(
      'Choose Cash, Bank, or UPI as the payment mode.',
    );
  }

  final data = _copy(source);
  _ensureCollections(data);
  data.putIfAbsent('expenses', () => <dynamic>[]);
  final expenses = data['expenses'] as List;
  final id = 'EXP-${input.createdAt.microsecondsSinceEpoch}-${expenses.length}';
  final amount = _money(input.amount);
  if (amount <= 0) {
    throw const FormatException('Expense amount must be at least one paisa.');
  }
  final timestamp = input.createdAt.toIso8601String();
  expenses.insert(0, {
    'id': id,
    'category': input.category,
    'amount': amount,
    'paymentMode': input.paymentMode,
    'note': input.note.trim(),
    'date': timestamp,
    'createdBy': input.actor,
  });
  final entries = <Map<String, dynamic>>[];
  _entry(entries, 'Expense · ${input.category}', amount, 0);
  _entry(entries, _cashAccount(input.paymentMode), 0, amount);
  (data['journals'] as List).insert(
    0,
    _journal(
      id,
      timestamp,
      input.actor,
      entries,
      sourceType: 'expense',
      sourceId: id,
    ),
  );
  return ExpenseResult(data, id, amount, input.category);
}

class PaymentAllocationResult {
  const PaymentAllocationResult({
    required this.allocations,
    required this.unallocated,
  });

  final List<Map<String, dynamic>> allocations;
  final double unallocated;
}

class AdvanceAllocationResult {
  const AdvanceAllocationResult({
    required this.data,
    required this.applied,
    required this.remaining,
  });

  final Map<String, dynamic> data;
  final double applied;
  final double remaining;
}

/// Applies part of a recorded customer/supplier advance to selected open
/// invoices. The reclassification journal leaves cash and the contact's net
/// balance unchanged while updating invoice allocations and payment history.
AdvanceAllocationResult applyPaymentAdvance(
  Map<String, dynamic> source, {
  required String paymentId,
  required Set<String> selectedInvoiceIds,
  required DateTime createdAt,
  required String actor,
  required String journalId,
}) {
  if (selectedInvoiceIds.isEmpty) {
    throw const FormatException('Choose at least one open invoice.');
  }
  final data = _copy(source);
  final payment = (data['payments'] as List? ?? const [])
      .cast<Map>()
      .where((item) => '${item['id']}' == paymentId)
      .firstOrNull;
  if (payment == null || payment['legacyImported'] == true) {
    throw const FormatException('This payment cannot be allocated.');
  }
  final direction = '${payment['type']}';
  if (direction != 'Received' && direction != 'Paid') {
    throw const FormatException('This payment direction is not supported.');
  }
  final unallocated = _money(_number(payment['unallocated']));
  if (!unallocated.isFinite || unallocated <= 0) {
    throw const FormatException('This payment has no unallocated advance.');
  }
  final contactId = '${payment['contactId'] ?? ''}';
  final invoiceKey = direction == 'Received' ? 'sales' : 'purchases';
  final invoices = (data[invoiceKey] as List? ?? const []).cast<Map>();
  final allocation = allocatePaymentToInvoices(
    invoices: invoices,
    contactId: contactId,
    direction: direction,
    amount: unallocated,
    selectedInvoiceIds: selectedInvoiceIds,
    restrictToSelection: true,
  );
  final applied = _money(unallocated - allocation.unallocated);
  if (applied <= 0) {
    throw const FormatException(
      'No amount could be applied to those invoices.',
    );
  }

  final previousAllocations = (payment['allocations'] as List? ?? const [])
      .whereType<Map>()
      .map((item) => Map<String, dynamic>.from(item))
      .toList();
  payment['allocations'] = [...previousAllocations, ...allocation.allocations];
  payment['unallocated'] = allocation.unallocated;
  final advance = payment['gstr1ServiceAdvance'];
  if (direction == 'Received' && advance is Map) {
    final advanceData = Map<String, dynamic>.from(advance);
    final adjustments = (advanceData['adjustments'] as List? ?? const [])
        .whereType<Map>()
        .map((entry) => Map<String, dynamic>.from(entry))
        .toList();
    final receiptDate = DateTime.tryParse('${payment['date'] ?? ''}');
    final originalGross = _number(advanceData['originalGrossValue']);
    final originalTaxable = _number(advanceData['taxableValue']);
    final originalCess = _number(advanceData['cess']);
    final previouslyAdjusted = adjustments.fold<double>(
      0,
      (sum, entry) => sum + _number(entry['taxableValue']),
    );
    var remainingTaxable = (originalTaxable - previouslyAdjusted)
        .clamp(0, double.infinity)
        .toDouble();
    for (final item in allocation.allocations) {
      final invoice = invoices
          .where((candidate) => candidate['id'] == item['documentId'])
          .firstOrNull;
      if (invoice == null) continue;
      final invoiceDate = DateTime.tryParse('${invoice['date'] ?? ''}');
      if (receiptDate == null || invoiceDate == null) {
        advanceData['reviewNote'] =
            'An advance allocation has a missing receipt or invoice date.';
        continue;
      }
      if (!invoiceDate.isAfter(receiptDate)) {
        advanceData['reviewNote'] = 'An advance was applied to an invoice dated on or before receipt; review Table 11 classification.';
        continue;
      }
      if (originalGross <= 0 || remainingTaxable <= 0) {
        advanceData['reviewNote'] =
            'The allocated value exceeds the recorded taxable advance.';
        continue;
      }
      final taxableAllocation = _money(
        (_number(item['amount']) * originalTaxable / originalGross)
            .clamp(0, remainingTaxable)
            .toDouble(),
      );
      if (taxableAllocation <= 0) continue;
      final previouslyAllocatedCess = adjustments.fold<double>(
        0,
        (sum, entry) => sum + _number(entry['cess']),
      );
      final cessAllocation = _money(
        (_number(item['amount']) * originalCess / originalGross)
            .clamp(0, originalCess - previouslyAllocatedCess)
            .toDouble(),
      );
      adjustments.add({
        'invoiceId': invoice['id'],
        'invoiceNumber': invoice['number'],
        'invoiceDate': invoiceDate.toIso8601String(),
        'taxableValue': taxableAllocation,
        'cess': cessAllocation,
      });
      remainingTaxable = _money(remainingTaxable - taxableAllocation);
    }
    advanceData['adjustments'] = adjustments;
    payment['gstr1ServiceAdvance'] = advanceData;
  }

  _ensureCollections(data);
  final entries = <Map<String, dynamic>>[];
  if (direction == 'Received') {
    _entry(entries, 'Customer advances', applied, 0);
    _entry(entries, 'Accounts receivable', 0, applied);
  } else {
    _entry(entries, 'Accounts payable', applied, 0);
    _entry(entries, 'Supplier advances', 0, applied);
  }
  final timestamp = createdAt.toIso8601String();
  (data['journals'] as List).insert(
    0,
    _journal(
      'ADV-$journalId',
      timestamp,
      actor,
      entries,
      sourceType: 'paymentAllocation',
      sourceId: paymentId,
    ),
  );
  return AdvanceAllocationResult(
    data: data,
    applied: applied,
    remaining: allocation.unallocated,
  );
}

/// Builds a balanced payment journal while keeping excess receipts/payments as
/// customer or supplier advances instead of distorting receivables/payables.
List<Map<String, dynamic>> paymentJournalEntries({
  required String direction,
  required double amount,
  required double allocated,
  required String paymentMode,
}) {
  if (direction != 'Received' && direction != 'Paid') {
    throw const FormatException('Choose whether money was received or paid.');
  }
  if (!{'Cash', 'Bank', 'UPI'}.contains(paymentMode)) {
    throw const FormatException(
      'Choose Cash, Bank, or UPI as the payment mode.',
    );
  }
  if (!amount.isFinite || !allocated.isFinite || amount <= 0 || allocated < 0) {
    throw const FormatException('Payment amounts must be valid and positive.');
  }
  final total = _money(amount);
  final applied = _money(allocated);
  if (total <= 0) {
    throw const FormatException('Payment must be at least one paisa.');
  }
  if (applied > total) {
    throw const FormatException('Allocated amount cannot exceed the payment.');
  }
  final advance = _money(total - applied);
  final cashAccount = _cashAccount(paymentMode);
  final entries = <Map<String, dynamic>>[];
  if (direction == 'Received') {
    _entry(entries, cashAccount, total, 0);
    _entry(entries, 'Accounts receivable', 0, applied);
    _entry(entries, 'Customer advances', 0, advance);
  } else {
    _entry(entries, 'Accounts payable', applied, 0);
    _entry(entries, 'Supplier advances', advance, 0);
    _entry(entries, cashAccount, 0, total);
  }
  return entries;
}

/// Applies a receipt/payment to open invoices for one contact. With no explicit
/// selection it uses oldest-first; an explicit selection never spills into
/// other invoices, leaving any excess unallocated.
PaymentAllocationResult allocatePaymentToInvoices({
  required List<Map> invoices,
  required String contactId,
  required String direction,
  required double amount,
  Set<String> selectedInvoiceIds = const {},
  bool restrictToSelection = false,
}) {
  if (direction != 'Received' && direction != 'Paid') {
    throw const FormatException('Choose whether money was received or paid.');
  }
  if (!amount.isFinite || amount <= 0) {
    throw const FormatException('Enter an amount greater than zero.');
  }
  final paymentAmount = _money(amount);
  if (paymentAmount <= 0) {
    throw const FormatException('Payment must be at least one paisa.');
  }
  final candidates = invoices.where((invoice) {
    if (invoice['contactId'] != contactId ||
        invoice['legacyImported'] == true) {
      return false;
    }
    final remaining = _money(
      _number(invoice['amount']) -
          _number(invoice['returnedAmount']) -
          _number(invoice['paid']),
    ).clamp(0, double.infinity).toDouble();
    return remaining > 0 &&
        (!restrictToSelection ||
            selectedInvoiceIds.contains('${invoice['id']}'));
  }).toList()..sort((a, b) => '${a['date']}'.compareTo('${b['date']}'));
  if (restrictToSelection && selectedInvoiceIds.isNotEmpty) {
    final candidateIds = candidates
        .map((invoice) => '${invoice['id']}')
        .toSet();
    if (!candidateIds.containsAll(selectedInvoiceIds)) {
      throw const FormatException(
        'A selected invoice is no longer open for this person.',
      );
    }
  }
  final allocations = <Map<String, dynamic>>[];
  var unallocated = paymentAmount;
  for (final invoice in candidates) {
    if (unallocated <= 0) break;
    final remaining = _money(
      _number(invoice['amount']) -
          _number(invoice['returnedAmount']) -
          _number(invoice['paid']),
    ).clamp(0, double.infinity).toDouble();
    final applied = _money(remaining < unallocated ? remaining : unallocated);
    invoice['paid'] = _money(_number(invoice['paid']) + applied);
    final netAmount = _money(
      _number(invoice['amount']) - _number(invoice['returnedAmount']),
    ).clamp(0, double.infinity).toDouble();
    invoice['status'] = netAmount == 0
        ? 'Returned'
        : _number(invoice['paid']) >= netAmount
        ? 'Paid'
        : 'Partial';
    allocations.add({
      'documentId': invoice['id'],
      'number': invoice['number'],
      'amount': applied,
    });
    unallocated = _money(
      (unallocated - applied).clamp(0, double.infinity).toDouble(),
    );
  }
  return PaymentAllocationResult(
    allocations: allocations,
    unallocated: unallocated,
  );
}

/// Creates a document, its stock movements, payment, journal and audit event
/// in one snapshot. The UI writes the returned snapshot atomically.
TransactionResult createTransaction(
  Map<String, dynamic> source,
  TransactionInput input,
) {
  if (input.kind != 'sale' && input.kind != 'purchase') {
    throw const FormatException('Choose a sale or a purchase.');
  }
  if (!input.paid.isFinite || input.paid < 0) {
    throw const FormatException('Payment cannot be negative.');
  }
  final paid = _money(input.paid);
  if (input.paid > 0 && paid <= 0) {
    throw const FormatException('Payment must be at least one paisa.');
  }
  final dueDate =
      input.dueDate ?? input.createdAt.add(const Duration(days: 30));
  final invoiceDay = DateTime(
    input.createdAt.year,
    input.createdAt.month,
    input.createdAt.day,
  );
  final dueDay = DateTime(dueDate.year, dueDate.month, dueDate.day);
  if (dueDay.isBefore(invoiceDay)) {
    throw const FormatException('Due date cannot be before the document date.');
  }
  const paymentModes = {
    'cash': 'Cash',
    'bank': 'Bank',
    'upi': 'UPI',
    'credit': 'Credit',
  };
  final selectedPaymentMode =
      paymentModes[input.paymentMode.trim().toLowerCase()];
  if (selectedPaymentMode == null) {
    throw const FormatException('Choose Cash, Bank, UPI, or Credit.');
  }
  if (selectedPaymentMode == 'Credit' && paid > 0) {
    throw const FormatException(
      'Choose Cash, Bank, or UPI when recording money paid now.',
    );
  }
  // A document with no payment is a credit sale/purchase, even if Cash was
  // selected in an older UI or by a caller using the previous default.
  final paymentMode = paid == 0 ? 'Credit' : selectedPaymentMode;
  final data = _copy(source);
  _ensureCollections(data);
  final isSale = input.kind == 'sale';
  final contacts = (data['contacts'] as List).cast<Map>();
  final contact = contacts.firstWhere(
    (c) => c['id'] == input.contactId,
    orElse: () =>
        throw const FormatException('Choose a valid customer or supplier.'),
  );
  final expectedType = isSale ? 'Customer' : 'Supplier';
  if (contact['type'] != expectedType) {
    throw FormatException(
      'A ${isSale ? 'sale' : 'purchase'} needs a $expectedType.',
    );
  }

  final business = (data['business'] as Map?) ?? const {};
  final selectedGstin = (input.businessGstin ?? '').trim().toUpperCase();
  final eCommerceGstin = (input.eCommerceGstin ?? '').trim().toUpperCase();
  final eCommerceLiability = (input.eCommerceLiability ?? '').trim();
  if (eCommerceGstin.isNotEmpty && !isValidGstin(eCommerceGstin)) {
    throw const FormatException('Enter a valid e-commerce operator GSTIN.');
  }
  if ((eCommerceGstin.isEmpty) != (eCommerceLiability.isEmpty) ||
      (eCommerceLiability.isNotEmpty &&
          !{'TCS', '9(5)'}.contains(eCommerceLiability))) {
    throw const FormatException(
      'Choose an e-commerce liability type and enter its operator GSTIN.',
    );
  }
  final registrations = gstRegistrationsForBusiness(business);
  final issuingRegistration = selectedGstin.isEmpty
      ? null
      : registrations
            .where((registration) => registration['gstin'] == selectedGstin)
            .firstOrNull;
  if (selectedGstin.isNotEmpty && issuingRegistration == null) {
    throw const FormatException(
      'Choose a GST registration saved in the business profile.',
    );
  }
  final issuingGstin =
      issuingRegistration?['gstin'] ??
      (selectedGstin.isEmpty ? business['gstin'] : null);
  final issuingState = issuingRegistration?['gstState'] ?? business['gstState'];

  final lines =
      input.lines ??
      [
        TransactionLineInput(
          productId: input.productId,
          quantity: input.quantity,
          unitPrice: input.unitPrice,
        ),
      ];
  if (lines.isEmpty) throw const FormatException('Add at least one product.');
  final products = (data['products'] as List).cast<Map>();
  final outputLines = <Map<String, dynamic>>[];
  var subtotal = 0.0;
  var discount = 0.0;
  var tax = 0.0;
  var inventoryCost = 0.0;
  var cgst = 0.0;
  var sgst = 0.0;
  var igst = 0.0;
  String? documentTaxType;
  final changes = <String, double>{};
  final purchaseInventoryValues = <String, double>{};
  for (final line in lines) {
    if (!line.quantity.isFinite || line.quantity <= 0) {
      throw const FormatException('Every quantity must be greater than zero.');
    }
    if (!line.unitPrice.isFinite ||
        line.unitPrice < 0 ||
        !line.discount.isFinite ||
        line.discount < 0) {
      throw const FormatException(
        'Price and discount must be valid non-negative amounts.',
      );
    }
    final product = products.firstWhere(
      (p) => p['id'] == line.productId,
      orElse: () =>
          throw const FormatException('A selected product no longer exists.'),
    );
    final stock = _number(product['stock']);
    final unitCost = _number(product['averageCost'] ?? product['cost']);
    if (!stock.isFinite || !unitCost.isFinite || unitCost < 0) {
      throw const FormatException(
        'The selected product has invalid stock or purchase-cost data.',
      );
    }
    final priorChange = changes[line.productId] ?? 0;
    if (isSale && line.quantity > stock + priorChange) {
      throw FormatException(
        'Only ${_numberText(stock + priorChange)} ${product['unit'] ?? 'units'} of ${product['name']} are in stock.',
      );
    }
    final treatment = gstTreatment(product);
    final rate = effectiveGstRate(product);
    if (!rate.isFinite || rate < 0 || rate > 100) {
      throw const FormatException('GST rate must be between 0 and 100%.');
    }
    final gross = _money(line.quantity * line.unitPrice);
    if (!gross.isFinite) {
      throw const FormatException('A line value is larger than supported.');
    }
    if (line.discount > gross) {
      throw const FormatException('A line discount cannot exceed its value.');
    }
    final taxable = _money(gross - line.discount);
    final lineTax = _money(taxable * rate / 100);
    final lineAmount = _money(taxable + lineTax);
    final lineInventoryCost = line.quantity * unitCost;
    if (!taxable.isFinite ||
        !lineTax.isFinite ||
        !lineAmount.isFinite ||
        !lineInventoryCost.isFinite) {
      throw const FormatException(
        'The selected line produces an amount larger than supported.',
      );
    }
    final businessState = _stateCode(issuingState, issuingGstin);
    final contactState = _stateCode(contact['gstState'], contact['gstin']);
    final taxType = businessState == null || contactState == null
        ? 'Unclassified'
        : businessState == contactState
        ? 'Intra-state'
        : 'Inter-state';
    final lineCgst = taxType == 'Intra-state' ? _money(lineTax / 2) : 0.0;
    final lineSgst = taxType == 'Intra-state'
        ? _money(lineTax - lineCgst)
        : 0.0;
    final lineIgst = taxType == 'Inter-state' ? lineTax : 0.0;
    outputLines.add({
      'productId': product['id'],
      'product': product['name'],
      'sku': product['sku'] ?? '',
      'quantity': line.quantity,
      'unit': product['unit'] ?? 'pcs',
      'unitPrice': line.unitPrice,
      'unitCost': isSale ? unitCost : line.unitPrice,
      'discount': line.discount,
      'taxRate': rate,
      'gstTreatment': treatment,
      'hsn': product['hsn'] ?? '',
      'taxType': taxType,
      'cgst': lineCgst,
      'sgst': lineSgst,
      'igst': lineIgst,
      'taxable': taxable,
      'tax': lineTax,
      'amount': lineAmount,
    });
    changes[line.productId] =
        priorChange + (isSale ? -line.quantity : line.quantity);
    if (!isSale) {
      purchaseInventoryValues[line.productId] =
          (purchaseInventoryValues[line.productId] ?? 0) + taxable;
    }
    subtotal += taxable;
    discount += line.discount;
    tax += lineTax;
    cgst += lineCgst;
    sgst += lineSgst;
    igst += lineIgst;
    documentTaxType ??= taxType;
    if (documentTaxType != taxType) documentTaxType = 'Mixed';
    inventoryCost += lineInventoryCost;
  }
  if ([
    subtotal,
    discount,
    tax,
    cgst,
    sgst,
    igst,
    inventoryCost,
  ].any((value) => !value.isFinite)) {
    throw const FormatException(
      'The transaction total is larger than the supported amount range.',
    );
  }
  subtotal = _money(subtotal);
  discount = _money(discount);
  tax = _money(tax);
  final total = _money(subtotal + tax);
  if (paid > total) {
    throw const FormatException('Payment cannot be greater than the total.');
  }

  final records = data[isSale ? 'sales' : 'purchases'] as List;
  final number = _nextNumber(records, isSale ? 'INV' : 'PUR');
  final timestamp = input.createdAt.toIso8601String();
  final record = <String, dynamic>{
    'id': '${input.createdAt.microsecondsSinceEpoch}-${records.length}',
    'number': number,
    'contactId': contact['id'],
    'contact': contact['name'],
    if (issuingGstin != null && '$issuingGstin'.trim().isNotEmpty)
      'businessGstin': issuingGstin,
    if (isSale && eCommerceGstin.isNotEmpty) ...{
      'eCommerceGstin': eCommerceGstin,
      'eCommerceLiability': eCommerceLiability,
    },
    if (issuingState != null && '$issuingState'.trim().isNotEmpty)
      'businessGstState': issuingState,
    if ('${issuingRegistration?['address'] ?? ''}'.trim().isNotEmpty)
      'businessAddress': issuingRegistration?['address'],
    if ('${issuingRegistration?['location'] ?? ''}'.trim().isNotEmpty)
      'businessLocation': issuingRegistration?['location'],
    if ('${issuingRegistration?['pincode'] ?? ''}'.trim().isNotEmpty)
      'businessPincode': issuingRegistration?['pincode'],
    'items': outputLines,
    'productId': outputLines.first['productId'],
    'product': outputLines.length == 1
        ? outputLines.first['product']
        : '${outputLines.length} products',
    'quantity': outputLines.length == 1 ? outputLines.first['quantity'] : null,
    'subtotal': subtotal,
    'discount': discount,
    'tax': tax,
    'taxType': documentTaxType ?? 'Unclassified',
    'cgst': _money(cgst),
    'sgst': _money(sgst),
    'igst': _money(igst),
    'amount': total,
    'paid': paid,
    'paymentMode': paymentMode,
    'dueDate': dueDate.toIso8601String(),
    'date': timestamp,
    'status': paid == total
        ? 'Paid'
        : paid > 0
        ? 'Partial'
        : 'Due',
    'createdBy': input.actor,
  };
  records.insert(0, record);
  for (final entry in changes.entries) {
    final product = products.firstWhere((p) => p['id'] == entry.key);
    final before = _number(product['stock']);
    final after = _money(before + entry.value);
    if (!isSale) {
      final priorUnitCost = _number(product['averageCost'] ?? product['cost']);
      final inventoryValue =
          before * priorUnitCost + (purchaseInventoryValues[entry.key] ?? 0);
      if (!inventoryValue.isFinite || inventoryValue < 0) {
        throw const FormatException(
          'The resulting inventory value is outside the supported range.',
        );
      }
      product['averageCost'] = after > 0 ? inventoryValue / after : 0.0;
    }
    product['stock'] = after;
    (data['stockMovements'] as List).insert(0, {
      'id': '${record['id']}-stock-${entry.key}',
      'productId': entry.key,
      'product': product['name'],
      'type': isSale ? 'Sale' : 'Purchase',
      'quantity': entry.value.abs(),
      'before': before,
      'after': after,
      'reference': number,
      'date': timestamp,
      'user': input.actor,
    });
  }
  final outstanding = _money(total - paid);
  contact['balance'] = _money(
    _number(contact['balance']) + (isSale ? outstanding : -outstanding),
  );
  final cashAccount = _cashAccount(paymentMode);
  final journal = <Map<String, dynamic>>[];
  if (isSale) {
    _entry(journal, 'Accounts receivable', outstanding, 0);
    _entry(journal, cashAccount, paid, 0);
    _entry(journal, 'Sales', 0, subtotal);
    _entry(journal, 'GST output CGST', 0, cgst);
    _entry(journal, 'GST output SGST', 0, sgst);
    _entry(journal, 'GST output IGST', 0, igst);
    _entry(
      journal,
      'GST output unclassified',
      0,
      _money(tax - cgst - sgst - igst),
    );
    _entry(journal, 'Cost of goods sold', _money(inventoryCost), 0);
    _entry(journal, 'Inventory', 0, _money(inventoryCost));
  } else {
    _entry(journal, 'Inventory', subtotal, 0);
    _entry(journal, 'GST input CGST', cgst, 0);
    _entry(journal, 'GST input SGST', sgst, 0);
    _entry(journal, 'GST input IGST', igst, 0);
    _entry(
      journal,
      'GST input unclassified',
      _money(tax - cgst - sgst - igst),
      0,
    );
    _entry(journal, cashAccount, 0, paid);
    _entry(journal, 'Accounts payable', 0, outstanding);
  }
  (data['journals'] as List).insert(
    0,
    _journal(
      number,
      timestamp,
      input.actor,
      journal,
      sourceType: isSale ? 'sale' : 'purchase',
      sourceId: '${record['id']}',
    ),
  );
  if (paid > 0) {
    (data['payments'] as List).insert(0, {
      'id': '${record['id']}-payment',
      'contactId': contact['id'],
      'contact': contact['name'],
      'type': isSale ? 'Received' : 'Paid',
      'amount': paid,
      'date': timestamp,
      'sourceDocumentId': record['id'],
      'embeddedInDocumentJournal': true,
      'note': number,
      'allocations': [
        {'documentId': record['id'], 'number': number, 'amount': paid},
      ],
      'paymentMode': paymentMode,
      'createdBy': input.actor,
    });
  }
  _audit(
    data,
    isSale ? 'Sale created' : 'Purchase recorded',
    '$number · ${contact['name']} · ₹${total.toStringAsFixed(2)}',
    timestamp,
    input.actor,
    summarizeAuditChanges(source, data),
  );
  return TransactionResult(data, number, total, tax);
}

/// Records a full or partial return against an original invoice or purchase.
TransactionResult createReturn({
  required Map<String, dynamic> source,
  required String kind,
  required String originalId,
  required Map<String, double> returnedQuantities,
  required DateTime createdAt,
  required String actor,
}) {
  if (kind != 'sale' && kind != 'purchase') {
    throw const FormatException('Choose a valid return type.');
  }
  final data = _copy(source);
  _ensureCollections(data);
  final isSale = kind == 'sale';
  final list = data[isSale ? 'sales' : 'purchases'] as List;
  final original = list.cast<Map>().firstWhere(
    (r) => r['id'] == originalId,
    orElse: () => throw const FormatException('Original document not found.'),
  );
  if (original['legacyImported'] == true) {
    throw const FormatException(
      'This imported historical voucher cannot change current stock or balances. Record the return as a new current transaction after reconciling opening balances.',
    );
  }
  if (original['isReturn'] == true) {
    throw const FormatException('A return cannot be returned again.');
  }
  final items =
      (original['items'] as List?)?.cast<Map>() ??
      [
        {
          'productId': original['productId'],
          'product': original['product'],
          'quantity': original['quantity'],
          'unitPrice': original['unitPrice'],
          'taxRate': original['taxRate'],
          'discount': 0,
        },
      ];
  final contact = (data['contacts'] as List).cast<Map>().firstWhere(
    (c) => c['id'] == original['contactId'],
  );
  final priorReturns = (data['returns'] as List)
      .where((r) => r['originalId'] == originalId)
      .toList();
  final previouslyReturned = <String, double>{};
  for (final prior in priorReturns) {
    for (final line in (prior['items'] as List).cast<Map>()) {
      final id = '${line['productId']}';
      previouslyReturned[id] =
          (previouslyReturned[id] ?? 0) + _number(line['quantity']);
    }
  }
  final requestRemaining = Map<String, double>.from(returnedQuantities);
  final priorRemaining = Map<String, double>.from(previouslyReturned);
  final returnLines = <Map<String, dynamic>>[];
  var amount = 0.0;
  var tax = 0.0;
  var returnedCost = 0.0;
  var returnedPurchaseCarryingCost = 0.0;
  var cgst = 0.0;
  var sgst = 0.0;
  var igst = 0.0;
  final timestamp = createdAt.toIso8601String();
  for (final item in items) {
    final id = '${item['productId']}';
    final requested = returnedQuantities[id] ?? 0;
    if (!requested.isFinite || requested < 0) {
      throw const FormatException('Return quantities cannot be negative.');
    }
    final sold = _number(item['quantity']);
    final priorOnLine = (priorRemaining[id] ?? 0).clamp(0, sold).toDouble();
    priorRemaining[id] = (priorRemaining[id] ?? 0) - priorOnLine;
    final available = (sold - priorOnLine).clamp(0, double.infinity).toDouble();
    final quantity = (requestRemaining[id] ?? 0).clamp(0, available).toDouble();
    requestRemaining[id] = (requestRemaining[id] ?? 0) - quantity;
    if (requested >
        (_itemsQuantity(items, id) - (previouslyReturned[id] ?? 0))) {
      throw FormatException(
        'Return quantity exceeds remaining quantity for ${item['product']}.',
      );
    }
    if (quantity == 0) continue;
    final product = (data['products'] as List).cast<Map>().firstWhere(
      (p) => p['id'] == id,
    );
    final averageCost = _number(product['averageCost'] ?? product['cost']);
    final unitCost = _number(item['unitCost']) > 0
        ? _number(item['unitCost'])
        : averageCost;
    if (!averageCost.isFinite || averageCost < 0) {
      throw const FormatException('The product has an invalid inventory cost.');
    }
    if (isSale) {
      returnedCost += quantity * unitCost;
    } else {
      returnedPurchaseCarryingCost += quantity * averageCost;
    }
    final taxable = _money(
      quantity *
          _number(item['unitPrice']) *
          (1 -
              _number(item['discount']) /
                  (_number(item['quantity']) * _number(item['unitPrice']) == 0
                      ? 1
                      : _number(item['quantity']) *
                            _number(item['unitPrice']))),
    );
    final lineTax = _money(taxable * _number(item['taxRate']) / 100);
    final taxType = '${item['taxType'] ?? 'Unclassified'}';
    final lineCgst = taxType == 'Intra-state' ? _money(lineTax / 2) : 0.0;
    final lineSgst = taxType == 'Intra-state'
        ? _money(lineTax - lineCgst)
        : 0.0;
    final lineIgst = taxType == 'Inter-state' ? lineTax : 0.0;
    final lineAmount = _money(taxable + lineTax);
    returnLines.add({
      'productId': id,
      'product': item['product'],
      'unit': product['unit'] ?? '',
      'quantity': quantity,
      'unitPrice': item['unitPrice'],
      'unitCost': unitCost,
      'taxRate': item['taxRate'],
      'gstTreatment': gstTreatment(item),
      'hsn': item['hsn'] ?? '',
      'taxType': taxType,
      'cgst': lineCgst,
      'sgst': lineSgst,
      'igst': lineIgst,
      'taxable': taxable,
      'tax': lineTax,
      'amount': lineAmount,
    });
    amount += lineAmount;
    tax += lineTax;
    cgst += lineCgst;
    sgst += lineSgst;
    igst += lineIgst;
    final before = _number(product['stock']);
    final after = _money(before + (isSale ? quantity : -quantity));
    if (!isSale && after < 0) {
      throw FormatException(
        'Cannot return more ${product['name']} than remain in stock.',
      );
    }
    product['stock'] = after;
    final beforeValue = before * averageCost;
    final adjustedValue = isSale
        ? beforeValue + quantity * unitCost
        : beforeValue - quantity * averageCost;
    if (!adjustedValue.isFinite || adjustedValue < -0.01) {
      throw const FormatException(
        'The return would create an invalid inventory valuation.',
      );
    }
    product['averageCost'] = after > 0
        ? adjustedValue.clamp(0, double.infinity).toDouble() / after
        : 0.0;
    (data['stockMovements'] as List).insert(0, {
      'id': '${createdAt.microsecondsSinceEpoch}-return-$id',
      'productId': id,
      'product': item['product'],
      'type': isSale ? 'Sales return' : 'Purchase return',
      'quantity': quantity,
      'before': before,
      'after': after,
      'reference': original['number'],
      'date': timestamp,
      'user': actor,
    });
  }
  if (returnLines.isEmpty) {
    throw const FormatException('Enter at least one quantity to return.');
  }
  amount = _money(amount);
  final number = _nextNumber(data['returns'] as List, isSale ? 'SRT' : 'PRT');
  final entry = {
    'id': '${createdAt.microsecondsSinceEpoch}-return',
    'number': number,
    'originalId': originalId,
    'originalNumber': original['number'],
    'originalDate': original['date'],
    if (original['businessGstin'] != null)
      'businessGstin': original['businessGstin'],
    if (original['businessGstState'] != null)
      'businessGstState': original['businessGstState'],
    if (original['businessAddress'] != null)
      'businessAddress': original['businessAddress'],
    if (original['businessLocation'] != null)
      'businessLocation': original['businessLocation'],
    if (original['businessPincode'] != null)
      'businessPincode': original['businessPincode'],
    'contactId': contact['id'],
    'contact': contact['name'],
    'kind': kind,
    'items': returnLines,
    'amount': amount,
    'tax': _money(tax),
    'cgst': _money(cgst),
    'sgst': _money(sgst),
    'igst': _money(igst),
    'date': timestamp,
    'createdBy': actor,
  };
  (data['returns'] as List).insert(0, entry);
  final openBalanceBeforeReturn =
      (_number(original['amount']) -
              _number(original['returnedAmount']) -
              _number(original['paid']))
          .clamp(0, double.infinity)
          .toDouble();
  final returnAppliedToOpenBalance = amount < openBalanceBeforeReturn
      ? amount
      : openBalanceBeforeReturn;
  final returnAdvance = _money(amount - returnAppliedToOpenBalance);
  original['returnedAmount'] = _money(
    _number(original['returnedAmount']) + amount,
  );
  final billAfterReturns =
      (_number(original['amount']) - _number(original['returnedAmount']))
          .clamp(0, double.infinity)
          .toDouble();
  original['status'] = billAfterReturns == 0
      ? 'Returned'
      : _number(original['paid']) >= billAfterReturns
      ? 'Paid'
      : _number(original['paid']) > 0
      ? 'Partial'
      : 'Due';
  contact['balance'] = _money(
    _number(contact['balance']) + (isSale ? -amount : amount),
  );
  final journal = <Map<String, dynamic>>[];
  if (isSale) {
    _entry(journal, 'Sales returns', amount - _money(tax), 0);
    _entry(journal, 'GST output CGST', _money(cgst), 0);
    _entry(journal, 'GST output SGST', _money(sgst), 0);
    _entry(journal, 'GST output IGST', _money(igst), 0);
    _entry(
      journal,
      'GST output unclassified',
      _money(tax - cgst - sgst - igst),
      0,
    );
    _entry(journal, 'Accounts receivable', 0, returnAppliedToOpenBalance);
    _entry(journal, 'Customer advances', 0, returnAdvance);
    _entry(journal, 'Inventory', _money(returnedCost), 0);
    _entry(journal, 'Cost of goods sold', 0, _money(returnedCost));
  } else {
    final purchaseReturnNet = _money(amount - tax);
    final priceVariance = _money(
      purchaseReturnNet - returnedPurchaseCarryingCost,
    );
    _entry(journal, 'Accounts payable', returnAppliedToOpenBalance, 0);
    _entry(journal, 'Supplier advances', returnAdvance, 0);
    _entry(journal, 'Inventory', 0, _money(returnedPurchaseCarryingCost));
    _entry(
      journal,
      'Purchase price variance',
      priceVariance < 0 ? -priceVariance : 0,
      priceVariance > 0 ? priceVariance : 0,
    );
    _entry(journal, 'GST input CGST', 0, _money(cgst));
    _entry(journal, 'GST input SGST', 0, _money(sgst));
    _entry(journal, 'GST input IGST', 0, _money(igst));
    _entry(
      journal,
      'GST input unclassified',
      0,
      _money(tax - cgst - sgst - igst),
    );
  }
  (data['journals'] as List).insert(
    0,
    _journal(
      number,
      timestamp,
      actor,
      journal,
      sourceType: isSale ? 'saleReturn' : 'purchaseReturn',
      sourceId: '${entry['id']}',
    ),
  );
  _audit(
    data,
    isSale ? 'Sales return recorded' : 'Purchase return recorded',
    '$number · ${original['number']} · ₹${amount.toStringAsFixed(2)}',
    timestamp,
    actor,
    summarizeAuditChanges(source, data),
  );
  return TransactionResult(data, number, amount, _money(tax));
}

Map<String, dynamic> _copy(Map<String, dynamic> source) =>
    (jsonDecode(jsonEncode(source)) as Map).cast<String, dynamic>();
double _itemsQuantity(List<Map> items, String id) => items
    .where((line) => '${line['productId']}' == id)
    .fold<double>(0, (sum, line) => sum + _number(line['quantity']));
String? _stateCode(dynamic state, dynamic gstin) {
  final explicit = '${state ?? ''}'.trim();
  final code = RegExp(r'^\d{2}$').hasMatch(explicit)
      ? explicit
      : RegExp(r'^(\d{2})').firstMatch('${gstin ?? ''}')?.group(1);
  if (code == null) return null;
  final number = int.tryParse(code) ?? 0;
  return number >= 1 && number <= 38 ? code : null;
}

void _ensureCollections(Map<String, dynamic> data) {
  for (final key in [
    'expenses',
    'stockMovements',
    'journals',
    'returns',
    'payments',
    'audit',
  ]) {
    data.putIfAbsent(key, () => <dynamic>[]);
  }
}

double _number(dynamic value) =>
    value is num ? value.toDouble() : double.tryParse('$value') ?? 0;
double _money(double value) => (value * 100).roundToDouble() / 100;
String _numberText(double value) =>
    value.toStringAsFixed(value == value.roundToDouble() ? 0 : 2);
String _cashAccount(String mode) => switch (mode.toLowerCase()) {
  'bank' => 'Bank',
  'upi' => 'Bank',
  'credit' => 'Accounts receivable',
  _ => 'Cash',
};
void _entry(
  List<Map<String, dynamic>> entries,
  String account,
  double debit,
  double credit,
) {
  if (debit == 0 && credit == 0) return;
  entries.add({
    'account': account,
    'debit': _money(debit),
    'credit': _money(credit),
  });
}

Map<String, dynamic> _journal(
  String reference,
  String date,
  String actor,
  List<Map<String, dynamic>> entries, {
  String? sourceType,
  String? sourceId,
}) => {
  'id': '$reference-$date',
  'reference': reference,
  'date': date,
  'user': actor,
  'sourceType': ?sourceType,
  'sourceId': ?sourceId,
  'entries': entries,
};
void _audit(
  Map<String, dynamic> data,
  String action,
  String detail,
  String timestamp,
  String actor,
  List<String> changes,
) {
  (data['audit'] as List).insert(0, {
    'action': action,
    'detail': detail,
    'changes': changes,
    'at': timestamp,
    'user': actor,
  });
}

String _nextNumber(List records, String prefix) {
  var highest = 0;
  for (final record in records) {
    final number = (record is Map ? record['number'] as String? : null) ?? '';
    final match = RegExp('^${RegExp.escape(prefix)}-(\\d+)\$')
        .firstMatch(number);
    final serial = int.tryParse(match?.group(1) ?? '') ?? 0;
    if (serial > highest) highest = serial;
  }
  return '$prefix-${(highest + 1).toString().padLeft(4, '0')}';
}
