import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:crypto/crypto.dart';
import 'package:encrypt/encrypt.dart' as enc;

import 'security.dart';
import 'portable_paths.dart';

/// Authenticated, encrypted file storage for an Aangan workspace.
/// Older single-file workspaces remain readable and are sharded on next save.
class BusinessStore {
  BusinessStore(
    this.directory,
    this.key, {
    this.salt,
    this.legacyKey,
    this.kdfIterations = legacyPasswordIterations,
  }) : _requiresFullShardRewrite = legacyKey != null;

  final Directory directory;
  final enc.Key key;
  final String? salt;
  final enc.Key? legacyKey;
  final int kdfIterations;
  bool _requiresFullShardRewrite;
  String? automaticBackupError;
  Future<void> _saveQueue = Future<void>.value();
  static const _version = 3;
  static const _legacyVersion = 2;
  static final _aad = Uint8List.fromList(utf8.encode('aangan-business|3'));
  static final _legacyAad = Uint8List.fromList(
    utf8.encode('aangan-business|2'),
  );
  static const _shardedCollections = <String>[
    'sales',
    'purchases',
    'orders',
    'payments',
    'interestCharges',
    'interestLedgerCharges',
    'expenses',
    'returns',
    'stockMovements',
    'journals',
    'audit',
    'syncEvents',
    'gst2bRecords',
    'legacyVoucherHistory',
    'bankStatementRows',
    'ewayBills',
    'irnResponses',
    'ecommerceOperatorSupplies',
    'scenarioVouchers',
  ];

  enc.Encrypter get _gcm =>
      enc.Encrypter(enc.AES(key, mode: enc.AESMode.gcm, padding: null));
  File get file =>
      File('${directory.path}${Platform.pathSeparator}business.enc');
  File get tempFile => File('${file.path}.tmp');
  File get backupFile => File('${file.path}.bak');
  List<File> get recentBackups =>
      List<File>.generate(4, (i) => File('${file.path}.bak.${i + 1}'));

  /// Removes only files and directories owned by this workspace store.
  /// Exports and user-selected backups outside the workspace are left alone.
  static Future<void> deleteWorkspaceFiles(Directory directory) async {
    final manifests = <String>[
      'business.enc',
      'business.enc.tmp',
      'business.enc.bak',
      'business.enc.bak.1',
      'business.enc.bak.2',
      'business.enc.bak.3',
      'business.enc.bak.4',
      'business.enc.recover',
    ];
    for (final name in manifests) {
      final file = File('${directory.path}${Platform.pathSeparator}$name');
      if (await file.exists()) await file.delete();
    }
    final shards = Directory(
      '${directory.path}${Platform.pathSeparator}shards',
    );
    if (await shards.exists()) await shards.delete(recursive: true);
  }

  static Future<BusinessStore> openPortable(
    Directory directory,
    String password,
  ) async {
    final file = File('${directory.path}${Platform.pathSeparator}business.enc');
    final candidates = [
      file,
      File('${file.path}.tmp'),
      File('${file.path}.bak'),
      ...List<File>.generate(
        4,
        (index) => File('${file.path}.bak.${index + 1}'),
      ),
    ];
    Object? lastError;
    for (final candidate in candidates) {
      if (!await candidate.exists()) continue;
      try {
        final raw = await candidate.readAsString();
        final box = jsonDecode(raw) as Map<String, dynamic>;
        late final BusinessStore store;
        if (box['version'] == 2 || box['version'] == _version) {
          final salt = box['salt'] as String?;
          if (salt == null) {
            throw const FormatException('The encryption header is incomplete.');
          }
          final storedIterations = box['kdfIterations'] == null
              ? legacyPasswordIterations
              : int.tryParse('${box['kdfIterations']}');
          if (storedIterations != legacyPasswordIterations &&
              storedIterations != passwordIterations) {
            throw const FormatException(
              'The portable workspace uses an unsupported key derivation setting.',
            );
          }
          final oldKey = derivePasswordKey(
            password,
            base64Decode(salt),
            iterations: storedIterations!,
          );
          final needsUpgrade = storedIterations < passwordIterations;
          store = BusinessStore(
            directory,
            needsUpgrade
                ? derivePasswordKey(
                    password,
                    base64Decode(salt),
                    iterations: passwordIterations,
                  )
                : oldKey,
            salt: salt,
            legacyKey: needsUpgrade ? oldKey : null,
            kdfIterations: passwordIterations,
          );
          store._decode(raw);
          return store;
        } else {
          // Legacy portable files used SHA-256(password) without a salt.
          final oldKey = enc.Key(
            Uint8List.fromList(
              sha256.convert(utf8.encode('aangan-portable:$password')).bytes,
            ),
          );
          final newSalt = randomBytes(16);
          final newSaltBase64 = base64Encode(newSalt);
          store = BusinessStore(
            directory,
            derivePasswordKey(
              password,
              newSalt,
              iterations: passwordIterations,
            ),
            salt: newSaltBase64,
            legacyKey: oldKey,
            kdfIterations: passwordIterations,
          );
          store._decode(raw, keyOverride: oldKey);
          return store;
        }
      } catch (error) {
        lastError = error;
      }
    }
    if (lastError != null) {
      throw const FormatException(
        'Could not unlock this workspace. Check the password or restore a valid copy.',
      );
    }
    throw const FormatException('Workspace file not found.');
  }

