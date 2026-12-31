import 'accounting.dart';
import 'transaction_posting_integrity.dart';

/// Returns debit-positive balances for each account through [asOf].
Map<String, double> accountBalancesAsOf(Map data, {DateTime? asOf}) {
  final balances = <String, double>{};
  for (final account in chartOfAccounts(data).keys) {
    balances[account] = 0;
  }
  for (final journal
      in (data['journals'] as List? ?? const [])
          .where((journal) => journal['legacyImported'] != true)
          .cast<Map>()) {
    final date = _date(journal['date']);
    if (date == null || (asOf != null && date.isAfter(_endOfDay(asOf)))) {
      continue;
    }
    for (final entry in (journal['entries'] as List? ?? const []).cast<Map>()) {
      final account = '${entry['account'] ?? ''}'.trim();
      if (account.isEmpty) continue;
      balances[account] =
          (balances[account] ?? 0) +
          _money(_number(entry['debit']) - _number(entry['credit']));
    }
  }
  return balances;
}

/// Calculates a debit-positive trial balance and identifies journals that do
/// not balance. Historical Tally journal summaries are excluded because they
/// are retained as source history rather than posted accounting activity.
Map<String, dynamic> trialBalanceReport(Map data, {DateTime? through}) {
  final balances = <String, double>{};
  final warnings = <Map<String, dynamic>>[];
  for (final journal
      in (data['journals'] as List? ?? const [])
          .where((journal) => journal['legacyImported'] != true)
          .cast<Map>()) {
    final date = _date(journal['date']);
    if (date == null || (through != null && date.isAfter(_endOfDay(through)))) {
      continue;
    }
    var debits = 0.0;
    var credits = 0.0;
    final entries = (journal['entries'] as List? ?? const []).whereType<Map>();
    for (final entry in entries) {
      final account = '${entry['account'] ?? ''}'.trim();
      final debit = _number(entry['debit']);
      final credit = _number(entry['credit']);
      if (account.isEmpty ||
          !debit.isFinite ||
          !credit.isFinite ||
          debit < 0 ||
          credit < 0 ||
          (debit > 0 && credit > 0)) {
        warnings.add({
          'date': date.toIso8601String(),
          'reference': '${journal['reference'] ?? journal['id'] ?? 'Journal'}',
          'difference': double.nan,
          'reason': 'Invalid journal line',
        });
        continue;
      }
      final roundedDebit = _money(debit);
      final roundedCredit = _money(credit);
      debits += roundedDebit;
      credits += roundedCredit;
      balances[account] =
          (balances[account] ?? 0) + roundedDebit - roundedCredit;
    }
    final difference = _money(debits - credits);
    if (difference.abs() > 0.009) {
      warnings.add({
        'date': date.toIso8601String(),
        'reference': '${journal['reference'] ?? journal['id'] ?? 'Journal'}',
        'difference': difference,
        'reason': 'Debits and credits do not balance',
      });
    }
  }
  final chart = chartOfAccounts(data);
  for (final account in chart.keys) {
    balances.putIfAbsent(account, () => 0);
  }
  final accounts = balances.keys.toList()..sort();
  final debitTotal = _money(
    balances.values
        .where((balance) => balance > 0)
        .fold<double>(0, (sum, balance) => sum + balance),
  );
  final creditTotal = _money(
    balances.values
        .where((balance) => balance < 0)
        .fold<double>(0, (sum, balance) => sum - balance),
  );
  return {
    'through': through == null ? null : _day(through),
    'accounts': [
      for (final account in accounts)
        {
          'account': account,
          'type': chart[account] ?? 'Unclassified',
          'debitBalance': _money(
            (balances[account] ?? 0).clamp(0, double.infinity),
          ),
          'creditBalance': _money(
            (-(balances[account] ?? 0)).clamp(0, double.infinity),
          ),
        },
    ],
    'debitTotal': debitTotal,
    'creditTotal': creditTotal,
    'difference': _money(debitTotal - creditTotal),
    'warnings': warnings,
  };
}

