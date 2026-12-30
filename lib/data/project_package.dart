import 'dart:convert';
import 'dart:io';
import 'dart:isolate';

import '../domain/task_status.dart' show taskStatuses;
import 'attachment_history.dart' show localSha256;
import 'local_import_file.dart';
import 'vector_document.dart';

class TransferError implements Exception {
  const TransferError(this.message);
  final String message;
}

enum ProjectPart { project, stage, group, task }

typedef PackageKey = (ProjectPart, String);

enum ProjectAdmission { add, identical, conflict, unavailable }

const _denied = TransferError('Проект недоступен или его ID неоднозначен.');
const _invalid = TransferError(
  'Неверный формат, состав или контрольная сумма проекта.',
);
const _large = TransferError('Предел пакета — 4 МиБ и 5 000 элементов.');
const _limit = 4 * 1024 * 1024;
final _identifier = RegExp(r'^[A-Za-z0-9][A-Za-z0-9_-]{0,62}$');
final _sensitive = RegExp(
  r'password|passwd|secret|token|api[ _-]?key|bearer|парол|секрет|токен|ключ доступа|sk-|gh[pousr]_|github_pat_|[a-z0-9_+-]{32,}',
  caseSensitive: false,
);
final _markup = RegExp(
  r'[\x00-\x1f\x7f\u200b-\u200f\u202a-\u202e\u2066-\u2069\[\]<>@\\]|://|www\.|data:|file:|[a-z][a-z0-9+.-]*:\S|[a-z0-9-]+\.[a-z]{2,}',
  caseSensitive: false,
);
bool _id(Object? v) =>
    v is String &&
    _identifier.hasMatch(v) &&
    !_sensitive.hasMatch(v) &&
    !const {'me', 'all', 'none', 'personal', 'home', 'general'}.contains(v);
String _label(Map row) {
  final title = row['title'];
  if (title is! String ||
      title.trim().isEmpty ||
      title.length > 240 ||
      _sensitive.hasMatch(title) ||
      _markup.hasMatch(title)) {
    return ProjectPackage.hiddenTitle;
  }
  return title;
}

String? _date(Object? d) {
  if (d == null || d == '') return null;
  if (d is String &&
      d.length == 10 &&
      DateTime.tryParse('${d}T00:00:00Z')?.toIso8601String().substring(0, 10) ==
          d) {
    return d;
  }
  throw const TransferError('Некорректная дата в проекте. Проверьте сроки.');
}

Iterable<JsonObject> _rows(Object? v) =>
    v is List ? v.whereType<JsonObject>() : const [];
bool _visible(Map row) =>
    !const [
      'archived',
      'hidden',
      'private',
      'personal',
      'deleted',
      'closed',
      'readonly',
      'readOnly',
    ].any((k) => row[k] == true) &&
    row['visibility'] != 'private';
bool _available(Map row) =>
    _visible(row) &&
    (row['members'] == null
        ? row['ownerId'] == null || row['ownerId'] == 'me'
        : row['members'] is List && (row['members'] as List).contains('me'));
bool _space(JsonObject data) {
  final ws = _rows(data['workspaces'])
      .where((w) => w['id'] == data['activeWs'])
      .singleOrNull;
  return ws != null &&
      data['activeWs'] is String &&
      _visible(data) &&
      _visible(ws) &&
      _rows(data['members']).any((m) => m['id'] == 'me');
}

Set<Object?> _duplicates(Iterable<JsonObject> rows) {
  final seen = <Object?>{};
  return {
    for (final row in rows)
      if (!seen.add(row['id'])) row['id'],
  };
}

/// Only the fields built below can cross the boundary. Never serialize a
/// workspace, search index, source quote, attachment or member directory.
class ProjectPackage {
  static const hiddenTitle = 'Название скрыто';
  static const extension = 'vproject';
  ProjectPackage._(this.encoded, this.hash, this.id);
  final String encoded, hash, id;
  JsonObject get contents => jsonDecode(encoded)['vectorProject'];

