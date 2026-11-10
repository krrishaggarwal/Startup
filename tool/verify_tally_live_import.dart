import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:startup_app/core/tally_live_import.dart';

void check(bool condition, String message) {
  if (!condition) throw StateError(message);
}

Future<void> main() async {
  final server = await HttpServer.bind(InternetAddress.loopbackIPv4, 0);
  final requests = <String>[];
  final responseFuture = () async {
    await for (final request in server) {
      requests.add(await utf8.decoder.bind(request).join());
      request.response
        ..statusCode = HttpStatus.ok
        ..headers.contentType = ContentType('application', 'xml')
        ..write(
          '<ENVELOPE><HEADER><VERSION>1</VERSION><STATUS>1</STATUS></HEADER>'
          '<BODY><DATA><TALLYMESSAGE><VOUCHER><DATE>20261001</DATE>'
          '</VOUCHER></TALLYMESSAGE></DATA></BODY></ENVELOPE>',
        );
      await request.response.close();
      if (requests.length == 2) break;
    }
  }();
  try {
    final client = TallyLiveImportClient();
    final masters = await client.export(
      host: '127.0.0.1',
      port: server.port,
      company: "Krrish & Sons <Wholesale>",
      kind: TallyExportKind.masters,
    );
    final vouchers = await client.export(
      host: 'localhost',
      port: server.port,
      company: 'Aangan Trading',
      kind: TallyExportKind.vouchers,
      from: DateTime(2026, 4, 1),
      through: DateTime(2026, 10, 24),
    );
    await responseFuture.timeout(const Duration(seconds: 5));
    check(
      masters.contains('<STATUS>1</STATUS>'),
      'Master export was not read.',
    );
    check(
      requests.first.contains('<TALLYREQUEST>Export</TALLYREQUEST>') &&
          requests.first.contains('<ID>All Masters</ID>') &&
          requests.first.contains('Krrish &amp; Sons &lt;Wholesale&gt;') &&
          !requests.first.contains('<TALLYREQUEST>Import</TALLYREQUEST>'),
      'Live master request was not a correctly escaped read-only export.',
    );
    check(
      requests.last.contains('<ID>DayBook</ID>') &&
          requests.last.contains(
            '<SVFROMDATE TYPE="Date">20260401</SVFROMDATE>',
          ) &&
          requests.last.contains('<SVTODATE TYPE="Date">20261024</SVTODATE>'),
      'Voucher export did not apply its requested date range.',
    );
    check(vouchers.contains('<VOUCHER>'), 'Voucher XML response was not kept.');

    var publicHostRejected = false;
    try {
      await client.export(
        host: 'example.com',
        company: 'Aangan Trading',
        kind: TallyExportKind.masters,
      );
    } on FormatException {
      publicHostRejected = true;
    }
    check(
      publicHostRejected,
      'A public host was accepted for unauthenticated Tally XML.',
    );

    var invalidRangeRejected = false;
    try {
      await client.export(
        host: '127.0.0.1',
        company: 'Aangan Trading',
        kind: TallyExportKind.vouchers,
        from: DateTime(2026, 10, 24),
        through: DateTime(2026, 4, 1),
      );
    } on FormatException {
      invalidRangeRejected = true;
    }
    check(invalidRangeRejected, 'An inverted voucher date range was accepted.');
    print(
      'Verified read-only Tally live exports, escaping, period filters, and private-host restrictions.',
    );
  } finally {
    await server.close(force: true);
  }
}
