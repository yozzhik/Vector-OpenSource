import 'dart:math';

import '../../data/vector_document.dart';

const projectColors = [
  '#f2a66c',
  '#e4cf8a',
  '#9dccb8',
  '#7fd0c4',
  '#8fc3ee',
  '#c5b3ea',
  '#efa3b4',
  '#a9b6c2',
];

String newEntityId(String prefix) =>
    '$prefix${DateTime.now().microsecondsSinceEpoch}_${Random.secure().nextInt(1 << 30)}';

JsonObject createProject({
  required String title,
  required String color,
  required bool stages,
  String? parentId,
}) => {
  'id': newEntityId('p'),
  'parentId': parentId,
  'title': title.trim(),
  'color': color,
  'desc': '',
  'stagesOn': stages,
  'members': ['me'],
  'groups': [],
  'stages': stages
      ? [
          {'id': newEntityId('s'), 'title': 'Новый этап', 'deadline': null},
        ]
      : [],
  'notes': [],
  'labFolders': [],
  'labClosed': [],
  'attachments': [],
  'archived': false,
  'hidden': false,
  'created': DateTime.now().millisecondsSinceEpoch,
};

typedef ProjectCounts = ({int total, int done, String? due});

/// Aggregate in one task scan. Ancestor walks are shared by all tasks of a
/// project. Stop at archived ancestors and tolerate cycles in legacy files.
Map<String, ProjectCounts> projectCounts(
  List<JsonObject> projects,
  List<JsonObject> tasks, {
  bool includeChildren = true,
}) {
  final byId = {for (final p in projects) p['id']: p};
  final direct = <String, ProjectCounts>{};
  for (final task in tasks) {
    final id = task['projectId'];
    if (id is! String || !byId.containsKey(id)) continue;
    final prev = direct[id] ?? (total: 0, done: 0, due: null);
    final done = task['status'] == 'done';
    final due = done ? null : task['due'] as String?;
    direct[id] = (
      total: prev.total + 1,
      done: prev.done + (done ? 1 : 0),
      due: _earlier(prev.due, due),
    );
  }
  if (!includeChildren) return direct;
  final sums = <String, ProjectCounts>{};
  for (final entry in direct.entries) {
    String? id = entry.key;
    final seen = <String>{};
    while (id != null && seen.add(id)) {
      final project = byId[id];
      if (project == null) break;
      final old = sums[id] ?? (total: 0, done: 0, due: null);
      sums[id] = (
        total: old.total + entry.value.total,
        done: old.done + entry.value.done,
        due: _earlier(old.due, entry.value.due),
      );
      if (project['archived'] == true) break;
      id = project['parentId'] as String?;
    }
  }
  return sums;
}

String? _earlier(String? a, String? b) {
  if (a == null) return b;
  if (b == null) return a;
  return a.compareTo(b) <= 0 ? a : b;
}
