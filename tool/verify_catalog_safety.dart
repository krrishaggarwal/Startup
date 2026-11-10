import 'package:startup_app/core/catalog_safety.dart';

void check(bool condition, String message) {
  if (!condition) throw StateError(message);
}

void main() {
  final multiItemSale = <String, dynamic>{
    'id': 'sale1',
    'productId': 'first',
    'items': [
      {'productId': 'first'},
      {'productId': 'second'},
    ],
  };
  check(
    productHasHistory({
      'sales': [multiItemSale],
    }, 'second'),
    'A product in a non-first multi-item invoice line was deletable.',
  );
  check(
    productHasHistory({
      'returns': [
        {
          'items': [
            {'productId': 'returned'},
          ],
        },
      ],
    }, 'returned'),
    'A product referenced only by return lines was deletable.',
  );
  check(
    productHasHistory({
      'stockMovements': [
        {'productId': 'moved'},
      ],
    }, 'moved'),
    'A product with stock movement history was deletable.',
  );
  check(
    !productHasHistory({'sales': <dynamic>[], 'purchases': <dynamic>[]}, 'new'),
    'A product without history was incorrectly marked in use.',
  );
  check(
    productHasOnHandStock({'stock': 3}) &&
        productHasOnHandStock({'stock': -1}) &&
        !productHasOnHandStock({'stock': 0}) &&
        !productHasOnHandStock({'stock': '0'}),
    'Nonzero on-hand stock deletion safety is incorrect.',
  );
  print('Multi-item product deletion and on-hand stock safety verified.');
}
