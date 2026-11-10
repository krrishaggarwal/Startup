import 'dart:convert';
import 'dart:io';

import 'package:startup_app/core/business_store.dart';
import 'package:startup_app/core/security.dart';

void check(bool condition, String message) {
  if (!condition) throw StateError(message);
}

Future<void> main() async {
  final directory = Directory(
    '${Directory.current.path}${Platform.pathSeparator}build${Platform.pathSeparator}portable-kdf-${DateTime.now().microsecondsSinceEpoch}',
  );
  await directory.create(recursive: true);
  try {
    final password = 'portable test password';
    final salt = randomBytes(16);
    final oldStore = BusinessStore(
      directory,
      derivePasswordKey(password, salt, iterations: legacyPasswordIterations),
      salt: base64Encode(salt),
      kdfIterations: legacyPasswordIterations,
    );
    final original = <String, dynamic>{
      'business': {'name': 'Legacy shop'},
      'users': <dynamic>[],
      'products': [
        {'id': 'p1', 'name': 'Rice', 'stock': 12},
      ],
      'sales': [
        {'id': 's1', 'date': '2025-08-14', 'amount': 420},
      ],
    };
    await oldStore.save(original);
    var manifest = jsonDecode(await oldStore.file.readAsString());
    check(
      manifest['kdfIterations'] == legacyPasswordIterations,
      'The legacy fixture did not record its old work factor.',
    );

    final upgradedStore = await BusinessStore.openPortable(directory, password);
    check(
      upgradedStore.kdfIterations == passwordIterations,
      'Opening a legacy workspace did not select the stronger key.',
    );
    final reopened = await upgradedStore.load();
    check(
      jsonEncode(reopened['products']) == jsonEncode(original['products']) &&
          jsonEncode(reopened['sales']) == jsonEncode(original['sales']),
      'The legacy manifest or encrypted transaction shard did not reopen.',
    );

    await upgradedStore.save(reopened);
    manifest = jsonDecode(await upgradedStore.file.readAsString());
    check(
      manifest['kdfIterations'] == passwordIterations,
      'The next save did not rewrite the workspace with the stronger key.',
    );
    final finalStore = await BusinessStore.openPortable(directory, password);
    final finalData = await finalStore.load();
    check(
      jsonEncode(finalData['sales']) == jsonEncode(original['sales']),
      'The strengthened workspace did not survive a fresh reopen.',
    );

    var rejected = false;
    try {
      await BusinessStore.openPortable(directory, 'incorrect password');
    } on FormatException {
      rejected = true;
    }
    check(rejected, 'A wrong portable password was accepted.');
    print('Portable KDF migration verified.');
  } finally {
    await directory.delete(recursive: true);
  }
}
