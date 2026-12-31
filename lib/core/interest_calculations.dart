import 'dart:convert';

import 'accounting.dart';

/// Bill-wise simple interest calculations for open receivables and payables.
///
/// Interest is calculated only for invoices entered in Aangan. Archived Tally
/// history and opening balances do not have sufficient bill dates/settlement
/// detail to calculate interest reliably and are intentionally excluded.
List<Map<String, dynamic>> interestCalculationRows(
  Map<String, dynamic> data, {
  DateTime? asOf,
}) {
  final reportDate = _dateOnly(asOf ?? DateTime.now());
  final rows = <Map<String, dynamic>>[];
  final contacts = (data['contacts'] as List? ?? const []).whereType<Map>();
  for (final contact in contacts) {
    final settings = (contact['interestSettings'] as Map?) ?? const {};
    if (settings['enabled'] != true) continue;
    final rate = _number(settings['annualRate']);
    List<Map<String, dynamic>> ratePeriods;
    try {
      ratePeriods = parseInterestRatePeriods(settings['ratePeriods']);
    } on FormatException {
      continue;
    }
    final graceDays = _integer(settings['graceDays']);
    final dayBasis = _integer(settings['dayBasis']);
    if (!rate.isFinite ||
        rate <= 0 ||
        rate > 1000 ||
        graceDays < 0 ||
        graceDays > 3650 ||
        !{360, 365}.contains(dayBasis)) {
      continue;
    }
    final isCustomer = contact['type'] == 'Customer';
    final isSupplier = contact['type'] == 'Supplier';
    if (!isCustomer && !isSupplier) continue;
    final collection = isCustomer ? 'sales' : 'purchases';
    for (final invoice
        in (data[collection] as List? ?? const []).whereType<Map>()) {
      if (invoice['legacyImported'] == true ||
          invoice['isReturn'] == true ||
          !_belongsTo(invoice, contact)) {
        continue;
      }
      final original = _number(invoice['amount']);
      final returned = _number(invoice['returnedAmount']);
      final paid = _number(invoice['paid']);
      if (![original, returned, paid].every((value) => value.isFinite)) {
        continue;
      }
      final invoiceDate = DateTime.tryParse('${invoice['date'] ?? ''}');
      final dueDate = DateTime.tryParse(
        '${invoice['dueDate'] ?? invoice['date'] ?? ''}',
      );
      final baseDate = settings['calculateFrom'] == 'Invoice date'
          ? invoiceDate
          : dueDate;
      if (baseDate == null) continue;
      final interestStart = _dateOnly(
        baseDate.add(Duration(days: graceDays + 1)),
      );
      final accrual = _invoiceInterestAccrual(
        data: data,
        invoice: invoice,
        contact: contact,
        original: original,
        recordedReturned: returned,
        recordedPaid: paid,
        interestStart: interestStart,
        reportDate: reportDate,
        annualRate: rate,
        ratePeriods: ratePeriods,
        dayBasis: dayBasis,
      );
      if (accrual == null ||
          (accrual['principal'] == 0 && accrual['interest'] == 0)) {
        continue;
      }
      final previouslyCharged = (data['interestCharges'] as List? ?? const [])
          .whereType<Map>()
          .where(
            (charge) =>
                '${charge['sourceInvoiceId'] ?? ''}' == '${invoice['id']}',
          )
          .fold<double>(0, (sum, charge) => sum + _number(charge['amount']));
      final unpostedInterest = _money(
        (accrual['interest']! - previouslyCharged)
            .clamp(0, double.infinity)
            .toDouble(),
      );
      rows.add({
        'contactId': contact['id'],
        'contact': contact['name'] ?? '',
        'contactType': contact['type'],
        'documentId': invoice['id'],
        'number': invoice['number'] ?? '',
        'invoiceDate': invoiceDate?.toIso8601String(),
        'dueDate': dueDate?.toIso8601String(),
        'principal': accrual['principal'],
        'days': accrual['days'],
        'annualRate': _rateAt(rate, ratePeriods, reportDate),
        'ratePeriods': ratePeriods,
        'dayBasis': dayBasis,
        'interest': accrual['interest'],
        'previouslyCharged': _money(previouslyCharged),
        'unpostedInterest': unpostedInterest,
        'historyComplete': accrual['historyComplete'],
        'asOf': reportDate.toIso8601String(),
      });
    }
  }
  rows.sort((a, b) {
    final partyOrder = '${a['contact']}'.compareTo('${b['contact']}');
    if (partyOrder != 0) return partyOrder;
    final dueA = DateTime.tryParse('${a['dueDate'] ?? ''}');
    final dueB = DateTime.tryParse('${b['dueDate'] ?? ''}');
    if (dueA != null && dueB != null) return dueA.compareTo(dueB);
    return '${a['number']}'.compareTo('${b['number']}');
  });
  return rows;
}

