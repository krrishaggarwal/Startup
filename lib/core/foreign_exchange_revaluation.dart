import 'dart:convert';

import 'foreign_exchange.dart';

class ForeignRevaluationResult {
  const ForeignRevaluationResult({
    required this.data,
    required this.reference,
    required this.rows,
    required this.totalAdjustment,
  });

  final Map<String, dynamic> data;
  final String reference;
  final List<Map<String, dynamic>> rows;

  /// Positive is a net increase in receivables/payables before P&L direction.
  final double totalAdjustment;
}

/// Calculates open foreign receivable/payable balances at an effective date.
/// The saved carrying value includes all previously posted revaluation entries.
List<Map<String, dynamic>> foreignCurrencyRevaluationRows(
  Map<String, dynamic> data, {
  required DateTime asOf,
}) {
  final base = baseCurrencyCode(data);
  final day = DateTime(asOf.year, asOf.month, asOf.day);
  final rows = <Map<String, dynamic>>[];
  for (final key in ['sales', 'purchases']) {
    for (final invoice in (data[key] as List? ?? const []).whereType<Map>()) {
      final currency = '${invoice['currency'] ?? ''}'.toUpperCase();
      if (currency.isEmpty ||
          currency == base ||
          invoice['legacyImported'] == true) {
        continue;
      }
      if (!_onOrBefore(invoice['date'], day)) continue;
      final returnedBase = _returnedAmountAsOf(data, invoice, day);
      final returnedForeign = _returnedForeignAsOf(
        data,
        invoice,
        currency,
        day,
      );
      final paid = _paidAsOf(data, invoice, currency, base, day);
      final priorAdjustment = _fxAdjustmentAsOf(invoice, day);
      final foreignOutstanding = roundForeignAmount(
        _number(invoice['foreignAmount']) - returnedForeign - paid.foreign,
        currency,
      ).clamp(0, double.infinity).toDouble();
      if (foreignOutstanding <= 0) continue;
      final baseCarrying = _money(
        _number(invoice['amount']) - returnedBase - paid.base + priorAdjustment,
      ).clamp(0, double.infinity).toDouble();
      final rate = exchangeRateForDate(
        data: data,
        currency: currency,
        date: asOf,
      );
      final translated = convertForeignToBase(
        amount: foreignOutstanding,
        exchangeRate: rate,
        baseCurrency: base,
      );
      final adjustment = _money(translated - baseCarrying);
      rows.add({
        'documentId': invoice['id'],
        'number': invoice['number'],
        'contactId': invoice['contactId'],
        'contact': invoice['contact'],
        'kind': key == 'sales' ? 'Receivable' : 'Payable',
        'currency': currency,
        'foreignOutstanding': foreignOutstanding,
        'currentRate': rate,
        'baseCarrying': baseCarrying,
        'translatedBase': translated,
        'adjustment': adjustment,
        'date': invoice['date'],
      });
    }
  }
  rows.sort((a, b) {
    final type = '${a['kind']}'.compareTo('${b['kind']}');
    return type != 0 ? type : '${a['number']}'.compareTo('${b['number']}');
  });
  return rows;
}

