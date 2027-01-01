/// Reconciles ordinary transaction documents with their generated journal
/// postings. Archived imports and hand-written journals are intentionally not
/// treated as automatically posted transactions.
Map<String, dynamic> transactionPostingIntegrityReport(
  Map data, {
  DateTime? through,
}) {
  final cutoff = through ?? DateTime.now();
  final journals = (data['journals'] as List? ?? const [])
      .whereType<Map>()
      .where((journal) => journal['legacyImported'] != true)
      .toList();
  final warnings = <Map<String, dynamic>>[];
  var checked = 0;
  var unverifiedPayments = 0;
  var unverifiedInventoryCosts = 0;

  void warning(Map record, String reason, {double? difference}) {
    final reference = [record['number'], record['note'], record['id']]
        .map((value) => '${value ?? ''}'.trim())
        .where((value) => value.isNotEmpty)
        .firstOrNull;
    warnings.add({
      'date': record['date'] ?? '',
      'reference': reference ?? 'Transaction',
      'reason': reason,
      if (difference != null) 'difference': _money(difference),
    });
  }

  List<Map> journalFor({
    required Map record,
    required String sourceType,
    required String reference,
    required DateTime date,
    bool allowLegacyReference = true,
  }) {
    final id = '${record['id'] ?? ''}'.trim();
    final linked = journals
        .where(
          (journal) =>
              journal['sourceType'] == sourceType &&
              '${journal['sourceId'] ?? ''}' == id,
        )
        .toList();
    if (linked.isNotEmpty || !allowLegacyReference) return linked;

    // Older workspaces predate explicit source links. Use an exact reference
    // and timestamp only when the journal itself is also unlinked.
    return journals.where((journal) {
      if (journal['sourceType'] != null ||
          '${journal['reference'] ?? ''}' != reference) {
        return false;
      }
      final journalDate = _date(journal['date']);
      return journalDate != null && journalDate.isAtSameMomentAs(date);
    }).toList();
  }

  void compareJournal({
    required Map record,
    required String sourceType,
    required String reference,
    required DateTime date,
    required List<_JournalExpectation> expectations,
  }) {
    final matches = journalFor(
      record: record,
      sourceType: sourceType,
      reference: reference,
      date: date,
    );
    if (matches.isEmpty) {
      warning(record, 'No matching accounting journal was found.');
      return;
    }
    if (matches.length != 1) {
      warning(record, 'More than one accounting journal matches this record.');
      return;
    }
    final journal = matches.single;
    final journalDate = _date(journal['date']);
    if (journalDate == null || !journalDate.isAtSameMomentAs(date)) {
      warning(record, 'The linked accounting journal has a different date.');
    }
    checked++;
    for (final expected in expectations) {
      final actual = _journalAmount(
        journal,
        account: expected.account,
        side: expected.side,
        prefix: expected.prefix,
        accounts: expected.accounts,
        netOfOpposite: expected.netOfOpposite,
      );
      if (actual == null) {
        warning(record, 'The ${expected.account} journal amount is invalid.');
        continue;
      }
      final difference = _money(actual - expected.amount);
      if (difference.abs() > 0.009) {
        warning(
          record,
          'The ${expected.account} ${expected.side} does not match the saved transaction.',
          difference: difference,
        );
      }
    }
  }

  void verifyDocument({
    required Map record,
    required String sourceType,
    required String reference,
    required List<_JournalExpectation> Function() expectations,
  }) {
    if (record['legacyImported'] == true) return;
    final date = _date(record['date']);
    if (date == null) {
      warning(record, 'The transaction date is missing or invalid.');
      return;
    }
    if (date.isAfter(_endOfDay(cutoff))) return;
    if (record['id'] == null || '${record['id']}'.trim().isEmpty) {
      warning(record, 'The transaction has no stable record ID.');
      return;
    }
    if (reference.trim().isEmpty) {
      warning(record, 'The transaction has no reference number.');
      return;
    }
    final expected = expectations();
    if (expected.isEmpty) return;
    compareJournal(
      record: record,
      sourceType: sourceType,
      reference: reference,
      date: date,
      expectations: expected,
    );
  }

  // An invoice's paid total includes later settlements. Its original
  // journal only includes tender recorded when the invoice was posted.
  final laterSettlements = <(String, Object?), double>{};
  for (final payment
      in (data['payments'] as List? ?? const []).whereType<Map>()) {
    if (payment['legacyImported'] == true) continue;
    final direction = '${payment['type']}';
    final allocations = (payment['allocations'] as List? ?? const [])
        .whereType<Map>();
    for (final allocation in allocations) {
      final documentId = allocation['documentId'];
      if (documentId == null ||
          (allocation['allocationBatchId'] == null &&
              (payment['embeddedInDocumentJournal'] == true ||
                  payment['sourceDocumentId'] != null ||
                  payment['id'] == '$documentId-payment'))) {
        continue;
      }
      final amount = _readMoney(allocation['amount']);
      if (amount != null && amount >= 0) {
        final key = (direction, documentId);
        laterSettlements.update(
          key,
          (total) => total + amount,
          ifAbsent: () => amount,
        );
      }
    }
  }

  for (final journal in journals.where(
    (row) => row['sourceType'] == 'returnCreditApplication',
  )) {
    final invoiceId = journal['invoiceId'];
    for (final entry
        in (journal['entries'] as List? ?? const []).whereType<Map>()) {
      final direction = entry['account'] == 'Accounts receivable'
          ? 'Received'
          : entry['account'] == 'Accounts payable'
          ? 'Paid'
          : null;
      if (direction == null) continue;
      final amount = _readMoney(
        entry[direction == 'Received' ? 'credit' : 'debit'],
      );
      if (amount != null) {
        laterSettlements.update(
          (direction, invoiceId),
          (total) => total + amount,
          ifAbsent: () => amount,
        );
      }
    }
  }

  for (final raw in (data['sales'] as List? ?? const [])) {
    if (raw is! Map) continue;
    verifyDocument(
      record: raw,
      sourceType: 'sale',
      reference: '${raw['number'] ?? ''}',
      expectations: () => _documentExpectations(
        raw,
        sale: true,
        laterPaid: laterSettlements[('Received', raw['id'])] ?? 0,
        warning: warning,
        onUnknownCost: () => unverifiedInventoryCosts++,
      ),
    );
  }
  for (final raw in (data['purchases'] as List? ?? const [])) {
    if (raw is! Map) continue;
    verifyDocument(
      record: raw,
      sourceType: 'purchase',
      reference: '${raw['number'] ?? ''}',
      expectations: () => _documentExpectations(
        raw,
        sale: false,
        laterPaid: laterSettlements[('Paid', raw['id'])] ?? 0,
        warning: warning,
        onUnknownCost: () {},
      ),
    );
  }
  for (final raw in (data['returns'] as List? ?? const [])) {
    if (raw is! Map) continue;
    if (raw['kind'] != 'sale' && raw['kind'] != 'purchase') {
      warning(raw, 'The return kind is invalid.');
      continue;
    }
    final isSale = raw['kind'] == 'sale';
    verifyDocument(
      record: raw,
      sourceType: isSale ? 'saleReturn' : 'purchaseReturn',
      reference: '${raw['number'] ?? ''}',
      expectations: () => _returnExpectations(
        raw,
        sale: isSale,
        onUnknownCost: () {
          unverifiedInventoryCosts++;
          warning(
            raw,
            'Inventory cost reversal cannot be checked because return line costs are missing.',
          );
        },
        onInvalidTotals: (reason) => warning(raw, reason),
        onReview: (reason) => warning(raw, reason),
      ),
    );
  }
  for (final raw in (data['expenses'] as List? ?? const [])) {
    if (raw is! Map) continue;
    verifyDocument(
      record: raw,
      sourceType: 'expense',
      reference: '${raw['id'] ?? ''}',
      expectations: () => _expenseExpectations(raw, warning: warning),
    );
  }

  final documentIds = <String>{
    for (final key in ['sales', 'purchases'])
      for (final record in (data[key] as List? ?? const []).whereType<Map>())
        if (record['legacyImported'] != true) '${record['id'] ?? ''}',
  };
  for (final raw in (data['payments'] as List? ?? const [])) {
    if (raw is! Map || raw['legacyImported'] == true) continue;
    final id = '${raw['id'] ?? ''}'.trim();
    if (raw['embeddedInDocumentJournal'] == true ||
        raw['sourceDocumentId'] != null ||
        documentIds.any((documentId) => id == '$documentId-payment')) {
      continue;
    }
    final date = _date(raw['date']);
    if (date == null) {
      warning(raw, 'The payment date is missing or invalid.');
      continue;
    }
    if (date.isAfter(_endOfDay(cutoff))) continue;
    final type = '${raw['type'] ?? ''}';
    if (type != 'Received' && type != 'Paid') {
      warning(raw, 'The payment direction is invalid.');
      continue;
    }
    if (id.isEmpty) {
      warning(raw, 'The payment has no stable record ID.');
      continue;
    }
    final matches = journalFor(
      record: raw,
      sourceType: 'payment',
      reference: '',
      date: date,
      allowLegacyReference: false,
    );
    if (matches.isEmpty) {
      unverifiedPayments++;
      warning(
        raw,
        'This payment has no explicit journal link; verify its posting manually.',
      );
      continue;
    }
    if (matches.length != 1) {
      warning(
        raw,
        'More than one accounting journal is linked to this payment.',
      );
      continue;
    }
    final amount = _readMoney(raw['amount']);
    final mode = '${raw['paymentMode'] ?? ''}'.toLowerCase();
    final cashAccount = switch (mode) {
      'cash' => 'Cash',
      'bank' || 'upi' => 'Bank',
      _ => null,
    };
    // Applying an advance appends allocations posted in another journal.
    final allocations = (raw['allocations'] as List? ?? const [])
        .whereType<Map>();
    final originalAllocations = allocations
        .where((allocation) => allocation['allocationBatchId'] == null)
        .map((allocation) => _readMoney(allocation['amount']))
        .toList();
    final allocated = originalAllocations.any((value) => value == null)
        ? null
        : _money(
            originalAllocations.fold<double>(0, (sum, value) => sum + value!),
          );
    final appliedAdvances = allocations
        .where((row) => row['allocationBatchId'] != null)
        .map((row) => _readMoney(row['settlementBase'] ?? row['amount']));
    final remaining = _readMoney(raw['unallocated']);
    final unallocated = remaining == null
        ? (amount == null || allocated == null || appliedAdvances.isNotEmpty
              ? null
              : _money(amount - allocated))
        : (remaining < 0 ||
                  appliedAdvances.any((value) => value == null || value < 0)
              ? null
              : _money(
                  remaining +
                      appliedAdvances.fold<double>(
                        0,
                        (sum, value) => sum + value!,
                      ),
                ));
    if (amount == null ||
        allocated == null ||
        unallocated == null ||
        cashAccount == null ||
        amount <= 0 ||
        allocated < 0 ||
        unallocated < 0 ||
        (allocated + unallocated - amount).abs() > 0.009) {
      warning(raw, 'The payment amount or invoice allocation is invalid.');
      continue;
    }
    final expectations = <_JournalExpectation>[];
    if (type == 'Received') {
      expectations.addAll([
        _JournalExpectation(cashAccount, 'debit', amount),
        _JournalExpectation('Accounts receivable', 'credit', allocated),
        _JournalExpectation('Customer advances', 'credit', unallocated),
      ]);
    } else {
      expectations.addAll([
        _JournalExpectation('Accounts payable', 'debit', allocated),
        _JournalExpectation('Supplier advances', 'debit', unallocated),
        _JournalExpectation(cashAccount, 'credit', amount),
      ]);
    }
    compareJournal(
      record: raw,
      sourceType: 'payment',
      reference: '',
      date: date,
      expectations: expectations,
    );
  }

  final sourceIds = <String, Set<String>>{
    'sale': {
      for (final item in (data['sales'] as List? ?? const []).whereType<Map>())
        if (item['legacyImported'] != true) '${item['id'] ?? ''}',
    },
    'purchase': {
      for (final item
          in (data['purchases'] as List? ?? const []).whereType<Map>())
        if (item['legacyImported'] != true) '${item['id'] ?? ''}',
    },
    'saleReturn': {
      for (final item
          in (data['returns'] as List? ?? const []).whereType<Map>())
        if (item['legacyImported'] != true && item['kind'] == 'sale')
          '${item['id'] ?? ''}',
    },
    'purchaseReturn': {
      for (final item
          in (data['returns'] as List? ?? const []).whereType<Map>())
        if (item['legacyImported'] != true && item['kind'] != 'sale')
          '${item['id'] ?? ''}',
    },
    'expense': {
      for (final item
          in (data['expenses'] as List? ?? const []).whereType<Map>())
        if (item['legacyImported'] != true) '${item['id'] ?? ''}',
    },
    'payment': {
      for (final item
          in (data['payments'] as List? ?? const []).whereType<Map>())
        if (item['legacyImported'] != true) '${item['id'] ?? ''}',
    },
    'paymentAllocation': {
      for (final item
          in (data['payments'] as List? ?? const []).whereType<Map>())
        if (item['legacyImported'] != true) '${item['id'] ?? ''}',
    },
  };
  for (final journal in journals) {
    final sourceType = '${journal['sourceType'] ?? ''}';
    final validIds = sourceIds[sourceType];
    if (validIds == null) continue;
    final date = _date(journal['date']);
    if (date == null || date.isAfter(_endOfDay(cutoff))) continue;
    final sourceId = '${journal['sourceId'] ?? ''}';
    if (sourceId.isEmpty || !validIds.contains(sourceId)) {
      warnings.add({
        'date': journal['date'] ?? '',
        'reference': '${journal['reference'] ?? journal['id'] ?? 'Journal'}',
        'reason': 'Accounting journal points to a missing source transaction.',
      });
    }
  }

  return {
    'checked': checked,
    'unverifiedPayments': unverifiedPayments,
    'unverifiedInventoryCosts': unverifiedInventoryCosts,
    'warnings': warnings,
  };
}

