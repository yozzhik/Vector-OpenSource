import 'dart:convert';
import 'dart:ffi';
import 'dart:io';

import 'package:ffi/ffi.dart';
import 'package:path/path.dart' as p;

import 'vector_document.dart';

/// Only called by the file adapter in its worker isolate. Never enumerate
/// siblings, follow links, hydrate cloud placeholders or read a URL.
const localFileLimit = 1024 * 1024;

typedef _Query = Uint32 Function(Pointer<Utf16>);
typedef _Call = int Function(Pointer<Utf16>);
final _kernel = DynamicLibrary.open('kernel32.dll');
final _drive = _kernel.lookupFunction<_Query, _Call>('GetDriveTypeW');
final _attributes = _kernel.lookupFunction<_Query, _Call>('GetFileAttributesW');

int _query(_Call function, String path) {
  final ptr = path.toNativeUtf16();
  try {
    return function(ptr);
  } finally {
    malloc.free(ptr);
  }
}

void validateLocalFile(
  String path,
  String extension, {
  bool newDestination = false,
}) {
  if (!p.isAbsolute(path) ||
      path.contains('\x00') ||
      path.startsWith('//') ||
      path.startsWith(r'\\') ||
      p.extension(path).toLowerCase() != extension ||
      p.basenameWithoutExtension(path).trim().isEmpty) {
    throw FormatException('Нужен локальный файл $extension');
  }
  final parts = p.split(path);
  if (parts.any((s) => s == '..' || s == '.')) {
    throw const FormatException('Недопустимый путь');
  }
  if (Platform.isWindows) {
    if (!RegExp(r'^[A-Za-z]:[\\/]').hasMatch(path) ||
        path.substring(2).contains(':') ||
        parts
            .skip(1)
            .any(
              (s) =>
                  s.endsWith('.') ||
                  s.endsWith(' ') ||
                  RegExp(
                    r'^(con|prn|aux|nul|com\d|lpt\d)(\.|$)',
                    caseSensitive: false,
                  ).hasMatch(s),
            ) ||
        !const {2, 3, 6}.contains(_query(_drive, parts.first))) {
      throw const FormatException('Только локальный диск');
    }
  }
  var current = parts.first;
  for (var i = 1; i < parts.length; i++) {
    current = p.join(current, parts[i]);
    if (newDestination && i == parts.length - 1) {
      if (FileSystemEntity.typeSync(current, followLinks: false) !=
          FileSystemEntityType.notFound) {
        throw const FormatException(
          'Файл уже существует. Выберите новое имя для копии.',
        );
      }
      return;
    }
    if (Platform.isWindows) {
      final attr = _query(_attributes, current);
      if (attr == 0xffffffff) throw const FormatException('Файл недоступен');
      // REPARSE_POINT, OFFLINE, RECALL_ON_OPEN, RECALL_ON_DATA_ACCESS.
      if ((attr & 0x441400) != 0) {
        throw const FormatException('Ссылка или облачный файл');
      }
    }
    final type = FileSystemEntity.typeSync(current, followLinks: false);
    if (type !=
        (i == parts.length - 1
            ? FileSystemEntityType.file
            : FileSystemEntityType.directory)) {
      throw const FormatException('Ссылка или недоступный путь');
    }
  }
}

class LocalImportReader {
  LocalImportReader(this.extension, {int budget = localFileLimit})
    : _remaining = budget;
  final String extension;
  int _remaining;
  String read(
    String path,
    void Function(int) size, {
    List<int> Function(List<int>)? unfold,
  }) {
    validateLocalFile(path, extension);
    final file = File(path).openSync();
    try {
      final length = file.lengthSync();
      size(length);
      if (length > localFileLimit) {
        throw const FormatException('Больше 1 МиБ');
      }
      if (length > _remaining) {
        throw const FormatException('Пакет больше 8 МиБ');
      }
      _remaining -= length;
      final bytes = file.readSync(length);
      if (bytes.length != length || file.lengthSync() != length) {
        throw const FormatException('Размер файла изменился');
      }
      String text;
      try {
        text = utf8.decode(unfold == null ? bytes : unfold(bytes));
      } on FormatException {
        throw const FormatException('Требуется текст UTF-8');
      }
      if (RegExp(r'[\x00-\x08\x0b\x0c\x0e-\x1f\x7f]').hasMatch(text)) {
        throw const FormatException('Двоичные данные');
      }
      return text;
    } finally {
      file.closeSync();
    }
  }
}

/// Both adapters append one reviewed batch and can undo that exact change
/// without replacing the workspace or touching edits to other records.
void Function() appendLocalImport(
  JsonObject owner,
  String key,
  List<JsonObject> created,
) {
  final before = owner[key];
  final had = owner.containsKey(key);
  (owner[key] ??= <JsonObject>[]).addAll(created);
  return () {
    if (before is List) {
      final batch = created.toSet();
      before.removeWhere(batch.contains);
    } else if (had) {
      owner[key] = before;
    } else {
      owner.remove(key);
    }
  };
}

// Windows MoveFileW fails if the destination appeared during the copy.
// Never replace an existing file or use a stored name as an output path.
final _move = DynamicLibrary.open('kernel32.dll')
    .lookupFunction<
      Int32 Function(Pointer<Utf16>, Pointer<Utf16>),
      int Function(Pointer<Utf16>, Pointer<Utf16>)
    >('MoveFileW');

void writeNewLocalFile(
  String path,
  String? directory,
  String extension,
  List<int> bytes,
) {
  validateLocalFile(path, extension, newDestination: true);
  final parent = Directory(p.dirname(path));
  final dest = parent.resolveSymbolicLinksSync();
  if (directory != null) {
    final root = Directory(directory).resolveSymbolicLinksSync();
    if (p.equals(root, dest) || p.isWithin(root, dest)) {
      throw const FormatException('Выберите папку вне хранилища Вектора.');
    }
  }
  final temp = parent.createTempSync('.vector-copy-');
  try {
    final copy = File(p.join(temp.path, 'copy.tmp'));
    copy.writeAsBytesSync(bytes, flush: true);
    validateLocalFile(path, extension, newDestination: true);
    final moved = using(
      (arena) => _move(
        copy.path.toNativeUtf16(allocator: arena),
        path.toNativeUtf16(allocator: arena),
      ),
    );
    if (moved == 0) {
      throw const FormatException(
        'Не удалось создать копию. Выберите новое имя и доступную папку.',
      );
    }
  } finally {
    temp.deleteSync(recursive: true);
  }
}
