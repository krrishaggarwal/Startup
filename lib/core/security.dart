import 'dart:convert';
import 'dart:ffi';
import 'dart:io';
import 'dart:math';
import 'dart:typed_data';

import 'package:encrypt/encrypt.dart' as enc;
import 'package:ffi/ffi.dart';
import 'package:pointycastle/export.dart';

const legacyPasswordIterations = 120000;
const passwordIterations = 600000;

/// Stores only Portable-mode sign-in backoff metadata beside the encrypted
/// workspace. The caller must validate that [directory] is on the selected
/// external drive before reading or writing it.
class PortableLoginAttemptStore {
  const PortableLoginAttemptStore(this.directory);

  static const fileName = '.aangan-login-attempts.json';
  static const _formatVersion = 1;

  final Directory directory;

  File get _file => File('${directory.path}${Platform.pathSeparator}$fileName');

  Future<Map<String, dynamic>?> read() async {
    final file = _file;
    final type = await FileSystemEntity.type(file.path, followLinks: false);
    if (type != FileSystemEntityType.file) return null;
    if (await file.length() > 4096) return null;
    try {
      final decoded = jsonDecode(await file.readAsString());
      if (decoded is! Map || decoded['formatVersion'] != _formatVersion) {
        return null;
      }
      return decoded.cast<String, dynamic>();
    } on FormatException {
      return null;
    }
  }

  Future<void> write(Map<String, dynamic> state) async {
    if (!await directory.exists()) {
      throw FileSystemException(
        'The Portable workspace folder is unavailable.',
        directory.path,
      );
    }
    final target = _file;
    _requireRegularFileOrMissing(
      await FileSystemEntity.type(target.path, followLinks: false),
      target.path,
    );
    final suffix = base64UrlEncode(randomBytes(12)).replaceAll('=', '');
    final temp = File(
      '${directory.path}${Platform.pathSeparator}.aangan-login-attempts-$suffix.tmp',
    );
    final serializableState = <String, dynamic>{
      'formatVersion': _formatVersion,
      'failures': state['failures'] is int ? state['failures'] : 0,
      'lockoutLevel': state['lockoutLevel'] is int ? state['lockoutLevel'] : 0,
      if (state['lockedUntil'] is String &&
          (state['lockedUntil'] as String).isNotEmpty)
        'lockedUntil': state['lockedUntil'],
    };
    try {
      await temp.create(exclusive: true);
      final handle = await temp.open(mode: FileMode.writeOnly);
      try {
        await handle.writeString(jsonEncode(serializableState));
        await handle.flush();
      } finally {
        await handle.close();
      }
      _requireRegularFileOrMissing(
        await FileSystemEntity.type(target.path, followLinks: false),
        target.path,
      );
      await _replacePortableAttemptFile(temp, target);
    } finally {
      if (await FileSystemEntity.type(temp.path, followLinks: false) ==
          FileSystemEntityType.file) {
        await temp.delete();
      }
    }
  }

  Future<void> clear() async {
    final file = _file;
    final type = await FileSystemEntity.type(file.path, followLinks: false);
    if (type == FileSystemEntityType.file) {
      await file.delete();
    } else if (type == FileSystemEntityType.link) {
      // Remove only the link itself. Never follow it to its target.
      await Link(file.path).delete();
    }
  }

  void _requireRegularFileOrMissing(FileSystemEntityType type, String path) {
    if (type != FileSystemEntityType.notFound &&
        type != FileSystemEntityType.file) {
      throw FileSystemException(
        'Portable sign-in state must be a regular file.',
        path,
      );
    }
  }

  Future<void> _replacePortableAttemptFile(File temp, File target) async {
    if (!Platform.isWindows) {
      await temp.rename(target.path);
      return;
    }
    final kernel32 = DynamicLibrary.open('kernel32.dll');
    final moveFile = kernel32
        .lookupFunction<_MoveFileExNative, _MoveFileExDart>('MoveFileExW');
    final getLastError = kernel32
        .lookupFunction<_GetLastErrorNative, _GetLastErrorDart>('GetLastError');
    final source = temp.path.toNativeUtf16(allocator: calloc);
    final destination = target.path.toNativeUtf16(allocator: calloc);
    try {
      // MOVEFILE_REPLACE_EXISTING | MOVEFILE_WRITE_THROUGH. The temp file is
      // created in the same directory, so replacement stays on the same drive.
      if (moveFile(source, destination, 0x1 | 0x8) == 0) {
        final error = getLastError();
        throw FileSystemException(
          'Could not update Portable sign-in protection (Windows error $error).',
          target.path,
        );
      }
    } finally {
      calloc.free(destination);
      calloc.free(source);
    }
  }
}