  // Iterate the exact allowlisted packet, never the workspace. Project IDs
  // can coincide with child IDs, and equal titles are independent.
  static Iterable<(PackageKey, JsonObject)> _entries(JsonObject body) sync* {
    final JsonObject p = body['project'];
    yield ((ProjectPart.project, p['id'] as String), p);
    for (final (kind, rows) in [
      (ProjectPart.stage, p['stages']),
      (ProjectPart.group, p['groups']),
      (ProjectPart.task, body['tasks']),
    ]) {
      for (final row in _rows(rows)) {
        yield ((kind, row['id'] as String), row);
      }
    }
  }

  List<({PackageKey key, String title, String? due})> get titles => [
    for (final (key, row) in _entries(contents))
      (
        key: key,
        title: row['title'] as String,
        due: (row['due'] ?? row['deadline']) as String?,
      ),
  ];

  ProjectPackage hideTitles(Set<PackageKey> hidden) {
    if (hidden.isEmpty) return this;
    final copy = contents;
    final pending = {...hidden};
    for (final (key, row) in _entries(copy)) {
      if (pending.remove(key)) row['title'] = hiddenTitle;
    }
    if (pending.isNotEmpty) throw _invalid;
    return _build(copy['project'], _rows(copy['tasks']));
  }

  static List<JsonObject> choices(JsonObject data) {
    if (!_space(data)) return [];
    final projects = _rows(data['projects']);
    final repeated = _duplicates(projects);
    return [
      for (final p in projects)
        if (_id(p['id']) &&
            !repeated.contains(p['id']) &&
            p['members'] is List &&
            _available(p))
          {'id': p['id'], 'title': _label(p)},
    ];
  }

  static ProjectPackage prepare(JsonObject data, String id) {
    if (!choices(data).any((p) => p['id'] == id)) throw _denied;
    final p = _rows(data['projects']).singleWhere((p) => p['id'] == id);
    final tasks = _rows(data['tasks']);
    final duplicate = _duplicates(tasks);
    final fromSource = linkedTaskIds(data);
    return _build(
      p,
      tasks.where(
        (t) =>
            t['projectId'] == id &&
            !duplicate.contains(t['id']) &&
            (t['list'] == null || t['list'] == 'project') &&
            _available(t),
      ),
      fromSource,
    );
  }

  static String reviewedTitle(JsonObject row) => _label(row);

  static Set<String> linkedTaskIds(JsonObject data) {
    // Titles generated from personal captures may themselves be excerpts.
    // Read link IDs only. Never copy or follow the source.
    final fromSource = <String>{};
    void collect(Object? slot) {
      if (slot is String) fromSource.add(slot);
      if (slot is Map) {
        if (slot['taskId'] case final String taskId) fromSource.add(taskId);
        for (final item in _rows(slot['items'])) {
          if (item['taskId'] case final String taskId) fromSource.add(taskId);
        }
      }
    }

    if (data['ideaTaskIds'] case final List links) {
      for (final slot in links) {
        collect(slot);
      }
    }
    for (final field in ['noteTaskLinks', 'chatTaskLinks']) {
      for (final row in _rows(data[field])) {
        collect(row['review']);
      }
    }
    return fromSource;
  }

