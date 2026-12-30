import 'dart:io';

import 'package:path/path.dart' as p;

import '../data/local_markdown_file.dart';
import '../data/local_import_file.dart';
import '../data/vector_document.dart';
import '../data/workspace_store.dart';
import 'markdown_tokens.dart';
import 'task_source.dart';

const maxMarkdownFiles = 100;

/// Scope an entire review (including retries) to one live destination.
class ImportDestination {
  ImportDestination(this.data, this.project, this.folder)
    : space = data['activeWs'],
      previous = [
        for (final n
            in (project['notes'] as List? ?? const []).cast<JsonObject>())
          {
            for (final key in ['id', 'title', 'body', 'mdImport']) key: n[key],
          },
      ];
  final JsonObject data, project;
  final String? folder;
  final Object? space;
  final List<JsonObject> previous;

  bool available(JsonObject current) {
    if (!identical(data, current) ||
        current['activeWs'] != space ||
        project['hidden'] == true ||
        project['archived'] == true ||
        project['members'] is! List ||
        !(project['members'] as List).contains('me')) {
      return false;
    }
    final found = (data['projects'] as List).where(
      (p) => p['id'] == project['id'],
    );
    if (found.length != 1 || !identical(found.single, project)) return false;
    if (folder != null &&
        (project['labFolders'] as List? ?? const [])
                .where((f) => f['id'] == folder)
                .length !=
            1) {
      return false;
    }
    return true;
  }

  void Function() append(JsonObject current, List<JsonObject> created) {
    if (created.isEmpty || !unchanged(current)) {
      throw StateError('Stale Markdown review');
    }
    return appendLocalImport(project, 'notes', created);
  }

  bool unchanged(JsonObject current) {
    if (!available(current)) return false;
    final notes = project['notes'] as List? ?? const [];
    return notes.length == previous.length &&
        previous.asMap().entries.every(
          (e) => e.value.entries.every(
            (pair) => notes[e.key][pair.key] == pair.value,
          ),
        );
  }
}

class MarkdownEntry {
  MarkdownEntry(this.path);
  final String path;
  String get filename => p.basename(path);
  String get directory => p.basename(p.dirname(path));
  String get title => p.basenameWithoutExtension(path);
  String get key =>
      Platform.isWindows ? p.normalize(path).toLowerCase() : p.normalize(path);
  late final String source = textRevision(key);
  String body = '';
  String version = '';
  int? bytes;
  bool selected = false;
  String? error;
  String? replayId;
  JsonObject? previous;
  String? warning;
  bool get allowed => error == null && replayId == null;
  String get status =>
      error ??
      (replayId != null
          ? 'Уже импортирован'
          : previous != null
          ? 'Файл изменился'
          : warning ?? 'Новая заметка');
  final references = <String, MarkdownEntry?>{};
  bool truncated = false;
  final reasons = <String, String>{};
  String reason(String key) => references[key] != null
      ? 'Файл не отмечен'
      : reasons[key] ?? 'Нет в наборе или формат не поддержан';

  bool binds(MarkdownEntry? target) =>
      target != null && (target.selected || target.replayId != null);
  Iterable<String> get unresolved =>
      references.keys.where((key) => !binds(references[key]));
}

/// Keep the isolate boundary free of the store, widgets and file handles.
Future<List<MarkdownEntry>> reviewMarkdown(
  List<String> paths,
  List<JsonObject> existing,
) => WorkspaceStore.runIsolated(() => readMarkdown(paths, existing));

