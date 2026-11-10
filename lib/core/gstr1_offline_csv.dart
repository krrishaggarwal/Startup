import 'gst_registrations.dart';

/// Creates section CSVs using the GSTN Returns Offline Tool's section-wise
/// GSTR-1 column order. These files are inputs to the offline utility, not
/// portal JSON and not proof that a return is ready to file.
Gstr1OfflineExport buildGstr1OfflineCsvExport(
  List<List<String>> workpaper, {
  Map<String, String> unregisteredCreditNoteTypes = const {},
  List<List<String>> table15ReviewWorkpaper = const [],
}) {
  if (workpaper.isEmpty || workpaper.first.length < 20) {
    throw const FormatException('The GSTR-1 workpaper is incomplete.');
  }
  final b2b = <List<String>>[];
  final b2cl = <List<String>>[];
  final b2cs = <List<String>>[];
  final cdnr = <List<String>>[];
  final cdnur = <List<String>>[];
  final hsnB2b = <List<String>>[];
  final hsnB2c = <List<String>>[];
  final eco = <List<String>>[];
  final advanceTax = <List<String>>[];
  final advanceAdjustments = <List<String>>[];
  final table8 = <String, List<double>>{};
  final documentSeries =
      <String, ({String nature, String from, String to, int count})>{};
  final seenDocuments = <String>{};
  final issues = <String>{};

  for (final row in workpaper.skip(1)) {
    if (row.length < 20) {
      issues.add('Skipped a malformed workpaper row.');
      continue;
    }
    final section = row[0];
    final isCreditNote =
        section == 'CDNR' ||
        section == 'CDNUR' ||
        section.startsWith('TABLE8-CREDIT-');
    final isOutwardInvoice =
        section == 'B2B' ||
        section == 'B2CL' ||
        section == 'B2CS-DETAIL' ||
        (section.startsWith('TABLE8-') &&
            section != 'TABLE8-SUMMARY' &&
            !isCreditNote);
    if (isCreditNote || isOutwardInvoice) {
      final uniqueKey =
          '${isCreditNote ? 'Credit Note' : 'Invoice'}|${row[1]}|${row[3]}';
      if (seenDocuments.add(uniqueKey)) {
        _recordDocumentSeries(
          documentSeries,
          nature: isCreditNote ? 'Credit Note' : 'Invoices for outward supply',
          period: row[1],
          number: row[3].trim(),
          issues: issues,
        );
      }
    }
    if (section == 'B2CS-SUMMARY') {
      final pos = gstnPlaceOfSupply(row[7]);
      if (pos == null) {
        issues.add('B2CS ${row[1]} has an unknown place-of-supply state code.');
        continue;
      }
      b2cs.add([
        'OE',
        pos,
        _number(row[12]).toString(),
        '',
        _money(row[13]),
        _money(row[17]),
        '',
      ]);
      continue;
    }
    if (section == 'ECO14-TCS-SUMMARY' || section == 'ECO14-9(5)-SUMMARY') {
      final operatorGstin = row[5].trim().toUpperCase();
      if (!isValidGstin(operatorGstin)) {
        issues.add(
          '${row[1]} e-commerce summary has an invalid operator GSTIN.',
        );
        continue;
      }
      eco.add([
        section == 'ECO14-TCS-SUMMARY' ? 'TCS' : '9(5)',
        operatorGstin,
        _money(row[13]),
        _money(row[16]),
        _money(row[14]),
        _money(row[15]),
        _money(row[17]),
      ]);
      continue;
    }
    if (section == 'TABLE11A-SUMMARY' || section == 'TABLE11B-SUMMARY') {
      final supplierGstin = row[2].trim().toUpperCase();
      final pos = gstnPlaceOfSupply(row[7]);
      final rate = _number(row[12]);
      if (!isValidGstin(supplierGstin)) {
        issues.add('${row[1]} Table 11 summary has an invalid supplier GSTIN.');
      }
      if (pos == null) {
        issues.add(
          '${row[1]} Table 11 summary has an unknown place-of-supply code.',
        );
        continue;
      }
      if (rate <= 0 || rate > 40) {
        issues.add('${row[1]} Table 11 summary has an invalid tax rate.');
        continue;
      }
      final outputRow = [
        pos,
        rate.toString(),
        _money(row[13]),
        _money(row[16]),
        _money(row[14]),
        _money(row[15]),
        _money(row[17]),
      ];
      (section == 'TABLE11A-SUMMARY' ? advanceTax : advanceAdjustments).add(
        outputRow,
      );
      continue;
    }
    if ((section == 'B2B' || section == 'B2CL' || section == 'B2CS-DETAIL') &&
        row[8].trim().isEmpty) {
      issues.add('${row[3]} has no HSN/SAC code for the HSN summary.');
    }
    if (section.startsWith('TABLE8-') && section != 'TABLE8-SUMMARY') {
      final posCode = row[7].trim();
      final supplierState = row[2].length >= 2 ? row[2].substring(0, 2) : '';
      final pos = gstnPlaceOfSupply(posCode);
      if (pos == null || !RegExp(r'^\d{2}$').hasMatch(supplierState)) {
        issues.add('${row[3]} table 8 supply has an unknown state code.');
        continue;
      }
      final treatment = section
          .replaceFirst('TABLE8-CREDIT-', '')
          .replaceFirst('TABLE8-', '');
      final isCredit = section.startsWith('TABLE8-CREDIT-');
      final category =
          '${supplierState == posCode ? 'Intra-State' : 'Inter-State'} supplies to ${row[5].trim().isEmpty ? 'unregistered' : 'registered'} persons';
      final values = table8.putIfAbsent(category, () => [0.0, 0.0, 0.0]);
      final treatmentIndex = switch (treatment) {
        'NILRATED' => 0,
        'EXEMPT' => 1,
        'NONGST' => 2,
        _ => -1,
      };
      if (treatmentIndex < 0) {
        issues.add('${row[3]} has an unsupported table 8 tax treatment.');
      } else {
        values[treatmentIndex] += (isCredit ? -1 : 1) * _number(row[13]);
      }
      continue;
    }
    if (section == 'B2B' ||
        section == 'B2CL' ||
        section == 'CDNR' ||
        section == 'CDNUR') {
      final pos = gstnPlaceOfSupply(row[7]);
      final taxable = _money(row[13]);
      final cess = _money(row[17]);
      final note = row[3].trim();
      final date = _gstDate(row[4]);
      if (!isValidGstin(row[2])) {
        issues.add('$note has an invalid supplier GSTIN.');
      }
      if (pos == null) {
        issues.add('$note has an unknown place-of-supply state code.');
      }
      if (note.isEmpty) {
        issues.add('A $section document has no document number.');
      }
      if (date == null) issues.add('$note has an invalid GST document date.');
      if (section == 'B2B' || section == 'CDNR') {
        if (!isValidGstin(row[5])) {
          issues.add('$note needs a valid recipient GSTIN for $section.');
        }
        if (row[6].trim().isEmpty) {
          issues.add('$note is missing the recipient name.');
        }
      }
      if (pos == null || note.isEmpty || date == null) continue;
      if (section == 'B2B') {
        b2b.add([
          row[5],
          row[6],
          note,
          date,
          _money(row[18]),
          pos,
          'N',
          '',
          'Regular B2B',
          '',
          _number(row[12]).toString(),
          taxable,
          cess,
        ]);
      } else if (section == 'B2CL') {
        b2cl.add([
          note,
          date,
          _money(row[18]),
          pos,
          '',
          _number(row[12]).toString(),
          taxable,
          cess,
          '',
        ]);
      } else if (section == 'CDNR') {
        cdnr.add([
          row[5],
          row[6],
          note,
          date,
          'C',
          pos,
          'N',
          'Regular B2B',
          '-${_money(row[18])}',
          '',
          _number(row[12]).toString(),
          taxable,
          cess,
        ]);
      } else {
        final originalSection = unregisteredCreditNoteTypes[row[3]] ?? 'B2CS';
        cdnur.add([
          originalSection,
          note,
          date,
          'C',
          pos,
          '-${_money(row[18])}',
          '',
          _number(row[12]).toString(),
          taxable,
          cess,
        ]);
      }
      continue;
    }
    if (section == 'HSN-B2B' || section == 'HSN-B2C') {
      final unit = _uqc(row[10]);
      if (row[8].trim().isEmpty) {
        issues.add('An HSN summary row has no HSN/SAC code.');
        continue;
      }
      if (!RegExp(r'^(\d{4}|\d{6}|\d{8})$').hasMatch(row[8].trim())) {
        issues.add(
          'HSN/SAC ${row[8]} must be a 4, 6, or 8 digit code for the GSTR-1 HSN summary.',
        );
        continue;
      }
      if (unit == null) {
        issues.add(
          'HSN ${row[8]} has unit "${row[10]}"; map it to a GSTN UQC before export.',
        );
        continue;
      }
      final total =
          _number(row[13]) +
          _number(row[14]) +
          _number(row[15]) +
          _number(row[16]) +
          _number(row[17]);
      (section == 'HSN-B2B' ? hsnB2b : hsnB2c).add([
        row[8],
        row[9],
        unit,
        _number(row[11]).toString(),
        _money(total),
        _money(_number(row[13])),
        _money(_number(row[16])),
        _money(_number(row[14])),
        _money(_number(row[15])),
        _money(_number(row[17])),
        _number(row[12]).toString(),
      ]);
    }
  }

  final files = <String, List<List<String>>>{};
  void add(String name, List<String> header, List<List<String>> rows) {
    if (rows.isNotEmpty) files[name] = [header, ...rows];
  }

  add('b2b,sez,de.csv', const [
    'GSTIN/UIN of Recipient',
    'Receiver Name',
    'Invoice Number',
    'Invoice date',
    'Invoice Value',
    'Place Of Supply',
    'Reverse Charge',
    'Applicable % of Tax Rate',
    'Invoice Type',
    'E-Commerce GSTIN',
    'Rate',
    'Taxable Value',
    'Cess Amount',
  ], b2b);
  add('at.csv', const [
    'Place Of Supply',
    'Rate',
    'Gross Advance Received',
    'Integrated Tax Amount',
    'Central Tax Amount',
    'State/UT Tax Amount',
    'Cess Amount',
  ], advanceTax);
  add('atadj.csv', const [
    'Place Of Supply',
    'Rate',
    'Gross Advance Adjusted',
    'Integrated Tax Amount',
    'Central Tax Amount',
    'State/UT Tax Amount',
    'Cess Amount',
  ], advanceAdjustments);
  add('eco.csv', const [
    'Liability Type',
    'GSTIN of E-Commerce Operator',
    'Net Value of Supplies',
    'Integrated Tax Amount',
    'Central Tax Amount',
    'State/UT Tax Amount',
    'Cess Amount',
  ], eco);
  if (table15ReviewWorkpaper.length > 1) {
    final header = table15ReviewWorkpaper.first;
    final rows = table15ReviewWorkpaper.skip(1).where((row) {
      if (row.length < header.length) {
        issues.add('Skipped a malformed Table 15 review row.');
        return false;
      }
      return true;
    }).toList();
    if (rows.isNotEmpty) {
      files['table15-review.csv'] = [
        ...table15ReviewWorkpaper.take(1),
        ...rows,
      ];
    }
  }
  add('b2cl.csv', const [
    'Invoice Number',
    'Invoice date',
    'Invoice Value',
    'Place Of Supply',
    'Applicable % of Tax Rate',
    'Rate',
    'Taxable Value',
    'Cess Amount',
    'E-Commerce GSTIN',
  ], b2cl);
  add('b2cs.csv', const [
    'Type',
    'Place Of Supply',
    'Rate',
    'Applicable % of Tax Rate',
    'Taxable Value',
    'Cess Amount',
    'E-Commerce GSTIN',
  ], b2cs);
  add('cdnr.csv', const [
    'GSTIN/UIN of Recipient',
    'Receiver Name',
    'Note Number',
    'Note Date',
    'Note Type',
    'Place Of Supply',
    'Reverse Charge',
    'Note Supply Type',
    'Note Value',
    'Applicable % of Tax Rate',
    'Rate',
    'Taxable Value',
    'Cess Amount',
  ], cdnr);
  add('cdnur.csv', const [
    'UR Type',
    'Note Number',
    'Note Date',
    'Note Type',
    'Place Of Supply',
    'Note Value',
    'Applicable % of Tax Rate',
    'Rate',
    'Taxable Value',
    'Cess Amount',
  ], cdnur);
  add('hsn(b2b).csv', const [
    'HSN',
    'Description',
    'UQC',
    'Total Quantity',
    'Total Value',
    'Taxable Value',
    'Integrated Tax Amount',
    'Central Tax Amount',
    'State/UT Tax Amount',
    'Cess Amount',
    'Rate',
  ], hsnB2b);
  add('hsn(b2c).csv', const [
    'HSN',
    'Description',
    'UQC',
    'Total Quantity',
    'Total Value',
    'Taxable Value',
    'Integrated Tax Amount',
    'Central Tax Amount',
    'State/UT Tax Amount',
    'Cess Amount',
    'Rate',
  ], hsnB2c);
  if (table8.isNotEmpty) {
    final rows = <List<String>>[];
    for (final category in table8.keys.toList()..sort()) {
      final amounts = table8[category]!;
      rows.add([category, for (final amount in amounts) _money(amount)]);
    }
    files['exemp.csv'] = [
      const [
        'Description',
        'Nil Rated Supplies',
        'Exempted(other than nil rated/non GST supply)',
        'Non-GST Supplies',
      ],
      ...rows,
    ];
  }
  if (documentSeries.isNotEmpty) {
    final entries = documentSeries.values.toList()
      ..sort((a, b) {
        final byNature = a.nature.compareTo(b.nature);
        if (byNature != 0) return byNature;
        return a.from.compareTo(b.from);
      });
    files['docs.csv'] = [
      const [
        'Nature of Document',
        'Sr. No. From',
        'Sr. No. To',
        'Total Number',
        'Cancelled',
      ],
      for (final entry in entries)
        [entry.nature, entry.from, entry.to, '${entry.count}', '0'],
    ];
  }
  return Gstr1OfflineExport(files: files, issues: issues.toList()..sort());
}

