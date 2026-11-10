/// Returns the configured accounting-year start month, defaulting to April.
int accountingYearStartMonth(Map? business) {
  final value = business?['financialYearStart'];
  final month = value is int ? value : int.tryParse('$value');
  return month != null && month >= 1 && month <= 12 ? month : 4;
}

/// Finds the first date of the accounting year containing [date].
DateTime accountingYearStart(Map? business, {DateTime? date}) {
  final reference = date ?? DateTime.now();
  final month = accountingYearStartMonth(business);
  final year = reference.month >= month ? reference.year : reference.year - 1;
  return DateTime(year, month);
}

/// Finds the last date of the accounting year containing [date].
DateTime accountingYearEnd(Map? business, {DateTime? date}) {
  final start = accountingYearStart(business, date: date);
  return DateTime(start.year + 1, start.month, 0);
}

/// A compact label such as `2026–27` for the configured accounting year.
String accountingYearLabel(Map? business, {DateTime? date}) {
  final start = accountingYearStart(business, date: date);
  final endYear = ((start.year + 1) % 100).toString().padLeft(2, '0');
  return '${start.year}–$endYear';
}
