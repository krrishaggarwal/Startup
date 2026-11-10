import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:startup_app/core/onboarding.dart';
import 'package:startup_app/main.dart' as app;

void main() {
  testWidgets('first-run setup exposes owner, storage, and import choices', (
    tester,
  ) async {
    await tester.pumpWidget(
      MaterialApp(
        home: app.SetupPage(
          error: '',
          onComplete: (
            Map<String, dynamic> _,
            String _,
            String _,
            String _,
            String _,
          ) async {},
          onOpenPortable: (String _, String _) async {},
        ),
      ),
    );

    expect(find.text('A calmer way to run your business'), findsOneWidget);
    expect(find.text('Owner login name *'), findsOneWidget);
    expect(find.text('Owner login password (8+ characters)'), findsOneWidget);
    expect(find.text('Import existing records (optional)'), findsOneWidget);

    await tester.ensureVisible(find.text('Portable · External drive'));
    await tester.tap(find.text('Portable · External drive'));
    await tester.pumpAndSettle();
    expect(find.text('Choose external drive folder'), findsOneWidget);
    expect(find.text('Confirm portable data password'), findsOneWidget);
  });

  group('onboarding validation', () {
    Map<String, String> validDetails() => {
      'businessName': 'Aangan Traders',
      'ownerName': 'Krrish Aggarwal',
      'ownerUsername': 'krrish.owner',
      'phone': '+91 98765 43210',
      'gstin': '07ABCDE1234F1Z5',
      'gstState': '07',
      'pincode': '110001',
      'currency': 'INR',
      'financialYearStart': '4',
      'ownerPassword': 'correct-horse',
      'ownerPasswordConfirmation': 'correct-horse',
      'storageMode': 'Installed',
      'portablePath': '',
      'portablePassword': '',
      'portablePasswordConfirmation': '',
    };

    String? validate(Map<String, String> values) => validateOnboardingDetails(
      businessName: values['businessName']!,
      ownerName: values['ownerName']!,
      ownerUsername: values['ownerUsername']!,
      phone: values['phone']!,
      gstin: values['gstin']!,
      gstState: values['gstState']!,
      pincode: values['pincode']!,
      currency: values['currency']!,
      financialYearStart: values['financialYearStart']!,
      ownerPassword: values['ownerPassword']!,
      ownerPasswordConfirmation: values['ownerPasswordConfirmation']!,
      storageMode: values['storageMode']!,
      portablePath: values['portablePath']!,
      portablePassword: values['portablePassword']!,
      portablePasswordConfirmation: values['portablePasswordConfirmation']!,
    );

    test('accepts valid Installed business setup', () {
      expect(validate(validDetails()), isNull);
    });

    test('checks GSTIN shape and state consistency', () {
      final details = validDetails()..['gstin'] = 'bad';
      expect(validate(details), contains('valid 15-character GSTIN'));

      final mismatched = validDetails()..['gstState'] = '08';
      expect(validate(mismatched), contains('must match'));
    });

    test('requires confirmed passwords for both storage modes', () {
      final details = validDetails()
        ..['ownerPasswordConfirmation'] = 'different';
      expect(validate(details), contains('passwords do not match'));

      final portable = validDetails()
        ..['storageMode'] = 'Portable'
        ..['portablePath'] = r'E:\AanganData'
        ..['portablePassword'] = 'portable-secret'
        ..['portablePasswordConfirmation'] = 'wrong';
      expect(
        validate(portable),
        contains('portable data passwords do not match'),
      );
    });

    test('requires valid optional phone and PIN values', () {
      final phone = validDetails()..['phone'] = 'not a phone';
      expect(validate(phone), contains('valid phone number'));

      final pin = validDetails()..['pincode'] = '123';
      expect(validate(pin), contains('six-digit PIN'));
    });
  });

  group('onboarding reminder schedules', () {
    final now = DateTime(2026, 10, 25, 8);

    test('stores a weekly reminder with local time', () {
      expect(
        buildOnboardingReminderSchedule(
          mode: 'Weekly',
          dayText: '1',
          time: '09:30',
          dateTimeText: '',
          now: now,
        ),
        {'mode': 'Weekly', 'day': 1, 'time': '09:30', 'at': ''},
      );
    });

    test('accepts a future one-time reminder and rejects past values', () {
      final schedule = buildOnboardingReminderSchedule(
        mode: 'One-time',
        dayText: '1',
        time: '09:00',
        dateTimeText: '2026-10-26 09:00',
        now: now,
      );
      expect(DateTime.parse(schedule['at'] as String).isAfter(now), isTrue);
      expect(
        () => buildOnboardingReminderSchedule(
          mode: 'One-time',
          dayText: '1',
          time: '09:00',
          dateTimeText: '2026-10-24 09:00',
          now: now,
        ),
        throwsFormatException,
      );
    });
  });

  group('WhatsApp onboarding credentials', () {
    test('can skip optional connection details', () {
      expect(
        validateWhatsAppSetup(
          enabled: true,
          apiVersion: 'v26.0',
          phoneNumberId: '',
          accessToken: '',
          language: 'en',
          dueTemplate: 'payment_reminder',
          overdueTemplate: 'payment_reminder',
          reorderTemplate: 'stock_reorder',
        ),
        isNull,
      );
    });

    test('rejects incomplete or malformed credentials and templates', () {
      final incomplete = validateWhatsAppSetup(
        enabled: true,
        apiVersion: 'v26.0',
        phoneNumberId: '123456789012',
        accessToken: '',
        language: 'en',
        dueTemplate: 'payment_reminder',
        overdueTemplate: 'payment_reminder',
        reorderTemplate: 'stock_reorder',
      );
      expect(incomplete, contains('Enter both'));

      final template = validateWhatsAppSetup(
        enabled: true,
        apiVersion: 'v26.0',
        phoneNumberId: '',
        accessToken: '',
        language: 'en',
        dueTemplate: 'Payment Reminder',
        overdueTemplate: 'payment_reminder',
        reorderTemplate: 'stock_reorder',
      );
      expect(template, contains('Template names'));
    });
  });
}
