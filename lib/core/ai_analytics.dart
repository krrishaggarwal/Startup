import 'insights.dart';
import 'contact_balances.dart';
import 'financial_reports.dart';

/// Read-only, deterministic business analysis performed entirely in-process.
/// This assistant has no HTTP client, API key, or network dependency.
class LocalAiAnalytics {
  const LocalAiAnalytics();

  String answer({
    required Map<String, dynamic> data,
    required String question,
    String currency = 'INR',
    DateTime? now,
  }) {
    final prompt = question.trim();
    if (prompt.isEmpty || prompt.length > 500) {
      throw const FormatException('Enter a question up to 500 characters.');
    }
    final today = now ?? DateTime.now();
    final text = prompt.toLowerCase();
    final metrics = businessInsights(data, now: today);
    final asksProfit = RegExp(r'\b(profit|profitable|profitability|margin)\b')
        .hasMatch(text);
    final asksCustomer = RegExp(r'\bcustomers?\b').hasMatch(text);
    final asksProduct = RegExp(r'\b(products?|items?)\b').hasMatch(text);

    if (_asksInactiveCustomers(text)) {
      return _inactiveCustomerAnswer(data, today, currency);
    }
    if (_asksFollowUp(text)) {
      return _followUpAnswer(data, today, currency);
    }
    if (_asksReorder(text)) return _reorderAnswer(metrics, currency);
    if (RegExp(r'\b(slow|slow.?moving|not selling)\b').hasMatch(text)) {
      return _slowProductAnswer(data, metrics);
    }
    if (asksProfit && asksCustomer) {
      return _rankingAnswer(
        metrics['profitableCustomers'] as List? ?? const [],
        title: 'Customers by estimated gross profit',
        currency: currency,
        warning: _profitWarning(metrics),
      );
    }
    if (asksProfit && asksProduct) {
      return _rankingAnswer(
        metrics['profitableProducts'] as List? ?? const [],
        title: 'Products by estimated gross profit',
        currency: currency,
        warning: _profitWarning(metrics),
      );
    }
    if (asksProfit &&
        RegExp(r'\bmargin\b').hasMatch(text) &&
        !RegExp(r'\bprofit\b').hasMatch(text)) {
      return _marginAnswer(metrics);
    }
    if (asksProfit) return _profitAnswer(data, today, currency, metrics);
    if (RegExp(r'\b(cash|cash.?flow|liquidity|forecast|bank balance)\b')
        .hasMatch(text)) {
      return _cashAnswer(metrics, currency);
    }
    if (RegExp(r'\b(payable|supplier due|supplier balance|vendor due)\b')
        .hasMatch(text)) {
      return 'Open supplier payables are ${_money(supplierPayables(_contacts(data)), currency)}. Supplier advances are ${_money(supplierAdvances(_contacts(data)), currency)}.';
    }
    if (RegExp(
      r'\b(receivable|customer due|customer balance|dues owed to me)\b',
    ).hasMatch(text)) {
      return 'Open customer receivables are ${_money(customerReceivables(_contacts(data)), currency)}. Customer advances are ${_money(customerAdvances(_contacts(data)), currency)}.';
    }
    if (_asksReorder(text)) return _reorderAnswer(metrics, currency);
    if (RegExp(r'\b(best.?sell\w*|top.?sell\w*|most popular|best products?)\b')
        .hasMatch(text)) {
      return _topProductsAnswer(metrics, currency);
    }
    if (RegExp(r'\b(sales?|revenue|turnover|month.?over.?month)\b')
        .hasMatch(text)) {
      return _salesAnswer(metrics, currency);
    }
    if (RegExp(r'\b(summary|summari[sz]e|overview|next actions|business)\b')
        .hasMatch(text)) {
      return summary(data, currency: currency, now: today, insights: metrics);
    }
    return 'I can answer questions about sales trends, profit movements, best or slow-moving products, reorder quantities, customer follow-ups, receivables, payables, and cash flow. Try one of those topics.';
  }