/// Parses the contact editor's `YYYY-MM-DD=rate; ...` schedule into sorted,
/// validated effective-date periods. A rate of zero pauses accrual from that
/// date; invalid dates, duplicate dates, and rates outside 0–1000 are rejected.
List<Map<String, dynamic>> parseInterestRatePeriods(dynamic raw) {
  final text = raw is List
      ? raw
            .map((period) {
              if (period is! Map) {
                throw const FormatException(
                  'Each rate period must be a dated rate.',
                );
              }
              return '${period['from'] ?? ''}=${period['annualRate'] ?? ''}';
            })
            .join('; ')
      : '${raw ?? ''}'.trim();
  if (text.isEmpty) return const [];
  final periods = <Map<String, dynamic>>[];
  final dates = <String>{};
  for (final item in text.split(';')) {
    final entry = item.trim();
    if (entry.isEmpty) continue;
    final separator = entry.indexOf('=');
    if (separator <= 0 || separator != entry.lastIndexOf('=')) {
      throw const FormatException(
        'Use YYYY-MM-DD=annual rate entries separated by semicolons.',
      );
    }
    final dateText = entry.substring(0, separator).trim();
    final date = DateTime.tryParse(dateText);
    final normalizedDate = date == null
        ? ''
        : '${date.year.toString().padLeft(4, '0')}-${date.month.toString().padLeft(2, '0')}-${date.day.toString().padLeft(2, '0')}';
    final periodRate = double.tryParse(entry.substring(separator + 1).trim());
    if (date == null ||
        normalizedDate != dateText ||
        periodRate == null ||
        !periodRate.isFinite ||
        periodRate < 0 ||
        periodRate > 1000) {
      throw const FormatException(
        'Enter valid dates and annual rates from 0% to 1000%.',
      );
    }
    if (!dates.add(dateText)) {
      throw FormatException('Rate schedule repeats $dateText.');
    }
    periods.add({'from': dateText, 'annualRate': periodRate});
  }
  periods.sort((a, b) => '${a['from']}'.compareTo('${b['from']}'));
  return periods;
}

String interestRatePeriodsText(dynamic raw) {
  final periods = parseInterestRatePeriods(raw);
  return periods
      .map((period) => '${period['from']}=${period['annualRate']}')
      .join('; ');
}

class InterestChargeResult {
  const InterestChargeResult({
    required this.data,
    required this.number,
    required this.amount,
  });

  final Map<String, dynamic> data;
  final String number;
  final double amount;
}

