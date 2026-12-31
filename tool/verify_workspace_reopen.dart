import 'dart:convert';
import 'dart:io';

import 'package:encrypt/encrypt.dart' as enc;
import 'package:startup_app/core/business_store.dart';

/// Child process for the synthetic persistence regression. Receives its
/// temporary directory and key over stdin so neither appears in process args.
Future<void> main() async {
  final input = jsonDecode(await stdin.transform(utf8.decoder).join()) as Map;
  final store = BusinessStore(
    Directory(input['directory'] as String),
    enc.Key.fromBase64(input['key'] as String),
  );
  final data = await store.load();
  stdout.writeln('reopened-stock=${(data['products'] as List).first['stock']}');
}
