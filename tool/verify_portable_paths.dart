import 'dart:io';

import 'package:startup_app/core/portable_paths.dart';

void check(bool condition, String message) {
  if (!condition) throw StateError(message);
}

Future<void> main() async {
  check(
    windowsVolumeRoot(r'E:\Aangan\data') == 'e:',
    'A drive-letter workspace did not resolve its volume.',
  );
  check(
    windowsVolumeRoot(r'\\server\share\Aangan') == r'\\server\share',
    'A network workspace did not resolve its share root.',
  );
  check(
    windowsVolumeRoot(r'\relative\Aangan') == null,
    'A relative path was treated as a portable volume.',
  );
  check(
    haveDifferentResolvedVolumes('c:', 'e:'),
    'A removable-volume backup target was not recognized as separate from the host.',
  );
  check(
    haveDifferentResolvedVolumes(r'\\server\backup', 'e:'),
    'A network-share backup target was not recognized as separate from the host.',
  );
  check(
    !haveDifferentResolvedVolumes('c:', 'C:'),
    'Volume comparison must ignore drive-letter casing.',
  );
  check(
    !haveDifferentResolvedVolumes('c:', null),
    'An unresolved destination must fail closed.',
  );

  final temp = await Directory.systemTemp.createTemp('aangan-portable-paths-');
  try {
    final workspace = '${temp.path}${Platform.pathSeparator}external';
    final hostAppData = '${temp.path}${Platform.pathSeparator}app-data';
    check(
      await isPortableWorkspaceOnHostVolume(
        workspacePath: workspace,
        hostAppDataPath: hostAppData,
      ),
      'A not-yet-created Portable workspace on the host volume was accepted.',
    );
    check(
      await isOnSameResolvedVolume(Directory(workspace), hostAppData),
      'A not-yet-created output path did not resolve through its existing ancestor.',
    );
    check(
      !await isOnDifferentResolvedVolume(
        Directory(hostAppData),
        workspace,
        destinationIsDirectory: true,
      ),
      'A workspace on the host volume was treated as an external backup drive.',
    );
  } finally {
    await temp.delete(recursive: true);
  }
  stdout.writeln('Portable workspace volume safety checks passed.');
}