/// Posts period-end unrealized FX valuation differences into A/R or A/P and
/// the FX gain/loss accounts, while keeping each invoice's original amounts.
ForeignRevaluationResult postForeignCurrencyRevaluation({
  required Map<String, dynamic> source,
  required DateTime asOf,
  required String actor,
}) {
  final date = DateTime(asOf.year, asOf.month, asOf.day);
  final rows = foreignCurrencyRevaluationRows(
    source,
    asOf: date,
  ).where((row) => _number(row['adjustment']).abs() >= 0.01).toList();
  final data = Map<String, dynamic>.from(jsonDecode(jsonEncode(source)) as Map);
  data.putIfAbsent('journals', () => <dynamic>[]);
  data.putIfAbsent('audit', () => <dynamic>[]);
  data.putIfAbsent('contacts', () => <dynamic>[]);
  final journals = data['journals'] as List;
  final dateKey = _date(date).replaceAll('-', '');
  final sameDayCount = journals
      .whereType<Map>()
      .where(
        (journal) =>
            journal['sourceType'] == 'fxRevaluation' &&
            '${journal['date'] ?? ''}'.startsWith(_date(date)),
      )
      .length;
  final reference = 'FXR-$dateKey-${sameDayCount + 1}';
  final entries = <Map<String, dynamic>>[];
  var totalAdjustment = 0.0;
  final contacts = (data['contacts'] as List).whereType<Map>();
  for (final row in rows) {
    final delta = _money(_number(row['adjustment']));
    final isReceivable = row['kind'] == 'Receivable';
    final invoiceKey = isReceivable ? 'sales' : 'purchases';
    final invoice = (data[invoiceKey] as List).whereType<Map>().firstWhere(
      (item) => '${item['id']}' == '${row['documentId']}',
    );
    _ensureNoLaterRevaluation(data, date, '${invoice['id']}');
    final contact = contacts
        .where((item) => '${item['id']}' == '${invoice['contactId']}')
        .firstOrNull;
    if (isReceivable) {
      if (delta > 0) {
        _entry(entries, 'Accounts receivable', delta, 0);
        _entry(entries, 'Foreign exchange gain', 0, delta);
      } else {
        _entry(entries, 'Foreign exchange loss', -delta, 0);
        _entry(entries, 'Accounts receivable', 0, -delta);
      }
      if (contact != null) {
        contact['balance'] = _money(_number(contact['balance']) + delta);
      }
    } else {
      if (delta > 0) {
        _entry(entries, 'Foreign exchange loss', delta, 0);
        _entry(entries, 'Accounts payable', 0, delta);
      } else {
        _entry(entries, 'Accounts payable', -delta, 0);
        _entry(entries, 'Foreign exchange gain', 0, -delta);
      }
      if (contact != null) {
        contact['balance'] = _money(_number(contact['balance']) - delta);
      }
    }
    invoice['fxUnrealizedAdjustment'] = _money(
      _number(invoice['fxUnrealizedAdjustment']) + delta,
    );
    final history = (invoice['fxAdjustmentHistory'] as List? ?? const [])
        .whereType<Map>()
        .map((item) => Map<String, dynamic>.from(item))
        .toList();
    history.add({
      'date': _date(date),
      'adjustment': delta,
      'type': 'revaluation',
      'reference': reference,
      'rate': row['currentRate'],
    });
    invoice['fxAdjustmentHistory'] = history;
    invoice['fxLastRevaluedRate'] = row['currentRate'];
    invoice['fxLastRevaluedDate'] = _date(date);
    _restateLaterFxEvents(
      data: data,
      invoice: invoice,
      isReceivable: isReceivable,
      revaluationDate: date,
      adjustment: delta,
      foreignOutstanding: _number(row['foreignOutstanding']),
    );
    totalAdjustment = _money(totalAdjustment + delta);
  }
  if (entries.isNotEmpty) {
    final timestamp = DateTime(
      date.year,
      date.month,
      date.day,
      23,
      59,
      59,
      999,
    ).toIso8601String();
    _insertJournalByDate(journals, {
      'id': reference,
      'reference': reference,
      'date': timestamp,
      'user': actor,
      'sourceType': 'fxRevaluation',
      'sourceId': reference,
      'documentIds': rows.map((row) => '${row['documentId']}').toList(),
      'entries': entries,
    });
    (data['audit'] as List).insert(0, {
      'action': 'Foreign balances revalued',
      'detail':
          '$reference · ${rows.length} open documents · ${_money(totalAdjustment)} net receivable/payable adjustment',
      'changes': <String>['Posted unrealized FX adjustments in base currency'],
      'at': timestamp,
      'user': actor,
    });
  }
  return ForeignRevaluationResult(
    data: data,
    reference: reference,
    rows: rows,
    totalAdjustment: totalAdjustment,
  );
}

class _PaidAmounts {
  const _PaidAmounts(this.base, this.foreign);

  final double base;
  final double foreign;
}

double _returnedAmountAsOf(
  Map<String, dynamic> data,
  Map invoice,
  DateTime day,
) {
  final matching = (data['returns'] as List? ?? const [])
      .whereType<Map>()
      .where(
        (row) =>
            '${row['originalId']}' == '${invoice['id']}' &&
            _onOrBefore(row['date'], day),
      );
  final throughDay = matching.fold<double>(
    0,
    (sum, row) => sum + _number(row['amount']),
  );
  final allReturns = (data['returns'] as List? ?? const [])
      .whereType<Map>()
      .where((row) => '${row['originalId']}' == '${invoice['id']}')
      .fold<double>(0, (sum, row) => sum + _number(row['amount']));
  _assertCurrentMatchesHistory(
    expected: _number(invoice['returnedAmount']),
    actual: allReturns,
    label: 'return history for ${invoice['number']}',
  );
  return _money(throughDay);
}

