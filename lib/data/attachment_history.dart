import 'dart:convert';
import 'dart:ffi';
import 'dart:io';
import 'dart:typed_data';

import 'package:ffi/ffi.dart';
import 'package:path/path.dart' as p;

import '../domain/attachments.dart';
import 'local_import_file.dart';
import 'vector_document.dart';

// Windows system APIs, called only in the file worker.
final _hash = DynamicLibrary.open('crypt32.dll')
    .lookupFunction<
      Int32 Function(
        Pointer<Utf16>,
        Uint32,
        Pointer<Void>,
        Pointer<Uint8>,
        Uint32,
        Pointer<Uint8>,
        Pointer<Uint32>,
      ),
      int Function(
        Pointer<Utf16>,
        int,
        Pointer<Void>,
        Pointer<Uint8>,
        int,
        Pointer<Uint8>,
        Pointer<Uint32>,
      )
    >('CryptHashCertificate2');
final _free = DynamicLibrary.open('kernel32.dll')
    .lookupFunction<
      Int32 Function(
        Pointer<Utf16>,
        Pointer<Uint64>,
        Pointer<Uint64>,
        Pointer<Uint64>,
      ),
      int Function(
        Pointer<Utf16>,
        Pointer<Uint64>,
        Pointer<Uint64>,
        Pointer<Uint64>,
      )
    >('GetDiskFreeSpaceExW');

String localSha256(Uint8List bytes) => using((arena) {
  final input = arena<Uint8>(bytes.length + 1);
  input.asTypedList(bytes.length).setAll(0, bytes);
  final hash = arena<Uint8>(32);
  final length = arena<Uint32>()..value = 32;
  if (_hash(
            'SHA256'.toNativeUtf16(allocator: arena),
            0,
            nullptr,
            input,
            bytes.length,
            hash,
            length,
          ) ==
          0 ||
      length.value != 32) {
    throw const FormatException('Не удалось проверить SHA-256.');
  }
  return hash
      .asTypedList(32)
      .map((b) => b.toRadixString(16).padLeft(2, '0'))
      .join();
});

void checkAttachmentSpace(String directory, int growth, {int? available}) {
  final free =
      available ??
      using<int>((arena) {
        final size = arena<Uint64>();
        if (_free(
              directory.toNativeUtf16(allocator: arena),
              size,
              nullptr,
              nullptr,
            ) ==
            0) {
          throw const FormatException('Не удалось проверить место на диске.');
        }
        return size.value;
      });
  // Allow for the temporary workspace and its backup, plus a safety margin.
  final current = File(p.join(directory, 'workspace.json'));
  final length = current.existsSync() ? current.lengthSync() : 0;
  if (free < 2 * length + growth + attachmentLimit) {
    throw const FormatException(
      'Недостаточно места для файла и резервной копии. Освободите место и повторите.',
    );
  }
}

const _formats = {
  '.png',
  '.jpg',
  '.jpeg',
  '.gif',
  '.webp',
  '.txt',
  '.md',
  '.pdf',
};
String _extension(String name) {
  final ext = p.extension(name).toLowerCase();
  if (!_formats.contains(ext)) {
    throw const FormatException(
      'Замена доступна для изображений PNG, JPEG, GIF, WebP, PDF и текста TXT или MD.',
    );
  }
  return ext;
}

class FileVersion {
  FileVersion._(
    this.data,
    this.type,
    this.size,
    this.hash,
    this.at,
    this.excerpt,
  );
  final String data, type, hash;
  final int size, at;
  final String? excerpt;

  static FileVersion decode(
    JsonObject item,
    String name, {
    bool archived = false,
  }) {
    final ext = _extension(name);
    final bytes = attachmentBytes(item);
    final hash = localSha256(bytes);
    if ((archived && item['sha256'] != hash) || bytes.length != item['size']) {
      throw const FormatException('Повреждённая версия. Файл не изменён.');
    }
    bool starts(String magic, [int from = 0]) =>
        bytes.length >= from + magic.length &&
        String.fromCharCodes(bytes, from, from + magic.length) == magic;
    String? excerpt;
    final valid = switch (ext) {
      '.png' => starts('\x89PNG\r\n\x1a\n'),
      '.jpg' || '.jpeg' => starts('\xff\xd8\xff'),
      '.gif' => starts('GIF87a') || starts('GIF89a'),
      '.webp' => starts('RIFF') && starts('WEBP', 8),
      '.pdf' => starts('%PDF-'),
      _ => !starts('MZ') && !bytes.contains(0),
    };
    if (!valid) {
      throw const FormatException('Содержимое не соответствует формату файла.');
    }
    if (ext == '.md' || ext == '.txt') {
      final text = utf8.decode(bytes);
      excerpt = text.length > 280 ? '${text.substring(0, 280)}…' : text;
    }
    final encoded = makeAttachment(
      id: '',
      name: name,
      bytes: bytes,
      folder: null,
      order: 0,
    );
    final at = item['at'] ?? item['updated'] ?? item['created'] ?? 0;
    return FileVersion._(
      encoded['data'],
      encoded['type'],
      bytes.length,
      hash,
      at is int && at > 0 && at < 8640000000000000 ? at : 0,
      excerpt,
    );
  }

