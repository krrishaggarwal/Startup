import 'dart:convert';
import 'dart:io';
import 'dart:math' show max;
import 'dart:typed_data';

import 'package:crypto/crypto.dart';
import 'package:encrypt/encrypt.dart' as enc;

import 'security.dart';
import 'transactions.dart' show availableReturnCredit;

const syncEntityCollections = <String>[
  'businessProfile',
  'exchangeRates',
  'products',
  'contacts',
  'sales',
  'purchases',
  'orders',
  'payments',
  'interestCharges',
  'interestLedgerCharges',
  'expenses',
  'returns',
  'gst2bRecords',
  'ewayBills',
  'irnResponses',
  'ecommerceOperatorSupplies',
  'journals',
  'stockMovements',
  'legacyVoucherHistory',
  'bankStatementRows',
  'costCategories',
  'costCenters',
  'budgets',
  'scenarios',
  'scenarioVouchers',
  'syncResolutions',
];

const _immutableCollections = <String>{
  'expenses',
  'interestLedgerCharges',
  'returns',
  'gst2bRecords',
  'journals',
  'stockMovements',
  'irnResponses',
  'legacyVoucherHistory',
  'syncResolutions',
};

const _syncAad = 'aangan-sync|4';
const _maxSyncBytes = 5 * 1024 * 1024;

class SyncPairing {
  const SyncPairing({
    required this.uri,
    required this.secret,
    required this.hostDeviceId,
  });
  final Uri uri;
  final String secret;
  final String hostDeviceId;

  String toCode() => jsonEncode({
    'version': 4,
    'url': uri.toString(),
    'secret': secret,
    'hostDeviceId': hostDeviceId,
  });

  static SyncPairing fromCode(String code) {
    final value = jsonDecode(code) as Map<String, dynamic>;
    if (value['version'] != 4) {
      throw const FormatException(
        'Update both Aangan apps and create a new pairing code.',
      );
    }
    final uri = Uri.parse('${value['url'] ?? ''}');
    final secret = '${value['secret'] ?? ''}';
    final hostDeviceId = '${value['hostDeviceId'] ?? ''}';
    if (uri.scheme != 'http' ||
        uri.host.isEmpty ||
        uri.port < 1 ||
        uri.path != '/v2/sync' ||
        base64Decode(secret).length != 32 ||
        hostDeviceId.isEmpty) {
      throw const FormatException('The device pairing code is incomplete.');
    }
    return SyncPairing(uri: uri, secret: secret, hostDeviceId: hostDeviceId);
  }
}

class LocalSyncServer {
  LocalSyncServer._(this._server, this._secret, this._read, this._save);
  final HttpServer _server;
  final String _secret;
  final Future<Map<String, dynamic>> Function() _read;
  final Future<void> Function(Map<String, dynamic>) _save;
  bool _closed = false;

  int get port => _server.port;
  String get secret => _secret;

  static Future<LocalSyncServer> start({
    required Future<Map<String, dynamic>> Function() read,
    required Future<void> Function(Map<String, dynamic>) save,
    int port = 0,
    String? secret,
    InternetAddress? address,
  }) async {
    final server = await HttpServer.bind(
      address ?? InternetAddress.anyIPv4,
      port,
    );
    final encodedSecret = secret ?? base64Encode(randomBytes(32));
    try {
      if (base64Decode(encodedSecret).length != 32) {
        throw const FormatException('The sync server secret is invalid.');
      }
    } on FormatException {
      await server.close(force: true);
      rethrow;
    }
    final service = LocalSyncServer._(server, encodedSecret, read, save);
    server.listen(service._handle);
    return service;
  }

  Future<SyncPairing> pairing() async {
    if (_closed) throw StateError('The sync server is stopped.');
    final deviceId = '${(await _read())['syncDeviceId'] ?? ''}';
    final interfaces = await NetworkInterface.list(
      type: InternetAddressType.IPv4,
      includeLoopback: false,
    );
    final addresses = interfaces
        .expand((interface) => interface.addresses)
        .where((address) => !address.isLoopback && address.address.isNotEmpty)
        .toList();
    if (addresses.isEmpty) {
      throw const SocketException(
        'No local Wi-Fi or Ethernet address was found.',
      );
    }
    return SyncPairing(
      uri: Uri(
        scheme: 'http',
        host: addresses.first.address,
        port: port,
        path: '/v2/sync',
      ),
      secret: _secret,
      hostDeviceId: deviceId,
    );
  }

