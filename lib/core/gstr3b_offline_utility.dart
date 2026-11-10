import 'dart:convert';
import 'dart:typed_data';

import 'package:archive/archive.dart';
import 'package:xml/xml.dart';

import 'gst_registrations.dart';
import 'gst_treatment.dart';

const _sheetNamespace =
    'http://schemas.openxmlformats.org/spreadsheetml/2006/main';
const _documentRelationshipNamespace =
    'http://schemas.openxmlformats.org/officeDocument/2006/relationships';
const _packageRelationshipNamespace =
    'http://schemas.openxmlformats.org/package/2006/relationships';

/// A macro-preserving copy of the GSTN GSTR-3B Offline Tool, populated with
/// figures that can be derived safely from the selected registration's data.
class Gstr3bOfflineUtilityExport {
  const Gstr3bOfflineUtilityExport({
    required this.bytes,
    required this.reviewNotes,
    required this.populatedCellCount,
  });

  final Uint8List bytes;
  final List<String> reviewNotes;
  final int populatedCellCount;
}

/// Fills the supplied GSTN .xlsm utility without rebuilding its workbook.
///
/// Only the utility's GSTR-3B input cells are changed. The source workbook is
/// left untouched, formulas and validations are retained, and the VBA project
/// is checked byte-for-byte after the updated copy is encoded.
Gstr3bOfflineUtilityExport prepareGstr3bOfflineUtility({
  required List<int> templateBytes,
  required Map<String, dynamic> data,
  required String businessGstin,
  required DateTime period,
}) {
  if (templateBytes.isEmpty) {
    throw const FormatException('Choose a valid GSTN .xlsm utility file.');
  }
  final archive = ZipDecoder().decodeBytes(templateBytes);
  if (archive.numberOfFiles() > 500 ||
      archive.files.fold<int>(0, (sum, file) => sum + file.size) >
          30 * 1024 * 1024) {
    throw const FormatException(
      'The selected workbook is larger than the supported GSTN utility.',
    );
  }
  final macroFile = archive.findFile('xl/vbaProject.bin');
  final contentTypesFile = archive.findFile('[Content_Types].xml');
  if (macroFile == null ||
      contentTypesFile == null ||
      !utf8
          .decode(contentTypesFile.content, allowMalformed: true)
          .contains('macroEnabled')) {
    throw const FormatException(
      'Choose the official macro-enabled GSTN GSTR-3B .xlsm utility.',
    );
  }
  final macroBefore = Uint8List.fromList(macroFile.content);
  final workbookFile = _requiredPart(archive, 'xl/workbook.xml');
  final relationshipsFile = _requiredPart(
    archive,
    'xl/_rels/workbook.xml.rels',
  );
  final workbookXml = XmlDocument.parse(utf8.decode(workbookFile.content));
  final relationshipsXml = XmlDocument.parse(
    utf8.decode(relationshipsFile.content),
  );
  final sheetParts = _sheetParts(workbookXml, relationshipsXml);
  final gstr3bPart = sheetParts['GSTR-3B'];
  final masterPart = sheetParts['Master'];
  final yearsPart = sheetParts['Sheet1'];
  if (gstr3bPart == null || masterPart == null || yearsPart == null) {
    throw const FormatException(
      'This workbook is not a supported GSTN GSTR-3B Offline Tool template.',
    );
  }

  final sharedStrings = _readSharedStrings(archive);
  final sheet = XmlDocument.parse(
    utf8.decode(_requiredPart(archive, gstr3bPart).content),
  );
  final master = XmlDocument.parse(
    utf8.decode(_requiredPart(archive, masterPart).content),
  );
  final years = XmlDocument.parse(
    utf8.decode(_requiredPart(archive, yearsPart).content),
  );
  final labels = <String>[
    _cellText(sheet, 'B2', sharedStrings),
    _cellText(sheet, 'B11', sharedStrings),
    _cellText(sheet, 'B22', sharedStrings),
    _cellText(sheet, 'B84', sharedStrings),
  ].join(' ').toLowerCase();
  if (!labels.contains('gstr-3b') ||
      !labels.contains('outward taxable') ||
      !labels.contains('electronic commerce')) {
    throw const FormatException(
      'The selected .xlsm does not contain the supported GSTR-3B return sheet.',
    );
  }

  final business = data['business'] as Map? ?? const {};
  final selectedGstin = businessGstin.trim().toUpperCase();
  final registrations = gstRegistrationsForBusiness(business);
  final registration = registrations
      .where((row) => '${row['gstin']}'.trim().toUpperCase() == selectedGstin)
      .firstOrNull;
  if (registration == null) {
    throw const FormatException(
      'Choose a GSTIN saved in this business profile.',
    );
  }
  final financialYearStart = period.month >= 4 ? period.year : period.year - 1;
  final financialYear =
      '$financialYearStart-${((financialYearStart + 1) % 100).toString().padLeft(2, '0')}';
  final availableYears = <String>{
    for (var row = 1; row <= 40; row++)
      _cellText(years, 'A$row', sharedStrings).trim(),
  }..remove('');
  if (!availableYears.contains(financialYear)) {
    throw FormatException(
      'This GSTN utility does not offer FY $financialYear. Select a newer GSTN utility template.',
    );
  }
  final monthName = _monthNames[period.month - 1];
  final monthValidation = sheet
      .findAllElements('dataValidation', namespaceUri: _sheetNamespace)
      .where(
        (element) => (element.getAttribute('sqref') ?? '')
            .split(RegExp(r'\s+'))
            .contains('G6'),
      )
      .map(
        (element) => element
            .findElements('formula1', namespaceUri: _sheetNamespace)
            .map((formula) => formula.innerText)
            .join(),
      )
      .firstOrNull;
  if (monthValidation == null ||
      !monthValidation.toLowerCase().contains(monthName.toLowerCase())) {
    throw const FormatException(
      'The selected utility has an unsupported return-period layout.',
    );
  }
  final stateOptions = _readStateOptions(master, sharedStrings);
  if (stateOptions.isEmpty) {
    throw const FormatException(
      'The GSTN utility state list could not be read.',
    );
  }
  final registrationStateCode = _stateCode(
    registration['gstState'],
    selectedGstin,
    stateOptions,
  );
  if (registrationStateCode != selectedGstin.substring(0, 2)) {
    throw const FormatException(
      'The selected GSTIN does not match its saved state code. Correct the business registration before exporting.',
    );
  }
  final legalName = '${business['legalName'] ?? business['name'] ?? ''}'.trim();
  if (legalName.isEmpty) {
    throw const FormatException(
      'Add the business name in Settings before preparing a GST return.',
    );
  }

  final summary = _buildGstr3bCells(
    data,
    period: DateTime(period.year, period.month),
    businessGstin: selectedGstin,
    businessStateCode: registrationStateCode,
    stateOptions: stateOptions,
  );

  // Remove seeded example values from the output copy. Formula cells are
  // deliberately left intact, including the workbook's tax-split formulas.
  for (final range in const [
    (11, 15, 'C', 'G'),
    (22, 23, 'C', 'G'),
    (31, 38, 'C', 'F'),
    (41, 42, 'C', 'F'),
    (48, 49, 'D', 'E'),
    (65, 66, 'C', 'F'),
    (74, 77, 'C', 'K'),
    (79, 82, 'C', 'K'),
    (88, 124, 'B', 'H'),
  ]) {
    _clearRange(
      sheet,
      range.$1,
      range.$2,
      _columnNumber(range.$3),
      _columnNumber(range.$4),
    );
  }
  for (final address in const ['C5', 'C6', 'G5', 'G6']) {
    _clearCell(sheet, address);
  }

  _writeCell(sheet, 'C5', selectedGstin);
  _writeCell(sheet, 'C6', legalName);
  _writeCell(sheet, 'G5', financialYear);
  _writeCell(sheet, 'G6', monthName);
  for (final entry in summary.textCells.entries) {
    _writeCell(sheet, entry.key, entry.value);
  }
  for (final entry in summary.cells.entries) {
    _writeCell(sheet, entry.key, _money(entry.value).toStringAsFixed(2));
  }

  // Excel should recalculate the template's existing totals when it opens.
  final calcPr = workbookXml
      .findAllElements('calcPr', namespaceUri: _sheetNamespace)
      .firstOrNull;
  if (calcPr != null) {
    calcPr.setAttribute('calcMode', 'auto');
    calcPr.setAttribute('fullCalcOnLoad', '1');
    calcPr.setAttribute('forceFullCalc', '1');
  }

  _replacePart(archive, workbookFile, workbookXml.toXmlString());
  _replacePart(
    archive,
    _requiredPart(archive, gstr3bPart),
    sheet.toXmlString(),
  );
  final output = Uint8List.fromList(ZipEncoder().encode(archive));

  // A valid .xlsm must keep its original VBA project. Fail closed if the
  // selected template's macro bytes change during the copy operation.
  final outputArchive = ZipDecoder().decodeBytes(output);
  final macroAfter = outputArchive.findFile('xl/vbaProject.bin')?.content;
  if (macroAfter == null || !_sameBytes(macroBefore, macroAfter)) {
    throw const FormatException(
      'The GSTN macro project could not be preserved. No workbook was written.',
    );
  }
  return Gstr3bOfflineUtilityExport(
    bytes: output,
    reviewNotes: summary.reviewNotes,
    populatedCellCount: summary.cells.length + summary.textCells.length + 4,
  );
}

