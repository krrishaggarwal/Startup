import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:startup_app/core/security.dart';

void check(bool condition, String message) {
  if (!condition) throw StateError(message);
}

Future<void> main() async {
  final rfcVector = derivePasswordKey(
    'password',
    Uint8List.fromList(utf8.encode('salt')),
    iterations: 1,
  ).bytes;
  final rfcVectorHex = rfcVector
      .map((byte) => byte.toRadixString(16).padLeft(2, '0'))
      .join();
  check(
    rfcVectorHex ==
        '120fb6cffcf8b32c43e7225256c4f837a86548c92ccc35480805987cb70be17b',
    'PBKDF2 did not match the RFC 8018 SHA-256 test vector.',
  );
  final secondRfcVector = derivePasswordKey(
    'password',
    Uint8List.fromList(utf8.encode('salt')),
    iterations: 2,
  ).bytes;
  final secondRfcVectorHex = secondRfcVector
      .map((byte) => byte.toRadixString(16).padLeft(2, '0'))
      .join();
  check(
    secondRfcVectorHex ==
        'ae4d0c95af6b46d32d0adff928f06dd02a303f8ef3c251dfd6e2d85a95474c43',
    'PBKDF2 did not match the two-iteration RFC 8018 SHA-256 test vector.',
  );

  final passwordSalt = Uint8List.fromList(List<int>.generate(16, (i) => i));
  final legacyHash = hashUserPassword(
    'workspace login test',
    passwordSalt,
    iterations: legacyPasswordIterations,
  );
  check(
    verifyUserPassword(
      'workspace login test',
      base64Encode(passwordSalt),
      legacyHash,
      iterations: userPasswordIterations(legacyPasswordIterations),
    ),
    'A pre-upgrade login hash could not be verified.',
  );
  final upgradedUser = upgradeUserPasswordHash({
    'id': 'legacy-user',
    'salt': base64Encode(passwordSalt),
    'passwordHash': legacyHash,
  }, 'workspace login test');
  check(
    upgradedUser['passwordIterations'] == passwordIterations &&
        verifyUserPassword(
          'workspace login test',
          '${upgradedUser['salt']}',
          '${upgradedUser['passwordHash']}',
          iterations: userPasswordIterations(
            upgradedUser['passwordIterations'],
          ),
        ),
    'Legacy credentials were not upgraded to the current hash work factor.',
  );
  final currentHash = hashUserPassword('workspace login test', passwordSalt);
  check(
    verifyUserPassword(
      'workspace login test',
      base64Encode(passwordSalt),
      currentHash,
      iterations: userPasswordIterations(passwordIterations),
    ),
    'The strengthened login hash could not be verified.',
  );

  final limiter = LoginAttemptLimiter();
  final start = DateTime.utc(2026, 1, 1);

  for (var attempt = 0; attempt < 4; attempt++) {
    check(
      limiter.recordFailure(start) == Duration.zero,
      'Login was blocked before the configured failure threshold.',
    );
  }
  final firstLockout = limiter.recordFailure(start);
  check(
    firstLockout == const Duration(seconds: 30),
    'The fifth failed attempt did not start a 30-second lockout.',
  );
  check(
    limiter.remaining(start.add(const Duration(seconds: 1))) ==
        const Duration(seconds: 29),
    'The remaining lockout time was not calculated correctly.',
  );
  final restoredLimiter = LoginAttemptLimiter()
    ..restore(limiter.toJson(), start.add(const Duration(seconds: 1)));
  check(
    restoredLimiter.remaining(start.add(const Duration(seconds: 1))) ==
        const Duration(seconds: 29),
    'A persisted lockout did not survive restoring the limiter state.',
  );
  check(
    limiter.recordFailure(start.add(const Duration(seconds: 1))) ==
        const Duration(seconds: 29),
    'An attempt during lockout changed the remaining lockout duration.',
  );

  final afterFirst = start.add(firstLockout);
  for (var attempt = 0; attempt < 4; attempt++) {
    limiter.recordFailure(afterFirst);
  }
  check(
    limiter.recordFailure(afterFirst) == const Duration(seconds: 60),
    'Repeated lockouts did not increase to 60 seconds.',
  );

  limiter.reset();
  check(
    limiter.remaining(afterFirst) == Duration.zero,
    'A successful login reset did not clear the active lockout.',
  );
  check(
    limiter.recordFailure(afterFirst) == Duration.zero,
    'A successful login reset did not clear the failure count.',
  );
  final failuresBeforeLockout = LoginAttemptLimiter();
  for (var attempt = 0; attempt < 4; attempt++) {
    failuresBeforeLockout.recordFailure(start);
  }
  final restoredFailures = LoginAttemptLimiter()
    ..restore(failuresBeforeLockout.toJson(), start);
  check(
    restoredFailures.recordFailure(start) == const Duration(seconds: 30),
    'Failed attempts did not persist before the lockout threshold.',
  );

  final tamperedLockout = LoginAttemptLimiter()
    ..restore({
      'failures': 0,
      'lockoutLevel': 1,
      'lockedUntil': DateTime.utc(2099).toIso8601String(),
    }, start);
  check(
    tamperedLockout.remaining(start) == const Duration(minutes: 15),
    'An imported lockout timestamp was not capped at the configured maximum.',
  );

  final portableDirectory = await Directory.current.createTemp(
    'aangan-portable-login-attempts-',
  );
  try {
    final portableStore = PortableLoginAttemptStore(portableDirectory);
    final portableLimiter = LoginAttemptLimiter();
    for (var attempt = 0; attempt < 4; attempt++) {
      portableLimiter.recordFailure(start);
    }
    await portableStore.write(portableLimiter.toJson());
    final savedState = await portableStore.read();
    check(savedState != null, 'Portable backoff state was not saved.');
    final restoredPortable = LoginAttemptLimiter()..restore(savedState!, start);
    check(
      restoredPortable.recordFailure(start) == const Duration(seconds: 30),
      'Portable failed attempts did not survive a process restart.',
    );
    final portableLockout = LoginAttemptLimiter();
    for (var attempt = 0; attempt < 5; attempt++) {
      portableLockout.recordFailure(start);
    }
    await portableStore.write(portableLockout.toJson());
    final afterRestart = LoginAttemptLimiter()
      ..restore(
        (await portableStore.read())!,
        start.add(const Duration(seconds: 5)),
      );
    check(
      afterRestart.remaining(start.add(const Duration(seconds: 5))) ==
          const Duration(seconds: 25),
      'A Portable lockout deadline did not survive a process restart.',
    );
    await portableStore.clear();
    check(
      await portableStore.read() == null,
      'A successful sign-in did not clear Portable backoff state.',
    );
    check(
      (await portableDirectory.list().toList()).isEmpty,
      'Portable backoff temporary files were left behind.',
    );
  } finally {
    await portableDirectory.delete(recursive: true);
  }
  print('Login attempt limiter verified.');
}