  Future<Map<String, dynamic>> load() async {
    await directory.create(recursive: true);
    final candidates = [file, tempFile, backupFile, ...recentBackups];
    Object? lastError;
    for (final candidate in candidates) {
      if (!await candidate.exists()) continue;
      try {
        final raw = await candidate.readAsString();
        final data = await _expandStored(_decode(raw), directory);
        if (candidate.path != file.path) {
          final recovery = File('${file.path}.recover');
          await recovery.writeAsString(raw, flush: true);
          if (await file.exists()) await file.delete();
          await recovery.rename(file.path);
        }
        return data;
      } catch (error) {
        lastError = error;
      }
    }
    if (lastError != null) {
      throw const FormatException(
        'Business data could not be authenticated. Check the password or restore a backup.',
      );
    }
    return _emptyData();
  }

  Future<void> save(Map<String, dynamic> data) async {
    final snapshot = (jsonDecode(jsonEncode(data)) as Map)
        .cast<String, dynamic>();
    final previous = _saveQueue;
    final release = Completer<void>();
    _saveQueue = release.future;
    await previous;
    try {
      await _saveSnapshot(snapshot);
    } finally {
      release.complete();
    }
  }

  String _shardDigest(List<dynamic> values) =>
      sha256.convert(utf8.encode(jsonEncode(values))).toString();

  Future<Map<String, Map<String, dynamic>>> _currentShardReferences() async {
    if (!await file.exists()) return {};
    try {
      final stored = _decode(await file.readAsString());
      if (stored['_aanganStorageVersion'] != 3) return {};
      final snapshot = '${stored['snapshot'] ?? ''}';
      if (!RegExp(r'^[A-Za-z0-9_-]{12,64}$').hasMatch(snapshot)) return {};
      final references = <String, Map<String, dynamic>>{};
      for (final raw in (stored['shards'] as List? ?? const [])) {
        if (raw is! Map) continue;
        final entry = raw.cast<String, dynamic>();
        final collection = '${entry['collection'] ?? ''}';
        final period = '${entry['period'] ?? ''}';
        final filename = '${entry['file'] ?? ''}';
        final shardSnapshot = '${entry['snapshot'] ?? snapshot}';
        final contentDigest = '${entry['contentDigest'] ?? ''}';
        final cipherHash = '${entry['cipherHash'] ?? ''}';
        if (!_shardedCollections.contains(collection) ||
            !RegExp(r'^(?:\d{4}-\d{2}|undated)$').hasMatch(period) ||
            !RegExp(r'^[A-Za-z0-9_-]+\.enc$').hasMatch(filename) ||
            !RegExp(r'^[A-Za-z0-9_-]{12,64}$').hasMatch(shardSnapshot) ||
            entry['count'] is! int ||
            !RegExp(r'^[0-9a-f]{64}$').hasMatch(contentDigest) ||
            !RegExp(r'^[0-9a-f]{64}$').hasMatch(cipherHash) ||
            references.containsKey('$collection|$period')) {
          continue;
        }
        references['$collection|$period'] = {
          ...entry,
          'snapshot': shardSnapshot,
          'file': filename,
          'contentDigest': contentDigest,
          'cipherHash': cipherHash,
        };
      }
      return references;
    } catch (_) {
      return {};
    }
  }

