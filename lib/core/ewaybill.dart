import 'gst_registrations.dart';

/// Prepares the GSTN E-Way Bill v1.03 `data` object for a regular outward
/// movement of goods. It does not authenticate with GSTN or issue an EWB.
Map<String, dynamic> buildOutwardEWayBillDraft({
  required Map<String, dynamic> business,
  required Map<String, dynamic> invoice,
  required Map<String, dynamic> buyer,
  required String transportMode,
  required String distanceKm,
  String vehicleNumber = '',
  String vehicleType = 'R',
  String transporterId = '',
  String transporterName = '',
  String transportDocumentNumber = '',
  DateTime? transportDocumentDate,
  DateTime? now,
}) {
  const acceptedGstRates = [0.0, 0.1, 0.25, 0.5, 3.0, 5.0, 12.0, 18.0, 28.0];
  if (invoice['legacyImported'] == true) {
    throw const FormatException(
      'Imported invoice history cannot be used to prepare an E-Way Bill.',
    );
  }
  final invoiceNumber = '${invoice['number'] ?? ''}'.trim();
  if (invoiceNumber.isEmpty ||
      invoiceNumber.length > 16 ||
      !RegExp(r'^[A-Za-z0-9/-]+$').hasMatch(invoiceNumber)) {
    throw const FormatException(
      'The invoice number must use at most 16 letters, numbers, hyphens, or slashes.',
    );
  }
  final documentDate = DateTime.tryParse('${invoice['date'] ?? ''}');
  if (documentDate == null) {
    throw const FormatException('The invoice date is invalid.');
  }
  final currentDate = now ?? DateTime.now();
  final docDay = DateTime(
    documentDate.year,
    documentDate.month,
    documentDate.day,
  );
  final today = DateTime(currentDate.year, currentDate.month, currentDate.day);
  if (docDay.isAfter(today)) {
    throw const FormatException('The invoice date cannot be in the future.');
  }
  if (today.difference(docDay).inDays > 180) {
    throw const FormatException(
      'GSTN does not accept E-Way Bill generation for documents older than 180 days.',
    );
  }

  final sellerGstin = '${invoice['businessGstin'] ?? business['gstin'] ?? ''}'
      .trim()
      .toUpperCase();
  if (!isValidGstin(sellerGstin)) {
    throw const FormatException('Add a valid seller GSTIN before export.');
  }
  final registration = gstRegistrationsForBusiness(business)
      .where((entry) => entry['gstin'] == sellerGstin)
      .firstOrNull;
  if (registration == null) {
    throw const FormatException(
      'The invoice seller GSTIN is not in the business registrations.',
    );
  }
  final sellerState = _state(
    invoice['businessGstState'] ?? registration['gstState'],
    sellerGstin.substring(0, 2),
  );
  final buyerGstinValue = '${buyer['gstin'] ?? ''}'.trim().toUpperCase();
  if (buyerGstinValue.isNotEmpty && !isValidGstin(buyerGstinValue)) {
    throw const FormatException(
      'The customer GSTIN is invalid. Correct it or leave it blank for an unregistered customer.',
    );
  }
  final buyerGstin = isValidGstin(buyerGstinValue) ? buyerGstinValue : 'URP';
  final buyerState = _state(buyer['gstState'], buyerGstinValue);
  final sellerAddress =
      '${invoice['businessAddress'] ?? registration['address'] ?? ''}'.trim();
  final buyerAddress = '${buyer['address'] ?? ''}'.trim();
  final sellerLocation =
      '${invoice['businessLocation'] ?? registration['location'] ?? ''}'.trim();
  final buyerLocation = '${buyer['location'] ?? ''}'.trim();
  final sellerPin = _pin(invoice['businessPincode'] ?? registration['pincode']);
  final buyerPin = _pin(buyer['pincode']);
  if (sellerAddress.isEmpty ||
      sellerLocation.isEmpty ||
      buyerAddress.isEmpty ||
      buyerLocation.isEmpty) {
    throw const FormatException(
      'Add the seller and customer address and city before export.',
    );
  }

  if (!{'1', '2', '3', '4'}.contains(transportMode)) {
    throw const FormatException('Choose Road, Rail, Air, or Ship.');
  }
  final distance = int.tryParse(distanceKm.trim());
  if (distance == null || distance < 0 || distance > 4000) {
    throw const FormatException(
      'Distance must be a whole number from 0 to 4000 km.',
    );
  }
  final vehicle = vehicleNumber.trim().toUpperCase();
  final docNo = transportDocumentNumber.trim().toUpperCase();
  final vehicleRequired = transportMode == '1' || transportMode == '4';
  if (vehicleRequired) {
    if (vehicle.length < 7 ||
        vehicle.length > 15 ||
        !RegExp(r'^[A-Z0-9 -]+$').hasMatch(vehicle)) {
      throw const FormatException(
        'For road transport, enter a valid vehicle number (7 to 15 characters).',
      );
    }
    if (!{'R', 'O'}.contains(vehicleType)) {
      throw const FormatException(
        'Choose Regular or Over-dimensional vehicle.',
      );
    }
  } else {
    if (docNo.isEmpty ||
        docNo.length > 15 ||
        !RegExp(r'^[A-Z0-9/-]+$').hasMatch(docNo)) {
      throw const FormatException(
        'Enter a transport document number for Rail, Air, or Ship.',
      );
    }
    if (transportDocumentDate == null ||
        transportDocumentDate.isBefore(docDay) ||
        transportDocumentDate.isAfter(today)) {
      throw const FormatException(
        'Transport document date must be between invoice date and today.',
      );
    }
  }
  final normalizedTransporterId = transporterId.trim().toUpperCase();
  if (normalizedTransporterId.isNotEmpty &&
      !isValidGstin(normalizedTransporterId)) {
    throw const FormatException(
      'Transporter ID must be a valid GSTIN or enrolled transporter ID.',
    );
  }

  final lines = (invoice['items'] as List? ?? const []).cast<Map>();
  if (lines.isEmpty || lines.length > 250) {
    throw const FormatException(
      'An E-Way Bill needs between 1 and 250 invoice items.',
    );
  }
  final itemList = <Map<String, dynamic>>[];
  var taxableTotal = 0.0;
  var cgstTotal = 0.0;
  var sgstTotal = 0.0;
  var igstTotal = 0.0;
  var hasGoodsHsn = false;
  for (final line in lines) {
    final hsn = '${line['hsn'] ?? ''}'.trim();
    if (!RegExp(r'^\d{4,8}$').hasMatch(hsn)) {
      throw FormatException(
        'Add a valid HSN code for ${line['product'] ?? 'each item'}.',
      );
    }
    if (!hsn.startsWith('99')) hasGoodsHsn = true;
    final quantity = _number(line['quantity']);
    final taxable = _money(_number(line['taxable']));
    final taxRate = _number(line['taxRate']);
    final cgst = _money(_number(line['cgst']));
    final sgst = _money(_number(line['sgst']));
    final igst = _money(_number(line['igst']));
    if (quantity <= 0 ||
        taxable < 0 ||
        !acceptedGstRates.contains(taxRate) ||
        (cgst + sgst + igst - _money(taxable * taxRate / 100)).abs() > 0.02) {
      throw FormatException(
        'Check quantity and GST values for ${line['product']}.',
      );
    }
    final interState = sellerState != buyerState;
    if ((interState && (cgst.abs() > 0.01 || sgst.abs() > 0.01)) ||
        (!interState && (igst.abs() > 0.01 || (cgst - sgst).abs() > 0.02))) {
      throw FormatException(
        'GST split for ${line['product']} does not match the seller and buyer states.',
      );
    }
    taxableTotal += taxable;
    cgstTotal += cgst;
    sgstTotal += sgst;
    igstTotal += igst;
    final unit = _unitCode(line['unit']);
    itemList.add({
      'productName': _bounded(line['product'], 100, 'Product name'),
      'productDesc': _bounded(line['product'], 100, 'Product description'),
      'hsnCode': int.parse(hsn),
      'quantity': quantity,
      'qtyUnit': unit,
      'taxableAmount': taxable,
      'cgstRate': interState ? 0 : _rate(taxRate / 2),
      'sgstRate': interState ? 0 : _rate(taxRate / 2),
      'igstRate': interState ? _rate(taxRate) : 0,
      'cessRate': 0,
      'cessNonadvol': 0,
    });
  }
  if (!hasGoodsHsn) {
    throw const FormatException(
      'GSTN needs at least one goods HSN; service-only invoices cannot get an E-Way Bill.',
    );
  }
  taxableTotal = _money(taxableTotal);
  cgstTotal = _money(cgstTotal);
  sgstTotal = _money(sgstTotal);
  igstTotal = _money(igstTotal);
  final invoiceTotal = _money(_number(invoice['amount']));
  final calculatedTotal = _money(
    taxableTotal + cgstTotal + sgstTotal + igstTotal,
  );
  if (invoiceTotal <= 0 || (invoiceTotal - calculatedTotal).abs() > 0.02) {
    throw const FormatException(
      'Invoice total does not match taxable value and GST. Resolve other charges before export.',
    );
  }
  final addressLines = _addressLines(sellerAddress);
  final buyerAddressLines = _addressLines(buyerAddress);
  final transportDate = transportDocumentDate;
  return {
    'supplyType': 'O',
    'subSupplyType': '1',
    'subSupplyDesc': '',
    'docType': 'INV',
    'docNo': invoiceNumber,
    'docDate': _date(documentDate),
    'fromGstin': sellerGstin,
    'fromTrdName': _bounded(business['name'], 100, 'Business name'),
    'fromAddr1': addressLines.first,
    if (addressLines.length > 1) 'fromAddr2': addressLines[1],
    'fromPlace': _bounded(sellerLocation, 50, 'Seller city'),
    'fromPincode': sellerPin,
    'actFromStateCode': int.parse(sellerState),
    'fromStateCode': int.parse(sellerState),
    'toGstin': buyerGstin,
    'toTrdName': _bounded(buyer['name'], 100, 'Customer name'),
    'toAddr1': buyerAddressLines.first,
    if (buyerAddressLines.length > 1) 'toAddr2': buyerAddressLines[1],
    'toPlace': _bounded(buyerLocation, 50, 'Customer city'),
    'toPincode': buyerPin,
    'actToStateCode': int.parse(buyerState),
    'toStateCode': int.parse(buyerState),
    'transactionType': 1,
    'otherValue': 0.0,
    'totalValue': taxableTotal,
    'cgstValue': cgstTotal,
    'sgstValue': sgstTotal,
    'igstValue': igstTotal,
    'cessValue': 0.0,
    'cessNonAdvolValue': 0.0,
    'totInvValue': invoiceTotal,
    if (normalizedTransporterId.isNotEmpty)
      'transporterId': normalizedTransporterId,
    'transporterName': _boundedOptional(transporterName, 100),
    'transDocNo': transportMode == '1' ? '' : docNo,
    'transMode': transportMode,
    'transDistance': '$distance',
    'transDocDate': transportMode == '1' ? '' : _date(transportDate!),
    'vehicleNo': vehicleRequired ? vehicle : '',
    'vehicleType': vehicleRequired ? vehicleType : 'R',
    'itemList': itemList,
  };
}