class _Gstr3bCellSummary {
  const _Gstr3bCellSummary(this.cells, this.textCells, this.reviewNotes);

  final Map<String, double> cells;
  final Map<String, String> textCells;
  final List<String> reviewNotes;
}

_Gstr3bCellSummary _buildGstr3bCells(
  Map<String, dynamic> data, {
  required DateTime period,
  required String businessGstin,
  required String businessStateCode,
  required Map<String, String> stateOptions,
}) {
  final firstDay = DateTime(period.year, period.month);
  final lastDay = DateTime(period.year, period.month + 1);
  final selectedGstin = businessGstin.trim().toUpperCase();
  final contacts = (data['contacts'] as List? ?? const [])
      .whereType<Map>()
      .map((row) => Map<String, dynamic>.from(row))
      .toList();
  final contactsById = <String, Map<String, dynamic>>{
    for (final contact in contacts) '${contact['id'] ?? ''}': contact,
  };
  final sales = _maps(data['sales']);
  final salesById = <String, Map<String, dynamic>>{
    for (final sale in sales) '${sale['id'] ?? ''}': sale,
  };
  final purchases = _maps(data['purchases']);
  final cells = <String, double>{};
  final textCells = <String, String>{};
  final reviewNotes = <String>{};
  final stateRows = <String, Map<String, double>>{};
  var missingB2cState = 0;
  var skippedNonTaxablePurchaseState = 0;

  void add(String address, double value) {
    if (!value.isFinite) return;
    cells[address] = _money((cells[address] ?? 0) + value);
  }

  void addTaxableLine(int row, Map item, double sign) {
    final igst = _number(item['igst']);
    final cgst = _number(item['cgst']);
    final sgst = _number(item['sgst']);
    if ((cgst - sgst).abs() > .02 ||
        (igst.abs() > .01 && (cgst.abs() > .01 || sgst.abs() > .01))) {
      throw FormatException(
        'The recorded GST split for ${item['product'] ?? 'a sale line'} cannot be represented in the GSTN template. Correct the tax split before exporting.',
      );
    }
    add('C$row', sign * _lineTaxable(item));
    add('D$row', sign * igst);
    add('E$row', sign * cgst);
    add('G$row', sign * _number(item['cess']));
  }

  bool inMonth(dynamic value) {
    final date = DateTime.tryParse('${value ?? ''}');
    return date != null && !date.isBefore(firstDay) && date.isBefore(lastDay);
  }

  bool belongsToRegistration(Map document, {Map? original}) {
    final documentIssuer = '${document['businessGstin'] ?? ''}'
        .trim()
        .toUpperCase();
    final originalIssuer = '${original?['businessGstin'] ?? ''}'
        .trim()
        .toUpperCase();
    final issuer = documentIssuer.isNotEmpty
        ? documentIssuer
        : originalIssuer.isNotEmpty
        ? originalIssuer
        : selectedGstin;
    return issuer == selectedGstin;
  }

  String supplyMarker(Map document, Map item) =>
      '${item['supplyType'] ?? item['supplyCategory'] ?? document['supplyType'] ?? document['supplyCategory'] ?? ''}'
          .trim()
          .toLowerCase();

  bool isZeroRated(Map document, Map item) {
    final marker = supplyMarker(document, item);
    return item['zeroRated'] == true ||
        document['zeroRated'] == true ||
        marker.contains('zero-rated') ||
        marker.contains('zero rated') ||
        marker.contains('export') ||
        marker.contains('sez');
  }

  void addOutwardDocument(Map document, {required double sign, Map? original}) {
    if (!inMonth(document['date']) ||
        !belongsToRegistration(document, original: original)) {
      return;
    }
    final lines = _documentLines(document);
    final liability =
        '${document['eCommerceLiability'] ?? original?['eCommerceLiability'] ?? ''}'
            .trim();
    final isSection95 = liability == '9(5)';
    if (isSection95) {
      final operatorGstin =
          '${document['eCommerceGstin'] ?? original?['eCommerceGstin'] ?? ''}'
              .trim();
      if (operatorGstin.isEmpty) {
        reviewNotes.add(
          'A section 9(5) sale or return has no operator GSTIN. Verify it before filing.',
        );
      }
    }
    for (final item in lines) {
      final treatment = gstTreatment(item);
      if (treatment == 'Taxable') {
        if (isZeroRated(document, item)) {
          addTaxableLine(12, item, sign);
          reviewNotes.add(
            'Zero-rated, export, or SEZ lines were placed in Table 3.1(b). Confirm whether tax was paid or a LUT/bond was used.',
          );
        } else if (isSection95) {
          addTaxableLine(23, item, sign);
        } else {
          addTaxableLine(11, item, sign);
        }
      } else if (treatment == 'Non-GST') {
        add('C15', sign * _lineTaxable(item));
      } else {
        add('C13', sign * _lineTaxable(item));
      }
    }

    if (isSection95) return;
    final contact =
        contactsById['${document['contactId'] ?? original?['contactId'] ?? ''}'];
    if (contact == null) {
      reviewNotes.add(
        'Some sales have no linked customer record; Table 3.2 was not inferred for them.',
      );
      return;
    }
    final recipientGstin = '${contact['gstin'] ?? ''}'.trim().toUpperCase();
    if (recipientGstin.isNotEmpty) return;
    for (final item in lines) {
      if (gstTreatment(item) != 'Taxable' || isZeroRated(document, item)) {
        continue;
      }
      final placeCode = _stateCode(contact['gstState'], '', stateOptions);
      if (placeCode.isEmpty || businessStateCode.isEmpty) {
        missingB2cState++;
        continue;
      }
      final taxType = '${item['taxType'] ?? document['taxType'] ?? ''}'
          .toLowerCase();
      final isInterstate =
          taxType.contains('inter') || _number(item['igst']) > .01;
      if (placeCode == businessStateCode) {
        if (isInterstate) {
          reviewNotes.add(
            'A taxable unregistered sale has a same-state place of supply but an inter-state tax classification. Review it before filing.',
          );
        }
        continue;
      }
      if (!isInterstate || taxType.contains('intra')) {
        reviewNotes.add(
          'A cross-state unregistered sale has no matching inter-state tax split and was omitted from Table 3.2.',
        );
        continue;
      }
      final stateLabel = stateOptions[placeCode];
      if (stateLabel == null) {
        missingB2cState++;
        continue;
      }
      final row = stateRows.putIfAbsent(
        stateLabel,
        () => {'taxable': 0, 'igst': 0},
      );
      row['taxable'] = _money(
        (row['taxable'] ?? 0) + sign * _lineTaxable(item),
      );
      row['igst'] = _money((row['igst'] ?? 0) + sign * _number(item['igst']));
    }
  }

  for (final sale in sales) {
    addOutwardDocument(sale, sign: 1);
  }
  for (final note in _maps(
    data['returns'],
  ).where((row) => row['kind'] == 'sale')) {
    final original = salesById['${note['originalId'] ?? ''}'];
    addOutwardDocument(note, sign: -1, original: original);
  }

  for (final supply in _maps(data['ecommerceOperatorSupplies'])) {
    if (!inMonth(supply['supplyDate']) ||
        '${supply['businessGstin'] ?? ''}'.trim().toUpperCase() !=
            selectedGstin) {
      continue;
    }
    final cgst = _number(supply['cgst']);
    final sgst = _number(supply['sgst']);
    final igst = _number(supply['igst']);
    if ((cgst - sgst).abs() > .02 ||
        (igst.abs() > .01 && (cgst.abs() > .01 || sgst.abs() > .01))) {
      throw const FormatException(
        'A Table 15 tax split cannot be represented in the GSTN template. Correct the tax split before exporting.',
      );
    }
    add('C22', _number(supply['taxableValue']));
    add('D22', igst);
    add('E22', cgst);
    add('G22', _number(supply['cess']));
  }

  // The utility combines exempt and nil-rated inward supplies in Table 5.
  // Non-GST inward supplies are kept in its separate row.
  for (final purchase in purchases) {
    _addInwardSupplies(
      purchase,
      sign: 1,
      inMonth: inMonth,
      selectedGstin: selectedGstin,
      contactsById: contactsById,
      businessStateCode: businessStateCode,
      stateOptions: stateOptions,
      add: add,
      onMissingState: () => skippedNonTaxablePurchaseState++,
    );
  }
  for (final note in _maps(
    data['returns'],
  ).where((row) => row['kind'] == 'purchase')) {
    final original = purchases
        .where((row) => row['id'] == note['originalId'])
        .firstOrNull;
    _addInwardSupplies(
      note,
      sign: -1,
      original: original,
      inMonth: inMonth,
      selectedGstin: selectedGstin,
      contactsById: contactsById,
      businessStateCode: businessStateCode,
      stateOptions: stateOptions,
      add: add,
      onMissingState: () => skippedNonTaxablePurchaseState++,
    );
  }

  final orderedStateLabels = stateRows.keys.toList()
    ..sort((a, b) {
      final aCode = a.split('-').first;
      final bCode = b.split('-').first;
      return aCode.compareTo(bCode);
    });
  if (orderedStateLabels.length > 37) {
    throw const FormatException(
      'This GSTR-3B utility has room for at most 37 Table 3.2 state rows.',
    );
  }
  for (var index = 0; index < orderedStateLabels.length; index++) {
    final rowNumber = 88 + index;
    final label = orderedStateLabels[index];
    final amounts = stateRows[label]!;
    textCells['B$rowNumber'] = label;
    cells['C$rowNumber'] = amounts['taxable'] ?? 0;
    cells['D$rowNumber'] = amounts['igst'] ?? 0;
  }

  if (missingB2cState > 0) {
    reviewNotes.add(
      '$missingB2cState unregistered taxable line(s) could not be assigned to a Table 3.2 state.',
    );
  }
  if (skippedNonTaxablePurchaseState > 0) {
    reviewNotes.add(
      '$skippedNonTaxablePurchaseState nil-rated, exempt, or non-GST purchase line(s) have no reliable supplier-state classification and were left blank.',
    );
  }
  reviewNotes.addAll(const [
    'Zero-rated exports and SEZ supplies are placed in Table 3.1(b) only when the saved transaction explicitly marks them. Confirm the payment or LUT/bond treatment.',
    'Table 4 ITC, reverse-charge liabilities, import/ISD credits, reversals, prior-period amendments, advances, interest, late fees, tax offsets, composition-person and UIN Table 3.2 details are not inferred by this app.',
    'Verify every prepared amount against the GST Portal, GSTR-1/GSTR-2B, source invoices, and current GSTN instructions. The utility copy is a draft and is not a filed return.',
  ]);
  if ('${(data['business'] as Map?)?['legalName'] ?? ''}'.trim().isEmpty) {
    reviewNotes.add(
      'The workbook uses the business profile name as the legal name. Confirm it matches the GST registration.',
    );
  }
  return _Gstr3bCellSummary(cells, textCells, reviewNotes.toList()..sort());
}

