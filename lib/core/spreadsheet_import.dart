import 'package:excel_plus/excel_plus.dart' as xlsx;

/// Reads the first non-empty worksheet from an Excel workbook into row values.
List<List<String>> parseExcelRows(List<int> bytes) {
  final workbook = xlsx.Excel.decodeBytes(bytes);
  final sheet = workbook.tables.values
      .where(
        (candidate) => candidate.rows.any(
          (row) => row.any(
            (cell) => cell?.value?.toString().trim().isNotEmpty ?? false,
          ),
        ),
      )
      .firstOrNull;
  if (sheet == null) {
    throw const FormatException('The workbook has no non-empty worksheet.');
  }
  return sheet.rows
      .map(
        (row) => row.map((cell) {
          final value = cell?.value;
          if (value is xlsx.FormulaCellValue) return value.cachedValue ?? '';
          return value?.toString() ?? '';
        }).toList(),
      )
      .where((row) => row.any((cell) => cell.trim().isNotEmpty))
      .toList();
}