  static ProjectPackage _build(
    JsonObject project,
    Iterable<JsonObject> tasks, [
    Set<String> fromSource = const {},
  ]) {
    final id = project['id'];
    if (!_id(id)) throw _invalid;
    final ids = <String>{};
    JsonObject base(JsonObject item) {
      if (!_id(item['id']) || !ids.add(item['id'])) {
        throw const TransferError('Неоднозначный ID внутри проекта.');
      }
      if (ids.length > 5000) throw _large;
      return {'id': item['id'], 'title': _label(item)};
    }

    final stages = _rows(project['stages']).where(_available).toList();
    final stageIds = stages.map((s) => s['id']).toSet();
    var edges = 0;
    final steps = <JsonObject>[];
    for (final s in stages) {
      final predecessors = <String>{};
      for (final ref in _rows(s['predecessors'])) {
        if (ref['projectId'] == id && stageIds.contains(ref['stageId'])) {
          if (!_id(ref['stageId']) || s['id'] == ref['stageId']) throw _invalid;
          predecessors.add(ref['stageId']);
          if (++edges > 20000) throw _large;
        }
      }
      steps.add({
        ...base(s),
        'deadline': _date(s['deadline']),
        'predecessors': [
          for (final prior in predecessors) {'projectId': id, 'stageId': prior},
        ],
      });
    }
    // Require a DAG, even if an untrusted sender recomputed the checksum.
    final inDegree = <String, int>{};
    final successors = <String, List<String>>{};
    for (final step in steps) {
      final prev = step['predecessors'] as List;
      inDegree[step['id']] = prev.length;
      for (final r in prev) {
        (successors[r['stageId']] ??= []).add(step['id']);
      }
    }
    final ready = [
      for (final entry in inDegree.entries)
        if (entry.value == 0) entry.key,
    ];
    for (var i = 0; i < ready.length; i++) {
      for (final next in successors[ready[i]] ?? const <String>[]) {
        if ((inDegree[next] = inDegree[next]! - 1) == 0) ready.add(next);
      }
    }
    if (ready.length != steps.length) {
      throw const TransferError('В зависимостях этапов обнаружен цикл.');
    }

    final groups = <JsonObject>[
      for (final g in _rows(project['groups']))
        if (_available(g) &&
            (g['stageId'] == null || stageIds.contains(g['stageId'])))
          {...base(g), 'stageId': g['stageId']},
    ];
    final parents = {for (final g in groups) g['id']: g['stageId']};
    final jobs = <JsonObject>[];
    for (final t in tasks) {
      final stage = t['stageId'], group = t['groupId'];
      if (t['projectId'] != id ||
          (stage != null && !stageIds.contains(stage)) ||
          (group != null &&
              (!parents.containsKey(group) || parents[group] != stage))) {
        continue;
      }
      final status = t['status'], priority = t['priority'];
      if (!taskStatuses.contains(status) ||
          !const {
            null,
            '',
            'low',
            'med',
            'high',
            'normal',
          }.contains(priority)) {
        throw const TransferError('Неизвестный статус или приоритет задачи.');
      }
      jobs.add({
        ...base(t),
        if (fromSource.contains(t['id'])) 'title': hiddenTitle,
        'projectId': id,
        'stageId': stage,
        'groupId': group,
        'status': status,
        'priority': priority,
        'due': _date(t['due']),
      });
    }
    final body = <String, dynamic>{
      'version': 1,
      'counts': {
        'projects': 1,
        'stages': steps.length,
        'groups': groups.length,
        'tasks': jobs.length,
        'dependencies': edges,
      },
      'project': {
        'id': id,
        'title': _label(project),
        'stagesOn': project['stagesOn'] == true,
        'stages': steps,
        'groups': groups,
      },
      'tasks': jobs,
    };
    final hash = localSha256(utf8.encode(jsonEncode(body)));
    final encoded = jsonEncode({'vectorProject': body, 'sha256': hash});
    if (utf8.encode(encoded).length > _limit) throw _large;
    return ProjectPackage._(encoded, hash, id);
  }

  static ProjectPackage decode(String raw) {
    if (raw.length > _limit) throw _large;
    try {
      final body = jsonDecode(raw)['vectorProject'];
      final result = _build(body['project'], _rows(body['tasks']));
      // Canonical bytes cover counts, keys, field types and all edges.
      if (result.encoded != raw) throw _invalid;
      return result;
    } catch (_) {
      throw _invalid;
    }
  }

