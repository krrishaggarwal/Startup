import 'accounting.dart';

Map<String, dynamic> buildBudget({
  required Map data,
  required String name,
  required String account,
  required DateTime periodStart,
  required DateTime periodEnd,
  required double amount,
  String? costCenterId,
  String? id,
  String? excludeId,
}) {
  final cleanName = name.trim();
  if (cleanName.isEmpty) {
    throw const FormatException('Enter a budget name.');
  }
  if (periodEnd.isBefore(
    DateTime(periodStart.year, periodStart.month, periodStart.day),
  )) {
    throw const FormatException(
      'Budget end date cannot be before its start date.',
    );
  }
  if (!amount.isFinite || amount <= 0) {
    throw const FormatException('Enter a budget amount greater than zero.');
  }
  final cleanAccount = account.trim();
  final accountType = chartOfAccounts(data)[cleanAccount];
  if (accountType != 'Income' && accountType != 'Expense') {
    throw const FormatException(
      'Budgets can be set for income or expense accounts.',
    );
  }
  final cleanCenterId = (costCenterId ?? '').trim();
  if (cleanCenterId.isNotEmpty && !_isActiveCostCenter(data, cleanCenterId)) {
    throw const FormatException('Choose an active cost centre or all centres.');
  }
  final existingBudgets = (data['budgets'] as List? ?? const [])
      .whereType<Map>();
  final duplicate = existingBudgets.any((budget) {
    if (excludeId != null && '${budget['id'] ?? ''}' == excludeId) {
      return false;
    }
    return '${budget['name'] ?? ''}'.trim().toLowerCase() ==
            cleanName.toLowerCase() &&
        '${budget['account'] ?? ''}' == cleanAccount &&
        '${budget['costCenterId'] ?? ''}' == cleanCenterId &&
        _day(budget['periodStart']) == _day(periodStart) &&
        _day(budget['periodEnd']) == _day(periodEnd);
  });
  if (duplicate) {
    throw const FormatException(
      'A budget with the same name, account, centre, and dates already exists.',
    );
  }
  final roundedAmount = _money(amount);
  if (roundedAmount <= 0) {
    throw const FormatException('Budget amount must be at least one paisa.');
  }
  return {
    'id': id ?? '',
    'name': cleanName,
    'account': cleanAccount,
    'accountType': accountType,
    'periodStart': _dateOnly(periodStart),
    'periodEnd': _dateOnly(periodEnd),
    'amount': roundedAmount,
    if (cleanCenterId.isNotEmpty) 'costCenterId': cleanCenterId,
    'active': true,
  };
}

