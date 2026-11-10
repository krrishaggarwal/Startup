import 'dart:convert';

import 'einvoice.dart';
import 'gst_registrations.dart';

/// Extracts an IRP response export and binds it to the selected local document
/// by checking the official IRN hash inputs. It does not validate the IRP's
/// cryptographic signature; that remains verifiable through GSTN/IRP tools.
Map<String, String> parseIrpResponse({
  required String source,
  required String supplierGstin,
  required String documentType,
  required String documentNumber,
  required DateTime documentDate,
}) {
  if (!{'INV', 'CRN', 'DBN'}.contains(documentType)) {
    throw const FormatException(
      'The document type is not supported for IRN matching.',
    );
  }
  if (!isValidGstin(supplierGstin)) {
    throw const FormatException(
      'The saved document supplier GSTIN is invalid.',
    );
  }
  if (documentNumber.length > 16 ||
      !RegExp(r'^[A-Z0-9/-]+$').hasMatch(documentNumber) ||
      RegExp(r'^(0|/|-)').hasMatch(documentNumber)) {
    throw const FormatException(
      'The saved document number is invalid for IRN matching.',
    );
  }
  dynamic root;
  try {
    root = jsonDecode(source);
  } on FormatException {
    throw const FormatException('The selected IRP response is not valid JSON.');
  }
  final maps = <Map>[];
  _collectMaps(root, maps, 0);
  for (final map in maps) {
    final responseStatus = _field(map, ['Status', 'IRN Status']);
    if (_isRejected(responseStatus)) {
      throw const FormatException(
        'The IRP response indicates that e-invoice generation failed.',
      );
    }
    final irn = _field(map, ['Irn', 'IRN']).toLowerCase();
    final ackNumber = _field(map, [
      'AckNo',
      'Ack Number',
      'Acknowledgement Number',
    ]);
    final ackDate = _field(map, ['AckDt', 'Ack Date', 'Acknowledgement Date']);
    final signedInvoice = _field(map, ['SignedInvoice', 'Signed Invoice']);
    final signedQr = _field(map, [
      'SignedQRCode',
      'Signed QR Code',
      'SignedQR',
    ]);
    if (irn.isEmpty && ackNumber.isEmpty && signedInvoice.isEmpty) continue;
    if (!RegExp(r'^[a-f0-9]{64}$').hasMatch(irn)) {
      throw const FormatException(
        'The IRP response has an invalid 64-character IRN.',
      );
    }
    if (ackNumber.isEmpty || !RegExp(r'^\d+$').hasMatch(ackNumber)) {
      throw const FormatException(
        'The IRP response has no valid acknowledgement number.',
      );
    }
    if (DateTime.tryParse(ackDate) == null) {
      throw const FormatException(
        'The IRP response acknowledgement date is invalid.',
      );
    }
    if (signedInvoice.isEmpty || signedQr.isEmpty) {
      throw const FormatException(
        'Import the complete IRP response containing Signed Invoice and Signed QR Code.',
      );
    }
    if (signedInvoice.length > 1024 * 1024 || signedQr.length > 64 * 1024) {
      throw const FormatException(
        'The signed response fields exceed the supported size.',
      );
    }
    final expected = expectedIrn(
      supplierGstin: supplierGstin,
      documentType: documentType,
      documentNumber: documentNumber,
      documentDate: documentDate,
    );
    if (irn != expected) {
      throw const FormatException(
        'This IRP response belongs to a different GSTIN, document type, number, or financial year.',
      );
    }
    final status = responseStatus;
    return {
      'irn': irn,
      'ackNumber': ackNumber,
      'ackDate': ackDate,
      'signedInvoice': signedInvoice,
      'signedQrCode': signedQr,
      'status': _isCancelled(status) ? 'Cancelled' : 'Active',
    };
  }
  throw const FormatException(
    'No complete IRN response was found. Select a JSON response export containing IRN, AckNo, AckDt, SignedInvoice, and SignedQRCode.',
  );
}

void _collectMaps(dynamic value, List<Map> result, int depth) {
  if (depth > 8) return;
  if (value is Map) {
    result.add(value);
    for (final nested in value.values) {
      _collectMaps(nested, result, depth + 1);
    }
    return;
  }
  if (value is List) {
    for (final nested in value) {
      _collectMaps(nested, result, depth + 1);
    }
    return;
  }
  if (value is String) {
    final text = value.trim();
    if (text.startsWith('{') || text.startsWith('[')) {
      try {
        _collectMaps(jsonDecode(text), result, depth + 1);
      } on FormatException {
        // Encrypted or non-JSON Data fields cannot be unpacked here.
      }
    }
  }
}

String _field(Map values, List<String> aliases) {
  String normalize(String value) =>
      value.toLowerCase().replaceAll(RegExp(r'[^a-z0-9]'), '');
  final keys = {for (final key in aliases) normalize(key)};
  for (final entry in values.entries) {
    if (keys.contains(normalize('${entry.key}'))) {
      final value = entry.value;
      if (value == null) return '';
      return '$value'.trim();
    }
  }
  return '';
}

bool _isRejected(String status) {
  final value = status.trim().toLowerCase();
  return value == '0' || value == 'rejected' || value == 'failed';
}

bool _isCancelled(String status) {
  final value = status.trim().toLowerCase();
  return value == 'cancelled' ||
      value == 'canceled' ||
      value == 'can' ||
      value == 'cnl';
}