List<_JournalExpectation> _documentExpectations(
  Map record, {
  required bool sale,
  required double laterPaid,
  required void Function(Map, String, {double? difference}) warning,
  required void Function() onUnknownCost,
}) {
  final subtotal = _readMoney(record['subtotal']);
  final tax = _readMoney(record['tax']);
  final amount = _readMoney(record['amount']);
  final cumulativePaid = _readMoney(record['paid']);
  final paid = cumulativePaid == null
      ? null
      : _money(cumulativePaid - laterPaid);
  if (subtotal == null || tax == null || amount == null || paid == null) {
    warning(record, 'The saved transaction totals are incomplete.');
    return const [];
  }
  if (subtotal < 0 || tax < 0 || paid < 0 || paid > amount) {
    warning(record, 'The saved transaction totals contain invalid values.');
  }
  final totalDifference = _money(subtotal + tax - amount);
  if (totalDifference.abs() > 0.009) {
    warning(
      record,
      'Taxable value plus tax does not equal the saved total.',
      difference: totalDifference,
    );
  }
  final outstanding = _money((amount - paid).clamp(0, double.infinity));
  final cashAccount = _cashAccount('${record['paymentMode'] ?? ''}');
  final expected = <_JournalExpectation>[
    if (sale) ...[
      _JournalExpectation('Sales', 'credit', subtotal),
      _JournalExpectation('GST output', 'credit', tax, prefix: true),
      _JournalExpectation('Accounts receivable', 'debit', outstanding),
      if (paid > 0 && cashAccount != null)
        _JournalExpectation(cashAccount, 'debit', paid),
    ] else ...[
      _JournalExpectation('Inventory', 'debit', subtotal),
      _JournalExpectation('GST input', 'debit', tax, prefix: true),
      _JournalExpectation('Accounts payable', 'credit', outstanding),
      if (paid > 0 && cashAccount != null)
        _JournalExpectation(cashAccount, 'credit', paid),
    ],
  ];
  expected.addAll(
    _taxHeadExpectations(
      record,
      accountPrefix: sale ? 'GST output' : 'GST input',
      side: sale ? 'credit' : 'debit',
      totalTax: tax,
      onReview: (reason) => warning(record, reason),
    ),
  );
  if (sale) {
    final inventoryCost = _inventoryCost(record);
    if (inventoryCost == null) {
      onUnknownCost();
      warning(
        record,
        'Cost of goods sold cannot be checked; line costs are missing.',
      );
    } else {
      expected.addAll([
        _JournalExpectation('Cost of goods sold', 'debit', inventoryCost),
        _JournalExpectation('Inventory', 'credit', inventoryCost),
      ]);
    }
  }
  return expected;
}

