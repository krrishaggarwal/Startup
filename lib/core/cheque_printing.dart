import 'dart:io';
import 'dart:typed_data';

import 'package:pdf/pdf.dart';
import 'package:pdf/widgets.dart' as pw;

const defaultChequeLayout = <String, double>{
  'widthMm': 203.2,
  'heightMm': 101.6,
  'payeeX': 16,
  'payeeY': 25,
  'dateX': 158,
  'dateY': 11,
  'wordsX': 16,
  'wordsY': 48,
  'amountX': 157,
  'amountY': 68,
};

Map<String, double> normalizedChequeLayout(Map? source) {
  final result = <String, double>{};
  for (final entry in defaultChequeLayout.entries) {
    final raw = source?[entry.key];
    final value = raw is num ? raw.toDouble() : double.tryParse('$raw');
    if (source?.containsKey(entry.key) == true && (value == null || !value.isFinite)) {
      throw FormatException('Enter a measurement in millimetres for ${entry.key}.');
    }
    result[entry.key] = value != null && value.isFinite
        ? value
        : entry.value;
  }
  final width = result['widthMm']!;
  final height = result['heightMm']!;
  if (width < 140 || width > 240 || height < 60 || height > 140) {
    throw const FormatException(
      'Cheque paper size must be 140–240 mm wide and 60–140 mm high.',
    );
  }
  for (final key in const [
    'payeeX',
    'dateX',
    'wordsX',
    'amountX',
  ]) {
    if (result[key]! < 0 || result[key]! > width - 20) {
      throw FormatException('$key must fit within the cheque paper width.');
    }
  }
  for (final key in const [
    'payeeY',
    'dateY',
    'wordsY',
    'amountY',
  ]) {
    if (result[key]! < 0 || result[key]! > height - 8) {
      throw FormatException('$key must fit within the cheque paper height.');
    }
  }
  return result;
}

Map<String, String> validateChequeDetails({
  required String chequeNumber,
  required String payee,
  required double amount,
  required String chequeDate,
  required List<Map> existingPayments,
  required DateTime now,
}) {
  final cleanNumber = chequeNumber.trim();
  final cleanPayee = payee.trim();
  if (!RegExp(r'^[A-Za-z0-9][A-Za-z0-9/-]{0,39}$').hasMatch(cleanNumber)) {
    throw const FormatException(
      'Enter a cheque number using letters, digits, /, or - (up to 40 characters).',
    );
  }
  if (cleanPayee.isEmpty || cleanPayee.length > 120) {
    throw const FormatException('Enter a payee name up to 120 characters.');
  }
  if (!amount.isFinite || amount < 0.01 || amount > 999999999999.99) {
    throw const FormatException('Enter a valid cheque amount greater than zero.');
  }
  final parsedDate = DateTime.tryParse(chequeDate.trim());
  if (parsedDate == null ||
      chequeDate.trim().length < 10 ||
      parsedDate.toIso8601String().substring(0, 10) != chequeDate.trim().substring(0, 10)) {
    throw const FormatException('Choose a valid cheque date.');
  }
  final day = DateTime(parsedDate.year, parsedDate.month, parsedDate.day);
  final today = DateTime(now.year, now.month, now.day);
  if (day.isAfter(today)) {
    throw const FormatException(
      'Future-dated cheques are not available in this workflow yet.',
    );
  }
  final duplicate = existingPayments.any((payment) {
    if (payment['paymentMode'] != 'Cheque') return false;
    return '${payment['chequeNumber'] ?? ''}'.trim().toLowerCase() ==
        cleanNumber.toLowerCase();
  });
  if (duplicate) {
    throw const FormatException(
      'That cheque number is already used in this workspace.',
    );
  }
  return {
    'chequeNumber': cleanNumber,
    'chequePayee': cleanPayee,
    'chequeDate': day.toIso8601String(),
  };
}

String chequeAmountInWords(double amount, {String currencyCode = 'INR'}) {
  if (!amount.isFinite || amount < 0 || amount > 999999999999.99) {
    throw const FormatException('Amount is outside the cheque print range.');
  }
  final minorValue = (amount * 100).round();
  final major = minorValue ~/ 100;
  final minor = minorValue % 100;
  final code = currencyCode.trim().toUpperCase();
  final (majorName, minorName) = switch (code) {
    'INR' => ('Rupees', 'Paise'),
    'USD' => ('Dollars', 'Cents'),
    'EUR' => ('Euros', 'Cents'),
    'GBP' => ('Pounds', 'Pence'),
    _ => (code, 'Minor units'),
  };
  return '$majorName ${_integerWords(major)}'
      '${minor == 0 ? '' : ' and ${_integerWords(minor)} $minorName'} Only';
}

String chequeDateLabel(dynamic value) {
  final parsed = DateTime.tryParse('$value');
  if (parsed == null) throw const FormatException('The cheque date is invalid.');
  return '${parsed.day.toString().padLeft(2, '0')}/'
      '${parsed.month.toString().padLeft(2, '0')}/${parsed.year}';
}

