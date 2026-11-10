import 'package:startup_app/core/insights.dart';

void check(bool condition, String message) {
  if (!condition) throw StateError(message);
}

void main() {
  final now = DateTime(2026, 10, 24);
  final data = <String, dynamic>{
    'products': [
      {'id': 'p1', 'name': 'Rice', 'stock': 8, 'minimum': 0, 'cost': 10},
    ],
    'contacts': [
      {'id': 'c1', 'name': 'Buyer', 'type': 'Customer'},
    ],
    'sales': [
      {
        'id': 'tally-sale',
        'date': '2026-10-10',
        'contactId': 'c1',
        'amount': 200,
        'legacyImported': true,
        'items': [
          {
            'productId': 'p1',
            'quantity': 2,
            'amount': 200,
            'taxable': 200,
            'unitCost': 0,
          },
        ],
      },
    ],
    'returns': <dynamic>[],
    'payments': <dynamic>[],
    'expenses': <dynamic>[],
  };
  final insight = businessInsights(data, now: now);
  final top = (insight['topProducts'] as List).cast<Map>().single;
  check(
    top['quantity'] == 2 && top['revenue'] == 200,
    'Historical sales were removed from quantity or revenue trends.',
  );
  check(
    insight['currentGrossMarginPercent'] == null &&
        insight['marginAlert'] == null,
    'Gross margin was estimated for a month with unknown Tally costs.',
  );
  check(
    (insight['profitableProducts'] as List).isEmpty &&
        (insight['profitableCustomers'] as List).isEmpty,
    'A profitability ranking included an item with unknown historical costs.',
  );
  check(
    (insight['profitabilityWarnings'] as List).isNotEmpty,
    'The dashboard was not given an explanation for omitted profitability.',
  );
  print('Imported Tally sales remain in revenue trends without false margins.');
}
