/// Pure domain operations ported from engine/domain/model.js.
typedef ProjectNode = ({String id, String? parentId, bool archived});
typedef TaskRef = ({
  String id,
  String? projectId,
  String? stageId,
  String? assignee,
  String status,
});
typedef Progress = ({int total, int done, int pct});

Set<String> descendantIds(
  Iterable<ProjectNode> nodes,
  String root, {
  bool Function(ProjectNode)? include,
}) {
  final children = <String?, List<String>>{};
  for (final node in nodes) {
    if (include != null && !include(node)) continue;
    (children[node.parentId] ??= []).add(node.id);
  }
  final ids = <String>{root};
  final queue = <String>[root];
  for (var i = 0; i < queue.length; i++) {
    for (final id in children[queue[i]] ?? const <String>[]) {
      if (ids.add(id)) queue.add(id);
    }
  }
  return ids;
}

List<TaskRef> projectTasks(
  Iterable<ProjectNode> projects,
  Iterable<TaskRef> tasks,
  String id, {
  String who = 'all',
}) {
  final ids = descendantIds(projects, id, include: (p) => !p.archived);
  return tasks
      .where(
        (t) =>
            ids.contains(t.projectId) &&
            (who == 'all' || (t.assignee ?? 'none') == who),
      )
      .toList();
}

Progress progress(Iterable<TaskRef> tasks) {
  var total = 0;
  var done = 0;
  for (final task in tasks) {
    total++;
    if (task.status == 'done') done++;
  }
  return (
    total: total,
    done: done,
    pct: total == 0 ? 0 : (done / total * 100).round(),
  );
}
