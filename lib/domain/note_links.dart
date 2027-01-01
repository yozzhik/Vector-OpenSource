import 'dart:math' as math;

import '../data/vector_document.dart';
import 'note_markdown.dart';
import 'markdown_tokens.dart';

part 'note_mentions.dart';

/// Imported Markdown is data. Never fall back to a title in another project,
/// typed file/task IDs or a similarly named attachment from this workspace.
Map<String, String>? importedBindings(JsonObject project, JsonObject? note) {
  final meta = note?['mdImport'];
  if (meta == null) return null;
  final refs = meta is Map ? meta['links'] : null;
  if (refs is! Map) return const {};
  final prefix = 'note:${Uri.encodeComponent(project['id'].toString())}:';
  return {
    for (final e in refs.entries)
      if (e.key is String && e.value is String)
        e.key as String: prefix + Uri.encodeComponent(e.value as String),
  };
}

Iterable<String> labReferenceTargets(
  JsonObject project,
  JsonObject note,
) sync* {
  final text = note['body']?.toString() ?? '';
  final bindings = importedBindings(project, note);
  if (bindings == null) {
    for (final m in labWikiLink.allMatches(text)) {
      yield m[1]!.trim();
    }
  } else if (bindings.isNotEmpty) {
    for (final m in importedReferences(text)) {
      if (bindings[m[0]] case final id?) yield id;
    }
  }
}

typedef NoteRef = ({JsonObject project, JsonObject note});

enum LabTargetType { project, note, stage, task, file }

typedef LabTarget = ({
  LabTargetType type,
  String id,
  String title,
  String key,
  JsonObject project,
  JsonObject? item,
});

typedef LabGraphData = ({List<LabTarget> nodes, List<(String, String)> edges});

// Wiki delimiters and colons inside IDs must not change the target.
String qualifiedLabId(LabTarget target) =>
    '${target.type.name}:${Uri.encodeComponent(target.project['id'].toString())}:${Uri.encodeComponent(target.id)}';

String labReference(LabTarget target) {
  final cleaned = target.title.replaceAll(RegExp(r'[\[\]|\r\n]'), '').trim();
  final label = cleaned.isEmpty ? 'Без названия' : cleaned;
  final address = switch (target.type) {
    LabTargetType.stage ||
    LabTargetType.note ||
    LabTargetType.file => qualifiedLabId(target),
    _ => '${target.type.name}:${target.id}',
  };
  return '[[$address|$label]]';
}

final typedLabId = RegExp(r'^(note|stage|project|task|file):');

String labNorm(String value) => value.toLowerCase().replaceAll('ё', 'е');

/// Cheap identity fingerprint of everything [NoteLinks] reads: the lists,
/// their lengths and the identity of each item and of the fields it indexes.
/// Two fingerprints are compared with [sameLabSources]. Building it costs a
/// walk over the items, far less than rebuilding the index.
List<Object?> labSourcesFingerprint(
  Iterable<JsonObject> projects,
  Iterable<JsonObject> tasks, {
  bool workspace = false,
}) {
  final fingerprint = <Object?>[];
  for (final project in projects) {
    fingerprint
      ..add(project)
      ..add(project['id'])
      ..add(project['title']);
    if (workspace) {
      final members = project['members'];
      fingerprint
        ..add(_available(project))
        ..add(members is List && members.contains('me'));
    }
    for (final field in ['notes', 'stages', 'attachments']) {
      // Only the length and the items: callers may pass a fresh view of
      // the same list (for example `List.cast()`), which changes nothing.
      final raw = project[field] as List? ?? const [];
      fingerprint.add(raw.length);
      for (final item in raw) {
        fingerprint.add(item);
        if (item is! JsonObject) continue;
        fingerprint
          ..add(item['id'])
          ..add(item[field == 'attachments' ? 'name' : 'title']);
        if (workspace) fingerprint.add(_available(item));
        if (field == 'notes') {
          fingerprint.add(item['body']);
          final meta = item['mdImport'];
          if (workspace) {
            fingerprint.add(meta != null);
            if (meta is Map && meta['links'] is Map) {
              final bindings = meta['links'] as Map;
              fingerprint.add(bindings.length);
              for (final entry in bindings.entries) {
                fingerprint
                  ..add(entry.key)
                  ..add(entry.value);
              }
            }
          }
        }
      }
    }
  }
  // Tasks as well: the caller's list object is not part of the identity.
  fingerprint.add(tasks.length);
  for (final task in tasks) {
    if (workspace) fingerprint.add(_available(task));
    fingerprint
      ..add(task)
      ..add(task['id'])
      ..add(task['title'])
      ..add(task['projectId']);
  }
  return fingerprint;
}