/// Compares actual posted income or expenses to the elapsed share of each
/// active budget. The straight-line phasing rule is explicit in the report.
List<Map<String, dynamic>> budgetVarianceReport(
  Map data, {
  required DateTime asOf,
}) {
  final chart = chartOfAccounts(data);
  final centres = {
    for (final centre
        in (data['costCenters'] as List? ?? const []).whereType<Map>())
      '${centre['id'] ?? ''}': centre,
  };
  final throughDay = DateTime(asOf.year, asOf.month, asOf.day);
  final rows = <Map<String, dynamic>>[];
  for (final budget
      in (data['budgets'] as List? ?? const []).whereType<Map>().where(
        (budget) => budget['active'] != false,
      )) {
    final account = '${budget['account'] ?? ''}'.trim();
    final accountType = chart[account];
    if (accountType != 'Income' && accountType != 'Expense') continue;
    final start = _readDate(budget['periodStart']);
    final end = _readDate(budget['periodEnd']);
    final budgetAmount = _number(budget['amount']);
    if (start == null ||
        end == null ||
        !budgetAmount.isFinite ||
        budgetAmount <= 0) {
      continue;
    }
    final centerId = '${budget['costCenterId'] ?? ''}';
    final center = centerId.isEmpty ? null : centres[centerId];
    if (centerId.isNotEmpty && center == null) {
      rows.add({
        'id': budget['id'],
        'name': budget['name'],
        'account': account,
        'accountType': accountType,
        'periodStart': _dateOnly(start),
        'periodEnd': _dateOnly(end),
        'costCenterId': centerId,
        'costCenter': 'Unavailable centre ($centerId)',
        'budget': _money(budgetAmount),
        'plannedToDate': 0.0,
        'actualToDate': 0.0,
        'remainingForPeriod': _money(budgetAmount),
        'favorableVariance': 0.0,
        'status': 'Needs review',
      });
      continue;
    }
    var actual = 0.0;
    final actualThrough = throughDay.isAfter(end) ? end : throughDay;
    if (!throughDay.isBefore(start)) {
      for (final journal
          in (data['journals'] as List? ?? const []).whereType<Map>().where(
            (journal) => journal['legacyImported'] != true,
          )) {
        final date = _readDate(journal['date']);
        if (date == null ||
            date.isBefore(start) ||
            date.isAfter(_endOfDay(actualThrough))) {
          continue;
        }
        for (final entry
            in (journal['entries'] as List? ?? const []).whereType<Map>()) {
          if ('${entry['account'] ?? ''}'.trim() != account) continue;
          final debit = _number(entry['debit']);
          final credit = _number(entry['credit']);
          if (!debit.isFinite || !credit.isFinite) continue;
          if (center == null) {
            actual += accountType == 'Income' ? credit - debit : debit - credit;
          } else {
            for (final allocation
                in (entry['costAllocations'] as List? ?? const [])
                    .whereType<Map>()
                    .where(
                      (allocation) => '${allocation['centerId']}' == centerId,
                    )) {
              final allocated = _number(allocation['amount']);
              if (!allocated.isFinite || allocated < 0) continue;
              actual += accountType == 'Income'
                  ? (credit > 0 ? allocated : -allocated)
                  : (debit > 0 ? allocated : -allocated);
            }
          }
        }
      }
    }
    actual = _money(actual);
    final totalDays = end.difference(start).inDays + 1;
    final elapsedDays = throughDay.isBefore(start)
        ? 0
        : (actualThrough.difference(start).inDays + 1).clamp(0, totalDays);
    final plannedToDate = totalDays > 0
        ? _money(budgetAmount * elapsedDays / totalDays)
        : budgetAmount;
    final favorableVariance = _money(
      accountType == 'Income' ? actual - plannedToDate : plannedToDate - actual,
    );
    final isClosed = throughDay.isAfter(end);
    final status = throughDay.isBefore(start)
        ? 'Not started'
        : isClosed
        ? favorableVariance.abs() <= 0.005
              ? 'Closed · on budget'
              : favorableVariance < 0
              ? (accountType == 'Income'
                    ? 'Closed · below target'
                    : 'Closed · over budget')
              : (accountType == 'Income'
                    ? 'Closed · above target'
                    : 'Closed · under budget')
        : favorableVariance < -0.005
        ? (accountType == 'Income' ? 'Below plan' : 'Over budget')
        : favorableVariance > 0.005 && accountType == 'Income'
        ? 'Ahead of plan'
        : 'Within plan';
    rows.add({
      'id': budget['id'],
      'name': budget['name'],
      'account': account,
      'accountType': accountType,
      'periodStart': _dateOnly(start),
      'periodEnd': _dateOnly(end),
      'costCenterId': centerId,
      'costCenter': center == null ? 'All centres' : '${center['name'] ?? ''}',
      'budget': _money(budgetAmount),
      'plannedToDate': plannedToDate,
      'actualToDate': actual,
      'remainingForPeriod': _money(budgetAmount - actual),
      'favorableVariance': favorableVariance,
      'status': status,
    });
  }
  rows.sort((a, b) {
    final byStart = '${a['periodStart']}'.compareTo('${b['periodStart']}');
    return byStart != 0 ? byStart : '${a['name']}'.compareTo('${b['name']}');
  });
  return rows;
}

bool _isActiveCostCenter(Map data, String id) {
  final categories = (data['costCategories'] as List? ?? const [])
      .whereType<Map>()
      .where((category) => category['active'] != false)
      .map((category) => '${category['id']}')
      .toSet();
  return (data['costCenters'] as List? ?? const []).whereType<Map>().any(
    (centre) =>
        '${centre['id']}' == id &&
        centre['active'] != false &&
        categories.contains('${centre['categoryId']}'),
  );
}

String _dateOnly(DateTime value) =>
    '${value.year.toString().padLeft(4, '0')}-${value.month.toString().padLeft(2, '0')}-${value.day.toString().padLeft(2, '0')}';
String? _day(dynamic value) {
  final date = _readDate(value);
  return date == null ? null : _dateOnly(date);
}

DateTime? _readDate(dynamic value) {
  final parsed = DateTime.tryParse('${value ?? ''}');
  return parsed == null
      ? null
      : DateTime(parsed.year, parsed.month, parsed.day);
}

DateTime _endOfDay(DateTime value) =>
    DateTime(value.year, value.month, value.day, 23, 59, 59, 999);
double _number(dynamic value) =>
    value is num ? value.toDouble() : double.tryParse('$value') ?? 0;
double _money(double value) => (value * 100).roundToDouble() / 100;
