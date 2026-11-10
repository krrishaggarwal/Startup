import 'dart:io';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:startup_app/core/app_providers.dart';
import 'package:startup_app/core/domain_repositories.dart';
import 'package:startup_app/core/workspace_repository.dart';

class _MemoryWorkspaceRepository implements WorkspaceRepository {
  Map<String, dynamic> snapshot = <String, dynamic>{};

  @override
  Directory get directory => Directory.current;

  @override
  String? get salt => null;

  @override
  String? get automaticBackupError => null;

  @override
  Future<Map<String, dynamic>> load() async => snapshot;

  @override
  Future<void> save(Map<String, dynamic> value) async {
    snapshot = value;
  }

  @override
  Future<void> exportBackup(File destination) async {}

  @override
  Future<Map<String, dynamic>> readBackup(File source) async => snapshot;
}

void main() {
  test('workspace state is injected and notifies Riverpod listeners', () {
    final container = ProviderContainer();
    addTearDown(container.dispose);
    final changes = <Map<String, dynamic>>[];
    final subscription = container.listen(
      workspaceDataProvider,
      (previous, next) => changes.add(next),
    );
    addTearDown(subscription.close);

    expect(container.read(workspaceDataProvider), isEmpty);
    container.read(workspaceDataProvider.notifier).replace({
      'business': {'name': 'Aangan'},
    });

    expect(container.read(workspaceDataProvider)['business'], {
      'name': 'Aangan',
    });
    expect(changes, hasLength(1));
  });

  test('active workspace storage can be replaced through its interface', () {
    final container = ProviderContainer();
    addTearDown(container.dispose);
    final repository = _MemoryWorkspaceRepository();

    container
        .read(activeWorkspaceRepositoryProvider.notifier)
        .replace(repository);

    expect(container.read(activeWorkspaceRepositoryProvider), same(repository));
  });

  test(
    'domain repositories provide isolated product and contact projections',
    () {
      final container = ProviderContainer();
      addTearDown(container.dispose);
      container.read(workspaceDataProvider.notifier).replace({
        'products': [
          {'id': 'p-1', 'name': 'Flour'},
        ],
        'contacts': [
          {'id': 'c-1', 'name': 'Buyer', 'type': 'Customer'},
          {'id': 's-1', 'name': 'Maker', 'type': 'Supplier'},
        ],
      });

      final products = container.read(productRepositoryProvider).all();
      products.first['name'] = 'Changed view';
      expect(
        container.read(workspaceDataProvider)['products'].first['name'],
        'Flour',
      );
      expect(container.read(contactRepositoryProvider).all(type: 'Supplier'), [
        {'id': 's-1', 'name': 'Maker', 'type': 'Supplier'},
      ]);
    },
  );
}
