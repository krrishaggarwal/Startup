import 'dart:convert';

import 'audit_changes.dart';

/// CRM data lives on the existing contact so a lead can become a customer
/// without copying an identity, balance, or transaction history.
Map<String, dynamic> saveCrmContact(
  Map<String, dynamic> source, {
  required String id,
  required String name,
  required String phone,
  required String actor,
  required DateTime at,
}) {
  final cleanName = name.trim();
  final cleanPhone = phone.trim();
  if (id.trim().isEmpty || cleanName.isEmpty) {
    throw const FormatException('Enter a prospect name.');
  }
  final contacts = (source['contacts'] as List? ?? const []).whereType<Map>();
  if (contacts.any((row) => row['id'] == id)) {
    throw const FormatException('This contact ID already exists.');
  }
  if (contactPhoneConflict(source, cleanPhone)) {
    throw const FormatException(
      'A contact with this phone already exists. Open that person instead.',
    );
  }
  if (cleanPhone.isEmpty &&
      contacts.any(
        (row) =>
            '${row['name'] ?? ''}'.trim().toLowerCase() ==
            cleanName.toLowerCase(),
      )) {
    throw const FormatException(
      'A contact with this name already exists. Open that person instead.',
    );
  }
  final data = _copy(source);
  (data.putIfAbsent('contacts', () => <dynamic>[]) as List).add({
    'id': id,
    'name': cleanName,
    'phone': cleanPhone,
    'type': 'Prospect',
    'balance': 0,
    'leadStatus': 'New',
    'followUpDate': '',
    'lostReason': '',
    'crmInteractions': <dynamic>[],
  });
  _audit(data, source, 'Prospect created', id, actor, at);
  return data;
}

bool contactPhoneConflict(
  Map<String, dynamic> data,
  String phone, {
  String? exceptId,
}) {
  final clean = phone.trim();
  return clean.isNotEmpty &&
      (data['contacts'] as List? ?? const []).whereType<Map>().any(
        (row) =>
            row['id'] != exceptId && '${row['phone'] ?? ''}'.trim() == clean,
      );
}

Map<String, dynamic> updateLead(
  Map<String, dynamic> source, {
  required String contactId,
  required String status,
  required String followUpDate,
  required String lostReason,
  required String actor,
  required DateTime at,
}) {
  if (!const {'New', 'Qualified', 'Lost', 'Converted'}.contains(status)) {
    throw const FormatException('Choose a valid lead status.');
  }
  if (followUpDate.isNotEmpty) _date(followUpDate);
  if (status == 'Lost' && lostReason.trim().isEmpty) {
    throw const FormatException('Enter a reason for a lost lead.');
  }
  final data = _copy(source);
  final contact = _contact(data, contactId);
  if (contact['type'] != 'Prospect' || contact['leadStatus'] == 'Converted') {
    throw const FormatException(
      'Only an open prospect can change lead status.',
    );
  }
  if (status == 'Converted') {
    final phone = '${contact['phone'] ?? ''}'.trim();
    final name = '${contact['name'] ?? ''}'.trim().toLowerCase();
    if ((data['contacts'] as List).whereType<Map>().any(
      (row) =>
          row['id'] != contactId &&
          row['type'] == 'Customer' &&
          (phone.isNotEmpty
              ? '${row['phone'] ?? ''}'.trim() == phone
              : '${row['name'] ?? ''}'.trim().toLowerCase() == name),
    )) {
      throw const FormatException(
        'A matching customer already exists. Review the existing person first.',
      );
    }
    contact['type'] = 'Customer';
  }
  contact['leadStatus'] = status;
  contact['followUpDate'] = status == 'Converted' || status == 'Lost'
      ? ''
      : followUpDate;
  contact['lostReason'] = status == 'Lost' ? lostReason.trim() : '';
  _audit(data, source, 'Lead status changed', contactId, actor, at);
  return data;
}

