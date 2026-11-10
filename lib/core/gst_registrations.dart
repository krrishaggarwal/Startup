/// Returns the primary registration and any additional business branches.
List<Map<String, dynamic>> gstRegistrationsForBusiness(Map business) {
  final registrations = <Map<String, dynamic>>[];
  final primaryGstin = _cleanGstin(business['gstin']);
  if (primaryGstin.isNotEmpty) {
    registrations.add({
      'id': 'primary',
      'name': '${business['gstState'] ?? ''}'.trim().isEmpty
          ? 'Primary registration'
          : 'Primary · ${business['gstState']}',
      'gstin': primaryGstin,
      'gstState': '${business['gstState'] ?? ''}'.trim(),
      'address': '${business['address'] ?? ''}'.trim(),
      'location': '${business['location'] ?? ''}'.trim(),
      'pincode': '${business['pincode'] ?? ''}'.trim(),
      'primary': true,
    });
  }
  for (final raw in (business['gstRegistrations'] as List? ?? const [])) {
    if (raw is! Map) continue;
    final gstin = _cleanGstin(raw['gstin']);
    if (!isValidGstin(gstin) ||
        registrations.any((registration) => registration['gstin'] == gstin)) {
      continue;
    }
    registrations.add({
      ...Map<String, dynamic>.from(raw),
      'gstin': gstin,
      'gstState': '${raw['gstState'] ?? gstin.substring(0, 2)}'.trim(),
      'address': '${raw['address'] ?? ''}'.trim(),
      'location': '${raw['location'] ?? ''}'.trim(),
      'pincode': '${raw['pincode'] ?? ''}'.trim(),
      'name': '${raw['name'] ?? 'Branch'}'.trim(),
      'primary': false,
    });
  }
  return registrations;
}

bool isValidGstin(String value) =>
    RegExp(r'^[0-9]{2}[A-Z]{5}[0-9]{4}[A-Z][1-9A-Z]Z[0-9A-Z]$')
        .hasMatch(_cleanGstin(value));

String _cleanGstin(dynamic value) => '${value ?? ''}'.trim().toUpperCase();