/// Reviews posted journals and the balance sheet for common data-quality
/// problems before a user relies on the resulting statements.
Map<String, dynamic> accountingIntegrityReport(Map data, {DateTime? through}) {
  final cutoff = through ?? DateTime.now();
  final trial = trialBalanceReport(data, through: cutoff);
  final warnings = <Map<String, dynamic>>[
    for (final warning in (trial['warnings'] as List).whereType<Map>())
      Map<String, dynamic>.from(warning),
  ];
  final transactionPostings = transactionPostingIntegrityReport(
    data,
    through: cutoff,
  );
  warnings.addAll(
    (transactionPostings['warnings'] as List).whereType<Map>().map(
      Map<String, dynamic>.from,
    ),
  );
  final seenIds = <String>{};
  final journals = (data['journals'] as List? ?? const [])
      .whereType<Map>()
      .where((journal) => journal['legacyImported'] != true);
  for (final journal in journals) {
    final id = '${journal['id'] ?? ''}'.trim();
    final reference =
        '${journal['reference'] ?? (id.isEmpty ? 'Journal' : id)}';
    final date = _date(journal['date']);
    if (id.isNotEmpty && !seenIds.add(id)) {
      warnings.add({
        'date': journal['date'] ?? '',
        'reference': reference,
        'reason': 'Duplicate journal ID',
      });
    }
    if (date == null) {
      warnings.add({
        'date': journal['date'] ?? '',
        'reference': reference,
        'reason': 'Missing or invalid journal date',
      });
      continue;
    }
    if (date.isAfter(_endOfDay(cutoff))) continue;
    final entries = (journal['entries'] as List? ?? const [])
        .whereType<Map>()
        .toList();
    if (entries.length < 2) {
      warnings.add({
        'date': date.toIso8601String(),
        'reference': reference,
        'reason': 'Journal has fewer than two account lines',
      });
    }
    for (final entry in entries) {
      final account = '${entry['account'] ?? ''}'.trim();
      final debit = _strictNumber(entry['debit']);
      final credit = _strictNumber(entry['credit']);
      if (account.isEmpty || debit == null || credit == null) {
        warnings.add({
          'date': date.toIso8601String(),
          'reference': reference,
          'reason': account.isEmpty
              ? 'Journal line has no account'
              : 'Journal line has a missing or invalid amount',
        });
      } else if (debit < 0 || credit < 0 || (debit > 0 && credit > 0)) {
        warnings.add({
          'date': date.toIso8601String(),
          'reference': reference,
          'reason': 'Journal line has invalid debit/credit values',
        });
      }
    }
  }

  final statement = balanceSheet(data, asOf: cutoff);
  final balanceDifference = _number(statement['difference']);
  if (balanceDifference.abs() > 0.009) {
    warnings.add({
      'date': _day(cutoff),
      'reference': 'Balance sheet',
      'difference': balanceDifference,
      'reason': 'Assets do not equal liabilities plus equity',
    });
  }
  final accounts = (trial['accounts'] as List).whereType<Map>();
  for (final account in accounts) {
    if ('${account['account']}'.toLowerCase().contains('unclassified') &&
        (_number(account['debitBalance']) > 0 ||
            _number(account['creditBalance']) > 0)) {
      warnings.add({
        'date': _day(cutoff),
        'reference': '${account['account']}',
        'reason': 'Tax amount needs GST classification review',
      });
    }
  }
  final historicalJournals = (data['journals'] as List? ?? const [])
      .whereType<Map>()
      .where((journal) => journal['legacyImported'] == true)
      .length;
  return {
    'through': _day(cutoff),
    'trialBalance': trial,
    'balanceSheet': statement,
    'transactionPostingChecks': {
      'checked': transactionPostings['checked'],
      'unverifiedPayments': transactionPostings['unverifiedPayments'],
      'unverifiedInventoryCosts':
          transactionPostings['unverifiedInventoryCosts'],
    },
    'warnings': warnings,
    'historicalJournalsExcluded': historicalJournals,
    'isBalanced':
        _number(trial['difference']).abs() <= 0.009 &&
        balanceDifference.abs() <= 0.009 &&
        warnings.isEmpty,
  };
}

/// Profit and loss for the inclusive local calendar date range.
Map<String, dynamic> profitAndLoss(
  Map data, {
  required DateTime from,
  required DateTime through,
}) {
  final balances = _periodBalances(data, from: from, through: through);
  final chart = chartOfAccounts(data);
  final income = <String, double>{};
  final expenses = <String, double>{};
  for (final entry in balances.entries) {
    final type = chart[entry.key];
    if (type == 'Income') income[entry.key] = _money(-entry.value);
    if (type == 'Expense') expenses[entry.key] = _money(entry.value);
  }
  final totalIncome = _money(income.values.fold(0.0, (a, b) => a + b));
  final totalExpenses = _money(expenses.values.fold(0.0, (a, b) => a + b));
  return {
    'from': _day(from),
    'through': _day(through),
    'income': income,
    'totalIncome': totalIncome,
    'expenses': expenses,
    'totalExpenses': totalExpenses,
    'netProfit': _money(totalIncome - totalExpenses),
  };
}

