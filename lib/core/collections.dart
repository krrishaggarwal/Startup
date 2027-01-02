import 'dart:convert';

import 'audit_changes.dart';
import 'foreign_exchange.dart';

class CollectionInvoiceRow {
  const CollectionInvoiceRow({
    required this.invoiceId,
    required this.number,
    required this.customerId,
    required this.customer,
    required this.dueDate,
    required this.daysOverdue,
    required this.outstanding,
    required this.historyComplete,
  });
  final String invoiceId, number, customerId, customer;
  final DateTime dueDate;
  final int daysOverdue;
  final double? outstanding;
  final bool historyComplete;
  String get priority => daysOverdue > 30
      ? 'High'
      : daysOverdue > 0
      ? 'Medium'
      : 'Low';
}

class CollectionPromise {
  const CollectionPromise({
    required this.id,
    required this.invoiceId,
    required this.customerId,
    required this.dueDate,
    required this.amount,
    required this.amountRemaining,
    required this.unmetAtDue,
    required this.note,
  });
  final String id, invoiceId, customerId, note;
  final DateTime dueDate;
  final double amount, amountRemaining, unmetAtDue;
}

class CustomerCollectionReport {
  const CustomerCollectionReport({
    required this.rows,
    required this.totalOutstanding,
    required this.customerTotals,
    required this.ageing,
    required this.unallocatedAdvances,
    required this.upcomingPromises,
    required this.missedPromises,
    required this.warnings,
  });
  final List<CollectionInvoiceRow> rows;
  final double totalOutstanding;
  final Map<String, double> customerTotals, ageing, unallocatedAdvances;
  final List<CollectionPromise> upcomingPromises, missedPromises;
  final List<String> warnings;
  bool get historyComplete => warnings.isEmpty;
}

