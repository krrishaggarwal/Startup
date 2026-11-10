import 'dart:io';

import 'package:startup_app/core/business_store.dart';

Future<void> main() async {
  final directory = await Directory.systemTemp.createTemp('aangan-reset-');
  try {
    for (final name in [
      'business.enc',
      'business.enc.tmp',
      'business.enc.bak',
      'business.enc.bak.1',
      'business.enc.bak.2',
      'business.enc.bak.3',
      'business.enc.bak.4',
      'business.enc.recover',
      'keep-me.txt',
    ]) {
      await File('${directory.path}${Platform.pathSeparator}$name')
          .writeAsString('test');
    }
    final shard = File(
      '${directory.path}${Platform.pathSeparator}shards${Platform.pathSeparator}snapshot${Platform.pathSeparator}sales.enc',
    );
    await shard.parent.create(recursive: true);
    await shard.writeAsString('encrypted test');

    await BusinessStore.deleteWorkspaceFiles(directory);

    for (final name in [
      'business.enc',
      'business.enc.tmp',
      'business.enc.bak',
      'business.enc.bak.1',
      'business.enc.bak.2',
      'business.enc.bak.3',
      'business.enc.bak.4',
      'business.enc.recover',
    ]) {
      if (await File('${directory.path}${Platform.pathSeparator}$name')
          .exists()) {
        throw StateError('Workspace reset left $name behind.');
      }
    }
    if (await Directory('${directory.path}${Platform.pathSeparator}shards')
        .exists()) {
      throw StateError('Workspace reset left encrypted shards behind.');
    }
    if (!await File('${directory.path}${Platform.pathSeparator}keep-me.txt')
        .exists()) {
      throw StateError('Workspace reset deleted an unrelated file.');
    }
    print(
      'Workspace reset deletes workspace data and preserves unrelated files.',
    );
  } finally {
    await directory.delete(recursive: true);
  }
}
