import 'package:startup_app/core/insights.dart';

void check(bool condition, String message) {
  if (!condition) throw StateError(message);
}

void main() {
  final now = DateTime(2026, 10, 24);
  final customers = [
    {'id': 'exact', 'name': 'Exactly 60 days', 'type': 'Customer'},
    {'id': 'recent', 'name': 'Recently purchased', 'type': 'Customer'},
    {'id': 'never', 'name': 'Never purchased', 'type': 'Customer'},
    {'id': 'supplier', 'name': 'Supplier', 'type': 'Supplier'},
  ];
  final data = <String, dynamic>{
    'products': <dynamic>[],
    'contacts': customers,
    'sales': [
      {
        'id': 's1',
        'contactId': 'exact',
        'date': now.subtract(const Duration(days: 60)).toIso8601String(),
        'amount': 1,
      },
      {
        'id': 's2',
        'contactId': 'exact',
        'date': now.toIso8601String(),
        'amount': 1,
        'isReturn': true,
      },
      {
        'id': 's3',
        'contactId': 'recent',
        'date': now.subtract(const Duration(days: 59)).toIso8601String(),
        'amount': 1,
      },
      {
        'id': 's4',
        'contactId': 'never',
        'date': now.toIso8601String(),
        'amount': 1,
        'isReturn': true,
      },
      {
        'id': 's5',
        'contactId': 'supplier',
        'date': now.subtract(const Duration(days: 90)).toIso8601String(),
        'amount': 1,
      },
    ],
    'returns': <dynamic>[],
    'payments': <dynamic>[],
    'expenses': <dynamic>[],
  };

  final followUps =
      (businessInsights(data, now: now)['inactiveCustomers'] as List)
          .cast<String>()
          .toSet();
  check(
    followUps.contains('Exactly 60 days'),
    'A customer at the 60-day threshold was not surfaced.',
  );
  check(
    followUps.contains('Never purchased'),
    'A return-only contact was incorrectly treated as a purchasing customer.',
  );
  check(
    !followUps.contains('Recently purchased'),
    'A customer who purchased within the last 60 days was surfaced.',
  );
  check(
    !followUps.contains('Supplier'),
    'A supplier was included in customer follow-ups.',
  );

  print('Customer follow-up alert threshold and return handling verified.');
}
