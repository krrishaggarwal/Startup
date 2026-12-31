import 'dart:convert';
import 'dart:io';

import 'package:encrypt/encrypt.dart' as enc;
import 'package:flutter_test/flutter_test.dart';
import 'package:startup_app/core/business_store.dart';

import 'transaction_reliability_test.dart' show openingBooks;

void main() {
  test(
    'save captures nested data at invocation before yielding to the queue',
    () async {
      final directory = await Directory.systemTemp.createTemp(
        'aangan-snapshot-',
      );
      addTearDown(() => directory.delete(recursive: true));
      final key = enc.Key.fromSecureRandom(32);
      final store = BusinessStore(directory, key);
      final data = openingBooks();
      final saving = store.save(data);
      (data['products'] as List).first['stock'] = 999;
      await saving;
      final loaded = await BusinessStore(directory, key).load();
      expect((loaded['products'] as List).first['stock'], 10);
      final second = store.save(data);
      (data['products'] as List).first['stock'] = 1000;
      await second;
      expect(
        (await BusinessStore(directory, key).load())['products'][0]['stock'],
        999,
      );
      // A damaged live manifest recovers the prior authenticated snapshot.
      await store.file.writeAsString('interrupted manifest');
      final recovered = await BusinessStore(directory, key).load();
      expect(recovered['products'][0]['stock'], 10);
      final child = await Process.start('dart', [
        'run',
        'tool/verify_workspace_reopen.dart',
      ], runInShell: Platform.isWindows);
      child.stdin.write(
        jsonEncode({'directory': directory.path, 'key': key.base64}),
      );
      await child.stdin.close();
      final output = child.stdout.transform(utf8.decoder).join();
      final errors = child.stderr.transform(utf8.decoder).join();
      expect(await child.exitCode, 0, reason: await errors);
      expect(await output, contains('reopened-stock=10'));
      await expectLater(
        BusinessStore(directory, enc.Key.fromSecureRandom(32)).load(),
        throwsFormatException,
      );
      expect((await store.load())['products'], loaded['products']);
    },
  );
}
