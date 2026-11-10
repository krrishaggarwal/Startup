import 'package:startup_app/core/column_mapping.dart';

void check(bool condition, String message) {
  if (!condition) throw StateError(message);
}

void main() {
  const aliases = <String, List<String>>{
    'name': ['name', 'productname', 'item'],
    'sku': ['sku', 'barcode', 'code'],
    'stock': ['stock', 'quantity', 'qty'],
  };
  final mapping = suggestColumnMapping([
    'itemcode',
    'productname',
    'qty',
  ], aliases);
  check(
    mapping['name'] == 1 && mapping['stock'] == 2 && mapping['sku'] == -1,
    'Column suggestions did not use normalized aliases.',
  );
  mapping['sku'] = 0;
  final row = mapImportRow(
    cells: ['R-10', 'Basmati rice', '12'],
    fieldAliases: aliases,
    mapping: mapping,
  );
  check(
    row['name'] == 'Basmati rice' &&
        row['productname'] == 'Basmati rice' &&
        row['sku'] == 'R-10' &&
        row['code'] == 'R-10' &&
        row['stock'] == '12',
    'Mapped spreadsheet values were not copied to importer fields.',
  );
  print('Spreadsheet column mapping verifier passed.');
}
