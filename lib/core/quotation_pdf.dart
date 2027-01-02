import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:pdf/pdf.dart';
import 'package:pdf/widgets.dart' as pw;

/// A non-posting offer rendered from the saved quotation snapshot.
class QuotationPdf {
  const QuotationPdf();

  Future<Uint8List> build({
    required Map<String, dynamic> business,
    required Map<String, dynamic> quotation,
    bool proforma = false,
  }) async {
    final items = (quotation['items'] as List? ?? const [])
        .whereType<Map>()
        .toList();
    if (items.isEmpty) throw const FormatException('Quotation has no items.');
    final logo = decodeBusinessLogo(business['logoPng']);
    final pdf = pw.Document();
    Future<pw.Font> font(bool bold) async {
      final file = File(
        bold
            ? r'C:\Windows\Fonts\segoeuib.ttf'
            : r'C:\Windows\Fonts\segoeui.ttf',
      );
      if (Platform.isWindows && await file.exists()) {
        return pw.Font.ttf(ByteData.sublistView(await file.readAsBytes()));
      }
      return bold ? pw.Font.helveticaBold() : pw.Font.helvetica();
    }

    final regular = await font(false);
    final bold = await font(true);
    final dark = PdfColor.fromHex('#17324D');
    final accent = PdfColor.fromHex('#197D82');
    String money(Object? value) =>
        'INR ${(value is num ? value : 0).toStringAsFixed(2)}';
    String field(Object? value) => '${value ?? ''}'.trim();
    pw.Widget total(String name, Object? amount, {bool emphasis = false}) =>
        pw.Padding(
          padding: const pw.EdgeInsets.symmetric(vertical: 3),
          child: pw.Row(
            children: [
              pw.Expanded(
                child: pw.Text(
                  name,
                  style: pw.TextStyle(
                    fontWeight: emphasis
                        ? pw.FontWeight.bold
                        : pw.FontWeight.normal,
                  ),
                ),
              ),
              pw.Text(
                money(amount),
                style: pw.TextStyle(
                  fontWeight: emphasis
                      ? pw.FontWeight.bold
                      : pw.FontWeight.normal,
                ),
              ),
            ],
          ),
        );
    pdf.addPage(
      pw.MultiPage(
        theme: pw.ThemeData.withFont(base: regular, bold: bold),
        pageFormat: PdfPageFormat.a4,
        margin: const pw.EdgeInsets.all(36),
        footer: (context) => pw.Align(
          alignment: pw.Alignment.centerRight,
          child: pw.Text(
            '${proforma ? 'Proforma' : 'Quotation'} · Page ${context.pageNumber} of ${context.pagesCount}',
            style: const pw.TextStyle(fontSize: 8),
          ),
        ),
        build: (_) => [
          pw.Row(
            crossAxisAlignment: pw.CrossAxisAlignment.start,
            children: [
              if (logo != null) ...[
                pw.Image(
                  pw.MemoryImage(logo),
                  width: 95,
                  height: 60,
                  fit: pw.BoxFit.contain,
                ),
                pw.SizedBox(width: 14),
              ],
              pw.Expanded(
                child: pw.Column(
                  crossAxisAlignment: pw.CrossAxisAlignment.start,
                  children: [
                    pw.Text(
                      field(quotation['business']).isEmpty
                          ? field(business['name'])
                          : field(quotation['business']),
                      style: pw.TextStyle(
                        fontSize: 19,
                        fontWeight: pw.FontWeight.bold,
                        color: dark,
                      ),
                    ),
                    if (field(business['address']).isNotEmpty)
                      pw.Text(field(business['address'])),
                    if (field(business['phone']).isNotEmpty)
                      pw.Text('Phone: ${field(business['phone'])}'),
                    if (field(quotation['businessGstin']).isNotEmpty)
                      pw.Text('GSTIN: ${field(quotation['businessGstin'])}'),
                  ],
                ),
              ),
              pw.Text(
                proforma ? 'PROFORMA INVOICE' : 'QUOTATION',
                style: pw.TextStyle(
                  fontSize: 18,
                  fontWeight: pw.FontWeight.bold,
                  color: accent,
                ),
              ),
            ],
          ),
          pw.SizedBox(height: 15),
          pw.Divider(color: accent),
          pw.Text(
            '${proforma ? 'Proforma' : 'Quotation'} no.: ${field(quotation['number'])}',
          ),
          pw.Text('Date: ${field(quotation['date']).split('T').first}'),
          pw.Text('Valid until: ${field(quotation['validUntil'])}'),
          pw.SizedBox(height: 12),
          pw.Text(
            'Prepared for: ${field(quotation['contact'])}',
            style: pw.TextStyle(fontWeight: pw.FontWeight.bold),
          ),
          if (field(quotation['contactAddress']).isNotEmpty)
            pw.Text(field(quotation['contactAddress'])),
          if (field(quotation['contactGstin']).isNotEmpty)
            pw.Text('Customer GSTIN: ${field(quotation['contactGstin'])}'),
          if (field(quotation['contactGstState']).isNotEmpty)
            pw.Text(
              'Customer GST state: ${field(quotation['contactGstState'])}',
            ),
          pw.SizedBox(height: 15),
          pw.TableHelper.fromTextArray(
            headers: const [
              'Item / SKU',
              'Qty',
              'Rate',
              'Discount',
              'Taxable',
              'GST %',
              'Tax',
              'Total',
            ],
            data: items
                .map(
                  (line) => [
                    '${field(line['product'])}\n${field(line['sku'])}',
                    '${field(line['quantity'])} ${field(line['unit'])}',
                    money(line['unitPrice']),
                    money(line['discount']),
                    money(line['taxable']),
                    '${field(line['taxRate'])}%',
                    money(line['tax']),
                    money(line['amount']),
                  ],
                )
                .toList(),
            headerDecoration: pw.BoxDecoration(color: dark),
            headerStyle: pw.TextStyle(
              color: PdfColors.white,
              fontWeight: pw.FontWeight.bold,
              fontSize: 8,
            ),
            cellStyle: const pw.TextStyle(fontSize: 8),
            cellPadding: const pw.EdgeInsets.all(5),
            border: pw.TableBorder.all(color: PdfColors.grey300, width: .4),
          ),
          pw.SizedBox(height: 12),
          pw.Align(
            alignment: pw.Alignment.centerRight,
            child: pw.SizedBox(
              width: 220,
              child: pw.Column(
                children: [
                  total(
                    'Gross value',
                    (quotation['subtotal'] as num? ?? 0) +
                        (quotation['discount'] as num? ?? 0),
                  ),
                  total('Discount', quotation['discount']),
                  total('Taxable value', quotation['subtotal']),
                  total('CGST', quotation['cgst']),
                  total('SGST', quotation['sgst']),
                  total('IGST', quotation['igst']),
                  total('Total tax', quotation['tax']),
                  pw.Divider(),
                  total(
                    proforma ? 'Proforma total' : 'Quotation total',
                    quotation['amount'],
                    emphasis: true,
                  ),
                ],
              ),
            ),
          ),
          if (field(quotation['note']).isNotEmpty) ...[
            pw.SizedBox(height: 12),
            pw.Text(
              'Notes',
              style: pw.TextStyle(fontWeight: pw.FontWeight.bold),
            ),
            pw.Text(field(quotation['note'])),
          ],
          pw.SizedBox(height: 15),
          pw.Text(
            'Offer valid through ${field(quotation['validUntil'])}. This ${proforma ? 'proforma' : 'quotation'} is not a tax invoice or a payment request.',
            style: const pw.TextStyle(fontSize: 9),
          ),
        ],
      ),
    );
    return pdf.save();
  }
}

Uint8List? decodeBusinessLogo(Object? encoded) {
  if (encoded == null || '$encoded'.isEmpty) return null;
  if (encoded is! String || encoded.length > 700000) {
    throw const FormatException('Invalid business logo.');
  }
  late Uint8List bytes;
  try {
    bytes = base64Decode(encoded);
  } catch (_) {
    throw const FormatException('Invalid business logo.');
  }
  if (bytes.length > 512000 ||
      bytes.length < 24 ||
      bytes[0] != 0x89 ||
      bytes[1] != 0x50 ||
      bytes[2] != 0x4e ||
      bytes[3] != 0x47) {
    throw const FormatException('Invalid business logo.');
  }
  return bytes;
}
