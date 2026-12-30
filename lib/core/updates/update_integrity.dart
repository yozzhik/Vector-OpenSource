import 'dart:io';

import 'package:crypto/crypto.dart' as crypto;

/// An installed OSS copy is the only program directory updated automatically.
/// Portable/custom copies are never overwritten by the updater.
bool isDefaultOssInstallPath(String executable, String? localAppData) {
  if (localAppData == null || localAppData.isEmpty) return false;
  final expected = File.fromUri(
    Directory(localAppData).uri
        .resolve('Programs/Vector-OpenSource/vector.exe'),
  ).absolute.path;
  final actual = File(executable).absolute.path;
  String normal(String path) => path.replaceAll('\\', '/').toLowerCase();
  return normal(actual) == normal(expected);
}

bool canInstallOssUpdate() =>
    Platform.isWindows &&
    isDefaultOssInstallPath(
      Platform.resolvedExecutable,
      Platform.environment['LOCALAPPDATA'],
    );

Future<void> verifyInstallerFile(File file, String expected) async {
  if (!RegExp(r'^[a-fA-F0-9]{64}$').hasMatch(expected)) {
    throw const FormatException('Invalid expected SHA-256');
  }
  final actual = await crypto.sha256.bind(file.openRead()).first;
  if (actual.toString() != expected.toLowerCase()) {
    throw const FormatException('SHA-256 mismatch');
  }
}