/// Period income and expense totals grouped by cost category and cost centre.
/// Only journal allocations on income or expense accounts are included.
List<Map<String, dynamic>> costCenterProfitAndLoss(
  Map data, {
  required DateTime from,
  required DateTime through,
}) {
  final chart = chartOfAccounts(data);
  final categories = {
    for (final category
        in (data['costCategories'] as List? ?? const []).whereType<Map>())
      '${category['id'] ?? ''}': category,
  };
  final centres = {
    for (final centre
        in (data['costCenters'] as List? ?? const []).whereType<Map>())
      '${centre['id'] ?? ''}': centre,
  };
  final totals = <String, Map<String, dynamic>>{};
  for (final journal
      in (data['journals'] as List? ?? const [])
          .where((journal) => journal['legacyImported'] != true)
          .whereType<Map>()) {
    final date = _date(journal['date']);
    if (date == null ||
        _beforeStart(date, from) ||
        date.isAfter(_endOfDay(through))) {
      continue;
    }
    for (final entry
        in (journal['entries'] as List? ?? const []).whereType<Map>()) {
      final account = '${entry['account'] ?? ''}'.trim();
      final accountType = chart[account];
      if (accountType != 'Income' && accountType != 'Expense') continue;
      final debit = _number(entry['debit']);
      final credit = _number(entry['credit']);
      final rawAllocations = (entry['costAllocations'] as List? ?? const []);
      for (final allocation in rawAllocations.whereType<Map>()) {
        final centerId = '${allocation['centerId'] ?? ''}';
        final centre = centres[centerId];
        if (centre == null) continue;
        final amount = _number(allocation['amount']);
        if (!amount.isFinite || amount < 0) continue;
        final categoryId = '${centre['categoryId'] ?? ''}';
        final category = categories[categoryId];
        final row = totals.putIfAbsent(centerId, () {
          return {
            'centerId': centerId,
            'center': '${centre['name'] ?? ''}',
            'categoryId': categoryId,
            'category': '${category?['name'] ?? 'Uncategorized'}',
            'income': 0.0,
            'expenses': 0.0,
          };
        });
        if (accountType == 'Income') {
          row['income'] =
              _number(row['income']) + (credit > 0 ? amount : -amount);
        } else {
          row['expenses'] =
              _number(row['expenses']) + (debit > 0 ? amount : -amount);
        }
      }
    }
  }
  final rows = totals.values.map((row) {
    final income = _money(_number(row['income']));
    final expenses = _money(_number(row['expenses']));
    return <String, dynamic>{
      ...row,
      'income': income,
      'expenses': expenses,
      'netProfit': _money(income - expenses),
    };
  }).toList();
  rows.sort((a, b) {
    final byCategory = '${a['category']}'.compareTo('${b['category']}');
    return byCategory != 0
        ? byCategory
        : '${a['center']}'.compareTo('${b['center']}');
  });
  return rows;
}

/// Balance sheet as of an inclusive date. Current and prior earnings are
/// carried into equity so balanced posted journals produce a balanced sheet.
Map<String, dynamic> balanceSheet(Map data, {required DateTime asOf}) {
  final balances = accountBalancesAsOf(data, asOf: asOf);
  final chart = chartOfAccounts(data);
  final assets = <String, double>{};
  final liabilities = <String, double>{};
  final equity = <String, double>{};
  for (final entry in balances.entries) {
    switch (chart[entry.key]) {
      case 'Asset':
        assets[entry.key] = _money(entry.value);
      case 'Liability':
        liabilities[entry.key] = _money(-entry.value);
      case 'Equity':
        equity[entry.key] = _money(-entry.value);
    }
  }
  final earnings =
      profitAndLoss(data, from: DateTime(1900), through: asOf)['netProfit']
          as double;
  if (earnings != 0) equity['Retained earnings'] = earnings;
  final totalAssets = _sum(assets);
  final totalLiabilities = _sum(liabilities);
  final totalEquity = _sum(equity);
  return {
    'asOf': _day(asOf),
    'assets': assets,
    'totalAssets': totalAssets,
    'liabilities': liabilities,
    'totalLiabilities': totalLiabilities,
    'equity': equity,
    'totalEquity': totalEquity,
    'liabilitiesAndEquity': _money(totalLiabilities + totalEquity),
    'difference': _money(totalAssets - totalLiabilities - totalEquity),
  };
}

