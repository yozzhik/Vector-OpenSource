import 'dart:io';

import 'package:crypto/crypto.dart' as crypto;
import 'package:flutter_test/flutter_test.dart';
import 'package:vector/core/updates/update_feed.dart';
import 'package:vector/core/updates/update_integrity.dart';

void main() {
  test('manifest and installer are pinned to independent repository only', () {
    expect(
      updateManifestUri('preview').toString(),
      'https://raw.githubusercontent.com/yozzhik/Vector-OpenSource/updates/preview.json',
    );
    expect(
      updateInstallerUri(8, checksum: true).toString(),
      'https://github.com/yozzhik/Vector-OpenSource/releases/download/vector-windows-build-8/Vector-Setup-x64-8.exe.sha256',
    );
    expect(
      updateReleaseUri(8).toString(),
      'https://github.com/yozzhik/Vector-OpenSource/releases/tag/vector-windows-build-8',
    );
    expect(() => updateManifestUri('../old'), throwsArgumentError);
    expect(() => updateInstallerUri(0), throwsArgumentError);
  });
  test(
    'SHA256 accepts exact bytes and rejects corruption before installation',
    () async {
      final dir = await Directory.systemTemp.createTemp('vector-update-hash-');
      try {
        final file = File.fromUri(dir.uri.resolve('synthetic.exe'));
        final bytes = [1, 2, 3, 4, 5];
        await file.writeAsBytes(bytes);
        final expected = crypto.sha256.convert(bytes).toString();
        await verifyInstallerFile(file, expected);
        await file.writeAsBytes([1, 2, 3, 4, 6]);
        await expectLater(
          verifyInstallerFile(file, expected),
          throwsFormatException,
        );
        expect(await file.exists(), isTrue);
      } finally {
        await dir.delete(recursive: true);
      }
    },
  );
  test('only default independent installation is eligible, never legacy or portable', () {
    final base = Directory.systemTemp.path;
    final dir = Directory(base);
    final oss = File.fromUri(
      dir.uri.resolve('Programs/Vector-OpenSource/vector.exe'),
    ).path;
    final legacy = File.fromUri(dir.uri.resolve('Programs/Vector/vector.exe'))
        .path;
    final portable = File.fromUri(dir.uri.resolve('portable/vector.exe')).path;
    expect(isDefaultOssInstallPath(oss, base), isTrue);
    expect(isDefaultOssInstallPath(legacy, base), isFalse);
    expect(isDefaultOssInstallPath(portable, base), isFalse);
    expect(isDefaultOssInstallPath(oss, null), isFalse);
  });
}
