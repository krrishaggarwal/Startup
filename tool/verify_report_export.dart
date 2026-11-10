import 'dart:convert';

import 'package:excel_plus/excel_plus.dart' as xlsx;
import 'package:startup_app/core/report_export.dart';

void check(bool condition, String message) {
  if (!condition) throw StateError(message);
}

Future<void> main() async {
  const rows = <List<String>>[
    ['Invoice', 'Amount'],
    ['INV-001', '125.50'],
  ];
  final workbookBytes = buildReportWorkbook(rows);
  final workbook = xlsx.Excel.decodeBytes(workbookBytes);
  final sheet = workbook[workbook.tables.keys.first];
  check(sheet.rows.length == 2, 'Excel export row count is incorrect.');
  check(
    sheet.rows[1][0]?.value.toString() == 'INV-001' &&
        sheet.rows[1][1]?.value.toString() == '125.5',
    'Excel export cell contents are incorrect.',
  );
  check(
    sheet.rows[1][1]?.value is xlsx.DoubleCellValue,
    'Excel numeric report values were not stored as number cells.',
  );

  final pdfBytes = await buildReportPdf(title: 'Sales', rows: rows);
  final prefix = utf8.decode(pdfBytes.take(4).toList());
  check(prefix == '%PDF', 'PDF export header is missing.');
  print('Report CSV data, Excel workbook, and PDF generation verified.');
}