/// Adds or updates an account-balance interest rule stored in encrypted
/// workspace settings. Only balance-sheet accounts can accrue this interest.
Map<String, dynamic> saveLedgerInterestRule(
  Map<String, dynamic> source, {
  required Map<String, dynamic> values,
  required String id,
}) {
  final account = '${values['account'] ?? ''}'.trim();
  final accountType = chartOfAccounts(source)[account];
  if (account.isEmpty || !{'Asset', 'Liability'}.contains(accountType)) {
    throw const FormatException(
      'Choose an Asset or Liability account for balance interest.',
    );
  }
  final annualRate = _number(values['annualRate']);
  final dayBasis = _integer(values['dayBasis']);
  final balanceType = '${values['balanceType'] ?? ''}';
  final parsedStartDate = _strictDay(values['startDate']);
  final startDate = parsedStartDate?.toIso8601String().split('T').first;
  if (!annualRate.isFinite || annualRate <= 0 || annualRate > 1000) {
    throw const FormatException('Enter an annual rate from 0% to 1000%.');
  }
  if (!{360, 365}.contains(dayBasis)) {
    throw const FormatException('Choose a 360-day or 365-day basis.');
  }
  if (!{'Debit', 'Credit', 'Either'}.contains(balanceType)) {
    throw const FormatException('Choose a debit, credit, or either balance.');
  }
  if (startDate == null) {
    throw const FormatException('Enter the rule start date as YYYY-MM-DD.');
  }
  final ratePeriods = parseInterestRatePeriods(values['ratePeriods']);
  final data = _copy(source);
  final settings = Map<String, dynamic>.from(
    (data['settings'] as Map?)?.cast<String, dynamic>() ?? const {},
  );
  final rules = (settings['interestLedgerRules'] as List? ?? const [])
      .whereType<Map>()
      .map((rule) => Map<String, dynamic>.from(rule))
      .toList();
  final existingIndex = rules.indexWhere((rule) => rule['id'] == id);
  final existing = existingIndex < 0
      ? const <String, dynamic>{}
      : rules[existingIndex];
  final duplicateAccount = rules.any(
    (rule) => rule['account'] == account && rule['id'] != id,
  );
  if (duplicateAccount) {
    throw const FormatException(
      'An interest rule already exists for this account.',
    );
  }
  final rule = <String, dynamic>{
    ...existing,
    'id': id,
    'account': account,
    'annualRate': annualRate,
    'ratePeriods': ratePeriods,
    'balanceType': balanceType,
    'dayBasis': dayBasis,
    'startDate': startDate,
    'includeImportedHistory': values['includeImportedHistory'] == true,
    'compound': values['compound'] == true,
    'enabled': values['enabled'] != false,
  };
  if (existing['account'] != account || existing['startDate'] != startDate) {
    rule.remove('lastChargedThrough');
    rule.remove('lastChargedBalance');
    rule.remove('lastChargedHistoryComplete');
  }
  if (existingIndex < 0) {
    rules.add(rule);
  } else {
    rules[existingIndex] = rule;
  }
  settings['interestLedgerRules'] = rules;
  data['settings'] = settings;
  return data;
}

