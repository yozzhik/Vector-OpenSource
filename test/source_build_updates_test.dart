import 'package:flutter_test/flutter_test.dart';
import 'package:vector/core/updates/update_feed.dart';
import 'package:vector/core/updates/updates.dart';

void main() {
  test(
    'unconfigured source build never checks or switches live update feed',
    () async {
      expect(vectorUpdatesEnabled, isFalse);
      expect(updateRepo, isEmpty);
      expect(updatePushUrl, isEmpty);
      var reads = 0;
      var writes = 0;
      final updates = VectorUpdates(
        installedBuild: 0,
        readPreview: () async {
          reads++;
          return false;
        },
        writePreview: (_) async {
          writes++;
        },
      );
      try {
        await updates.check(manual: true);
        await updates.changeChannel(true);
        expect(reads, 0);
        expect(writes, 0);
        expect(updates.visibleUpdate, isNull);
        expect(updates.checking, isFalse);
        expect(updates.message, contains('отключены'));
        expect(await readUpdateManifest('stable'), isNull);
      } finally {
        updates.dispose();
      }
    },
  );
}