void _addInwardSupplies(
  Map document, {
  required double sign,
  Map? original,
  required bool Function(dynamic value) inMonth,
  required String selectedGstin,
  required Map<String, Map<String, dynamic>> contactsById,
  required String businessStateCode,
  required Map<String, String> stateOptions,
  required void Function(String address, double value) add,
  required void Function() onMissingState,
}) {
  final documentIssuer = '${document['businessGstin'] ?? ''}'
      .trim()
      .toUpperCase();
  final originalIssuer = '${original?['businessGstin'] ?? ''}'
      .trim()
      .toUpperCase();
  final issuer = documentIssuer.isNotEmpty
      ? documentIssuer
      : originalIssuer.isNotEmpty
      ? originalIssuer
      : selectedGstin;
  if (!inMonth(document['date']) || issuer != selectedGstin) {
    return;
  }
  final contactId = document['contactId'] ?? original?['contactId'] ?? '';
  final supplier = contactsById['$contactId'];
  final supplierState = _stateCode(
    supplier?['gstState'],
    supplier?['gstin'],
    stateOptions,
  );
  if (supplierState.isEmpty || businessStateCode.isEmpty) {
    for (final item in _documentLines(document)) {
      if (gstTreatment(item) != 'Taxable') onMissingState();
    }
    return;
  }
  final isInterstate = supplierState != businessStateCode;
  for (final item in _documentLines(document)) {
    final treatment = gstTreatment(item);
    if (treatment == 'Nil-rated' || treatment == 'Exempt') {
      add(isInterstate ? 'D48' : 'E48', sign * _lineTaxable(item));
    } else if (treatment == 'Non-GST') {
      add(isInterstate ? 'D49' : 'E49', sign * _lineTaxable(item));
    }
  }
}

