import 'dart:typed_data';

import 'package:excel_plus/excel_plus.dart' as xlsx;
import 'package:pdf/pdf.dart';
import 'package:pdf/widgets.dart' as pw;

Uint8List buildReportWorkbook(List<List<String>> rows) {
  final workbook = xlsx.Excel.createExcel();
  final sheetName = workbook.tables.keys.first;
  final sheet = workbook[sheetName];
  final headers = rows.isEmpty ? const <String>[] : rows.first;
  for (var rowIndex = 0; rowIndex < rows.length; rowIndex++) {
    final row = rows[rowIndex];
    sheet.appendRow([
      for (var column = 0; column < row.length; column++)
        _excelCell(
          row[column],
          isNumeric:
              rowIndex > 0 &&
              column < headers.length &&
              _isNumericHeader(headers[column]),
        ),
    ]);
  }
  final bytes = workbook.save();
  if (bytes == null || bytes.isEmpty) {
    throw StateError('The Excel workbook could not be generated.');
  }
  return Uint8List.fromList(bytes);
}

xlsx.CellValue _excelCell(String value, {required bool isNumeric}) {
  if (isNumeric) {
    final number = double.tryParse(value.trim());
    if (number != null && number.isFinite) return xlsx.DoubleCellValue(number);
  }
  return xlsx.TextCellValue(value);
}

bool _isNumericHeader(String header) {
  final normalized = header.toLowerCase();
  return const [
    'amount',
    'quantity',
    'price',
    'cost',
    'tax',
    'stock',
    'balance',
    'overdue',
    'debit',
    'credit',
    'value',
    'percent',
    'points',
    'paid',
    'minimum',
    'sales change',
    'sales',
    'purchases',
    'expenses',
    'receivable',
    'payable',
  ].any(normalized.contains);
}

Future<Uint8List> buildReportPdf({
  required String title,
  required List<List<String>> rows,
}) async {
  if (rows.isEmpty) throw const FormatException('There are no report rows.');
  final document = pw.Document();
  final headers = rows.first;
  final values = rows.skip(1).toList();
  document.addPage(
    pw.MultiPage(
      pageFormat: headers.length > 9
          ? PdfPageFormat.a3.landscape
          : PdfPageFormat.a4.landscape,
      margin: const pw.EdgeInsets.all(28),
      footer: (context) => pw.Align(
        alignment: pw.Alignment.centerRight,
        child: pw.Text(
          'Page ${context.pageNumber} of ${context.pagesCount}',
          style: const pw.TextStyle(fontSize: 8),
        ),
      ),
      build: (context) => [
        pw.Text(
          title,
          style: pw.TextStyle(fontSize: 18, fontWeight: pw.FontWeight.bold),
        ),
        pw.SizedBox(height: 6),
        pw.Text(
          'Generated ${DateTime.now().toLocal().toString().substring(0, 16)}',
          style: const pw.TextStyle(fontSize: 8),
        ),
        pw.SizedBox(height: 14),
        pw.TableHelper.fromTextArray(
          headers: headers,
          data: values,
          headerStyle: pw.TextStyle(
            fontSize: headers.length > 15
                ? 5
                : headers.length > 9
                ? 6
                : 8,
            fontWeight: pw.FontWeight.bold,
          ),
          cellStyle: pw.TextStyle(
            fontSize: headers.length > 15
                ? 4
                : headers.length > 9
                ? 5
                : 7,
          ),
          headerDecoration: const pw.BoxDecoration(
            color: PdfColor.fromInt(0xFFEAF0EC),
          ),
          border: pw.TableBorder.all(color: PdfColors.grey400, width: 0.4),
          cellPadding: const pw.EdgeInsets.all(4),
        ),
      ],
    ),
  );
  return document.save();
}
