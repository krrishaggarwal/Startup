import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:startup_app/main.dart' show PeoplePage;

void main() {
  testWidgets('People shows leads and follow-ups but gates edits', (
    tester,
  ) async {
    final contacts = <Map<String, dynamic>>[
      {
        'id': 'p1',
        'name': 'Prospect A',
        'phone': '123',
        'gstin': '',
        'type': 'Prospect',
        'balance': 0,
        'leadStatus': 'Qualified',
        'followUpDate': '2026-05-01',
      },
      {
        'id': 'c1',
        'name': 'Customer B',
        'phone': '456',
        'gstin': '',
        'type': 'Customer',
        'balance': 0,
      },
    ];
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: PeoplePage(
            contacts: contacts,
            nextActions: const [
              {
                'contactId': 'p1',
                'name': 'Prospect A',
                'reason': 'Overdue follow-up',
                'date': '2026-05-01',
              },
            ],
            onAdd: () => fail('Cannot add'),
            onAddProspect: () => fail('Cannot add prospect'),
            onOpen: (_) {},
            onDelete: (_) {},
            canEdit: false,
            showBalances: false,
            canDelete: false,
          ),
        ),
      ),
    );
    expect(find.text('Add prospect'), findsNothing);
    expect(find.text('Add person'), findsNothing);
    expect(find.textContaining('Overdue follow-up'), findsOneWidget);
    expect(find.textContaining('Qualified'), findsOneWidget);
    await tester.enterText(find.byType(TextField).first, 'Customer B');
    await tester.pump();
    expect(find.textContaining('Qualified'), findsNothing);
    expect(find.text('Customer B'), findsWidgets);
  });

  testWidgets(
    'editable People screen exposes prospect creation and empty guidance',
    (tester) async {
      var created = false;
      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: PeoplePage(
              contacts: const [],
              nextActions: const [],
              onAdd: () {},
              onAddProspect: () => created = true,
              onOpen: (_) {},
              onDelete: (_) {},
              canEdit: true,
              showBalances: false,
              canDelete: false,
            ),
          ),
        ),
      );
      expect(
        find.text('Add your first customer, supplier, or prospect.'),
        findsOneWidget,
      );
      await tester.tap(find.text('Add prospect'));
      expect(created, isTrue);
    },
  );
}
