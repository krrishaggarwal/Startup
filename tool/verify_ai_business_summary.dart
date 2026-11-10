import 'dart:convert';

import 'package:startup_app/core/ai_business_summary.dart';

void check(bool condition, String message) {
  if (!condition) throw StateError(message);
}

void main() {
  final data = <String, dynamic>{
    'products': [
      {
        'id': 'p1',
        'name': 'Rice',
        'stock': 4,
        'minimum': 10,
        'supplierLeadTimeDays': 7,
        'cost': 40,
      },
    ],
    'contacts': [
      {
        'id': 'c1',
        'name': 'Asha Traders',
        'phone': '+919999999999',
        'type': 'Customer',
        'balance': 500,
      },
      {'id': 's1', 'name': 'Rice Supplier', 'type': 'Supplier', 'balance': 200},
    ],
    'sales': [
      {
        'id': 'sale-1',
        'contactId': 'c1',
        'date': '2026-10-01',
        'amount': 100,
        'items': [
          {
            'productId': 'p1',
            'product': 'Rice',
            'quantity': 2,
            'taxable': 100,
            'amount': 100,
            'unitCost': 40,
          },
        ],
      },
    ],
    'purchases': [
      {'id': 'buy-1', 'date': '2026-10-02', 'amount': 80},
    ],
    'returns': <dynamic>[],
    'payments': <dynamic>[],
    'expenses': <dynamic>[],
    'journals': <dynamic>[],
  };
  final reorder = buildAiBusinessSummary(
    data,
    question: 'Which products should I reorder?',
    now: DateTime(2026, 10, 24),
  );
  check(
    reorder.containsKey('restockSuggestions') &&
        reorder.containsKey('lowStockCount') &&
        !reorder.containsKey('customerDueTotal') &&
        !reorder.containsKey('supplierPayableTotal') &&
        !reorder.containsKey('customerFollowUpCandidates') &&
        !reorder.containsKey('cashFlowRunRateForecast'),
    'A product question received unrelated customer or financial summaries.',
  );
  final followUp = buildAiBusinessSummary(
    data,
    question: 'Who should I follow up with today?',
    now: DateTime(2026, 10, 24),
  );
  check(
    (followUp['customerFollowUpCandidates'] as List).single['customerName'] ==
            'Asha Traders' &&
        !followUp.containsKey('restockSuggestions') &&
        !followUp.containsKey('supplierPayableTotal'),
    'Follow-up data was missing or unrelated product/supplier data was included.',
  );
  final profit = buildAiBusinessSummary(
    data,
    question: 'Why did my profit fall this month?',
    now: DateTime(2026, 10, 24),
  );
  check(
    profit.containsKey('currentGrossMarginPercent') &&
        profit.containsKey('journalProfitThisMonth') &&
        !profit.containsKey('customerFollowUpCandidates') &&
        !profit.containsKey('cashFlowRunRateForecast') &&
        !profit.containsKey('restockSuggestions'),
    'A profit question received unrelated customer, cash, or inventory data.',
  );
  final encoded = jsonEncode([reorder, followUp, profit]);
  check(
    !encoded.contains('+919999999999') && !encoded.contains('sale-1'),
    'AI summary contains a raw customer phone number or transaction ID.',
  );
  print(
    'AI query summaries include relevant aggregates and exclude unrelated or raw customer data.',
  );
}