  static FileVersion read(String path, String logicalName) {
    final ext = _extension(logicalName);
    validateLocalFile(path, ext);
    final handle = File(path).openSync();
    try {
      validateLocalFile(path, ext);
      final size = handle.lengthSync();
      if (size > attachmentLimit) {
        throw const FormatException('Файл больше 2 МиБ.');
      }
      final bytes = handle.readSync(size);
      if (bytes.length != size || handle.lengthSync() != size) {
        throw const FormatException('Файл изменился во время чтения.');
      }
      return decode(
        makeAttachment(
          id: '',
          name: logicalName,
          bytes: bytes,
          folder: null,
          order: 0,
        ),
        logicalName,
      );
    } finally {
      handle.closeSync();
    }
  }

  JsonObject get archived => {
    'data': data,
    'type': type,
    'size': size,
    'sha256': hash,
    'at': at,
  };
  bool same(FileVersion v) => hash == v.hash && data == v.data;
}

class FileVersions {
  FileVersions._(this.current, this.past, this.source, this.name);
  final String source, name;
  final FileVersion current;
  final List<FileVersion> past;
  static FileVersions inspect(JsonObject file) {
    final name = file['name'] as String;
    final history = file[AttachmentReview.field] ?? const [];
    if (history is! List || history.length > AttachmentReview.limit) {
      throw const FormatException('Повреждена история вложения.');
    }
    final versions = <FileVersion>[];
    var total = 0;
    for (final row in history) {
      if (row is! JsonObject) throw const FormatException('Повреждена версия.');
      final v = FileVersion.decode(row, name, archived: true);
      total += v.size;
      if (total > AttachmentReview.maxBytes) {
        throw const FormatException('Превышен размер истории.');
      }
      versions.add(v);
    }
    return FileVersions._(
      FileVersion.decode(file, name),
      versions,
      file['data'],
      name,
    );
  }

  List<FileVersion> retained(FileVersion next) {
    final result = <FileVersion>[];
    var bytes = 0;
    for (final v in [current, ...past]) {
      if (v.same(next) || result.any(v.same)) continue;
      if (result.length >= AttachmentReview.limit ||
          bytes + v.size > AttachmentReview.maxBytes) {
        break;
      }
      result.add(v);
      bytes += v.size;
    }
    return result;
  }
}

class AttachmentReview {
  static const field = 'localFileVersions';
  static const limit = 4, maxBytes = 4 * 1024 * 1024;
  AttachmentReview(this.data, this.project, this.file)
    : space = data['activeWs'],
      projectId = project['id'],
      id = file['id'],
      name = file['name'],
      original = file['data'],
      history = file[field],
      updated = file['updated'];
  final JsonObject data, project, file;
  final Object? space, projectId, id, name, original, history, updated;

  bool current(JsonObject active) {
    bool unique(Object? rows, Object? id, JsonObject target) =>
        id is String &&
        id.isNotEmpty &&
        rows is List &&
        identical(
          rows.whereType<JsonObject>().where((x) => x['id'] == id).singleOrNull,
          target,
        );
    return identical(active, data) &&
        active['activeWs'] == space &&
        project['hidden'] != true &&
        project['archived'] != true &&
        project['members'] is List &&
        (project['members'] as List).contains('me') &&
        unique(active['projects'], projectId, project) &&
        unique(project['attachments'], id, file) &&
        file['ownerId'] == 'me' &&
        name is String &&
        file['name'] == name &&
        file['data'] == original &&
        file['updated'] == updated &&
        identical(history, file[field]);
  }

  void Function() apply(
    JsonObject active,
    FileVersions versions,
    FileVersion next,
  ) {
    if (!current(active) ||
        versions.name != name ||
        versions.source != original ||
        versions.current.type != next.type ||
        versions.current.same(next)) {
      throw StateError('Файл или доступ изменились.');
    }
    final retained = versions.retained(next);
    final values = <String, dynamic>{
      'data': next.data,
      'type': next.type,
      'size': next.size,
      'updated': DateTime.now().millisecondsSinceEpoch,
      field: [for (final v in retained) v.archived],
    };
    final old = {
      for (final key in values.keys)
        if (file.containsKey(key)) key: file[key],
    };
    file.addAll(values);
    return () {
      if (!identical(file[field], values[field])) return;
      for (final key in values.keys) {
        if (file[key] != values[key]) continue;
        if (old.containsKey(key)) {
          file[key] = old[key];
        } else {
          file.remove(key);
        }
      }
    };
  }
}
