import '../data/vector_document.dart';

bool visibleTaskRow(JsonObject row) =>
    row['hidden'] != true && row['archived'] != true;

bool readableTaskProject(JsonObject project) =>
    visibleTaskRow(project) &&
    project['members'] is List &&
    (project['members'] as List).contains('me');

/// A live reference, never persisted. IDs are only meaningful inside their
/// original workspace. Import, deletion/recreation and moves invalidate it.
class TaskListTarget {
  TaskListTarget(JsonObject data, this.task)
    : _data = data,
      _space = data['activeWs'],
      id = task['id'],
      project = task['projectId'],
      list = task['list'];

  final JsonObject _data, task;
  final Object? _space, id, project, list;

  bool current(JsonObject data) {
    if (!identical(_data, data) ||
        _space is! String ||
        _space == '' ||
        data['activeWs'] != _space ||
        !visibleTaskRow(data) ||
        id is! String ||
        id == '' ||
        task['projectId'] != project ||
        task['list'] != list ||
        !visibleTaskRow(task) ||
        !identical(
          (data['tasks'] as List)
              .whereType<JsonObject>()
              .where((r) => r['id'] == id)
              .singleOrNull,
          task,
        )) {
      return false;
    }
    for (final (field, key) in [('workspaces', _space), ('members', 'me')]) {
      final rows = data[field];
      if (rows is! List || rows.isEmpty) return false;
      final row = rows
          .whereType<JsonObject>()
          .where((r) => r['id'] == key)
          .singleOrNull;
      if (row == null ||
          !visibleTaskRow(row) ||
          field == 'workspaces' && row['closed'] == true) {
        return false;
      }
    }
    if (project == null) return list == 'home' || list == 'personal';
    if (project is! String || project == '') return false;
    final owner = (data['projects'] as List)
        .whereType<JsonObject>()
        .where((p) => p['id'] == project)
        .singleOrNull;
    return owner != null && readableTaskProject(owner);
  }
}
