import '../../domain/task_center.dart';

import 'package:vector/data/vector_document.dart';

/// Counters and overdue marks of the sidebar for the current document.
/// Keys are the id of a list or a project; `mine` counts the tasks of the
/// current member.
typedef SidebarCounts = ({Map<String, int> counts, Set<String> overdue});

SidebarCounts computeSidebarCounts(JsonObject data, {required DateTime now}) {
  final counts = <String, int>{};
  final overdue = <String>{};
  final projects = {for (final p in data['projects']) p['id']: p};
  final today = now.toIso8601String().substring(0, 10);
  for (final t in data['tasks']) {
    if (t['status'] == 'done') continue;
    final project = projects[t['projectId']], id = t['projectId'] ?? t['list'];
    if (id is! String) continue;
    counts[id] = (counts[id] ?? 0) + 1;
    if (t['due'] is String &&
        (t['due'] as String).isNotEmpty &&
        (t['due'] as String).compareTo(today) < 0) {
      overdue.add(id);
    }
    if ((project != null && project["archived"] != true ||
            t["projectId"] == null) &&
        effectiveOwner(t, project) == "me") {
      counts['mine'] = (counts['mine'] ?? 0) + 1;
    }
  }
  return (counts: counts, overdue: overdue);
}
