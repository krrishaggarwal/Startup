import 'dart:io';

/// Compares resolved Windows volume roots, following directory links so a
/// Portable-mode export cannot use a junction to redirect data to the host.
Future<bool> isOnSameResolvedVolume(
  Directory workspace,
  String destinationPath, {
  bool destinationIsDirectory = false,
}) async {
  final workspaceRoot = await resolvedVolumeRootForPath(
    workspace.path,
    isDirectory: true,
  );
  final destinationRoot = await resolvedVolumeRootForPath(
    destinationPath,
    isDirectory: destinationIsDirectory,
  );
  return workspaceRoot != null && workspaceRoot == destinationRoot;
}

/// Returns true only when both paths resolve to known, different Windows
/// volumes. An unresolved destination is never considered safe for Portable
/// mode because it might be redirected to the host computer.
Future<bool> isOnDifferentResolvedVolume(
  Directory reference,
  String destinationPath, {
  bool destinationIsDirectory = false,
}) async {
  final referenceRoot = await resolvedVolumeRootForPath(
    reference.path,
    isDirectory: true,
  );
  final destinationRoot = await resolvedVolumeRootForPath(
    destinationPath,
    isDirectory: destinationIsDirectory,
  );
  return haveDifferentResolvedVolumes(referenceRoot, destinationRoot);
}

/// Pure path-root comparison, also used by tests and diagnostics.
bool haveDifferentResolvedVolumes(String? firstRoot, String? secondRoot) =>
    firstRoot != null &&
    secondRoot != null &&
    firstRoot.toLowerCase() != secondRoot.toLowerCase();

/// Portable workspaces must not share the Windows volume used for app data.
/// If either location cannot be resolved, fail closed so an uncertain path is
/// never treated as safely external.
Future<bool> isPortableWorkspaceOnHostVolume({
  required String workspacePath,
  required String hostAppDataPath,
}) async {
  final workspaceRoot = await resolvedVolumeRootForPath(
    workspacePath,
    isDirectory: true,
  );
  final hostRoot = await resolvedVolumeRootForPath(
    hostAppDataPath,
    isDirectory: true,
  );
  return workspaceRoot == null || hostRoot == null || workspaceRoot == hostRoot;
}

/// Resolves an existing destination, or its nearest existing ancestor when
/// the final file/folder has not been created yet.
Future<String?> resolvedVolumeRootForPath(
  String path, {
  bool isDirectory = false,
}) async {
  final FileSystemEntity target = isDirectory ? Directory(path) : File(path);
  if (await target.exists()) {
    return windowsVolumeRoot(await target.resolveSymbolicLinks());
  }
  var ancestor = isDirectory ? Directory(path) : File(path).parent;
  while (!await ancestor.exists()) {
    final parent = ancestor.parent;
    if (parent.path == ancestor.path) return null;
    ancestor = parent;
  }
  return windowsVolumeRoot(await ancestor.resolveSymbolicLinks());
}

/// Returns the normalized drive letter or UNC share root of a Windows path.
String? windowsVolumeRoot(String path) {
  final normalized = path.replaceAll('/', '\\');
  final unc = RegExp(r'^\\\\([^\\]+)\\([^\\]+)').firstMatch(normalized);
  if (unc != null) {
    return '\\\\${unc.group(1)}\\${unc.group(2)}'.toLowerCase();
  }
  return RegExp(r'^([A-Za-z]:)\\')
      .firstMatch(normalized)
      ?.group(1)
      ?.toLowerCase();
}
