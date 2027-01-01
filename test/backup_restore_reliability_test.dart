import 'dart:io';

import 'package:encrypt/encrypt.dart' as enc;
import 'package:flutter_test/flutter_test.dart';
import 'package:startup_app/core/business_store.dart';
import 'package:startup_app/core/transactions.dart';

import 'transaction_reliability_test.dart'
    show openingBooks, document, checkBooks;

void main() {
  for (final cash in [false, true]) {
    test('self-contained backup restores and rejects corruption, cash=$cash', () async {
      final root = await Directory.systemTemp.createTemp('aangan-backup-');
      addTearDown(() => root.delete(recursive: true));
      final key = enc.Key.fromSecureRandom(32);
      final source = BusinessStore(Directory('${root.path}/source'), key);
      var data = createTransaction(
        openingBooks(),
        document(sale: false, cash: cash),
      ).data;
      data = createTransaction(data, document(sale: true, cash: cash)).data;
      await source.save(data);
      final backup = File('${root.path}/export/books.enc');
      await source.exportBackup(backup);
      expect(await backup.readAsString(), isNot(contains('"name":"Tea"')));
      final isolated = BusinessStore(Directory('${root.path}/isolated'), key);
      final restored = await isolated.restoreFromBackup(backup);
      checkBooks(restored, sold: true, cash: cash);
      final reopened = await BusinessStore(isolated.directory, key).load();
      checkBooks(reopened, sold: true, cash: cash);
      for (final collection in [
        'products',
        'contacts',
        'sales',
        'purchases',
        'payments',
        'journals',
        'stockMovements',
        'audit',
      ]) {
        expect(reopened[collection], data[collection], reason: collection);
      }
      // This destination has no source shards. The backup carries its records.
      expect(await Directory('${backup.parent.path}/shards').exists(), isFalse);
      final damaged = File('${root.path}/damaged.enc');
      await damaged.writeAsString('corrupt backup');
      await expectLater(
        isolated.restoreFromBackup(damaged),
        throwsFormatException,
      );
      final afterFailure = await BusinessStore(isolated.directory, key).load();
      checkBooks(afterFailure, sold: true, cash: cash);
      expect(afterFailure['journals'], reopened['journals']);
      expect(afterFailure['audit'], reopened['audit']);
      await expectLater(
        BusinessStore(
          Directory('${root.path}/wrong-key'),
          enc.Key.fromSecureRandom(32),
        ).restoreFromBackup(backup),
        throwsFormatException,
      );
      checkBooks(await source.load(), sold: true, cash: cash);
    });
  }
}
