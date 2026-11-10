import 'dart:io';
import 'dart:convert';

import 'package:archive/archive.dart';
import 'package:startup_app/core/gstr3b_offline_utility.dart';
import 'package:xml/xml.dart';

const sheetNamespace =
    'http://schemas.openxmlformats.org/spreadsheetml/2006/main';

Future<void> main(List<String> args) async {
  if (args.length != 2) {
    throw ArgumentError(
      'Usage: dart tool/verify_gstr3b_offline_utility.dart <utility.xlsm> <YYYY-MM>',
    );
  }
  final templateFile = File(args[0]);
  if (!await templateFile.exists()) {
    throw ArgumentError('Template file not found: ${args[0]}');
  }
  final periodParts = args[1].split('-');
  if (periodParts.length != 2) {
    throw ArgumentError('Return period must use YYYY-MM.');
  }
  final year = int.tryParse(periodParts[0]);
  final month = int.tryParse(periodParts[1]);
  if (year == null || month == null || month < 1 || month > 12) {
    throw ArgumentError('Return period must use a valid YYYY-MM month.');
  }

  const gstin = '29ABCDE1234F1Z5';
  final date = '$year-${month.toString().padLeft(2, '0')}-05';
  final data = <String, dynamic>{
    'business': {
      'name': 'Utility verification business',
      'gstin': gstin,
      'gstState': '29',
    },
    'contacts': [
      {'id': 'buyer', 'type': 'Customer', 'gstin': '', 'gstState': '27'},
      {
        'id': 'supplier',
        'type': 'Supplier',
        'gstin': '29ABCDE1234F1Z5',
        'gstState': '29',
      },
    ],
    'sales': [
      {
        'id': 'sale-1',
        'date': date,
        'businessGstin': gstin,
        'contactId': 'buyer',
        'items': [
          {
            'gstTreatment': 'Taxable',
            'taxType': 'Inter-state',
            'taxRate': 18,
            'taxable': 100,
            'igst': 18,
            'cgst': 0,
            'sgst': 0,
            'cess': 0,
          },
        ],
      },
    ],
    'purchases': [
      {
        'id': 'purchase-1',
        'date': date,
        'businessGstin': gstin,
        'contactId': 'supplier',
        'items': [
          {'gstTreatment': 'Exempt', 'taxable': 50, 'tax': 0},
        ],
      },
    ],
    'ecommerceOperatorSupplies': [
      {
        'businessGstin': gstin,
        'supplyDate': date,
        'taxableValue': 25,
        'igst': 4.5,
        'cgst': 0,
        'sgst': 0,
        'cess': 0,
      },
    ],
  };
  final prepared = prepareGstr3bOfflineUtility(
    templateBytes: await templateFile.readAsBytes(),
    data: data,
    businessGstin: gstin,
    period: DateTime(year, month),
  );
  final archive = ZipDecoder().decodeBytes(prepared.bytes);
  final macro = archive.findFile('xl/vbaProject.bin');
  if (macro == null || macro.content.isEmpty) {
    throw StateError('Prepared workbook is missing its VBA macro project.');
  }
  if (prepared.populatedCellCount < 10 || prepared.reviewNotes.isEmpty) {
    throw StateError(
      'Prepared workbook did not include expected data or review notes.',
    );
  }
  final returnSheet = XmlDocument.parse(
    utf8.decode(archive.findFile('xl/worksheets/sheet2.xml')!.content),
  );
  final fiscalYearStart = month >= 4 ? year : year - 1;
  final expectedFiscalYear =
      '$fiscalYearStart-${((fiscalYearStart + 1) % 100).toString().padLeft(2, '0')}';
  _expect(
    _cell(returnSheet, 'G5') == expectedFiscalYear,
    'Fiscal year was not written.',
  );
  _expect(
    _cell(returnSheet, 'G6') == _monthName(month),
    'Return month was not written.',
  );
  _expect(_cell(returnSheet, 'C5') == gstin, 'Selected GSTIN was not written.');
  _expect(
    _cell(returnSheet, 'C11') == '100.00',
    'Outward taxable value was not written.',
  );
  _expect(_cell(returnSheet, 'D11') == '18.00', 'Outward IGST was not written.');
  _expect(
    _cell(returnSheet, 'C22') == '25.00',
    'Table 3.1.1(i) value was not written.',
  );
  _expect(
    _cell(returnSheet, 'E48') == '50.00',
    'Table 5 inward value was not written.',
  );
  _expect(
    _cell(returnSheet, 'B88') == '27-Maharashtra',
    'Table 3.2 place of supply was not written.',
  );
  _expect(
    _cell(returnSheet, 'D74').isEmpty,
    'A demo tax-payment value remains.',
  );
  _expect(
    _formula(returnSheet, 'C74').isNotEmpty,
    'A GSTN utility formula was removed.',
  );
  stdout.writeln(
    'GSTN utility compatibility passed for ${templateFile.path} / ${args[1]}. '
    'Populated ${prepared.populatedCellCount} fields and preserved the macro project.',
  );
}

String _cell(XmlDocument sheet, String address) {
  final cell = sheet
      .findAllElements('c', namespaceUri: sheetNamespace)
      .where((element) => element.getAttribute('r') == address)
      .firstOrNull;
  if (cell == null) return '';
  if (cell.getAttribute('t') == 'inlineStr') {
    return cell
        .findAllElements('t', namespaceUri: sheetNamespace)
        .map((element) => element.innerText)
        .join();
  }
  return cell
          .findElements('v', namespaceUri: sheetNamespace)
          .map((element) => element.innerText)
          .firstOrNull ??
      '';
}

String _formula(XmlDocument sheet, String address) {
  final cell = sheet
      .findAllElements('c', namespaceUri: sheetNamespace)
      .where((element) => element.getAttribute('r') == address)
      .firstOrNull;
  return cell
          ?.findElements('f', namespaceUri: sheetNamespace)
          .map((element) => element.innerText)
          .firstOrNull ??
      '';
}

String _monthName(int month) => const [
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
][month - 1];

void _expect(bool condition, String message) {
  if (!condition) throw StateError(message);
}