  Future<void> _handle(HttpRequest request) async {
    if (request.method != 'POST' || request.uri.path != '/v2/sync') {
      request.response.statusCode = HttpStatus.notFound;
      await request.response.close();
      return;
    }
    try {
      final body = await _readLimited(request);
      if (!verifySyncRequestSignature(
        _secret,
        body,
        request.headers.value('x-aangan-signature') ?? '',
      )) {
        request.response.statusCode = HttpStatus.unauthorized;
        await request.response.close();
        return;
      }
      final decoded = decryptSyncPacket(jsonDecode(body), _secret);
      final cursor = _readCursor(decoded['cursor']);
      final incoming = (decoded['events'] as List? ?? const [])
          .map((event) => Map<String, dynamic>.from(event as Map))
          .toList();
      if (incoming.length > 10000) {
        throw const FormatException('Too many sync events in one request.');
      }
      if (incoming.isNotEmpty) {
        final merged = mergeSyncEvents(
          source: await _read(),
          incoming: incoming,
        );
        await _save(merged.data);
      }
      final current = await _read();
      final response = encryptSyncPacket({
        'deviceId': current['syncDeviceId'] ?? '',
        'vector': syncCursor(current),
        'events': syncEventsAfter(current, cursor, maxBytes: 1024 * 1024),
      }, _secret);
      request.response.headers.contentType = ContentType.json;
      request.response.write(jsonEncode(response));
      await request.response.close();
    } on FormatException {
      request.response.statusCode = HttpStatus.badRequest;
      await request.response.close();
    } catch (_) {
      request.response.statusCode = HttpStatus.internalServerError;
      await request.response.close();
    }
  }

  Future<void> close() async {
    _closed = true;
    await _server.close(force: true);
  }
}

class SyncTransferResult {
  const SyncTransferResult({
    required this.data,
    required this.sent,
    required this.received,
    required this.conflicts,
  });
  final Map<String, dynamic> data;
  final int sent;
  final int received;
  final int conflicts;
}

Future<SyncTransferResult> synchronizeWithPair({
  required SyncPairing pairing,
  required Map<String, dynamic> localData,
  required Future<void> Function(Map<String, dynamic>) save,
}) async {
  if ('${localData['syncDeviceId'] ?? ''}' == pairing.hostDeviceId) {
    throw const FormatException(
      'Both workspaces have the same device ID. Start from a separate workspace on the other device before pairing.',
    );
  }
  var working = localData;
  var sentCount = 0;
  var receivedCount = 0;
  var conflictCount = 0;
  final client = HttpClient()..connectionTimeout = const Duration(seconds: 10);
  try {
    for (var round = 0; round < 1000; round++) {
      final priorVector =
          (working['syncPeerVectors'] as Map? ??
          const {})[pairing.hostDeviceId];
      final outgoing = syncEventsAfter(
        working,
        _readCursor(priorVector),
        maxBytes: 1024 * 1024,
      );
      final request = encryptSyncPacket({
        'cursor': syncCursor(working),
        'events': outgoing,
      }, pairing.secret);
      final body = jsonEncode(request);
      final post = await client.postUrl(pairing.uri);
      post.headers.contentType = ContentType.json;
      post.headers.set(
        'x-aangan-signature',
        syncRequestSignature(pairing.secret, body),
      );
      post.write(body);
      final response = await post.close();
      if (response.statusCode == HttpStatus.unauthorized) {
        throw const FormatException('The device pairing code was rejected.');
      }
      if (response.statusCode != HttpStatus.ok) {
        throw HttpException('Sync server returned ${response.statusCode}.');
      }
      final envelope = jsonDecode(await utf8.decoder.bind(response).join());
      final decoded = decryptSyncPacket(envelope, pairing.secret);
      final remoteDevice = '${decoded['deviceId'] ?? ''}';
      if (remoteDevice != pairing.hostDeviceId) {
        throw const FormatException(
          'The paired device identity does not match.',
        );
      }
      final incoming = (decoded['events'] as List? ?? const [])
          .map((event) => Map<String, dynamic>.from(event as Map))
          .toList();
      final merged = mergeSyncEvents(source: working, incoming: incoming);
      merged.data.putIfAbsent('syncPeerVectors', () => <String, dynamic>{});
      (merged.data['syncPeerVectors'] as Map)[pairing.hostDeviceId] =
          _readCursor(decoded['vector']);
      sentCount += outgoing.length;
      receivedCount += incoming.length;
      conflictCount += merged.conflicts;
      working = merged.data;
      await save(working);
      if (outgoing.isEmpty && incoming.isEmpty) {
        return SyncTransferResult(
          data: working,
          sent: sentCount,
          received: receivedCount,
          conflicts: conflictCount,
        );
      }
    }
    throw const FormatException(
      'The sync backlog is too large for one session. Try again to continue.',
    );
  } finally {
    client.close(force: true);
  }
}

