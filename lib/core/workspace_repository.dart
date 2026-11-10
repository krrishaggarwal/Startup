import 'dart:io';

import 'business_store.dart';

/// Persistence boundary used by the UI and app services. Keeping the encrypted
/// file format behind this interface makes the rest of the app independent of
/// where a workspace is stored and how its snapshots are encrypted.
abstract interface class WorkspaceRepository {
  Directory get directory;

  String? get salt;

  String? get automaticBackupError;

  Future<Map<String, dynamic>> load();

  Future<void> save(Map<String, dynamic> snapshot);

  Future<void> exportBackup(File destination);

  Future<Map<String, dynamic>> readBackup(File source);
}

/// Current file-backed implementation for Installed and Portable workspaces.
class EncryptedWorkspaceRepository implements WorkspaceRepository {
  const EncryptedWorkspaceRepository(this.store);

  final BusinessStore store;

  @override
  Directory get directory => store.directory;

  @override
  String? get salt => store.salt;

  @override
  String? get automaticBackupError => store.automaticBackupError;

  @override
  Future<Map<String, dynamic>> load() => store.load();

  @override
  Future<void> save(Map<String, dynamic> snapshot) => store.save(snapshot);

  @override
  Future<void> exportBackup(File destination) =>
      store.exportBackup(destination);

  @override
  Future<Map<String, dynamic>> readBackup(File source) =>
      store.readBackup(source);
}
