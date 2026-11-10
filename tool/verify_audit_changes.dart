import 'dart:convert';

import 'package:startup_app/core/audit_changes.dart';

void check(bool condition, String message) {
  if (!condition) throw StateError(message);
}

void main() {
  final before = <String, dynamic>{
    'business': {'name': 'Old Shop', 'phone': '111'},
    'products': [
      {'id': 'p1', 'name': 'Rice', 'sellingPrice': 10, 'stock': 8},
      {'id': 'p2', 'name': 'Oil', 'sellingPrice': 20, 'stock': 4},
    ],
    'contacts': <Map<String, dynamic>>[],
    'users': <Map<String, dynamic>>[],
    'settings': {
      'whatsapp': {'accessToken': 'old-secret'},
    },
    'audit': <Map<String, dynamic>>[],
    'syncEvents': <Map<String, dynamic>>[],
  };
  final after = jsonDecode(jsonEncode(before)) as Map<String, dynamic>;
  after['business']['name'] = 'New Shop';
  after['products'][0]['stock'] = 6;
  after['products'].removeAt(1);
  after['contacts'].add({'id': 'c1', 'name': 'New Customer'});
  after['users'].add({
    'id': 'u1',
    'username': 'cashier',
    'salt': 'never-copy-this-value',
    'passwordHash': 'never-copy-this-value-either',
  });
  after['settings']['whatsapp']['accessToken'] = 'new-secret';
  after['syncEvents'].add({'id': 'sync1'});
  after['audit'].add({'action': 'this is metadata'});

  final changes = summarizeAuditChanges(before, after);
  check(
    changes.contains('business.name changed'),
    'Business field edit was not recorded.',
  );
  check(
    changes.any(
      (change) =>
          change.startsWith('products records:') &&
          change.contains('1 edited') &&
          change.contains('1 removed'),
    ),
    'Product edit/delete counts are incorrect.',
  );
  check(
    changes.contains('products fields changed: [stock]'),
    'Edited field names were not recorded.',
  );
  check(
    changes.contains('contacts records: 1 added'),
    'Contact creation was not recorded.',
  );
  check(
    changes.contains('users records: 1 added'),
    'User creation was not recorded.',
  );
  check(
    changes.contains('settings.whatsapp.accessToken changed'),
    'Credential change was not identified.',
  );
  check(
    changes.every(
      (change) => !change.contains('secret') && !change.contains('cashier'),
    ),
    'Audit summary leaked a secret or personal value.',
  );
  check(
    changes.every(
      (change) =>
          !change.startsWith('audit') && !change.startsWith('syncEvents'),
    ),
    'Audit metadata or sync internals were recorded as business edits.',
  );
  check(
    summarizeAuditChanges(before, before).isEmpty,
    'An unchanged snapshot produced audit noise.',
  );

  print(
    'Verified audit summaries capture entity/field changes without values or sync metadata.',
  );
}
