import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:startup_app/core/whatsapp.dart';

void check(bool condition, String message) {
  if (!condition) throw StateError(message);
}

Future<void> main() async {
  final server = await HttpServer.bind(InternetAddress.loopbackIPv4, 0);
  String? method;
  String? path;
  String? authorization;
  Map<String, dynamic>? body;
  final responseFuture = server.first.then((request) async {
    method = request.method;
    path = request.uri.path;
    authorization = request.headers.value(HttpHeaders.authorizationHeader);
    body = (jsonDecode(await utf8.decoder.bind(request).join()) as Map)
        .cast<String, dynamic>();
    request.response
      ..statusCode = HttpStatus.ok
      ..headers.contentType = ContentType.json
      ..write(
        jsonEncode({
          'messaging_product': 'whatsapp',
          'messages': [
            {'id': 'wamid.test'},
          ],
        }),
      );
    await request.response.close();
  });

  try {
    final sent =
        await WhatsAppCloudApi(
          baseUri: Uri(scheme: 'http', host: '127.0.0.1', port: server.port),
        ).sendTemplate(
          apiVersion: 'v26.0',
          phoneNumberId: '123456789012345',
          accessToken: 'test-access-token-that-is-long-enough',
          recipient: '+91 98765 43210',
          templateName: 'payment_reminder',
          language: 'en',
          bodyParameters: const [
            'Buyer',
            '2500.00',
            'Aangan · as of 2026-10-24',
          ],
        );
    await responseFuture;
    check(method == 'POST', 'Cloud API request must use POST.');
    check(
      path == '/v26.0/123456789012345/messages',
      'Cloud API endpoint path is incorrect.',
    );
    check(
      authorization == 'Bearer test-access-token-that-is-long-enough',
      'Cloud API token must be sent as a Bearer header.',
    );
    check(
      body?['messaging_product'] == 'whatsapp' &&
          body?['to'] == '919876543210' &&
          body?['type'] == 'template',
      'Cloud API recipient or message type is incorrect.',
    );
    final component = (body?['template']['components'] as List).first;
    check(
      (component['parameters'] as List).length == 3,
      'Template body parameters were not mapped.',
    );
    check(sent.messageId == 'wamid.test', 'Cloud API response was not parsed.');

    final verifyServer = await HttpServer.bind(InternetAddress.loopbackIPv4, 0);
    final verifyRequestFuture = verifyServer.first.then((request) async {
      method = request.method;
      path = request.uri.toString();
      authorization = request.headers.value(HttpHeaders.authorizationHeader);
      request.response
        ..statusCode = HttpStatus.ok
        ..headers.contentType = ContentType.json
        ..write(
          jsonEncode({
            'id': '123456789012345',
            'display_phone_number': '+1 555-123-4567',
            'verified_name': 'Aangan Test',
          }),
        );
      await request.response.close();
    });
    try {
      final profile =
          await WhatsAppCloudApi(
            baseUri: Uri(
              scheme: 'http',
              host: '127.0.0.1',
              port: verifyServer.port,
            ),
          ).verifyConnection(
            apiVersion: 'v26.0',
            phoneNumberId: '123456789012345',
            accessToken: 'test-access-token-that-is-long-enough',
          );
      await verifyRequestFuture;
      check(method == 'GET', 'Connection check must be read-only.');
      check(
        path == '/v26.0/123456789012345?fields=id%2Cdisplay_phone_number%2Cverified_name',
        'Connection check requested the wrong phone profile.',
      );
      check(
        authorization == 'Bearer test-access-token-that-is-long-enough',
        'Connection check token must be sent as a Bearer header.',
      );
      check(
        profile['displayPhoneNumber'] == '+1 555-123-4567' &&
            profile['verifiedName'] == 'Aangan Test',
        'Connection check did not parse phone profile details.',
      );
    } finally {
      await verifyServer.close(force: true);
    }

    final throttleServer = await HttpServer.bind(
      InternetAddress.loopbackIPv4,
      0,
    );
    final throttleResponse = throttleServer.first.then((request) async {
      request.response
        ..statusCode = HttpStatus.tooManyRequests
        ..headers.set(HttpHeaders.retryAfterHeader, '120')
        ..headers.contentType = ContentType.json
        ..write(
          jsonEncode({
            'error': {'message': 'Slow down'},
          }),
        );
      await request.response.close();
    });
    try {
      var retryable = false;
      try {
        await WhatsAppCloudApi(
          baseUri: Uri(
            scheme: 'http',
            host: '127.0.0.1',
            port: throttleServer.port,
          ),
        ).sendTemplate(
          apiVersion: 'v26.0',
          phoneNumberId: '123456789012345',
          accessToken: 'test-access-token-that-is-long-enough',
          recipient: '+91 98765 43210',
          templateName: 'payment_reminder',
          language: 'en',
          bodyParameters: const [],
        );
      } on WhatsAppApiException catch (error) {
        retryable =
            error.statusCode == 429 &&
            error.isRetryable &&
            error.retryAfter == const Duration(seconds: 120);
      }
      await throttleResponse;
      check(retryable, 'HTTP 429 Retry-After was not parsed as retryable.');
    } finally {
      await throttleServer.close(force: true);
    }

    var invalidPhoneRejected = false;
    try {
      await WhatsAppCloudApi().sendTemplate(
        apiVersion: 'v26.0',
        phoneNumberId: '123456789012345',
        accessToken: 'test-access-token-that-is-long-enough',
        recipient: 'not a phone',
        templateName: 'payment_reminder',
        language: 'en',
        bodyParameters: const [],
      );
    } on FormatException {
      invalidPhoneRejected = true;
    }
    check(invalidPhoneRejected, 'Invalid recipient phone number was accepted.');
    stdout.writeln(
      'Verified WhatsApp template delivery and read-only connection check with local mocks.',
    );
  } finally {
    await server.close(force: true);
  }
}
