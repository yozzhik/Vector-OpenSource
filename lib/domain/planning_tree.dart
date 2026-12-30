import 'dart:math';

import '../data/vector_document.dart';
import 'stage_dependencies.dart';

part 'planning_review.dart';

/// Pure operations on the global planning tree of the HTML prototype
/// (`interface/features/planning/planning.js`).
///
/// A node keeps its original JSON fields: `id`, `parent`, `title`, `done`,
/// `due`, `result`, `x`, `y` and optional links `projectId`/`taskId`. The
/// optional `purpose` and `actualResult` belong to this node in this plan. Every
/// operation changes only the fields it is asked to change and keeps unknown
/// fields. Project and task links are independent, as in the prototype
/// selects; operations never fill one link from the other.
///
/// Corrupted input is never deleted silently:
/// - a missing or non-list `planning` is read as an empty list; mutations
///   refuse a non-list value instead of replacing it;
/// - non-map entries stay in the raw list and are ignored by operations;
/// - duplicate IDs make a target ambiguous, so the operation refuses it;
/// - nodes with a missing parent stay editable; on delete their children
///   become roots instead of inheriting a dangling or cyclic parent.
const planningGoalTitle = 'Новая цель';
const planningActionTitle = 'Новое действие';

/// Minimum free coordinates the prototype applies to a dragged map node.
const planningMinX = 20;
const planningMinY = 30;

enum PlanningChangeKind { create, update, delete, position }

final Object _absent = Object();

/// State of a node link (`projectId` or `taskId`) in the active space.
///
/// Deleted objects do not remove the goal or its link: the goal keeps the
/// original ID and [available] becomes false, so the interface can show the
/// link as unavailable. An undo of the deletion with the same ID makes it
/// available again. An archived project still exists and stays available
/// with [archived] set, as in the prototype select.
class PlanningLinkStatus {
  const PlanningLinkStatus({
    required this.id,
    required this.available,
    this.archived = false,
    this.target,
  });

  final String id;
  final bool available;
  final bool archived;
  final JsonObject? target;
}

/// Legacy branches linked just a project. A task with its own project link
/// is still an action. New project branches keep their role if a task is added.
bool isPlanningProjectBranch(JsonObject node) =>
    node['parent'] != null &&
    node['projectId'] is String &&
    node['projectId'] != '' &&
    (node['projectBranch'] == true ||
        node['taskId'] == null ||
        node['taskId'] == '');

/// Resolves the `projectId` link of [node] in the active space of [data].
/// Returns null when the link is absent, null or empty. A non-string stored
/// value is reported as unavailable with its text form, without changing it.
PlanningLinkStatus? planningProjectLink(JsonObject data, JsonObject node) =>
    _linkStatus(data, node, 'projectId', 'projects', checkArchived: true);

/// Resolves the `taskId` link of [node] in the active space of [data].
/// Returns null when the link is absent, null or empty.
PlanningLinkStatus? planningTaskLink(JsonObject data, JsonObject node) =>
    _linkStatus(data, node, 'taskId', 'tasks', checkArchived: false);

PlanningLinkStatus? _linkStatus(
  JsonObject data,
  JsonObject node,
  String field,
  String targets, {
  required bool checkArchived,
}) {
  final raw = node[field];
  if (raw == null || (raw is String && raw.isEmpty)) return null;
  final id = raw is String ? raw : '$raw';
  if (raw is! String) return PlanningLinkStatus(id: id, available: false);
  JsonObject? target;
  final list = data[targets];
  if (list is List) {
    for (final item in list) {
      if (item is JsonObject && item['id'] == id) {
        target = item;
        break;
      }
    }
  }
  if (target == null) return PlanningLinkStatus(id: id, available: false);
  return PlanningLinkStatus(
    id: id,
    available: true,
    target: target,
    archived: checkArchived && target['archived'] == true,
  );
}

/// Selected action first, ultimate goal last. A broken or circular chain
/// has no trustworthy goal. Do not repair imported data while displaying it.
List<JsonObject> planningPath(Map<String, JsonObject> nodes, String? id) {
  final path = <JsonObject>[];
  final seen = <String>{};
  Object? cursor = id;
  while (cursor is String && seen.add(cursor)) {
    final node = nodes[cursor];
    if (node == null) break;
    path.add(node);
    cursor = node['parent'];
    if (cursor == null) return path;
  }
  return const [];
}

