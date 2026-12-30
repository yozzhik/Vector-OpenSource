import '../data/vector_document.dart';

/// Local stage IDs are unique only within a project. No parent/child fields
/// participate in this graph. All lookups are scoped to one workspace.
typedef StageRef = ({String projectId, String stageId});

StageRef? _ref(Object? value) {
  if (value is! JsonObject) return null;
  final p = value['projectId'], s = value['stageId'];
  if (p is! String ||
      p.isEmpty ||
      s is! String ||
      s.isEmpty ||
      s == 'none' ||
      s == 'all') {
    return null;
  }
  return (projectId: p, stageId: s);
}

List<Object?> _links(JsonObject stage) {
  if (!stage.containsKey('predecessors')) return const [];
  final raw = stage['predecessors'];
  // A malformed container is one explicitly removable broken link.
  return raw is List ? raw : [raw];
}

bool stageComplete(int total, int done) => total > 0 && done == total;

typedef StageWait = ({
  StageRef? target,
  String title,
  String detail,
  bool ready,
});

/// A read-only snapshot for one selected stage. Resolve progress without
/// filtering by assignee or group. Completed stages propagate readiness only
/// after all their own predecessors have been resolved.
class StageDependencies {
  StageDependencies(JsonObject data, this.source) {
    final projects = (data['projects'] as List).whereType<JsonObject>();
    final ids = <String>{}, ambiguous = <String>{};
    for (final p in projects) {
      final id = p['id'];
      if (id is String && !ids.add(id)) ambiguous.add(id);
    }
    final duplicated = <StageRef>{};
    for (final p in projects) {
      final pid = p['id'], stages = p['stages'];
      if (pid is! String ||
          pid.isEmpty ||
          ambiguous.contains(pid) ||
          stages is! List) {
        continue;
      }
      final name = p['title']?.toString() ?? '';
      if (!_projectNames.add(name)) _sameNames.add(name);
      for (final s in stages.whereType<JsonObject>()) {
        final ref = _ref({'projectId': pid, 'stageId': s['id']});
        if (ref == null) continue;
        if (_nodes.containsKey(ref)) duplicated.add(ref);
        _nodes[ref] = s;
        _projects[ref] = p;
      }
    }
    for (final ref in duplicated) {
      _nodes.remove(ref);
    }
    final followers = _followers;
    final pending = _pending;
    for (final entry in _nodes.entries) {
      final key = entry.key;
      final links = _links(entry.value);
      pending[key] = links.length;
      for (final raw in links) {
        final previous = entry.value['predecessors'] is List ? _ref(raw) : null;
        if (previous != null) {
          (followers[previous] ??= {}).add(key);
        }
      }
    }
    // A proposed predecessor must not be a successor of the current stage.
    final queue = [source];
    for (var i = 0; i < queue.length; i++) {
      for (final next in followers[queue[i]] ?? const <StageRef>{}) {
        if (_downstream.add(next)) queue.add(next);
      }
    }
    for (final task in (data['tasks'] as List).whereType<JsonObject>()) {
      final ref = _ref(task);
      if (ref == null || !_nodes.containsKey(ref)) continue;
      _total[ref] = (_total[ref] ?? 0) + 1;
      if (task['status'] == 'done') _done[ref] = (_done[ref] ?? 0) + 1;
    }
    queue.clear();
    void check(StageRef key) {
      if (pending[key] == 0 &&
          available(key) &&
          stageComplete(_total[key] ?? 0, _done[key] ?? 0)) {
        _ready.add(key);
        queue.add(key);
      }
    }

    for (final key in _nodes.keys) {
      check(key);
    }
    // Unresolved, duplicate and cyclic edges keep their incoming count.
    for (var i = 0; i < queue.length; i++) {
      for (final next in followers[queue[i]] ?? const <StageRef>{}) {
        pending[next] = pending[next]! - 1;
        check(next);
      }
    }
    final stage = _nodes[source];
    _original = stage == null ? const [] : [..._links(stage)];
    _references = _original.map(_ref).toList();
    if (stage == null) return;
    malformed =
        stage.containsKey('predecessors') && stage['predecessors'] is! List;
    final seen = <StageRef>{};
    for (final raw in _links(stage)) {
      final ref = stage['predecessors'] is List ? _ref(raw) : null;
      final exists = ref != null && available(ref);
      final issue = ref == null
          ? 'Повреждённая ссылка'
          : !exists
          ? 'Этап удалён или недоступен'
          : ref == source
          ? 'Ссылка на этот же этап'
          : !seen.add(ref)
          ? 'Повторная связь'
          : _downstream.contains(ref)
          ? 'Циклическая связь'
          : null;
      if (ref != null) _assigned.add(ref);
      waits.add((
        target: exists && ref != source ? ref : null,
        title: ref == null ? 'Неизвестный этап' : title(ref),
        detail: issue ?? progress(ref!),
        ready: issue == null && _ready.contains(ref),
      ));
    }
  }

  final StageRef source;
  final _followers = <StageRef, Set<StageRef>>{};

