/// Validates and scales cost-centre allocations attached to income and expense
/// postings. An empty list means the posting is intentionally unallocated.
List<Map<String, dynamic>> validateCostAllocations(
  Map data,
  List rawAllocations,
  double targetAmount,
) {
  if (!targetAmount.isFinite || targetAmount < 0) {
    throw const FormatException('The cost allocation amount is invalid.');
  }
  if (rawAllocations.isEmpty) return <Map<String, dynamic>>[];
  final categories = (data['costCategories'] as List? ?? const [])
      .whereType<Map>()
      .where((category) => category['active'] != false)
      .map((category) => '${category['id'] ?? ''}')
      .where((id) => id.isNotEmpty)
      .toSet();
  final centres = (data['costCenters'] as List? ?? const [])
      .whereType<Map>()
      .where(
        (centre) =>
            centre['active'] != false &&
            categories.contains('${centre['categoryId'] ?? ''}'),
      )
      .map((centre) => '${centre['id'] ?? ''}')
      .where((id) => id.isNotEmpty)
      .toSet();
  final seen = <String>{};
  final result = <Map<String, dynamic>>[];
  var allocated = 0.0;
  for (final raw in rawAllocations) {
    if (raw is! Map) {
      throw const FormatException('A cost allocation entry is invalid.');
    }
    final id = '${raw['centerId'] ?? ''}'.trim();
    final amount = _amount(raw['amount']);
    if (!centres.contains(id)) {
      throw const FormatException(
        'Choose an active cost centre for each allocation.',
      );
    }
    if (!seen.add(id)) {
      throw const FormatException(
        'Each cost centre can appear only once in an allocation.',
      );
    }
    if (!amount.isFinite || amount <= 0) {
      throw const FormatException(
        'Every cost centre allocation must be greater than zero.',
      );
    }
    final rounded = _money(amount);
    result.add({'centerId': id, 'amount': rounded});
    allocated += rounded;
  }
  allocated = _money(allocated);
  if ((allocated - _money(targetAmount)).abs() > 0.009) {
    throw FormatException(
      'Cost centre allocations must total ${_money(targetAmount).toStringAsFixed(2)}.',
    );
  }
  return result;
}

/// Reallocates an existing split proportionally to a new posting amount. The
/// last row absorbs rounding so the returned allocations always balance.
List<Map<String, dynamic>> scaleCostAllocations(
  List rawAllocations, {
  required double targetAmount,
}) {
  if (!targetAmount.isFinite || targetAmount < 0) {
    throw const FormatException('The cost allocation amount is invalid.');
  }
  final allocations = rawAllocations.whereType<Map>().toList();
  if (allocations.isEmpty || targetAmount == 0) {
    return <Map<String, dynamic>>[];
  }
  final amounts = allocations.map((row) => _amount(row['amount'])).toList();
  if (amounts.any((amount) => !amount.isFinite || amount <= 0)) {
    throw const FormatException('The saved cost allocation is invalid.');
  }
  final total = amounts.fold<double>(0, (sum, amount) => sum + amount);
  if (!total.isFinite || total <= 0) {
    throw const FormatException('The saved cost allocation is invalid.');
  }
  final target = _money(targetAmount);
  var assigned = 0.0;
  final result = <Map<String, dynamic>>[];
  for (var index = 0; index < allocations.length; index++) {
    final amount = index == allocations.length - 1
        ? _money(target - assigned)
        : _money(target * amounts[index] / total);
    if (amount > 0) {
      result.add({
        'centerId': '${allocations[index]['centerId']}',
        'amount': amount,
      });
      assigned = _money(assigned + amount);
    }
  }
  return result;
}

double _amount(dynamic value) => value is num
    ? value.toDouble()
    : double.tryParse('${value ?? ''}'.replaceAll(',', '').trim()) ??
          double.nan;

double _money(double amount) => (amount * 100).roundToDouble() / 100;