double _returnedForeignAsOf(
  Map<String, dynamic> data,
  Map invoice,
  String currency,
  DateTime day,
) {
  final allReturns = (data['returns'] as List? ?? const [])
      .whereType<Map>()
      .where((row) => '${row['originalId']}' == '${invoice['id']}');
  final allForeign = allReturns.fold<double>(
    0,
    (sum, row) => sum + _number(row['foreignAmount']),
  );
  _assertCurrentMatchesHistory(
    expected: _number(invoice['foreignReturnedAmount']),
    actual: allForeign,
    label: 'foreign return history for ${invoice['number']}',
  );
  final returns = allReturns.where((row) => _onOrBefore(row['date'], day));
  return roundForeignAmount(
    returns.fold<double>(0, (sum, row) => sum + _number(row['foreignAmount'])),
    currency,
  );
}

_PaidAmounts _paidAsOf(
  Map<String, dynamic> data,
  Map invoice,
  String invoiceCurrency,
  String base,
  DateTime day,
) {
  var throughBase = 0.0;
  var throughForeign = 0.0;
  var allBase = 0.0;
  var allForeign = 0.0;
  for (final payment in invoiceSettlementRecords(data)) {
    if (payment['legacyImported'] == true) continue;
    final allocations = (payment['allocations'] as List? ?? const [])
        .whereType<Map>()
        .where((row) => '${row['documentId']}' == '${invoice['id']}');
    final isSourcePayment =
        '${payment['sourceDocumentId'] ?? ''}' == '${invoice['id']}';
    for (final allocation in allocations) {
      final baseAmount = _number(allocation['amount']);
      var foreignAmount = _number(allocation['foreignAmount']);
      if (invoiceCurrency != base && foreignAmount == 0 && isSourcePayment) {
        foreignAmount = _number(payment['foreignAmount']);
      }
      allBase += baseAmount;
      allForeign += foreignAmount;
      if (_onOrBefore(allocation['allocatedAt'] ?? payment['date'], day)) {
        throughBase += baseAmount;
        throughForeign += foreignAmount;
      }
    }
  }
  _assertCurrentMatchesHistory(
    expected: _number(invoice['paid']),
    actual: allBase,
    label: 'payment history for ${invoice['number']}',
  );
  if (invoiceCurrency != base) {
    _assertCurrentMatchesHistory(
      expected: _number(invoice['foreignPaid']),
      actual: allForeign,
      label: 'foreign payment history for ${invoice['number']}',
    );
  }
  return _PaidAmounts(
    _money(throughBase),
    roundForeignAmount(throughForeign, invoiceCurrency),
  );
}

double _fxAdjustmentAsOf(Map invoice, DateTime day) {
  final history = (invoice['fxAdjustmentHistory'] as List? ?? const [])
      .whereType<Map>()
      .toList();
  final current = _number(invoice['fxUnrealizedAdjustment']);
  final lastDate = DateTime.tryParse('${invoice['fxLastRevaluedDate'] ?? ''}');
  if (history.isEmpty) {
    if (current != 0 && (lastDate == null || !_onOrBefore(lastDate, day))) {
      throw FormatException(
        'Cannot revalue ${invoice['number']} before its earlier FX adjustment history is available.',
      );
    }
    return current;
  }
  final allRecorded = history.fold<double>(
    0,
    (sum, row) => sum + _number(row['adjustment']),
  );
  final legacyOpening = _money(current - allRecorded);
  if (legacyOpening != 0 && (lastDate == null || !_onOrBefore(lastDate, day))) {
    throw FormatException(
      'Cannot revalue ${invoice['number']} before its earlier FX adjustment history is available.',
    );
  }
  final throughDay = history
      .where((row) => _onOrBefore(row['date'], day))
      .fold<double>(0, (sum, row) => sum + _number(row['adjustment']));
  return _money(
    throughDay +
        (lastDate == null || _onOrBefore(lastDate, day) ? legacyOpening : 0),
  );
}

