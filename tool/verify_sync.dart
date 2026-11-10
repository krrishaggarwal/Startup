import 'dart:convert';
import 'dart:io';

import 'package:qr/qr.dart' as qr;
import 'package:startup_app/core/sync.dart';

void check(bool condition, String message) {
  if (!condition) throw StateError(message);
}

Future<void> main() async {
  final empty = <String, dynamic>{
    'products': <dynamic>[],
    'contacts': <dynamic>[],
    'gst2bRecords': <dynamic>[],
    'ewayBills': <dynamic>[],
    'irnResponses': <dynamic>[],
    'ecommerceOperatorSupplies': <dynamic>[],
    'syncEvents': <dynamic>[],
  };
  final local = <String, dynamic>{
    ...empty,
    'products': [
      {'id': 'p1', 'name': 'Tea', 'stock': 10},
    ],
    'contacts': [
      {'id': 'c1', 'name': 'Buyer'},
    ],
    'gst2bRecords': [
      {'id': '2b1', 'supplierGstin': '29ABCDE1234F1Z5'},
    ],
    'ewayBills': [
      {'id': 'ewb1', 'invoiceId': 'sale1', 'status': 'Draft · not issued'},
    ],
    'irnResponses': [
      {'id': 'irn1', 'documentId': 'sale1', 'irn': 'a' * 64},
    ],
    'ecommerceOperatorSupplies': [
      {'id': 'eco1', 'section': 'URP2B', 'supplyDate': '2026-01-03'},
    ],
  };
  appendSyncChanges(
    before: empty,
    after: local,
    deviceId: 'device-a',
    changedAt: DateTime.utc(2026, 1, 1),
  );
  final events = (local['syncEvents'] as List).cast<Map<String, dynamic>>();
  check(events.length == 6, 'Changes were not appended to the event log.');
  check(local['syncSequence'] == 6, 'Device sequence did not advance.');
  final eventLimit = utf8.encode(jsonEncode(events.first)).length + 1;
  final firstBatch = syncEventsAfter(local, const {}, maxBytes: eventLimit);
  check(
    firstBatch.length == 1,
    'Sync transfer did not respect its byte limit.',
  );
  check(
    syncEventsAfter(local, syncCursor({'syncEvents': firstBatch})).length == 5,
    'Device cursor skipped an event after a chunked transfer.',
  );

  final replica = <String, dynamic>{
    'products': <dynamic>[],
    'contacts': <dynamic>[],
    'gst2bRecords': <dynamic>[],
    'ewayBills': <dynamic>[],
    'irnResponses': <dynamic>[],
    'ecommerceOperatorSupplies': <dynamic>[],
    'syncEvents': <dynamic>[],
  };
  final merged = mergeSyncEvents(source: replica, incoming: events);
  check(merged.applied == 6, 'Replica did not apply all new records.');
  check(
    (merged.data['products'] as List).single['name'] == 'Tea',
    'Product did not sync.',
  );
  check(
    (merged.data['contacts'] as List).single['name'] == 'Buyer',
    'Contact did not sync.',
  );
  check(
    (merged.data['gst2bRecords'] as List).single['id'] == '2b1',
    'Imported GSTR-2B record did not sync.',
  );
  check(
    (merged.data['ewayBills'] as List).single['status'] == 'Draft · not issued',
    'E-Way Bill drafts did not sync between devices.',
  );
  check(
    (merged.data['irnResponses'] as List).single['irn'] == 'a' * 64,
    'Imported IRP responses did not sync between devices.',
  );
  check(
    (merged.data['ecommerceOperatorSupplies'] as List).single['id'] == 'eco1',
    'Table 15 operator supply did not sync between devices.',
  );
  final beforeEwbIssue = (jsonDecode(jsonEncode(merged.data)) as Map)
      .cast<String, dynamic>();
  final afterEwbIssue = (jsonDecode(jsonEncode(merged.data)) as Map)
      .cast<String, dynamic>();
  (afterEwbIssue['ewayBills'] as List).single.addAll({
    'ewayBillNo': '123456789012',
    'status': 'Issued · response imported',
    'validUpto': '25/10/2026 11:59:00 PM',
  });
  appendSyncChanges(
    before: beforeEwbIssue,
    after: afterEwbIssue,
    deviceId: 'device-b',
    changedAt: DateTime.utc(2026, 1, 2),
  );
  final issuedReplica = mergeSyncEvents(
    source: merged.data,
    incoming: (afterEwbIssue['syncEvents'] as List)
        .cast<Map<String, dynamic>>()
        .where((event) => event['deviceId'] == 'device-b')
        .toList(),
  );
  check(
    (issuedReplica.data['ewayBills'] as List).single['ewayBillNo'] ==
            '123456789012' &&
        (issuedReplica.data['ewayBills'] as List).single['status'] ==
            'Issued · response imported',
    'Issued E-Way Bill response metadata did not sync.',
  );
  final repeated = mergeSyncEvents(source: merged.data, incoming: events);
  check(
    repeated.applied == 0 && repeated.duplicates == 6,
    'Replay was not idempotent.',
  );

  final concurrentBase = <String, dynamic>{
    'syncDeviceId': 'device-local',
    'syncSequence': 0,
    'syncEvents': <dynamic>[],
    'syncVersions': <String, dynamic>{},
    'syncTombstones': <String, dynamic>{},
    'syncConflicts': <dynamic>[],
    'syncPeerVectors': <String, dynamic>{
      'peer': {'device-x': 2},
    },
    'products': <dynamic>[],
  };
  final concurrentLocal =
      jsonDecode(jsonEncode(concurrentBase)).cast<String, dynamic>()
          as Map<String, dynamic>;
  concurrentLocal['products'].add({'id': 'local-new', 'name': 'Local edit'});
  appendSyncChanges(
    before: concurrentBase,
    after: concurrentLocal,
    deviceId: 'device-local',
    changedAt: DateTime.utc(2026, 1, 3),
  );
  final remoteSnapshot =
      jsonDecode(jsonEncode(concurrentBase)).cast<String, dynamic>()
          as Map<String, dynamic>;
  remoteSnapshot['syncDeviceId'] = 'device-remote';
  remoteSnapshot['products'].add({'id': 'remote-new', 'name': 'Remote edit'});
  appendSyncChanges(
    before: concurrentBase,
    after: remoteSnapshot,
    deviceId: 'device-remote',
    changedAt: DateTime.utc(2026, 1, 4),
  );
  remoteSnapshot['syncPeerVectors']['peer']['device-x'] = 5;
  final concurrentMerge = mergeSyncSnapshotWithCurrent(
    current: concurrentLocal,
    snapshot: remoteSnapshot,
  );
  check(
    (concurrentMerge['products'] as List).length == 2 &&
        (concurrentMerge['products'] as List)
                .where((product) => product['id'] == 'local-new')
                .length ==
            1 &&
        (concurrentMerge['products'] as List)
                .where((product) => product['id'] == 'remote-new')
                .length ==
            1 &&
        (((concurrentMerge['syncPeerVectors'] as Map)['peer']
                as Map)['device-x'] ==
            5),
    'Applying a sync snapshot lost a concurrent local edit or regressed a peer cursor.',
  );

  final saleBase = <String, dynamic>{
    'sales': <dynamic>[],
    'syncEvents': <dynamic>[],
  };
  final saleOnA = <String, dynamic>{
    'sales': [
      {'id': 'invoice-1', 'paid': 0, 'returnedAmount': 0},
    ],
    'syncEvents': <dynamic>[],
  };
  appendSyncChanges(
    before: saleBase,
    after: saleOnA,
    deviceId: 'sales-a',
    changedAt: DateTime.utc(2026, 1, 1),
  );
  final saleOnB = mergeSyncEvents(
    source: saleBase,
    incoming: (saleOnA['syncEvents'] as List).cast<Map<String, dynamic>>(),
  ).data;
  final saleUpdatedOnB = <String, dynamic>{
    ...saleOnB,
    'sales': [
      {'id': 'invoice-1', 'paid': 20, 'returnedAmount': 0},
    ],
  };
  appendSyncChanges(
    before: saleOnB,
    after: saleUpdatedOnB,
    deviceId: 'sales-b',
    changedAt: DateTime.utc(2026, 1, 2),
  );
  final updatedSale = mergeSyncEvents(
    source: saleOnA,
    incoming: (saleUpdatedOnB['syncEvents'] as List)
        .cast<Map<String, dynamic>>()
        .where((event) => event['deviceId'] == 'sales-b')
        .toList(),
  );
  check(
    (updatedSale.data['sales'] as List).single['paid'] == 20,
    'A causal invoice payment update did not sync.',
  );
  check(
    updatedSale.conflicts == 0,
    'A causal update was misclassified as concurrent.',
  );

  final base = <String, dynamic>{
    'products': [
      {'id': 'p2', 'name': 'Original', 'stock': 4},
    ],
    'syncEvents': <dynamic>[],
  };
  final a = <String, dynamic>{
    'products': [
      {'id': 'p2', 'name': 'Edited on A', 'stock': 4},
    ],
    'syncEvents': <dynamic>[],
  };
  final b = <String, dynamic>{
    'products': [
      {'id': 'p2', 'name': 'Edited on B', 'stock': 4},
    ],
    'syncEvents': <dynamic>[],
  };
  const concurrentTime = '2026-01-02T00:00:00.000Z';
  appendSyncChanges(
    before: base,
    after: a,
    deviceId: 'device-a',
    changedAt: DateTime.parse(concurrentTime),
  );
  appendSyncChanges(
    before: base,
    after: b,
    deviceId: 'device-b',
    changedAt: DateTime.parse(concurrentTime),
  );
  final conflict = mergeSyncEvents(
    source: b,
    incoming: (a['syncEvents'] as List).cast<Map<String, dynamic>>(),
  );
  check(conflict.conflicts == 1, 'Concurrent master edits were not flagged.');
  check(
    (conflict.data['syncConflicts'] as List).length == 1,
    'Conflict detail was not preserved.',
  );
  check(
    (conflict.data['products'] as List).single['name'] == 'Edited on B',
    'Tie-breaking was not deterministic.',
  );

  final paymentBase = <String, dynamic>{
    'payments': <dynamic>[],
    'syncEvents': <dynamic>[],
  };
  final payment = {'id': 'payment-1', 'note': 'Receipt', 'amount': 50};
  final paymentEvent = {
    'id': 'device-c:1',
    'deviceId': 'device-c',
    'sequence': 1,
    'timestamp': '2026-01-03T00:00:00.000Z',
    'context': <String, int>{},
    'collection': 'payments',
    'entityId': 'payment-1',
    'operation': 'upsert',
    'payload': payment,
  };
  final initialPayment = mergeSyncEvents(
    source: paymentBase,
    incoming: [paymentEvent],
  );
  check(initialPayment.applied == 1, 'Payment was not appended.');
  final alteredPayment = Map<String, dynamic>.from(paymentEvent)
    ..['id'] = 'device-d:1'
    ..['deviceId'] = 'device-d'
    ..['payload'] = {'id': 'payment-1', 'note': 'Receipt', 'amount': 99};
  final paymentConflict = mergeSyncEvents(
    source: initialPayment.data,
    incoming: [alteredPayment],
  );
  check(
    paymentConflict.conflicts == 1,
    'Concurrent payment edits were not flagged.',
  );
  check(
    (paymentConflict.data['payments'] as List).single['amount'] == 99,
    'Concurrent payment updates did not use deterministic version ordering.',
  );
  var eventTamperingRejected = false;
  try {
    mergeSyncEvents(
      source: initialPayment.data,
      incoming: [
        {
          ...paymentEvent,
          'payload': {'id': 'payment-1', 'note': 'Receipt', 'amount': 99},
        },
      ],
    );
  } on FormatException {
    eventTamperingRejected = true;
  }
  check(
    eventTamperingRejected,
    'Reused event ID with changed contents was accepted.',
  );

  check(
    syncCursor(local)['device-a'] == 6,
    'Device cursor was not calculated.',
  );

  final secret = base64Encode(List<int>.generate(32, (index) => index + 1));
  final pairing = SyncPairing(
    uri: Uri(
      scheme: 'http',
      host: '192.168.1.20',
      port: 8080,
      path: '/v2/sync',
    ),
    secret: secret,
    hostDeviceId: 'host-device',
  );
  check(
    SyncPairing.fromCode(pairing.toCode()).hostDeviceId == 'host-device',
    'Pairing code did not round-trip.',
  );
  final oldPairing = (jsonDecode(pairing.toCode()) as Map)..['version'] = 1;
  var oldPairingRejected = false;
  try {
    SyncPairing.fromCode(jsonEncode(oldPairing));
  } on FormatException {
    oldPairingRejected = true;
  }
  check(oldPairingRejected, 'The unsafe legacy sync protocol was accepted.');
  const signedBody = '{"ciphertext":"opaque"}';
  final signature = syncRequestSignature(secret, signedBody);
  check(
    !signature.contains(secret) &&
        verifySyncRequestSignature(secret, signedBody, signature) &&
        !verifySyncRequestSignature(secret, '$signedBody ', signature),
    'Sync HTTP authentication exposed its key or failed to bind the body.',
  );
  final qrMatrix = qr.QrImage(
    qr.QrCode.fromData(
      data: pairing.toCode(),
      errorCorrectLevel: qr.QrErrorCorrectLevel.M,
    ),
  );
  var darkModules = 0;
  for (var row = 0; row < qrMatrix.moduleCount; row++) {
    for (var column = 0; column < qrMatrix.moduleCount; column++) {
      if (qrMatrix.isDark(row, column)) darkModules++;
    }
  }
  check(darkModules > 100, 'QR pairing matrix was not generated.');
  final packet = encryptSyncPacket({'events': events}, secret);
  final plaintext = decryptSyncPacket(packet, secret);
  check(
    (plaintext['events'] as List).length == events.length,
    'Encrypted sync packet did not round-trip.',
  );
  var tamperedPacketRejected = false;
  try {
    decryptSyncPacket({
      ...packet,
      'nonce': base64Encode(List<int>.filled(12, 0)),
    }, secret);
  } on FormatException {
    tamperedPacketRejected = true;
  }
  check(tamperedPacketRejected, 'Unauthenticated sync packet was accepted.');

  final hostBaseline = <String, dynamic>{
    'syncDeviceId': 'host-device',
    'syncSequence': 0,
    'syncEvents': <dynamic>[],
    'syncVersions': <String, dynamic>{},
    'syncTombstones': <String, dynamic>{},
    'syncConflicts': <dynamic>[],
    'products': <dynamic>[],
  };
  var hostData = <String, dynamic>{
    ...hostBaseline,
    'products': [
      {'id': 'host-product', 'name': 'Host stock'},
    ],
  };
  appendSyncChanges(
    before: hostBaseline,
    after: hostData,
    deviceId: 'host-device',
    changedAt: DateTime.utc(2026, 2, 1),
  );
  final server = await LocalSyncServer.start(
    secret: secret,
    address: InternetAddress.loopbackIPv4,
    read: () async => hostData,
    save: (updated) async {
      hostData = updated;
    },
  );
  try {
    final hostPairing = await server.pairing();
    check(
      hostPairing.secret == secret,
      'The sync host did not retain its persisted pairing key.',
    );
    final loopbackPairing = SyncPairing(
      uri: Uri(
        scheme: 'http',
        host: InternetAddress.loopbackIPv4.address,
        port: server.port,
        path: '/v2/sync',
      ),
      secret: hostPairing.secret,
      hostDeviceId: hostPairing.hostDeviceId,
    );

    final badClient = HttpClient();
    final badRequest = await badClient.postUrl(loopbackPairing.uri);
    badRequest.headers.contentType = ContentType.json;
    badRequest.headers.set('x-aangan-pair', loopbackPairing.secret);
    badRequest.write(
      jsonEncode(encryptSyncPacket({'cursor': {}, 'events': []}, secret)),
    );
    final badResponse = await badRequest.close();
    await badResponse.drain<void>();
    check(
      badResponse.statusCode == HttpStatus.unauthorized,
      'The sync server accepted a request that sent the raw pairing secret.',
    );
    badClient.close(force: true);

    final clientBaseline = <String, dynamic>{
      'syncDeviceId': 'client-device',
      'syncSequence': 0,
      'syncEvents': <dynamic>[],
      'syncVersions': <String, dynamic>{},
      'syncTombstones': <String, dynamic>{},
      'syncConflicts': <dynamic>[],
      'products': <dynamic>[],
    };
    var clientData = <String, dynamic>{
      ...clientBaseline,
      'products': [
        {'id': 'client-product', 'name': 'Client stock'},
      ],
    };
    appendSyncChanges(
      before: clientBaseline,
      after: clientData,
      deviceId: 'client-device',
      changedAt: DateTime.utc(2026, 2, 2),
    );
    final transfer = await synchronizeWithPair(
      pairing: loopbackPairing,
      localData: clientData,
      save: (updated) async {
        clientData = updated;
      },
    );
    check(
      transfer.sent == 1 &&
          transfer.received == 1 &&
          (transfer.data['products'] as List)
                  .where((p) => p['id'] == 'host-product')
                  .length ==
              1 &&
          (hostData['products'] as List)
                  .where((p) => p['id'] == 'client-product')
                  .length ==
              1,
      'Encrypted local HTTP sync did not exchange both devices’ changes.',
    );
  } finally {
    await server.close();
  }
  print('Sync event log, replay safety, and conflict verifier passed.');
}
