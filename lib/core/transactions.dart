import 'dart:convert';

import 'gst_treatment.dart';
import 'gst_registrations.dart';
import 'audit_changes.dart';
import 'credit_limits.dart';
import 'cost_centres.dart';
import 'foreign_exchange.dart';

class TransactionLineInput {
  const TransactionLineInput({
    required this.productId,
    required this.quantity,
    required this.unitPrice,
    this.discount = 0,
    this.priceSource,
  });

  final String productId;
  final double quantity;
  final double unitPrice;
  final double discount;
  final String? priceSource;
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
    this.enforceCreditLimit = true,
    this.costAllocations = const <Map<String, dynamic>>[],
    this.currencyCode,
    this.exchangeRate = 1,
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
  final bool enforceCreditLimit;
  final List<Map<String, dynamic>> costAllocations;

  /// Amounts entered on the voucher use this currency. Accounting amounts
  /// stored in existing fields remain in the business base currency.
  final String? currencyCode;
  final double exchangeRate;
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
  String? currencyCode,
  double exchangeRate = 1,
}) {
  if (kind != 'sale' && kind != 'purchase') {
    throw const FormatException('Choose a sale or a purchase.');
  }
  if (lines.isEmpty) throw const FormatException('Add at least one product.');
  final isSale = kind == 'sale';
  final baseCode = baseCurrencyCode(data);
  final voucherCode = normalizeCurrencyCode(currencyCode ?? baseCode);
  final voucherRate = voucherCode == baseCode ? 1.0 : exchangeRate;
  if (!voucherRate.isFinite || voucherRate <= 0) {
    throw const FormatException(
      'Enter a positive exchange rate for this voucher.',
    );
  }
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
  for (final enteredLine in lines) {
    if (!enteredLine.unitPrice.isFinite ||
        enteredLine.unitPrice < 0 ||
        !enteredLine.discount.isFinite ||
        enteredLine.discount < 0) {
      throw const FormatException(
        'Price and discount must be valid non-negative amounts.',
      );
    }
    final line = TransactionLineInput(
      productId: enteredLine.productId,
      quantity: enteredLine.quantity,
      unitPrice: convertForeignToBase(
        amount: enteredLine.unitPrice,
        exchangeRate: voucherRate,
        baseCurrency: baseCode,
      ),
      discount: convertForeignToBase(
        amount: enteredLine.discount,
        exchangeRate: voucherRate,
        baseCurrency: baseCode,
      ),
      priceSource: enteredLine.priceSource,
    );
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
    final taxRate = effectiveGstRate(product);
    if (!taxRate.isFinite || taxRate < 0 || taxRate > 100) {
      throw const FormatException('GST rate must be between 0 and 100%.');
    }
    final foreignGross = roundForeignAmount(
      line.quantity * enteredLine.unitPrice,
      voucherCode,
    );
    final foreignDiscount = roundForeignAmount(
      enteredLine.discount,
      voucherCode,
    );
    final gross = convertForeignToBase(
      amount: foreignGross,
      exchangeRate: voucherRate,
      baseCurrency: baseCode,
    );
    if (!gross.isFinite) {
      throw const FormatException('A line value is larger than supported.');
    }
    if (foreignDiscount > foreignGross) {
      throw const FormatException('A line discount cannot exceed its value.');
    }
    final taxableForeign = roundForeignAmount(
      foreignGross - foreignDiscount,
      voucherCode,
    );
    final lineDiscount = convertForeignToBase(
      amount: foreignDiscount,
      exchangeRate: voucherRate,
      baseCurrency: baseCode,
    );
    final taxable = convertForeignToBase(
      amount: taxableForeign,
      exchangeRate: voucherRate,
      baseCurrency: baseCode,
    );
    final taxForeign = roundForeignAmount(
      taxableForeign * taxRate / 100,
      voucherCode,
    );
    final lineTax = convertForeignToBase(
      amount: taxForeign,
      exchangeRate: voucherRate,
      baseCurrency: baseCode,
    );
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
    final foreignCgst = taxType == 'Intra-state'
        ? roundForeignAmount(taxForeign / 2, voucherCode)
        : 0.0;
    final foreignSgst = taxType == 'Intra-state'
        ? roundForeignAmount(taxForeign - foreignCgst, voucherCode)
        : 0.0;
    final foreignIgst = taxType == 'Inter-state' ? taxForeign : 0.0;
    final lineCgst = convertForeignToBase(
      amount: foreignCgst,
      exchangeRate: voucherRate,
      baseCurrency: baseCode,
    );
    final lineSgst = convertForeignToBase(
      amount: foreignSgst,
      exchangeRate: voucherRate,
      baseCurrency: baseCode,
    );
    final lineIgst = convertForeignToBase(
      amount: foreignIgst,
      exchangeRate: voucherRate,
      baseCurrency: baseCode,
    );
    subtotal += taxable;
    discount += lineDiscount;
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
    this.costAllocations = const <Map<String, dynamic>>[],
  });

  final String category;
  final double amount;
  final String paymentMode;
  final DateTime createdAt;
  final String actor;
  final String note;
  final List<Map<String, dynamic>> costAllocations;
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
  final costAllocations = validateCostAllocations(
    data,
    input.costAllocations,
    amount,
  );
  expenses.insert(0, {
    'id': id,
    'category': input.category,
    'amount': amount,
    'paymentMode': input.paymentMode,
    'note': input.note.trim(),
    'date': timestamp,
    'createdBy': input.actor,
    'costAllocations': costAllocations,
  });
  final entries = <Map<String, dynamic>>[];
  _entry(
    entries,
    'Expense · ${input.category}',
    amount,
    0,
    costAllocations: costAllocations,
  );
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
    this.realizedFxGain = 0,
    this.foreignUnallocated = 0,
    this.settledBase = 0,
  });

  final List<Map<String, dynamic>> allocations;

  /// Unallocated payment value in base currency.
  final double unallocated;

  /// Positive is a gain; negative is a loss.
  final double realizedFxGain;
  final double foreignUnallocated;

  /// Base-currency cash value of foreign units applied to documents.
  final double settledBase;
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
  final contactType = direction == 'Received' ? 'Customer' : 'Supplier';
  final invoices = [
    ...(data[invoiceKey] as List? ?? const []).cast<Map>(),
    ...(data['interestCharges'] as List? ?? const []).whereType<Map>().where(
      (charge) => charge['contactType'] == contactType,
    ),
  ];
  final base = baseCurrencyCode(data);
  final currency = normalizeCurrencyCode('${payment['currency'] ?? base}');
  late final PaymentAllocationResult allocation;
  late final double advanceValueApplied;
  final paymentRate = currency == base ? 1.0 : _number(payment['exchangeRate']);
  final nativeAdvance = currency == base
      ? unallocated
      : _number(payment['foreignUnallocated']);
  allocation = allocateForeignPaymentToInvoices(
    invoices: invoices,
    contactId: contactId,
    direction: direction,
    amount: nativeAdvance,
    exchangeRate: paymentRate,
    currency: currency,
    baseCurrency: base,
    data: data,
    asOf: createdAt,
    selectedInvoiceIds: selectedInvoiceIds,
    restrictToSelection: true,
  );
  advanceValueApplied = allocation.settledBase;
  final applied = advanceValueApplied;
  if (applied <= 0) {
    throw const FormatException(
      'No amount could be applied to those invoices.',
    );
  }

  final previousAllocations = (payment['allocations'] as List? ?? const [])
      .whereType<Map>()
      .map((item) => Map<String, dynamic>.from(item))
      .toList();
  for (final item in allocation.allocations) {
    item['allocationBatchId'] = journalId;
  }
  payment['allocations'] = [...previousAllocations, ...allocation.allocations];
  payment['unallocated'] = _money(
    (unallocated - advanceValueApplied).clamp(0, double.infinity).toDouble(),
  );
  if (currency != base) {
    payment['foreignUnallocated'] = allocation.foreignUnallocated;
  }
  if (allocation.realizedFxGain != 0) {
    final contact = (data['contacts'] as List? ?? const [])
        .whereType<Map>()
        .where((row) => '${row['id']}' == contactId)
        .firstOrNull;
    if (contact != null) {
      contact['balance'] = _money(
        _number(contact['balance']) + allocation.realizedFxGain,
      );
    }
  }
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
  final carryingApplied = allocation.allocations.fold<double>(
    0,
    (sum, row) => sum + _number(row['amount']),
  );
  final entries = _foreignAdvanceAllocationEntries(
    direction: direction,
    advanceValue: applied,
    carryingValue: carryingApplied,
    realizedFxGain: allocation.realizedFxGain,
  );
  final timestamp = createdAt.toIso8601String();
  final allocationJournal = _journal(
    'ADV-$journalId',
    timestamp,
    actor,
    entries,
    sourceType: 'paymentAllocation',
    sourceId: paymentId,
  );
  allocationJournal['allocationBatchId'] = journalId;
  (data['journals'] as List).insert(0, allocationJournal);
  return AdvanceAllocationResult(
    data: data,
    applied: applied,
    remaining: _number(payment['unallocated']),
  );
}