bool sameLabSources(List<Object?> a, List<Object?> b) {
  if (a.length != b.length) return false;
  for (var i = 0; i < a.length; i++) {
    if (!identical(a[i], b[i])) return false;
  }
  return true;
}

final labWikiLink = RegExp(r'\[\[([^\]|]+)(?:\|[^\]]+)?\]\]');

/// A title-only lookup for the editor. Each target occurs once in each
/// character bucket, in the same project-first order as the link resolver.
/// An empty prefix reads just the visible rows. Refinements never read bodies.
class _LabTitleIndex {
  _LabTitleIndex(this.rows) {
    for (final (i, row) in rows.indexed) {
      final name = labNorm(row.title);
      names.add(name);
      for (final unit in name.codeUnits.toSet()) {
        (letters[unit] ??= []).add(i);
      }
    }
  }
  final List<LabTarget> rows;
  final names = <String>[];
  final letters = <int, List<int>>{};

  Iterable<LabTarget> matches(String query) sync* {
    final q = labNorm(query);
    if (q.isEmpty) {
      yield* rows;
      return;
    }
    List<int>? smallest;
    for (final unit in q.codeUnits) {
      final hits = letters[unit];
      if (hits == null) return;
      if (smallest == null || hits.length < smallest.length) smallest = hits;
    }
    for (final i in smallest!) {
      if (names[i].contains(q)) yield rows[i];
    }
  }
}

/// Resolves Markdown wiki links against projects, notes, stages, tasks and
/// files of every project. Rules follow buildLabTargets/resolveLink in
/// the original Vector notes implementation.
class NoteLinks {
  NoteLinks(
    Iterable<JsonObject> projects, {
    Iterable<JsonObject> tasks = const [],
    this.workspace = false,
  }) : _projects = projects.toList(),
       _tasks = tasks.toList() {
    if (workspace) {
      for (final p in _uniqueVisible(_projects)) {
        final members = p['members'];
        if (members is! List || !members.contains('me')) continue;
        _permitted.add(p);
        _permitted.addAll(
          _uniqueVisible(
            (p['notes'] as List? ?? const []).whereType<JsonObject>(),
          ),
        );
      }
    }
    for (final p in _projects) {
      if (workspace && !_permitted.contains(p)) continue;
      for (final n
          in (p['notes'] as List? ?? const []).whereType<JsonObject>()) {
        if (!workspace || _permitted.contains(n)) {
          _collect((project: p, note: n));
        }
      }
    }
  }

  final bool workspace;
  final _permitted = <JsonObject>{};
  bool _allowed(LabTarget t) =>
      !workspace ||
      _permitted.contains(t.project) &&
          (t.type == LabTargetType.note
              ? _permitted.contains(t.item)
              : t.item == null || _available(t.item!));

  final List<JsonObject> _projects;
  final List<JsonObject> _tasks;
  final _incoming = <NoteRef, Map<NoteRef, List<NoteMention>>>{};
  final _targetCache = <JsonObject, List<LabTarget>>{};
  final _indexCache =
      <
        JsonObject,
        ({Map<String, LabTarget> ids, Map<String, LabTarget> names})
      >{};

  List<LabTarget> _buildTargets(JsonObject project) {
    final ordered = [
      project,
      ..._projects.where((p) => !identical(p, project)),
    ];
    final list = <LabTarget>[];
    for (final p in ordered) {
      final pid = p['id'];
      list.add((
        type: LabTargetType.project,
        id: pid.toString(),
        title: p['title']?.toString() ?? '',
        key: 'project:$pid',
        project: p,
        item: p,
      ));
      for (final n in (p['notes'] as List? ?? const []).cast<JsonObject>()) {
        list.add((
          type: LabTargetType.note,
          id: n['id'].toString(),
          title: n['title']?.toString() ?? '',
          key: 'note:$pid:${n['id']}',
          project: p,
          item: n,
        ));
      }
      for (final s in (p['stages'] as List? ?? const []).cast<JsonObject>()) {
        list.add((
          type: LabTargetType.stage,
          id: s['id'].toString(),
          title: s['title']?.toString() ?? '',
          key: 'stage:$pid:${s['id']}',
          project: p,
          item: s,
        ));
      }
      for (final t in _tasks.where((t) => t['projectId'] == pid)) {
        list.add((
          type: LabTargetType.task,
          id: t['id'].toString(),
          title: t['title']?.toString() ?? '',
          key: 'task:$pid:${t['id']}',
          project: p,
          item: t,
        ));
      }
      for (final f
          in (p['attachments'] as List? ?? const []).cast<JsonObject>()) {
        list.add((
          type: LabTargetType.file,
          id: f['id'].toString(),
          title: f['name']?.toString() ?? '',
          key: 'file:$pid:${f['id']}',
          project: p,
          item: f,
        ));
      }
    }
    return list;
  }

