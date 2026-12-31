import 'package:xml/xml.dart';

import 'opening_balances.dart';

/// Reads TallyPrime/Tally.ERP master exports into the common spreadsheet shape.
/// Vouchers are deliberately not flattened into sales/purchases here.
List<List<String>> parseTallyMasterRows(
  String source, {
  required String importType,
}) {
  final document = XmlDocument.parse(source);
  if (importType == 'Products') {
    final rows = <List<String>>[
      [
        'Name',
        'SKU',
        'Category',
        'Unit',
        'Cost',
        'Price',
        'Stock',
        'Minimum',
        'Tax',
        'HSN',
      ],
    ];
    for (final item in _elements(document, 'STOCKITEM')) {
      final name = _text(item, 'NAME', attribute: 'NAME');
      if (name.isEmpty) continue;
      final openingQuantity = _number(_text(item, 'OPENINGBALANCE'));
      final openingValue = _number(_text(item, 'OPENINGVALUE'));
      final openingRate = _number(_text(item, 'OPENINGRATE'));
      final cost = openingRate > 0
          ? openingRate
          : openingQuantity > 0
          ? openingValue / openingQuantity
          : 0.0;
      final igst = _number(
        _descendantText(item, const ['IGSTRATE', 'IGSTRATEPERUNIT']),
      );
      final cgst = _number(
        _descendantText(item, const ['CGSTRATE', 'CGSTRATEPERUNIT']),
      );
      final sgst = _number(
        _descendantText(item, const ['SGSTRATE', 'SGSTRATEPERUNIT']),
      );
      final tax = igst > 0 ? igst : cgst + sgst;
      rows.add([
        name,
        _text(item, 'PARTNO'),
        _text(item, 'PARENT'),
        _text(item, 'BASEUNITS'),
        _format(cost),
        _text(item, 'SALESPRICE'),
        _format(openingQuantity),
        _text(item, 'MINIMUMQTY'),
        _format(tax),
        _text(item, 'GSTHSNCODE').ifEmpty(_text(item, 'HSNCODE')),
      ]);
    }
    return rows;
  }

  final isCustomer = importType == 'Customers';
  final rows = <List<String>>[
    [
      'Name',
      'Phone',
      'Address',
      'GSTIN',
      'GST state',
      'Opening balance',
      'Opening balance side',
      'Credit limit',
    ],
  ];
  for (final ledger in _elements(document, 'LEDGER')) {
    final parent = _text(ledger, 'PARENT').toLowerCase();
    final matchesType = isCustomer
        ? (parent.contains('sundry debtor') || parent.trim() == 'debtors')
        : (parent.contains('sundry creditor') || parent.trim() == 'creditors');
    if (!matchesType) continue;
    final name = _text(ledger, 'NAME', attribute: 'NAME');
    if (name.isEmpty) continue;
    final address = ledger
        .findAllElements('ADDRESS')
        .map((element) => element.innerText.trim())
        .where((value) => value.isNotEmpty)
        .join(', ');
    final phone = _text(
      ledger,
      'LEDGERPHONE',
    ).ifEmpty(_text(ledger, 'LEDGERMOBILE'));
    final gstin = _text(ledger, 'PARTYGSTIN').ifEmpty(_text(ledger, 'GSTIN'));
    final state = _text(ledger, 'STATENAME');
    final openingBalance = parseOpeningBalanceValue(
      _text(ledger, 'OPENINGBALANCE'),
      defaultSide: isCustomer ? 'Dr' : 'Cr',
    );
    rows.add([
      name,
      phone,
      address,
      gstin,
      _stateCode(state),
      openingBalance.isValid ? _format(openingBalance.amount) : '',
      openingBalance.side,
      _text(ledger, 'CREDITLIMIT'),
    ]);
  }
  return rows;
}

Iterable<XmlElement> _elements(XmlNode root, String localName) => root
    .descendants
    .whereType<XmlElement>()
    .where((element) => element.name.local.toUpperCase() == localName);

String _text(XmlElement element, String localName, {String? attribute}) {
  final child = element.children
      .whereType<XmlElement>()
      .where((node) => node.name.local.toUpperCase() == localName)
      .firstOrNull;
  final value = child?.innerText.trim();
  if (value != null && value.isNotEmpty) return value;
  if (attribute != null) {
    final attrValue = element.getAttribute(attribute)?.trim();
    if (attrValue != null && attrValue.isNotEmpty) return attrValue;
  }
  return '';
}

String _descendantText(XmlElement element, List<String> names) {
  for (final child in element.descendants.whereType<XmlElement>()) {
    if (names.contains(child.name.local.toUpperCase()) &&
        child.innerText.trim().isNotEmpty) {
      return child.innerText.trim();
    }
  }
  return '';
}

double _number(String value) {
  final clean = value.replaceAll(',', '').trim();
  final match = RegExp(r'-?\d+(?:\.\d+)?').firstMatch(clean);
  return double.tryParse(match?.group(0) ?? '') ?? 0;
}

String _format(double value) => value.toStringAsFixed(2);

String _stateCode(String value) {
  final normalized = value.toLowerCase().trim();
  final match = RegExp(r'^(\d{2})').firstMatch(normalized);
  if (match != null) return match.group(1)!;
  const states = {
    'jammu and kashmir': '01',
    'himachal pradesh': '02',
    'punjab': '03',
    'chandigarh': '04',
    'uttarakhand': '05',
    'haryana': '06',
    'delhi': '07',
    'rajasthan': '08',
    'uttar pradesh': '09',
    'bihar': '10',
    'sikkim': '11',
    'arunachal pradesh': '12',
    'nagaland': '13',
    'manipur': '14',
    'mizoram': '15',
    'tripura': '16',
    'meghalaya': '17',
    'assam': '18',
    'west bengal': '19',
    'jharkhand': '20',
    'odisha': '21',
    'chhattisgarh': '22',
    'madhya pradesh': '23',
    'gujarat': '24',
    'dadra and nagar haveli and daman and diu': '26',
    'maharashtra': '27',
    'andhra pradesh': '37',
    'karnataka': '29',
    'goa': '30',
    'lakshadweep': '31',
    'kerala': '32',
    'tamil nadu': '33',
    'puducherry': '34',
    'andaman and nicobar islands': '35',
    'telangana': '36',
    'ladakh': '38',
  };
  return states[normalized] ?? '';
}

extension on String {
  String ifEmpty(String fallback) => isEmpty ? fallback : this;
}