/// Cash and bank inflows/outflows posted in the selected date range.
Map<String, dynamic> cashMovement(
  Map data, {
  required DateTime from,
  required DateTime through,
}) {
  var opening = 0.0;
  var inflows = 0.0;
  var outflows = 0.0;
  for (final journal
      in (data['journals'] as List? ?? const [])
          .where((journal) => journal['legacyImported'] != true)
          .cast<Map>()) {
    final date = _date(journal['date']);
    if (date == null) continue;
    final cashDelta = (journal['entries'] as List? ?? const [])
        .cast<Map>()
        .where((e) => e['account'] == 'Cash' || e['account'] == 'Bank')
        .fold<double>(
          0,
          (sum, e) => sum + _number(e['debit']) - _number(e['credit']),
        );
    if (_beforeStart(date, from)) {
      opening += cashDelta;
      continue;
    }
    if (date.isAfter(_endOfDay(through))) continue;
    if (cashDelta >= 0) {
      inflows += cashDelta;
    } else {
      outflows -= cashDelta;
    }
  }
  return {
    'from': _day(from),
    'through': _day(through),
    'openingCashAndBank': _money(opening),
    'inflows': _money(inflows),
    'outflows': _money(outflows),
    'netMovement': _money(inflows - outflows),
    'closingCashAndBank': _money(opening + inflows - outflows),
  };
}

/// A chronologically ordered account ledger with opening and closing balances.
Map<String, dynamic> accountLedger(
  Map data, {
  required String account,
  required DateTime from,
  required DateTime through,
}) {
  var opening = 0.0;
  var debits = 0.0;
  var credits = 0.0;
  final entries = <Map<String, dynamic>>[];
  for (final journal
      in (data['journals'] as List? ?? const [])
          .where((journal) => journal['legacyImported'] != true)
          .cast<Map>()) {
    final date = _date(journal['date']);
    if (date == null) continue;
    for (final entry in (journal['entries'] as List? ?? const []).cast<Map>()) {
      if ('${entry['account'] ?? ''}' != account) continue;
      final debit = _money(_number(entry['debit']));
      final credit = _money(_number(entry['credit']));
      if (_beforeStart(date, from)) {
        opening += debit - credit;
      } else if (!date.isAfter(_endOfDay(through))) {
        debits += debit;
        credits += credit;
        entries.add({
          'date': date.toIso8601String(),
          'reference': '${journal['reference'] ?? ''}',
          'debit': debit,
          'credit': credit,
        });
      }
    }
  }
  entries.sort((a, b) => '${a['date']}'.compareTo('${b['date']}'));
  return {
    'account': account,
    'from': _day(from),
    'through': _day(through),
    'openingBalance': _money(opening),
    'debits': _money(debits),
    'credits': _money(credits),
    'closingBalance': _money(opening + debits - credits),
    'entries': entries,
  };
}

Map<String, double> _periodBalances(
  Map data, {
  required DateTime from,
  required DateTime through,
}) {
  final balances = <String, double>{};
  for (final journal
      in (data['journals'] as List? ?? const [])
          .where((journal) => journal['legacyImported'] != true)
          .cast<Map>()) {
    final date = _date(journal['date']);
    if (date == null ||
        _beforeStart(date, from) ||
        date.isAfter(_endOfDay(through))) {
      continue;
    }
    for (final entry in (journal['entries'] as List? ?? const []).cast<Map>()) {
      final account = '${entry['account'] ?? ''}'.trim();
      if (account.isEmpty) continue;
      balances[account] =
          (balances[account] ?? 0) +
          _number(entry['debit']) -
          _number(entry['credit']);
    }
  }
  return balances;
}

double _sum(Map<String, double> values) =>
    _money(values.values.fold(0.0, (a, b) => a + b));
bool _beforeStart(DateTime date, DateTime from) =>
    date.isBefore(DateTime(from.year, from.month, from.day));
DateTime _endOfDay(DateTime date) =>
    DateTime(date.year, date.month, date.day, 23, 59, 59, 999);
DateTime? _date(dynamic value) => DateTime.tryParse('${value ?? ''}');
String _day(DateTime date) =>
    '${date.year.toString().padLeft(4, '0')}-${date.month.toString().padLeft(2, '0')}-${date.day.toString().padLeft(2, '0')}';
double _number(dynamic value) =>
    value is num ? value.toDouble() : double.tryParse('$value') ?? 0;
double? _strictNumber(dynamic value) {
  if (value is num) return value.isFinite ? value.toDouble() : null;
  final parsed = double.tryParse('${value ?? ''}'.trim());
  return parsed != null && parsed.isFinite ? parsed : null;
}

double _money(double amount) => (amount * 100).roundToDouble() / 100;