/// Calculates simple interest on a ledger's debit, credit, or either balance.
/// Rate changes take effect on their date. Account balances are reconstructed
/// from dated journals, including an opening snapshot after a previously
/// posted charge so a period cannot be charged twice.
List<Map<String, dynamic>> ledgerInterestRows(
  Map<String, dynamic> data, {
  DateTime? asOf,
}) {
  final reportDate = _dateOnly(asOf ?? DateTime.now());
  final settings = (data['settings'] as Map?) ?? const {};
  final rules = (settings['interestLedgerRules'] as List? ?? const [])
      .whereType<Map>();
  final chart = chartOfAccounts(data);
  final rows = <Map<String, dynamic>>[];
  for (final rule in rules) {
    if (rule['enabled'] == false) continue;
    final account = '${rule['account'] ?? ''}'.trim();
    if (!{'Asset', 'Liability'}.contains(chart[account])) continue;
    final annualRate = _number(rule['annualRate']);
    final dayBasis = _integer(rule['dayBasis']);
    final balanceType = '${rule['balanceType'] ?? ''}';
    final configuredStart = _strictDay(rule['startDate']);
    if (!annualRate.isFinite ||
        annualRate <= 0 ||
        annualRate > 1000 ||
        !{360, 365}.contains(dayBasis) ||
        !{'Debit', 'Credit', 'Either'}.contains(balanceType) ||
        configuredStart == null) {
      continue;
    }
    List<Map<String, dynamic>> ratePeriods;
    try {
      ratePeriods = parseInterestRatePeriods(rule['ratePeriods']);
    } on FormatException {
      continue;
    }
    final savedLastCharged = _strictDay(rule['lastChargedThrough']);
    final lastChargedThrough =
        savedLastCharged != null && !savedLastCharged.isAfter(reportDate)
        ? savedLastCharged
        : null;
    final startDate =
        lastChargedThrough != null &&
            !lastChargedThrough
                .add(const Duration(days: 1))
                .isBefore(configuredStart)
        ? lastChargedThrough.add(const Duration(days: 1))
        : configuredStart;
    var opening = lastChargedThrough != null
        ? _number(rule['lastChargedBalance'])
        : 0.0;
    var historyComplete = rule['lastChargedHistoryComplete'] != false;
    final changes = <DateTime, double>{};
    for (final journal
        in (data['journals'] as List? ?? const []).whereType<Map>()) {
      final date = DateTime.tryParse('${journal['date'] ?? ''}');
      if (date == null) continue;
      final day = _dateOnly(date);
      if (day.isAfter(reportDate) ||
          (lastChargedThrough != null && !day.isAfter(lastChargedThrough))) {
        continue;
      }
      final isLegacy = journal['legacyImported'] == true;
      if (isLegacy && rule['includeImportedHistory'] != true) {
        final hasAccount = (journal['entries'] as List? ?? const [])
            .whereType<Map>()
            .any((entry) => '${entry['account'] ?? ''}' == account);
        if (hasAccount) historyComplete = false;
        continue;
      }
      if (rule['compound'] != true &&
          journal['sourceType'] == 'interestLedgerCharge') {
        continue;
      }
      var delta = 0.0;
      for (final entry
          in (journal['entries'] as List? ?? const []).whereType<Map>()) {
        if ('${entry['account'] ?? ''}' != account) continue;
        delta += _number(entry['debit']) - _number(entry['credit']);
      }
      if (delta == 0 || !delta.isFinite) continue;
      if (day.isBefore(startDate)) {
        opening += delta;
      } else {
        changes[day] = (changes[day] ?? 0) + delta;
      }
    }
    if (!opening.isFinite) continue;
    final eventDates = changes.keys.toList()..sort();
    var balance = opening;
    var cursor = startDate;
    var accrued = 0.0;
    var accruedDays = 0;
    for (final date in eventDates) {
      if (date.isAfter(reportDate)) break;
      final portion = _accrueLedgerBalance(
        balance: balance,
        balanceType: balanceType,
        from: cursor,
        throughExclusive: date,
        annualRate: annualRate,
        ratePeriods: ratePeriods,
        dayBasis: dayBasis,
      );
      accrued += portion.amount;
      accruedDays += portion.days;
      balance += changes[date]!;
      cursor = date;
    }
    if (!reportDate.isBefore(cursor)) {
      final portion = _accrueLedgerBalance(
        balance: balance,
        balanceType: balanceType,
        from: cursor,
        throughExclusive: reportDate.add(const Duration(days: 1)),
        annualRate: annualRate,
        ratePeriods: ratePeriods,
        dayBasis: dayBasis,
      );
      accrued += portion.amount;
      accruedDays += portion.days;
    }
    if (!balance.isFinite || !accrued.isFinite) continue;
    rows.add({
      'ruleId': rule['id'],
      'account': account,
      'accountType': chart[account],
      'balanceType': balanceType,
      'balance': _money(balance),
      'annualRate': _rateAt(annualRate, ratePeriods, reportDate),
      'ratePeriods': ratePeriods,
      'dayBasis': dayBasis,
      'days': accruedDays,
      'interest': _money(accrued),
      'unpostedInterest': _money(accrued),
      'historyComplete': historyComplete,
      'compound': rule['compound'] == true,
      'asOf': reportDate.toIso8601String(),
    });
  }
  rows.sort((a, b) => '${a['account']}'.compareTo('${b['account']}'));
  return rows;
}