/// A task's stage belongs to its own project, which can differ from the
/// independent project link on the planning node. Never infer a stage by name.
({JsonObject? project, JsonObject? stage}) planningTaskContext(
  JsonObject data,
  JsonObject task,
) {
  final project = planningProjectLink(data, task)?.target;
  final stages = project?['stages'];
  final id = task['stageId'];
  final stage =
      project?['stagesOn'] == true &&
          stages is List &&
          id is String &&
          id.isNotEmpty &&
          id != 'none'
      ? stages.whereType<JsonObject>().where((s) => s['id'] == id).firstOrNull
      : null;
  return (project: project, stage: stage);
}

/// One discrete operation and the exact values it replaced, so an undo
/// touches only this operation.
class PlanningChange {
  PlanningChange._({
    required this.spaceId,
    required this.nodeId,
    required this.kind,
    Map<String, Object?>? previous,
    Map<String, Object?>? written,
    this.removedNode,
    this.removedIndex,
    List<({Object? id, Object? before, Object? after})>? childParents,
  }) : _previous = previous ?? const {},
       _written = written ?? const {},
       _childParents = childParents ?? const [];

  final String spaceId;
  final String nodeId;
  final PlanningChangeKind kind;

  /// Field values before the operation; `_absent` means the key was missing.
  final Map<String, Object?> _previous;

  /// Values written by the operation.
  final Map<String, Object?> _written;

  /// Deleted node and its place in the list; restored by an undo.
  final Map<String, dynamic>? removedNode;
  final int? removedIndex;
  final List<({Object? id, Object? before, Object? after})> _childParents;

  /// True while [data] still shows the result of this operation in the same
  /// active space. A newer edit makes it false.
  bool isCurrent(JsonObject data) {
    if (data['activeWs'] != spaceId) return false;
    final raw = data['planning'];
    if (raw is! List) return false;
    switch (kind) {
      case PlanningChangeKind.create:
      case PlanningChangeKind.update:
      case PlanningChangeKind.position:
        final node = _uniqueNode(raw, nodeId);
        if (node == null) return false;
        for (final entry in _written.entries) {
          final expected = entry.value;
          if (identical(expected, _absent)) {
            if (node.containsKey(entry.key)) return false;
          } else if (!node.containsKey(entry.key) ||
              node[entry.key] != expected) {
            return false;
          }
        }
        return true;
      case PlanningChangeKind.delete:
        if (raw.any((item) => item is JsonObject && item['id'] == nodeId)) {
          return false;
        }
        for (final change in _childParents) {
          final child = _uniqueNode(raw, change.id);
          if (child == null ||
              !child.containsKey('parent') ||
              child['parent'] != change.after) {
            return false;
          }
        }
        return true;
    }
  }

  @override
  String toString() => 'PlanningChange($spaceId/$nodeId: ${kind.name})';
}

/// Valid node maps of [data]. A missing or damaged list reads as empty; raw
/// data is not modified.
List<JsonObject> planningNodes(JsonObject data) {
  final raw = data['planning'];
  if (raw is! List) return const [];
  return [
    for (final item in raw)
      if (item is JsonObject) item,
  ];
}

/// Adds a root goal or a child action at the end of the plan, like `planAdd`.
/// [id] must be unique; when omitted, [idGenerator] or a prototype-like ID is
/// used and checked for collisions.
PlanningChange createPlanningNode(
  JsonObject data, {
  required String spaceId,
  String? parentId,
  String? id,
  String? title,
  String? projectId,
  String Function()? idGenerator,
}) {
  if (data['activeWs'] != spaceId) {
    throw StateError('Пространство $spaceId не активно');
  }
  final raw = data['planning'];
  if (raw != null && raw is! List) {
    throw StateError('Список планирования повреждён');
  }
  final list = raw is List ? raw : const <dynamic>[];
  if (parentId != null) _findOne(list, parentId, 'Родитель');
  if (projectId != null) {
    final projects = data['projects'];
    if (projects is! List || projectId.isEmpty) {
      throw StateError('Проект недоступен');
    }
    final project = _findOne(projects, projectId, 'Проект');
    final name = project['title']?.toString().trim() ?? '';
    title ??= name.isEmpty ? 'Без названия' : name;
  }
  final nodeId = id ?? _generateId(list, idGenerator);
  if (nodeId.isEmpty) {
    throw ArgumentError.value(nodeId, 'id', 'Пустой ID узла');
  }
  if (list.any((item) => item is JsonObject && item['id'] == nodeId)) {
    throw StateError('Узел $nodeId уже существует');
  }
  final node = <String, dynamic>{
    'id': nodeId,
    'parent': parentId,
    if (projectId != null) ...{'projectId': projectId, 'projectBranch': true},
    'title':
        title ?? (parentId == null ? planningGoalTitle : planningActionTitle),
    'done': false,
  };
  if (raw is List) {
    raw.add(node);
  } else {
    data['planning'] = <dynamic>[node];
  }
  return PlanningChange._(
    spaceId: spaceId,
    nodeId: nodeId,
    kind: PlanningChangeKind.create,
    written: Map<String, Object?>.of(node),
  );
}

