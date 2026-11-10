import 'package:flutter_riverpod/flutter_riverpod.dart';

import 'app_providers.dart';
import 'document_history.dart';

/// Query-side repositories project the unlocked encrypted workspace into
/// domain-specific collections for screens. Writes remain atomic full
/// snapshots through WorkspaceRepository after domain validation/posting.
class ProductRepository {
  const ProductRepository(this._snapshot);

  final Map<String, dynamic> _snapshot;

  List<Map<String, dynamic>> all() => _records(_snapshot, 'products');

  Map<String, dynamic>? findById(String id) =>
      all().where((product) => '${product['id']}' == id).firstOrNull;
}

class ContactRepository {
  const ContactRepository(this._snapshot);

  final Map<String, dynamic> _snapshot;

  List<Map<String, dynamic>> all({String? type}) => _records(
    _snapshot,
    'contacts',
  ).where((contact) => type == null || contact['type'] == type).toList();

  Map<String, dynamic>? findById(String id) =>
      all().where((contact) => '${contact['id']}' == id).firstOrNull;
}

class SalesRepository {
  const SalesRepository(this._snapshot);

  final Map<String, dynamic> _snapshot;

  List<Map<String, dynamic>> history() =>
      documentHistory(_snapshot, collection: 'sales');
}

class PurchaseRepository {
  const PurchaseRepository(this._snapshot);

  final Map<String, dynamic> _snapshot;

  List<Map<String, dynamic>> history() =>
      documentHistory(_snapshot, collection: 'purchases');
}

final productRepositoryProvider = Provider<ProductRepository>(
  (ref) => ProductRepository(ref.watch(workspaceDataProvider)),
);

final contactRepositoryProvider = Provider<ContactRepository>(
  (ref) => ContactRepository(ref.watch(workspaceDataProvider)),
);

final salesRepositoryProvider = Provider<SalesRepository>(
  (ref) => SalesRepository(ref.watch(workspaceDataProvider)),
);

final purchaseRepositoryProvider = Provider<PurchaseRepository>(
  (ref) => PurchaseRepository(ref.watch(workspaceDataProvider)),
);

List<Map<String, dynamic>> _records(
  Map<String, dynamic> snapshot,
  String key,
) => (snapshot[key] as List? ?? const [])
    .whereType<Map>()
    .map((record) => Map<String, dynamic>.from(record))
    .toList();
