import 'dart:ffi';
import 'dart:io';
import 'dart:typed_data';

import 'package:ffi/ffi.dart';

import 'portable_paths.dart';

const _driveTypeRemovable = 2;
const _driveTypeFixed = 3;
const _busType1394 = 3;
const _busTypeUsb = 7;

const _ioctlVolumeGetVolumeDiskExtents = 0x00560000;
const _ioctlStorageQueryProperty = 0x002D1400;
const _storageDeviceProperty = 0;
const _propertyStandardQuery = 0;

typedef _GetDriveTypeNative = Uint32 Function(Pointer<Utf16> rootPathName);
typedef _GetDriveTypeDart = int Function(Pointer<Utf16> rootPathName);

typedef _CreateFileNative = IntPtr Function(
  Pointer<Utf16> fileName,
  Uint32 desiredAccess,
  Uint32 shareMode,
  Pointer<Void> securityAttributes,
  Uint32 creationDisposition,
  Uint32 flagsAndAttributes,
  IntPtr templateFile,
);
typedef _CreateFileDart = int Function(
  Pointer<Utf16> fileName,
  int desiredAccess,
  int shareMode,
  Pointer<Void> securityAttributes,
  int creationDisposition,
  int flagsAndAttributes,
  int templateFile,
);

typedef _DeviceIoControlNative = Int32 Function(
  IntPtr device,
  Uint32 controlCode,
  Pointer<Void> inputBuffer,
  Uint32 inputBufferSize,
  Pointer<Void> outputBuffer,
  Uint32 outputBufferSize,
  Pointer<Uint32> bytesReturned,
  Pointer<Void> overlapped,
);
typedef _DeviceIoControlDart = int Function(
  int device,
  int controlCode,
  Pointer<Void> inputBuffer,
  int inputBufferSize,
  Pointer<Void> outputBuffer,
  int outputBufferSize,
  Pointer<Uint32> bytesReturned,
  Pointer<Void> overlapped,
);

typedef _CloseHandleNative = Int32 Function(IntPtr handle);
typedef _CloseHandleDart = int Function(int handle);

final DynamicLibrary _kernel32 = DynamicLibrary.open('kernel32.dll');
final _GetDriveTypeDart _getDriveType = _kernel32
    .lookupFunction<_GetDriveTypeNative, _GetDriveTypeDart>('GetDriveTypeW');
final _CreateFileDart _createFile = _kernel32
    .lookupFunction<_CreateFileNative, _CreateFileDart>('CreateFileW');
final _DeviceIoControlDart _deviceIoControl = _kernel32
    .lookupFunction<_DeviceIoControlNative, _DeviceIoControlDart>(
      'DeviceIoControl',
    );
final _CloseHandleDart _closeHandle = _kernel32
    .lookupFunction<_CloseHandleNative, _CloseHandleDart>('CloseHandle');

/// Checks that a Windows workspace directory resolves to removable storage or
/// to a USB/FireWire-connected disk. Unknown and internal fixed disks fail
/// closed. Other platforms retain their existing path handling; this app's
/// external-drive guarantee is specifically for its Windows build.
Future<bool> isExternalWindowsStoragePath(String path) async {
  if (!Platform.isWindows) return true;
  try {
    final volumeRoot = await resolvedVolumeRootForPath(path, isDirectory: true);
    if (volumeRoot == null || !RegExp(r'^[A-Za-z]:$').hasMatch(volumeRoot)) {
      return false;
    }
    final drive = volumeRoot[0].toUpperCase();
    final rootPath = '$drive:\\';
    final nativeRootPath = rootPath.toNativeUtf16();
    late final int driveType;
    try {
      driveType = _getDriveType(nativeRootPath);
    } finally {
      calloc.free(nativeRootPath);
    }
    if (driveType == _driveTypeRemovable) return true;
    if (driveType != _driveTypeFixed) return false;

    final diskNumbers = _diskNumbersForVolume(drive);
    if (diskNumbers.isEmpty) return false;
    final busTypes = <int>[];
    for (final diskNumber in diskNumbers) {
      final busType = _storageBusType(diskNumber);
      if (busType == null) return false;
      busTypes.add(busType);
    }
    return isExternalDriveType(driveType: driveType, storageBusTypes: busTypes);
  } catch (_) {
    // Device queries can fail for disconnected, locked, or inaccessible disks.
    // Portable mode must not write when the backing volume is uncertain.
    return false;
  }
}

/// Pure drive-type rule used by tests and diagnostics.
bool isExternalDriveType({
  required int driveType,
  Iterable<int> storageBusTypes = const [],
}) {
  if (driveType == _driveTypeRemovable) return true;
  if (driveType != _driveTypeFixed) return false;
  final buses = storageBusTypes.toList();
  return buses.isNotEmpty &&
      buses.every((bus) => bus == _busTypeUsb || bus == _busType1394);
}

List<int> _diskNumbersForVolume(String driveLetter) {
  final path = '\\\\.\\$driveLetter:';
  final nativePath = path.toNativeUtf16();
  late final int volume;
  try {
    volume = _createFile(nativePath, 0, 0x1 | 0x2, nullptr, 3, 0, 0);
  } finally {
    calloc.free(nativePath);
  }
  if (volume == -1) return const [];

  final output = calloc<Uint8>(8192);
  final returned = calloc<Uint32>();
  try {
    final ok = _deviceIoControl(
      volume,
      _ioctlVolumeGetVolumeDiskExtents,
      nullptr,
      0,
      output.cast<Void>(),
      8192,
      returned,
      nullptr,
    );
    if (ok == 0 || returned.value < 4) return const [];
    final count = output.cast<Uint32>().value;
    final firstExtent = sizeOf<IntPtr>() >= 8 ? 8 : 4;
    final extentStride = sizeOf<IntPtr>() >= 8 ? 24 : 20;
    if (count == 0 ||
        count > 256 ||
        returned.value < firstExtent + count * extentStride) {
      return const [];
    }
    return List<int>.generate(
      count,
      (index) =>
          (output + firstExtent + index * extentStride).cast<Uint32>().value,
      growable: false,
    );
  } finally {
    calloc.free(output);
    calloc.free(returned);
    _closeHandle(volume);
  }
}

int? _storageBusType(int diskNumber) {
  final path = '\\\\.\\PhysicalDrive$diskNumber';
  final nativePath = path.toNativeUtf16();
  late final int physicalDisk;
  try {
    physicalDisk = _createFile(nativePath, 0, 0x1 | 0x2, nullptr, 3, 0, 0);
  } finally {
    calloc.free(nativePath);
  }
  if (physicalDisk == -1) return null;

  final query = calloc<Uint8>(8);
  final output = calloc<Uint8>(256);
  final returned = calloc<Uint32>();
  try {
    query.cast<Uint32>().value = _storageDeviceProperty;
    (query + 4).cast<Uint32>().value = _propertyStandardQuery;
    final ok = _deviceIoControl(
      physicalDisk,
      _ioctlStorageQueryProperty,
      query.cast<Void>(),
      8,
      output.cast<Void>(),
      256,
      returned,
      nullptr,
    );
    if (ok == 0 || returned.value < 32) return null;
    return ByteData.sublistView(output.asTypedList(256))
        .getUint32(28, Endian.little);
  } finally {
    calloc.free(query);
    calloc.free(output);
    calloc.free(returned);
    _closeHandle(physicalDisk);
  }
}
