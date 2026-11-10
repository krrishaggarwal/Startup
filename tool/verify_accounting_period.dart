import 'package:startup_app/core/accounting_period.dart';

void check(bool condition, String message) {
  if (!condition) throw StateError(message);
}

void main() {
  final april = {'financialYearStart': 4};
  check(
    accountingYearStart(april, date: DateTime(2026, 3, 31)) ==
        DateTime(2025, 4),
    'April-based accounting year did not roll back before April.',
  );
  check(
    accountingYearEnd(april, date: DateTime(2026, 3, 31)) ==
        DateTime(2026, 3, 31),
    'April-based accounting year end is incorrect.',
  );
  check(
    accountingYearLabel(april, date: DateTime(2026, 4, 1)) == '2026–27',
    'Accounting year label is incorrect.',
  );

  final october = {'financialYearStart': 10};
  check(
    accountingYearStart(october, date: DateTime(2026, 9, 30)) ==
        DateTime(2025, 10),
    'Custom accounting year did not roll back before its configured month.',
  );
  check(
    accountingYearStart(october, date: DateTime(2026, 10, 1)) ==
        DateTime(2026, 10),
    'Custom accounting year did not start in its configured month.',
  );
  check(
    accountingYearStart({'financialYearStart': 13}, date: DateTime(2026, 3)) ==
        DateTime(2025, 4),
    'Invalid configured month should use the April default.',
  );
  check(
    accountingYearStart(null, date: DateTime(2026, 3)) == DateTime(2025, 4),
    'Missing business profile should use the April default.',
  );

  print('Accounting year helpers passed configured-month boundary checks.');
}