/// Reconstructs receivables from saved invoice totals and dated posted events.
/// An unknown historical amount is null; callers must not treat partial totals
/// as a complete accounting statement.
CustomerCollectionReport customerCollectionReport(
  Map<String, dynamic> data, {
  required DateTime asOf,
}) {
  final day = _day(asOf);
  final today = _day(DateTime.now());
  if (day.isAfter(today)) {
    throw const FormatException('Choose today or an earlier as-of date.');
  }
  final current = day == today;
  final customers = {
    for (final row
        in (data['contacts'] as List? ?? const []).whereType<Map>().where(
          (row) => row['type'] == 'Customer',
        ))
      '${row['id']}': '${row['name'] ?? ''}',
  };
  final events = _settlementEvents(data);
  final returns = (data['returns'] as List? ?? const [])
      .whereType<Map>()
      .where((row) => row['kind'] == 'sale' && row['legacyImported'] != true)
      .toList();
  final rows = <CollectionInvoiceRow>[];
  final warnings = <String>[];
  final ageing = {
    'notDue': 0.0,
    '1-30': 0.0,
    '31-60': 0.0,
    '61-90': 0.0,
    '90+': 0.0,
  };
  final customerTotals = <String, double>{};
  for (final invoice in (data['sales'] as List? ?? const []).whereType<Map>()) {
    if (invoice['legacyImported'] == true || invoice['isReturn'] == true) {
      continue;
    }
    final id = '${invoice['id'] ?? ''}';
    final contactId = '${invoice['contactId'] ?? ''}';
    if (!customers.containsKey(contactId)) continue;
    final issued = DateTime.tryParse('${invoice['date'] ?? ''}');
    if (issued == null) {
      warnings.add('Invoice ${invoice['number'] ?? id} has no usable date.');
      continue;
    }
    if (_day(issued).isAfter(day)) continue;
    final due = DateTime.tryParse('${invoice['dueDate'] ?? invoice['date']}');
    if (due == null) {
      warnings.add(
        'Invoice ${invoice['number'] ?? id} has no usable due date.',
      );
      continue;
    }
    final original = _n(invoice['amount']);
    final recordedPaid = _n(invoice['paid']);
    final recordedReturned = _n(invoice['returnedAmount']);
    final relevantPayments = events
        .where((event) => event.invoiceId == id)
        .toList();
    final relevantReturns = returns
        .where((returnRow) => returnRow['originalId'] == id)
        .toList();
    final complete =
        _close(
          recordedPaid,
          relevantPayments.fold<double>(0, (sum, e) => sum + e.amount),
        ) &&
        _close(
          recordedReturned,
          relevantReturns.fold<double>(0, (sum, e) => sum + _n(e['amount'])),
        ) &&
        relevantPayments.every((event) => event.date != null) &&
        relevantReturns.every(
          (row) => DateTime.tryParse('${row['date'] ?? ''}') != null,
        ) &&
        _n(invoice['fxUnrealizedAdjustment']) == 0 &&
        (invoice['fxAdjustmentHistory'] as List? ?? const []).isEmpty;
    if (!complete && !current) {
      warnings.add(
        'Invoice ${invoice['number'] ?? id} lacks complete dated settlement or FX history.',
      );
    }
    final paidAsOf = relevantPayments
        .where((e) => e.date != null && !_day(e.date!).isAfter(day))
        .fold<double>(0, (sum, e) => sum + e.amount);
    final returnedAsOf = relevantReturns
        .where((row) {
          final date = DateTime.tryParse('${row['date'] ?? ''}');
          return date != null && !_day(date).isAfter(day);
        })
        .fold<double>(0, (sum, row) => sum + _n(row['amount']));
    final outstanding = current
        ? baseInvoiceOutstanding(invoice)
        : complete
        ? _money(
            (original - paidAsOf - returnedAsOf)
                .clamp(0, double.infinity)
                .toDouble(),
          )
        : null;
    if (outstanding != null && outstanding <= 0) continue;
    final late = day.difference(_day(due)).inDays;
    rows.add(
      CollectionInvoiceRow(
        invoiceId: id,
        number: '${invoice['number'] ?? id}',
        customerId: contactId,
        customer: customers[contactId]!,
        dueDate: _day(due),
        daysOverdue: late > 0 ? late : 0,
        outstanding: outstanding,
        historyComplete: complete,
      ),
    );
    if (outstanding != null) {
      customerTotals[contactId] = _money(
        (customerTotals[contactId] ?? 0) + outstanding,
      );
      final bucket = late <= 0
          ? 'notDue'
          : late <= 30
          ? '1-30'
          : late <= 60
          ? '31-60'
          : late <= 90
          ? '61-90'
          : '90+';
      ageing[bucket] = _money(ageing[bucket]! + outstanding);
    }
  }
  rows.sort((a, b) {
    final late = b.daysOverdue.compareTo(a.daysOverdue);
    return late != 0
        ? late
        : (b.outstanding ?? 0).compareTo(a.outstanding ?? 0);
  });
  final advances = <String, double>{};
  for (final payment
      in (data['payments'] as List? ?? const []).whereType<Map>()) {
    if (payment['type'] != 'Received' || payment['legacyImported'] == true) {
      continue;
    }
    final contactId = '${payment['contactId'] ?? ''}';
    if (!customers.containsKey(contactId)) continue;
    final date = DateTime.tryParse('${payment['date'] ?? ''}');
    if (date == null || _day(date).isAfter(day)) continue;
    if (!current &&
        '${payment['currency'] ?? baseCurrencyCode(data)}'.toUpperCase() !=
            baseCurrencyCode(data)) {
      warnings.add(
        'A historical foreign advance for ${customers[contactId]} cannot be reconstructed from current base carrying value.',
      );
      continue;
    }
    final allocations = events
        .where(
          (e) =>
              e.sourceId == '${payment['id']}' &&
              e.date != null &&
              !_day(e.date!).isAfter(day),
        )
        .fold<double>(0, (sum, e) => sum + e.amount);
    final available = current
        ? _n(payment['unallocated'])
        : _money(
            (_n(payment['amount']) - allocations)
                .clamp(0, double.infinity)
                .toDouble(),
          );
    if (available > 0) {
      advances[contactId] = _money((advances[contactId] ?? 0) + available);
    }
  }
  for (final returned in returns) {
    final contactId = '${returned['contactId'] ?? ''}';
    if (!customers.containsKey(contactId)) continue;
    final returnId = '${returned['id'] ?? ''}';
    var credit = 0.0;
    for (final journal
        in (data['journals'] as List? ?? const []).whereType<Map>()) {
      if (journal['sourceId'] != returnId ||
          !const {
            'saleReturn',
            'returnCreditApplication',
            'returnCreditRefund',
          }.contains(journal['sourceType'])) {
        continue;
      }
      final date = DateTime.tryParse('${journal['date'] ?? ''}');
      if (date == null) {
        warnings.add('Return credit $returnId has an undated journal.');
        continue;
      }
      if (_day(date).isAfter(day)) continue;
      for (final entry
          in (journal['entries'] as List? ?? const []).whereType<Map>()) {
        if (entry['account'] == 'Customer advances') {
          credit += _n(entry['credit']) - _n(entry['debit']);
        }
      }
    }
    if (credit < -0.009) {
      warnings.add('Return credit $returnId needs ledger review.');
    } else if (credit > 0) {
      advances[contactId] = _money((advances[contactId] ?? 0) + credit);
    }
  }
  final upcoming = <CollectionPromise>[];
  final missed = <CollectionPromise>[];
  for (final promise
      in (data['collectionPromises'] as List? ?? const []).whereType<Map>()) {
    final made = DateTime.tryParse('${promise['at'] ?? ''}');
    final due = DateTime.tryParse('${promise['dueDate'] ?? ''}');
    final superseded = DateTime.tryParse('${promise['supersededAt'] ?? ''}');
    if (made == null ||
        due == null ||
        _day(made).isAfter(day) ||
        (superseded != null && !_day(superseded).isAfter(day))) {
      continue;
    }
    final id = '${promise['invoiceId'] ?? ''}';
    final invoice = (data['sales'] as List? ?? const [])
        .whereType<Map>()
        .where((row) => row['id'] == id)
        .firstOrNull;
    if (invoice == null) continue;
    final invoiceEvents = events.where((e) => e.invoiceId == id).toList();
    if (!_close(
          _n(invoice['paid']),
          invoiceEvents.fold<double>(0, (sum, e) => sum + e.amount),
        ) ||
        invoiceEvents.any((e) => e.date == null)) {
      warnings.add(
        'Promise ${promise['id']} cannot be evaluated without dated settlements.',
      );
      continue;
    }
    final afterPromise = events
        .where(
          (e) =>
              e.invoiceId == id &&
              e.date != null &&
              e.date!.isAfter(made) &&
              !_day(e.date!).isAfter(day) &&
              !_day(e.date!).isAfter(_day(due)),
        )
        .fold<double>(0, (sum, e) => sum + e.amount);
    final balance =
        rows.where((r) => r.invoiceId == id).firstOrNull?.outstanding ?? 0.0;
    final pastDue = _day(due).isBefore(day);
    final paidByDue = invoiceEvents
        .where((e) => e.date != null && !_day(e.date!).isAfter(_day(due)))
        .fold<double>(0, (sum, e) => sum + e.amount);
    final returnsByDue = returns
        .where(
          (row) =>
              row['originalId'] == id &&
              DateTime.tryParse('${row['date'] ?? ''}') != null &&
              !_day(DateTime.parse('${row['date']}')).isAfter(_day(due)),
        )
        .fold<double>(0, (sum, row) => sum + _n(row['amount']));
    final openAtDue = _money(
      (_n(invoice['amount']) - paidByDue - returnsByDue)
          .clamp(0, double.infinity)
          .toDouble(),
    );
    final unmetAtDue = _money(
      (_n(promise['amount']) - afterPromise).clamp(0, openAtDue).toDouble(),
    );
    final paidLate = invoiceEvents
        .where(
          (e) =>
              e.date != null &&
              _day(e.date!).isAfter(_day(due)) &&
              !_day(e.date!).isAfter(day),
        )
        .fold<double>(0, (sum, e) => sum + e.amount);
    final remaining = pastDue
        ? _money((unmetAtDue - paidLate).clamp(0, balance).toDouble())
        : _money(
            (_n(promise['amount']) - afterPromise).clamp(0, balance).toDouble(),
          );
    if (pastDue ? unmetAtDue <= 0 : remaining <= 0) continue;
    final item = CollectionPromise(
      id: '${promise['id']}',
      invoiceId: id,
      customerId: '${promise['customerId']}',
      dueDate: _day(due),
      amount: _n(promise['amount']),
      amountRemaining: remaining,
      unmetAtDue: pastDue ? unmetAtDue : 0,
      note: '${promise['note'] ?? ''}',
    );
    (pastDue ? missed : upcoming).add(item);
  }
  if (current) {
    for (final contact
        in (data['contacts'] as List? ?? const []).whereType<Map>().where(
          (row) => row['type'] == 'Customer',
        )) {
      final id = '${contact['id'] ?? ''}';
      final billNet = (customerTotals[id] ?? 0) - (advances[id] ?? 0);
      if (!_close(_n(contact['balance']), billNet)) {
        warnings.add(
          'Customer ${contact['name'] ?? id} contact balance is not fully represented by saved invoice and unapplied-credit detail. Review opening, interest, FX or historical records.',
        );
      }
    }
  }
  return CustomerCollectionReport(
    rows: rows,
    totalOutstanding: _money(
      customerTotals.values.fold<double>(0, (a, b) => a + b),
    ),
    customerTotals: customerTotals,
    ageing: ageing,
    unallocatedAdvances: advances,
    upcomingPromises: upcoming,
    missedPromises: missed,
    warnings: warnings,
  );
}