  Future<void> _saveSnapshot(Map<String, dynamic> data) async {
    await directory.create(recursive: true);
    final snapshot = base64Url.encode(randomBytes(18)).replaceAll('=', '');
    final shardDirectory = Directory(
      '${directory.path}${Platform.pathSeparator}shards${Platform.pathSeparator}$snapshot',
    );
    final core = Map<String, dynamic>.from(data);
    final shards = <Map<String, dynamic>>[];
    final previousShards = await _currentShardReferences();
    for (final collection in _shardedCollections) {
      final values = (data[collection] as List? ?? const []).toList();
      core[collection] = <dynamic>[];
      final groups = <String, List<dynamic>>{};
      for (var index = 0; index < values.length; index++) {
        final value = values[index];
        groups.putIfAbsent(_periodFor(collection, value), () => []).add({
          'index': index,
          'value': value,
        });
      }
      for (final entry in groups.entries) {
        final filename = '${collection}_${entry.key}.enc';
        final contentDigest = _shardDigest(entry.value);
        final previous = previousShards['$collection|${entry.key}'];
        if (!_requiresFullShardRewrite &&
            previous != null &&
            previous['count'] == entry.value.length &&
            previous['contentDigest'] == contentDigest) {
          final previousSnapshot = '${previous['snapshot']}';
          final previousFilename = '${previous['file']}';
          final previousFile = File(
            '${directory.path}${Platform.pathSeparator}shards${Platform.pathSeparator}$previousSnapshot${Platform.pathSeparator}$previousFilename',
          );
          try {
            if (await previousFile.exists()) {
              final priorCiphertext = await previousFile.readAsString();
              final priorHash = sha256
                  .convert(utf8.encode(priorCiphertext))
                  .toString();
              if (priorHash == previous['cipherHash']) {
                shards.add({
                  ...previous,
                  'collection': collection,
                  'period': entry.key,
                  'count': entry.value.length,
                  'contentDigest': contentDigest,
                });
                continue;
              }
            }
          } catch (_) {
            // Recreate a shard that cannot be read or no longer matches its
            // authenticated manifest hash.
          }
        }
        final target = File(
          '${shardDirectory.path}${Platform.pathSeparator}$filename',
        );
        final cipherHash = await _writeEncryptedShard(
          target,
          entry.value,
          snapshot: snapshot,
          collection: collection,
          period: entry.key,
        );
        shards.add({
          'collection': collection,
          'period': entry.key,
          'file': filename,
          'snapshot': snapshot,
          'count': entry.value.length,
          'contentDigest': contentDigest,
          'cipherHash': cipherHash,
        });
      }
    }
    final storageDocument = <String, dynamic>{
      '_aanganStorageVersion': 3,
      'snapshot': snapshot,
      'data': core,
      'shards': shards,
    };
    final payload = _encode(storageDocument);
    await tempFile.writeAsString(payload, flush: true);
    // The manifest, every new shard, and every reused shard hash are verified
    // before committing. Reused shard contents were authenticated on load.
    final staged = _decode(await tempFile.readAsString());
    final expectedCore = Map<String, dynamic>.from(data);
    for (final collection in _shardedCollections) {
      expectedCore[collection] = <dynamic>[];
    }
    if (staged['_aanganStorageVersion'] != 3 ||
        staged['snapshot'] != snapshot ||
        jsonEncode(staged['data']) != jsonEncode(expectedCore) ||
        jsonEncode(staged['shards']) != jsonEncode(shards)) {
      throw const FormatException(
        'The staged workspace snapshot did not verify.',
      );
    }

    if (await file.exists()) {
      for (var index = recentBackups.length - 1; index >= 0; index--) {
        final source = index == 0 ? backupFile : recentBackups[index - 1];
        final destination = recentBackups[index];
        if (await destination.exists()) await destination.delete();
        if (await source.exists()) await source.rename(destination.path);
      }
      await file.rename(backupFile.path);
    }
    try {
      await tempFile.rename(file.path);
      _requiresFullShardRewrite = false;
      try {
        await _collectUnreferencedShards();
      } catch (_) {
        // Cleanup is best-effort; committed manifests and shards stay valid.
      }
    } catch (_) {
      if (!await file.exists() && await backupFile.exists()) {
        await backupFile.rename(file.path);
      }
      rethrow;
    }
    await _writeAutomaticBackup(data);
  }

