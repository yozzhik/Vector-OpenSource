import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:vector/data/profile_paths.dart';
import 'package:vector/data/workspace_store.dart';

void main() {
  test(
    'OSS data and update paths never touch an existing legacy Vector profile',
    () async {
      final base = await Directory.systemTemp.createTemp(
        'vector-oss-isolation-',
      );
      try {
        final legacy = Directory.fromUri(base.uri.resolve('Vector/data/'));
        await legacy.create(recursive: true);
        final sentinel = File.fromUri(
          legacy.uri.resolve('private-sentinel.txt'),
        );
        await sentinel.writeAsString('synthetic legacy data, do not modify');
        final directory = vectorDataDirectory(base.path);
        final updates = vectorUpdateDirectory(base.path);
        expect(directory.uri.path, endsWith('/Vector-OpenSource/data/'));
        expect(updates.uri.path, endsWith('/Vector-OpenSource/updates/'));
        expect(directory.path, isNot(legacy.path));
        final store = await WorkspaceStore.open(directory);
        await store.close();
        expect(
          await sentinel.readAsString(),
          'synthetic legacy data, do not modify',
        );
        expect(
          await legacy
              .list()
              .map((entry) => entry.uri.pathSegments.last)
              .toList(),
          ['private-sentinel.txt'],
        );
        expect(await directory.exists(), isTrue);
      } finally {
        await base.delete(recursive: true);
      }
    },
  );
  test(
    'default profile resolves to the standalone folder without opening it',
    () {
      expect(
        WorkspaceStore.userDirectory().uri.path,
        endsWith('/Vector-OpenSource/data/'),
      );
    },
  );
}