/// Applies a sync result to the latest local snapshot, retaining local edits
/// that may have been committed while the network transfer was in progress.
Map<String, dynamic> mergeSyncSnapshotWithCurrent({
  required Map<String, dynamic> current,
  required Map<String, dynamic> snapshot,
}) {
  final incomingEvents = (snapshot['syncEvents'] as List? ?? const [])
      .whereType<Map>()
      .map((event) => Map<String, dynamic>.from(event))
      .toList();
  final merged = mergeSyncEvents(
    source: current,
    incoming: incomingEvents,
  ).data;
  final vectors = <String, Map<String, int>>{};
  for (final source in [
    current['syncPeerVectors'],
    snapshot['syncPeerVectors'],
  ]) {
    if (source is! Map) continue;
    for (final entry in source.entries) {
      final cursor = _readCursor(entry.value);
      final target = vectors.putIfAbsent('${entry.key}', () => <String, int>{});
      for (final device in {...target.keys, ...cursor.keys}) {
        target[device] = (target[device] ?? 0) > (cursor[device] ?? 0)
            ? target[device]!
            : cursor[device] ?? 0;
      }
    }
  }
  merged['syncPeerVectors'] = vectors;
  merged['syncSequence'] = max(
    _asInt(current['syncSequence']),
    _asInt(snapshot['syncSequence']),
  );
  if ('${merged['syncDeviceId'] ?? ''}'.isEmpty &&
      '${snapshot['syncDeviceId'] ?? ''}'.isNotEmpty) {
    merged['syncDeviceId'] = snapshot['syncDeviceId'];
  }
  return merged;
}

/// Produces append-only, per-record events for changes between two snapshots.
/// Keep the resulting event log in the encrypted workspace file.
Map<String, dynamic> appendSyncChanges({
  required Map<String, dynamic> before,
  required Map<String, dynamic> after,
  required String deviceId,
  required DateTime changedAt,
}) {
  final events = <Map<String, dynamic>>[];
  var sequence = _asInt(after['syncSequence']);
  final cursor = syncCursor(after);
  final versions = (after['syncVersions'] as Map? ?? <String, dynamic>{});
  final tombstones = (after['syncTombstones'] as Map? ?? <String, dynamic>{});
  for (final collection in syncEntityCollections) {
    final previous = _indexed(_syncRecords(before, collection));
    final current = _indexed(_syncRecords(after, collection));
    final ids = {...previous.keys, ...current.keys}.toList()..sort();
    for (final id in ids) {
      final oldValue = previous[id];
      final newValue = current[id];
      if (_same(oldValue, newValue)) continue;
      sequence++;
      events.add({
        'id': '$deviceId:$sequence',
        'deviceId': deviceId,
        'sequence': sequence,
        'timestamp': changedAt.toUtc().toIso8601String(),
        'context': Map<String, int>.from(cursor),
        'collection': collection,
        'entityId': id,
        'operation': newValue == null ? 'delete' : 'upsert',
        'payload': ?newValue,
      });
      cursor[deviceId] = sequence;
      final version = {
        'deviceId': deviceId,
        'sequence': sequence,
        'timestamp': changedAt.toUtc().toIso8601String(),
        'context': Map<String, int>.from(cursor),
      };
      final recordKey = '$collection:$id';
      if (newValue == null) {
        versions.remove(recordKey);
        tombstones[recordKey] = version;
      } else {
        versions[recordKey] = version;
        tombstones.remove(recordKey);
      }
    }
  }
  after['syncDeviceId'] = deviceId;
  after['syncSequence'] = sequence;
  final log = (after['syncEvents'] as List? ?? <dynamic>[]);
  final known = log.map((event) => '${(event as Map)['id']}').toSet();
  for (final event in events) {
    if (known.add('${event['id']}')) log.add(event);
  }
  after['syncEvents'] = log;
  after['syncVersions'] = versions;
  after['syncTombstones'] = tombstones;
  return after;
}