  static Future<ProjectPackage> read(String path) => Isolate.run(() {
    validateLocalFile(path, '.vproject');
    final handle = File(path).openSync();
    try {
      validateLocalFile(path, '.vproject');
      final size = handle.lengthSync();
      if (size > _limit) throw _large;
      final bytes = handle.readSync(size);
      if (bytes.length != size || handle.lengthSync() != size) throw _invalid;
      return decode(utf8.decode(bytes));
    } finally {
      handle.closeSync();
    }
  });

  Future<String> write(
    String path,
    String directory,
    JsonObject data, {
    Set<PackageKey> hidden = const {},
  }) {
    if (prepare(data, id).encoded != encoded) {
      throw const TransferError('Проект изменился. Проверьте состав ещё раз.');
    }
    // Compare the unmasked source first, even when a hidden title changed.
    final reviewed = hideTitles(hidden);
    final text = reviewed.encoded;
    return Isolate.run(
      () => writeNewLocalFile(path, directory, '.vproject', utf8.encode(text)),
    ).then((_) => reviewed.hash);
  }

  ProjectAdmission admission(JsonObject data) {
    if (!_space(data)) return ProjectAdmission.unavailable;
    final projects = _rows(data['projects']);
    final tasks = _rows(data['tasks']);
    final existing = projects.where((p) => p['id'] == id);
    if (existing.isNotEmpty) {
      if (existing.length == 1 && existing.first['localPackageHash'] == hash) {
        try {
          if (prepare(data, id).encoded == encoded) {
            return ProjectAdmission.identical;
          }
        } on TransferError {
          /* Fail closed on ambiguous local records. */
        }
      }
      return ProjectAdmission.conflict;
    }
    final jobIds = _rows(contents['tasks']).map((t) => t['id']).toSet();
    if (tasks.any((t) => t['projectId'] == id || jobIds.contains(t['id'])) ||
        projects.any(
          (p) =>
              p['parentId'] == id ||
              _rows(p['stages']).any(
                (s) =>
                    _rows(s['predecessors']).any((r) => r['projectId'] == id),
              ),
        )) {
      return ProjectAdmission.conflict;
    }
    // Never let an old, orphaned source or calendar block claim incoming IDs.
    bool refers(Object? raw) {
      if (raw is List) return raw.any(refers);
      if (raw is Map) return raw.values.any(refers);
      return raw is String && (raw == id || jobIds.contains(raw));
    }

    for (final field in [
      'ideaTaskIds',
      'noteTaskLinks',
      'chatTaskLinks',
      'planning',
      'events',
      'chat',
    ]) {
      if (refers(data[field])) return ProjectAdmission.conflict;
    }
    return ProjectAdmission.add;
  }

  /// Materialize only the canonical packet. Do not copy ACLs or bind to a
  /// recipient's same-named people, folders, chat or parent project.
  ({JsonObject project, List<JsonObject> tasks}) materialize() {
    final body = contents;
    final now = DateTime.now().millisecondsSinceEpoch;
    final project = <String, dynamic>{
      ...body['project'] as JsonObject,
      'localPackageHash': hash,
      'members': <dynamic>['me'],
      'parentId': null,
      'color': '#f2a66c',
      'desc': '',
      'notes': <dynamic>[],
      'labFolders': <dynamic>[],
      'labClosed': <dynamic>[],
      'attachments': <dynamic>[],
      'hidden': false,
      'archived': false,
      'created': now,
    };
    var order = 0;
    final jobs = [
      for (final t in _rows(body['tasks']))
        <String, dynamic>{
          ...t,
          'order': order += 1000,
          'note': '',
          'list': null,
          'created': now,
          'assignee': null,
          'completed': null,
          'subs': <dynamic>[],
          'comments': <dynamic>[],
        },
    ];
    return (project: project, tasks: jobs);
  }
}