  /// Breadth-first, with one concrete predecessor for each reachable stage.
  /// Only traverse accessible endpoints. A diamond yields one row per stage.
  Map<StageRef, StageRef?> following({bool project = false}) {
    final result = <StageRef, StageRef?>{};
    final queue = project
        ? choices.where((r) => r.projectId == source.projectId).toList()
        : [if (available(source)) source];
    if (project) {
      for (final ref in queue) {
        result[ref] = null;
      }
    }
    for (var i = 0; i < queue.length; i++) {
      final previous = queue[i];
      for (final ref in _followers[previous] ?? const <StageRef>{}) {
        if (ref == source || result.containsKey(ref) || !available(ref)) {
          continue;
        }
        result[ref] = previous;
        queue.add(ref);
      }
    }
    return result;
  }

  final _nodes = <StageRef, JsonObject>{}, _projects = <StageRef, JsonObject>{};
  final _projectNames = <String>{}, _sameNames = <String>{};
  final _total = <StageRef, int>{}, _done = <StageRef, int>{};
  final _downstream = <StageRef>{},
      _ready = <StageRef>{},
      _assigned = <StageRef>{};
  final waits = <StageWait>[];
  bool malformed = false;
  bool assigned(StageRef target) => _assigned.contains(target);
  final _pending = <StageRef, int>{};

  /// Readiness to start, independent of whether the stage itself is complete.
  bool canStart(StageRef ref) => available(ref) && _pending[ref] == 0;

  /// First unresolved edge in document order. Reuse this graph across the
  /// stage strip and visible task rows, including indirect blockers.
  String? blocker(StageRef ref) {
    if (canStart(ref)) return null;
    if (!available(ref)) return 'Этап недоступен';
    final stage = _nodes[ref]!;
    if (stage['predecessors'] is List) {
      for (final link in _links(stage)) {
        final previous = _ref(link);
        if (previous == null || !available(previous) || previous == ref) break;
        if (!_ready.contains(previous)) return 'Ждёт · ${title(previous)}';
      }
    }
    return 'Проверьте связи';
  }

  Iterable<StageRef> get choices => _nodes.keys.where(available);
  bool available(StageRef ref) =>
      _nodes.containsKey(ref) &&
      _projects[ref]?['stagesOn'] == true &&
      _projects[ref]?['archived'] != true;

  String title(StageRef ref) => available(ref)
      ? (_nodes[ref]?['title']?.toString() ?? 'Без названия')
      : '${ref.projectId} / ${ref.stageId}';

  String project(StageRef ref) {
    final name = _projects[ref]?['title']?.toString() ?? '';
    return _sameNames.contains(name) ? '$name · ${ref.projectId}' : name;
  }

  String progress(StageRef ref) {
    final total = _total[ref] ?? 0, done = _done[ref] ?? 0;
    if (total == 0) return 'Нет задач';
    if (done < total) return 'Выполнено $done из $total';
    return _ready.contains(ref) ? 'Выполнен' : 'Ждёт свои этапы';
  }

  String? rejection(StageRef target) {
    if (!available(source) || !available(target)) return 'Этап недоступен';
    if (target == source) return 'Нельзя выбрать сам этап';
    if (assigned(target)) return 'Уже добавлен';
    if (_downstream.contains(target)) return 'Возникнет цикл';
    return null;
  }

  bool unchanged(StageDependencies other) {
    final stage = _nodes[source];
    if (stage == null || !identical(stage, other._nodes[source])) return false;
    final current = _links(stage);
    return other.malformed == malformed &&
        current.length == _original.length &&
        current.asMap().entries.every(
          (e) =>
              identical(e.value, _original[e.key]) &&
              _ref(e.value) == _references[e.key],
        );
  }

  late final List<Object?> _original;
  late final List<StageRef?> _references;
}

/// Validate again at commit time, never resolve by name or mutate tasks.
/// Supplying an index replaces that exact item, or removes it for a null
/// target. The returned rollback also restores a missing key or malformed data.
void Function() editStageDependency(
  JsonObject data, {
  required String spaceId,
  required StageDependencies snapshot,
  int? index,
  StageRef? target,
}) {
  if (data['activeWs'] != spaceId) throw StateError('Пространство изменилось');
  final graph = StageDependencies(data, snapshot.source);
  if (!snapshot.unchanged(graph)) throw StateError('Этап или связи изменились');
  final stage = graph._nodes[snapshot.source]!;
  final next = [..._links(stage)];
  if (index != null && (index < 0 || index >= next.length)) {
    throw StateError('Связь недоступна');
  }
  if (index == null && graph.malformed) {
    throw StateError('Сначала замените или снимите повреждённую связь');
  }
  if (target != null) {
    final error = graph.rejection(target);
    if (error != null) throw StateError(error);
    final entry = <String, dynamic>{
      'projectId': target.projectId,
      'stageId': target.stageId,
    };
    if (index == null) {
      next.add(entry);
    } else {
      next[index] = entry;
    }
  } else if (index != null) {
    next.removeAt(index);
  } else {
    throw StateError('Выберите предшествующий этап');
  }
  final had = stage.containsKey('predecessors'), old = stage['predecessors'];
  stage['predecessors'] = next;
  return () {
    if (!identical(stage['predecessors'], next)) return;
    if (had) {
      stage['predecessors'] = old;
    } else {
      stage.remove('predecessors');
    }
  };
}
