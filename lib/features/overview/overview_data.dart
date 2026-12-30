import '../../data/vector_document.dart';
import '../../domain/planning_tree.dart';
import '../../domain/event_time.dart';
import '../../domain/stage_dependencies.dart';
import '../../domain/task_center.dart';
import '../focus/focus_links.dart';
import 'overview_tasks.dart';

typedef RecentNote = ({JsonObject project, JsonObject note});

/// Keep only five candidates while scanning the library. Visiting a material
/// on this device takes precedence over its last edit date.
class OverviewData {
  OverviewData(VectorDocument document, DateTime now, List<String> opened) {
    final data = document.data;
    final today = isoDay(now);
    final rank = <(String, String), int>{};
    for (final path in opened.reversed) {
      try {
        final parts = Uri.tryParse(path)?.pathSegments;
        if (parts != null && parts.length == 2) {
          rank[(parts.first, parts.last)] = rank.length + 1;
        }
      } on FormatException {
        // Ignore invalid UTF-8 in the optional local tab history.
      }
    }
    final best = <({int order, num updated, RecentNote row})>[];
    for (final p in (data['projects'] as List).cast<JsonObject>()) {
      if (p['id'] is! String || p['archived'] == true || p['hidden'] == true) {
        continue;
      }
      projects.add(p);
      for (final n in (p['notes'] as List).whereType<JsonObject>()) {
        if (n['id'] is! String) continue;
        final order = rank.isEmpty ? 0 : rank[(p['id'], n['id'])] ?? 0;
        final updated = n['updated'] is num ? n['updated'] as num : 0;
        var at = best.length;
        while (at > 0) {
          final prev = best[at - 1];
          if (prev.order > order ||
              prev.order == order && prev.updated >= updated) {
            break;
          }
          at--;
        }
        if (at == 5) continue;
        final candidate = (
          order: order,
          updated: updated,
          row: (project: p, note: n),
        );
        if (best.length < 5) best.add(candidate);
        for (var j = best.length - 1; j > at; j--) {
          best[j] = best[j - 1];
        }
        best[at] = candidate;
      }
    }
    recent.addAll(best.map((entry) => entry.row));
    goals = planningNodes(data)
        .where(
          (n) =>
              (n['parent'] == null || n['parent'] == '') && n['done'] != true,
        )
        .take(4)
        .toList();
    priorities = (data['focus'] as List)
        .whereType<JsonObject>()
        .take(3)
        .toList();
    targets = focusTargets(
      document,
      taskIds: {
        for (final priority in priorities)
          for (final key in focusLinks(priority))
            if (key.type == 'task') key.id,
      },
    );
    for (final e in visibleCalendarEvents(data)) {
      if (eventDay(e['end'] ?? e['start']).compareTo(today) < 0) {
        continue;
      }
      _keepFirst(events, e, compareCalendarEvents);
    }
    final visible = {for (final p in projects) p['id']: p};
    StageDependencies? graph;
    final links = data['ideaTaskIds'] is List
        ? (data['ideaTaskIds'] as List).whereType<String>().toSet()
        : null;
    for (final t in (data['tasks'] as List).cast<JsonObject>()) {
      if (links != null && links.contains(t['id'])) {
        linkedTasks.add(t['id'] as String);
      }
      if (t['list'] == 'home' &&
          t['projectId'] == null &&
          t['status'] != 'done') {
        _keepFirst(home, t, compareTaskDeadlines);
        continue;
      }
      final pid = t['projectId'], sid = t['stageId'];
      final project = visible[pid];
      if (t['status'] == 'done' ||
          t['id'] is! String ||
          (t['title']?.toString().trim() ?? '').isEmpty ||
          (pid == null ? t['list'] != 'personal' : project == null) ||
          effectiveOwner(t, project) != 'me' ||
          (next != null && compareTaskDeadlines(t, next!) >= 0)) {
        continue;
      }
      if (project?['stagesOn'] == true &&
          sid != null &&
          sid != '' &&
          sid != 'none') {
        if (pid is! String || sid is! String) continue;
        final ref = (projectId: pid, stageId: sid);
        graph ??= StageDependencies(data, ref);
        if (!graph.canStart(ref)) continue;
      }
      next = t;
      nextProject = project;
    }
    if (next != null) nextGoal = _linkedGoal(data, next!, nextProject);
  }

  JsonObject? next, nextProject, nextGoal;

  // Direct task links take precedence over a project branch. Do not guess
  // a purpose if the same item contributes to several different goals.
  JsonObject? _linkedGoal(
    JsonObject data,
    JsonObject task,
    JsonObject? project,
  ) {
    final nodes = planningNodes(data);
    final byId = <String, JsonObject>{};
    final duplicates = <String>{};
    for (final node in nodes) {
      final id = node['id'];
      if (id is! String || id.isEmpty) continue;
      if (byId.containsKey(id)) duplicates.add(id);
      byId[id] = node;
    }
    duplicates.forEach(byId.remove);
    final direct = byId.values.where((n) => n['taskId'] == task['id']);
    final linked = direct.isNotEmpty
        ? direct
        : byId.values.where(
            (n) =>
                project != null &&
                n['projectId'] == project['id'] &&
                (isPlanningProjectBranch(n) ||
                    n['parent'] == null && n['taskId'] == null),
          );
    JsonObject? goal;
    for (final n in linked) {
      final path = planningPath(byId, n['id']);
      if (path.isEmpty || path.last['done'] == true) continue;
      if (goal != null && goal != path.last) return null;
      goal = path.last;
    }
    return goal;
  }

  final projects = <JsonObject>[],
      events = <JsonObject>[],
      home = <JsonObject>[];
  final recent = <RecentNote>[];
  late final List<JsonObject> goals, priorities;
  final linkedTasks = <String>{};
  late final Map<TargetKey, FocusTarget> targets;

  void _keepFirst(
    List<JsonObject> rows,
    JsonObject item,
    Comparator<JsonObject> compare,
  ) {
    final i = rows.indexWhere((r) => compare(item, r) < 0);
    if (i < 0 && rows.length == 3) return;
    rows.insert(i < 0 ? rows.length : i, item);
    if (rows.length > 3) rows.removeLast();
  }
}
