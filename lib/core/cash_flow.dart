/// Produces a cash forecast from the last three closed months and open invoice
/// balances assigned by their recorded due dates. Due-date estimates are not
/// guarantees that a customer will pay or a supplier will be paid on time.
Map<String, dynamic> cashFlowForecast(
  Map<String, dynamic> data, {
  DateTime? now,
}) {
  final today = now ?? DateTime.now();
  final history = <String, Map<String, double>>{};
  String monthKey(DateTime date) =>
      '${date.year}-${date.month.toString().padLeft(2, '0')}';
  for (var offset = 1; offset <= 3; offset++) {
    final month = DateTime(today.year, today.month - offset, 1);
    history[monthKey(month)] = {'received': 0, 'paid': 0, 'expenses': 0};
  }
  var activityCount = 0;
  for (final payment in (data['payments'] as List? ?? const []).cast<Map>()) {
    if (payment['legacyImported'] == true) continue;
    final date = DateTime.tryParse('${payment['date'] ?? ''}');
    final values = date == null ? null : history[monthKey(date)];
    if (values == null) continue;
    final amount = _number(payment['amount']);
    if (payment['type'] == 'Received') {
      values['received'] = values['received']! + amount;
      if (amount > 0) activityCount++;
    } else if (payment['type'] == 'Paid') {
      values['paid'] = values['paid']! + amount;
      if (amount > 0) activityCount++;
    }
  }
  for (final expense in (data['expenses'] as List? ?? const []).cast<Map>()) {
    if (expense['legacyImported'] == true) continue;
    final date = DateTime.tryParse('${expense['date'] ?? ''}');
    final values = date == null ? null : history[monthKey(date)];
    if (values != null) {
      values['expenses'] = values['expenses']! + _number(expense['amount']);
      if (_number(expense['amount']) > 0) activityCount++;
    }
  }

  final months = history.entries.toList()
    ..sort((a, b) => a.key.compareTo(b.key));
  final averageMonthlyNet = months.isEmpty
      ? 0.0
      : months.fold<double>(
              0,
              (sum, entry) =>
                  sum +
                  entry.value['received']! -
                  entry.value['paid']! -
                  entry.value['expenses']!,
            ) /
            months.length;
  final dueInflows = List<double>.filled(3, 0);
  final dueOutflows = List<double>.filled(3, 0);
  var openReceivablesIncluded = 0.0;
  var openPayablesIncluded = 0.0;

  void addOpenDocuments({
    required String collection,
    required List<double> monthlyTotals,
    required bool isReceivable,
  }) {
    for (final document
        in (data[collection] as List? ?? const []).whereType<Map>()) {
      if (document['legacyImported'] == true || document['isReturn'] == true) {
        continue;
      }
      final amount = _money(
        _number(document['amount']) -
            _number(document['returnedAmount']) -
            _number(document['paid']),
      );
      if (amount <= 0) continue;
      final dueDate = DateTime.tryParse('${document['dueDate'] ?? ''}');
      if (dueDate == null) continue;
      final firstForecastMonth = DateTime(today.year, today.month + 1);
      final documentMonth = DateTime(dueDate.year, dueDate.month);
      final offset = documentMonth.isBefore(firstForecastMonth)
          ? 0
          : (documentMonth.year - firstForecastMonth.year) * 12 +
                documentMonth.month -
                firstForecastMonth.month;
      if (offset < 0 || offset >= monthlyTotals.length) continue;
      monthlyTotals[offset] += amount;
      if (isReceivable) {
        openReceivablesIncluded += amount;
      } else {
        openPayablesIncluded += amount;
      }
    }
  }

  addOpenDocuments(
    collection: 'sales',
    monthlyTotals: dueInflows,
    isReceivable: true,
  );
  addOpenDocuments(
    collection: 'purchases',
    monthlyTotals: dueOutflows,
    isReceivable: false,
  );
  var cashBalance = 0.0;
  for (final journal
      in (data['journals'] as List? ?? const [])
          .where((journal) => journal['legacyImported'] != true)
          .cast<Map>()) {
    for (final entry in (journal['entries'] as List? ?? const []).cast<Map>()) {
      if (entry['account'] == 'Cash' || entry['account'] == 'Bank') {
        cashBalance += _number(entry['debit']) - _number(entry['credit']);
      }
    }
  }
  final currentRecordedCash = cashBalance;
  final forecast = <Map<String, dynamic>>[];
  if (activityCount > 0 ||
      openReceivablesIncluded > 0 ||
      openPayablesIncluded > 0) {
    for (var offset = 1; offset <= 3; offset++) {
      final month = DateTime(today.year, today.month + offset, 1);
      final dueReceipts = dueInflows[offset - 1];
      final duePayments = dueOutflows[offset - 1];
      final projectedNet = averageMonthlyNet + dueReceipts - duePayments;
      cashBalance += projectedNet;
      forecast.add({
        'month': monthKey(month),
        'historicalRunRate': averageMonthlyNet,
        'expectedReceiptsByDueDate': dueReceipts,
        'expectedSupplierPaymentsByDueDate': duePayments,
        'projectedNet': projectedNet,
        'projectedEndingCash': cashBalance,
      });
    }
  }
  return {
    'forecastAvailable':
        activityCount > 0 ||
        openReceivablesIncluded > 0 ||
        openPayablesIncluded > 0,
    'basisMonths': months.map((entry) => entry.key).toList(),
    'averageMonthlyNet': averageMonthlyNet,
    'currentRecordedCash': currentRecordedCash,
    'openReceivablesIncluded': openReceivablesIncluded,
    'openPayablesIncluded': openPayablesIncluded,
    'forecast': forecast,
  };
}

double _money(double amount) => (amount * 100).roundToDouble() / 100;

double _number(dynamic value) => value is num
    ? value.toDouble()
    : double.tryParse('${value ?? ''}'.replaceAll(',', '').trim()) ?? 0;