  String summary(
    Map<String, dynamic> data, {
    String currency = 'INR',
    DateTime? now,
    Map<String, dynamic>? insights,
  }) {
    final today = now ?? DateTime.now();
    final metrics = insights ?? businessInsights(data, now: today);
    final lines = <String>[];
    final sales = _n(metrics['currentMonthNetSales']);
    final priorSales = _n(metrics['previousMonthNetSales']);
    if (sales > 0 || priorSales > 0) {
      final change = metrics['netSalesChangePercent'];
      if (change is num) {
        lines.add(
          'Taxable sales so far this month are ${_money(sales, currency)}, ${change.abs().toStringAsFixed(1)}% ${change >= 0 ? 'above' : 'below'} the same dates last month.',
        );
      } else {
        lines.add(
          'Taxable sales so far this month are ${_money(sales, currency)}; there is no prior-month amount for comparison.',
        );
      }
    }
    final marginAlert = metrics['marginAlert'];
    if (marginAlert is String && marginAlert.isNotEmpty) {
      lines.add(marginAlert);
    }
    final lowStockCount = (data['products'] as List? ?? const [])
        .whereType<Map>()
        .where((product) => _n(product['stock']) <= _n(product['minimum']))
        .length;
    final reorder = (metrics['reorder'] as List? ?? const []).whereType<Map>();
    if (reorder.isNotEmpty) {
      final first = reorder.first;
      lines.add(
        '${reorder.length} products are at or below their reorder point; consider ordering ${_quantity(_n(first['recommended']))} ${first['product']} first.',
      );
    } else if (lowStockCount > 0) {
      lines.add('$lowStockCount products are at or below their minimum stock.');
    }
    final overdue = _overdueTotals(data, today);
    if (overdue.count > 0) {
      lines.add(
        '${overdue.count} sales or purchase invoices are overdue, totaling ${_money(overdue.amount, currency)}.',
      );
    }
    final inactive = _inactiveCustomers(data, today);
    if (inactive.isNotEmpty) {
      lines.add(
        '${inactive.length} customers have not purchased in at least 60 days; follow-up candidates are available in the local assistant.',
      );
    }
    final cash = metrics['cashFlowForecast'] as Map? ?? const {};
    final forecast = (cash['forecast'] as List? ?? const []).whereType<Map>();
    if (forecast.isNotEmpty) {
      final last = forecast.last;
      lines.add(
        'Recorded cash and bank balance is ${_money(_n(cash['currentRecordedCash']), currency)}; the three-month projection ends near ${_money(_n(last['projectedEndingCash']), currency)} if recorded due dates and the recent run rate hold.',
      );
    }
    if (lines.isEmpty) {
      return 'There is not enough recorded activity yet for a useful summary. Add sales, stock, payments, and expenses; the analysis will update automatically.';
    }
    return '${lines.take(5).join('\n\n')}\n\nThese are local estimates from saved records. The assistant is read-only and does not change your books.';
  }
}

String _salesAnswer(Map<String, dynamic> metrics, String currency) {
  final current = _n(metrics['currentMonthNetSales']);
  final prior = _n(metrics['previousMonthNetSales']);
  final change = metrics['netSalesChangePercent'];
  if (current == 0 && prior == 0) {
    return 'There is not enough dated sales history to compare this month with last month.';
  }
  final trend = change is num
      ? '${change.abs().toStringAsFixed(1)}% ${change >= 0 ? 'higher' : 'lower'}'
      : 'not comparable because last month had no sales';
  return 'Taxable sales are ${_money(current, currency)} so far this month versus ${_money(prior, currency)} for the same dates last month ($trend). Sales are shown before GST and net of returns recorded in each period.';
}

