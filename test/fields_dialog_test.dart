import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:startup_app/ui/fields_dialog.dart';

void main() {
  testWidgets('invalid input remains available with inline feedback', (
    tester,
  ) async {
    Map<String, String>? result;
    await tester.pumpWidget(
      MaterialApp(
        home: Builder(
          builder: (context) => Scaffold(
            body: TextButton(
              onPressed: () async {
                result = await showDialog<Map<String, String>>(
                  context: context,
                  builder: (_) => FieldsDialog(
                    title: 'Expense',
                    fields: const [
                      ('name', 'Name'),
                      ('amount', 'Amount'),
                      ('mode', 'Mode'),
                    ],
                    selectOptions: const {
                      'mode': ['Bank', 'Cash'],
                    },
                    validators: {
                      'amount': (value) => double.tryParse(value) == null
                          ? 'Enter a number.'
                          : null,
                    },
                  ),
                );
              },
              child: const Text('Open'),
            ),
          ),
        ),
      ),
    );
    await tester.tap(find.text('Open'));
    await tester.pumpAndSettle();
    await tester.enterText(
      find.widgetWithText(TextFormField, 'Amount'),
      'invalid',
    );
    await tester.tap(find.text('Save'));
    await tester.pumpAndSettle();
    expect(find.text('Enter a name.'), findsOneWidget);
    expect(find.text('Enter a number.'), findsOneWidget);
    expect(find.text('invalid'), findsOneWidget);
    expect(result, isNull);
    await tester.enterText(find.widgetWithText(TextFormField, 'Name'), 'Rent');
    await tester.enterText(find.widgetWithText(TextFormField, 'Amount'), '100');
    await tester.tap(find.text('Save'));
    await tester.pumpAndSettle();
    expect(result, {'name': 'Rent', 'amount': '100', 'mode': 'Bank'});
  });
}