InterestChargeResult recordLedgerInterestCharge(
  Map<String, dynamic> source, {
  required String ruleId,
  required DateTime createdAt,
  required String actor,
  required String id,
  required String number,
}) {
  final row = ledgerInterestRows(
    source,
    asOf: createdAt,
  ).where((item) => '${item['ruleId'] ?? ''}' == ruleId).firstOrNull;
  if (row == null || _number(row['unpostedInterest']) <= 0) {
    throw const FormatException('This account has no unposted interest.');
  }
  final amount = _money(_number(row['unpostedInterest']));
  if (id.trim().isEmpty || number.trim().isEmpty) {
    throw const FormatException('An interest charge reference is required.');
  }
  final data = _copy(source);
  for (final key in ['interestLedgerCharges', 'journals']) {
    data.putIfAbsent(key, () => <dynamic>[]);
  }
  if ((data['interestLedgerCharges'] as List).whereType<Map>().any(
    (charge) =>
        charge['id'] == id ||
        '${charge['number'] ?? ''}'.trim().toLowerCase() ==
            number.trim().toLowerCase(),
  )) {
    throw const FormatException(
      'This interest charge reference already exists.',
    );
  }
  final settings = Map<String, dynamic>.from(
    (data['settings'] as Map?)?.cast<String, dynamic>() ?? const {},
  );
  final rules = (settings['interestLedgerRules'] as List? ?? const [])
      .whereType<Map>()
      .map((rule) => Map<String, dynamic>.from(rule))
      .toList();
  final index = rules.indexWhere((rule) => '${rule['id']}' == ruleId);
  if (index < 0) {
    throw const FormatException('The interest rule no longer exists.');
  }
  final rule = rules[index];
  final signedBalance = _number(row['balance']);
  final creditBalance =
      signedBalance < 0 ||
      (signedBalance == 0 && rule['balanceType'] == 'Credit');
  final capitalizedBalance = rule['compound'] == true
      ? signedBalance + (creditBalance ? -amount : amount)
      : signedBalance;
  rule['lastChargedThrough'] = row['asOf'];
  rule['lastChargedBalance'] = _money(capitalizedBalance);
  rule['lastChargedHistoryComplete'] = row['historyComplete'] == true;
  settings['interestLedgerRules'] = rules;
  data['settings'] = settings;
  final charge = <String, dynamic>{
    'id': id,
    'number': number.trim(),
    'account': row['account'],
    'ruleId': ruleId,
    'amount': amount,
    'date': createdAt.toIso8601String(),
    'periodThrough': row['asOf'],
    'balance': signedBalance,
    'compound': rule['compound'] == true,
    'createdBy': actor,
  };
  (data['interestLedgerCharges'] as List).insert(0, charge);
  final entries = creditBalance
      ? [
          {'account': 'Interest expense', 'debit': amount, 'credit': 0.0},
          {'account': row['account'], 'debit': 0.0, 'credit': amount},
        ]
      : [
          {'account': row['account'], 'debit': amount, 'credit': 0.0},
          {'account': 'Interest income', 'debit': 0.0, 'credit': amount},
        ];
  (data['journals'] as List).insert(0, {
    'id': 'INTL-$id',
    'reference': 'Account interest · ${charge['number']}',
    'date': createdAt.toIso8601String(),
    'user': actor,
    'sourceType': 'interestLedgerCharge',
    'sourceId': id,
    'entries': entries,
  });
  return InterestChargeResult(
    data: data,
    number: number.trim(),
    amount: amount,
  );
}