String _reorderAnswer(Map<String, dynamic> metrics, String currency) {
  final suggestions = (metrics['reorder'] as List? ?? const [])
      .whereType<Map>()
      .toList();
  if (suggestions.isEmpty) {
    return 'No products currently need a reorder based on stock, minimum levels, and recent sales velocity.';
  }
  final lines = suggestions.take(8).map((item) {
    return '• ${item['product']}: stock ${_quantity(_n(item['stock']))}; suggested order ${_quantity(_n(item['recommended']))}, using a ${_quantity(_n(item['leadTimeDays']))}-day supplier lead time.';
  });
  return 'Local reorder suggestions:\n${lines.join('\n')}\n\nQuantities use sales from the last 90 days, current stock, the product minimum, and a seven-day safety period. Values are suggestions; review before ordering.';
}

String _topProductsAnswer(Map<String, dynamic> metrics, String currency) {
  final products = (metrics['topProducts'] as List? ?? const [])
      .whereType<Map>()
      .toList();
  if (products.isEmpty) {
    return 'There are no sales with product quantities to rank yet.';
  }
  return 'Best sellers by net quantity sold:\n${products.take(8).map((product) => '• ${product['name']}: ${_quantity(_n(product['quantity']))} sold, ${_money(_n(product['revenue']), currency)} taxable revenue').join('\n')}';
}

String _slowProductAnswer(
  Map<String, dynamic> data,
  Map<String, dynamic> metrics,
) {
  final names = (metrics['slowProducts'] as List? ?? const [])
      .map((name) => '$name')
      .toSet();
  if (names.isEmpty) return 'No slow-moving products were identified.';
  final products = (data['products'] as List? ?? const [])
      .whereType<Map>()
      .where((product) => names.contains('${product['name']}'))
      .take(10)
      .map(
        (product) =>
            '• ${product['name']}: ${_quantity(_n(product['stock']))} ${product['unit'] ?? 'units'} in stock',
      )
      .join('\n');
  return 'Products with no net sales or no sale in over 60 days:\n$products';
}

String _rankingAnswer(
  List rows, {
  required String title,
  required String currency,
  required String warning,
}) {
  final rankings = rows.whereType<Map>().toList();
  if (rankings.isEmpty) {
    return 'There is not enough cost history to rank profitability yet.';
  }
  return '$title (estimated from recorded cost):\n${rankings.take(8).map((row) => '• ${row['name']}: ${_money(_n(row['grossProfit']), currency)}').join('\n')}${warning.isEmpty ? '' : '\n\n$warning'}';
}

String _profitAnswer(
  Map<String, dynamic> data,
  DateTime today,
  String currency,
  Map<String, dynamic> metrics,
) {
  final currentStart = DateTime(today.year, today.month, 1);
  final previousStart = DateTime(today.year, today.month - 1, 1);
  final previousLastDay = DateTime(today.year, today.month, 0).day;
  final previousThrough = DateTime(
    previousStart.year,
    previousStart.month,
    today.day.clamp(1, previousLastDay).toInt(),
  );
  final current = _journalProfit(data, currentStart, today);
  final previous = _journalProfit(data, previousStart, previousThrough);
  if (current == null || previous == null) {
    final warning = _profitWarning(metrics);
    return 'I cannot explain a month-to-month profit change until both months have posted journal activity.${warning.isEmpty ? '' : ' $warning'}';
  }
  final change = _n(current['profit']) - _n(previous['profit']);
  final movements = <({String label, double impact})>[];
  final currentIncome = Map<String, dynamic>.from(current['income'] as Map);
  final previousIncome = Map<String, dynamic>.from(previous['income'] as Map);
  for (final account in {...currentIncome.keys, ...previousIncome.keys}) {
    movements.add((
      label: '$account income',
      impact: _n(currentIncome[account]) - _n(previousIncome[account]),
    ));
  }
  final currentExpenses = Map<String, dynamic>.from(current['expenses'] as Map);
  final previousExpenses = Map<String, dynamic>.from(
    previous['expenses'] as Map,
  );
  for (final account in {...currentExpenses.keys, ...previousExpenses.keys}) {
    movements.add((
      label: '$account costs',
      impact: _n(previousExpenses[account]) - _n(currentExpenses[account]),
    ));
  }
  movements.sort((a, b) => a.impact.abs().compareTo(b.impact.abs()));
  final drivers = movements.reversed
      .where((movement) => movement.impact.abs() >= 0.01)
      .take(3)
      .map((movement) {
        final amount = _money(movement.impact.abs(), currency);
        final direction = movement.impact < 0 ? 'fell' : 'rose';
        return '${movement.label} $direction by $amount';
      })
      .toList();
  final direction = change < -0.01
      ? 'fell'
      : change > 0.01
      ? 'rose'
      : 'was nearly unchanged';
  final answer = StringBuffer(
    'Posted-journal profit $direction by ${_money(change.abs(), currency)}: ${_money(_n(current['profit']), currency)} so far this month versus ${_money(_n(previous['profit']), currency)} for the same number of days last month.',
  );
  if (drivers.isNotEmpty) {
    answer.write(' Main movements: ${drivers.join('; ')}.');
  }
  answer.write(' Both periods use posted journals and the same day range.');
  final warning = _profitWarning(metrics);
  if (warning.isNotEmpty) answer.write(' $warning');
  return answer.toString();
}

