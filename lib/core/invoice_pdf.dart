import 'dart:io';
import 'dart:typed_data';

import 'package:pdf/pdf.dart';
import 'package:pdf/widgets.dart' as pw;

PdfPageFormat thermalInvoicePageFormat({
  double widthMm = 80,
  double marginMm = 4,
}) {
  final width = widthMm == 58 ? 58.0 : 80.0;
  final margin = marginMm.clamp(0, 8).toDouble();
  return PdfPageFormat(
    width * PdfPageFormat.mm,
    200 * PdfPageFormat.mm,
    marginAll: margin * PdfPageFormat.mm,
  );
}

/// Builds printable A4 or thermal-width sales and purchase documents.
class InvoicePdf {
  const InvoicePdf();

  Future<Uint8List> build({
    required Map<String, dynamic> business,
    required Map<String, dynamic> document,
    required Map<String, dynamic> contact,
    required String documentKind,
    required String currency,
    bool thermal = false,
    double thermalWidthMm = 80,
    double thermalMarginMm = 4,
  }) async {
    final pdf = pw.Document();
    final font = await _font();
    final bold = await _font(bold: true);
    final items = (document['items'] as List? ?? const [])
        .whereType<Map>()
        .toList();
    final documentCurrency =
        '${document['currency'] ?? currency}'.trim().toUpperCase();
    final isForeignCurrency = documentCurrency != currency.toUpperCase();
    final issuerGstin =
        '${document['businessGstin'] ?? business['gstin'] ?? ''}'.trim();
    final issuerAddress =
        '${document['businessAddress'] ?? business['address'] ?? ''}'.trim();
    final isCreditNote = documentKind == 'Credit note';
    final isDebitNote = documentKind == 'Debit note';
    final isReturnNote = isCreditNote || isDebitNote;
    final irnResponse = document['irnResponse'] as Map?;
    final signedQrCode = '${irnResponse?['signedQrCode'] ?? ''}'.trim();
    final ewayBill = document['ewayBillDetails'] as Map?;
    double value(Map row, String baseKey, String foreignKey) => _n(
      isForeignCurrency ? (row[foreignKey] ?? row[baseKey]) : row[baseKey],
    );
    final taxableSubtotal = isReturnNote
        ? items.fold<double>(
            0,
            (sum, line) =>
                sum +
                value(
                  line,
                  'taxable',
                  'foreignTaxable',
                ),
          )
        : value(document, 'subtotal', 'foreignSubtotal');
    final pageFormat = thermal
        ? thermalInvoicePageFormat(
            widthMm: thermalWidthMm,
            marginMm: thermalMarginMm,
          )
        : PdfPageFormat.a4;
    String money(dynamic value) => '$documentCurrency ${_amount(value)}';
    String lineMoney(Map line, String baseKey, String foreignKey) =>
        money(value(line, baseKey, foreignKey));
    pdf.addPage(
      pw.MultiPage(
        pageFormat: pageFormat,
        theme: pw.ThemeData.withFont(base: font, bold: bold),
        margin: thermal
            ? pw.EdgeInsets.all(pageFormat.marginLeft)
            : const pw.EdgeInsets.all(32),
        footer: (context) => pw.Container(
          alignment: pw.Alignment.centerRight,
          margin: const pw.EdgeInsets.only(top: 8),
          child: pw.Text(
            'Page ${context.pageNumber} of ${context.pagesCount}',
            style: const pw.TextStyle(fontSize: 8),
          ),
        ),
        build: (context) => [
          pw.Text(
            '${business['name'] ?? 'Business'}',
            style: pw.TextStyle(font: bold, fontSize: thermal ? 15 : 21),
          ),
          if (issuerAddress.isNotEmpty)
            pw.Text(issuerAddress, style: const pw.TextStyle(fontSize: 9)),
          if ('${business['phone'] ?? ''}'.trim().isNotEmpty)
            pw.Text(
              'Phone: ${business['phone']}',
              style: const pw.TextStyle(fontSize: 9),
            ),
          if (issuerGstin.isNotEmpty)
            pw.Text(
              'GSTIN: $issuerGstin',
              style: const pw.TextStyle(fontSize: 9),
            ),
          pw.SizedBox(height: 12),
          pw.Divider(),
          pw.Text(
            document['legacyImported'] == true
                ? 'HISTORICAL ${documentKind.toUpperCase()} RECORD · IMPORTED FROM TALLY'
                : isCreditNote
                ? 'GST CREDIT NOTE'
                : isDebitNote
                ? 'PURCHASE DEBIT NOTE'
                : documentKind == 'Sale'
                ? issuerGstin.isEmpty
                      ? 'INVOICE'
                      : 'TAX INVOICE'
                : 'PURCHASE RECORD',
            style: pw.TextStyle(font: bold, fontSize: thermal ? 12 : 16),
          ),
          pw.SizedBox(height: 5),
          pw.Text('Number: ${document['number'] ?? '—'}'),
          if (document['sourceVoucherNumber'] != null)
            pw.Text(
              'Tally source: ${document['sourceVoucherType'] ?? 'Voucher'} ${document['sourceVoucherNumber']}',
            ),
          pw.Text('Date: ${_date(document['date'])}'),
          if (isForeignCurrency)
            pw.Text(
              'Accounting base: $currency ${_amount(document['amount'])} · '
              'Rate: 1 $documentCurrency = ${_amount(document['exchangeRate'])} $currency',
              style: const pw.TextStyle(fontSize: 8),
            ),
          pw.SizedBox(height: 8),
          pw.Text(
            documentKind == 'Sale' || isCreditNote
                ? 'Bill to: ${contact['name'] ?? '—'}'
                : 'Supplier: ${contact['name'] ?? '—'}',
            style: pw.TextStyle(font: bold),
          ),
          if ('${contact['address'] ?? ''}'.trim().isNotEmpty)
            pw.Text('${contact['address']}'),
          if ('${contact['gstin'] ?? ''}'.trim().isNotEmpty)
            pw.Text('GSTIN: ${contact['gstin']}'),
          if ('${contact['gstState'] ?? ''}'.trim().isNotEmpty)
            pw.Text('Place of supply / state code: ${contact['gstState']}'),
          pw.SizedBox(height: 12),
          if (isReturnNote) ...[
            pw.Text(
              'Original ${isCreditNote ? 'invoice' : 'purchase'}: ${document['originalNumber'] ?? '—'}',
            ),
            pw.SizedBox(height: 8),
          ],
          if (thermal) ...[
            pw.Divider(),
            ...items.map(
              (line) => pw.Padding(
                padding: const pw.EdgeInsets.symmetric(vertical: 4),
                child: pw.Column(
                  crossAxisAlignment: pw.CrossAxisAlignment.start,
                  children: [
                    pw.Text(
                      '${line['product'] ?? 'Item'}',
                      style: pw.TextStyle(font: bold),
                    ),
                    pw.Text(
                      'HSN ${line['hsn'] ?? '—'} · Qty ${line['quantity'] ?? 0} × ${lineMoney(line, 'unitPrice', 'foreignUnitPrice')}',
                    ),
                    pw.Text(
                      '${line['gstTreatment'] ?? (_n(line['taxRate']) == 0 ? 'Nil-rated' : 'Taxable')} · ${line['taxType'] ?? 'Unclassified'} ${lineMoney(line, 'tax', 'foreignTax')} · Total ${lineMoney(line, 'amount', 'foreignAmount')}',
                    ),
                  ],
                ),
              ),
            ),
            pw.Divider(),
          ] else
            pw.TableHelper.fromTextArray(
              headers: const [
                'HSN',
                'Item',
                'Qty',
                'Rate',
                'Disc.',
                'GST %',
                'GST treatment / type',
                'Tax',
                'Amount',
              ],
              data: items
                  .map(
                    (line) => [
                      '${line['hsn'] ?? '—'}',
                      '${line['product'] ?? 'Item'}',
                      '${line['quantity'] ?? 0} ${line['unit'] ?? ''}',
                      lineMoney(line, 'unitPrice', 'foreignUnitPrice'),
                      lineMoney(line, 'discount', 'foreignDiscount'),
                      '${_amount(line['taxRate'])}%',
                      '${line['gstTreatment'] ?? (_n(line['taxRate']) == 0 ? 'Nil-rated' : 'Taxable')} · ${line['taxType'] ?? 'Unclassified'}',
                      lineMoney(line, 'tax', 'foreignTax'),
                      lineMoney(line, 'amount', 'foreignAmount'),
                    ],
                  )
                  .toList(),
              headerStyle: pw.TextStyle(font: bold, fontSize: 8),
              cellStyle: const pw.TextStyle(fontSize: 8),
              headerDecoration: const pw.BoxDecoration(
                color: PdfColors.grey300,
              ),
              border: pw.TableBorder.all(color: PdfColors.grey500, width: 0.4),
              cellPadding: const pw.EdgeInsets.all(5),
            ),
          pw.SizedBox(height: 12),
          if (isReturnNote)
            _totalRow('Taxable value', money(taxableSubtotal), bold)
          else ...[
            _totalRow(
              'Gross value',
              money(taxableSubtotal + value(document, 'discount', 'foreignDiscount')),
              font,
            ),
            if (value(document, 'discount', 'foreignDiscount') > 0)
              _totalRow('Discount', money(value(document, 'discount', 'foreignDiscount')), font),
            _totalRow('Taxable value', money(taxableSubtotal), bold),
          ],
          _totalRow('CGST', money(value(document, 'cgst', 'foreignCgst')), font),
          _totalRow('SGST', money(value(document, 'sgst', 'foreignSgst')), font),
          _totalRow('IGST', money(value(document, 'igst', 'foreignIgst')), font),
          _totalRow('Total tax', money(value(document, 'tax', 'foreignTax')), font),
          if (_n(document['otherCharges']) != 0)
            _totalRow(
              _n(document['otherCharges']) > 0
                  ? 'Other charges'
                  : 'Other adjustment',
              money(_n(document['otherCharges']).abs()),
              font,
            ),
          pw.Divider(),
          _totalRow(
            'Grand total',
            money(value(document, 'amount', 'foreignAmount')),
            bold,
            large: true,
          ),
          if (!isCreditNote) ...[
            _totalRow(
              document['legacyImported'] == true
                  ? 'Paid (not migrated)'
                  : 'Paid',
              document['legacyImported'] == true
                  ? 'Not migrated'
                  : money(value(document, 'paid', 'foreignPaid')),
              font,
            ),
            _totalRow(
              'Balance due',
              document['legacyImported'] == true
                  ? 'Not migrated'
                  : money(isForeignCurrency
                      ? (_n(document['foreignAmount']) -
                              _n(document['foreignReturnedAmount']) -
                              _n(document['foreignPaid']))
                          .clamp(0, double.infinity)
                          .toDouble()
                      : (_n(document['amount']) -
                              _n(document['returnedAmount']) -
                              _n(document['paid']))
                          .clamp(0, double.infinity)
                          .toDouble(),
                    ),
              font,
            ),
          ],
          pw.SizedBox(height: 10),
          if (!isCreditNote)
            pw.Text(
              document['legacyImported'] == true
                  ? 'Payment mode: Not migrated'
                  : 'Payment mode: ${document['paymentMode'] ?? '—'}',
            ),
          if (!isCreditNote) pw.Text('Status: ${document['status'] ?? '—'}'),
          if (irnResponse != null) ...[
            pw.SizedBox(height: 10),
            pw.Divider(),
            pw.Text('IRP E-INVOICE', style: pw.TextStyle(font: bold)),
            pw.Text('IRN: ${irnResponse['irn']}'),
            pw.Text('Acknowledgement no.: ${irnResponse['ackNumber']}'),
            pw.Text('Acknowledgement date: ${irnResponse['ackDate']}'),
            if (signedQrCode.isNotEmpty)
              pw.Center(
                child: pw.BarcodeWidget(
                  barcode: pw.Barcode.qrCode(),
                  data: signedQrCode,
                  width: thermal ? (thermalWidthMm == 58 ? 48 : 72) : 96,
                  height: thermal ? (thermalWidthMm == 58 ? 48 : 72) : 96,
                  drawText: false,
                ),
              ),
            if (irnResponse['signatureVerifiedLocally'] != true)
              pw.Text(
                'Imported signed response. Verify the signature through GSTN/IRP.',
                style: const pw.TextStyle(fontSize: 7),
              ),
          ],
          if (ewayBill != null) ...[
            pw.SizedBox(height: 8),
            pw.Divider(),
            pw.Text('E-WAY BILL', style: pw.TextStyle(font: bold)),
            pw.Text('E-Way Bill no.: ${ewayBill['ewayBillNo']}'),
            pw.Text('Generated: ${ewayBill['ewayBillDate'] ?? '—'}'),
            pw.Text('Valid until: ${ewayBill['validUpto'] ?? '—'}'),
          ],
          pw.SizedBox(height: 18),
          if (document['legacyImported'] == true)
            pw.Text(
              'Imported historical record. Payment settlement and original ledger allocation were not migrated.',
              style: const pw.TextStyle(fontSize: 8),
            ),
          pw.Text(
            isCreditNote
                ? 'Credit note issued for goods or services returned against the original invoice.'
                : 'Thank you for your business.',
            style: const pw.TextStyle(fontSize: 9),
          ),
        ],
      ),
    );
    return pdf.save();
  }