class SyncMergeResult {
  const SyncMergeResult(
    this.data,
    this.applied,
    this.duplicates,
    this.conflicts,
  );
  final Map<String, dynamic> data;
  final int applied;
  final int duplicates;
  final int conflicts;
}

/// Merges remote events idempotently. Master records use deterministic
/// last-writer ordering; conflicting immutable business records are preserved
/// in a conflict queue instead of being silently overwritten.
SyncMergeResult mergeSyncEvents({
  required Map<String, dynamic> source,
  required List<Map<String, dynamic>> incoming,
}) {
  final data = (jsonDecode(jsonEncode(source)) as Map).cast<String, dynamic>();
  final events = (data['syncEvents'] as List? ?? <dynamic>[]);
  final existingEvents = <String, Map>{
    for (final event in events.whereType<Map>()) '${event['id']}': event,
  };
  final known = existingEvents.keys.toSet();
  final versions = (data['syncVersions'] as Map? ?? const {}).map(
    (key, value) => MapEntry('$key', Map<String, dynamic>.from(value as Map)),
  );
  final tombstones = (data['syncTombstones'] as Map? ?? const {}).map(
    (key, value) => MapEntry('$key', Map<String, dynamic>.from(value as Map)),
  );
  final conflicts = (data['syncConflicts'] as List? ?? <dynamic>[]);
  var applied = 0;
  var duplicates = 0;
  var conflictCount = 0;
  final ordered = [...incoming]..sort(_compareEvents);
  for (final event in ordered) {
    final id = '${event['id'] ?? ''}';
    final collection = '${event['collection'] ?? ''}';
    final entityId = '${event['entityId'] ?? ''}';
    final device = '${event['deviceId'] ?? ''}';
    final operation = '${event['operation'] ?? ''}';
    final sequence = _asInt(event['sequence']);
    final timestamp = '${event['timestamp'] ?? ''}';
    if (id.isEmpty ||
        device.isEmpty ||
        sequence < 1 ||
        DateTime.tryParse(timestamp) == null ||
        !syncEntityCollections.contains(collection) ||
        entityId.isEmpty ||
        (collection == 'businessProfile' &&
            (entityId != 'business-profile' || operation == 'delete')) ||
        (operation != 'upsert' && operation != 'delete') ||
        (operation == 'upsert' &&
            (event['payload'] is! Map ||
                '${(event['payload'] as Map)['id'] ?? ''}' != entityId))) {
      throw const FormatException(
        'The sync package contains an invalid event.',
      );
    }
    if (known.contains(id)) {
      if (!_same(existingEvents[id], event)) {
        throw const FormatException(
          'A sync event ID was reused with different contents.',
        );
      }
      duplicates++;
      continue;
    }
    known.add(id);
    final recordKey = '$collection:$entityId';
    final candidateVersion = {
      'deviceId': device,
      'sequence': sequence,
      'timestamp': DateTime.parse(timestamp).toUtc().toIso8601String(),
      'context': (event['context'] as Map? ?? const {}).map(
        (key, value) => MapEntry('$key', _asInt(value)),
      ),
    };
    final local = _find(_syncRecords(data, collection), entityId);
    final localVersion = versions[recordKey] ?? tombstones[recordKey];
    final isDelete = operation == 'delete';

    if (_immutableCollections.contains(collection)) {
      if (isDelete) {
        _recordConflict(
          conflicts,
          event,
          'Immutable records cannot be deleted.',
        );
        conflictCount++;
      } else if (local == null) {
        _upsertSyncRecord(
          data,
          collection,
          Map<String, dynamic>.from(event['payload'] as Map),
        );
        versions[recordKey] = candidateVersion;
        applied++;
        if (collection == 'syncResolutions') {
          _applySyncResolution(
            data,
            event['payload'] as Map,
            versions: versions,
            tombstones: tombstones,
            version: candidateVersion,
          );
        }
      } else if (!_same(local, event['payload'])) {
        _recordConflict(
          conflicts,
          event,
          'Different immutable record has the same ID.',
        );
        conflictCount++;
      } else {
        duplicates++;
      }
      events.add(Map<String, dynamic>.from(event));
      existingEvents[id] = event;
      continue;
    }

    final candidateContext = candidateVersion['context'] as Map<String, int>;
    final localContext = (localVersion?['context'] as Map? ?? const {}).map(
      (key, value) => MapEntry('$key', _asInt(value)),
    );
    final localDevice = '${localVersion?['deviceId'] ?? ''}';
    final localSequence = _asInt(localVersion?['sequence']);
    final localBeforeCandidate =
        localVersion == null ||
        (candidateContext[localDevice] ?? 0) >= localSequence;
    final candidateBeforeLocal =
        localVersion != null && (localContext[device] ?? 0) >= sequence;
    final divergent = isDelete
        ? local != null
        : !_same(local, event['payload']);
    if (localVersion != null &&
        !localBeforeCandidate &&
        !candidateBeforeLocal &&
        divergent) {
      _recordConflict(
        conflicts,
        event,
        'Concurrent edits were merged by timestamp and device ID.',
      );
      conflictCount++;
    }
    final order = localVersion == null
        ? 1
        : localBeforeCandidate && !candidateBeforeLocal
        ? 1
        : candidateBeforeLocal && !localBeforeCandidate
        ? -1
        : _compareVersion(candidateVersion, localVersion);
    if (order == 0 && divergent) {
      _recordConflict(
        conflicts,
        event,
        'Concurrent edits share the same version.',
      );
      conflictCount++;
    }
    if (order > 0) {
      if (isDelete) {
        _deleteSyncRecord(data, collection, entityId);
        tombstones[recordKey] = candidateVersion;
        versions.remove(recordKey);
      } else {
        _upsertSyncRecord(
          data,
          collection,
          Map<String, dynamic>.from(event['payload'] as Map),
        );
        versions[recordKey] = candidateVersion;
        tombstones.remove(recordKey);
      }
      applied++;
    }
    events.add(Map<String, dynamic>.from(event));
    existingEvents[id] = event;
  }
  final creditOperations = (data['journals'] as List? ?? const [])
      .whereType<Map>()
      .where(
        (row) => {
          'returnCreditApplication',
          'returnCreditRefund',
        }.contains(row['sourceType']),
      )
      .toList();
  if (creditOperations.isNotEmpty) {
    if (conflictCount > 0) {
      throw const FormatException(
        'Sync conflicts involving return credits require review before merging.',
      );
    }
    for (final returnId
        in creditOperations.map((row) => '${row['sourceId']}').toSet()) {
      availableReturnCredit(data, returnId);
    }
  }
  data['syncEvents'] = events;
  data['syncVersions'] = versions;
  data['syncTombstones'] = tombstones;
  data['syncConflicts'] = conflicts;
  data['syncSequence'] = _asInt(data['syncSequence']);
  return SyncMergeResult(data, applied, duplicates, conflictCount);
}

