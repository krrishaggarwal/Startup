import 'dart:convert';
import 'dart:typed_data';

import 'package:image/image.dart' as img;
import 'package:qr/qr.dart' as qr;
import 'package:startup_app/core/qr_scan.dart';
import 'package:startup_app/core/sync.dart';

void check(bool condition, String message) {
  if (!condition) throw StateError(message);
}

void main() {
  const pairingCode =
      '{"version":4,"url":"http://192.168.1.10:4050/v2/sync",'
      '"secret":"AQEBAQEBAQEBAQEBAQEBAQEBAQEBAQEBAQEBAQEBAQE=",'
      '"hostDeviceId":"host-device"}';
  final matrix = qr.QrImage(
    qr.QrCode.fromData(
      data: pairingCode,
      errorCorrectLevel: qr.QrErrorCorrectLevel.M,
    ),
  );
  const scale = 8;
  const quietZone = 4;
  final side = (matrix.moduleCount + quietZone * 2) * scale;
  final image = img.Image(width: side, height: side, numChannels: 4);
  img.fill(image, color: img.ColorRgba8(255, 255, 255, 255));
  for (var y = 0; y < matrix.moduleCount; y++) {
    for (var x = 0; x < matrix.moduleCount; x++) {
      if (matrix.isDark(y, x)) {
        final left = (x + quietZone) * scale;
        final top = (y + quietZone) * scale;
        img.fillRect(
          image,
          x1: left,
          y1: top,
          x2: left + scale - 1,
          y2: top + scale - 1,
          color: img.ColorRgba8(0, 0, 0, 255),
        );
      }
    }
  }
  final png = Uint8List.fromList(img.encodePng(image));
  final decoded = decodeQrImage(png);
  check(decoded == pairingCode, 'QR image contents changed during decoding.');
  check(
    SyncPairing.fromCode(decoded).hostDeviceId == 'host-device',
    'Decoded pairing data failed sync protocol validation.',
  );

  var invalidImageRejected = false;
  try {
    decodeQrImage(Uint8List.fromList(utf8.encode('not an image')));
  } on FormatException {
    invalidImageRejected = true;
  }
  check(invalidImageRejected, 'Unreadable QR input was not rejected safely.');
  print('Verified QR image decoding and pairing protocol validation.');
}
