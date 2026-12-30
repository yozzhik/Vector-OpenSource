import 'dart:math';

import '../../data/vector_document.dart';
import '../../domain/quick_task.dart';

List<JsonObject> listTasks(
  VectorDocument document,
  String list, {
  String? projectId,
}) => (document.data['tasks'] as List)
    .cast<JsonObject>()
    .where(
      (task) => projectId == null
          ? task['list'] == list && task['projectId'] == null
          : task['projectId'] == projectId,
    )
    .toList();

JsonObject createListTask(
  VectorDocument document,
  String list,
  String input,
  DateTime now, {
  JsonObject? project,
}) {
  List<QuickChoice> choices(Iterable<dynamic> rows, String label) => [
    for (final row in rows)
      if (row['id'] is String)
        (id: row['id'] as String, label: row[label]?.toString() ?? ''),
  ];
  final parsed = parseQuickTask(
    input,
    today: now,
    members: project == null
        ? []
        : choices(
            (document.data['members'] as List).where(
              (m) => (project['members'] as List).contains(m['id']),
            ),
            'name',
          ),
    groups: choices(project?['groups'] ?? [], 'title'),
    stages: choices(
      project?['stagesOn'] == true ? project!['stages'] : [],
      'title',
    ),
  );
  return buildListTask(
    document,
    list,
    parsed,
    now,
    project: project,
    fallbackTitle: input.trim(),
  );
}

/// Persist explicit fields without interpreting text as quick-add commands.
JsonObject buildListTask(
  VectorDocument document,
  String list,
  QuickTask parsed,
  DateTime now, {
  JsonObject? project,
  String fallbackTitle = '',
  num? afterOrder,
}) {
  final group = (project?['groups'] as List? ?? [])
      .where((g) => g['id'] == parsed.groupId)
      .firstOrNull;
  final order =
      afterOrder ??
      listTasks(document, list, projectId: project?['id']).fold<num>(
        0,
        (value, t) => max(value, t['order'] is num ? t['order'] as num : 0),
      );
  return {
    'id': 't${now.microsecondsSinceEpoch}_${Random.secure().nextInt(1 << 30)}',
    'title': parsed.title.isEmpty ? fallbackTitle : parsed.title,
    'note': '',
    'list': project == null ? list : null,
    'projectId': project?['id'],
    'stageId': group == null ? parsed.stageId : group['stageId'],
    'groupId': parsed.groupId,
    'status': 'todo',
    'priority': parsed.priority,
    'due': parsed.due,
    'assignee': parsed.assignee,
    'subs': [],
    'comments': [],
    'created': now.millisecondsSinceEpoch,
    'completed': null,
    'order': order + 1000,
  };
}