/// Records the unposted interest for one calculated bill as a separate
/// non-GST interest charge and balanced journal. It does not alter the source
/// invoice and never charges the same accrued amount twice.
InterestChargeResult recordInterestCharge(
  Map<String, dynamic> source, {
  required String documentId,
  required DateTime createdAt,
  required String actor,
  required String id,
  required String number,
}) {
  final rows = interestCalculationRows(source, asOf: createdAt);
  final row = rows
      .where((entry) => '${entry['documentId'] ?? ''}' == documentId)
      .firstOrNull;
  if (row == null || _number(row['unpostedInterest']) <= 0) {
    throw const FormatException(
      'This bill has no unposted interest to record.',
    );
  }
  final amount = _money(_number(row['unpostedInterest']));
  if (!amount.isFinite || amount <= 0) {
    throw const FormatException(
      'Calculated interest must be greater than zero.',
    );
  }
  if (number.trim().isEmpty || id.trim().isEmpty) {
    throw const FormatException('An interest charge reference is required.');
  }
  final data = _copy(source);
  for (final key in ['interestCharges', 'journals', 'contacts']) {
    data.putIfAbsent(key, () => <dynamic>[]);
  }
  if ((data['interestCharges'] as List).whereType<Map>().any(
    (charge) =>
        charge['id'] == id ||
        '${charge['number'] ?? ''}'.trim().toLowerCase() ==
            number.trim().toLowerCase(),
  )) {
    throw const FormatException(
      'This interest charge reference already exists.',
    );
  }
  final contact = (data['contacts'] as List)
      .whereType<Map>()
      .where((item) => '${item['id'] ?? ''}' == '${row['contactId'] ?? ''}')
      .firstOrNull;
  if (contact == null) {
    throw const FormatException('The customer or supplier no longer exists.');
  }
  final customer = contact['type'] == 'Customer';
  if (!customer && contact['type'] != 'Supplier') {
    throw const FormatException('Interest can only be charged to a party.');
  }
  final timestamp = createdAt.toIso8601String();
  final dueDate = createdAt.add(const Duration(days: 30)).toIso8601String();
  final charge = <String, dynamic>{
    'id': id,
    'number': number.trim(),
    'contactId': contact['id'],
    'contact': contact['name'],
    'contactType': contact['type'],
    'type': customer ? 'Receivable' : 'Payable',
    'sourceInvoiceId': row['documentId'],
    'sourceInvoiceNumber': row['number'],
    'amount': amount,
    'paid': 0.0,
    'status': 'Due',
    'date': timestamp,
    'dueDate': dueDate,
    'note': 'Interest on ${row['number']} through ${row['asOf']}',
    'createdBy': actor,
  };
  (data['interestCharges'] as List).insert(0, charge);
  contact['balance'] = _money(
    _number(contact['balance']) + (customer ? amount : -amount),
  );
  final entries = customer
      ? [
          {'account': 'Accounts receivable', 'debit': amount, 'credit': 0.0},
          {'account': 'Interest income', 'debit': 0.0, 'credit': amount},
        ]
      : [
          {'account': 'Interest expense', 'debit': amount, 'credit': 0.0},
          {'account': 'Accounts payable', 'debit': 0.0, 'credit': amount},
        ];
  (data['journals'] as List).insert(0, {
    'id': 'INT-$id',
    'reference': 'Interest · ${charge['number']}',
    'date': timestamp,
    'user': actor,
    'sourceType': 'interestCharge',
    'sourceId': id,
    'entries': entries,
  });
  return InterestChargeResult(
    data: data,
    number: number.trim(),
    amount: amount,
  );
}