Future<Uint8List> buildChequePrintPdf({
  required Map business,
  required Map payment,
  required Map layout,
}) async {
  final payee = '${payment['chequePayee'] ?? ''}'.trim();
  final number = '${payment['chequeNumber'] ?? ''}'.trim();
  final amount = payment['amount'] is num
      ? (payment['amount'] as num).toDouble()
      : double.tryParse('${payment['amount']}') ?? double.nan;
  final date = '${payment['chequeDate'] ?? ''}';
  if (payee.isEmpty || number.isEmpty || !amount.isFinite || amount <= 0) {
    throw const FormatException(
      'This payment is missing the payee, cheque number, or amount.',
    );
  }
  final positions = normalizedChequeLayout(layout);
  final format = PdfPageFormat(
    positions['widthMm']! * PdfPageFormat.mm,
    positions['heightMm']! * PdfPageFormat.mm,
  );
  final font = await _chequeFont();
  final bold = await _chequeFont(bold: true);
  final code = '${business['currency'] ?? 'INR'}'.trim().toUpperCase();
  final pdf = pw.Document();
  pdf.addPage(
    pw.Page(
      pageFormat: format,
      margin: pw.EdgeInsets.zero,
      theme: pw.ThemeData.withFont(base: font, bold: bold),
      build: (_) => pw.Stack(
        children: [
          _positioned(
            positions,
            'payeeX',
            'payeeY',
            width: positions['widthMm']! - positions['payeeX']! - 10,
            child: pw.Text(
              payee,
              style: pw.TextStyle(font: bold, fontSize: 11),
            ),
          ),
          _positioned(
            positions,
            'dateX',
            'dateY',
            width: positions['widthMm']! - positions['dateX']! - 5,
            child: pw.Text(
              chequeDateLabel(date),
              style: pw.TextStyle(font: bold, fontSize: 10),
            ),
          ),
          _positioned(
            positions,
            'wordsX',
            'wordsY',
            width: positions['widthMm']! - positions['wordsX']! - 10,
            child: pw.Text(
              chequeAmountInWords(amount, currencyCode: code),
              style: pw.TextStyle(font: bold, fontSize: 9),
            ),
          ),
          _positioned(
            positions,
            'amountX',
            'amountY',
            width: positions['widthMm']! - positions['amountX']! - 5,
            child: pw.Text(
              '$code ${amount.toStringAsFixed(2)}/-',
              style: pw.TextStyle(font: bold, fontSize: 10),
            ),
          ),
        ],
      ),
    ),
  );
  return pdf.save();
}

pw.Widget _positioned(
  Map<String, double> positions,
  String xKey,
  String yKey, {
  required double width,
  required pw.Widget child,
}) => pw.Positioned(
  left: positions[xKey]! * PdfPageFormat.mm,
  top: positions[yKey]! * PdfPageFormat.mm,
  child: pw.SizedBox(
    width: width * PdfPageFormat.mm,
    child: pw.LayoutBuilder(builder: (context, constraints) {
      child.layout(context, pw.BoxConstraints(maxWidth: width * PdfPageFormat.mm), parentUsesSize: true);
      final availableHeight = (positions['heightMm']! - positions[yKey]! - 2).clamp(0, 12);
      if (child.box == null || child.box!.height > availableHeight * PdfPageFormat.mm) {
        throw const FormatException('Cheque text exceeds its print area. Adjust field positions or paper size in Settings.');
      }
      return child;
    }),
  ),
);

Future<pw.Font> _chequeFont({bool bold = false}) async {
  final path = bold
      ? r'C:\Windows\Fonts\segoeuib.ttf'
      : r'C:\Windows\Fonts\segoeui.ttf';
  final file = File(path);
  if (Platform.isWindows && await file.exists()) {
    return pw.Font.ttf(ByteData.sublistView(await file.readAsBytes()));
  }
  return bold ? pw.Font.helveticaBold() : pw.Font.helvetica();
}

String _integerWords(int value) {
  const ones = [
    'Zero',
    'One',
    'Two',
    'Three',
    'Four',
    'Five',
    'Six',
    'Seven',
    'Eight',
    'Nine',
    'Ten',
    'Eleven',
    'Twelve',
    'Thirteen',
    'Fourteen',
    'Fifteen',
    'Sixteen',
    'Seventeen',
    'Eighteen',
    'Nineteen',
  ];
  const tens = [
    '',
    '',
    'Twenty',
    'Thirty',
    'Forty',
    'Fifty',
    'Sixty',
    'Seventy',
    'Eighty',
    'Ninety',
  ];
  if (value < 20) return ones[value];
  if (value < 100) {
    final remainder = value % 10;
    return '${tens[value ~/ 10]}${remainder == 0 ? '' : ' ${ones[remainder]}'}';
  }
  if (value < 1000) {
    final remainder = value % 100;
    return '${ones[value ~/ 100]} Hundred'
        '${remainder == 0 ? '' : ' ${_integerWords(remainder)}'}';
  }
  for (final (size, label) in const [
    (10000000, 'Crore'),
    (100000, 'Lakh'),
    (1000, 'Thousand'),
  ]) {
    if (value >= size) {
      final remainder = value % size;
      return '${_integerWords(value ~/ size)} $label'
          '${remainder == 0 ? '' : ' ${_integerWords(remainder)}'}';
    }
  }
  return 'Zero';
}