/// Changes the title. An empty title is kept as given.
PlanningChange renamePlanningNode(
  JsonObject data, {
  required String spaceId,
  required String nodeId,
  required String title,
}) => _updateField(data, spaceId, nodeId, 'title', title);

/// Changes the result criterion. An empty value is kept as given.
PlanningChange setPlanningNodeResult(
  JsonObject data, {
  required String spaceId,
  required String nodeId,
  required String result,
}) => _updateField(data, spaceId, nodeId, 'result', result);

/// Keep a project's contribution to each goal separate from its description.
PlanningChange setPlanningNodePurpose(
  JsonObject data, {
  required String spaceId,
  required String nodeId,
  required String purpose,
}) => _updateField(data, spaceId, nodeId, 'purpose', purpose);

/// Recording an observation must not mark the node done or change its target.
PlanningChange setPlanningNodeActualResult(
  JsonObject data, {
  required String spaceId,
  required String nodeId,
  required String actualResult,
}) => _updateField(data, spaceId, nodeId, 'actualResult', actualResult);

/// Changes the due date value. The prototype stores the date input value as
/// a string; an empty string or null means no due date for the timeline.
/// Free map coordinates `x` and `y` are not touched.
PlanningChange setPlanningNodeDue(
  JsonObject data, {
  required String spaceId,
  required String nodeId,
  required String? due,
}) => _updateField(data, spaceId, nodeId, 'due', due);

/// Changes the done mark.
PlanningChange setPlanningNodeDone(
  JsonObject data, {
  required String spaceId,
  required String nodeId,
  required bool done,
}) => _updateField(data, spaceId, nodeId, 'done', done);

/// Links the node to a project of the active space. Null or an empty string
/// removes the link. The task link is not changed. A project ID that does
/// not exist in the active space is rejected without changes; removing a
/// stale link works even when the project no longer exists.
PlanningChange setPlanningNodeProject(
  JsonObject data, {
  required String spaceId,
  required String nodeId,
  required String? projectId,
}) => _setLink(
  data,
  spaceId,
  nodeId,
  field: 'projectId',
  targetId: projectId,
  targets: 'projects',
  label: 'Проект',
);

/// Links the node to a task of the active space. Null or an empty string
/// removes the link. The project link is not changed, even when the task
/// belongs to a project.
PlanningChange setPlanningNodeTask(
  JsonObject data, {
  required String spaceId,
  required String nodeId,
  required String? taskId,
}) => _setLink(
  data,
  spaceId,
  nodeId,
  field: 'taskId',
  targetId: taskId,
  targets: 'tasks',
  label: 'Задача',
);

/// Moves a map node to [x], [y]. Non-finite coordinates are rejected without
/// changes; finite ones are clamped to the prototype bounds (20 and 30).
PlanningChange movePlanningNode(
  JsonObject data, {
  required String spaceId,
  required String nodeId,
  required num x,
  required num y,
}) {
  if (!x.isFinite || !y.isFinite) {
    throw ArgumentError('Координаты узла должны быть конечными числами');
  }
  final list = _planningList(data, spaceId, create: false);
  final node = _findOne(list, nodeId, 'Узел');
  final nx = x < planningMinX ? planningMinX : x;
  final ny = y < planningMinY ? planningMinY : y;
  final previous = <String, Object?>{
    'x': node.containsKey('x') ? node['x'] : _absent,
    'y': node.containsKey('y') ? node['y'] : _absent,
  };
  node['x'] = nx;
  node['y'] = ny;
  return PlanningChange._(
    spaceId: spaceId,
    nodeId: nodeId,
    kind: PlanningChangeKind.position,
    previous: previous,
    written: {'x': nx, 'y': ny},
  );
}