  Future<void> _writeAutomaticBackup(Map<String, dynamic> data) async {
    automaticBackupError = null;
    final settings = data['settings'];
    final path = settings is Map
        ? '${settings['automaticBackupPath'] ?? ''}'.trim()
        : '';
    if (path.isEmpty) return;
    try {
      final destinationDirectory = Directory(path);
      if (salt != null &&
          !await isOnSameResolvedVolume(
            directory,
            destinationDirectory.path,
            destinationIsDirectory: true,
          )) {
        throw const FormatException(
          'Portable automatic backups must stay on the workspace drive.',
        );
      }
      await destinationDirectory.create(recursive: true);
      final stamp = DateTime.now().toUtc().microsecondsSinceEpoch;
      final destination = File(
        '${destinationDirectory.path}${Platform.pathSeparator}business-auto-$stamp.enc',
      );
      await exportBackup(destination);
      final versions = <File>[];
      await for (final entity in destinationDirectory.list(
        followLinks: false,
      )) {
        if (entity is File &&
            RegExp(r'^business-auto-\d+\.enc$')
                .hasMatch(entity.uri.pathSegments.last)) {
          versions.add(entity);
        }
      }
      int createdAt(File file) => int.parse(
        RegExp(r'^business-auto-(\d+)\.enc$')
            .firstMatch(file.uri.pathSegments.last)!
            .group(1)!,
      );
      versions.sort((a, b) => createdAt(b).compareTo(createdAt(a)));
      for (final obsolete in versions.skip(5)) {
        await obsolete.delete();
      }
    } catch (error) {
      automaticBackupError = '$error';
    }
  }

  /// Copies a self-contained encrypted backup file to a user-selected path.
  /// This format can be moved independently of the local sharded workspace.
  Future<void> exportBackup(File destination) async {
    final data = await load();
    await destination.parent.create(recursive: true);
    final staged = File('${destination.path}.tmp');
    await staged.writeAsString(
      _encode(data, version: _legacyVersion),
      flush: true,
    );
    final verified = _decode(await staged.readAsString());
    if (jsonEncode(verified) != jsonEncode(data)) {
      throw const FormatException('The encrypted backup did not verify.');
    }
    if (await destination.exists()) await destination.delete();
    await staged.rename(destination.path);
  }

  /// Verifies a selected encrypted backup before atomically replacing the live
  /// workspace. A full backup is independent of local monthly shard files.
  Future<Map<String, dynamic>> readBackup(File source) async {
    if (!await source.exists()) {
      throw const FormatException('The selected backup file was not found.');
    }
    final raw = await source.readAsString();
    return _expandStored(_decode(raw), source.parent);
  }

  Future<Map<String, dynamic>> restoreFromBackup(File source) async {
    final restored = await readBackup(source);
    await save(restored);
    return restored;
  }

  Map<String, dynamic> _decode(String raw, {enc.Key? keyOverride}) {
    final box = jsonDecode(raw) as Map<String, dynamic>;
    if (box['version'] == 2 || box['version'] == _version) {
      if (salt != null && box['salt'] != salt) {
        throw const FormatException('The portable key salt does not match.');
      }
      final nonce = enc.IV.fromBase64(box['nonce'] as String);
      Map<String, dynamic> decodeWith(enc.Key selectedKey) => (jsonDecode(
        enc.Encrypter(
          enc.AES(selectedKey, mode: enc.AESMode.gcm, padding: null),
        ).decrypt64(
          box['ciphertext'] as String,
          iv: nonce,
          associatedData: box['version'] == 2 ? _legacyAad : _aad,
        ),
      ) as Map).cast<String, dynamic>();
      try {
        return decodeWith(keyOverride ?? key);
      } catch (_) {
        if (keyOverride != null || legacyKey == null) rethrow;
        return decodeWith(legacyKey!);
      }
    }
    if (box['iv'] != null && box['data'] != null) {
      final legacy = enc.Encrypter(
        enc.AES(keyOverride ?? legacyKey ?? key, mode: enc.AESMode.cbc),
      );
      final clear = legacy.decrypt64(
        box['data'] as String,
        iv: enc.IV.fromBase64(box['iv'] as String),
      );
      return (jsonDecode(clear) as Map).cast<String, dynamic>();
    }
    throw const FormatException('Unsupported encrypted file format.');
  }

  String _encode(Map<String, dynamic> value, {int version = _version}) {
    final nonce = enc.IV.fromSecureRandom(12);
    final encrypted =
        enc.Encrypter(enc.AES(key, mode: enc.AESMode.gcm, padding: null))
            .encrypt(
              jsonEncode(value),
              iv: nonce,
              associatedData: version == 2 ? _legacyAad : _aad,
            );
    return jsonEncode({
      'version': version,
      if (salt != null) 'salt': salt,
      if (salt != null) 'kdfIterations': kdfIterations,
      'nonce': nonce.base64,
      'ciphertext': encrypted.base64,
    });
  }