String _marginAnswer(Map<String, dynamic> metrics) {
  final current = metrics['currentGrossMarginPercent'];
  final previous = metrics['previousGrossMarginPercent'];
  final change = metrics['marginChangePoints'];
  if (current is! num || previous is! num || change is! num) {
    final warning = _profitWarning(metrics);
    return 'There is not enough comparable cost history to calculate the gross margin change.${warning.isEmpty ? '' : ' $warning'}';
  }
  final direction = change < 0
      ? 'fell'
      : change > 0
      ? 'rose'
      : 'was unchanged';
  return 'Estimated gross margin $direction by ${change.abs().toStringAsFixed(1)} percentage points: ${current.toStringAsFixed(1)}% so far this month versus ${previous.toStringAsFixed(1)}% for the same dates last month. These are gross-profit estimates based on recorded product costs.${_profitWarning(metrics).isEmpty ? '' : ' ${_profitWarning(metrics)}'}';
}

String _cashAnswer(Map<String, dynamic> metrics, String currency) {
  final cash = metrics['cashFlowForecast'] as Map? ?? const {};
  final current = _n(cash['currentRecordedCash']);
  final forecast = (cash['forecast'] as List? ?? const []).whereType<Map>();
  if (forecast.isEmpty) {
    return 'Recorded cash and bank balance is ${_money(current, currency)}. There is not enough recent payment or due-date history for a three-month forecast.';
  }
  final rows = forecast
      .map((month) {
        return '• ${month['month']}: projected ${_money(_n(month['projectedEndingCash']), currency)} ending cash';
      })
      .join('\n');
  return 'Recorded cash and bank balance: ${_money(current, currency)}. Average net receipts less payments and expenses over the last three closed months: ${_money(_n(cash['averageMonthlyNet']), currency)} per month.\n$rows\n\nThis is an estimate based on posted cash/bank entries and invoice due dates, not a guarantee.';
}

String _followUpAnswer(
  Map<String, dynamic> data,
  DateTime today,
  String currency,
) {
  final candidates = _followUpCustomers(data, today);
  if (candidates.isEmpty) {
    return 'No customer currently stands out for follow-up based on overdue invoices or 60-day purchase inactivity.';
  }
  return 'Suggested customer follow-ups, prioritized by overdue balance and inactivity:\n${candidates.take(8).map((item) {
    final due = _n(item['overdue']);
    final days = item['daysSinceSale'];
    final reasons = <String>[];
    if (due > 0) reasons.add('${_money(due, currency)} overdue');
    if (days == null) {
      reasons.add('no sale recorded');
    } else if (_n(days) >= 60) {
      reasons.add('$days days since last purchase');
    }
    if (reasons.isEmpty) reasons.add('${_money(_n(item['balance']), currency)} outstanding');
    return '• ${item['name']}: ${reasons.join(', ')}';
  }).join('\n')}';
}

