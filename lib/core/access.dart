const rolePermissions = <String, Set<String>>{
  'Owner': {
    'dashboard',
    'sales',
    'purchases',
    'products',
    'contacts',
    'payments',
    'expenses',
    'reports',
    'settings',
    'users',
    'delete',
    'backup',
    'import',
    'editProducts',
    'editContacts',
    'reorder',
    'export',
  },
  'Manager': {
    'dashboard',
    'sales',
    'purchases',
    'products',
    'contacts',
    'payments',
    'expenses',
    'reports',
    'settings',
    'backup',
    'import',
    'editProducts',
    'editContacts',
    'reorder',
    'export',
  },
  'Cashier': {'dashboard', 'sales', 'contacts', 'products', 'payments'},
  'Inventory staff': {
    'dashboard',
    'purchases',
    'products',
    'contacts',
    'editProducts',
    'reorder',
  },
};

/// Permission switches shown to an owner in Settings. User administration is
/// intentionally excluded: only the built-in Owner role can manage accounts.
const configurablePermissions = <String, String>{
  'dashboard': 'View dashboard',
  'sales': 'Create and view sales',
  'purchases': 'Create and view purchases',
  'products': 'View products',
  'contacts': 'View customers and suppliers',
  'payments': 'Record payments',
  'expenses': 'Record expenses',
  'reports': 'View financial reports and balances',
  'settings': 'Change business settings',
  'delete': 'Delete records',
  'backup': 'Create and restore backups',
  'import': 'Import data',
  'editProducts': 'Add and edit products',
  'editContacts': 'Add and edit customers and suppliers',
  'reorder': 'Send supplier reorder messages',
  'export': 'Export reports and data',
};

Set<String> permissionsForRole(String role, {Map<String, dynamic>? overrides}) {
  final defaults = rolePermissions[role] ?? const <String>{};
  if (role == 'Owner') return defaults;
  final saved = overrides?[role];
  if (saved is! List) return defaults;
  return saved.map((value) => '$value').toSet()..remove('users');
}

bool canRole(
  String role,
  String permission, {
  Map<String, dynamic>? overrides,
}) {
  if (permission == 'users') return role == 'Owner';
  return permissionsForRole(role, overrides: overrides).contains(permission);
}

String usernameKey(String value) => value.trim().toLowerCase();