List<Map<String, dynamic>> _foreignAdvanceAllocationEntries({
  required String direction,
  required double advanceValue,
  required double carryingValue,
  required double realizedFxGain,
}) {
  final entries = <Map<String, dynamic>>[];
  if (direction == 'Received') {
    _entry(entries, 'Customer advances', advanceValue, 0);
    _entry(entries, 'Accounts receivable', 0, carryingValue);
  } else {
    _entry(entries, 'Accounts payable', carryingValue, 0);
    _entry(entries, 'Supplier advances', 0, advanceValue);
  }
  if (realizedFxGain > 0) {
    _entry(entries, 'Foreign exchange gain', 0, realizedFxGain);
  } else if (realizedFxGain < 0) {
    _entry(entries, 'Foreign exchange loss', -realizedFxGain, 0);
  }
  final debit = entries.fold<double>(
    0,
    (sum, row) => sum + _number(row['debit']),
  );
  final credit = entries.fold<double>(
    0,
    (sum, row) => sum + _number(row['credit']),
  );
  if ((_money(debit - credit)).abs() > 0.01) {
    throw const FormatException('Foreign advance allocation did not balance.');
  }
  return entries;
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
  if (!{'Cash', 'Bank', 'UPI', 'Cheque'}.contains(paymentMode)) {
    throw const FormatException(
      'Choose Cash, Bank, UPI, or Cheque as the payment mode.',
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

/// Builds a balanced settlement journal using the invoice's carrying value
/// and recognizes realized foreign-exchange gain or loss separately.
List<Map<String, dynamic>> foreignPaymentJournalEntries({
  required String direction,
  required double amount,
  required double allocated,
  required double unallocated,
  required double realizedFxGain,
  required String paymentMode,
}) {
  if (direction != 'Received' && direction != 'Paid') {
    throw const FormatException('Choose whether money was received or paid.');
  }
  if (!{'Cash', 'Bank', 'UPI', 'Cheque'}.contains(paymentMode)) {
    throw const FormatException(
      'Choose Cash, Bank, UPI, or Cheque as the payment mode.',
    );
  }
  if ([
        amount,
        allocated,
        unallocated,
        realizedFxGain,
      ].any((value) => !value.isFinite) ||
      amount <= 0 ||
      allocated < 0 ||
      unallocated < 0) {
    throw const FormatException('Foreign payment amounts must be valid.');
  }
  final total = _money(amount);
  final applied = _money(allocated);
  final advance = _money(unallocated);
  final gain = _money(realizedFxGain);
  final entries = <Map<String, dynamic>>[];
  final cashAccount = _cashAccount(paymentMode);
  if (direction == 'Received') {
    _entry(entries, cashAccount, total, 0);
    _entry(entries, 'Accounts receivable', 0, applied);
    _entry(entries, 'Customer advances', 0, advance);
    if (gain > 0) _entry(entries, 'Foreign exchange gain', 0, gain);
    if (gain < 0) _entry(entries, 'Foreign exchange loss', -gain, 0);
  } else {
    _entry(entries, 'Accounts payable', applied, 0);
    _entry(entries, 'Supplier advances', advance, 0);
    if (gain > 0) _entry(entries, 'Foreign exchange gain', 0, gain);
    if (gain < 0) _entry(entries, 'Foreign exchange loss', -gain, 0);
    _entry(entries, cashAccount, 0, total);
  }
  final debit = entries.fold<double>(
    0,
    (sum, row) => sum + _number(row['debit']),
  );
  final credit = entries.fold<double>(
    0,
    (sum, row) => sum + _number(row['credit']),
  );
  if ((_money(debit - credit)).abs() > 0.01) {
    throw const FormatException('Foreign-exchange settlement did not balance.');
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
    final remaining = _openBaseAmount(invoice);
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
    final remaining = _openBaseAmount(invoice);
    final applied = _money(remaining < unallocated ? remaining : unallocated);
    invoice['paid'] = _money(_number(invoice['paid']) + applied);
    final netAmount = _money(
      _number(invoice['amount']) -
          _number(invoice['returnedAmount']) +
          _number(invoice['fxUnrealizedAdjustment']),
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

/// Applies a payment in any configured currency to base- or foreign-currency
/// invoices. Both payment proceeds and invoice carrying value are converted to
/// base currency; their difference is the realized gain or loss.
PaymentAllocationResult allocateForeignPaymentToInvoices({
  required List<Map> invoices,
  required String contactId,
  required String direction,
  required double amount,
  required double exchangeRate,
  required String currency,
  required String baseCurrency,
  Map<String, dynamic>? data,
  DateTime? asOf,
  Set<String> selectedInvoiceIds = const {},
  bool restrictToSelection = false,
}) {
  if (direction != 'Received' && direction != 'Paid') {
    throw const FormatException('Choose whether money was received or paid.');
  }
  final code = normalizeCurrencyCode(currency);
  final base = normalizeCurrencyCode(baseCurrency);
  if (!amount.isFinite ||
      amount <= 0 ||
      !exchangeRate.isFinite ||
      exchangeRate <= 0) {
    throw const FormatException('Enter a positive amount and exchange rate.');
  }
  final totalForeign = roundForeignAmount(amount, code);
  final totalBase = convertForeignToBase(
    amount: totalForeign,
    exchangeRate: exchangeRate,
    baseCurrency: base,
  );
  if (totalForeign <= 0 || totalBase <= 0) {
    throw const FormatException(
      'Payment must be at least one minor currency unit.',
    );
  }
  final candidates = invoices.where((invoice) {
    if (invoice['contactId'] != contactId ||
        invoice['legacyImported'] == true) {
      return false;
    }
    final invoiceCurrency = normalizeCurrencyCode(
      '${invoice['currency'] ?? base}',
    );
    if (invoiceCurrency != base && invoice['foreignAmount'] == null) {
      return false;
    }
    final open = invoiceCurrency == base
        ? _openBaseAmount(invoice)
        : roundForeignAmount(
            _number(invoice['foreignAmount']) -
                _number(invoice['foreignReturnedAmount']) -
                _number(invoice['foreignPaid']),
            invoiceCurrency,
          );
    return open > 0 &&
        (!restrictToSelection ||
            selectedInvoiceIds.contains('${invoice['id']}'));
  }).toList()..sort((a, b) => '${a['date']}'.compareTo('${b['date']}'));
  if (restrictToSelection && selectedInvoiceIds.isNotEmpty) {
    final candidateIds = candidates.map((row) => '${row['id']}').toSet();
    if (!candidateIds.containsAll(selectedInvoiceIds)) {
      throw const FormatException('Select only open invoices for this person.');
    }
  }
  final allocations = <Map<String, dynamic>>[];
  var paymentRemaining = totalForeign;
  var settledBase = 0.0;
  var fxGain = 0.0;
  for (final invoice in candidates) {
    if (paymentRemaining <= 0) break;
    final invoiceCode = normalizeCurrencyCode('${invoice['currency'] ?? base}');
    final invoiceRemaining = invoiceCode == base
        ? _openBaseAmount(invoice)
        : roundForeignAmount(
            _number(invoice['foreignAmount']) -
                _number(invoice['foreignReturnedAmount']) -
                _number(invoice['foreignPaid']),
            invoiceCode,
          );
    final invoiceBaseRemaining = _openBaseAmount(invoice);
    if (invoiceRemaining <= 0 || invoiceBaseRemaining <= 0) continue;
    final invoiceRate = invoiceCode == base
        ? 1.0
        : invoiceCode == code
        ? exchangeRate
        : data == null
        ? throw FormatException(
            'Save a $invoiceCode rate effective on the payment date before settling this invoice.',
          )
        : exchangeRateForDate(
            data: data,
            currency: invoiceCode,
            date: asOf ?? DateTime.now(),
          );
    final invoiceBaseValue = invoiceCode == base
        ? invoiceRemaining
        : convertForeignToBase(
            amount: invoiceRemaining,
            exchangeRate: invoiceRate,
            baseCurrency: base,
          );
    final neededPayment = invoiceCode == code
        ? invoiceRemaining
        : convertBaseToForeign(
            amount: invoiceBaseValue,
            exchangeRate: exchangeRate,
            currency: code,
          );
    if (neededPayment <= 0) continue;
    final appliedPayment = roundForeignAmount(
      paymentRemaining < neededPayment ? paymentRemaining : neededPayment,
      code,
    );
    if (appliedPayment <= 0) continue;
    final closesInvoice = appliedPayment >= neededPayment;
    final settlement = convertForeignToBase(
      amount: appliedPayment,
      exchangeRate: exchangeRate,
      baseCurrency: base,
    );
    final appliedInvoice = closesInvoice
        ? invoiceRemaining
        : invoiceCode == code
        ? appliedPayment
        : invoiceCode == base
        ? settlement.clamp(0, invoiceRemaining).toDouble()
        : convertBaseToForeign(
            amount: settlement,
            exchangeRate: invoiceRate,
            currency: invoiceCode,
          ).clamp(0, invoiceRemaining).toDouble();
    if (appliedInvoice <= 0) continue;
    var carrying = invoiceCode == base
        ? appliedInvoice
        : closesInvoice
        ? invoiceBaseRemaining
        : _money(invoiceBaseRemaining * appliedInvoice / invoiceRemaining);
    carrying = carrying.clamp(0, invoiceBaseRemaining).toDouble();
    final realized = direction == 'Received'
        ? _money(settlement - carrying)
        : _money(carrying - settlement);
    if (invoiceCode != base) {
      invoice['foreignPaid'] = roundForeignAmount(
        _number(invoice['foreignPaid']) + appliedInvoice,
        invoiceCode,
      );
    }
    invoice['paid'] = _money(_number(invoice['paid']) + carrying);
    final netBase = _money(
      _number(invoice['amount']) -
          _number(invoice['returnedAmount']) +
          _number(invoice['fxUnrealizedAdjustment']),
    ).clamp(0, double.infinity).toDouble();
    invoice['status'] = netBase == 0
        ? 'Returned'
        : _number(invoice['paid']) >= netBase
        ? 'Paid'
        : 'Partial';
    allocations.add({
      'documentId': invoice['id'],
      'number': invoice['number'],
      'amount': carrying,
      if (invoiceCode != base) 'foreignAmount': appliedInvoice,
      'currency': invoiceCode,
      'paymentAmount': appliedPayment,
      'paymentCurrency': code,
      'invoiceRate': invoiceRate,
      'settlementRate': exchangeRate,
      'settlementBase': settlement,
      'fxDifference': realized,
      'allocatedAt': (asOf ?? DateTime.now()).toIso8601String(),
    });
    settledBase = _money(settledBase + settlement);
    fxGain = _money(fxGain + realized);
    paymentRemaining = roundForeignAmount(
      (paymentRemaining - appliedPayment).clamp(0, double.infinity).toDouble(),
      code,
    );
  }
  return PaymentAllocationResult(
    allocations: allocations,
    unallocated: _money(
      (totalBase - settledBase).clamp(0, double.infinity).toDouble(),
    ),
    realizedFxGain: fxGain,
    foreignUnallocated: paymentRemaining,
    settledBase: settledBase,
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
  final baseCode = baseCurrencyCode(source);
  final voucherCode = normalizeCurrencyCode(input.currencyCode ?? baseCode);
  final voucherRate = voucherCode == baseCode ? 1.0 : input.exchangeRate;
  if (!voucherRate.isFinite || voucherRate <= 0) {
    throw const FormatException(
      'Enter a positive exchange rate for this voucher.',
    );
  }
  final foreignPaid = roundForeignAmount(input.paid, voucherCode);
  var paid = convertForeignToBase(
    amount: foreignPaid,
    exchangeRate: voucherRate,
    baseCurrency: baseCode,
  );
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

  final foreignLines =
      input.lines ??
      [
        TransactionLineInput(
          productId: input.productId,
          quantity: input.quantity,
          unitPrice: input.unitPrice,
        ),
      ];
  if (foreignLines.isEmpty) {
    throw const FormatException('Add at least one product.');
  }
  final lines = foreignLines
      .map(
        (line) => TransactionLineInput(
          productId: line.productId,
          quantity: line.quantity,
          unitPrice: convertForeignToBase(
            amount: line.unitPrice,
            exchangeRate: voucherRate,
            baseCurrency: baseCode,
          ),
          discount: convertForeignToBase(
            amount: line.discount,
            exchangeRate: voucherRate,
            baseCurrency: baseCode,
          ),
          priceSource: line.priceSource,
        ),
      )
      .toList(growable: false);
  final products = (data['products'] as List).cast<Map>();
  final outputLines = <Map<String, dynamic>>[];
  var subtotal = 0.0;
  var discount = 0.0;
  var tax = 0.0;
  var inventoryCost = 0.0;
  var cgst = 0.0;
  var sgst = 0.0;
  var igst = 0.0;
  var foreignSubtotal = 0.0;
  var foreignDiscount = 0.0;
  var foreignTax = 0.0;
  var foreignCgst = 0.0;
  var foreignSgst = 0.0;
  var foreignIgst = 0.0;
  String? documentTaxType;
  final changes = <String, double>{};
  final purchaseInventoryValues = <String, double>{};
  for (var lineIndex = 0; lineIndex < lines.length; lineIndex++) {
    final line = lines[lineIndex];
    final foreignLine = foreignLines[lineIndex];
    if (!line.quantity.isFinite || line.quantity <= 0) {
      throw const FormatException('Every quantity must be greater than zero.');
    }
    if (!foreignLine.unitPrice.isFinite ||
        foreignLine.unitPrice < 0 ||
        !foreignLine.discount.isFinite ||
        foreignLine.discount < 0) {
      throw const FormatException(
        'Price and discount must be valid non-negative amounts.',
      );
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
    final foreignGross = roundForeignAmount(
      foreignLine.quantity * foreignLine.unitPrice,
      voucherCode,
    );
    final foreignLineDiscount = roundForeignAmount(
      foreignLine.discount,
      voucherCode,
    );
    final gross = convertForeignToBase(
      amount: foreignGross,
      exchangeRate: voucherRate,
      baseCurrency: baseCode,
    );
    if (!gross.isFinite) {
      throw const FormatException('A line value is larger than supported.');
    }
    if (foreignLineDiscount > foreignGross) {
      throw const FormatException('A line discount cannot exceed its value.');
    }
    final foreignTaxable = roundForeignAmount(
      foreignGross - foreignLineDiscount,
      voucherCode,
    );
    final foreignLineTax = roundForeignAmount(
      foreignTaxable * rate / 100,
      voucherCode,
    );
    final lineDiscount = convertForeignToBase(
      amount: foreignLineDiscount,
      exchangeRate: voucherRate,
      baseCurrency: baseCode,
    );
    final taxable = convertForeignToBase(
      amount: foreignTaxable,
      exchangeRate: voucherRate,
      baseCurrency: baseCode,
    );
    final lineTax = convertForeignToBase(
      amount: foreignLineTax,
      exchangeRate: voucherRate,
      baseCurrency: baseCode,
    );
    final lineAmount = _money(taxable + lineTax);
    final foreignLineAmount = roundForeignAmount(
      foreignTaxable + foreignLineTax,
      voucherCode,
    );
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
    final foreignLineCgst = taxType == 'Intra-state'
        ? roundForeignAmount(foreignLineTax / 2, voucherCode)
        : 0.0;
    final foreignLineSgst = taxType == 'Intra-state'
        ? roundForeignAmount(foreignLineTax - foreignLineCgst, voucherCode)
        : 0.0;
    final foreignLineIgst = taxType == 'Inter-state' ? foreignLineTax : 0.0;
    final lineCgst = convertForeignToBase(
      amount: foreignLineCgst,
      exchangeRate: voucherRate,
      baseCurrency: baseCode,
    );
    final lineSgst = convertForeignToBase(
      amount: foreignLineSgst,
      exchangeRate: voucherRate,
      baseCurrency: baseCode,
    );
    final lineIgst = convertForeignToBase(
      amount: foreignLineIgst,
      exchangeRate: voucherRate,
      baseCurrency: baseCode,
    );
    outputLines.add({
      'productId': product['id'],
      'product': product['name'],
      'sku': product['sku'] ?? '',
      'quantity': line.quantity,
      'unit': product['unit'] ?? 'pcs',
      'unitPrice': line.unitPrice,
      if (line.priceSource != null) 'priceSource': line.priceSource,
      if (voucherCode != baseCode) ...{
        'currency': voucherCode,
        'exchangeRate': voucherRate,
        'foreignUnitPrice': foreignLine.unitPrice,
        'foreignDiscount': foreignLine.discount,
        'foreignTaxable': foreignTaxable,
        'foreignTax': foreignLineTax,
        'foreignAmount': foreignLineAmount,
        'foreignCgst': foreignLineCgst,
        'foreignSgst': foreignLineSgst,
        'foreignIgst': foreignLineIgst,
      },
      'unitCost': isSale ? unitCost : line.unitPrice,
      'discount': lineDiscount,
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
    discount += lineDiscount;
    foreignSubtotal += foreignTaxable;
    foreignDiscount += foreignLineDiscount;
    foreignTax += foreignLineTax;
    foreignCgst += foreignLineCgst;
    foreignSgst += foreignLineSgst;
    foreignIgst += foreignLineIgst;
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
  final foreignTotal = roundForeignAmount(
    foreignSubtotal + foreignTax,
    voucherCode,
  );
  if (foreignPaid > foreignTotal + 0.01) {
    throw const FormatException(
      'Payment cannot be greater than the voucher total.',
    );
  }
  if (paid > total && paid - total <= 0.02) paid = total;
  if (paid > total) {
    throw const FormatException('Payment cannot be greater than the total.');
  }
  final outstanding = _money(total - paid);
  if (input.enforceCreditLimit && outstanding > 0) {
    final assessment = assessPartyCreditLimit(
      contact,
      additionalOutstanding: outstanding,
    );
    if (assessment.exceedsLimit) {
      final name = '${contact['name'] ?? 'This party'}';
      final side = isSale ? 'receivable' : 'payable';
      throw FormatException(
        '$name would exceed the credit limit. Current $side: '
        '${assessment.currentExposure.toStringAsFixed(2)}; '
        'new outstanding: ${outstanding.toStringAsFixed(2)}; '
        'projected $side: ${assessment.projectedExposure.toStringAsFixed(2)}; '
        'limit: ${assessment.limit!.toStringAsFixed(2)}.',
      );
    }
  }
  final costAllocations = isSale
      ? validateCostAllocations(data, input.costAllocations, subtotal)
      : validateCostAllocations(data, const [], 0);
  final costOfGoodsSoldAllocations = scaleCostAllocations(
    costAllocations,
    targetAmount: inventoryCost,
  );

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
    if (voucherCode != baseCode) ...{
      'currency': voucherCode,
      'exchangeRate': voucherRate,
      'foreignSubtotal': roundForeignAmount(foreignSubtotal, voucherCode),
      'foreignDiscount': roundForeignAmount(foreignDiscount, voucherCode),
      'foreignTax': roundForeignAmount(foreignTax, voucherCode),
      'foreignCgst': roundForeignAmount(foreignCgst, voucherCode),
      'foreignSgst': roundForeignAmount(foreignSgst, voucherCode),
      'foreignIgst': roundForeignAmount(foreignIgst, voucherCode),
      'foreignAmount': foreignTotal,
      'foreignPaid': foreignPaid,
      'foreignReturnedAmount': 0.0,
    },
    'paymentMode': paymentMode,
    'dueDate': dueDate.toIso8601String(),
    'date': timestamp,
    'status': paid == total
        ? 'Paid'
        : paid > 0
        ? 'Partial'
        : 'Due',
    'createdBy': input.actor,
    if (costAllocations.isNotEmpty) 'costAllocations': costAllocations,
    if (costOfGoodsSoldAllocations.isNotEmpty)
      'costOfGoodsSoldCostAllocations': costOfGoodsSoldAllocations,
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
  contact['balance'] = _money(
    _number(contact['balance']) + (isSale ? outstanding : -outstanding),
  );
  final cashAccount = _cashAccount(paymentMode);
  final journal = <Map<String, dynamic>>[];
  if (isSale) {
    _entry(journal, 'Accounts receivable', outstanding, 0);
    _entry(journal, cashAccount, paid, 0);
    _entry(journal, 'Sales', 0, subtotal, costAllocations: costAllocations);
    _entry(journal, 'GST output CGST', 0, cgst);
    _entry(journal, 'GST output SGST', 0, sgst);
    _entry(journal, 'GST output IGST', 0, igst);
    _entry(
      journal,
      'GST output unclassified',
      0,
      _money(tax - cgst - sgst - igst),
    );
    _entry(
      journal,
      'Cost of goods sold',
      _money(inventoryCost),
      0,
      costAllocations: costOfGoodsSoldAllocations,
    );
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
      if (voucherCode != baseCode) ...{
        'currency': voucherCode,
        'exchangeRate': voucherRate,
        'foreignAmount': foreignPaid,
      },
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
  final returnCurrency = '${original['currency'] ?? ''}'.toUpperCase();
  final isForeignReturn =
      returnCurrency.isNotEmpty && returnCurrency != baseCurrencyCode(data);
  final returnRate = _number(original['exchangeRate']);
  var foreignReturnSubtotal = 0.0;
  var foreignReturnTax = 0.0;
  var foreignReturnCgst = 0.0;
  var foreignReturnSgst = 0.0;
  var foreignReturnIgst = 0.0;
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
    final foreignUnitPrice = _number(item['foreignUnitPrice']);
    final originalForeignGross = _number(item['quantity']) * foreignUnitPrice;
    final foreignDiscount = originalForeignGross <= 0
        ? 0.0
        : roundForeignAmount(
            _number(item['foreignDiscount']) *
                quantity /
                _number(item['quantity']),
            returnCurrency,
          );
    final foreignTaxable = isForeignReturn
        ? roundForeignAmount(
            quantity * foreignUnitPrice - foreignDiscount,
            returnCurrency,
          )
        : 0.0;
    final foreignLineTax = isForeignReturn
        ? roundForeignAmount(
            foreignTaxable * _number(item['taxRate']) / 100,
            returnCurrency,
          )
        : 0.0;
    final foreignLineCgst = isForeignReturn && taxType == 'Intra-state'
        ? roundForeignAmount(foreignLineTax / 2, returnCurrency)
        : 0.0;
    final foreignLineSgst = isForeignReturn && taxType == 'Intra-state'
        ? roundForeignAmount(foreignLineTax - foreignLineCgst, returnCurrency)
        : 0.0;
    final foreignLineIgst = isForeignReturn && taxType == 'Inter-state'
        ? foreignLineTax
        : 0.0;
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
      if (isForeignReturn) ...{
        'currency': returnCurrency,
        'exchangeRate': returnRate,
        'foreignUnitPrice': foreignUnitPrice,
        'foreignDiscount': foreignDiscount,
        'foreignTaxable': foreignTaxable,
        'foreignTax': foreignLineTax,
        'foreignAmount': roundForeignAmount(
          foreignTaxable + foreignLineTax,
          returnCurrency,
        ),
        'foreignCgst': foreignLineCgst,
        'foreignSgst': foreignLineSgst,
        'foreignIgst': foreignLineIgst,
      },
    });
    amount += lineAmount;
    tax += lineTax;
    cgst += lineCgst;
    sgst += lineSgst;
    igst += lineIgst;
    foreignReturnSubtotal += foreignTaxable;
    foreignReturnTax += foreignLineTax;
    foreignReturnCgst += foreignLineCgst;
    foreignReturnSgst += foreignLineSgst;
    foreignReturnIgst += foreignLineIgst;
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
    if (isForeignReturn) ...{
      'currency': returnCurrency,
      'exchangeRate': returnRate,
      'foreignSubtotal': roundForeignAmount(
        foreignReturnSubtotal,
        returnCurrency,
      ),
      'foreignTax': roundForeignAmount(foreignReturnTax, returnCurrency),
      'foreignCgst': roundForeignAmount(foreignReturnCgst, returnCurrency),
      'foreignSgst': roundForeignAmount(foreignReturnSgst, returnCurrency),
      'foreignIgst': roundForeignAmount(foreignReturnIgst, returnCurrency),
      'foreignAmount': roundForeignAmount(
        foreignReturnSubtotal + foreignReturnTax,
        returnCurrency,
      ),
    },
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
              _number(original['paid']) +
              _number(original['fxUnrealizedAdjustment']))
          .clamp(0, double.infinity)
          .toDouble();
  final returnAppliedToOpenBalance = amount < openBalanceBeforeReturn
      ? amount
      : openBalanceBeforeReturn;
  final returnAdvance = _money(amount - returnAppliedToOpenBalance);
  var fxUnwind = 0.0;
  original['returnedAmount'] = _money(
    _number(original['returnedAmount']) + amount,
  );
  if (isForeignReturn) {
    final returnedForeign = roundForeignAmount(
      foreignReturnSubtotal + foreignReturnTax,
      returnCurrency,
    );
    final foreignOutstandingBeforeReturn = roundForeignAmount(
      _number(original['foreignAmount']) -
          _number(original['foreignReturnedAmount']) -
          _number(original['foreignPaid']),
      returnCurrency,
    ).clamp(0, double.infinity).toDouble();
    if (foreignOutstandingBeforeReturn > 0) {
      final returnedAgainstOpen =
          returnedForeign < foreignOutstandingBeforeReturn
          ? returnedForeign
          : foreignOutstandingBeforeReturn;
      fxUnwind = _money(
        _number(original['fxUnrealizedAdjustment']) *
            returnedAgainstOpen /
            foreignOutstandingBeforeReturn,
      );
      original['fxUnrealizedAdjustment'] = _money(
        _number(original['fxUnrealizedAdjustment']) - fxUnwind,
      );
      if (fxUnwind != 0) {
        final history = (original['fxAdjustmentHistory'] as List? ?? const [])
            .whereType<Map>()
            .map((row) => Map<String, dynamic>.from(row))
            .toList();
        history.add({
          'date': timestamp,
          'adjustment': -fxUnwind,
          'type': 'returnUnwind',
          'reference': number,
        });
        original['fxAdjustmentHistory'] = history;
      }
    }
    entry['foreignAmount'] = returnedForeign;
    original['foreignReturnedAmount'] = roundForeignAmount(
      _number(original['foreignReturnedAmount']) + returnedForeign,
      returnCurrency,
    );
  }
  final billAfterReturns =
      (_number(original['amount']) -
              _number(original['returnedAmount']) +
              _number(original['fxUnrealizedAdjustment']))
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
    _number(contact['balance']) +
        (isSale ? -amount - fxUnwind : amount + fxUnwind),
  );
  final journal = <Map<String, dynamic>>[];
  if (isSale) {
    final returnSalesAllocations = scaleCostAllocations(
      (original['costAllocations'] as List? ?? const []),
      targetAmount: amount - _money(tax),
    );
    final returnCogsAllocations = scaleCostAllocations(
      (original['costOfGoodsSoldCostAllocations'] as List? ?? const []),
      targetAmount: returnedCost,
    );
    entry['costAllocations'] = returnSalesAllocations;
    entry['costOfGoodsSoldCostAllocations'] = returnCogsAllocations;
    _entry(
      journal,
      'Sales returns',
      amount - _money(tax),
      0,
      costAllocations: returnSalesAllocations,
    );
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
    _entry(
      journal,
      'Cost of goods sold',
      0,
      _money(returnedCost),
      costAllocations: returnCogsAllocations,
    );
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
  if (fxUnwind > 0) {
    if (isSale) {
      _entry(journal, 'Foreign exchange gain', fxUnwind, 0);
      _entry(journal, 'Accounts receivable', 0, fxUnwind);
    } else {
      _entry(journal, 'Accounts payable', fxUnwind, 0);
      _entry(journal, 'Foreign exchange loss', 0, fxUnwind);
    }
  } else if (fxUnwind < 0) {
    if (isSale) {
      _entry(journal, 'Accounts receivable', -fxUnwind, 0);
      _entry(journal, 'Foreign exchange loss', 0, -fxUnwind);
    } else {
      _entry(journal, 'Foreign exchange gain', -fxUnwind, 0);
      _entry(journal, 'Accounts payable', 0, -fxUnwind);
    }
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
    'interestCharges',
    'interestLedgerCharges',
    'audit',
  ]) {
    data.putIfAbsent(key, () => <dynamic>[]);
  }
}

double _number(dynamic value) =>
    value is num ? value.toDouble() : double.tryParse('$value') ?? 0;

double _openBaseAmount(Map invoice) => _money(
  _number(invoice['amount']) -
      _number(invoice['returnedAmount']) -
      _number(invoice['paid']) +
      _number(invoice['fxUnrealizedAdjustment']),
).clamp(0, double.infinity).toDouble();
double _money(double value) => (value * 100).roundToDouble() / 100;
String _numberText(double value) =>
    value.toStringAsFixed(value == value.roundToDouble() ? 0 : 2);
String _cashAccount(String mode) => switch (mode.toLowerCase()) {
  'bank' => 'Bank',
  'upi' => 'Bank',
  'cheque' => 'Bank',
  'credit' => 'Accounts receivable',
  _ => 'Cash',
};
void _entry(
  List<Map<String, dynamic>> entries,
  String account,
  double debit,
  double credit, {
  List<Map<String, dynamic>> costAllocations = const [],
}) {
  if (debit == 0 && credit == 0) return;
  entries.add({
    'account': account,
    'debit': _money(debit),
    'credit': _money(credit),
    if (costAllocations.isNotEmpty) 'costAllocations': costAllocations,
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

/// Unconsumed base-currency credit created by a posted return.
double availableReturnCredit(Map data, String returnId) {
  final returns = (data['returns'] as List? ?? const [])
      .whereType<Map>()
      .where((row) => row['id'] == returnId)
      .toList();
  if (returns.length != 1) throw const FormatException('Return not found.');
  final returned = returns.single;
  final account = returned['kind'] == 'sale'
      ? 'Customer advances'
      : 'Supplier advances';
  var available = 0.0;
  for (final journal
      in (data['journals'] as List? ?? const []).whereType<Map>()) {
    final original =
        journal['sourceId'] == returnId &&
        journal['sourceType'] ==
            (returned['kind'] == 'sale' ? 'saleReturn' : 'purchaseReturn');
    final consumption =
        journal['sourceId'] == returnId &&
        {
          'returnCreditApplication',
          'returnCreditRefund',
        }.contains(journal['sourceType']);
    if (!original && !consumption) continue;
    for (final entry
        in (journal['entries'] as List? ?? const []).whereType<Map>()) {
      if (entry['account'] != account) continue;
      final debit = _number(entry['debit']);
      final credit = _number(entry['credit']);
      if (!debit.isFinite || !credit.isFinite || debit < 0 || credit < 0) {
        throw const FormatException(
          'The return credit ledger requires review.',
        );
      }
      available += returned['kind'] == 'sale' ? credit - debit : debit - credit;
    }
  }
  if (!available.isFinite || available < -0.009) {
    throw const FormatException(
      'This return credit has conflicting consumption records.',
    );
  }
  return _money(available);
}

/// Applies base-currency credit to one same-party invoice or records an actual
/// refund. The caller persists the returned draft atomically.
Map<String, dynamic> consumeReturnCredit(
  Map<String, dynamic> source, {
  required String returnId,
  required String operationId,
  required double amount,
  required DateTime createdAt,
  required String actor,
  String? invoiceId,
  String paymentMode = 'Bank',
}) {
  if (operationId.trim().isEmpty ||
      (source['journals'] as List? ?? const []).whereType<Map>().any(
        (journal) => journal['id'] == 'RC-$operationId',
      )) {
    throw const FormatException('This credit operation was already recorded.');
  }
  if (!amount.isFinite ||
      amount <= 0 ||
      _money(amount) != amount ||
      amount > availableReturnCredit(source, returnId)) {
    throw const FormatException(
      'Enter an amount within the available return credit.',
    );
  }
  final data = _copy(source);
  final returned = (data['returns'] as List).cast<Map>().singleWhere(
    (row) => row['id'] == returnId,
  );
  final sale = returned['kind'] == 'sale';
  final returnDate = DateTime.tryParse('${returned['date']}');
  if (returnDate == null || createdAt.isBefore(returnDate)) {
    throw const FormatException('The credit operation must follow the return.');
  }
  List<Map<String, dynamic>>? creditAllocations;
  final entries = <Map<String, dynamic>>[];
  final advance = sale ? 'Customer advances' : 'Supplier advances';
  if (invoiceId != null) {
    final invoices = (data[sale ? 'sales' : 'purchases'] as List).cast<Map>();
    final invoice = invoices.where((row) => row['id'] == invoiceId).firstOrNull;
    if (invoice == null ||
        invoice['contactId'] != returned['contactId'] ||
        invoice['legacyImported'] == true) {
      throw const FormatException('Choose an open invoice for this party.');
    }
    final date = DateTime.tryParse('${invoice['date']}');
    if (date == null || date.isAfter(createdAt)) {
      throw const FormatException(
        'The invoice must exist before the credit is applied.',
      );
    }
    final base = baseCurrencyCode(data);
    final allocation = allocateForeignPaymentToInvoices(
      invoices: [invoice],
      contactId: '${returned['contactId']}',
      direction: sale ? 'Received' : 'Paid',
      amount: amount,
      exchangeRate: 1,
      currency: base,
      baseCurrency: base,
      data: data,
      asOf: createdAt,
      selectedInvoiceIds: {invoiceId},
      restrictToSelection: true,
    );
    if (allocation.unallocated != 0 || allocation.settledBase != amount) {
      throw const FormatException(
        'Credit cannot exceed the invoice settlement value.',
      );
    }
    creditAllocations = allocation.allocations;
    final carrying = allocation.allocations.fold<double>(
      0,
      (total, row) => total + _number(row['amount']),
    );
    entries.addAll(
      _foreignAdvanceAllocationEntries(
        direction: sale ? 'Received' : 'Paid',
        advanceValue: amount,
        carryingValue: carrying,
        realizedFxGain: allocation.realizedFxGain,
      ),
    );
    final contact = (data['contacts'] as List).cast<Map>().singleWhere(
      (row) => row['id'] == returned['contactId'],
    );
    contact['balance'] = _money(
      _number(contact['balance']) + allocation.realizedFxGain,
    );
  } else {
    _entry(entries, advance, sale ? amount : 0, sale ? 0 : amount);
    if (!{'Cash', 'Bank', 'UPI'}.contains(paymentMode)) {
      throw const FormatException('Choose Cash, Bank or UPI for the refund.');
    }
    _entry(
      entries,
      _cashAccount(paymentMode),
      sale ? 0 : amount,
      sale ? amount : 0,
    );
    final contact = (data['contacts'] as List).cast<Map>().singleWhere(
      (row) => row['id'] == returned['contactId'],
    );
    contact['balance'] = _money(
      _number(contact['balance']) + (sale ? amount : -amount),
    );
  }
  final journal = _journal(
    'RC-$operationId',
    createdAt.toIso8601String(),
    actor,
    entries,
    sourceType: invoiceId == null
        ? 'returnCreditRefund'
        : 'returnCreditApplication',
    sourceId: returnId,
  );
  journal['id'] = 'RC-$operationId';
  if (invoiceId != null) {
    journal['invoiceId'] = invoiceId;
    journal['contactId'] = returned['contactId'];
    journal['settlementDirection'] = sale ? 'Received' : 'Paid';
    journal['allocations'] = creditAllocations;
  }
  (data['journals'] as List).insert(0, journal);
  _audit(
    data,
    invoiceId == null ? 'Return credit refunded' : 'Return credit applied',
    '${returned['number']} · ₹${amount.toStringAsFixed(2)}',
    createdAt.toIso8601String(),
    actor,
    summarizeAuditChanges(source, data),
  );
  return data;
}
