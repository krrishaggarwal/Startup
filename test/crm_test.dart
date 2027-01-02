import 'dart:io';

import 'package:encrypt/encrypt.dart' as enc;
import 'package:flutter_test/flutter_test.dart';
import 'package:startup_app/core/business_store.dart';
import 'package:startup_app/core/crm.dart';

import 'transaction_reliability_test.dart' show openingBooks;

Map<String, dynamic> books() => {
  'contacts': <dynamic>[
    {
      'id': 'c1',
      'name': 'Existing',
      'phone': '9999999999',
      'type': 'Customer',
      'balance': 0,
    },
  ],
  'sales': <dynamic>[],
  'journals': <dynamic>[],
  'audit': <dynamic>[],
};

void main() {
  test('prospect lifecycle converts in place without accounting effects', () {
    final created = saveCrmContact(
      books(),
      id: 'p1',
      name: 'Prospect',
      phone: '8888888888',
      actor: 'Owner',
      at: DateTime(2026, 5, 1),
    );
    expect((created['contacts'] as List).length, 2);
    expect((created['contacts'] as List).last['type'], 'Prospect');
    final qualified = updateLead(
      created,
      contactId: 'p1',
      status: 'Qualified',
      followUpDate: '2026-05-10',
      lostReason: '',
      actor: 'Owner',
      at: DateTime(2026, 5, 2),
    );
    final converted = updateLead(
      qualified,
      contactId: 'p1',
      status: 'Converted',
      followUpDate: '',
      lostReason: '',
      actor: 'Owner',
      at: DateTime(2026, 5, 3),
    );
    final person = (converted['contacts'] as List).last as Map;
    expect(person['id'], 'p1');
    expect(person['type'], 'Customer');
    expect(person['leadStatus'], 'Converted');
    expect((converted['contacts'] as List).length, 2);
    expect(converted['sales'], isEmpty);
    expect(converted['journals'], isEmpty);
    expect((converted['audit'] as List).length, 3);
    expect(
      () => updateLead(
        converted,
        contactId: 'p1',
        status: 'Converted',
        followUpDate: '',
        lostReason: '',
        actor: 'Owner',
        at: DateTime(2026, 5, 4),
      ),
      throwsFormatException,
    );
  });

  test('rejects duplicate contacts and invalid lead transitions', () {
    expect(
      () => saveCrmContact(
        books(),
        id: 'p1',
        name: 'Duplicate',
        phone: '9999999999',
        actor: 'Owner',
        at: DateTime(2026),
      ),
      throwsFormatException,
    );
    final created = saveCrmContact(
      books(),
      id: 'p1',
      name: 'Prospect',
      phone: '8888888888',
      actor: 'Owner',
      at: DateTime(2026),
    );
    expect(
      () => updateLead(
        created,
        contactId: 'p1',
        status: 'Lost',
        followUpDate: '',
        lostReason: '',
        actor: 'Owner',
        at: DateTime(2026),
      ),
      throwsFormatException,
    );
    expect(
      () => updateLead(
        created,
        contactId: 'p1',
        status: 'Qualified',
        followUpDate: '2026-02-30',
        lostReason: '',
        actor: 'Owner',
        at: DateTime(2026),
      ),
      throwsFormatException,
    );
    expect(
      () => updateLead(
        created,
        contactId: 'missing',
        status: 'Qualified',
        followUpDate: '',
        lostReason: '',
        actor: 'Owner',
        at: DateTime(2026),
      ),
      throwsFormatException,
    );
    expect(
      () => updateLead(
        created,
        contactId: 'p1',
        status: 'Bogus',
        followUpDate: '',
        lostReason: '',
        actor: 'Owner',
        at: DateTime(2026),
      ),
      throwsFormatException,
    );
  });

  test('notes and interactions persist with dated follow-up suggestions', () {
    final created = saveCrmContact(
      books(),
      id: 'p1',
      name: 'Prospect',
      phone: '',
      actor: 'Owner',
      at: DateTime(2026, 5, 1),
    );
    final noted = addCrmInteraction(
      created,
      contactId: 'p1',
      kind: 'Call',
      note: 'Asked for a quote',
      followUpDate: '2026-05-05',
      actor: 'Owner',
      at: DateTime(2026, 5, 2),
    );
    final person = (noted['contacts'] as List).last as Map;
    expect(
      (person['crmInteractions'] as List).single['note'],
      'Asked for a quote',
    );
    expect(person['followUpDate'], '2026-05-05');
    final suggestions = crmNextActions(noted, now: DateTime(2026, 5, 6));
    expect(suggestions.first['contactId'], 'p1');
    expect(suggestions.first['reason'], 'Overdue follow-up');
    expect(
      () => addCrmInteraction(
        noted,
        contactId: 'p1',
        kind: 'Call',
        note: '   ',
        followUpDate: '',
        actor: 'Owner',
        at: DateTime(2026),
      ),
      throwsFormatException,
    );
  });

  test('inactive customer suggestions reuse sales data', () {
    final data = books();
    (data['sales'] as List).add({
      'contactId': 'c1',
      'date': '2026-01-01',
      'isReturn': false,
    });
    expect(
      crmNextActions(data, now: DateTime(2026, 5, 1)).single['reason'],
      'Inactive customer',
    );
  });

  test('future follow-ups wait and lost leads leave the action queue', () {
    final created = saveCrmContact(
      books(),
      id: 'p1',
      name: 'Prospect',
      phone: '',
      actor: 'Owner',
      at: DateTime(2026, 5, 1),
    );
    final scheduled = updateLead(
      created,
      contactId: 'p1',
      status: 'Qualified',
      followUpDate: '2026-05-10',
      lostReason: '',
      actor: 'Owner',
      at: DateTime(2026, 5, 1),
    );
    expect(
      crmNextActions(
        scheduled,
        now: DateTime(2026, 5, 2),
      ).where((row) => row['contactId'] == 'p1'),
      isEmpty,
    );
    final lost = updateLead(
      scheduled,
      contactId: 'p1',
      status: 'Lost',
      followUpDate: '2026-05-10',
      lostReason: 'No budget',
      actor: 'Owner',
      at: DateTime(2026, 5, 2),
    );
    expect((lost['contacts'] as List).last['followUpDate'], '');
    expect(
      crmNextActions(
        lost,
        now: DateTime(2026, 5, 11),
      ).where((row) => row['contactId'] == 'p1'),
      isEmpty,
    );
  });

  test(
    'conversion rejects a same-name customer when prospect has no phone',
    () {
      final created = saveCrmContact(
        books(),
        id: 'p1',
        name: 'Prospect',
        phone: '',
        actor: 'Owner',
        at: DateTime(2026, 5, 1),
      );
      final existing = Map<String, dynamic>.from(created);
      existing['contacts'] = [
        ...created['contacts'] as List,
        {
          'id': 'c2',
          'name': 'Prospect',
          'phone': '7777777777',
          'type': 'Customer',
          'balance': 0,
        },
      ];
      expect(
        () => updateLead(
          existing,
          contactId: 'p1',
          status: 'Converted',
          followUpDate: '',
          lostReason: '',
          actor: 'Owner',
          at: DateTime(2026, 5, 2),
        ),
        throwsFormatException,
      );
    },
  );

  test('CRM note and lead survive encrypted reopen', () async {
    final root = await Directory.systemTemp.createTemp('aangan-crm-');
    addTearDown(() => root.delete(recursive: true));
    final key = enc.Key.fromSecureRandom(32);
    final created = saveCrmContact(
      openingBooks(),
      id: 'p1',
      name: 'Prospect',
      phone: '8888888888',
      actor: 'Owner',
      at: DateTime(2026, 5, 1),
    );
    final noted = addCrmInteraction(
      created,
      contactId: 'p1',
      kind: 'Meeting',
      note: 'Needs delivery estimate',
      followUpDate: '2026-05-08',
      actor: 'Owner',
      at: DateTime(2026, 5, 2),
    );
    await BusinessStore(root, key).save(noted);
    final reopened = await BusinessStore(root, key).load();
    final prospect = (reopened['contacts'] as List).last as Map;
    expect(prospect['leadStatus'], 'New');
    expect(prospect['followUpDate'], '2026-05-08');
    expect(
      (prospect['crmInteractions'] as List).single['note'],
      'Needs delivery estimate',
    );
    expect((reopened['audit'] as List).length, greaterThanOrEqualTo(2));
  });
}
