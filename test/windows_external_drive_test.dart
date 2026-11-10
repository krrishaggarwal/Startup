import 'package:flutter_test/flutter_test.dart';
import 'package:startup_app/core/windows_external_drive.dart';

void main() {
  group('Portable external-drive classification', () {
    test('accepts removable Windows volumes', () {
      expect(isExternalDriveType(driveType: 2), isTrue);
    });

    test('accepts a fixed volume backed only by USB storage', () {
      expect(isExternalDriveType(driveType: 3, storageBusTypes: [7]), isTrue);
    });

    test('accepts a fixed volume backed only by FireWire storage', () {
      expect(isExternalDriveType(driveType: 3, storageBusTypes: [3]), isTrue);
    });

    test('rejects internal, unknown, and mixed fixed volumes', () {
      expect(isExternalDriveType(driveType: 3, storageBusTypes: [11]), isFalse);
      expect(isExternalDriveType(driveType: 3), isFalse);
      expect(
        isExternalDriveType(driveType: 3, storageBusTypes: [7, 11]),
        isFalse,
      );
      expect(isExternalDriveType(driveType: 0, storageBusTypes: [7]), isFalse);
    });
  });
}