List<MarkdownEntry> readMarkdown(
  List<String> paths,
  List<JsonObject> existing,
) {
  if (paths.length > maxMarkdownFiles) {
    throw const FormatException('Выберите до 100 файлов');
  }
  final entries = paths.map(MarkdownEntry.new).toList();
  final reader = MarkdownReader();
  final sources = <String, List<JsonObject>>{};
  final titles = <String, int>{}, bodies = <String, int>{};
  void index(String title, String body) {
    titles.update(title.toLowerCase(), (n) => n + 1, ifAbsent: () => 1);
    bodies.update(body, (n) => n + 1, ifAbsent: () => 1);
  }

  for (final n in existing) {
    final meta = n['mdImport'];
    if (meta is Map && meta['source'] is String) {
      (sources[meta['source']] ??= []).add(n);
    }
    index(n['title']?.toString() ?? '', n['body']?.toString() ?? '');
  }
  final byPath = <String, MarkdownEntry>{};
  final byTitle = <String, List<MarkdownEntry>>{};
  for (final e in entries) {
    if (byPath.containsKey(e.key)) {
      e.error = 'Повтор в выборе';
      continue;
    }
    try {
      e.body = reader.read(e.path, (n) => e.bytes = n);
    } on FormatException catch (ex) {
      e.error = ex.message;
      continue;
    } on FileSystemException {
      e.error = 'Не удалось прочитать';
      continue;
    }
    e.version = textRevision(e.body);
    byPath[e.key] = e;
    (byTitle[e.title.toLowerCase()] ??= []).add(e);
    final versions = sources[e.source];
    if (versions != null) {
      final match = versions.where(
        (n) => n['mdImport']['version'] == e.version,
      );
      if (match.length == 1 && match.single['id'] is String) {
        e.replayId = match.single['id'];
      } else if (match.isNotEmpty) {
        e.error = 'Несколько копий источника';
      } else {
        e.previous = versions.last;
      }
    }
    index(e.title, e.body);
  }
  for (final e in byPath.values) {
    if (!e.allowed) continue;
    if (e.body.trim().isEmpty) {
      e.warning = 'Пустой файл';
    } else if (bodies[e.body]! > 1) {
      e.warning = 'Совпадает текст';
    } else if (titles[e.title.toLowerCase()]! > 1) {
      e.warning = 'Совпадает имя';
    }
    e.selected = e.previous == null && e.warning == null;
    for (final m in importedReferences(e.body)) {
      if (e.references.length >= 512) {
        e.truncated = true;
        break;
      }
      e.references[m[0]!] = _resolve(e, m, byPath, byTitle);
    }
  }
  return entries;
}

MarkdownEntry? _resolve(
  MarkdownEntry from,
  RegExpMatch token,
  Map<String, MarkdownEntry> paths,
  Map<String, List<MarkdownEntry>> titles,
) {
  if (token[0]!.startsWith('!') || token[4] == '') return null;
  final wiki = token[2] != null;
  var raw = (token[2] ?? token[5]!).trim();
  if (!wiki) {
    try {
      // decodeComponent rejects a mix of raw Unicode and %-escapes.
      if (RegExp(r'%(?![\da-fA-F]{2})').hasMatch(raw)) return null;
      raw = raw.replaceAllMapped(
        RegExp(r'(?:%[a-fA-F0-9]{2})+'),
        (m) => Uri.decodeComponent(m[0]!),
      );
    } on ArgumentError {
      return null;
    } on FormatException {
      return null;
    }
  }
  if (raw.isEmpty ||
      raw.startsWith('/') ||
      RegExp(r'[\\:#?\x00-\x1f]').hasMatch(raw)) {
    return null;
  }
  if (wiki && !raw.contains('/')) {
    final name = raw.toLowerCase();
    final list =
        titles[name.endsWith('.md')
            ? name.substring(0, name.length - 3)
            : name];
    if (list != null && list.length > 1) {
      from.reasons[token[0]!] = 'Несколько файлов';
    }
    return list?.length == 1 ? list!.single : null;
  }
  if (wiki && !raw.toLowerCase().endsWith('.md')) raw += '.md';
  // Lexical lookup only, including ../ references. Never probe the disk.
  final key = p.normalize(p.joinAll([p.dirname(from.path), ...raw.split('/')]));
  return paths[Platform.isWindows ? key.toLowerCase() : key];
}

List<JsonObject> createImportedNotes(
  List<MarkdownEntry> entries,
  String? folder,
  int order,
  String Function() id,
) {
  final ids = {
    for (final e in entries)
      if (e.selected && e.allowed) e: id(),
  };
  final now = DateTime.now().millisecondsSinceEpoch;
  return [
    for (final (i, e) in ids.keys.indexed)
      <String, dynamic>{
        'id': ids[e],
        'title': e.title,
        'body': e.body,
        'created': now,
        'updated': now,
        'pinned': false,
        'folderId': folder,
        'labOrder': order + i * 1000,
        'mdImport': <String, dynamic>{
          'source': e.source,
          'version': e.version,
          'links': <String, dynamic>{
            for (final ref in e.references.entries)
              ref.key: ?(ids[ref.value] ?? ref.value?.replayId),
          },
        },
      },
  ];
}
