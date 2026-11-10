import 'package:startup_app/core/reminder_schedule.dart';

void check(bool condition, String message) {
  if (!condition) throw StateError(message);
}

void main() {
  check(
    allReminderRecipientsHandled([true, true]),
    'A fully queued occurrence was left pending.',
  );
  check(
    !allReminderRecipientsHandled([true, false]),
    'A skipped recipient incorrectly completed the reminder occurrence.',
  );
  check(
    allReminderRecipientsHandled(const <bool>[]),
    'A schedule with no eligible recipients could not complete.',
  );
  check(
    reminderTemplateName({
              'dueTemplate': 'balance_due',
              'overdueTemplate': 'invoice_overdue',
            }, reminderType: 'overdue') ==
            'invoice_overdue' &&
        reminderTemplateName({
              'dueTemplate': 'balance_due',
              'overdueTemplate': 'invoice_overdue',
            }, reminderType: 'customerDue') ==
            'balance_due',
    'Customer balance and overdue reminders did not select separate templates.',
  );
  check(
    reminderTemplateName({
          'dueTemplate': 'legacy_due',
        }, reminderType: 'overdue') ==
        'legacy_due',
    'Existing workspaces lost their due template for overdue reminders.',
  );

  final now = DateTime(2026, 10, 23, 9, 30);
  const weekly = <String, dynamic>{
    'reminderMode': 'Weekly',
    'reminderDay': 5,
    'reminderTime': '09:30',
  };
  check(
    dueReminderScheduleKey(weekly, DateTime(2026, 10, 23, 9, 29)) == null,
    'Weekly schedule triggered before its configured time.',
  );
  final weeklyKey = dueReminderScheduleKey(weekly, now);
  check(
    weeklyKey == 'weekly:${isoWeekKey(now)}',
    'Weekly occurrence key failed.',
  );
  check(
    dueReminderScheduleKey({...weekly, 'lastSentSchedule': weeklyKey}, now) ==
        null,
    'Weekly schedule was not idempotent.',
  );
  check(
    dueReminderScheduleKey({...weekly, 'lastSentWeek': isoWeekKey(now)}, now) ==
        null,
    'Legacy weekly send marker was not honored.',
  );

  final scheduledAt = DateTime(2026, 10, 25, 14, 45);
  final oneTime = <String, dynamic>{
    'reminderMode': 'One-time',
    'reminderAt': scheduledAt.toIso8601String(),
  };
  check(
    dueReminderScheduleKey(oneTime, DateTime(2026, 10, 25, 14, 44)) == null,
    'One-time schedule triggered early.',
  );
  final oneTimeKey = dueReminderScheduleKey(
    oneTime,
    DateTime(2026, 10, 25, 14, 45),
  );
  check(
    oneTimeKey == 'once:${scheduledAt.toIso8601String()}',
    'One-time key failed.',
  );
  check(
    dueReminderScheduleKey({
          ...oneTime,
          'lastSentSchedule': oneTimeKey,
        }, DateTime(2026, 10, 26)) ==
        null,
    'One-time schedule repeated after it had run.',
  );
  final perType = <String, dynamic>{
    'reminderSchedules': {
      'customerDue': {'mode': 'Weekly', 'day': 5, 'time': '09:30'},
      'overdue': {'mode': 'One-time', 'at': scheduledAt.toIso8601String()},
    },
  };
  check(
    dueReminderScheduleKey(perType, now) ==
        'customerDue:weekly:${isoWeekKey(now)}',
    'Customer due reminder schedule was not selected by type.',
  );
  check(
    dueReminderScheduleKey(perType, scheduledAt, reminderType: 'overdue') ==
        'overdue:once:${scheduledAt.toIso8601String()}',
    'Overdue reminder did not honor its independent one-time schedule.',
  );
  check(
    dueReminderScheduleKey(perType, scheduledAt, reminderType: 'missing') ==
        null,
    'An unconfigured reminder type unexpectedly became due.',
  );
  final overdueAmount = overdueBalanceForContact(
    {
      'sales': [
        {
          'contactId': 'c1',
          'amount': 100,
          'paid': 25,
          'returnedAmount': 10,
          'dueDate': '2026-10-22',
        },
        {'contactId': 'c1', 'amount': 200, 'paid': 0, 'dueDate': '2026-10-23'},
        {
          'contactId': 'c1',
          'amount': 500,
          'dueDate': '2026-10-01',
          'legacyImported': true,
        },
      ],
    },
    contactId: 'c1',
    now: now,
  );
  check(
    overdueAmount == 65,
    'Overdue reminders did not exclude legacy, current, paid, and returned amounts.',
  );
  print(
    'Verified independent reminder schedules, overdue balance filtering, legacy migration, and idempotency.',
  );
}