void _recordDocumentSeries(
  Map<String, ({String nature, String from, String to, int count})> series, {
  required String nature,
  required String period,
  required String number,
  required Set<String> issues,
}) {
  if (number.isEmpty) {
    issues.add(
      'A $nature document has no document number for the document summary.',
    );
    return;
  }
  final match = RegExp(r'^(.*?)(\d+)$').firstMatch(number);
  final prefix = match?.group(1) ?? '';
  final numeric = int.tryParse(match?.group(2) ?? '');
  final key = '$nature|$period|$prefix';
  final previous = series[key];
  if (previous == null) {
    series[key] = (nature: nature, from: number, to: number, count: 1);
    return;
  }
  final low = _serialValue(previous.from);
  final high = _serialValue(previous.to);
  final current = numeric;
  final lower = low == null || current == null
      ? (number.compareTo(previous.from) < 0 ? number : previous.from)
      : current < low
      ? number
      : previous.from;
  final upper = high == null || current == null
      ? (number.compareTo(previous.to) > 0 ? number : previous.to)
      : current > high
      ? number
      : previous.to;
  series[key] = (
    nature: nature,
    from: lower,
    to: upper,
    count: previous.count + 1,
  );
}

int? _serialValue(String number) {
  final match = RegExp(r'^(.*?)(\d+)$').firstMatch(number);
  return int.tryParse(match?.group(2) ?? '');
}

