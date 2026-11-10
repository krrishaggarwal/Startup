import 'package:flutter_riverpod/flutter_riverpod.dart';

import 'workspace_repository.dart';

/// Encrypted workspace access is injected rather than constructed by pages.
final activeWorkspaceRepositoryProvider =
    NotifierProvider<ActiveWorkspaceRepository, WorkspaceRepository?>(
      ActiveWorkspaceRepository.new,
    );

class ActiveWorkspaceRepository extends Notifier<WorkspaceRepository?> {
  @override
  WorkspaceRepository? build() => null;

  void replace(WorkspaceRepository? repository) => state = repository;
}

/// The unlocked business snapshot is application state. Replacing it after an
/// authenticated save notifies the views that are watching this provider.
final workspaceDataProvider =
    NotifierProvider<WorkspaceDataController, Map<String, dynamic>>(
      WorkspaceDataController.new,
    );

class WorkspaceDataController extends Notifier<Map<String, dynamic>> {
  @override
  Map<String, dynamic> build() => <String, dynamic>{};

  void replace(Map<String, dynamic> snapshot) =>
      state = Map<String, dynamic>.from(snapshot);
}
