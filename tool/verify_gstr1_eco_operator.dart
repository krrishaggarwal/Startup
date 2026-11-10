import 'package:startup_app/core/ecommerce_operator_supplies.dart';

void check(bool condition, String message) {
  if (!condition) throw StateError(message);
}

void rejects(Map<String, dynamic> value, String message) {
  try {
    validateEcommerceOperatorSupply(value, now: DateTime(2026, 10, 31));
  } on FormatException {
    return;
  }
  throw StateError(message);
}

void main() {
  final base = <String, dynamic>{
    'businessGstin': '07ABCDE1234F1Z5',
    'supplyDate': '2026-10-12',
    'placeOfSupply': '27',
    'description': 'Passenger transport service',
    'hsn': '9964',
    'unit': 'OTH',
    'quantity': 1,
    'taxRate': 18,
    'taxableValue': 100,
    'igst': 18,
    'cgst': 0,
    'sgst': 0,
    'cess': 0,
    'documentValue': 118,
  };
  final cases = <Map<String, dynamic>>[
    {
      ...base,
      'section': 'B2B',
      'supplierGstin': '29ABCDE1234F1Z5',
      'recipientGstin': '27ABCDE1234F1Z5',
      'documentNumber': 'ECO-1001',
      'documentDate': '2026-10-12',
    },
    {...base, 'section': 'B2C', 'supplierGstin': '29ABCDE1234F1Z5'},
    {
      ...base,
      'section': 'URP2B',
      'recipientGstin': '27ABCDE1234F1Z5',
      'documentNumber': 'ECO-1002',
      'documentDate': '2026-10-12',
    },
    {...base, 'section': 'URP2C'},
  ];
  final supplies = cases
      .asMap()
      .entries
      .map(
        (entry) => validateEcommerceOperatorSupply({
          ...entry.value,
          'id': 'eco-${entry.key}',
        }, now: DateTime(2026, 10, 31)),
      )
      .toList();
  check(
    supplies.map((item) => item['section']).toSet().length == 4,
    'All four Table 15 supply classes were not retained.',
  );
  final workpaper = buildEcommerceOperatorSupplyWorkpaper(
    supplies,
    from: DateTime(2026, 10, 1),
    through: DateTime(2026, 10, 31),
    businessGstin: '07ABCDE1234F1Z5',
  );
  check(
    workpaper.length == 5 &&
        workpaper.skip(1).every((row) => row[13] == '100.00') &&
        workpaper.skip(1).every((row) => row[14] == '18.00'),
    'Table 15 workpaper values or business-GSTIN filtering are incorrect.',
  );
  check(
    buildEcommerceOperatorSupplyWorkpaper(
          supplies,
          businessGstin: '27ABCDE1234F1Z5',
        ).length ==
        1,
    'Table 15 workpaper did not isolate the selected business registration.',
  );

  rejects({
    ...base,
    'section': 'B2B',
    'supplierGstin': '',
    'recipientGstin': '',
  }, 'B2B Table 15 supply was accepted without registered-party GSTINs.');
  rejects({
    ...base,
    'section': 'URP2C',
    'supplierGstin': '29ABCDE1234F1Z5',
    'recipientGstin': '',
  }, 'URP2C Table 15 supply was accepted with a registered supplier GSTIN.');
  rejects({
    ...base,
    'section': 'URP2C',
    'igst': 12,
  }, 'A tax total inconsistent with the tax rate was accepted.');
  rejects({
    ...base,
    'section': 'B2B',
    'supplierGstin': '29ABCDE1234F1Z5',
    'recipientGstin': '27ABCDE1234F1Z5',
    'documentNumber': 'ECO#1001',
    'documentDate': '2026-10-12',
  }, 'An invalid Table 15 document number was accepted.');
  rejects({
    ...base,
    'section': 'URP2C',
    'taxableValue': double.nan,
  }, 'A non-finite taxable value was accepted.');
  rejects({
    ...base,
    'section': 'URP2C',
    'quantity': double.infinity,
  }, 'A non-finite quantity was accepted.');
  rejects({
    ...base,
    'section': 'URP2C',
    'documentValue': double.infinity,
  }, 'A non-finite document value was accepted.');
  rejects({
    ...base,
    'section': 'B2B',
    'supplierGstin': '29ABCDE1234F1Z5',
    'recipientGstin': '27ABCDE1234F1Z5',
    'documentNumber': 'ECO-1003',
    'documentDate': '2026-11-01',
  }, 'A future document date was accepted.');
  print(
    'GSTR-1 Table 15 classes, tax validation, date filters, and GSTIN filters verified.',
  );
}
