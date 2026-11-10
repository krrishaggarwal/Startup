import 'package:startup_app/core/contact_balances.dart';

void check(bool condition, String message) {
  if (!condition) throw StateError(message);
}

void main() {
  final contacts = <Map<String, dynamic>>[
    {'type': 'Customer', 'balance': 125.50},
    {'type': 'Customer', 'balance': -20.25},
    {'type': 'Customer', 'balance': 0},
    {'type': 'Supplier', 'balance': -80.75},
    {'type': 'Supplier', 'balance': 15.25},
    {'type': 'Supplier', 'balance': 0},
    {'type': 'Customer', 'balance': double.infinity},
  ];
  check(customerReceivables(contacts) == 125.50, 'Customer dues are wrong.');
  check(customerAdvances(contacts) == 20.25, 'Customer advances are wrong.');
  check(supplierPayables(contacts) == 80.75, 'Supplier payables are wrong.');
  check(supplierAdvances(contacts) == 15.25, 'Supplier advances are wrong.');
  print('Customer and supplier due/advance totals passed.');
}
