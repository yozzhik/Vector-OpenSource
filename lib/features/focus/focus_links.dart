import '../../data/vector_document.dart';
import '../projects/projects.dart';

typedef TargetKey = ({String type, String id});
typedef FocusTarget = ({String title, int done, int total, bool selectable});

/// The overview only needs individual tasks linked to visible priorities.
/// The priority picker requests the complete set by omitting [taskIds].
Map<TargetKey, FocusTarget> focusTargets(
  VectorDocument doc, {
  Set<String>? taskIds,
}) {
  final projects = (doc.data['projects'] as List).cast<JsonObject>();
  final tasks = (doc.data['tasks'] as List).cast<JsonObject>();
  final counts = projectCounts(projects, tasks);
  final result = <TargetKey, FocusTarget>{};
  for (final p in projects) {
    if (p['id'] is! String) continue;
    final c = counts[p['id']];
    result[(type: 'project', id: p['id'])] = (
      title: p['title']?.toString() ?? '',
      done: c?.done ?? 0,
      total: c?.total ?? 0,
      selectable: p['archived'] != true,
    );
  }
  for (final id in ['personal', 'home']) {
    final rows = tasks.where((t) => t['list'] == id && t['projectId'] == null);
    result[(type: 'list', id: id)] = (
      title: id == 'personal' ? 'Личные задачи' : 'Дом',
      done: rows.where((t) => t['status'] == 'done').length,
      total: rows.length,
      selectable: true,
    );
  }
  if (taskIds != null && taskIds.isEmpty) return result;
  for (final t in tasks) {
    if (t['id'] is! String || taskIds != null && !taskIds.contains(t['id'])) {
      continue;
    }
    final subs = t['subs'] as List? ?? [];
    result[(type: 'task', id: t['id'])] = (
      title: t['title']?.toString() ?? '',
      done: subs.isEmpty
          ? (t['status'] == 'done' ? 1 : 0)
          : subs.where((s) => s['done'] == true).length,
      total: subs.isEmpty ? 1 : subs.length,
      selectable:
          t['projectId'] == null && t['list'] != null && subs.length > 1,
    );
  }
  return result;
}

Iterable<TargetKey> focusLinks(JsonObject item) sync* {
  for (final link in item['links'] as List? ?? const []) {
    if (link is Map && link['type'] is String && link['id'] is String) {
      yield (type: link['type'] as String, id: link['id'] as String);
    }
  }
}

({int total, int done}) focusProgress(
  Iterable<TargetKey> rows,
  Map<TargetKey, FocusTarget> targets,
) {
  var total = 0, done = 0;
  for (final key in rows) {
    final target = targets[key];
    if (target == null) continue;
    total += target.total;
    done += target.done;
  }
  return (total: total, done: done);
}