List<Map<String, dynamic>> syncEventsAfter(
  Map data,
  Map<String, int> cursors, {
  int? maxBytes,
}) {
  final ordered =
      (data['syncEvents'] as List? ?? const [])
          .whereType<Map>()
          .map((event) => Map<String, dynamic>.from(event))
          .where(
            (event) =>
                _asInt(event['sequence']) >
                (cursors['${event['deviceId']}'] ?? 0),
          )
          .toList()
        ..sort(_compareByDeviceSequence);
  if (maxBytes == null) return ordered;
  final selected = <Map<String, dynamic>>[];
  var totalBytes = 0;
  for (final event in ordered) {
    final eventBytes = utf8.encode(jsonEncode(event)).length + 1;
    if (selected.isNotEmpty && totalBytes + eventBytes > maxBytes) break;
    if (eventBytes > maxBytes) {
      throw const FormatException('A sync event is too large to transfer.');
    }
    selected.add(event);
    totalBytes += eventBytes;
  }
  return selected;
}

Map<String, int> syncCursor(Map data) {
  final result = <String, int>{};
  for (final event
      in (data['syncEvents'] as List? ?? const []).whereType<Map>()) {
    final device = '${event['deviceId']}';
    final sequence = _asInt(event['sequence']);
    if (sequence > (result[device] ?? 0)) result[device] = sequence;
  }
  return result;
}

Map<String, Map> _indexed(dynamic records) {
  final result = <String, Map>{};
  for (final record in (records as List? ?? const []).whereType<Map>()) {
    final id = '${record['id'] ?? ''}';
    if (id.isNotEmpty) result[id] = record;
  }
  return result;
}