class Gstr1OfflineExport {
  const Gstr1OfflineExport({required this.files, required this.issues});
  final Map<String, List<List<String>>> files;
  final List<String> issues;
}

String encodeGstr1Csv(List<List<String>> rows) =>
    '\uFEFF${rows.map((row) => row.map(_csv).join(',')).join('\r\n')}\r\n';

String _csv(String value) => '"${value.replaceAll('"', '""')}"';
String _money(Object value) =>
    (value is num ? value.toDouble() : double.tryParse('$value') ?? 0)
        .toStringAsFixed(2);
double _number(String value) => double.tryParse(value.trim()) ?? 0;

String? _gstDate(String value) {
  final date = DateTime.tryParse(value);
  if (date == null) return null;
  const months = [
    'Jan',
    'Feb',
    'Mar',
    'Apr',
    'May',
    'Jun',
    'Jul',
    'Aug',
    'Sep',
    'Oct',
    'Nov',
    'Dec',
  ];
  return '${date.day}-${months[date.month - 1]}-${date.year}';
}

String? gstnPlaceOfSupply(String value) {
  const states = {
    '01': 'Jammu and Kashmir',
    '02': 'Himachal Pradesh',
    '03': 'Punjab',
    '04': 'Chandigarh',
    '05': 'Uttarakhand',
    '06': 'Haryana',
    '07': 'Delhi',
    '08': 'Rajasthan',
    '09': 'Uttar Pradesh',
    '10': 'Bihar',
    '11': 'Sikkim',
    '12': 'Arunachal Pradesh',
    '13': 'Nagaland',
    '14': 'Manipur',
    '15': 'Mizoram',
    '16': 'Tripura',
    '17': 'Meghalaya',
    '18': 'Assam',
    '19': 'West Bengal',
    '20': 'Jharkhand',
    '21': 'Odisha',
    '22': 'Chhattisgarh',
    '23': 'Madhya Pradesh',
    '24': 'Gujarat',
    '26': 'Dadra and Nagar Haveli and Daman and Diu',
    '27': 'Maharashtra',
    '28': 'Andhra Pradesh',
    '29': 'Karnataka',
    '30': 'Goa',
    '31': 'Lakshadweep',
    '32': 'Kerala',
    '33': 'Tamil Nadu',
    '34': 'Puducherry',
    '35': 'Andaman and Nicobar Islands',
    '36': 'Telangana',
    '37': 'Andhra Pradesh',
    '38': 'Ladakh',
    '97': 'Other Territory',
  };
  final code = value.trim();
  final name = states[code];
  return name == null ? null : '$code-$name';
}