  final _suggestions = <JsonObject, _LabTitleIndex>{};

  List<LabTarget> suggest(JsonObject project, String query) {
    final index = _suggestions[project] ??= _LabTitleIndex(
      targetsFrom(project),
    );
    return index
        .matches(query)
        .where((row) {
          if (!workspace) return true;
          final members = row.project['members'];
          return _available(row.project) &&
              members is List &&
              members.contains('me') &&
              (row.item == null || _available(row.item!));
        })
        .take(8)
        .toList();
  }

  List<LabTarget> targetsFrom(JsonObject project) =>
      _allTargets(project).where(_allowed).toList();

  List<LabTarget> _allTargets(JsonObject project) =>
      _targetCache[project] ??= _buildTargets(project);

  ({Map<String, LabTarget> ids, Map<String, LabTarget> names}) _index(
    JsonObject project,
  ) {
    final cached = _indexCache[project];
    if (cached != null) return cached;
    final ids = <String, LabTarget>{}, names = <String, LabTarget>{};
    for (final t in _allTargets(project)) {
      final idKey = '${t.type.name}:${t.id}';
      ids.putIfAbsent(idKey, () => t);
      if (t.type == LabTargetType.note ||
          t.type == LabTargetType.stage ||
          t.type == LabTargetType.file) {
        ids[qualifiedLabId(t)] = t;
      }
      names.putIfAbsent(labNorm(t.title), () => t);
    }
    return _indexCache[project] = (ids: ids, names: names);
  }

  bool containsTarget(LabTarget target) =>
      _allowed(target) &&
      _allTargets(target.project).any((t) => t == target) &&
      _projects.contains(target.project);

  bool hasName(JsonObject project, String title) =>
      _index(project).names.containsKey(labNorm(title));

  LabTarget? resolveTarget(JsonObject project, String target) {
    final index = _index(project);
    // Resolve before enforcing visibility. Losing access must not silently
    // retarget a saved reference to another note with the same title.
    final result = typedLabId.hasMatch(target)
        ? index.ids[target]
        : index.names[labNorm(target)];
    return result != null && _allowed(result) ? result : null;
  }

  /// Resolves only note targets for backlinks and note-to-note navigation.
  NoteRef? resolve(JsonObject project, String target) {
    final t = resolveTarget(project, target);
    if (t == null || t.type != LabTargetType.note) return null;
    return (project: t.project, note: t.item!);
  }

  List<NoteRef> incoming(JsonObject project, JsonObject note) =>
      _incoming[(project: project, note: note)]?.keys.toList() ?? const [];

  NoteMention firstMention(
    JsonObject project,
    JsonObject note,
    NoteRef source,
  ) => _incoming[(project: project, note: note)]![source]!.first;

  List<NoteMention> mentions(JsonObject project, JsonObject note) =>
      _incoming[(project: project, note: note)]?.values
          .expand((rows) => rows)
          .toList() ??
      const [];

  /// Actual resolved links from notes of [project] to any lab target.
  LabGraphData graph(JsonObject project) {
    final nodes = <String, LabTarget>{};
    final edges = <String, (String, String)>{};
    void add(LabTarget t) => nodes.putIfAbsent(t.key, () => t);
    for (final n
        in (project['notes'] as List? ?? const []).cast<JsonObject>()) {
      if (workspace &&
          (!_permitted.contains(project) || !_permitted.contains(n))) {
        continue;
      }
      final source = (
        type: LabTargetType.note,
        id: n['id'].toString(),
        title: n['title']?.toString() ?? '',
        key: 'note:${project['id']}:${n['id']}',
        project: project,
        item: n,
      );
      add(source);
      for (final id in labReferenceTargets(project, n)) {
        final target = resolveTarget(project, id);
        if (target == null || target.key == source.key) continue;
        add(target);
        edges.putIfAbsent(
          '${source.key} ${target.key}',
          () => (source.key, target.key),
        );
      }
    }
    return (nodes: nodes.values.toList(), edges: edges.values.toList());
  }
}