List<Map<String, dynamic>> _documentLines(Map document) {
  final raw = document['items'];
  if (raw is List) {
    final lines = raw
        .whereType<Map>()
        .map((item) => Map<String, dynamic>.from(item))
        .toList();
    if (lines.isNotEmpty) return lines;
  }
  return [Map<String, dynamic>.from(document)];
}

List<Map<String, dynamic>> _maps(dynamic value) => value is List
    ? value
          .whereType<Map>()
          .map((row) => Map<String, dynamic>.from(row))
          .toList()
    : <Map<String, dynamic>>[];

double _lineTaxable(Map item) {
  final explicit = item['taxable'];
  if (explicit != null) return _number(explicit);
  return _number(item['amount']) - _number(item['tax']);
}

double _number(dynamic value) => value is num
    ? value.toDouble()
    : double.tryParse('${value ?? ''}'.replaceAll(',', '').trim()) ?? 0;

double _money(double value) => (value * 100).roundToDouble() / 100;

String _stateCode(
  dynamic stateValue,
  dynamic gstinValue,
  Map<String, String> stateOptions,
) {
  final state = '${stateValue ?? ''}'.trim();
  if (RegExp(r'^\d{2}$').hasMatch(state) && stateOptions.containsKey(state)) {
    return state;
  }
  final gstin = '${gstinValue ?? ''}'.trim().toUpperCase();
  if (gstin.length >= 2) {
    final code = gstin.substring(0, 2);
    if (stateOptions.containsKey(code)) return code;
  }
  final normalized = state.toLowerCase().replaceAll(RegExp(r'[^a-z]'), '');
  for (final entry in stateOptions.entries) {
    final label = entry.value
        .replaceFirst(RegExp(r'^\d{2}-'), '')
        .toLowerCase()
        .replaceAll(RegExp(r'[^a-z]'), '');
    if (label == normalized) return entry.key;
  }
  return _stateAliases[normalized] ?? '';
}