void _ensureNoLaterRevaluation(
  Map<String, dynamic> data,
  DateTime day,
  String invoiceId,
) {
  for (final journal
      in (data['journals'] as List? ?? const []).whereType<Map>()) {
    if (journal['sourceType'] != 'fxRevaluation' ||
        !_isAfter(journal['date'], day)) {
      continue;
    }
    final documents = (journal['documentIds'] as List? ?? const [])
        .map((id) => '$id')
        .toSet();
    if (documents.isEmpty || documents.contains(invoiceId)) {
      throw FormatException(
        'Post foreign-currency revaluations in date order. A later revaluation already exists for this balance.',
      );
    }
  }
}

class _FxLaterEvent {
  const _FxLaterEvent({
    required this.date,
    required this.kind,
    required this.record,
    this.payment,
    this.allocation,
  });

  final DateTime date;
  final String kind;
  final Map record;
  final Map? payment;
  final Map? allocation;
}

void _restateLaterFxEvents({
  required Map<String, dynamic> data,
  required Map invoice,
  required bool isReceivable,
  required DateTime revaluationDate,
  required double adjustment,
  required double foreignOutstanding,
}) {
  if (adjustment == 0 || foreignOutstanding <= 0) return;
  final invoiceId = '${invoice['id']}';
  final events = <_FxLaterEvent>[];
  for (final payment in invoiceSettlementRecords(data)) {
    if (payment['legacyImported'] == true) continue;
    for (final allocation
        in (payment['allocations'] as List? ?? const []).whereType<Map>()) {
      if ('${allocation['documentId']}' != invoiceId) continue;
      final eventDate = DateTime.tryParse(
        '${allocation['allocatedAt'] ?? payment['date'] ?? ''}',
      );
      if (eventDate == null || !_isAfter(eventDate, revaluationDate)) continue;
      if (_number(allocation['foreignAmount']) <= 0) {
        throw FormatException(
          'Cannot restate ${invoice['number']} because a later settlement has no saved foreign allocation details.',
        );
      }
      events.add(
        _FxLaterEvent(
          date: eventDate,
          kind: 'payment',
          record: allocation,
          payment: payment,
          allocation: allocation,
        ),
      );
    }
  }
  for (final credit
      in (data['returns'] as List? ?? const []).whereType<Map>()) {
    if ('${credit['originalId']}' != invoiceId) continue;
    final eventDate = DateTime.tryParse('${credit['date'] ?? ''}');
    if (eventDate == null || !_isAfter(eventDate, revaluationDate)) continue;
    if (_number(credit['foreignAmount']) <= 0) {
      throw FormatException(
        'Cannot restate ${invoice['number']} because a later return has no saved foreign amount.',
      );
    }
    events.add(_FxLaterEvent(date: eventDate, kind: 'return', record: credit));
  }
  events.sort((a, b) => a.date.compareTo(b.date));

  var remainingUnits = foreignOutstanding;
  var remainingAdjustment = adjustment;
  for (final event in events) {
    if (remainingUnits <= 0 || remainingAdjustment == 0) break;
    final eventUnits = event.kind == 'payment'
        ? _number(event.allocation?['foreignAmount'])
        : _number(event.record['foreignAmount']);
    final appliedUnits = eventUnits < remainingUnits
        ? eventUnits
        : remainingUnits;
    if (appliedUnits <= 0) continue;
    final portion = appliedUnits >= remainingUnits
        ? remainingAdjustment
        : _money(remainingAdjustment * appliedUnits / remainingUnits);
    if (event.kind == 'payment') {
      _restatePaymentEvent(
        data: data,
        invoice: invoice,
        isReceivable: isReceivable,
        payment: event.payment!,
        allocation: event.allocation!,
        carryingAdjustment: portion,
      );
    } else {
      _restateReturnEvent(
        data: data,
        invoice: invoice,
        isReceivable: isReceivable,
        credit: event.record,
        carryingAdjustment: portion,
      );
    }
    remainingUnits = roundForeignAmount(
      (remainingUnits - appliedUnits).clamp(0, double.infinity).toDouble(),
      '${invoice['currency']}',
    );
    remainingAdjustment = _money(remainingAdjustment - portion);
  }
  final netBase = _money(
    _number(invoice['amount']) -
        _number(invoice['returnedAmount']) +
        _number(invoice['fxUnrealizedAdjustment']),
  ).clamp(0, double.infinity).toDouble();
  invoice['status'] = netBase == 0
      ? 'Returned'
      : _number(invoice['paid']) >= netBase
      ? 'Paid'
      : _number(invoice['paid']) > 0
      ? 'Partial'
      : 'Due';
}

