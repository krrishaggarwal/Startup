import 'dart:typed_data';

import 'package:image/image.dart' as img;
import 'package:zxing2/qrcode.dart';

/// Decodes the QR payload from an image selected by the user.
///
/// Resizing large screenshots keeps the desktop decode path responsive and
/// avoids allocating several copies of unnecessarily large camera images.
String decodeQrImage(Uint8List bytes) {
  if (bytes.isEmpty || bytes.length > 20 * 1024 * 1024) {
    throw const FormatException('Choose an image smaller than 20 MB.');
  }
  final decoded = img.decodeImage(bytes);
  if (decoded == null) {
    throw const FormatException('This image format could not be read.');
  }
  final longestSide = decoded.width > decoded.height
      ? decoded.width
      : decoded.height;
  final source = longestSide > 1800
      ? img.copyResize(
          decoded,
          width: decoded.width >= decoded.height
              ? 1800
              : (decoded.width * 1800 / decoded.height).round(),
          height: decoded.height > decoded.width
              ? 1800
              : (decoded.height * 1800 / decoded.width).round(),
          interpolation: img.Interpolation.linear,
        )
      : decoded;
  final rgba = source.convert(numChannels: 4);
  final luminanceSource = RGBLuminanceSource(
    rgba.width,
    rgba.height,
    rgba.getBytes(order: img.ChannelOrder.abgr).buffer.asInt32List(),
  );
  try {
    final result = QRCodeReader().decode(
      BinaryBitmap(GlobalHistogramBinarizer(luminanceSource)),
    );
    final text = result.text.trim();
    if (text.isEmpty) {
      throw const FormatException('The QR code does not contain any text.');
    }
    return text;
  } on FormatException {
    rethrow;
  } catch (_) {
    throw const FormatException(
      'No readable QR code was found. Try a clearer image with the full code visible.',
    );
  }
}
