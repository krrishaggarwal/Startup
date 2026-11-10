import 'gst_registrations.dart';

const ecommerceOperatorSupplySections = <String, String>{
  'B2B': 'Registered supplier to registered recipient',
  'B2C': 'Registered supplier to unregistered recipient',
  'URP2B': 'Unregistered supplier to registered recipient',
  'URP2C': 'Unregistered supplier to unregistered recipient',
};

/// Validates one Table 15 line. Invoice level sections use one saved line per
/// item so repeated document details remain explicit in later exports.
Map<String, dynamic> validateEcommerceOperatorSupply(
  Map<String, dynamic> input, {
  DateTime? now,
}) {
  final section = '${input['section'] ?? ''}'.trim().toUpperCase();
  if (!ecommerceOperatorSupplySections.containsKey(section)) {
    throw const FormatException('Choose a valid Table 15 supply type.');
  }
  final businessGstin = '${input['businessGstin'] ?? ''}'.trim().toUpperCase();
  final supplierGstin = '${input['supplierGstin'] ?? ''}'.trim().toUpperCase();
  final recipientGstin = '${input['recipientGstin'] ?? ''}'
      .trim()
      .toUpperCase();
  if (!isValidGstin(businessGstin)) {
    throw const FormatException('Choose a valid business GSTIN.');
  }
  final registeredSupplier = section == 'B2B' || section == 'B2C';
  final registeredRecipient = section == 'B2B' || section == 'URP2B';
  if (registeredSupplier != isValidGstin(supplierGstin)) {
    throw FormatException(
      registeredSupplier
          ? 'Enter the registered supplier GSTIN.'
          : 'Do not enter a GSTIN for an unregistered supplier.',
    );
  }
  if (registeredRecipient != isValidGstin(recipientGstin)) {
    throw FormatException(
      registeredRecipient
          ? 'Enter the registered recipient GSTIN.'
          : 'Do not enter a GSTIN for an unregistered recipient.',
    );
  }

  final pos = '${input['placeOfSupply'] ?? ''}'.trim().padLeft(2, '0');
  final posNumber = int.tryParse(pos) ?? 0;
  if (!RegExp(r'^\d{2}$').hasMatch(pos) ||
      !((posNumber >= 1 && posNumber <= 38) || {96, 97}.contains(posNumber))) {
    throw const FormatException('Enter a valid place-of-supply state code.');
  }
  final rate = _number(input['taxRate']);
  final taxable = _money(_number(input['taxableValue']));
  final igst = _money(_number(input['igst']));
  final cgst = _money(_number(input['cgst']));
  final sgst = _money(_number(input['sgst']));
  final cess = _money(_number(input['cess']));
  if (!rate.isFinite ||
      rate <= 0 ||
      rate > 40 ||
      !taxable.isFinite ||
      taxable <= 0) {
    throw const FormatException('Enter a positive taxable value and GST rate.');
  }
  if ([igst, cgst, sgst, cess].any((value) => !value.isFinite || value < 0) ||
      (igst > 0 && (cgst > 0 || sgst > 0)) ||
      ((cgst - sgst).abs() > 0.02)) {
    throw const FormatException('Check the tax and cess amounts.');
  }
  final expectedTax = _money(taxable * rate / 100);
  if ((igst + cgst + sgst - expectedTax).abs() > 0.02) {
    throw const FormatException(
      'GST tax heads must match the taxable value and rate.',
    );
  }

  final supplyDate = DateTime.tryParse('${input['supplyDate'] ?? ''}');
  if (supplyDate == null) {
    throw const FormatException('Enter the supply date or reporting period.');
  }
  final today = now ?? DateTime.now();
  if (DateTime(
    supplyDate.year,
    supplyDate.month,
    supplyDate.day,
  ).isAfter(DateTime(today.year, today.month, today.day))) {
    throw const FormatException('The supply date cannot be in the future.');
  }

  final documentNumber = '${input['documentNumber'] ?? ''}'.trim();
  final documentDate = DateTime.tryParse('${input['documentDate'] ?? ''}');
  if (documentDate != null &&
      DateTime(
        documentDate.year,
        documentDate.month,
        documentDate.day,
      ).isAfter(DateTime(today.year, today.month, today.day))) {
    throw const FormatException('The document date cannot be in the future.');
  }
  if (registeredRecipient &&
      (documentNumber.isEmpty ||
          documentNumber.length > 16 ||
          !RegExp(r'^[A-Za-z0-9/-]+$').hasMatch(documentNumber) ||
          documentDate == null)) {
    throw const FormatException(
      'Enter a valid document number (up to 16 characters) and date.',
    );
  }
  final quantity = _number(input['quantity']);
  final description = '${input['description'] ?? ''}'.trim();
  final hsn = '${input['hsn'] ?? ''}'.trim();
  final unit = '${input['unit'] ?? ''}'.trim();
  if (!quantity.isFinite ||
      quantity <= 0 ||
      description.isEmpty ||
      unit.isEmpty) {
    throw const FormatException(
      'Enter the item description, quantity, and unit.',
    );
  }
  if (!RegExp(r'^(\d{4}|\d{6}|\d{8})$').hasMatch(hsn)) {
    throw const FormatException('Enter a 4, 6, or 8 digit HSN/SAC code.');
  }
  final minimumValue = _money(taxable + igst + cgst + sgst + cess);
  final documentValue = input['documentValue'] == null
      ? minimumValue
      : _money(_number(input['documentValue']));
  if (!documentValue.isFinite || documentValue < minimumValue) {
    throw const FormatException(
      'Document value cannot be less than taxable value and taxes.',
    );
  }
  return {
    'id': '${input['id'] ?? ''}'.trim(),
    'section': section,
    'businessGstin': businessGstin,
    'supplierGstin': supplierGstin,
    'recipientGstin': recipientGstin,
    'supplyDate': supplyDate.toIso8601String(),
    if (documentNumber.isNotEmpty) 'documentNumber': documentNumber,
    if (documentDate != null) 'documentDate': documentDate.toIso8601String(),
    'placeOfSupply': pos,
    'description': description,
    'hsn': hsn,
    'unit': unit,
    'quantity': quantity,
    'taxRate': rate,
    'taxableValue': taxable,
    'igst': igst,
    'cgst': cgst,
    'sgst': sgst,
    'cess': cess,
    'documentValue': documentValue,
    'createdAt': '${input['createdAt'] ?? today.toIso8601String()}',
  };
}