Map<String, dynamic>? _invoiceInterestAccrual({
  required Map<String, dynamic> data,
  required Map invoice,
  required Map contact,
  required double original,
  required double recordedReturned,
  required double recordedPaid,
  required DateTime interestStart,
  required DateTime reportDate,
  required double annualRate,
  required List<Map<String, dynamic>> ratePeriods,
  required int dayBasis,
}) {
  final events = <({DateTime date, double amount})>[];
  var representedPaid = 0.0;
  for (final payment
      in (data['payments'] as List? ?? const []).whereType<Map>()) {
    if (payment['legacyImported'] == true ||
        !_belongsTo(payment, contact) ||
        (contact['type'] == 'Customer' && payment['type'] != 'Received') ||
        (contact['type'] == 'Supplier' && payment['type'] != 'Paid')) {
      continue;
    }
    final paymentDate = DateTime.tryParse('${payment['date'] ?? ''}');
    if (paymentDate == null) continue;
    for (final allocation
        in (payment['allocations'] as List? ?? const []).whereType<Map>()) {
      if ('${allocation['documentId'] ?? ''}' != '${invoice['id'] ?? ''}') {
        continue;
      }
      final amount = _number(allocation['amount']);
      if (!amount.isFinite || amount <= 0) continue;
      representedPaid += amount;
      events.add((date: _dateOnly(paymentDate), amount: amount));
    }
  }

  var representedReturned = 0.0;
  for (final note in (data['returns'] as List? ?? const []).whereType<Map>()) {
    if (note['legacyImported'] == true ||
        '${note['originalId'] ?? ''}' != '${invoice['id'] ?? ''}') {
      continue;
    }
    final returnDate = DateTime.tryParse('${note['date'] ?? ''}');
    final amount = _number(note['amount']);
    if (returnDate == null || !amount.isFinite || amount <= 0) continue;
    representedReturned += amount;
    events.add((date: _dateOnly(returnDate), amount: amount));
  }

  // Older saved invoices may have paid/returned totals but no dated detail.
  // Apply that unreconciled reduction from the invoice date, which avoids
  // overstating historical interest while making the limitation visible.
  final invoiceDate = DateTime.tryParse('${invoice['date'] ?? ''}');
  final missingPaid = (recordedPaid - representedPaid)
      .clamp(0, double.infinity)
      .toDouble();
  final missingReturned = (recordedReturned - representedReturned)
      .clamp(0, double.infinity)
      .toDouble();
  if ((missingPaid > 0 || missingReturned > 0) && invoiceDate == null) {
    return null;
  }
  if (invoiceDate != null && missingPaid + missingReturned > 0) {
    events.add((date: _dateOnly(invoiceDate), amount: missingPaid));
    events.add((date: _dateOnly(invoiceDate), amount: missingReturned));
  }
  events.sort((a, b) => a.date.compareTo(b.date));

  var principal = original;
  var accruedInterest = 0.0;
  var accruedDays = 0;
  var cursor = interestStart;
  for (final event in events) {
    if (event.date.isAfter(reportDate)) break;
    if (event.date.isBefore(cursor)) {
      principal = (principal - event.amount)
          .clamp(0, double.infinity)
          .toDouble();
      continue;
    }
    if (principal > 0) {
      final accrual = _accrueSimpleInterest(
        principal: principal,
        from: cursor,
        throughExclusive: event.date,
        annualRate: annualRate,
        ratePeriods: ratePeriods,
        dayBasis: dayBasis,
      );
      accruedInterest += accrual.amount;
      accruedDays += accrual.days;
    }
    principal = (principal - event.amount).clamp(0, double.infinity).toDouble();
    cursor = event.date;
  }
  if (!reportDate.isBefore(cursor) && principal > 0) {
    final accrual = _accrueSimpleInterest(
      principal: principal,
      from: cursor,
      throughExclusive: reportDate.add(const Duration(days: 1)),
      annualRate: annualRate,
      ratePeriods: ratePeriods,
      dayBasis: dayBasis,
    );
    accruedInterest += accrual.amount;
    accruedDays += accrual.days;
  }
  if (!principal.isFinite || !accruedInterest.isFinite) return null;
  return {
    'principal': _money(principal),
    'interest': _money(accruedInterest),
    'days': accruedDays,
    'historyComplete': missingPaid <= 0.01 && missingReturned <= 0.01,
  };
}

