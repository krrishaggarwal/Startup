import 'dart:io';

import 'package:encrypt/encrypt.dart' as enc;
import 'package:flutter_test/flutter_test.dart';
import 'package:startup_app/core/business_store.dart';

void main() {
  test(
    'scenario vouchers round-trip through encrypted monthly shards',
    () async {
      final directory = await Directory.systemTemp.createTemp(
        'aangan-scenario-storage-',
      );
      addTearDown(() => directory.delete(recursive: true));
      final key = enc.Key.fromSecureRandom(32);
      final store = BusinessStore(directory, key);
      const secretReference = 'Sensitive forecast rent note';
      final snapshot = {
        'business': <String, dynamic>{'name': 'Test business'},
        'scenarios': [
          {'id': 'scenario-1', 'name': 'Cash forecast'},
        ],
        'scenarioVouchers': [
          {
            'id': 'voucher-1',
            'scenarioId': 'scenario-1',
            'date': '2026-01-31T00:00:00',
            'reference': secretReference,
            'entries': <dynamic>[],
          },
        ],
      };

      await store.save(snapshot);
      final manifest = await store.file.readAsString();
      final shardFiles = await Directory(
        '${directory.path}${Platform.pathSeparator}shards',
      ).list(recursive: true).toList();
      final loaded = await store.load();

      expect(manifest, isNot(contains(secretReference)));
      expect(
        shardFiles.any(
          (entity) => entity.path
              .split(Platform.pathSeparator)
              .last
              .contains('scenarioVouchers_2026-01.enc'),
        ),
        isTrue,
      );
      expect(
        (loaded['scenarioVouchers'] as List).single['reference'],
        secretReference,
      );
      expect((loaded['scenarios'] as List).single['name'], 'Cash forecast');
    },
  );

  test('ledger interest charges round-trip through encrypted shards', () async {
    final directory = await Directory.systemTemp.createTemp(
      'aangan-interest-storage-',
    );
    addTearDown(() => directory.delete(recursive: true));
    final key = enc.Key.fromSecureRandom(32);
    final store = BusinessStore(directory, key);
    const secretReference = 'INTL-sensitive-interest-reference';
    final snapshot = {
      'business': <String, dynamic>{'name': 'Test business'},
      'interestLedgerCharges': [
        {
          'id': 'interest-ledger-1',
          'number': secretReference,
          'account': 'Bank overdraft',
          'amount': 25.5,
          'date': '2026-01-31T00:00:00',
        },
      ],
    };

    await store.save(snapshot);
    final manifest = await store.file.readAsString();
    final shardFiles = await Directory(
      '${directory.path}${Platform.pathSeparator}shards',
    ).list(recursive: true).toList();
    final loaded = await store.load();

    expect(manifest, isNot(contains(secretReference)));
    expect(
      shardFiles.any(
        (entity) => entity.path
            .split(Platform.pathSeparator)
            .last
            .contains('interestLedgerCharges_2026-01.enc'),
      ),
      isTrue,
    );
    expect(
      (loaded['interestLedgerCharges'] as List).single['number'],
      secretReference,
    );
  });
}
