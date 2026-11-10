import 'package:crypto/crypto.dart';

import 'dart:convert';

import 'gst_registrations.dart';

/// Builds a B2B invoice request in the notified IRP 1.1 JSON shape.
/// The caller must still validate and submit it through an authorized IRP.
Map<String, dynamic> buildIrpInvoicePayload({
  required Map<String, dynamic> business,
  required Map<String, dynamic> invoice,
  required Map<String, dynamic> buyer,
  Iterable<Map> existingDocuments = const [],
  Iterable<Map> products = const [],
  String documentType = 'INV',
}) {
  if (!{'INV', 'CRN', 'DBN'}.contains(documentType)) {
    throw const FormatException('Choose INV, CRN, or DBN document type.');
  }
  if (invoice['legacyImported'] == true) {
    throw const FormatException(
      'Imported invoice history cannot be sent for IRN generation.',
    );
  }
  final invoiceNumber = '${invoice['number'] ?? ''}'.trim();
  if (invoiceNumber.isEmpty ||
      invoiceNumber.length > 16 ||
      !RegExp(r'^[A-Z0-9/-]+$').hasMatch(invoiceNumber) ||
      RegExp(r'^(0|/|-)').hasMatch(invoiceNumber)) {
    throw const FormatException(
      'The document number must use at most 16 uppercase letters, numbers, hyphens, or slashes, and cannot start with 0, - or /.',
    );
  }
  final date = DateTime.tryParse('${invoice['date'] ?? ''}');
  if (date == null) {
    throw const FormatException('The invoice date is invalid.');
  }
  final financialYearStart = date.month >= 4 ? date.year : date.year - 1;
  if (!isValidGstin('${buyer['gstin'] ?? ''}')) {
    throw const FormatException(
      'IRP JSON export currently supports registered B2B buyers with a valid GSTIN.',
    );
  }
  final gstin = '${invoice['businessGstin'] ?? business['gstin'] ?? ''}'
      .trim()
      .toUpperCase();
  if (!isValidGstin(gstin)) {
    throw const FormatException('Add a valid seller GSTIN before export.');
  }
  final registration = gstRegistrationsForBusiness(business)
      .where((entry) => entry['gstin'] == gstin)
      .firstOrNull;
  if (registration == null) {
    throw const FormatException(
      'The invoice seller GSTIN is not in the business registrations.',
    );
  }
  final normalizedNumber = invoiceNumber.toUpperCase();
  final duplicate = existingDocuments.any((document) {
    if (document['id'] == invoice['id']) return false;
    final otherDate = DateTime.tryParse('${document['date'] ?? ''}');
    if (otherDate == null) return false;
    final otherYear = otherDate.month >= 4
        ? otherDate.year
        : otherDate.year - 1;
    final otherGstin = '${document['businessGstin'] ?? business['gstin'] ?? ''}'
        .trim()
        .toUpperCase();
    final otherNumber =
        '${document['sourceVoucherNumber'] ?? document['number'] ?? ''}'
            .trim()
            .toUpperCase();
    return otherYear == financialYearStart &&
        otherGstin == gstin &&
        otherNumber == normalizedNumber;
  });
  if (duplicate) {
    throw const FormatException(
      'This invoice number is already used for the seller GSTIN in the same financial year.',
    );
  }
  final sellerAddress = _required(
    invoice['businessAddress'] ?? registration['address'],
    'seller address',
  );
  final sellerLocation = _required(
    invoice['businessLocation'] ?? registration['location'],
    'seller location',
  );
  final sellerPin = _pin(invoice['businessPincode'] ?? registration['pincode']);
  final sellerState = _state(
    invoice['businessGstState'] ?? registration['gstState'],
    gstin,
  );
  final buyerAddress = _required(buyer['address'], 'buyer address');
  final buyerLocation = _required(buyer['location'], 'buyer location');
  final buyerPin = _pin(buyer['pincode']);
  final buyerGstin = '${buyer['gstin']}'.trim().toUpperCase();
  final buyerState = _state(buyer['gstState'], buyerGstin);
  final sellerName = _required(business['name'], 'seller legal name');
  final buyerName = _required(buyer['name'], 'buyer legal name');
  final lines = (invoice['items'] as List? ?? const []).cast<Map>();
  if (lines.isEmpty) {
    throw const FormatException('The invoice has no item lines.');
  }

  var taxableTotal = 0.0;
  var cgstTotal = 0.0;
  var sgstTotal = 0.0;
  var igstTotal = 0.0;
  final productUnits = {
    for (final product in products)
      '${product['id']}': '${product['unit'] ?? ''}',
  };
  final items = <Map<String, dynamic>>[];
  for (var index = 0; index < lines.length; index++) {
    final line = lines[index];
    final hsn = '${line['hsn'] ?? ''}'.trim();
    if (!RegExp(r'^\d{4,8}$').hasMatch(hsn)) {
      throw FormatException(
        'Add a valid 4 to 8 digit HSN code for ${line['product'] ?? 'each item'}.',
      );
    }
    final quantity = _number(line['quantity']);
    final unitPrice = _number(line['unitPrice']);
    final discount = _number(line['discount']);
    final taxable = _money(_number(line['taxable']));
    final rate = _number(line['taxRate']);
    final cgst = _money(_number(line['cgst']));
    final sgst = _money(_number(line['sgst']));
    final igst = _money(_number(line['igst']));
    final classification = '${line['taxType'] ?? ''}';
    if (quantity <= 0 ||
        unitPrice < 0 ||
        discount < 0 ||
        rate < 0 ||
        rate > 100) {
      throw FormatException(
        'Invalid quantity, price, discount, or GST rate for ${line['product']}.',
      );
    }
    if (classification != 'Intra-state' && classification != 'Inter-state') {
      throw FormatException(
        'Tax classification is missing for ${line['product']}.',
      );
    }
    if ((cgst + sgst + igst - _money(taxable * rate / 100)).abs() > 0.02 ||
        (classification == 'Intra-state' &&
            (igst.abs() > 0.01 || (cgst - sgst).abs() > 0.02)) ||
        (classification == 'Inter-state' &&
            (cgst.abs() > 0.01 || sgst.abs() > 0.01))) {
      throw FormatException(
        'GST amounts do not match the rate for ${line['product']}.',
      );
    }
    final gross = _money(quantity * unitPrice);
    final itemTotal = _money(taxable + cgst + sgst + igst);
    taxableTotal += taxable;
    cgstTotal += cgst;
    sgstTotal += sgst;
    igstTotal += igst;
    items.add({
      'SlNo': '${index + 1}',
      'PrdDesc': _required(line['product'], 'item description'),
      'IsServc': hsn.startsWith('99') ? 'Y' : 'N',
      'HsnCd': hsn,
      'Qty': quantity,
      'Unit': _unitCode(line['unit'] ?? productUnits[line['productId']]),
      'UnitPrice': _money(unitPrice),
      'TotAmt': gross,
      'Discount': _money(discount),
      'AssAmt': taxable,
      'GstRt': rate,
      'CgstAmt': cgst,
      'SgstAmt': sgst,
      'IgstAmt': igst,
      'TotItemVal': itemTotal,
    });
  }
  taxableTotal = _money(taxableTotal);
  cgstTotal = _money(cgstTotal);
  sgstTotal = _money(sgstTotal);
  igstTotal = _money(igstTotal);
  final total = _money(taxableTotal + cgstTotal + sgstTotal + igstTotal);
  if ((_number(invoice['amount']) - total).abs() > 0.02) {
    throw const FormatException(
      'Invoice total does not match its line taxable values and GST. Review additional charges before IRP export.',
    );
  }

  return {
    'Version': '1.1',
    'TranDtls': {
      'TaxSch': 'GST',
      'SupTyp': 'B2B',
      'RegRev': 'N',
      'IgstOnIntra': 'N',
    },
    'DocDtls': {
      'Typ': documentType,
      'No': invoiceNumber,
      'Dt':
          '${date.day.toString().padLeft(2, '0')}/${date.month.toString().padLeft(2, '0')}/${date.year}',
    },
    'SellerDtls': {
      'Gstin': gstin,
      'LglNm': sellerName,
      'TrdNm': sellerName,
      'Addr1': sellerAddress,
      'Loc': sellerLocation,
      'Pin': sellerPin,
      'Stcd': sellerState,
      if ('${business['phone'] ?? ''}'.trim().isNotEmpty)
        'Ph': '${business['phone']}'.trim(),
    },
    'BuyerDtls': {
      'Gstin': buyerGstin,
      'LglNm': buyerName,
      'TrdNm': buyerName,
      'Pos': buyerState,
      'Addr1': buyerAddress,
      'Loc': buyerLocation,
      'Pin': buyerPin,
      'Stcd': buyerState,
      if ('${buyer['phone'] ?? ''}'.trim().isNotEmpty)
        'Ph': '${buyer['phone']}'.trim(),
    },
    'ItemList': items,
    'ValDtls': {
      'AssVal': taxableTotal,
      'CgstVal': cgstTotal,
      'SgstVal': sgstTotal,
      'IgstVal': igstTotal,
      'TotInvVal': total,
    },
  };
}