String _state(dynamic value, String gstinPrefix) {
  final state = '${value ?? ''}'.trim().isEmpty
      ? gstinPrefix
      : '${value ?? ''}'.trim();
  if (!RegExp(r'^\d{2}$').hasMatch(state) ||
      (gstinPrefix.length == 2 &&
          RegExp(r'^\d{2}$').hasMatch(gstinPrefix) &&
          state != gstinPrefix)) {
    throw const FormatException('Enter a valid two-digit GST state code.');
  }
  final number = int.parse(state);
  if (number < 1 || number > 99) {
    throw const FormatException('Enter a valid two-digit GST state code.');
  }
  return state;
}

int _pin(dynamic value) {
  final pin = '${value ?? ''}'.trim();
  if (!RegExp(r'^\d{6}$').hasMatch(pin)) {
    throw const FormatException(
      'Seller and customer PIN codes must have six digits.',
    );
  }
  return int.parse(pin);
}

List<String> _addressLines(String value) {
  final lines = value
      .split(RegExp(r'[\n,]'))
      .map((line) => line.trim())
      .where((line) => line.isNotEmpty)
      .toList();
  final result = lines.isEmpty
      ? [value.trim()]
      : lines.length > 2
      ? [lines.first, lines.skip(1).join(', ')]
      : lines;
  if (result.any((line) => line.length > 120)) {
    throw const FormatException(
      'Each address line must be 120 characters or less.',
    );
  }
  return result.take(2).toList();
}