List<_JournalExpectation> _returnExpectations(
  Map record, {
  required bool sale,
  required void Function() onUnknownCost,
  required void Function(String reason) onInvalidTotals,
  required void Function(String reason) onReview,
}) {
  final amount = _readMoney(record['amount']);
  final tax = _readMoney(record['tax']);
  if (amount == null || tax == null || amount < 0 || tax < 0 || tax > amount) {
    onInvalidTotals('The saved return amount or tax is invalid.');
    return const [];
  }
  final net = _money(amount - tax);
  final expected = sale
      ? <_JournalExpectation>[
          _JournalExpectation('Sales returns', 'debit', net),
          _JournalExpectation('GST output', 'debit', tax, prefix: true),
          _JournalExpectation(
            'Accounts receivable / customer advances',
            'credit',
            amount,
            accounts: const {'Accounts receivable', 'Customer advances'},
          ),
        ]
      : <_JournalExpectation>[
          _JournalExpectation(
            'Accounts payable / supplier advances',
            'debit',
            amount,
            accounts: const {'Accounts payable', 'Supplier advances'},
          ),
          _JournalExpectation(
            'Inventory / purchase price variance',
            'credit',
            net,
            accounts: const {'Inventory', 'Purchase price variance'},
            netOfOpposite: true,
          ),
          _JournalExpectation('GST input', 'credit', tax, prefix: true),
        ];
  expected.addAll(
    _taxHeadExpectations(
      record,
      accountPrefix: sale ? 'GST output' : 'GST input',
      side: sale ? 'debit' : 'credit',
      totalTax: tax,
      onReview: onReview,
    ),
  );
  if (sale) {
    final itemCost = _inventoryCost(record);
    if (itemCost == null) {
      onUnknownCost();
      return expected;
    }
    expected.addAll([
      _JournalExpectation('Inventory', 'debit', itemCost),
      _JournalExpectation('Cost of goods sold', 'credit', itemCost),
    ]);
  }
  return expected;
}