/// Calculates the IRN document-key hash for matching an IRP response to a
/// saved Aangan invoice or credit note. This does not verify the IRP signature.
String expectedIrn({
  required String supplierGstin,
  required String documentType,
  required String documentNumber,
  required DateTime documentDate,
}) {
  final startYear = documentDate.month >= 4
      ? documentDate.year
      : documentDate.year - 1;
  final endYear = ((startYear + 1) % 100).toString().padLeft(2, '0');
  final key =
      '${supplierGstin.trim().toUpperCase()}$startYear-$endYear${documentType.toUpperCase()}${documentNumber.trim().toUpperCase()}';
  return sha256.convert(utf8.encode(key)).toString();
}

String _required(dynamic value, String label) {
  final result = '${value ?? ''}'.trim();
  if (result.isEmpty) throw FormatException('Add $label before IRP export.');
  return result;
}

int _pin(dynamic value) {
  final result = '${value ?? ''}'.trim();
  if (!RegExp(r'^\d{6}$').hasMatch(result)) {
    throw const FormatException(
      'Seller and buyer PIN codes must contain six digits.',
    );
  }
  return int.parse(result);
}

String _state(dynamic value, String gstin) {
  final result = '${value ?? ''}'.trim();
  final state = result.isEmpty ? gstin.substring(0, 2) : result;
  if (!RegExp(r'^\d{2}$').hasMatch(state) || state != gstin.substring(0, 2)) {
    throw const FormatException(
      'GST state code must match the first two GSTIN digits.',
    );
  }
  return state;
}

String _unitCode(dynamic value) {
  final raw = '${value ?? ''}'.trim().toUpperCase();
  const aliases = {
    'KG': 'KGS',
    'KGS': 'KGS',
    'G': 'GMS',
    'GRAM': 'GMS',
    'GMS': 'GMS',
    'L': 'LTR',
    'LITRE': 'LTR',
    'LITER': 'LTR',
    'LTR': 'LTR',
    'ML': 'MLT',
    'PCS': 'PCS',
    'PC': 'PCS',
    'PIECE': 'PCS',
    'PIECES': 'PCS',
    'NOS': 'NOS',
    'NO': 'NOS',
    'M': 'MTR',
    'METRE': 'MTR',
    'METER': 'MTR',
    'MTR': 'MTR',
    'BOX': 'BOX',
    'DOZEN': 'DOZ',
    'DOZ': 'DOZ',
  };
  return aliases[raw] ?? 'OTH';
}

double _number(dynamic value) => value is num
    ? value.toDouble()
    : double.tryParse('${value ?? ''}'.replaceAll(',', '').trim()) ?? 0;

double _money(double value) => (value * 100).roundToDouble() / 100;
