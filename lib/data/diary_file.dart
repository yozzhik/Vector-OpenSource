import 'dart:math';

import 'package:path/path.dart' as p;

import '../domain/attachments.dart';
import 'attachment_history.dart';
import 'local_import_file.dart';
import 'vector_document.dart';
import 'workspace_store.dart';

/// The note owns its bytes. No project, filename or external path is a key.
typedef DiaryBinding = ({
  String workspace,
  String date,
  String dayId,
  String noteId,
  bool extra,
});

class DiaryFile {
  static const field = 'diaryFiles';
  static const formats = [
    'txt',
    'md',
    'png',
    'jpg',
    'jpeg',
    'gif',
    'webp',
    'pdf',
  ];
  static const invalid = FormatException(
    'Вложение повреждено или не принадлежит этой записи.',
  );
  static String _name(String name) {
    if (name.trim() != name ||
        name.length > 255 ||
        RegExp(r'[\\/:*?"<>|\x00-\x1f\x7f\u202a-\u202e\u2066-\u2069]')
            .hasMatch(name) ||
        RegExp(
          r'^(con|prn|aux|nul|com\d|lpt\d)\s*\.',
          caseSensitive: false,
        ).hasMatch(name) ||
        p.basenameWithoutExtension(name).trim().isEmpty ||
        !formats.any((ext) => p.extension(name).toLowerCase() == '.$ext')) {
      throw const FormatException(
        'Выберите локальный TXT, MD, PDF, PNG, JPEG, GIF или WebP с обычным именем.',
      );
    }
    return name;
  }

  /// Cheap metadata checks for the strip. Never decode a file while typing.
  static List<JsonObject>? entries(JsonObject note, DiaryBinding key) {
    final raw = note[field];
    if (raw == null) return const [];
    if (raw is! List) return null;
    final ids = <String>{};
    final result = <JsonObject>[];
    for (final f in raw) {
      if (f is! JsonObject ||
          f['ownerId'] != 'me' ||
          f['workspace'] != key.workspace ||
          f['date'] != key.date ||
          f['dayId'] != key.dayId ||
          f['noteId'] != key.noteId ||
          f['extra'] != key.extra ||
          f['hidden'] == true ||
          f['id'] is! String ||
          !RegExp(r'^diary-file:[0-9a-f]{32}$').hasMatch(f['id']) ||
          !ids.add(f['id']) ||
          f['name'] is! String ||
          f['size'] is! int ||
          f['size'] < 0 ||
          f['size'] > attachmentLimit ||
          f['type'] is! String ||
          f['sha256'] is! String ||
          !RegExp(r'^[a-f0-9]{64}$').hasMatch(f['sha256']) ||
          f['payload'] is! String ||
          (f.containsKey('archived') && f['archived'] is! bool)) {
        return null;
      }
      try {
        _name(f['name']);
      } on FormatException {
        return null;
      }
      result.add(f);
    }
    return result;
  }

  static Future<JsonObject> read(
    String path,
    String directory,
    DiaryBinding key,
  ) => WorkspaceStore.runIsolated(() {
    final name = _name(p.basename(path));
    final version = FileVersion.read(path, name);
    checkAttachmentSpace(directory, 4 * version.data.length);
    final random = Random.secure();
    final id = List.generate(
      16,
      (_) => random.nextInt(256).toRadixString(16).padLeft(2, '0'),
    ).join();
    return <String, dynamic>{
      'id': 'diary-file:$id',
      'ownerId': 'me',
      'workspace': key.workspace,
      'date': key.date,
      'dayId': key.dayId,
      'noteId': key.noteId,
      'extra': key.extra,
      'name': name,
      'size': version.size,
      'type': version.type,
      'sha256': version.hash,
      'payload': version.data,
    };
  });

  static Future<FileVersion> inspect(JsonObject file) =>
      WorkspaceStore.runIsolated(() {
        final name = _name(file['name']);
        final version = FileVersion.decode(
          {...file, 'data': file['payload']},
          name,
          archived: true,
        );
        if (version.data != file['payload'] || version.type != file['type']) {
          throw invalid;
        }
        return version;
      });

  static Future<void> saveCopy(
    String path,
    String directory,
    String name,
    FileVersion verified,
  ) => WorkspaceStore.runIsolated(() {
    _name(p.basename(path));
    final extension = p.extension(_name(name)).toLowerCase();
    writeNewLocalFile(
      path,
      directory,
      extension,
      attachmentBytes({'data': verified.data}),
    );
  });
}