  Uint8List _shardAad(String snapshot, String collection, String period) =>
      Uint8List.fromList(
        utf8.encode('aangan-shard|1|$snapshot|$collection|$period'),
      );

  Future<String> _writeEncryptedShard(
    File target,
    List<dynamic> values, {
    required String snapshot,
    required String collection,
    required String period,
  }) async {
    await target.parent.create(recursive: true);
    final temporary = File('${target.path}.tmp');
    final nonce = enc.IV.fromSecureRandom(12);
    final encrypted = _gcm.encrypt(
      jsonEncode(values),
      iv: nonce,
      associatedData: _shardAad(snapshot, collection, period),
    );
    final payload = jsonEncode({
      'version': 1,
      'snapshot': snapshot,
      'collection': collection,
      'period': period,
      'nonce': nonce.base64,
      'ciphertext': encrypted.base64,
    });
    await temporary.writeAsString(payload, flush: true);
    final staged = await temporary.readAsString();
    _decodeShard(
      staged,
      snapshot: snapshot,
      collection: collection,
      period: period,
      expectedCount: values.length,
    );
    final cipherHash = sha256.convert(utf8.encode(staged)).toString();
    await temporary.rename(target.path);
    return cipherHash;
  }

  List<dynamic> _decodeShard(
    String raw, {
    required String snapshot,
    required String collection,
    required String period,
    required int expectedCount,
  }) {
    final box = jsonDecode(raw) as Map<String, dynamic>;
    if (box['version'] != 1 ||
        box['snapshot'] != snapshot ||
        box['collection'] != collection ||
        box['period'] != period) {
      throw const FormatException('A data shard has an invalid header.');
    }
    List<dynamic> decodeWith(enc.Key selectedKey) {
      final clear =
          enc.Encrypter(
            enc.AES(selectedKey, mode: enc.AESMode.gcm, padding: null),
          ).decrypt64(
            box['ciphertext'] as String,
            iv: enc.IV.fromBase64(box['nonce'] as String),
            associatedData: _shardAad(snapshot, collection, period),
          );
      final values = (jsonDecode(clear) as List).toList();
      if (values.length != expectedCount) {
        throw const FormatException('A data shard is incomplete.');
      }
      return values;
    }

    try {
      return decodeWith(key);
    } catch (_) {
      final oldKey = legacyKey;
      if (oldKey == null) rethrow;
      return decodeWith(oldKey);
    }
  }

  Future<Map<String, dynamic>> _expandStored(
    Map<String, dynamic> stored,
    Directory sourceDirectory,
  ) async {
    if (stored['_aanganStorageVersion'] != 3) return stored;
    final snapshot = '${stored['snapshot'] ?? ''}';
    if (!RegExp(r'^[A-Za-z0-9_-]{12,64}$').hasMatch(snapshot)) {
      throw const FormatException(
        'The encrypted workspace manifest is invalid.',
      );
    }
    final result = (stored['data'] as Map).cast<String, dynamic>();
    final seen = <String>{};
    final indexedValues = <String, List<MapEntry<int, dynamic>>>{};
    for (final rawEntry in (stored['shards'] as List? ?? const [])) {
      final entry = (rawEntry as Map).cast<String, dynamic>();
      final collection = '${entry['collection'] ?? ''}';
      final period = '${entry['period'] ?? ''}';
      final filename = '${entry['file'] ?? ''}';
      final shardSnapshot = '${entry['snapshot'] ?? snapshot}';
      final count = entry['count'];
      if (!_shardedCollections.contains(collection) ||
          !RegExp(r'^(?:\d{4}-\d{2}|undated)$').hasMatch(period) ||
          !RegExp(r'^[A-Za-z0-9_-]+\.enc$').hasMatch(filename) ||
          !RegExp(r'^[A-Za-z0-9_-]{12,64}$').hasMatch(shardSnapshot) ||
          count is! int ||
          count < 0 ||
          !seen.add('$collection|$period')) {
        throw const FormatException(
          'The encrypted workspace manifest is invalid.',
        );
      }
      final shard = File(
        '${sourceDirectory.path}${Platform.pathSeparator}shards${Platform.pathSeparator}$shardSnapshot${Platform.pathSeparator}$filename',
      );
      if (!await shard.exists()) {
        throw const FormatException(
          'A required encrypted data shard is missing.',
        );
      }
      final rawShard = await shard.readAsString();
      final cipherHash = entry['cipherHash'];
      if (cipherHash != null &&
          sha256.convert(utf8.encode(rawShard)).toString() != cipherHash) {
        throw const FormatException('A data shard failed its manifest hash.');
      }
      final decoded = _decodeShard(
        rawShard,
        snapshot: shardSnapshot,
        collection: collection,
        period: period,
        expectedCount: count,
      );
      final contentDigest = entry['contentDigest'];
      if (contentDigest != null && _shardDigest(decoded) != contentDigest) {
        throw const FormatException('A data shard has changed contents.');
      }
      final ordered = indexedValues.putIfAbsent(collection, () => []);
      for (final rawRecord in decoded) {
        if (rawRecord is! Map || rawRecord['index'] is! int) {
          throw const FormatException(
            'A data shard contains an invalid record.',
          );
        }
        ordered.add(MapEntry(rawRecord['index'] as int, rawRecord['value']));
      }
    }
    for (final collection in _shardedCollections) {
      final ordered = indexedValues[collection] ?? <MapEntry<int, dynamic>>[];
      ordered.sort((a, b) => a.key.compareTo(b.key));
      for (var index = 0; index < ordered.length; index++) {
        if (ordered[index].key != index) {
          throw const FormatException(
            'The encrypted workspace has a missing record.',
          );
        }
      }
      result[collection] = ordered.map((entry) => entry.value).toList();
    }
    return result;
  }