typedef _MoveFileExNative = Int32 Function(
  Pointer<Utf16> existingFileName,
  Pointer<Utf16> newFileName,
  Uint32 flags,
);
typedef _MoveFileExDart = int Function(
  Pointer<Utf16> existingFileName,
  Pointer<Utf16> newFileName,
  int flags,
);
typedef _GetLastErrorNative = Uint32 Function();
typedef _GetLastErrorDart = int Function();

/// Adds a short, escalating delay after repeated workspace login failures.
/// Portable mode persists the small backoff state on its selected drive.
class LoginAttemptLimiter {
  LoginAttemptLimiter({
    this.maxFailures = 5,
    this.initialLockout = const Duration(seconds: 30),
    this.maxLockout = const Duration(minutes: 15),
  }) : assert(maxFailures > 0),
       assert(initialLockout > Duration.zero),
       assert(maxLockout >= initialLockout);

  final int maxFailures;
  final Duration initialLockout;
  final Duration maxLockout;

  int _failures = 0;
  int _lockoutLevel = 0;
  DateTime? _lockedUntil;

  Duration remaining(DateTime now) {
    final until = _lockedUntil;
    if (until == null || !now.isBefore(until)) return Duration.zero;
    return until.difference(now);
  }

  Map<String, dynamic> toJson() => {
    'failures': _failures,
    'lockoutLevel': _lockoutLevel,
    if (_lockedUntil != null)
      'lockedUntil': _lockedUntil!.toUtc().toIso8601String(),
  };

  void restore(Map<String, dynamic> saved, DateTime now) {
    final failures = saved['failures'];
    final level = saved['lockoutLevel'];
    _failures = failures is int
        ? failures.clamp(0, maxFailures - 1).toInt()
        : 0;
    _lockoutLevel = level is int ? level.clamp(0, 32).toInt() : 0;
    final until = DateTime.tryParse('${saved['lockedUntil'] ?? ''}')?.toUtc();
    final utcNow = now.toUtc();
    final maximumUntil = utcNow.add(maxLockout);
    _lockedUntil = until != null && until.isAfter(utcNow)
        ? (until.isAfter(maximumUntil) ? maximumUntil : until)
        : null;
  }

  Duration recordFailure(DateTime now) {
    final wait = remaining(now);
    if (wait > Duration.zero) return wait;
    _failures++;
    if (_failures < maxFailures) return Duration.zero;

    _failures = 0;
    var duration = initialLockout;
    for (var level = 0; level < _lockoutLevel; level++) {
      if (duration >= maxLockout) break;
      final doubled = Duration(microseconds: duration.inMicroseconds * 2);
      duration = doubled > maxLockout ? maxLockout : doubled;
    }
    if (duration > maxLockout) duration = maxLockout;
    if (duration < maxLockout) _lockoutLevel++;
    _lockedUntil = now.add(duration);
    return duration;
  }

  void reset() {
    _failures = 0;
    _lockoutLevel = 0;
    _lockedUntil = null;
  }
}

Uint8List randomBytes(int length) {
  final random = Random.secure();
  return Uint8List.fromList(
    List<int>.generate(length, (_) => random.nextInt(256)),
  );
}

enc.Key derivePasswordKey(
  String password,
  Uint8List salt, {
  int iterations = legacyPasswordIterations,
}) {
  if (iterations <= 0) {
    throw ArgumentError.value(iterations, 'iterations', 'Must be positive.');
  }
  if (Platform.isWindows) {
    return enc.Key(
      _windowsPbkdf2Sha256(password, salt, iterations: iterations),
    );
  }
  final derivator = PBKDF2KeyDerivator(HMac(SHA256Digest(), 64))
    ..init(Pbkdf2Parameters(salt, iterations, 32));
  return enc.Key(derivator.process(Uint8List.fromList(utf8.encode(password))));
}

typedef _BCryptOpenNative = Int32 Function(
  Pointer<Pointer<Void>> algorithm,
  Pointer<Uint16> algorithmId,
  Pointer<Uint16> implementation,
  Uint32 flags,
);
typedef _BCryptOpenDart = int Function(
  Pointer<Pointer<Void>> algorithm,
  Pointer<Uint16> algorithmId,
  Pointer<Uint16> implementation,
  int flags,
);
typedef _BCryptPbkdfNative = Int32 Function(
  Pointer<Void> algorithm,
  Pointer<Uint8> password,
  Uint32 passwordLength,
  Pointer<Uint8> salt,
  Uint32 saltLength,
  Uint64 iterations,
  Pointer<Uint8> derivedKey,
  Uint32 derivedKeyLength,
  Uint32 flags,
);
typedef _BCryptPbkdfDart = int Function(
  Pointer<Void> algorithm,
  Pointer<Uint8> password,
  int passwordLength,
  Pointer<Uint8> salt,
  int saltLength,
  int iterations,
  Pointer<Uint8> derivedKey,
  int derivedKeyLength,
  int flags,
);
typedef _BCryptCloseNative = Int32 Function(
  Pointer<Void> algorithm,
  Uint32 flags,
);
typedef _BCryptCloseDart = int Function(Pointer<Void> algorithm, int flags);