/// Auto-arrange clears only explicit coordinates in one pass. A failed
/// write must not overwrite a later drag, or touch a different workspace.
void Function() resetPlanningPositions(
  JsonObject data, {
  required String spaceId,
}) {
  final list = _planningList(data, spaceId, create: false);
  final previous = <JsonObject, JsonObject>{};
  for (final node in list.whereType<JsonObject>()) {
    if (!node.containsKey('x') && !node.containsKey('y')) continue;
    previous[node] = {
      if (node.containsKey('x')) 'x': node.remove('x'),
      if (node.containsKey('y')) 'y': node.remove('y'),
    };
  }
  return () {
    if (data['activeWs'] != spaceId || !identical(data['planning'], list)) {
      return;
    }
    for (final node in list.whereType<JsonObject>()) {
      final old = previous[node];
      if (old != null && !node.containsKey('x') && !node.containsKey('y')) {
        node.addAll(old);
      }
    }
  };
}

/// Deletes the node and keeps its branch. Direct children move to the parent
/// of the deleted node; for a root goal they become root goals. Other nodes
/// keep their order and fields.
PlanningChange deletePlanningNode(
  JsonObject data, {
  required String spaceId,
  required String nodeId,
}) {
  final list = _planningList(data, spaceId, create: false);
  final node = _findOne(list, nodeId, 'Узел');
  final index = list.indexOf(node);
  final rawParent = node['parent'];
  final changes = <({JsonObject node, Object? id, Object? after})>[];
  for (final item in list) {
    if (item is! JsonObject || identical(item, node)) continue;
    if (item['parent'] != nodeId) continue;
    changes.add((
      node: item,
      id: item['id'],
      after: _promotedParent(list, rawParent, item['id'], nodeId),
    ));
  }
  for (final change in changes) {
    change.node['parent'] = change.after;
  }
  final removed = Map<String, dynamic>.of(node);
  list.removeAt(index);
  return PlanningChange._(
    spaceId: spaceId,
    nodeId: nodeId,
    kind: PlanningChangeKind.delete,
    removedNode: removed,
    removedIndex: index,
    childParents: [
      for (final change in changes)
        (id: change.id, before: nodeId, after: change.after),
    ],
  );
}

/// Restores [change]. Returns false and does nothing when a newer edit has
/// replaced its result or the active space is a different one.
bool undoPlanningChange(JsonObject data, PlanningChange change) {
  if (!change.isCurrent(data)) return false;
  final raw = data['planning'] as List;
  switch (change.kind) {
    case PlanningChangeKind.create:
      final node = _uniqueNode(raw, change.nodeId);
      if (node == null) return false;
      raw.remove(node);
      return true;
    case PlanningChangeKind.update:
    case PlanningChangeKind.position:
      final node = _uniqueNode(raw, change.nodeId);
      if (node == null) return false;
      for (final entry in change._previous.entries) {
        if (identical(entry.value, _absent)) {
          node.remove(entry.key);
        } else {
          node[entry.key] = entry.value;
        }
      }
      return true;
    case PlanningChangeKind.delete:
      final index = (change.removedIndex ?? 0).clamp(0, raw.length);
      raw.insert(index, Map<String, dynamic>.of(change.removedNode!));
      for (final childChange in change._childParents) {
        final child = _uniqueNode(raw, childChange.id);
        if (child == null) return false;
        child['parent'] = childChange.before;
      }
      return true;
  }
}

/// Runs [operation] and returns the rollback of that single operation. The
/// rollback reports whether it was applied (see [undoPlanningChange]).
bool Function() runPlanningChange(
  JsonObject data,
  PlanningChange Function(JsonObject data) operation,
) {
  final change = operation(data);
  return () => undoPlanningChange(data, change);
}