String _inactiveCustomerAnswer(
  Map<String, dynamic> data,
  DateTime today,
  String currency,
) {
  final candidates = _inactiveCustomers(data, today);
  if (candidates.isEmpty) {
    return 'No customer is past the 60-day no-purchase threshold.';
  }
  return 'Customers with no purchase in at least 60 days:\n${candidates.take(12).map((item) {
    final days = item['daysSinceSale'];
    final last = days == null ? 'no sale recorded' : '$days days since last purchase';
    final balance = _n(item['balance']);
    return '• ${item['name']}: $last${balance > 0 ? ', ${_money(balance, currency)} outstanding' : ''}';
  }).join('\n')}';
}

String _profitWarning(Map<String, dynamic> metrics) {
  final warnings = (metrics['profitabilityWarnings'] as List? ?? const [])
      .map((warning) => '$warning')
      .toList();
  return warnings.join(' ');
}

bool _asksReorder(String text) =>
    RegExp(r'\b(reorder|re.?order|restock|buy more|order more)\b')
        .hasMatch(text);

bool _asksInactiveCustomers(String text) =>
    RegExp(
      r'\b(inactive|60.?day|haven.?t purchased|have not purchased|no purchase)\b',
    ).hasMatch(text) &&
    RegExp(r'\b(customer|client|buyer)\b').hasMatch(text);

bool _asksFollowUp(String text) => RegExp(
  r'\b(follow.?up|contact today|who should i call|who to call|call today)\b',
).hasMatch(text);

List<Map> _contacts(Map<String, dynamic> data) =>
    (data['contacts'] as List? ?? const []).whereType<Map>().toList();

List<Map<String, dynamic>> _inactiveCustomers(
  Map<String, dynamic> data,
  DateTime today,
) {
  final start = DateTime(
    today.year,
    today.month,
    today.day,
  ).subtract(const Duration(days: 60));
  return _customerActivity(data, today)
      .where(
        (item) =>
            item['daysSinceSale'] == null || _n(item['daysSinceSale']) >= 60,
      )
      .where((item) {
        final lastDate = item['lastSale'] as DateTime?;
        return lastDate == null || lastDate.isBefore(start);
      })
      .toList()
    ..sort((a, b) => _n(b['balance']).compareTo(_n(a['balance'])));
}

List<Map<String, dynamic>> _followUpCustomers(
  Map<String, dynamic> data,
  DateTime today,
) {
  final activity = _customerActivity(data, today);
  final overdueByContact = <String, double>{};
  final todayStart = DateTime(today.year, today.month, today.day);
  for (final invoice in (data['sales'] as List? ?? const []).whereType<Map>()) {
    if (invoice['legacyImported'] == true) continue;
    final balance =
        (_n(invoice['amount']) -
                _n(invoice['returnedAmount']) -
                _n(invoice['paid']))
            .clamp(0, double.infinity)
            .toDouble();
    final due = DateTime.tryParse('${invoice['dueDate'] ?? invoice['date']}');
    if (balance <= 0 ||
        due == null ||
        !DateTime(due.year, due.month, due.day).isBefore(todayStart)) {
      continue;
    }
    final id = '${invoice['contactId'] ?? ''}';
    overdueByContact[id] = (overdueByContact[id] ?? 0) + balance;
  }
  return activity
      .where(
        (item) =>
            _n(item['balance']) > 0 ||
            overdueByContact.containsKey('${item['id']}') ||
            item['daysSinceSale'] == null ||
            _n(item['daysSinceSale']) >= 60,
      )
      .map(
        (item) => {...item, 'overdue': overdueByContact['${item['id']}'] ?? 0},
      )
      .toList()
    ..sort((a, b) {
      final dueCompare = _n(b['overdue']).compareTo(_n(a['overdue']));
      if (dueCompare != 0) return dueCompare;
      final balanceCompare = _n(b['balance']).compareTo(_n(a['balance']));
      if (balanceCompare != 0) return balanceCompare;
      return _n(b['daysSinceSale']).compareTo(_n(a['daysSinceSale']));
    });
}

