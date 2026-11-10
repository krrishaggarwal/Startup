import 'dart:convert';
import 'dart:io';

class WhatsAppSendResult {
  const WhatsAppSendResult({required this.messageId, required this.recipient});
  final String messageId;
  final String recipient;
}

class WhatsAppApiException implements Exception {
  const WhatsAppApiException({
    required this.statusCode,
    required this.message,
    this.retryAfter,
  });

  final int statusCode;
  final String message;
  final Duration? retryAfter;

  bool get isRetryable =>
      statusCode == 408 || statusCode == 429 || statusCode >= 500;

  @override
  String toString() => message;
}

/// Minimal WhatsApp Cloud API client. Uses approved template messages so
/// reminders can be sent outside the 24-hour customer service window.
class WhatsAppCloudApi {
  const WhatsAppCloudApi({this.baseUri});

  final Uri? baseUri;

  /// Performs a read-only Graph API request to verify the stored phone ID and
  /// access token. It never sends a customer message.
  Future<Map<String, String>> verifyConnection({
    required String apiVersion,
    required String phoneNumberId,
    required String accessToken,
  }) async {
    final version = apiVersion.trim();
    final phoneId = phoneNumberId.trim();
    if (!RegExp(r'^v\d+\.\d+$').hasMatch(version) ||
        !RegExp(r'^\d{5,30}$').hasMatch(phoneId) ||
        accessToken.trim().length < 20) {
      throw const FormatException(
        'Check the API version, phone number ID, and access token.',
      );
    }
    final client = HttpClient()
      ..connectionTimeout = const Duration(seconds: 20);
    try {
      final base = baseUri;
      final endpoint = base == null
          ? Uri.https('graph.facebook.com', '/$version/$phoneId', {
              'fields': 'id,display_phone_number,verified_name',
            })
          : base.replace(
              path: '/$version/$phoneId',
              queryParameters: {
                'fields': 'id,display_phone_number,verified_name',
              },
            );
      final request = await client.getUrl(endpoint);
      request.headers.set(
        HttpHeaders.authorizationHeader,
        'Bearer ${accessToken.trim()}',
      );
      final response = await request.close().timeout(
        const Duration(seconds: 30),
      );
      final responseText = await utf8.decoder.bind(response).join();
      Map<String, dynamic> payload;
      try {
        payload = (jsonDecode(responseText) as Map).cast<String, dynamic>();
      } catch (_) {
        payload = {};
      }
      if (response.statusCode < 200 || response.statusCode >= 300) {
        final error = payload['error'];
        final message = error is Map ? '${error['message'] ?? ''}' : '';
        throw WhatsAppApiException(
          statusCode: response.statusCode,
          message: message.isEmpty
              ? 'WhatsApp returned HTTP ${response.statusCode}.'
              : message,
          retryAfter: _retryAfter(response.headers.value('retry-after')),
        );
      }
      if ('${payload['id'] ?? ''}' != phoneId) {
        throw const FormatException(
          'Meta returned a different phone number ID. Check the saved setup.',
        );
      }
      return {
        'id': phoneId,
        'displayPhoneNumber': '${payload['display_phone_number'] ?? ''}',
        'verifiedName': '${payload['verified_name'] ?? ''}',
      };
    } finally {
      client.close(force: true);
    }
  }

  Future<WhatsAppSendResult> sendTemplate({
    required String apiVersion,
    required String phoneNumberId,
    required String accessToken,
    required String recipient,
    required String templateName,
    required String language,
    required List<String> bodyParameters,
  }) async {
    final version = apiVersion.trim();
    final phoneId = phoneNumberId.trim();
    final phone = recipient.replaceAll(RegExp(r'[^0-9]'), '');
    if (!RegExp(r'^v\d+\.\d+$').hasMatch(version)) {
      throw const FormatException('Enter an API version like v25.0.');
    }
    if (!RegExp(r'^\d{5,30}$').hasMatch(phoneId)) {
      throw const FormatException(
        'Enter the WhatsApp phone number ID from Meta.',
      );
    }
    if (accessToken.trim().length < 20) {
      throw const FormatException('Enter a valid WhatsApp access token.');
    }
    if (phone.length < 8 || phone.length > 15) {
      throw const FormatException(
        'Enter the recipient number with country code.',
      );
    }
    if (!RegExp(r'^[a-z0-9_]{2,512}$').hasMatch(templateName)) {
      throw const FormatException(
        'Enter the approved template name from Meta.',
      );
    }
    if (language.trim().isEmpty || bodyParameters.any((p) => p.length > 1024)) {
      throw const FormatException(
        'Template language and values must be valid.',
      );
    }

    final client = HttpClient()
      ..connectionTimeout = const Duration(seconds: 20);
    try {
      final base = baseUri;
      final endpoint = base == null
          ? Uri.https('graph.facebook.com', '/$version/$phoneId/messages')
          : base.replace(path: '/$version/$phoneId/messages');
      final request = await client.postUrl(endpoint);
      request.headers.set(
        HttpHeaders.authorizationHeader,
        'Bearer ${accessToken.trim()}',
      );
      request.headers.contentType = ContentType.json;
      request.write(
        jsonEncode({
          'messaging_product': 'whatsapp',
          'recipient_type': 'individual',
          'to': phone,
          'type': 'template',
          'template': {
            'name': templateName,
            'language': {'code': language.trim()},
            if (bodyParameters.isNotEmpty)
              'components': [
                {
                  'type': 'body',
                  'parameters': bodyParameters
                      .map((value) => {'type': 'text', 'text': value})
                      .toList(),
                },
              ],
          },
        }),
      );
      final response = await request.close().timeout(
        const Duration(seconds: 30),
      );
      final responseText = await utf8.decoder.bind(response).join();
      Map<String, dynamic> payload;
      try {
        payload = (jsonDecode(responseText) as Map).cast<String, dynamic>();
      } catch (_) {
        payload = {};
      }
      if (response.statusCode < 200 || response.statusCode >= 300) {
        final error = payload['error'];
        final message = error is Map ? '${error['message'] ?? ''}' : '';
        throw WhatsAppApiException(
          statusCode: response.statusCode,
          message: message.isEmpty
              ? 'WhatsApp returned HTTP ${response.statusCode}.'
              : message,
          retryAfter: _retryAfter(response.headers.value('retry-after')),
        );
      }
      final messages = (payload['messages'] as List?) ?? const [];
      final messageId = messages.isEmpty ? '' : '${messages.first['id'] ?? ''}';
      if (messageId.isEmpty) {
        throw const FormatException(
          'WhatsApp accepted no message ID. Check the API response.',
        );
      }
      return WhatsAppSendResult(messageId: messageId, recipient: phone);
    } finally {
      client.close(force: true);
    }
  }
}

Duration? _retryAfter(String? value) {
  final clean = value?.trim() ?? '';
  if (clean.isEmpty) return null;
  final seconds = int.tryParse(clean);
  if (seconds != null) {
    return Duration(seconds: seconds.clamp(0, 86400));
  }
  try {
    final date = HttpDate.parse(clean);
    final delay = date.difference(DateTime.now().toUtc());
    return delay.isNegative ? Duration.zero : delay;
  } on FormatException {
    return null;
  }
}