const _stateAliases = <String, String>{
  'jammuandkashmir': '01',
  'himachalpradesh': '02',
  'punjab': '03',
  'chandigarh': '04',
  'uttarakhand': '05',
  'haryana': '06',
  'delhi': '07',
  'rajasthan': '08',
  'uttarpradesh': '09',
  'bihar': '10',
  'sikkim': '11',
  'arunachalpradesh': '12',
  'nagaland': '13',
  'manipur': '14',
  'mizoram': '15',
  'tripura': '16',
  'meghalaya': '17',
  'assam': '18',
  'westbengal': '19',
  'jharkhand': '20',
  'odisha': '21',
  'chhattisgarh': '22',
  'madhyapradesh': '23',
  'gujarat': '24',
  'damananddiu': '25',
  'dadraandnagarhavelianddamananddiu': '26',
  'maharashtra': '27',
  'karnataka': '29',
  'goa': '30',
  'lakshadweep': '31',
  'kerala': '32',
  'tamilnadu': '33',
  'puducherry': '34',
  'andamanandnicobarislands': '35',
  'telangana': '36',
  'andhrapradesh': '37',
  'ladakh': '38',
  'otherterritory': '97',
};

const _monthNames = <String>[
  'January',
  'February',
  'March',
  'April',
  'May',
  'June',
  'July',
  'August',
  'September',
  'October',
  'November',
  'December',
];

