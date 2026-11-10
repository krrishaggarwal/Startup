import 'dart:io';

import 'package:startup_app/core/windows_external_drive.dart';

Future<void> main(List<String> args) async {
  if (args.length > 1) {
    throw ArgumentError(
      'Usage: dart tool/verify_windows_external_drive.dart [folder-path]',
    );
  }
  if (!Platform.isWindows) {
    throw UnsupportedError('This check is for Windows storage volumes.');
  }
  final path = args.isEmpty ? Directory.current.path : args.single;
  final recognized = await isExternalWindowsStoragePath(path);
  stdout.writeln(
    '${recognized ? 'External drive recognized' : 'Portable mode would reject this volume'}: $path',
  );
}