void _restatePaymentEvent({
  required Map<String, dynamic> data,
  required Map invoice,
  required bool isReceivable,
  required Map payment,
  required Map allocation,
  required double carryingAdjustment,
}) {
  final direction = '${payment['type']}';
  if (direction != 'Received' && direction != 'Paid') {
    throw FormatException(
      'Cannot restate an unsupported payment type on ${invoice['number']}.',
    );
  }
  final paymentId = '${payment['id']}';
  final batchId = allocation['allocationBatchId']?.toString();
  final journal = (data['journals'] as List? ?? const [])
      .whereType<Map>()
      .where(
        (row) =>
            (payment['sourceType'] == 'returnCreditApplication'
                ? row['id'] == paymentId &&
                      row['sourceType'] == 'returnCreditApplication'
                : '${row['sourceId'] ?? ''}' == paymentId &&
                      row['sourceType'] ==
                          (batchId == null
                              ? 'payment'
                              : 'paymentAllocation')) &&
            (batchId == null || '${row['allocationBatchId'] ?? ''}' == batchId),
      )
      .firstOrNull;
  if (journal == null) {
    throw FormatException(
      'Cannot restate ${invoice['number']} because a later payment journal is missing.',
    );
  }
  final entries = (journal['entries'] as List? ?? const [])
      .whereType<Map>()
      .map((row) => Map<String, dynamic>.from(row))
      .toList();
  final account = isReceivable ? 'Accounts receivable' : 'Accounts payable';
  _adjustJournalAccount(
    entries,
    account: account,
    side: direction == 'Received' ? 'credit' : 'debit',
    amount: carryingAdjustment,
  );
  allocation['amount'] = _money(
    _number(allocation['amount']) + carryingAdjustment,
  );
  allocation['fxDifference'] = _money(
    _number(allocation['fxDifference']) +
        (direction == 'Received' ? -carryingAdjustment : carryingAdjustment),
  );
  final allocations = (payment['allocations'] as List? ?? const [])
      .whereType<Map>()
      .where(
        (row) =>
            batchId == null || '${row['allocationBatchId'] ?? ''}' == batchId,
      )
      .toList();
  final realized = allocations.fold<double>(
    0,
    (sum, row) => sum + _number(row['fxDifference']),
  );
  _replaceFxLines(entries, realized);
  journal['entries'] = entries;
  payment['realizedFxGain'] = _money(
    ((payment['allocations'] as List? ?? const []).whereType<Map>())
        .fold<double>(0, (sum, row) => sum + _number(row['fxDifference'])),
  );
  invoice['paid'] = _money(_number(invoice['paid']) + carryingAdjustment);
  final contact = (data['contacts'] as List? ?? const [])
      .whereType<Map>()
      .where((row) => '${row['id']}' == '${invoice['contactId']}')
      .firstOrNull;
  if (contact != null) {
    contact['balance'] = _money(
      _number(contact['balance']) +
          (isReceivable ? -carryingAdjustment : carryingAdjustment),
    );
  }
}

void _restateReturnEvent({
  required Map<String, dynamic> data,
  required Map invoice,
  required bool isReceivable,
  required Map credit,
  required double carryingAdjustment,
}) {
  final journal = (data['journals'] as List? ?? const [])
      .whereType<Map>()
      .where(
        (row) =>
            '${row['sourceId'] ?? ''}' == '${credit['id']}' &&
            row['sourceType'] ==
                (isReceivable ? 'saleReturn' : 'purchaseReturn'),
      )
      .firstOrNull;
  if (journal == null) {
    throw FormatException(
      'Cannot restate ${invoice['number']} because a later return journal is missing.',
    );
  }
  final entries = (journal['entries'] as List? ?? const [])
      .whereType<Map>()
      .map((row) => Map<String, dynamic>.from(row))
      .toList();
  _appendReturnFxReversal(entries, isReceivable, carryingAdjustment);
  journal['entries'] = entries;
  credit['fxUnrealizedUnwound'] = _money(
    _number(credit['fxUnrealizedUnwound']) + carryingAdjustment,
  );
  invoice['fxUnrealizedAdjustment'] = _money(
    _number(invoice['fxUnrealizedAdjustment']) - carryingAdjustment,
  );
  final history = (invoice['fxAdjustmentHistory'] as List? ?? const [])
      .whereType<Map>()
      .map((row) => Map<String, dynamic>.from(row))
      .toList();
  history.add({
    'date': credit['date'],
    'adjustment': -carryingAdjustment,
    'type': 'returnUnwind',
    'reference': credit['number'],
  });
  invoice['fxAdjustmentHistory'] = history;
  final contact = (data['contacts'] as List? ?? const [])
      .whereType<Map>()
      .where((row) => '${row['id']}' == '${invoice['contactId']}')
      .firstOrNull;
  if (contact != null) {
    contact['balance'] = _money(
      _number(contact['balance']) +
          (isReceivable ? -carryingAdjustment : carryingAdjustment),
    );
  }
}