ArchiveFile _requiredPart(Archive archive, String name) =>
    archive.findFile(name) ??
    (throw FormatException('The GSTN utility is missing $name.'));

Map<String, String> _sheetParts(
  XmlDocument workbook,
  XmlDocument relationships,
) {
  final targets = <String, String>{};
  for (final relationship in relationships.findAllElements(
    'Relationship',
    namespaceUri: _packageRelationshipNamespace,
  )) {
    final id = relationship.getAttribute('Id');
    final target = relationship.getAttribute('Target');
    if (id != null && target != null) targets[id] = target;
  }
  final result = <String, String>{};
  for (final sheet in workbook.findAllElements(
    'sheet',
    namespaceUri: _sheetNamespace,
  )) {
    final name = sheet.getAttribute('name');
    final id = sheet.getAttribute(
      'id',
      namespaceUri: _documentRelationshipNamespace,
    );
    final target = id == null ? null : targets[id];
    if (name == null || target == null) continue;
    final resolved = target.startsWith('/')
        ? target.substring(1)
        : Uri.parse('xl/workbook.xml').resolve(target).path;
    result[name] = Uri.decodeComponent(resolved);
  }
  return result;
}

List<String> _readSharedStrings(Archive archive) {
  final file = archive.findFile('xl/sharedStrings.xml');
  if (file == null) return const [];
  final xml = XmlDocument.parse(utf8.decode(file.content));
  return [
    for (final item in xml.findAllElements('si', namespaceUri: _sheetNamespace))
      item
          .findAllElements('t', namespaceUri: _sheetNamespace)
          .map((text) => text.innerText)
          .join(),
  ];
}

