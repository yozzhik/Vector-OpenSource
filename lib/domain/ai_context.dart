import '../data/project_package.dart';
import '../data/vector_document.dart';

enum ContextKind {
  project('Проект'),
  task('Задача'),
  note('Заметка');

  const ContextKind(this.label);
  final String label;
}

typedef ContextKey = ({String project, ContextKind kind, String id});
typedef ContextLine = ({ContextKind kind, String title, String? status});
typedef ContextSelection = Map<ContextKey, ContextLine>;

Iterable<JsonObject> _rows(Object? value) =>
    value is List ? value.whereType<JsonObject>() : const [];

/// Drop all occurrences of ambiguous IDs, including collisions with hidden rows.
Map<String, JsonObject> _index(Object? value) {
  final index = <String, JsonObject>{};
  final repeated = <String>{};
  for (final row in _rows(value)) {
    final id = row['id'];
    if (id is! String || id.trim().isEmpty) continue;
    if (index.containsKey(id)) repeated.add(id);
    index[id] = row;
  }
  return index..removeWhere((id, _) => repeated.contains(id));
}

bool _allowed(JsonObject row, String ws, {bool directory = false}) {
  const flags = [
    'hidden',
    'archived',
    'deleted',
    'closed',
    'private',
    'personal',
    'medical',
    'sensitive',
    'health',
    'readOnly',
    'readonly',
    'restricted',
  ];
  if (flags.any((key) => row[key] != null && row[key] != false)) return false;
  for (final key in [
    'workspaceId',
    'spaceId',
    'wsId',
    'space',
    'ws',
    'activeWs',
  ]) {
    if (row[key] != null && row[key] != ws) return false;
  }
  if (!const [
    null,
    'public',
    'workspace',
    'project',
    'shared',
  ].contains(row['visibility'])) {
    return false;
  }
  for (final key in ['kind', 'type', 'category', 'status']) {
    if (const {
      'medical',
      'health',
      'diary',
      'private',
      'closed',
      'archived',
      'deleted',
      'file',
      'attachment',
    }.contains(row[key]?.toString().toLowerCase())) {
      return false;
    }
  }
  // At document scope 'members' is a directory of records, not an ACL.
  final members = directory ? null : row['members'];
  if (members != null) return members is List && members.contains('me');
  return row['ownerId'] == null || row['ownerId'] == 'me';
}

bool _chain(Object? id, Map<String, JsonObject> index, String ws) {
  final seen = <String>{};
  while (id != null) {
    final row = index[id];
    if (row == null || id is! String || !seen.add(id) || !_allowed(row, ws)) {
      return false;
    }
    id = row['parentId'];
  }
  return true;
}

/// Only active schema-1 collections. No note bodies, links, draft quotes,
/// nested workspace snapshots, attachments or search indexes.
Map<String, JsonObject> contextProjects(JsonObject data) {
  final ws = data['activeWs'];
  final space = _index(data['workspaces'])[ws];
  final me = _index(data['members'])['me'];
  if (ws is! String ||
      ws.isEmpty ||
      space == null ||
      me == null ||
      !_allowed(data, ws, directory: true) ||
      !_allowed(space, ws) ||
      !_allowed(me, ws)) {
    return {};
  }
  final projects = _index(data['projects']);
  final eligible = <String, JsonObject>{};
  for (final p in ProjectPackage.choices(data)) {
    final id = p['id'] as String;
    if (p['title'] != ProjectPackage.hiddenTitle && _chain(id, projects, ws)) {
      eligible[id] = projects[id]!;
    }
  }
  return eligible;
}

bool _note(
  JsonObject n,
  String id,
  Map<String, JsonObject> folders,
  String ws,
) =>
    _allowed(n, ws) &&
    (n['projectId'] == null || n['projectId'] == id) &&
    _chain(n['folderId'], folders, ws);

/// Resolve existing shell tab captions without pulling private note or stage
/// names into the AI view. Keep the actual tab/session and its ID intact.
List<JsonObject> contextCaptions(JsonObject data) {
  final ws = data['activeWs'];
  final result = <JsonObject>[];
  for (final MapEntry(key: id, value: p) in contextProjects(data).entries) {
    final folders = _index(p['labFolders']), stages = _index(p['stages']);
    JsonObject caption(JsonObject row) => {
      'id': row['id'],
      'title': ProjectPackage.reviewedTitle(row),
    };
    result.add({
      ...caption(p),
      'stagesOn': p['stagesOn'],
      'stages': [
        for (final s in stages.values)
          if (_chain(s['id'], stages, ws)) caption(s),
      ],
      'notes': [
        for (final n in _index(p['notes']).values)
          if (_note(n, id, folders, ws)) caption(n),
      ],
    });
  }
  return result;
}

ContextSelection contextChoices(JsonObject data) {
  final eligible = contextProjects(data);
  if (eligible.isEmpty) return {};
  final ws = data['activeWs'] as String;
  final tasks = <String, List<JsonObject>>{};
  final linked = ProjectPackage.linkedTaskIds(data);
  for (final t in _index(data['tasks']).values) {
    final project = t['projectId'];
    if (project is String &&
        eligible.containsKey(project) &&
        !linked.contains(t['id']) &&
        (t['list'] == null || t['list'] == 'project') &&
        _allowed(t, ws)) {
      (tasks[project] ??= []).add(t);
    }
  }
  final result = <ContextKey, ContextLine>{};
  for (final MapEntry(key: id, value: p) in eligible.entries) {
    void add(ContextKind kind, JsonObject row, [String? status]) {
      final title = ProjectPackage.reviewedTitle(row);
      if (title == ProjectPackage.hiddenTitle) return;
      result[(project: id, kind: kind, id: row['id'] as String)] = (
        kind: kind,
        title: title,
        status: status,
      );
    }

    add(ContextKind.project, p);
    final stages = _index(p['stages']), groups = _index(p['groups']);
    for (final t in tasks[id] ?? const <JsonObject>[]) {
      final stage = t['stageId'], group = t['groupId'];
      if (!_chain(stage, stages, ws) ||
          !_chain(group, groups, ws) ||
          (group != null && groups[group]?['stageId'] != stage)) {
        continue;
      }
      final status = switch (t['status']) {
        'doing' => 'В работе',
        'done' => 'Готово',
        'todo' => 'К выполнению',
        _ => null,
      };
      if (status != null) add(ContextKind.task, t, status);
    }
    final folders = _index(p['labFolders']);
    for (final n in _index(p['notes']).values) {
      if (_note(n, id, folders, ws)) {
        add(ContextKind.note, n);
      }
    }
  }
  return result;
}

typedef DemoRequest = ({String prompt, List<ContextLine> context});
typedef DemoReceipt = ({int items, int characters});
typedef DemoAdapter = DemoReceipt Function(DemoRequest request);

DemoReceipt localCheck(DemoRequest request) =>
    (items: request.context.length, characters: request.prompt.runes.length);

/// Check the exact preview again, synchronously, before crossing the adapter
/// boundary. Never silently substitute renamed items or send a partial set.
DemoReceipt checkContext(
  JsonObject data,
  String space,
  ContextSelection selected,
  String prompt, {
  DemoAdapter adapter = localCheck,
}) {
  if (space != data['activeWs'] || selected.isEmpty || prompt.trim().isEmpty) {
    throw StateError('Invalid draft');
  }
  final live = contextChoices(data);
  if (selected.entries.any((e) => live[e.key] != e.value)) {
    throw StateError('Stale context');
  }
  return adapter((
    prompt: prompt,
    context: List<ContextLine>.unmodifiable(
      selected.keys.map((key) => live[key]!),
    ),
  ));
}