Map<String, dynamic> recordPaymentPromise(
  Map<String, dynamic> source, {
  required String id,
  required String invoiceId,
  required num amount,
  required String dueDate,
  required String note,
  required String actor,
  required DateTime at,
}) {
  if (id.trim().isEmpty || !amount.isFinite || amount <= 0) {
    throw const FormatException('Enter a positive payment promise.');
  }
  final due = _strictDate(dueDate);
  if (due.isBefore(_day(at))) {
    throw const FormatException(
      'Promise date cannot precede its recording date.',
    );
  }
  final invoices = (source['sales'] as List? ?? const [])
      .whereType<Map>()
      .where(
        (row) =>
            row['id'] == invoiceId &&
            row['legacyImported'] != true &&
            row['isReturn'] != true,
      )
      .toList();
  if (invoices.length != 1) {
    throw const FormatException('Choose a saved customer invoice.');
  }
  final invoice = invoices.single;
  if (baseInvoiceOutstanding(invoice) + 0.009 < amount) {
    throw const FormatException('Promise exceeds the open invoice amount.');
  }
  final previous = (source['collectionPromises'] as List? ?? const [])
      .whereType<Map>()
      .toList();
  if (previous.any(
    (row) =>
        row['id'] == id ||
        (row['invoiceId'] == invoiceId &&
            row['dueDate'] == dueDate &&
            _close(_n(row['amount']), amount.toDouble()) &&
            row['supersededAt'] == null),
  )) {
    throw const FormatException('This payment promise is already recorded.');
  }
  final data = (jsonDecode(jsonEncode(source)) as Map).cast<String, dynamic>();
  final promises =
      data.putIfAbsent('collectionPromises', () => <dynamic>[]) as List;
  for (final row in promises.whereType<Map>()) {
    if (row['invoiceId'] == invoiceId && row['supersededAt'] == null) {
      row['supersededAt'] = at.toIso8601String();
    }
  }
  promises.insert(0, {
    'id': id,
    'invoiceId': invoiceId,
    'customerId': invoice['contactId'],
    'amount': _money(amount.toDouble()),
    'dueDate': dueDate,
    'note': note.trim(),
    'at': at.toIso8601String(),
    'user': actor,
  });
  (data.putIfAbsent('audit', () => <dynamic>[]) as List).insert(0, {
    'action': 'Payment promise recorded',
    'detail': '${invoice['number'] ?? invoiceId}',
    'changes': summarizeAuditChanges(source, data),
    'at': at.toIso8601String(),
    'user': actor,
  });
  return data;
}