Map<String, String> _readStateOptions(
  XmlDocument master,
  List<String> sharedStrings,
) {
  final options = <String, String>{};
  for (var row = 2; row <= 50; row++) {
    final label = _cellText(master, 'A$row', sharedStrings).trim();
    final match = RegExp(r'^(\d{2})-(.+)$').firstMatch(label);
    if (match != null) options[match.group(1)!] = label;
  }
  return options;
}

String _cellText(
  XmlDocument sheet,
  String address,
  List<String> sharedStrings,
) {
  final cell = sheet
      .findAllElements('c', namespaceUri: _sheetNamespace)
      .where((element) => element.getAttribute('r') == address)
      .firstOrNull;
  if (cell == null) return '';
  final type = cell.getAttribute('t');
  if (type == 'inlineStr') {
    return cell
        .findAllElements('t', namespaceUri: _sheetNamespace)
        .map((element) => element.innerText)
        .join();
  }
  final value = cell
      .findElements('v', namespaceUri: _sheetNamespace)
      .map((element) => element.innerText)
      .firstOrNull;
  if (value == null) return '';
  if (type == 's') {
    final index = int.tryParse(value);
    return index == null || index < 0 || index >= sharedStrings.length
        ? ''
        : sharedStrings[index];
  }
  return value;
}

