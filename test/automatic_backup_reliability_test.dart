import 'dart:io';

import 'package:encrypt/encrypt.dart' as enc;
import 'package:flutter_test/flutter_test.dart';
import 'package:startup_app/core/business_store.dart';

import 'transaction_reliability_test.dart' show openingBooks;

void main() {
  test('automatic backups retain five verified copies and report failure after a safe save', () async {
    final root = await Directory.systemTemp.createTemp('aangan-auto-');
    addTearDown(() => root.delete(recursive: true));
    final directory = Directory('${root.path}/auto');
    await directory.create();
    final unrelated = File('${directory.path}/keep.txt');
    await unrelated.writeAsString('synthetic fixture');
    final key = enc.Key.fromSecureRandom(32);
    final store = BusinessStore(Directory('${root.path}/live'), key);
    var data = openingBooks();
    data['settings'] = {'automaticBackupPath': directory.path};
    for (var checkpoint = 0; checkpoint < 6; checkpoint++) {
      data['checkpoint'] = checkpoint;
      await store.save(data);
      expect(store.automaticBackupError, isNull);
    }
    final backups = await directory
        .list()
        .where((file) => file.path.endsWith('.enc'))
        .cast<File>()
        .toList();
    expect(backups, hasLength(5));
    final checkpoints = <int>[];
    for (final backup in backups) {
      final restored = await store.readBackup(backup);
      checkpoints.add(restored['checkpoint'] as int);
      expect(restored['products'], data['products']);
      expect(restored['journals'], data['journals']);
    }
    checkpoints.sort();
    expect(checkpoints, [1, 2, 3, 4, 5]);
    expect(await unrelated.readAsString(), 'synthetic fixture');
    final blocked = File('${root.path}/blocked');
    await blocked.writeAsString('not a directory');
    data['settings'] = {'automaticBackupPath': blocked.path};
    data['checkpoint'] = 6;
    await store.save(data);
    expect(store.automaticBackupError, isNotEmpty);
    expect((await BusinessStore(store.directory, key).load())['checkpoint'], 6);
    expect(
      await directory.list().where((file) => file.path.endsWith('.enc')).length,
      5,
    );
  });
}