Map? _find(dynamic records, String id) {
  for (final record in (records as List? ?? const []).whereType<Map>()) {
    if ('${record['id']}' == id) return record;
  }
  return null;
}

List<Map<String, dynamic>> _syncRecords(
  Map<String, dynamic> data,
  String collection,
) {
  if (collection == 'exchangeRates') {
    return ((data['settings'] as Map?)?['exchangeRates'] as List? ?? const [])
        .whereType<Map>()
        .map((record) => Map<String, dynamic>.from(record))
        .toList();
  }
  if (collection == 'businessProfile') {
    final business = data['business'];
    if (business is! Map || business.isEmpty) return <Map<String, dynamic>>[];
    return [
      {'id': 'business-profile', ...business.cast<String, dynamic>()},
    ];
  }
  return (data[collection] as List? ?? const [])
      .whereType<Map>()
      .map((record) => Map<String, dynamic>.from(record))
      .toList();
}

void _upsertSyncRecord(
  Map<String, dynamic> data,
  String collection,
  Map<String, dynamic> value,
) {
  if (collection == 'exchangeRates') {
    final settings = Map<String, dynamic>.from(
      data['settings'] as Map? ?? const {},
    );
    final rates = (settings['exchangeRates'] as List? ?? <dynamic>[]);
    final index = rates.indexWhere(
      (record) => record is Map && '${record['id']}' == '${value['id']}',
    );
    if (index < 0) {
      rates.add(value);
    } else {
      rates[index] = value;
    }
    settings['exchangeRates'] = rates;
    data['settings'] = settings;
    return;
  }
  if (collection == 'businessProfile') {
    final business = Map<String, dynamic>.from(value)..remove('id');
    data['business'] = business;
    return;
  }
  data.putIfAbsent(collection, () => <dynamic>[]);
  final records = data[collection] as List;
  final index = records.indexWhere(
    (record) => record is Map && '${record['id']}' == '${value['id']}',
  );
  if (index < 0) {
    records.add(value);
  } else {
    records[index] = value;
  }
}

void _deleteSyncRecord(
  Map<String, dynamic> data,
  String collection,
  String entityId,
) {
  if (collection == 'exchangeRates') {
    final settings = data['settings'] as Map?;
    (settings?['exchangeRates'] as List? ?? <dynamic>[]).removeWhere(
      (record) => record is Map && '${record['id']}' == entityId,
    );
    return;
  }
  if (collection == 'businessProfile') {
    data.remove('business');
    return;
  }
  (data[collection] as List? ?? <dynamic>[]).removeWhere(
    (record) => record is Map && '${record['id']}' == entityId,
  );
}

void _applySyncResolution(
  Map<String, dynamic> data,
  Map resolution, {
  required Map<String, Map<String, dynamic>> versions,
  required Map<String, Map<String, dynamic>> tombstones,
  required Map<String, dynamic> version,
}) {
  final collection = '${resolution['collection'] ?? ''}';
  final entityId = '${resolution['entityId'] ?? ''}';
  final operation = '${resolution['operation'] ?? ''}';
  if (!syncEntityCollections.contains(collection) ||
      collection == 'syncResolutions' ||
      entityId.isEmpty ||
      (collection == 'businessProfile' && operation == 'delete') ||
      (operation != 'upsert' && operation != 'delete')) {
    throw const FormatException('A sync conflict resolution is invalid.');
  }
  if (operation == 'delete') {
    _deleteSyncRecord(data, collection, entityId);
    versions.remove('$collection:$entityId');
    tombstones['$collection:$entityId'] = version;
  } else {
    final payload = resolution['payload'];
    if (payload is! Map || '${payload['id'] ?? ''}' != entityId) {
      throw const FormatException('A sync conflict resolution is invalid.');
    }
    _upsertSyncRecord(data, collection, Map<String, dynamic>.from(payload));
    versions['$collection:$entityId'] = version;
    tombstones.remove('$collection:$entityId');
  }
  final conflictId = '${resolution['conflictId'] ?? ''}';
  for (final conflict
      in (data['syncConflicts'] as List? ?? const []).whereType<Map>()) {
    if ('${conflict['id'] ?? ''}' == conflictId) {
      conflict['reviewedAt'] = resolution['resolvedAt'];
      conflict['reviewedBy'] = resolution['resolvedBy'];
      conflict['resolution'] = resolution['choice'];
    }
  }
}