  String _periodFor(String collection, dynamic value) {
    if (value is! Map) return 'undated';
    final dateValue = collection == 'syncEvents'
        ? value['timestamp']
        : (value['date'] ??
              value['supplyDate'] ??
              value['documentDate'] ??
              value['at'] ??
              value['createdAt'] ??
              value['importedAt']);
    final date = DateTime.tryParse('${dateValue ?? ''}');
    if (date == null) return 'undated';
    return '${date.year.toString().padLeft(4, '0')}-${date.month.toString().padLeft(2, '0')}';
  }

  Future<void> _collectUnreferencedShards() async {
    final shardRoot = Directory(
      '${directory.path}${Platform.pathSeparator}shards',
    );
    if (!await shardRoot.exists()) return;
    final referenced = <String>{};
    for (final manifest in [file, tempFile, backupFile, ...recentBackups]) {
      if (!await manifest.exists()) continue;
      try {
        final decoded = _decode(await manifest.readAsString());
        if (decoded['_aanganStorageVersion'] == 3) {
          final snapshot = '${decoded['snapshot']}';
          for (final rawEntry in (decoded['shards'] as List? ?? const [])) {
            final entry = (rawEntry as Map).cast<String, dynamic>();
            final filename = '${entry['file']}';
            final shardSnapshot = '${entry['snapshot'] ?? snapshot}';
            referenced.add('$shardSnapshot${Platform.pathSeparator}$filename');
          }
        }
      } catch (_) {
        // A corrupt historical copy is not considered a valid shard reference.
      }
    }
    await for (final entity in shardRoot.list()) {
      if (entity is! Directory) continue;
      await for (final shard in entity.list()) {
        if (shard is File) {
          final snapshot = entity.uri.pathSegments.lastWhere(
            (segment) => segment.isNotEmpty,
          );
          final filename = shard.uri.pathSegments.lastWhere(
            (segment) => segment.isNotEmpty,
          );
          final relative = '$snapshot${Platform.pathSeparator}$filename';
          if (!referenced.contains(relative)) await shard.delete();
        }
      }
      final remaining = await entity.list().toList();
      if (remaining.isEmpty) await entity.delete();
    }
  }

  static Map<String, dynamic> _emptyData() => {
    'business': <String, dynamic>{},
    'users': <dynamic>[],
    'products': <dynamic>[],
    'contacts': <dynamic>[],
    'sales': <dynamic>[],
    'purchases': <dynamic>[],
    'orders': <dynamic>[],
    'expenses': <dynamic>[],
    'payments': <dynamic>[],
    'audit': <dynamic>[],
    'syncEvents': <dynamic>[],
    'gst2bRecords': <dynamic>[],
    'ewayBills': <dynamic>[],
    'irnResponses': <dynamic>[],
    'ecommerceOperatorSupplies': <dynamic>[],
    'bankStatementRows': <dynamic>[],
    'syncVersions': <String, dynamic>{},
    'syncTombstones': <String, dynamic>{},
    'syncConflicts': <dynamic>[],
    'syncSequence': 0,
  };
}