List<List<String>> buildEcommerceOperatorSupplyWorkpaper(
  List<Map> supplies, {
  DateTime? from,
  DateTime? through,
  String? businessGstin,
}) {
  final selectedGstin = businessGstin?.trim().toUpperCase();
  return [
    const [
      'Table 15 section',
      'Supply date',
      'Business GSTIN',
      'Supplier GSTIN',
      'Recipient GSTIN',
      'Document number',
      'Document date',
      'Place of supply',
      'Description',
      'HSN/SAC',
      'Unit',
      'Quantity',
      'Rate',
      'Taxable value',
      'IGST',
      'CGST',
      'SGST/UTGST',
      'Cess',
      'Document value',
      'Review note',
    ],
    for (final supply in supplies)
      if (_supplyMatches(supply, from, through, selectedGstin))
        [
          '${supply['section']}',
          _day(supply['supplyDate']),
          '${supply['businessGstin']}',
          '${supply['supplierGstin'] ?? ''}',
          '${supply['recipientGstin'] ?? ''}',
          '${supply['documentNumber'] ?? ''}',
          _day(supply['documentDate']),
          '${supply['placeOfSupply']}',
          '${supply['description']}',
          '${supply['hsn']}',
          '${supply['unit']}',
          _number(supply['quantity']).toString(),
          _number(supply['taxRate']).toString(),
          _money(_number(supply['taxableValue'])).toStringAsFixed(2),
          _money(_number(supply['igst'])).toStringAsFixed(2),
          _money(_number(supply['cgst'])).toStringAsFixed(2),
          _money(_number(supply['sgst'])).toStringAsFixed(2),
          _money(_number(supply['cess'])).toStringAsFixed(2),
          _money(_number(supply['documentValue'])).toStringAsFixed(2),
          'Aangan Table 15 review workpaper; reconcile with the current GSTN Returns Offline Tool.',
        ],
  ];
}

bool _supplyMatches(
  Map supply,
  DateTime? from,
  DateTime? through,
  String? selectedGstin,
) {
  final gstin = '${supply['businessGstin'] ?? ''}'.trim().toUpperCase();
  if (selectedGstin != null &&
      selectedGstin.isNotEmpty &&
      gstin != selectedGstin) {
    return false;
  }
  final date = DateTime.tryParse('${supply['supplyDate'] ?? ''}');
  if (date == null) return false;
  final day = DateTime(date.year, date.month, date.day);
  if (from != null && day.isBefore(DateTime(from.year, from.month, from.day))) {
    return false;
  }
  if (through != null &&
      day.isAfter(DateTime(through.year, through.month, through.day))) {
    return false;
  }
  return true;
}

String _day(dynamic value) {
  final date = DateTime.tryParse('${value ?? ''}');
  if (date == null) return '';
  return '${date.day.toString().padLeft(2, '0')}-${date.month.toString().padLeft(2, '0')}-${date.year}';
}

double _money(double value) => (value * 100).roundToDouble() / 100;

double _number(dynamic value) => value is num
    ? value.toDouble()
    : double.tryParse('${value ?? ''}'.replaceAll(',', '').trim()) ?? 0;
