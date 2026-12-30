part of 'planning_tree.dart';

/// The comparison is an explicit user decision on this exact result.
/// The text fields never imply success, failure, or a task status.
enum ReviewState {
  unset,
  adjust,
  keep,
  actualChanged,
  criterionChanged,
  linkChanged,
}

typedef ReviewTarget = ({StageRef? stage, String? taskId, String? nodeId});
typedef ReviewStep = ({ReviewTarget target, String title, String reason});
typedef ReviewBasis = ({
  String criterion,
  String actual,
  String? projectId,
  String? taskId,
  StageRef? stage,
});

ReviewBasis reviewBasis(JsonObject data, JsonObject node) {
  final task = planningTaskLink(data, node)?.target;
  final project = task?['projectId'], stage = task?['stageId'];
  return (
    criterion: node['result']?.toString() ?? '',
    actual: node['actualResult']?.toString() ?? '',
    projectId: node['projectId']?.toString(),
    taskId: node['taskId']?.toString(),
    stage: project is String && stage is String && stage.isNotEmpty
        ? (projectId: project, stageId: stage)
        : null,
  );
}

ReviewState reviewState(JsonObject node, ReviewBasis basis) {
  final saved = node['planReview'];
  if (saved is! JsonObject || saved['adjust'] is! bool) {
    return ReviewState.unset;
  }
  if (saved['projectId'] != basis.projectId ||
      saved['taskId'] != basis.taskId ||
      saved['stageProject'] != basis.stage?.projectId ||
      saved['stageId'] != basis.stage?.stageId) {
    return ReviewState.linkChanged;
  }
  if (saved['actual'] != basis.actual) return ReviewState.actualChanged;
  if (saved['criterion'] != basis.criterion) {
    return ReviewState.criterionChanged;
  }
  return saved['adjust'] == true ? ReviewState.adjust : ReviewState.keep;
}

PlanningChange setPlanningReview(
  JsonObject data, {
  required String spaceId,
  required String nodeId,
  required ReviewBasis basis,
  required bool adjust,
}) {
  final node = _findOne(
    _planningList(data, spaceId, create: false),
    nodeId,
    'Узел',
  );
  if (basis != reviewBasis(data, node)) {
    throw StateError('Исходные данные изменились. Сравните результат ещё раз.');
  }
  return _updateField(data, spaceId, nodeId, 'planReview', <String, dynamic>{
    'adjust': adjust,
    'criterion': basis.criterion,
    'actual': basis.actual,
    'projectId': basis.projectId,
    'taskId': basis.taskId,
    'stageProject': basis.stage?.projectId,
    'stageId': basis.stage?.stageId,
  });
}

/// A fresh projection for the inspector. No stored copy of dependencies,
/// task progress, dates or descendants. A task narrows the scope to its own
/// stage. Never broaden a broken task link into a project-wide review.
class PlanReview {
  PlanReview(JsonObject data, JsonObject node)
    : basis = reviewBasis(data, node) {
    final tasks = (data['tasks'] as List).whereType<JsonObject>();
    final byId = <String, JsonObject?>{};
    for (final task in tasks) {
      final id = task['id'];
      if (id is String && id.isNotEmpty) {
        byId[id] = byId.containsKey(id) ? null : task;
      }
    }
    final taskId = basis.taskId;
    final projectId = basis.projectId;
    if (taskId != null && taskId.isNotEmpty) {
      final stage = basis.stage;
      if (byId[taskId] == null) {
        note = 'Связанная задача недоступна';
      } else if (stage == null) {
        note = 'У задачи нет этапа';
      } else {
        final graph = StageDependencies(data, stage);
        if (!graph.available(stage)) {
          note = 'Связанный этап недоступен';
        } else {
          scope = '${graph.project(stage)} · ${graph.title(stage)}';
          _collect(graph, byId, stage);
        }
      }
    } else if (projectId != null && projectId.isNotEmpty) {
      final project = _uniqueNode(data['projects'] as List, projectId);
      if (project == null || project['archived'] == true) {
        note = 'Связанный проект недоступен';
      } else {
        scope = project['title']?.toString();
        final general = (projectId: projectId, stageId: 'none');
        _collect(
          StageDependencies(data, general),
          byId,
          general,
          project: true,
        );
      }
    }
    // Direct unlinked actions are work within this branch, not successors.
    // Other branches and actions with their own task/project stay separate.
    final children = <String, JsonObject?>{};
    for (final child in planningNodes(data)) {
      final id = child['id'];
      if (id is String && id.isNotEmpty) {
        children[id] = children.containsKey(id) ? null : child;
      }
    }
    for (final child in children.values.whereType<JsonObject>()) {
      if (child['parent'] != node['id'] ||
          child['id'] == node['id'] ||
          child['done'] == true ||
          child['taskId'] != null && child['taskId'] != '' ||
          child['projectId'] != null && child['projectId'] != '') {
        continue;
      }
      steps.add((
        target: (nodeId: child['id'] as String, stage: null, taskId: null),
        title: child['title']?.toString() ?? 'Действие',
        reason: 'В этой ветви · не выполнено',
      ));
    }
  }

  final ReviewBasis basis;
  String? scope;
  String? note;
  final steps = <ReviewStep>[];

  void _collect(
    StageDependencies graph,
    Map<String, JsonObject?> tasks,
    StageRef source, {
    bool project = false,
  }) {
    final related = graph.following(project: project);
    final open = <StageRef, List<JsonObject>>{};
    for (final task in tasks.values.whereType<JsonObject>()) {
      final pid = task['projectId'], sid = task['stageId'];
      if (pid is! String || task['status'] == 'done') continue;
      final ref = (
        projectId: pid,
        stageId: sid is String && sid.isNotEmpty ? sid : 'none',
      );
      if (related.containsKey(ref) || project && ref == source) {
        (open[ref] ??= []).add(task);
      }
    }
    void actions(StageRef ref) {
      for (final task in open[ref] ?? const <JsonObject>[]) {
        steps.add((
          target: (
            stage: ref == source ? null : ref,
            taskId: task['id'] as String,
            nodeId: null,
          ),
          title: task['title']?.toString() ?? 'Задача',
          reason: ref == source ? 'Без этапа · не выполнено' : 'Не выполнено',
        ));
      }
    }

    for (final entry in related.entries) {
      final ref = entry.key, previous = entry.value;
      final label = ref.projectId == source.projectId
          ? graph.title(ref)
          : '${graph.title(ref)} · ${graph.project(ref)}';
      final why = previous == null
          ? 'Этап проекта'
          : 'После «${graph.title(previous)}»';
      steps.add((
        target: (stage: ref, taskId: null, nodeId: null),
        title: label,
        reason: '$why · ${graph.progress(ref)}',
      ));
      actions(ref);
    }
    if (project) actions(source);
  }
}
