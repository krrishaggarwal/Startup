import 'cash_flow.dart';

/// Read-only, offline summaries derived from local records.
/// These are management estimates, not statutory accounts or AI advice.
Map<String, dynamic> businessInsights(
  Map<String, dynamic> data, {
  DateTime? now,
}) {
  final today = now ?? DateTime.now();
  final products = (data['products'] as List? ?? const []).cast<Map>();
  final sales = (data['sales'] as List? ?? const []).cast<Map>();
  final contacts = (data['contacts'] as List? ?? const []).cast<Map>();
  final productById = {for (final p in products) '${p['id']}': p};
  final quantities = <String, double>{};
  final recentQuantities = <String, double>{};
  final firstRecentSale = <String, DateTime>{};
  final revenue = <String, double>{};
  final profit = <String, double>{};
  final customerProfit = <String, double>{};
  final customerNames = <String, String>{
    for (final c in contacts) '${c['id']}': '${c['name']}',
  };
  final lastSale = <String, DateTime>{};
  final monthly = <String, double>{};
  final monthlyNetSales = <String, double>{};
  final monthlyGrossProfit = <String, double>{};
  var currentComparableSales = 0.0;
  var previousComparableSales = 0.0;
  var currentComparableNetSales = 0.0;
  var previousComparableNetSales = 0.0;
  var currentComparableGrossProfit = 0.0;
  var previousComparableGrossProfit = 0.0;
  var currentComparableProfitUnknown = false;
  var previousComparableProfitUnknown = false;
  final unknownProfitProducts = <String>{};
  final unknownProfitCustomers = <String>{};
  final unknownProfitMonths = <String>{};
  final todayStart = DateTime(today.year, today.month, today.day);
  final salesWindowStart = todayStart.subtract(const Duration(days: 89));
  final tomorrowStart = todayStart.add(const Duration(days: 1));
  final previousPeriod = DateTime(today.year, today.month - 1);
  final previousPeriodLastDay = DateTime(today.year, today.month, 0).day;
  final previousPeriodDayLimit = today.day < previousPeriodLastDay
      ? today.day
      : previousPeriodLastDay;
  for (final sale in sales) {
    if (sale['isReturn'] == true) continue;
    final date = DateTime.tryParse('${sale['date']}');
    final month = date == null ? null : _month(date);
    final inCurrentComparablePeriod =
        date != null &&
        date.year == today.year &&
        date.month == today.month &&
        date.day <= today.day;
    final inPreviousComparablePeriod =
        date != null &&
        date.year == previousPeriod.year &&
        date.month == previousPeriod.month &&
        date.day <= previousPeriodDayLimit;
    if (month != null) {
      monthly[month] = (monthly[month] ?? 0) + _n(sale['amount']);
    }
    if (inCurrentComparablePeriod) {
      currentComparableSales += _n(sale['amount']);
    }
    if (inPreviousComparablePeriod) {
      previousComparableSales += _n(sale['amount']);
    }
    final lines = (sale['items'] as List?)?.cast<Map>() ?? [sale];
    for (final line in lines) {
      final id = '${line['productId']}';
      final quantity = _n(line['quantity']);
      final lineAmount = _n(line['amount'] ?? sale['amount']);
      final lineTax = _n(line['tax'] ?? sale['tax']);
      final taxable = _n(line['taxable'] ?? (lineAmount - lineTax));
      final costUnknown =
          sale['legacyImported'] == true ||
          sale['profitabilityCostUnknown'] == true ||
          line['profitabilityCostUnknown'] == true;
      final unitCost = _n(line['unitCost']) > 0
          ? _n(line['unitCost'])
          : _n(productById[id]?['averageCost'] ?? productById[id]?['cost']);
      final lineProfit = costUnknown ? 0.0 : taxable - quantity * unitCost;
      if (inCurrentComparablePeriod) {
        currentComparableNetSales += taxable;
        if (costUnknown) {
          currentComparableProfitUnknown = true;
        } else {
          currentComparableGrossProfit += lineProfit;
        }
      }
      if (inPreviousComparablePeriod) {
        previousComparableNetSales += taxable;
        if (costUnknown) {
          previousComparableProfitUnknown = true;
        } else {
          previousComparableGrossProfit += lineProfit;
        }
      }
      quantities[id] = (quantities[id] ?? 0) + quantity;
      if (date != null &&
          !date.isBefore(salesWindowStart) &&
          date.isBefore(tomorrowStart)) {
        recentQuantities[id] = (recentQuantities[id] ?? 0) + quantity;
        final previousFirst = firstRecentSale[id];
        if (previousFirst == null || date.isBefore(previousFirst)) {
          firstRecentSale[id] = date;
        }
      }
      revenue[id] = (revenue[id] ?? 0) + taxable;
      final customerId = '${sale['contactId'] ?? ''}';
      if (costUnknown) {
        unknownProfitProducts.add(id);
        unknownProfitCustomers.add(customerId);
        if (month != null) unknownProfitMonths.add(month);
      } else {
        profit[id] = (profit[id] ?? 0) + lineProfit;
        customerProfit[customerId] =
            (customerProfit[customerId] ?? 0) + lineProfit;
      }
      if (month != null) {
        monthlyNetSales[month] = (monthlyNetSales[month] ?? 0) + taxable;
        if (!costUnknown) {
          monthlyGrossProfit[month] =
              (monthlyGrossProfit[month] ?? 0) + lineProfit;
        }
      }
      if (date != null &&
          (lastSale[id] == null || date.isAfter(lastSale[id]!))) {
        lastSale[id] = date;
      }
    }
  }
  for (final returned in (data['returns'] as List? ?? const []).cast<Map>()) {
    final date = DateTime.tryParse('${returned['date']}');
    final month = date == null ? null : _month(date);
    final inCurrentComparablePeriod =
        date != null &&
        date.year == today.year &&
        date.month == today.month &&
        date.day <= today.day;
    final inPreviousComparablePeriod =
        date != null &&
        date.year == previousPeriod.year &&
        date.month == previousPeriod.month &&
        date.day <= previousPeriodDayLimit;
    if (month != null) {
      monthly[month] = (monthly[month] ?? 0) - _n(returned['amount']);
    }
    if (inCurrentComparablePeriod) {
      currentComparableSales -= _n(returned['amount']);
    }
    if (inPreviousComparablePeriod) {
      previousComparableSales -= _n(returned['amount']);
    }
    final customerId = '${returned['contactId'] ?? ''}';
    for (final line in (returned['items'] as List? ?? const []).cast<Map>()) {
      final id = '${line['productId']}';
      final quantity = _n(line['quantity']);
      final lineAmount = _n(line['amount']);
      final lineTax = _n(line['tax']);
      final taxable = _n(line['taxable'] ?? lineAmount - lineTax);
      final unitCost = _n(line['unitCost']) > 0
          ? _n(line['unitCost'])
          : _n(productById[id]?['averageCost'] ?? productById[id]?['cost']);
      final reversedProfit = -taxable + quantity * unitCost;
      if (inCurrentComparablePeriod) {
        currentComparableNetSales -= taxable;
        currentComparableGrossProfit += reversedProfit;
      }
      if (inPreviousComparablePeriod) {
        previousComparableNetSales -= taxable;
        previousComparableGrossProfit += reversedProfit;
      }
      quantities[id] = (quantities[id] ?? 0) - quantity;
      if (date != null &&
          !date.isBefore(salesWindowStart) &&
          date.isBefore(tomorrowStart)) {
        recentQuantities[id] = (recentQuantities[id] ?? 0) - quantity;
      }
      revenue[id] = (revenue[id] ?? 0) - taxable;
      profit[id] = (profit[id] ?? 0) + reversedProfit;
      customerProfit[customerId] =
          (customerProfit[customerId] ?? 0) + reversedProfit;
      if (month != null) {
        monthlyNetSales[month] = (monthlyNetSales[month] ?? 0) - taxable;
        monthlyGrossProfit[month] =
            (monthlyGrossProfit[month] ?? 0) + reversedProfit;
      }
    }
  }

  final noSalesSince = today.subtract(const Duration(days: 60));
  final inactive = contacts.where((c) => c['type'] == 'Customer').where((c) {
    final last = sales
        .where(
          (s) =>
              '${s['contactId'] ?? ''}' == '${c['id'] ?? ''}' &&
              s['isReturn'] != true,
        )
        .map((s) => DateTime.tryParse('${s['date']}'))
        .whereType<DateTime>()
        .fold<DateTime?>(
          null,
          (latest, d) => latest == null || d.isAfter(latest) ? d : latest,
        );
    return last == null || !last.isAfter(noSalesSince);
  }).toList();

  final reorder = <Map<String, dynamic>>[];
  final slow = <Map<String, dynamic>>[];
  for (final product in products) {
    final id = '${product['id']}';
    final stock = _n(product['stock']);
    final min = _n(product['minimum']);
    final sold = (recentQuantities[id] ?? 0)
        .clamp(0, double.infinity)
        .toDouble();
    final date = lastSale[id];
    final first = firstRecentSale[id];
    final days = first == null
        ? 90.0
        : todayStart.difference(first).inDays.clamp(1, 90).toDouble();
    final daily = sold / days;
    final leadTimeDays = _n(product['supplierLeadTimeDays']) > 0
        ? _n(product['supplierLeadTimeDays']).clamp(1, 365).toDouble()
        : 14.0;
    const safetyStockDays = 7.0;
    final coverageDays = leadTimeDays + safetyStockDays;
    final recommended = (daily * coverageDays - stock)
        .ceilToDouble()
        .clamp(0, double.infinity)
        .toDouble();
    final reorderPoint = min + daily * coverageDays;
    if (stock <= min || stock <= reorderPoint) {
      reorder.add({
        'productId': id,
        'product': product['name'],
        'stock': stock,
        'averageDailySales': daily,
        'leadTimeDays': leadTimeDays,
        'reorderPoint': reorderPoint,
        'recommended': recommended > 0 ? recommended : (min - stock + 1),
      });
    }
    if (sold <= 0 || (date != null && date.isBefore(noSalesSince))) {
      slow.add(Map<String, dynamic>.from(product));
    }
  }
  reorder.sort((a, b) => _n(b['recommended']).compareTo(_n(a['recommended'])));
  final months = [...monthly.keys]..sort();
  final currentSales = currentComparableSales;
  final previousSales = previousComparableSales;
  final salesChange = previousSales <= 0
      ? null
      : (currentSales - previousSales) / previousSales * 100;
  final currentNetSales = currentComparableNetSales;
  final previousNetSales = previousComparableNetSales;
  final netSalesChange = previousNetSales <= 0
      ? null
      : (currentNetSales - previousNetSales) / previousNetSales * 100;
  final currentMargin = currentNetSales <= 0 || currentComparableProfitUnknown
      ? null
      : currentComparableGrossProfit / currentNetSales * 100;
  final previousMargin =
      previousNetSales <= 0 || previousComparableProfitUnknown
      ? null
      : previousComparableGrossProfit / previousNetSales * 100;
  final marginChange = currentMargin == null || previousMargin == null
      ? null
      : currentMargin - previousMargin;
  final marginAlert = marginChange != null && marginChange <= -5
      ? 'Gross margin fell ${marginChange.abs().toStringAsFixed(1)} percentage points versus the same days last month.'
      : null;

  final collections = (data['payments'] as List? ?? const [])
      .cast<Map>()
      .where((p) => p['type'] == 'Received' && p['legacyImported'] != true)
      .fold<double>(0, (sum, p) => sum + _n(p['amount']));
  final outgoing =
      (data['payments'] as List? ?? const [])
          .cast<Map>()
          .where((p) => p['type'] == 'Paid' && p['legacyImported'] != true)
          .fold<double>(0, (sum, p) => sum + _n(p['amount'])) +
      (data['expenses'] as List? ?? const []).cast<Map>().fold<double>(
        0,
        (sum, e) => sum + (e['legacyImported'] == true ? 0 : _n(e['amount'])),
      );

  final best = [...products]
    ..sort(
      (a, b) => (quantities['${b['id']}'] ?? 0).compareTo(
        quantities['${a['id']}'] ?? 0,
      ),
    );
  final top = best
      .where((p) => (quantities['${p['id']}'] ?? 0) > 0)
      .take(5)
      .map(
        (p) => {
          'name': p['name'],
          'quantity': quantities['${p['id']}'] ?? 0,
          'revenue': revenue['${p['id']}'] ?? 0,
          'grossProfit': profit['${p['id']}'] ?? 0,
        },
      )
      .toList();
  final profitableProducts =
      products
          .where((p) => (quantities['${p['id']}'] ?? 0) > 0)
          .where((p) => !unknownProfitProducts.contains('${p['id']}'))
          .map(
            (p) => {
              'name': p['name'],
              'quantity': quantities['${p['id']}'] ?? 0,
              'revenue': revenue['${p['id']}'] ?? 0,
              'grossProfit': profit['${p['id']}'] ?? 0,
            },
          )
          .toList()
        ..sort((a, b) => _n(b['grossProfit']).compareTo(_n(a['grossProfit'])));
  final profitableCustomers =
      customerProfit.entries
          .where((entry) => customerNames.containsKey(entry.key))
          .where((entry) => !unknownProfitCustomers.contains(entry.key))
          .map(
            (entry) => {
              'name': customerNames[entry.key],
              'grossProfit': entry.value,
            },
          )
          .toList()
        ..sort((a, b) => _n(b['grossProfit']).compareTo(_n(a['grossProfit'])));
  return {
    'topProducts': top,
    'profitableProducts': profitableProducts.take(5).toList(),
    'profitableCustomers': profitableCustomers.take(5).toList(),
    'slowProducts': slow.take(10).map((p) => p['name']).toList(),
    'reorder': reorder.take(10).toList(),
    'inactiveCustomers': inactive.take(20).map((c) => c['name']).toList(),
    'monthlySales': monthly,
    'monthlyGrossProfit': monthlyGrossProfit,
    'monthlyNetSales': monthlyNetSales,
    'months': months,
    'currentMonthSales': currentSales,
    'previousMonthSales': previousSales,
    'monthChangePercent': salesChange,
    'currentMonthNetSales': currentNetSales,
    'previousMonthNetSales': previousNetSales,
    'netSalesChangePercent': netSalesChange,
    'currentGrossMarginPercent': currentMargin,
    'previousGrossMarginPercent': previousMargin,
    'marginChangePoints': marginChange,
    'marginAlert': marginAlert,
    'profitabilityWarnings': [
      if (unknownProfitMonths.isNotEmpty) 'Gross margin is hidden for months that include Tally sales with unknown historical costs.',
      if (unknownProfitProducts.isNotEmpty || unknownProfitCustomers.isNotEmpty)
        'Profit rankings exclude Tally sales with unknown historical costs.',
    ],
    'cashCollected': collections,
    'cashOut': outgoing,
    'cashNet': collections - outgoing,
    'cashFlowForecast': cashFlowForecast(data, now: today),
  };
}

String _month(DateTime date) =>
    '${date.year}-${date.month.toString().padLeft(2, '0')}';

double _n(dynamic value) =>
    value is num ? value.toDouble() : double.tryParse('$value') ?? 0;