String _bounded(dynamic value, int maxLength, String label) {
  final result = '${value ?? ''}'.trim();
  if (result.isEmpty || result.length > maxLength) {
    throw FormatException('$label must contain 1 to $maxLength characters.');
  }
  return result;
}

String _boundedOptional(dynamic value, int maxLength) {
  final result = '${value ?? ''}'.trim();
  if (result.length > maxLength) {
    throw FormatException(
      'Transporter name must be at most $maxLength characters.',
    );
  }
  return result;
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
    'PCS': 'NOS',
    'PC': 'NOS',
    'PIECE': 'NOS',
    'PIECES': 'NOS',
    'NOS': 'NOS',
    'BOX': 'BOX',
    'BAG': 'BAG',
    'DOZEN': 'DOZ',
    'DOZ': 'DOZ',
    'M': 'MTR',
    'METRE': 'MTR',
    'METER': 'MTR',
    'MTR': 'MTR',
    'TON': 'TON',
    'TONNE': 'TON',
    'QTL': 'QTL',
    'QUINTAL': 'QTL',
  };
  final code = aliases[raw] ?? 'OTH';
  return code.padRight(3, ' ');
}

String _date(DateTime value) =>
    '${value.day.toString().padLeft(2, '0')}/${value.month.toString().padLeft(2, '0')}/${value.year}';

double _number(dynamic value) => value is num
    ? value.toDouble()
    : double.tryParse('${value ?? ''}'.replaceAll(',', '').trim()) ?? 0;

double _money(double value) => (value * 100).roundToDouble() / 100;

double _rate(double value) => (value * 1000).roundToDouble() / 1000;
