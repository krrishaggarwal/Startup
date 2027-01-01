import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:startup_app/ui/fields_dialog.dart';

void main() {
  testWidgets(
    'credit errors retain amount and invoice selection until corrected',
    (tester) async {
      Map<String, String>? result;
      await tester.pumpWidget(
        MaterialApp(
          home: Builder(
            builder: (context) => Scaffold(
              body: TextButton(
                child: const Text('Open'),
                onPressed: () async {
                  result = await showDialog<Map<String, String>>(
                    context: context,
                    builder: (_) => FieldsDialog(
                      title: 'Return credit',
                      fields: const [
                        ('amount', 'Amount'),
                        ('invoice', 'Invoice'),
                      ],
                      selectOptions: const {
                        'invoice': ['Choose invoice', 'Invoice 1'],
                      },
                      validateValues: (values) {
                        if (values['invoice'] == 'Choose invoice') {
                          return {'invoice': 'Choose an open invoice.'};
                        }
                        final amount = double.tryParse(values['amount'] ?? '');
                        if (amount == null || amount > 59) {
                          return {'amount': 'Available credit is ₹59.'};
                        }
                        return {};
                      },
                    ),
                  );
                },
              ),
            ),
          ),
        ),
      );
      await tester.tap(find.text('Open'));
      await tester.pumpAndSettle();
      await tester.enterText(
        find.widgetWithText(TextFormField, 'Amount'),
        '50',
      );
      await tester.tap(find.text('Save'));
      await tester.pumpAndSettle();
      expect(find.text('Choose an open invoice.'), findsOneWidget);
      expect(find.text('50'), findsOneWidget);
      expect(result, isNull);
      await tester.tap(
        find.widgetWithText(DropdownButtonFormField<String>, 'Invoice'),
      );
      await tester.pumpAndSettle();
      await tester.tap(find.text('Invoice 1').last);
      await tester.pumpAndSettle();
      await tester.enterText(
        find.widgetWithText(TextFormField, 'Amount'),
        '100',
      );
      await tester.tap(find.text('Save'));
      await tester.pumpAndSettle();
      expect(find.text('Available credit is ₹59.'), findsOneWidget);
      expect(find.text('Invoice 1'), findsOneWidget);
      expect(find.text('100'), findsOneWidget);
      await tester.enterText(
        find.widgetWithText(TextFormField, 'Amount'),
        '40',
      );
      await tester.tap(find.text('Save'));
      await tester.pumpAndSettle();
      expect(result, {'amount': '40', 'invoice': 'Invoice 1'});
    },
  );
}