List<_JournalExpectation> _taxHeadExpectations(
  Map record, {
  required String accountPrefix,
  required String side,
  required double totalTax,
  required void Function(String reason) onReview,
}) {
  final values = [
    _readMoney(record['cgst']),
    _readMoney(record['sgst']),
    _readMoney(record['igst']),
  ];
  if (values.every((value) => value == null)) {
    onReview('GST tax-head details are missing; review the split manually.');
    return const [];
  }
  if (values.any((value) => value == null)) {
    onReview('GST tax-head details are incomplete; review the split manually.');
    return const [];
  }
  final cgst = values[0]!;
  final sgst = values[1]!;
  final igst = values[2]!;
  final unclassified = _money(totalTax - cgst - sgst - igst);
  if (unclassified < -0.009) {
    onReview('GST tax-head amounts exceed the recorded total tax.');
    return const [];
  }
  return [
    _JournalExpectation('$accountPrefix CGST', side, cgst),
    _JournalExpectation('$accountPrefix SGST', side, sgst),
    _JournalExpectation('$accountPrefix IGST', side, igst),
    _JournalExpectation(
      '$accountPrefix unclassified',
      side,
      unclassified.clamp(0, double.infinity).toDouble(),
    ),
  ];
}

List<_JournalExpectation> _expenseExpectations(
  Map record, {
  required void Function(Map, String, {double? difference}) warning,
}) {
  final amount = _readMoney(record['amount']);
  if (amount == null || amount < 0) {
    warning(record, 'The saved expense amount is invalid.');
    return const [];
  }
  final cashAccount = _cashAccount('${record['paymentMode'] ?? ''}');
  if (cashAccount == null) {
    warning(record, 'The saved expense payment mode is invalid.');
    return const [];
  }
  return [
    _JournalExpectation(
      'Expense · ${record['category'] ?? ''}',
      'debit',
      amount,
    ),
    _JournalExpectation(cashAccount, 'credit', amount),
  ];
}