List<Map<String, dynamic>> _customerActivity(
  Map<String, dynamic> data,
  DateTime today,
) {
  final sales = (data['sales'] as List? ?? const [])
      .whereType<Map>()
      .where((sale) => sale['isReturn'] != true)
      .toList();
  return _contacts(data)
      .where((contact) => contact['type'] == 'Customer')
      .map((contact) {
        final id = '${contact['id'] ?? ''}';
        final dates = sales
            .where((sale) => '${sale['contactId'] ?? ''}' == id)
            .map((sale) => DateTime.tryParse('${sale['date'] ?? ''}'))
            .whereType<DateTime>()
            .toList();
        final last = dates.isEmpty
            ? null
            : dates.reduce((a, b) => a.isAfter(b) ? a : b);
        return <String, dynamic>{
          'id': id,
          'name': contact['name'] ?? 'Customer',
          'balance': _n(contact['balance']),
          'lastSale': last,
          'daysSinceSale': last == null
              ? null
              : DateTime(
                  today.year,
                  today.month,
                  today.day,
                ).difference(DateTime(last.year, last.month, last.day)).inDays,
        };
      })
      .toList();
}

({int count, double amount}) _overdueTotals(
  Map<String, dynamic> data,
  DateTime today,
) {
  final todayStart = DateTime(today.year, today.month, today.day);
  var count = 0;
  var amount = 0.0;
  for (final key in ['sales', 'purchases']) {
    for (final invoice in (data[key] as List? ?? const []).whereType<Map>()) {
      if (invoice['legacyImported'] == true) continue;
      final due = DateTime.tryParse('${invoice['dueDate'] ?? invoice['date']}');
      final outstanding =
          (_n(invoice['amount']) -
                  _n(invoice['returnedAmount']) -
                  _n(invoice['paid']))
              .clamp(0, double.infinity)
              .toDouble();
      if (due == null ||
          outstanding <= 0 ||
          !DateTime(due.year, due.month, due.day).isBefore(todayStart)) {
        continue;
      }
      count++;
      amount += outstanding;
    }
  }
  return (count: count, amount: amount);
}

Map<String, dynamic>? _journalProfit(
  Map<String, dynamic> data,
  DateTime from,
  DateTime through,
) {
  final journals = (data['journals'] as List? ?? const [])
      .whereType<Map>()
      .where((journal) {
        if (journal['legacyImported'] == true) return false;
        final date = DateTime.tryParse('${journal['date'] ?? ''}');
        if (date == null) return false;
        final dateOnly = DateTime(date.year, date.month, date.day);
        return !dateOnly.isBefore(DateTime(from.year, from.month, from.day)) &&
            !dateOnly.isAfter(
              DateTime(through.year, through.month, through.day),
            );
      })
      .toList();
  if (journals.isEmpty) return null;
  final report = profitAndLoss(data, from: from, through: through);
  return {
    'profit': report['netProfit'],
    'income': report['income'],
    'expenses': report['expenses'],
  };
}

String _money(double value, String currency) {
  final symbol = switch (currency.toUpperCase()) {
    'INR' => '₹',
    'USD' => r'$',
    'GBP' => '£',
    'EUR' => '€',
    final code => '$code ',
  };
  return '$symbol${value.toStringAsFixed(2)}';
}

String _quantity(double value) =>
    value.toStringAsFixed(value == value.roundToDouble() ? 0 : 2);

double _n(dynamic value) => value is num
    ? value.toDouble()
    : double.tryParse('${value ?? ''}'.replaceAll(',', '').trim()) ?? 0;
