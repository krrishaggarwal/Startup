import 'package:flutter_test/flutter_test.dart';
import 'package:startup_app/core/workspace_search.dart';

void main() {
  final data = {
    'products': [
      {'id': 'p', 'name': 'Tea', 'sku': 'GREEN', 'password': 'hidden'},
    ],
    'contacts': [
      {'id': 'c', 'name': 'Tea buyer', 'phone': '123'},
    ],
    'sales': [
      {'id': 's', 'number': 'INV-1', 'contact': 'Tea buyer', 'amount': 999},
    ],
    'purchases': [
      {'id': 'b', 'number': 'PUR-1', 'contact': 'Tea supplier'},
    ],
  };
  test('global search enforces page and financial permissions', () {
    expect(searchWorkspace(data, {}, 'tea'), isEmpty);
    expect(
      searchWorkspace(data, {'products', 'sales'}, 'tea').map((r) => r.id),
      ['p'],
    );
    expect(
      searchWorkspace(data, {
        'products',
        'contacts',
        'sales',
        'reports',
      }, 'tea').map((r) => r.id),
      ['p', 'c', 's'],
    );
    expect(
      searchWorkspace(data, {'purchases', 'reports'}, 'tea').map((r) => r.id),
      ['b'],
    );
  });
  test('search is trimmed and case insensitive without searching secret or amount fields', () {
    expect(searchWorkspace(data, {'products'}, ' green ').single.id, 'p');
    expect(searchWorkspace(data, {'products'}, 'hidden'), isEmpty);
    expect(searchWorkspace(data, {'sales', 'reports'}, '999'), isEmpty);
    expect(searchWorkspace(data, {'products'}, ' '), isEmpty);
  });
}
