import 'package:startup_app/core/whatsapp_queue.dart';

void check(bool condition, String message) {
  if (!condition) throw StateError(message);
}

void main() {
  final now = DateTime.utc(2026, 10, 24, 10);
  final queued = <String, dynamic>{'id': 'w1', 'status': 'Queued'};
  check(
    claimWhatsAppQueueMessage(queued, at: now),
    'Queued item was not claimed.',
  );
  check(
    queued['status'] == 'Sending' &&
        queued['attemptCount'] == 1 &&
        !claimWhatsAppQueueMessage(queued, at: now),
    'An in-flight message can be claimed a second time.',
  );
  queueWhatsAppMessageAfterNetworkFailure(queued, at: now);
  check(
    queued['status'] == 'Queued' &&
        !isWhatsAppRetryDue(queued, at: now) &&
        isWhatsAppRetryDue(queued, at: now.add(const Duration(minutes: 1))),
    'Offline retry was not delayed for its first backoff interval.',
  );

  claimWhatsAppQueueMessage(queued, at: now.add(const Duration(minutes: 1)));
  queueWhatsAppMessageAfterNetworkFailure(
    queued,
    at: now.add(const Duration(minutes: 1)),
  );
  check(
    DateTime.parse('${queued['nextAttemptAt']}') ==
        now.add(const Duration(minutes: 3)),
    'Retry backoff did not increase after a repeated network failure.',
  );

  claimWhatsAppQueueMessage(queued, at: now.add(const Duration(minutes: 3)));
  acceptWhatsAppQueueMessage(
    queued,
    messageId: 'wamid.test',
    at: now.add(const Duration(minutes: 3)),
  );
  check(
    queued['status'] == 'Accepted' &&
        queued['messageId'] == 'wamid.test' &&
        !isWhatsAppRetryDue(queued, at: now.add(const Duration(days: 1))),
    'Accepted messages remained eligible for retry.',
  );

  final interrupted = <String, dynamic>{'id': 'w2', 'status': 'Sending'};
  final pending = <String, dynamic>{'id': 'w3', 'status': 'Queued'};
  final recovered = recoverInterruptedWhatsAppSends([
    interrupted,
    pending,
  ], at: now);
  check(
    recovered == 1 &&
        interrupted['status'] == 'Needs review' &&
        pending['status'] == 'Queued',
    'Interrupted requests were not moved to duplicate-safe review state.',
  );
  check(
    !isWhatsAppRetryDue(interrupted, at: now.add(const Duration(days: 1))),
    'An interrupted request was automatically retried.',
  );
  final throttled = <String, dynamic>{'status': 'Queued'};
  claimWhatsAppQueueMessage(throttled, at: now);
  queueWhatsAppMessageAfterNetworkFailure(
    throttled,
    at: now,
    retryDelay: const Duration(minutes: 30),
  );
  check(
    DateTime.parse('${throttled['nextAttemptAt']}') ==
        now.add(const Duration(minutes: 30)),
    'Server-provided retry delay was ignored.',
  );
  print(
    'WhatsApp queue retry, backoff, and interruption safety checks passed.',
  );
}