void _adjustJournalAccount(
  List<Map<String, dynamic>> entries, {
  required String account,
  required String side,
  required double amount,
}) {
  var current = 0.0;
  for (final row in entries.where((row) => row['account'] == account)) {
    current += _number(row[side]);
  }
  final updated = _money(current + amount);
  if (updated < -0.01) {
    throw FormatException('Revaluation would make $account negative.');
  }
  entries.removeWhere((row) => row['account'] == account);
  if (updated > 0.005) {
    entries.add({
      'account': account,
      'debit': side == 'debit' ? updated : 0.0,
      'credit': side == 'credit' ? updated : 0.0,
    });
  }
}

void _replaceFxLines(List<Map<String, dynamic>> entries, double gain) {
  entries.removeWhere(
    (row) =>
        row['account'] == 'Foreign exchange gain' ||
        row['account'] == 'Foreign exchange loss',
  );
  if (gain > 0) {
    _entry(entries, 'Foreign exchange gain', 0, gain);
  } else if (gain < 0) {
    _entry(entries, 'Foreign exchange loss', -gain, 0);
  }
}

void _appendReturnFxReversal(
  List<Map<String, dynamic>> entries,
  bool isReceivable,
  double adjustment,
) {
  if (adjustment > 0) {
    if (isReceivable) {
      _entry(entries, 'Foreign exchange gain', adjustment, 0);
      _entry(entries, 'Accounts receivable', 0, adjustment);
    } else {
      _entry(entries, 'Accounts payable', adjustment, 0);
      _entry(entries, 'Foreign exchange loss', 0, adjustment);
    }
  } else if (adjustment < 0) {
    if (isReceivable) {
      _entry(entries, 'Accounts receivable', -adjustment, 0);
      _entry(entries, 'Foreign exchange loss', 0, -adjustment);
    } else {
      _entry(entries, 'Foreign exchange gain', -adjustment, 0);
      _entry(entries, 'Accounts payable', 0, -adjustment);
    }
  }
}

void _insertJournalByDate(List journals, Map<String, dynamic> journal) {
  final date = DateTime.tryParse('${journal['date'] ?? ''}');
  var index = 0;
  while (index < journals.length) {
    final existing = journals[index];
    final existingDate = existing is Map
        ? DateTime.tryParse('${existing['date'] ?? ''}')
        : null;
    if (date != null && existingDate != null && existingDate.isBefore(date)) {
      break;
    }
    index++;
  }
  journals.insert(index, journal);
}

void _assertCurrentMatchesHistory({
  required double expected,
  required double actual,
  required String label,
}) {
  if ((_money(expected - actual)).abs() > 0.01) {
    throw FormatException(
      'Cannot calculate a dated FX balance because the $label is incomplete.',
    );
  }
}

bool _onOrBefore(dynamic value, DateTime day) {
  final parsed = value is DateTime ? value : DateTime.tryParse('$value');
  if (parsed == null) return false;
  final parsedDay = DateTime(parsed.year, parsed.month, parsed.day);
  return !parsedDay.isAfter(day);
}

bool _isAfter(dynamic value, DateTime day) {
  final parsed = value is DateTime ? value : DateTime.tryParse('$value');
  if (parsed == null) return false;
  final parsedDay = DateTime(parsed.year, parsed.month, parsed.day);
  return parsedDay.isAfter(day);
}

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

double _number(dynamic value) =>
    value is num ? value.toDouble() : double.tryParse('$value') ?? 0;

double _money(double value) => (value * 100).roundToDouble() / 100;

String _date(DateTime value) =>
    '${value.year.toString().padLeft(4, '0')}-${value.month.toString().padLeft(2, '0')}-${value.day.toString().padLeft(2, '0')}';