class _SettlementEvent {
  const _SettlementEvent(this.invoiceId, this.sourceId, this.amount, this.date);
  final String invoiceId, sourceId;
  final double amount;
  final DateTime? date;
}

List<_SettlementEvent> _settlementEvents(Map<String, dynamic> data) {
  final batches = {
    for (final journal
        in (data['journals'] as List? ?? const []).whereType<Map>())
      if (journal['id'] != null)
        '${journal['id']}': DateTime.tryParse('${journal['date'] ?? ''}'),
  };
  final events = <_SettlementEvent>[];
  for (final record in invoiceSettlementRecords(data)) {
    if (record['legacyImported'] == true || record['type'] != 'Received') {
      continue;
    }
    final sourceId = '${record['id'] ?? ''}';
    final originalDate = DateTime.tryParse('${record['date'] ?? ''}');
    for (final row
        in (record['allocations'] as List? ?? const []).whereType<Map>()) {
      final amount = _n(row['amount']);
      if (amount <= 0 || !amount.isFinite) continue;
      final batchId = '${row['allocationBatchId'] ?? ''}';
      final date = batchId.isEmpty ? originalDate : batches[batchId];
      events.add(
        _SettlementEvent('${row['documentId'] ?? ''}', sourceId, amount, date),
      );
    }
  }
  return events;
}

DateTime _strictDate(String text) {
  if (!RegExp(r'^\d{4}-\d{2}-\d{2}$').hasMatch(text)) {
    throw const FormatException('Use a YYYY-MM-DD date.');
  }
  final date = DateTime.tryParse(text);
  if (date == null ||
      '${date.year.toString().padLeft(4, '0')}-${date.month.toString().padLeft(2, '0')}-${date.day.toString().padLeft(2, '0')}' !=
          text) {
    throw const FormatException('Enter a valid date.');
  }
  return date;
}

DateTime _day(DateTime date) => DateTime(date.year, date.month, date.day);
double _n(Object? value) =>
    value is num ? value.toDouble() : double.tryParse('$value') ?? 0;
double _money(double value) => (value * 100).roundToDouble() / 100;
bool _close(double a, double b) => (a - b).abs() < 0.01;