Map<String, dynamic> addCrmInteraction(
  Map<String, dynamic> source, {
  required String contactId,
  required String kind,
  required String note,
  required String followUpDate,
  required String actor,
  required DateTime at,
}) {
  if (!const {'Note', 'Call', 'Meeting', 'Message'}.contains(kind) ||
      note.trim().isEmpty) {
    throw const FormatException('Choose an interaction and enter a note.');
  }
  if (followUpDate.isNotEmpty) _date(followUpDate);
  final data = _copy(source);
  final contact = _contact(data, contactId);
  (contact.putIfAbsent('crmInteractions', () => <dynamic>[]) as List).insert(
    0,
    {
      'kind': kind,
      'note': note.trim(),
      'at': at.toIso8601String(),
      'user': actor,
    },
  );
  contact['followUpDate'] = followUpDate;
  _audit(data, source, 'Contact interaction recorded', contactId, actor, at);
  return data;
}

List<Map<String, dynamic>> crmNextActions(
  Map<String, dynamic> data, {
  required DateTime now,
}) {
  final today = DateTime(now.year, now.month, now.day);
  final inactiveSince = today.subtract(const Duration(days: 60));
  final sales = (data['sales'] as List? ?? const []).whereType<Map>();
  final actions = <Map<String, dynamic>>[];
  for (final contact
      in (data['contacts'] as List? ?? const []).whereType<Map>()) {
    if (contact['type'] != 'Customer' && contact['type'] != 'Prospect') {
      continue;
    }
    final id = '${contact['id'] ?? ''}';
    final followUp = DateTime.tryParse('${contact['followUpDate'] ?? ''}');
    final due = followUp == null
        ? null
        : DateTime(followUp.year, followUp.month, followUp.day);
    if (due != null && !due.isAfter(today)) {
      actions.add({
        'contactId': id,
        'name': contact['name'],
        'reason': due.isBefore(today) ? 'Overdue follow-up' : 'Follow up today',
        'date': '${contact['followUpDate']}',
        'priority': 0,
      });
      continue;
    }
    if (due != null) {
      continue;
    }
    if (contact['type'] == 'Prospect') {
      if (contact['leadStatus'] != 'Lost') {
        actions.add({
          'contactId': id,
          'name': contact['name'],
          'reason': 'Contact prospect',
          'date': '',
          'priority': 1,
        });
      }
      continue;
    }
    DateTime? lastSale;
    for (final sale in sales) {
      if (sale['contactId'] != id ||
          sale['isReturn'] == true ||
          sale['legacyImported'] == true) {
        continue;
      }
      final date = DateTime.tryParse('${sale['date'] ?? ''}');
      if (date != null && (lastSale == null || date.isAfter(lastSale))) {
        lastSale = date;
      }
    }
    if (lastSale == null || !lastSale.isAfter(inactiveSince)) {
      actions.add({
        'contactId': id,
        'name': contact['name'],
        'reason': 'Inactive customer',
        'date': '',
        'priority': 2,
      });
    }
  }
  actions.sort((a, b) {
    final priority = (a['priority'] as int).compareTo(b['priority'] as int);
    if (priority != 0) return priority;
    final date = '${a['date']}'.compareTo('${b['date']}');
    return date != 0 ? date : '${a['name']}'.compareTo('${b['name']}');
  });
  return actions;
}

Map _contact(Map<String, dynamic> data, String id) {
  final found = (data['contacts'] as List? ?? const [])
      .whereType<Map>()
      .where((row) => row['id'] == id)
      .toList();
  if (found.length != 1) throw const FormatException('Contact not found.');
  return found.single;
}

void _date(String text) {
  if (!RegExp(r'^\d{4}-\d{2}-\d{2}$').hasMatch(text)) {
    throw const FormatException('Use a YYYY-MM-DD follow-up date.');
  }
  final date = DateTime.tryParse(text);
  if (date == null ||
      '${date.year.toString().padLeft(4, '0')}-${date.month.toString().padLeft(2, '0')}-${date.day.toString().padLeft(2, '0')}' !=
          text) {
    throw const FormatException('Enter a valid follow-up date.');
  }
}

Map<String, dynamic> _copy(Map<String, dynamic> source) =>
    (jsonDecode(jsonEncode(source)) as Map).cast<String, dynamic>();

void _audit(
  Map<String, dynamic> data,
  Map<String, dynamic> source,
  String action,
  String detail,
  String actor,
  DateTime at,
) {
  (data.putIfAbsent('audit', () => <dynamic>[]) as List).insert(0, {
    'action': action,
    'detail': detail,
    'changes': summarizeAuditChanges(source, data),
    'at': at.toIso8601String(),
    'user': actor,
  });
}