String? _uqc(String value) {
  final unit = value.trim().toLowerCase().replaceAll(RegExp(r'\s+'), ' ');
  const units = {
    'bag': 'BAG-BAGS',
    'bags': 'BAG-BAGS',
    'bale': 'BAL-BALE',
    'bales': 'BAL-BALE',
    'box': 'BOX-BOX',
    'boxes': 'BOX-BOX',
    'bundle': 'BUN-BUNDLES',
    'bundles': 'BUN-BUNDLES',
    'carton': 'CTN-CARTONS',
    'cartons': 'CTN-CARTONS',
    'gram': 'GMS-GRAMMES',
    'grams': 'GMS-GRAMMES',
    'kg': 'KGS-KILOGRAMS',
    'kgs': 'KGS-KILOGRAMS',
    'kilogram': 'KGS-KILOGRAMS',
    'kilograms': 'KGS-KILOGRAMS',
    'kilolitre': 'KLR-KILOLITRE',
    'kilolitres': 'KLR-KILOLITRE',
    'litre': 'LTR-LITRES',
    'litres': 'LTR-LITRES',
    'l': 'LTR-LITRES',
    'meter': 'MTR-METERS',
    'meters': 'MTR-METERS',
    'metre': 'MTR-METERS',
    'metres': 'MTR-METERS',
    'number': 'NOS-NUMBERS',
    'numbers': 'NOS-NUMBERS',
    'nos': 'NOS-NUMBERS',
    'piece': 'PCS-PIECES',
    'pieces': 'PCS-PIECES',
    'pcs': 'PCS-PIECES',
    'pair': 'PRS-PAIRS',
    'pairs': 'PRS-PAIRS',
    'set': 'SET-SETS',
    'sets': 'SET-SETS',
    'ton': 'TON-TONNES',
    'tonne': 'TON-TONNES',
    'tonnes': 'TON-TONNES',
    'unit': 'UNT-UNITS',
    'units': 'UNT-UNITS',
    'dozen': 'DOZ-DOZENS',
    'dozens': 'DOZ-DOZENS',
  };
  final directCode = value.trim().toUpperCase();
  if (units.containsKey(unit)) return units[unit];
  if (units.values.toSet().contains(directCode)) return directCode;
  return null;
}