void _clearRange(
  XmlDocument sheet,
  int firstRow,
  int lastRow,
  int firstColumn,
  int lastColumn,
) {
  for (var row = firstRow; row <= lastRow; row++) {
    for (var column = firstColumn; column <= lastColumn; column++) {
      _clearCell(sheet, '${_columnName(column)}$row');
    }
  }
}

void _clearCell(XmlDocument sheet, String address) {
  final cell = _findCell(sheet, address);
  if (cell == null ||
      cell.findElements('f', namespaceUri: _sheetNamespace).isNotEmpty) {
    return;
  }
  _removeCellValues(cell);
}

void _writeCell(XmlDocument sheet, String address, String value) {
  final cell = _findCell(sheet, address);
  if (cell == null) {
    throw FormatException(
      'The selected GSTN utility is missing input cell $address.',
    );
  }
  if (cell.findElements('f', namespaceUri: _sheetNamespace).isNotEmpty) {
    throw FormatException(
      'The selected GSTN utility marks input cell $address as a formula.',
    );
  }
  _removeCellValues(cell);
  cell.attributes.removeWhere((attribute) => attribute.name.local == 't');
  final stringValue =
      address == 'C5' ||
      address == 'C6' ||
      address == 'G5' ||
      address == 'G6' ||
      address.startsWith('B');
  if (stringValue) {
    cell.setAttribute('t', 'inlineStr');
    cell.children.add(
      XmlElement(XmlName.parts('is', namespaceUri: _sheetNamespace), [], [
        XmlElement(XmlName.parts('t', namespaceUri: _sheetNamespace), [], [
          XmlText(value),
        ]),
      ]),
    );
  } else {
    final number = double.tryParse(value);
    if (number == null || !number.isFinite) {
      throw FormatException('The amount for $address is not numeric.');
    }
    cell.children.add(
      XmlElement(XmlName.parts('v', namespaceUri: _sheetNamespace), [], [
        XmlText(value),
      ]),
    );
  }
}

XmlElement? _findCell(XmlDocument sheet, String address) => sheet
    .findAllElements('c', namespaceUri: _sheetNamespace)
    .where((element) => element.getAttribute('r') == address)
    .firstOrNull;

void _removeCellValues(XmlElement cell) {
  cell.children.removeWhere(
    (node) =>
        node is XmlElement &&
        (node.name.local == 'v' || node.name.local == 'is'),
  );
}

void _replacePart(Archive archive, ArchiveFile original, String text) {
  final replacement =
      ArchiveFile.bytes(original.name, Uint8List.fromList(utf8.encode(text)))
        ..mode = original.mode
        ..creationTime = original.creationTime
        ..lastModTime = original.lastModTime
        ..compression = original.compression
        ..comment = original.comment;
  archive.addFile(replacement);
}

int _columnNumber(String value) {
  var result = 0;
  for (final char in value.toUpperCase().codeUnits) {
    result = result * 26 + char - 64;
  }
  return result;
}

String _columnName(int number) {
  var value = number;
  var result = '';
  while (value > 0) {
    final remainder = (value - 1) % 26;
    result = String.fromCharCode(65 + remainder) + result;
    value = (value - 1) ~/ 26;
  }
  return result;
}

bool _sameBytes(List<int> left, List<int> right) {
  if (left.length != right.length) return false;
  for (var index = 0; index < left.length; index++) {
    if (left[index] != right[index]) return false;
  }
  return true;
}
