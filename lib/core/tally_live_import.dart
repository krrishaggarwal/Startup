import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:xml/xml.dart';

enum TallyExportKind { masters, vouchers }

/// Read-only TallyPrime XML-over-HTTP export client.
///
/// Tally's HTTP endpoint has no authentication by default, so this client only
/// permits loopback or private-network IPv4/IPv6 addresses and sends Export
/// requests only. Voucher exports are limited to the requested date range.
class TallyLiveImportClient {
  const TallyLiveImportClient({this.timeout = const Duration(seconds: 20)});

  final Duration timeout;

  Future<String> export({
    required String host,
    int port = 9000,
    required String company,
    required TallyExportKind kind,
    DateTime? from,
    DateTime? through,
  }) async {
    final endpoint = _endpoint(host, port);
    final companyName = company.trim();
    if (companyName.isEmpty || companyName.length > 128) {
      throw const FormatException('Enter the Tally company name.');
    }
    if (kind == TallyExportKind.vouchers) {
      if (from == null || through == null || through.isBefore(from)) {
        throw const FormatException(
          'Choose a valid start and end date for Tally voucher history.',
        );
      }
    }
    final report = kind == TallyExportKind.masters ? 'All Masters' : 'DayBook';
    final variables = StringBuffer()
      ..write('<SVCURRENTCOMPANY>${_xml(companyName)}</SVCURRENTCOMPANY>')
      ..write('<SVEXPORTFORMAT>\$\$SysName:XML</SVEXPORTFORMAT>');
    if (kind == TallyExportKind.vouchers) {
      variables
        ..write('<SVFROMDATE TYPE="Date">${_yyyymmdd(from!)}</SVFROMDATE>')
        ..write('<SVTODATE TYPE="Date">${_yyyymmdd(through!)}</SVTODATE>');
    }
    final payload =
        '''<ENVELOPE>
<HEADER><VERSION>1</VERSION><TALLYREQUEST>Export</TALLYREQUEST><TYPE>Data</TYPE><ID>$report</ID></HEADER>
<BODY><DESC><STATICVARIABLES>$variables</STATICVARIABLES></DESC></BODY>
</ENVELOPE>''';
    final client = HttpClient()
      ..connectionTimeout = timeout
      ..maxConnectionsPerHost = 1;
    try {
      final request = await client.postUrl(endpoint).timeout(timeout);
      request.headers.contentType = ContentType(
        'text',
        'xml',
        charset: 'utf-8',
      );
      request.headers.set(
        HttpHeaders.acceptHeader,
        'application/xml, text/xml',
      );
      request.write(payload);
      final response = await request.close().timeout(timeout);
      if (response.statusCode < 200 || response.statusCode >= 300) {
        await response.drain<void>();
        throw HttpException(
          'Tally returned HTTP ${response.statusCode}. Check that its HTTP server is enabled.',
          uri: endpoint,
        );
      }
      final bytes = await response
          .fold<List<int>>(<int>[], (all, chunk) {
            if (all.length + chunk.length > 50 * 1024 * 1024) {
              throw const FormatException(
                'The Tally export exceeds the 50 MB safety limit.',
              );
            }
            all.addAll(chunk);
            return all;
          })
          .timeout(timeout);
      final source = utf8.decode(bytes, allowMalformed: false);
      final document = XmlDocument.parse(source);
      final status = document.descendants
          .whereType<XmlElement>()
          .where((element) => element.name.local.toUpperCase() == 'STATUS')
          .map((element) => element.innerText.trim())
          .firstOrNull;
      if (status == '0') {
        final description = document.descendants
            .whereType<XmlElement>()
            .where((element) => element.name.local.toUpperCase() == 'DESC')
            .map((element) => element.innerText.trim())
            .where((text) => text.isNotEmpty)
            .firstOrNull;
        throw FormatException(
          description == null
              ? 'Tally rejected the export request. Check the loaded company and Tally version.'
              : 'Tally rejected the export request: $description',
        );
      }
      if (status != '1') {
        throw const FormatException(
          'Tally returned an XML response without a successful export status.',
        );
      }
      return source;
    } on SocketException {
      throw const SocketException(
        'Could not reach Tally. Confirm Tally is open and its HTTP server is enabled on this address and port.',
      );
    } on TimeoutException {
      throw TimeoutException(
        'Tally did not respond in time. Check its HTTP server and try a smaller date range.',
      );
    } on FormatException {
      rethrow;
    } finally {
      client.close(force: true);
    }
  }

  Uri _endpoint(String host, int port) {
    final normalizedHost = host.trim();
    final address = InternetAddress.tryParse(normalizedHost);
    final allowed =
        normalizedHost.toLowerCase() == 'localhost' ||
        (address != null && _isPrivateAddress(address));
    if (!allowed) {
      throw const FormatException(
        'Use localhost or a private-network IP address for the Tally computer.',
      );
    }
    if (port < 1 || port > 65535) {
      throw const FormatException('Enter a valid Tally HTTP port.');
    }
    return Uri(scheme: 'http', host: normalizedHost, port: port);
  }
}

bool _isPrivateAddress(InternetAddress address) {
  if (address.isLoopback || address.isLinkLocal) return true;
  final bytes = address.rawAddress;
  if (address.type == InternetAddressType.IPv4) {
    return bytes[0] == 10 ||
        (bytes[0] == 172 && bytes[1] >= 16 && bytes[1] <= 31) ||
        (bytes[0] == 192 && bytes[1] == 168);
  }
  return address.type == InternetAddressType.IPv6 && (bytes[0] & 0xfe) == 0xfc;
}

String _xml(String value) => value
    .replaceAll('&', '&amp;')
    .replaceAll('<', '&lt;')
    .replaceAll('>', '&gt;')
    .replaceAll('"', '&quot;')
    .replaceAll("'", '&apos;');

String _yyyymmdd(DateTime date) =>
    '${date.year.toString().padLeft(4, '0')}'
    '${date.month.toString().padLeft(2, '0')}'
    '${date.day.toString().padLeft(2, '0')}';
