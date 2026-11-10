/// A scheduled occurrence completes only after each eligible recipient is
/// queued or otherwise handled. Skipped recipients keep the occurrence
/// pending so it can be retried after their details are corrected.
bool allReminderRecipientsHandled(Iterable<bool> handled) =>
    handled.every((value) => value);

/// Returns a stable key for a due reminder schedule occurrence, or null when
/// the schedule is not due or has already been processed.
String? dueReminderScheduleKey(
  Map settings,
  DateTime now, {
  String reminderType = 'customerDue',
}) {
  final schedules = settings['reminderSchedules'];
  final typed = schedules is Map ? schedules[reminderType] : null;
  if (typed == null && reminderType != 'customerDue') return null;
  final schedule = typed is Map ? typed : settings;
  final mode = '${schedule['mode'] ?? schedule['reminderMode'] ?? 'Weekly'}'
      .toLowerCase();
  if (mode == 'weekly') {
    final day = _number(schedule['day'] ?? schedule['reminderDay']);
    final time = '${schedule['time'] ?? schedule['reminderTime'] ?? ''}';
    final match = RegExp(r'^([01]\d|2[0-3]):([0-5]\d)$').firstMatch(time);
    if (day != now.weekday || match == null) return null;
    final scheduledToday = DateTime(
      now.year,
      now.month,
      now.day,
      int.parse(match.group(1)!),
      int.parse(match.group(2)!),
    );
    if (now.isBefore(scheduledToday)) return null;
    final week = isoWeekKey(now);
    final key = typed is Map ? '$reminderType:weekly:$week' : 'weekly:$week';
    if (schedule['lastSentSchedule'] == key ||
        (reminderType == 'customerDue' &&
            (schedule['lastSentSchedule'] == 'weekly:$week' ||
                schedule['lastSentWeek'] == week ||
                settings['lastSentWeek'] == week))) {
      return null;
    }
    return key;
  }
  if (mode == 'one-time') {
    final scheduledAt = DateTime.tryParse(
      '${schedule['at'] ?? schedule['reminderAt'] ?? ''}',
    );
    if (scheduledAt == null || now.isBefore(scheduledAt)) return null;
    final key = typed is Map
        ? '$reminderType:once:${scheduledAt.toIso8601String()}'
        : 'once:${scheduledAt.toIso8601String()}';
    if (schedule['lastSentSchedule'] == key ||
        (reminderType == 'customerDue' &&
            schedule['lastSentSchedule'] ==
                'once:${scheduledAt.toIso8601String()}')) {
      return null;
    }
    return key;
  }
  return null;
}

/// Sums current, unpaid sales invoices that are past their due date.
double overdueBalanceForContact(
  Map data, {
  required String contactId,
  required DateTime now,
}) {
  final today = DateTime(now.year, now.month, now.day);
  return (data['sales'] as List? ?? const [])
      .cast<Map>()
      .where((invoice) {
        if (invoice['legacyImported'] == true || invoice['isReturn'] == true) {
          return false;
        }
        if ('${invoice['contactId'] ?? ''}' != contactId) return false;
        final due = DateTime.tryParse(
          '${invoice['dueDate'] ?? invoice['date'] ?? ''}',
        );
        return due != null &&
            DateTime(due.year, due.month, due.day).isBefore(today);
      })
      .fold<double>(0, (sum, invoice) {
        final open =
            (_number(invoice['amount']) -
                    _number(invoice['returnedAmount']) -
                    _number(invoice['paid']))
                .clamp(0, double.infinity)
                .toDouble();
        return sum + open;
      });
}

/// Selects the approved Meta template for a reminder type. Older workspaces
/// use their due template for overdue messages until an overdue template is
/// configured separately.
String reminderTemplateName(Map settings, {required String reminderType}) {
  final key = reminderType == 'overdue' ? 'overdueTemplate' : 'dueTemplate';
  final selected = '${settings[key] ?? ''}'.trim();
  if (selected.isNotEmpty) return selected;
  final dueFallback = '${settings['dueTemplate'] ?? ''}'.trim();
  if (dueFallback.isNotEmpty) return dueFallback;
  return 'payment_reminder';
}

String isoWeekKey(DateTime date) {
  final thursday = date.add(Duration(days: 4 - date.weekday));
  final jan4 = DateTime(thursday.year, 1, 4);
  final firstThursday = jan4.add(Duration(days: 4 - jan4.weekday));
  final week = 1 + thursday.difference(firstThursday).inDays ~/ 7;
  return '${thursday.year}-W${week.toString().padLeft(2, '0')}';
}

double _number(dynamic value) => value is num
    ? value.toDouble()
    : double.tryParse(value?.toString() ?? '') ?? 0;
