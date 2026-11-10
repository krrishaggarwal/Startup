import 'contact_balances.dart';
import 'insights.dart';

/// Builds local, read-only aggregate context for business-question analysis.
/// Raw transactions, identifiers, and phone numbers are not needed by the
/// analytics engine and this data remains inside the workspace.
Map<String, dynamic> buildAiBusinessSummary(
  Map<String, dynamic> data, {
  required String question,
  DateTime? now,
}) {
  final today = now ?? DateTime.now();
  final text = question.toLowerCase();
  final asksFollowUp = RegExp(
    r'\b(who|follow.?up|which customers?|customers? to contact|call)\b',
  ).hasMatch(text);
  final asksCustomerProfitability =
      text.contains('customer') &&
      RegExp(r'\b(profit|profitable|profitability|margin)\b').hasMatch(text);
  final asksPeople = asksFollowUp || asksCustomerProfitability;
  final asksProducts = RegExp(
    r'\b(product|reorder|restock|inventory|stock|slow.?moving)\b',
  ).hasMatch(text);
  final asksProfit = RegExp(
    r'\b(profit|profitable|margin|cost of goods|gross profit)\b',
  ).hasMatch(text);
  final asksCash = RegExp(
    r'\b(cash|cashflow|cash flow|forecast|bank balance|liquidity)\b',
  ).hasMatch(text);
  final asksPurchases = RegExp(r'\b(purchase|supplier|payable|vendor)\b')
      .hasMatch(text);
  final asksSales = RegExp(r'\b(sale|sales|revenue|turnover|invoice)\b')
      .hasMatch(text);
  final isGeneral =
      !(asksPeople ||
          asksProducts ||
          asksProfit ||
          asksCash ||
          asksPurchases ||
          asksSales);
  final insights = businessInsights(data, now: today);
  final contacts = (data['contacts'] as List? ?? const [])
      .whereType<Map>()
      .toList();
  final summary = <String, dynamic>{
    'reportMonth': '${today.year}-${today.month.toString().padLeft(2, '0')}',
    'dataScope':
        'Local business aggregates only; no transaction records are sent.',
  };

  if (asksSales || isGeneral) {
    summary.addAll({
      'salesThisMonth': insights['currentMonthSales'],
      'salesLastMonth': insights['previousMonthSales'],
      'salesChangePercent': insights['monthChangePercent'],
    });
  }
  if (asksPurchases || isGeneral) {
    summary['purchasesThisMonth'] = _sumDocumentsForMonth(
      data['purchases'] as List? ?? const [],
      today,
    );
    summary['purchasesLastMonth'] = _sumDocumentsForMonth(
      data['purchases'] as List? ?? const [],
      DateTime(today.year, today.month - 1),
    );
  }
  if (asksFollowUp || isGeneral) {
    summary['customerDueTotal'] = customerReceivables(contacts);
  }
  if (asksPurchases || isGeneral) {
    summary['supplierPayableTotal'] = supplierPayables(contacts);
  }
  if (asksProducts || isGeneral) {
    final products = (data['products'] as List? ?? const []).whereType<Map>();
    summary['lowStockCount'] = products
        .where((product) => _n(product['stock']) <= _n(product['minimum']))
        .length;
    summary['restockSuggestions'] = insights['reorder'];
    summary['slowMovingProducts'] = insights['slowProducts'];
    summary['bestSellingProducts'] = insights['topProducts'];
  }
  if (asksProfit) {
    summary.addAll({
      'currentGrossMarginPercent': insights['currentGrossMarginPercent'],
      'previousGrossMarginPercent': insights['previousGrossMarginPercent'],
      'marginChangePercentagePoints': insights['marginChangePoints'],
      'profitabilityWarnings': insights['profitabilityWarnings'],
    });
    final thisMonth = _journalProfit(data, today);
    final lastMonth = _journalProfit(
      data,
      DateTime(today.year, today.month - 1),
    );
    summary['journalProfitThisMonth'] = thisMonth;
    summary['journalProfitLastMonth'] = lastMonth;
    if (asksProducts) {
      summary['profitableProducts'] = insights['profitableProducts'];
    }
    if (asksCustomerProfitability) {
      summary['profitableCustomers'] = insights['profitableCustomers'];
    }
  }
  if (asksCash || isGeneral) {
    summary['cashReceivedLessPaidAndExpenses'] = insights['cashNet'];
    summary['cashFlowRunRateForecast'] = insights['cashFlowForecast'];
  }
  if (asksFollowUp) {
    summary['customerFollowUpCandidates'] = _followUpCandidates(
      data,
      contacts,
      today,
    );
  }
  return summary;
}

List<Map<String, dynamic>> _followUpCandidates(
  Map<String, dynamic> data,
  List<Map> contacts,
  DateTime today,
) {
  final sales = (data['sales'] as List? ?? const []).whereType<Map>().toList();
  return contacts
      .where(
        (contact) =>
            contact['type'] == 'Customer' && _n(contact['balance']) > 0,
      )
      .map((contact) {
        final lastSale = sales
            .where(
              (sale) =>
                  sale['isReturn'] != true &&
                  '${sale['contactId'] ?? ''}' == '${contact['id'] ?? ''}',
            )
            .map((sale) => DateTime.tryParse('${sale['date'] ?? ''}'))
            .whereType<DateTime>()
            .fold<DateTime?>(
              null,
              (latest, date) =>
                  latest == null || date.isAfter(latest) ? date : latest,
            );
        return <String, dynamic>{
          'customerName': contact['name'],
          'openBalance': _n(contact['balance']),
          'daysSinceLastPurchase': lastSale == null
              ? null
              : today.difference(lastSale).inDays,
        };
      })
      .toList()
    ..sort((a, b) => _n(b['openBalance']).compareTo(_n(a['openBalance'])));
}

double _sumDocumentsForMonth(List documents, DateTime month) => documents
    .whereType<Map>()
    .where((document) {
      final date = DateTime.tryParse('${document['date'] ?? ''}');
      return date != null &&
          date.year == month.year &&
          date.month == month.month;
    })
    .fold<double>(0, (total, document) => total + _n(document['amount']));

Map<String, dynamic>? _journalProfit(
  Map<String, dynamic> data,
  DateTime month,
) {
  final journals = (data['journals'] as List? ?? const [])
      .whereType<Map>()
      .where((journal) {
        if (journal['legacyImported'] == true) return false;
        final date = DateTime.tryParse('${journal['date'] ?? ''}');
        return date != null &&
            date.year == month.year &&
            date.month == month.month;
      })
      .toList();
  if (journals.isEmpty) return null;
  var sales = 0.0;
  var returns = 0.0;
  var cost = 0.0;
  var expenses = 0.0;
  for (final journal in journals) {
    for (final entry
        in (journal['entries'] as List? ?? const []).whereType<Map>()) {
      final account = '${entry['account'] ?? ''}';
      if (account == 'Sales') sales += _n(entry['credit']);
      if (account == 'Sales returns') returns += _n(entry['debit']);
      if (account == 'Cost of goods sold') cost += _n(entry['debit']);
      if (account.startsWith('Expense · ')) expenses += _n(entry['debit']);
    }
  }
  return {
    'estimatedProfit': sales - returns - cost - expenses,
    'journalCount': journals.length,
  };
}

double _n(dynamic value) => value is num
    ? value.toDouble()
    : double.tryParse('${value ?? ''}'.replaceAll(',', '').trim()) ?? 0;