({double amount, int days}) _accrueSimpleInterest({
  required double principal,
  required DateTime from,
  required DateTime throughExclusive,
  required double annualRate,
  required List<Map<String, dynamic>> ratePeriods,
  required int dayBasis,
}) {
  if (!throughExclusive.isAfter(from)) return (amount: 0, days: 0);
  final boundaries = <DateTime>[
    from,
    ...ratePeriods
        .map((period) => DateTime.tryParse('${period['from'] ?? ''}'))
        .whereType<DateTime>()
        .where((date) => date.isAfter(from) && date.isBefore(throughExclusive)),
    throughExclusive,
  ]..sort();
  var amount = 0.0;
  var days = 0;
  for (var index = 0; index < boundaries.length - 1; index++) {
    final start = boundaries[index];
    final periodDays = boundaries[index + 1].difference(start).inDays;
    if (periodDays <= 0) continue;
    final rate = _rateAt(annualRate, ratePeriods, start);
    amount += principal * rate / 100 * periodDays / dayBasis;
    days += periodDays;
  }
  return (amount: amount, days: days);
}

({double amount, int days}) _accrueLedgerBalance({
  required double balance,
  required String balanceType,
  required DateTime from,
  required DateTime throughExclusive,
  required double annualRate,
  required List<Map<String, dynamic>> ratePeriods,
  required int dayBasis,
}) {
  if (!throughExclusive.isAfter(from)) return (amount: 0, days: 0);
  final boundaries = <DateTime>[
    from,
    ...ratePeriods
        .map((period) => DateTime.tryParse('${period['from'] ?? ''}'))
        .whereType<DateTime>()
        .where((date) => date.isAfter(from) && date.isBefore(throughExclusive)),
    throughExclusive,
  ]..sort();
  final principal = switch (balanceType) {
    'Debit' => balance.clamp(0, double.infinity).toDouble(),
    'Credit' => (-balance).clamp(0, double.infinity).toDouble(),
    _ => balance.abs(),
  };
  if (principal <= 0 || !principal.isFinite) return (amount: 0, days: 0);
  var amount = 0.0;
  var days = 0;
  for (var index = 0; index < boundaries.length - 1; index++) {
    final start = boundaries[index];
    final periodDays = boundaries[index + 1].difference(start).inDays;
    if (periodDays <= 0) continue;
    final rate = _rateAt(annualRate, ratePeriods, start);
    amount += principal * rate / 100 * periodDays / dayBasis;
    days += periodDays;
  }
  return (amount: amount, days: days);
}

double _rateAt(
  double defaultRate,
  List<Map<String, dynamic>> ratePeriods,
  DateTime date,
) {
  var selectedRate = defaultRate;
  for (final period in ratePeriods) {
    final from = DateTime.tryParse('${period['from'] ?? ''}');
    if (from != null && !from.isAfter(date)) {
      selectedRate = _number(period['annualRate']);
    } else if (from != null && from.isAfter(date)) {
      break;
    }
  }
  return selectedRate;
}

double totalCalculatedInterest(List<Map<String, dynamic>> rows) =>
    _money(rows.fold<double>(0, (sum, row) => sum + _number(row['interest'])));

DateTime _dateOnly(DateTime value) =>
    DateTime(value.year, value.month, value.day);

DateTime? _strictDay(dynamic value) {
  if (value is DateTime) return _dateOnly(value);
  final text = '${value ?? ''}'.trim().split('T').first;
  final parsed = DateTime.tryParse(text);
  if (parsed == null) return null;
  final normalized =
      '${parsed.year.toString().padLeft(4, '0')}-${parsed.month.toString().padLeft(2, '0')}-${parsed.day.toString().padLeft(2, '0')}';
  return normalized == text ? _dateOnly(parsed) : null;
}

bool _belongsTo(Map invoice, Map contact) {
  final contactId = invoice['contactId'];
  if (contactId != null && '$contactId'.isNotEmpty) {
    return '$contactId' == '${contact['id'] ?? ''}';
  }
  return invoice['contact'] == contact['name'];
}

double _number(dynamic value) => value is num
    ? value.toDouble()
    : double.tryParse(value?.toString() ?? '') ?? 0;

int _integer(dynamic value) =>
    value is int ? value : int.tryParse(value?.toString() ?? '') ?? 0;

double _money(double value) => (value * 100).roundToDouble() / 100;

Map<String, dynamic> _copy(Map<String, dynamic> source) =>
    (jsonDecode(jsonEncode(source)) as Map).cast<String, dynamic>();