double? _inventoryCost(Map record) {
  final items = (record['items'] as List? ?? const [])
      .whereType<Map>()
      .toList();
  if (items.isEmpty) return null;
  var amount = 0.0;
  for (final item in items) {
    final quantity = _readNumber(item['quantity']);
    final unitCost = _readMoney(item['unitCost']);
    if (quantity == null || unitCost == null || quantity < 0 || unitCost < 0) {
      return null;
    }
    amount += quantity * unitCost;
    if (!amount.isFinite) return null;
  }
  return _money(amount);
}

double? _journalAmount(
  Map journal, {
  required String account,
  required String side,
  bool prefix = false,
  bool netOfOpposite = false,
  Set<String> accounts = const {},
}) {
  var total = 0.0;
  for (final entry
      in (journal['entries'] as List? ?? const []).whereType<Map>()) {
    final name = '${entry['account'] ?? ''}';
    final matches = accounts.isNotEmpty
        ? accounts.contains(name)
        : prefix
        ? name.startsWith(account)
        : name == account;
    if (!matches) continue;
    final amount = _readMoney(entry[side]);
    if (amount == null || amount < 0) return null;
    if (netOfOpposite) {
      final opposite = _readMoney(entry[side == 'credit' ? 'debit' : 'credit']);
      if (opposite == null || opposite < 0) return null;
      total -= opposite;
    }
    total += amount;
  }
  return _money(total);
}

double? _readMoney(dynamic value) {
  final parsed = _readNumber(value);
  return parsed == null ? null : _money(parsed);
}

double? _readNumber(dynamic value) {
  final parsed = value is num ? value.toDouble() : double.tryParse('$value');
  return parsed == null || !parsed.isFinite ? null : parsed;
}

double _money(double amount) => (amount * 100).roundToDouble() / 100;

String? _cashAccount(String mode) => switch (mode.toLowerCase()) {
  'cash' => 'Cash',
  'bank' || 'upi' => 'Bank',
  _ => null,
};

DateTime? _date(dynamic value) => DateTime.tryParse('${value ?? ''}');
DateTime _endOfDay(DateTime date) =>
    DateTime(date.year, date.month, date.day, 23, 59, 59, 999);

class _JournalExpectation {
  const _JournalExpectation(
    this.account,
    this.side,
    this.amount, {
    this.prefix = false,
    this.netOfOpposite = false,
    this.accounts = const {},
  });

  final String account;
  final String side;
  final double amount;
  final bool prefix;
  final bool netOfOpposite;
  final Set<String> accounts;
}
