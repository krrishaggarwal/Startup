import 'dart:convert';

import 'package:startup_app/core/ewaybill_response.dart';

void check(bool condition, String message) {
  if (!condition) throw StateError(message);
}

void expectFormatError(void Function() action, String message) {
  try {
    action();
  } on FormatException {
    return;
  }
  throw StateError(message);
}

void main() {
  final request = {
    'docNo': 'INV-0001',
    'docDate': '05/10/2026',
    'fromGstin': '07ABCDE1234F1Z5',
  };
  final issued = {
    'ewayBillNo': 123456789012,
    'ewayBillDate': '25/09/2018 10:30:00 AM',
    'validUpto': '26/09/2018 12.00:00 PM',
    'docNo': 'INV-0001',
    'docDate': '05/10/2026',
    'fromGstin': '07ABCDE1234F1Z5',
  };
  final response = {
    'status': '1',
    'data': base64Encode(utf8.encode(jsonEncode(issued))),
    'alert': null,
  };
  final parsed = parseIssuedEWayBillResponse(
    source: jsonEncode(response),
    draftPayload: request,
  );
  check(
    parsed['ewayBillNo'] == '123456789012' &&
        parsed['ewayBillDateIso'] == '2018-09-25T10:30:00.000' &&
        parsed['validUptoIso'] == '2018-09-26T12:00:00.000' &&
        parsed['responseDocNo'] == request['docNo'] &&
        parsed['responseDocDate'] == request['docDate'],
    'The GSTN issue response fields or returned document checks were incorrect.',
  );

  expectFormatError(
    () => parseIssuedEWayBillResponse(
      source: jsonEncode({
        'status': '0',
        'error': {'errorCodes': 240},
      }),
      draftPayload: request,
    ),
    'A failed GSTN response was accepted.',
  );
  expectFormatError(
    () => parseIssuedEWayBillResponse(
      source: jsonEncode({
        'status': '1',
        'data': {...issued, 'docNo': 'INV-OTHER'},
      }),
      draftPayload: request,
    ),
    'A response for a different invoice was accepted.',
  );
  expectFormatError(
    () => parseIssuedEWayBillResponse(
      source: jsonEncode({
        'status': '1',
        'data': {...issued, 'docDate': '06/10/2026'},
      }),
      draftPayload: request,
    ),
    'A response for a different invoice date was accepted.',
  );
  final unreferenced = parseIssuedEWayBillResponse(
    source: jsonEncode({
      'ewayBillNo': '123456789012',
      'ewayBillDate': '2026-10-24T09:00:00',
      'validUpto': '2026-10-25T23:59:00',
    }),
    draftPayload: request,
  );
  check(
    !unreferenced.containsKey('responseDocNo'),
    'Response without an invoice identity was marked as document-matched.',
  );
  print(
    'Verified GSTN E-Way Bill response parsing, date conversion, and invoice matching.',
  );
}