void _recordConflict(List conflicts, Map event, String reason) {
  conflicts.add({
    'id': '${event['id']}',
    'collection': event['collection'],
    'entityId': event['entityId'],
    'deviceId': event['deviceId'],
    'reason': reason,
    'event': event,
  });
}

int _compareEvents(Map<String, dynamic> a, Map<String, dynamic> b) {
  final time = '${a['timestamp']}'.compareTo('${b['timestamp']}');
  if (time != 0) return time;
  final device = '${a['deviceId']}'.compareTo('${b['deviceId']}');
  if (device != 0) return device;
  return _asInt(a['sequence']).compareTo(_asInt(b['sequence']));
}

int _compareVersion(Map<String, dynamic> a, Map<String, dynamic> b) =>
    _compareEvents(a, b);

bool _same(Object? a, Object? b) => jsonEncode(a) == jsonEncode(b);
int _asInt(dynamic value) => value is int ? value : int.tryParse('$value') ?? 0;

int _compareByDeviceSequence(Map<String, dynamic> a, Map<String, dynamic> b) {
  final device = '${a['deviceId']}'.compareTo('${b['deviceId']}');
  if (device != 0) return device;
  return _asInt(a['sequence']).compareTo(_asInt(b['sequence']));
}

Map<String, dynamic> encryptSyncPacket(
  Map<String, dynamic> payload,
  String secret,
) {
  final key = enc.Key(base64Decode(secret));
  final nonce = enc.IV.fromSecureRandom(12);
  final cipher = enc.Encrypter(
    enc.AES(key, mode: enc.AESMode.gcm, padding: null),
  );
  final cleartext = jsonEncode(payload);
  if (utf8.encode(cleartext).length > _maxSyncBytes) {
    throw const FormatException('The sync packet is too large.');
  }
  final encrypted = cipher.encrypt(
    cleartext,
    iv: nonce,
    associatedData: Uint8List.fromList(utf8.encode(_syncAad)),
  );
  return {'version': 4, 'nonce': nonce.base64, 'ciphertext': encrypted.base64};
}

Map<String, dynamic> decryptSyncPacket(dynamic envelope, String secret) {
  if (envelope is! Map || envelope['version'] != 4) {
    throw const FormatException('The sync packet version is invalid.');
  }
  try {
    final cipher = enc.Encrypter(
      enc.AES(
        enc.Key(base64Decode(secret)),
        mode: enc.AESMode.gcm,
        padding: null,
      ),
    );
    final clear = cipher.decrypt64(
      '${envelope['ciphertext']}',
      iv: enc.IV.fromBase64('${envelope['nonce']}'),
      associatedData: Uint8List.fromList(utf8.encode(_syncAad)),
    );
    return (jsonDecode(clear) as Map).cast<String, dynamic>();
  } catch (_) {
    throw const FormatException('The sync packet failed authentication.');
  }
}

/// Authenticates an HTTP request without placing the pairing secret on the
/// network. The body remains AES-GCM encrypted independently.
String syncRequestSignature(String secret, String body) => Hmac(
  sha256,
  base64Decode(secret),
).convert(utf8.encode('aangan-sync-request-v4\n$body')).toString();

bool verifySyncRequestSignature(String secret, String body, String signature) =>
    _constantTimeEquals(syncRequestSignature(secret, body), signature);

Future<String> _readLimited(HttpRequest request) async {
  if ((request.contentLength) > _maxSyncBytes) {
    throw const FormatException('The sync packet is too large.');
  }
  final bytes = BytesBuilder(copy: false);
  await for (final chunk in request) {
    bytes.add(chunk);
    if (bytes.length > _maxSyncBytes) {
      throw const FormatException('The sync packet is too large.');
    }
  }
  return utf8.decode(bytes.takeBytes());
}

Map<String, int> _readCursor(dynamic value) {
  if (value is! Map) return <String, int>{};
  final cursor = <String, int>{};
  for (final entry in value.entries) {
    final sequence = _asInt(entry.value);
    if (sequence < 0) {
      throw const FormatException('A sync cursor cannot be negative.');
    }
    cursor['${entry.key}'] = sequence;
  }
  return cursor;
}

bool _constantTimeEquals(String a, String b) {
  final left = utf8.encode(a);
  final right = utf8.encode(b);
  if (left.length != right.length) return false;
  var difference = 0;
  for (var index = 0; index < left.length; index++) {
    difference |= left[index] ^ right[index];
  }
  return difference == 0;
}
