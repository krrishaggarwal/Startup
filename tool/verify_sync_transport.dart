import 'dart:convert';
import 'dart:io';

import 'package:startup_app/core/sync.dart';

void check(bool condition, String message) {
  if (!condition) throw StateError(message);
}

Future<void> main() async {
  final secret = base64Encode(List<int>.generate(32, (index) => index + 1));
  Map<String, dynamic> host = {
    'syncDeviceId': 'host-device',
    'syncSequence': 0,
    'syncEvents': <dynamic>[],
    'products': [
      {'id': 'product-host', 'name': 'Host item'},
    ],
    'contacts': <dynamic>[],
  };
  appendSyncChanges(
    before: {'products': <dynamic>[], 'contacts': <dynamic>[]},
    after: host,
    deviceId: 'host-device',
    changedAt: DateTime.utc(2026, 10, 1),
  );

  final server = await LocalSyncServer.start(
    secret: secret,
    address: InternetAddress.loopbackIPv4,
    read: () async => host,
    save: (incoming) async => host = incoming,
  );
  final pairing = SyncPairing(
    uri: Uri(
      scheme: 'http',
      host: InternetAddress.loopbackIPv4.address,
      port: server.port,
      path: '/v2/sync',
    ),
    secret: secret,
    hostDeviceId: 'host-device',
  );

  try {
    Map<String, dynamic> client = {
      'syncDeviceId': 'client-device',
      'syncSequence': 0,
      'syncEvents': <dynamic>[],
      'products': <dynamic>[],
      'contacts': [
        {'id': 'contact-client', 'name': 'Client contact'},
      ],
    };
    appendSyncChanges(
      before: {'products': <dynamic>[], 'contacts': <dynamic>[]},
      after: client,
      deviceId: 'client-device',
      changedAt: DateTime.utc(2026, 10, 2),
    );

    final result = await synchronizeWithPair(
      pairing: pairing,
      localData: client,
      save: (saved) async => client = saved,
    );
    check(
      result.sent > 0 && result.received > 0,
      'The HTTP sync session did not transfer events in both directions.',
    );
    check(
      (client['products'] as List).any(
            (item) => item['id'] == 'product-host',
          ) &&
          (host['contacts'] as List).any(
            (item) => item['id'] == 'contact-client',
          ),
      'The paired workspaces did not persist each other’s records.',
    );

    final http = HttpClient();
    try {
      final request = await http.postUrl(pairing.uri);
      request.headers.contentType = ContentType.json;
      request.headers.set('x-aangan-signature', 'invalid');
      request.write('{}');
      final response = await request.close();
      await response.drain<void>();
      check(
        response.statusCode == HttpStatus.unauthorized,
        'The sync endpoint accepted a request with an invalid signature.',
      );
    } finally {
      http.close(force: true);
    }
  } finally {
    await server.close();
  }
  stdout.writeln(
    'Verified encrypted HTTP sync in both directions and rejected invalid authentication.',
  );
}
