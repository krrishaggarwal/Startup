double customerReceivables(Iterable contacts) =>
    _total(contacts, type: 'Customer', predicate: (balance) => balance > 0);

double customerAdvances(Iterable contacts) => _total(
  contacts,
  type: 'Customer',
  predicate: (balance) => balance < 0,
  absolute: true,
);

double supplierPayables(Iterable contacts) => _total(
  contacts,
  type: 'Supplier',
  predicate: (balance) => balance < 0,
  absolute: true,
);

double supplierAdvances(Iterable contacts) =>
    _total(contacts, type: 'Supplier', predicate: (balance) => balance > 0);

double _total(
  Iterable contacts, {
  required String type,
  required bool Function(double) predicate,
  bool absolute = false,
}) {
  var total = 0.0;
  for (final raw in contacts) {
    if (raw is! Map || raw['type'] != type) continue;
    final value = raw['balance'];
    final balance = value is num
        ? value.toDouble()
        : double.tryParse('$value') ?? 0;
    if (!balance.isFinite || !predicate(balance)) continue;
    total += absolute ? balance.abs() : balance;
  }
  return (total * 100).roundToDouble() / 100;
}
