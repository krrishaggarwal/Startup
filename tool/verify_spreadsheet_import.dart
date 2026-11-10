import 'package:excel_plus/excel_plus.dart';
import 'package:startup_app/core/spreadsheet_import.dart';

void main() {
  final workbook = Excel.createExcel();
  final sheet = workbook[workbook.getDefaultSheet()!];
  sheet.updateCell(CellIndex.indexByString('A1'), TextCellValue('Product'));
  sheet.updateCell(CellIndex.indexByString('B1'), TextCellValue('Stock'));
  sheet.updateCell(CellIndex.indexByString('A2'), TextCellValue('Flour'));
  sheet.updateCell(CellIndex.indexByString('B2'), DoubleCellValue(12.5));
  final bytes = workbook.save();
  if (bytes == null) throw StateError('Could not create XLSX fixture.');
  final rows = parseExcelRows(bytes);
  if (rows.length != 2 ||
      rows[0][0] != 'Product' ||
      rows[1][0] != 'Flour' ||
      rows[1][1] != '12.5') {
    throw StateError('Excel rows were not imported correctly: $rows');
  }
  print('Verified XLSX headers, text, and numeric cells.');
}