  Future<pw.Font> _font({bool bold = false}) async {
    final path = bold
        ? r'C:\Windows\Fonts\segoeuib.ttf'
        : r'C:\Windows\Fonts\segoeui.ttf';
    final file = File(path);
    if (Platform.isWindows && await file.exists()) {
      return pw.Font.ttf(ByteData.sublistView(await file.readAsBytes()));
    }
    return bold ? pw.Font.helveticaBold() : pw.Font.helvetica();
  }
}

pw.Widget _totalRow(
  String label,
  String value,
  pw.Font font, {
  bool large = false,
}) => pw.Padding(
  padding: const pw.EdgeInsets.symmetric(vertical: 2),
  child: pw.Row(
    mainAxisAlignment: pw.MainAxisAlignment.spaceBetween,
    children: [
      pw.Text(
        label,
        style: pw.TextStyle(font: font, fontSize: large ? 12 : 9),
      ),
      pw.Text(
        value,
        style: pw.TextStyle(font: font, fontSize: large ? 12 : 9),
      ),
    ],
  ),
);

double _n(dynamic value) =>
    value is num ? value.toDouble() : double.tryParse('$value') ?? 0;
String _amount(dynamic value) => _n(value).toStringAsFixed(2);
String _date(dynamic value) {
  final date = DateTime.tryParse('$value');
  if (date == null) return '—';
  return '${date.day.toString().padLeft(2, '0')}/${date.month.toString().padLeft(2, '0')}/${date.year}';
}