Uint8List _windowsPbkdf2Sha256(
  String password,
  Uint8List salt, {
  required int iterations,
}) {
  final bcrypt = DynamicLibrary.open('bcrypt.dll');
  final open = bcrypt.lookupFunction<_BCryptOpenNative, _BCryptOpenDart>(
    'BCryptOpenAlgorithmProvider',
  );
  final derive = bcrypt.lookupFunction<_BCryptPbkdfNative, _BCryptPbkdfDart>(
    'BCryptDeriveKeyPBKDF2',
  );
  final close = bcrypt.lookupFunction<_BCryptCloseNative, _BCryptCloseDart>(
    'BCryptCloseAlgorithmProvider',
  );
  final passwordBytes = Uint8List.fromList(utf8.encode(password));
  final algorithm = calloc<Pointer<Void>>();
  final algorithmId = 'SHA256'.toNativeUtf16(allocator: calloc);
  final passwordPointer = calloc<Uint8>(max(1, passwordBytes.length));
  final saltPointer = calloc<Uint8>(max(1, salt.length));
  final output = calloc<Uint8>(32);
  if (passwordBytes.isNotEmpty) {
    passwordPointer.asTypedList(passwordBytes.length).setAll(0, passwordBytes);
  }
  if (salt.isNotEmpty) saltPointer.asTypedList(salt.length).setAll(0, salt);
  try {
    final openStatus = open(algorithm, algorithmId.cast<Uint16>(), nullptr, 8);
    if (openStatus != 0) {
      throw StateError(
        'Windows CNG could not open SHA-256 (0x${openStatus.toRadixString(16)}).',
      );
    }
    final status = derive(
      algorithm.value,
      passwordPointer,
      passwordBytes.length,
      saltPointer,
      salt.length,
      iterations,
      output,
      32,
      0,
    );
    if (status != 0) {
      throw StateError(
        'Windows CNG PBKDF2 failed (0x${status.toRadixString(16)}).',
      );
    }
    return Uint8List.fromList(output.asTypedList(32));
  } finally {
    if (algorithm.value != nullptr) close(algorithm.value, 0);
    if (passwordBytes.isNotEmpty) {
      passwordBytes.fillRange(0, passwordBytes.length, 0);
    }
    passwordPointer
        .asTypedList(max(1, passwordBytes.length))
        .fillRange(0, max(1, passwordBytes.length), 0);
    output.asTypedList(32).fillRange(0, 32, 0);
    calloc.free(output);
    calloc.free(saltPointer);
    calloc.free(passwordPointer);
    calloc.free(algorithmId);
    calloc.free(algorithm);
  }
}

String hashUserPassword(
  String password,
  Uint8List salt, {
  int iterations = passwordIterations,
}) => base64Encode(
  derivePasswordKey(password, salt, iterations: iterations).bytes,
);

int userPasswordIterations(dynamic stored) =>
    int.tryParse('$stored') == passwordIterations
    ? passwordIterations
    : legacyPasswordIterations;

Map<String, dynamic> upgradeUserPasswordHash(
  Map<String, dynamic> user,
  String password,
) {
  if (userPasswordIterations(user['passwordIterations']) ==
      passwordIterations) {
    return Map<String, dynamic>.from(user);
  }
  final salt = randomBytes(16);
  return {
    ...user,
    'salt': base64Encode(salt),
    'passwordHash': hashUserPassword(password, salt),
    'passwordIterations': passwordIterations,
  };
}

bool verifyUserPassword(
  String password,
  String salt,
  String expected, {
  int iterations = passwordIterations,
}) {
  try {
    final actual = hashUserPassword(
      password,
      Uint8List.fromList(base64Decode(salt)),
      iterations: iterations,
    );
    final left = utf8.encode(actual);
    final right = utf8.encode(expected);
    if (left.length != right.length) return false;
    var difference = 0;
    for (var i = 0; i < left.length; i++) {
      difference |= left[i] ^ right[i];
    }
    return difference == 0;
  } catch (_) {
    return false;
  }
}