PlanningChange _setLink(
  JsonObject data,
  String spaceId,
  String nodeId, {
  required String field,
  required String? targetId,
  required String targets,
  required String label,
}) {
  final list = _planningList(data, spaceId, create: false);
  final node = _findOne(list, nodeId, 'Узел');
  final previous = node.containsKey(field) ? node[field] : _absent;
  if (targetId == null || targetId.isEmpty) {
    node.remove(field);
    return PlanningChange._(
      spaceId: spaceId,
      nodeId: nodeId,
      kind: PlanningChangeKind.update,
      previous: {field: previous},
      written: {field: _absent},
    );
  }
  if (!_hasTarget(data, targets, targetId)) {
    throw StateError('$label $targetId не найден');
  }
  node[field] = targetId;
  return PlanningChange._(
    spaceId: spaceId,
    nodeId: nodeId,
    kind: PlanningChangeKind.update,
    previous: {field: previous},
    written: {field: targetId},
  );
}

bool _hasTarget(JsonObject data, String field, String id) {
  final list = data[field];
  if (list is! List) return false;
  return list.any((item) => item is JsonObject && item['id'] == id);
}

PlanningChange _updateField(
  JsonObject data,
  String spaceId,
  String nodeId,
  String field,
  Object? value,
) {
  final list = _planningList(data, spaceId, create: false);
  final node = _findOne(list, nodeId, 'Узел');
  final previous = node.containsKey(field) ? node[field] : _absent;
  node[field] = value;
  return PlanningChange._(
    spaceId: spaceId,
    nodeId: nodeId,
    kind: PlanningChangeKind.update,
    previous: {field: previous},
    written: {field: value},
  );
}

List<dynamic> _planningList(
  JsonObject data,
  String spaceId, {
  required bool create,
}) {
  if (data['activeWs'] != spaceId) {
    throw StateError('Пространство $spaceId не активно');
  }
  final raw = data['planning'];
  if (raw == null) {
    if (!create) return const [];
    final list = <dynamic>[];
    data['planning'] = list;
    return list;
  }
  if (raw is! List) {
    throw StateError('Список планирования повреждён');
  }
  return raw;
}

/// The node with [id], or null when there is none or the ID is duplicated.
JsonObject? _uniqueNode(List<dynamic> list, Object? id) {
  JsonObject? found;
  for (final item in list) {
    if (item is! JsonObject || item['id'] != id) continue;
    if (found != null) return null;
    found = item;
  }
  return found;
}

JsonObject _findOne(List<dynamic> list, Object? id, String what) {
  JsonObject? found;
  var count = 0;
  for (final item in list) {
    if (item is! JsonObject || item['id'] != id) continue;
    count++;
    found = item;
  }
  if (count == 0) throw StateError('$what $id не найден');
  if (count > 1) throw StateError('$what $id встречается несколько раз');
  return found!;
}

/// Parent for a child of the deleted node: the parent of the deleted node
/// when it exists and does not create a dangling or cyclic link, otherwise
/// null (a root goal). Uses an iterative walk, so deep trees are safe.
Object? _promotedParent(
  List<dynamic> list,
  Object? rawParent,
  Object? childId,
  Object? deletedId,
) {
  if (rawParent is! String || rawParent.isEmpty) return null;
  if (_uniqueNode(list, rawParent) == null) return null;
  final seen = <Object?>{};
  Object? current = rawParent;
  while (true) {
    if (current == childId || current == deletedId) return null;
    if (!seen.add(current)) return null;
    final next = _uniqueNode(list, current)?['parent'];
    if (next is! String || next.isEmpty) return rawParent;
    current = next;
  }
}

String _generateId(List<dynamic> list, String Function()? generator) {
  for (var attempt = 0; attempt < 32; attempt++) {
    final candidate = generator != null ? generator() : _defaultId();
    if (candidate.isEmpty) {
      throw StateError('Генератор ID вернул пустой ID');
    }
    if (!list.any((item) => item is JsonObject && item['id'] == candidate)) {
      return candidate;
    }
  }
  throw StateError('Не удалось подобрать уникальный ID узла');
}

String _defaultId() {
  final random = Random();
  const chars = 'abcdefghijklmnopqrstuvwxyz0123456789';
  final suffix = String.fromCharCodes([
    for (var i = 0; i < 5; i++) chars.codeUnitAt(random.nextInt(chars.length)),
  ]);
  final time = DateTime.now().millisecondsSinceEpoch.toRadixString(36);
  final tail = time.length <= 3 ? time : time.substring(time.length - 3);
  return 'plan$suffix$tail';
}
