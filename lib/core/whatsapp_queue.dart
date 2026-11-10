/// Queue state helpers shared by the send flow and its persisted history.
/// A timed-out or interrupted send is never retried automatically because the
/// remote service may have accepted it before the local response was lost.
bool claimWhatsAppQueueMessage(Map message, {DateTime? at}) {
  if (message['status'] != 'Queued') return false;
  final now = at ?? DateTime.now();
  message['status'] = 'Sending';
  message['attemptCount'] = _count(message['attemptCount']) + 1;
  message['lastAttemptAt'] = now.toIso8601String();
  message['sendingSince'] = now.toIso8601String();
  message.remove('nextAttemptAt');
  message.remove('error');
  return true;
}

void acceptWhatsAppQueueMessage(
  Map message, {
  required String messageId,
  DateTime? at,
}) {
  message['status'] = 'Accepted';
  message['messageId'] = messageId;
  message['acceptedAt'] = (at ?? DateTime.now()).toIso8601String();
  message.remove('sendingSince');
  message.remove('nextAttemptAt');
  message.remove('error');
}

void queueWhatsAppMessageAfterNetworkFailure(
  Map message, {
  DateTime? at,
  Duration? retryDelay,
}) {
  final now = at ?? DateTime.now();
  final attempt = _count(message['attemptCount']).clamp(1, 5).toInt();
  const retryMinutes = [1, 2, 5, 10, 15];
  message['status'] = 'Queued';
  message['lastAttemptAt'] = now.toIso8601String();
  final backoff = Duration(minutes: retryMinutes[attempt - 1]);
  final delay = retryDelay != null && retryDelay > backoff
      ? retryDelay
      : backoff;
  message['nextAttemptAt'] = now.add(delay).toIso8601String();
  message['error'] = 'Network unavailable; will retry automatically.';
  message.remove('sendingSince');
}

void failWhatsAppQueueMessage(Map message, String error, {DateTime? at}) {
  message['status'] = 'Failed';
  message['error'] = error;
  message['failedAt'] = (at ?? DateTime.now()).toIso8601String();
  message.remove('sendingSince');
  message.remove('nextAttemptAt');
}

void requireWhatsAppDeliveryReview(Map message, String reason, {DateTime? at}) {
  message['status'] = 'Needs review';
  message['error'] = reason;
  message['reviewRequiredAt'] = (at ?? DateTime.now()).toIso8601String();
  message.remove('sendingSince');
  message.remove('nextAttemptAt');
}

bool isWhatsAppRetryDue(Map message, {DateTime? at}) {
  if (message['status'] != 'Queued') return false;
  final retryAt = DateTime.tryParse('${message['nextAttemptAt'] ?? ''}');
  return retryAt == null || !retryAt.isAfter(at ?? DateTime.now());
}

int recoverInterruptedWhatsAppSends(
  Iterable<dynamic> messages, {
  DateTime? at,
}) {
  var recovered = 0;
  for (final value in messages) {
    if (value is! Map || value['status'] != 'Sending') continue;
    requireWhatsAppDeliveryReview(
      value,
      'The app closed during the request. Check WhatsApp before retrying.',
      at: at,
    );
    recovered++;
  }
  return recovered;
}

int _count(Object? value) =>
    value is num ? value.toInt().clamp(0, 1000000).toInt() : 0;
