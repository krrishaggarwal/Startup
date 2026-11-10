import 'package:startup_app/core/insights.dart';

void check(bool condition, String message) {
  if (!condition) throw StateError(message);
}

void main() {
  final date = DateTime(2026, 10, 13).toIso8601String();
  Map<String, dynamic> data(double leadTime, double stock) => {
    'products': [
      {
        'id': 'p1',
        'name': 'Rice',
        'stock': stock,
        'minimum': 20,
        'supplierLeadTimeDays': leadTime,
      },
      {
        'id': 'p2',
        'name': 'Flour',
        'stock': 100,
        'minimum': 20,
        'supplierLeadTimeDays': leadTime,
      },
    ],
    'sales': [
      {
        'id': 'sale-1',
        'date': date,
        'contactId': 'c1',
        'items': [
          {
            'productId': 'p1',
            'product': 'Rice',
            'quantity': 20,
            'amount': 2000,
            'taxable': 2000,
            'tax': 0,
            'unitCost': 50,
          },
        ],
      },
    ],
    'contacts': [
      {'id': 'c1', 'name': 'Buyer', 'type': 'Customer'},
    ],
    'returns': <dynamic>[],
    'payments': <dynamic>[],
    'expenses': <dynamic>[],
  };
  final now = DateTime(2026, 10, 23);
  final shortLead = businessInsights(data(10, 25), now: now);
  final longLead = businessInsights(data(30, 25), now: now);
  final shortSuggestion = (shortLead['reorder'] as List).cast<Map>().single;
  final longSuggestion = (longLead['reorder'] as List).cast<Map>().single;
  check(shortSuggestion['productId'] == 'p1', 'Wrong product was recommended.');
  check(
    shortSuggestion['recommended'] == 9,
    'Short lead-time quantity is wrong.',
  );
  check(
    longSuggestion['recommended'] == 49,
    'Long lead-time quantity did not rise.',
  );
  check(
    longSuggestion['leadTimeDays'] == 30,
    'Supplier lead time was not shown.',
  );
  final sufficientStock = businessInsights(data(10, 100), now: now);
  check(
    (sufficientStock['reorder'] as List).isEmpty,
    'A sufficiently stocked product was flagged for reorder.',
  );
  print('Supplier lead-time reorder verifier passed.');
}
