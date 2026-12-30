import '../../data/vector_document.dart';
import '../../domain/project_metrics.dart';

const projectStatuses = {
  'todo': 'К выполнению',
  'doing': 'В работе',
  'done': 'Готово',
};
const projectSorts = {
  'manual': 'Ручной порядок',
  'alpha': 'По алфавиту',
  'created': 'По дате добавления',
  'due': 'По сроку выполнения',
};

int manualOrder(JsonObject a, JsonObject b) =>
    ((a['order'] as num?) ?? 0).compareTo((b['order'] as num?) ?? 0);

void sortWork(List<JsonObject> tasks, JsonObject project) {
  final sort = project['taskSort'];
  final mode = sort?['mode'];
  if (!projectSorts.containsKey(mode) || mode == 'manual') {
    tasks.sort(manualOrder);
    return;
  }
  final field = mode == 'alpha' ? 'title' : mode;
  final digits = RegExp(r'\d+');
  String title(JsonObject t) => t['title']
      .toString()
      .toLowerCase()
      .replaceAll('ё', 'е')
      .replaceAllMapped(digits, (m) => m[0]!.padLeft(20, '0'));
  final titles = mode == 'alpha' ? {for (final t in tasks) t: title(t)} : null;
  tasks.sort((a, b) {
    if (titles != null) {
      final n = titles[a]!.compareTo(titles[b]!);
      return n == 0
          ? manualOrder(a, b)
          : sort['desc'] == true
          ? -n
          : n;
    }
    final x = a[field], y = b[field];
    bool empty(dynamic value) => value == null || value == '' || value == 0;
    if (empty(x) != empty(y)) return empty(x) ? 1 : -1;
    final result = x is num && y is num
        ? x.compareTo(y)
        : (x ?? '').toString().toLowerCase().compareTo(
            (y ?? '').toString().toLowerCase(),
          );
    return result == 0
        ? manualOrder(a, b)
        : sort['desc'] == true
        ? -result
        : result;
  });
}

List<JsonObject> projectTreeRows(VectorDocument doc, String id) {
  final projects = (doc.data['projects'] as List).cast<JsonObject>();
  final ids = descendantIds(
    projects.map(
      (p) => (
        id: p['id'] as String,
        parentId: p['parentId'] as String?,
        archived: p['archived'] == true,
      ),
    ),
    id,
    include: (p) => !p.archived,
  );
  return (doc.data['tasks'] as List)
      .cast<JsonObject>()
      .where((t) => ids.contains(t['projectId']))
      .toList();
}

// Reuse visible order slots, leaving rows outside the filter in place.
void placeWork(
  List<JsonObject> all,
  List<JsonObject> visible,
  JsonObject source,
  JsonObject target,
  bool before,
) {
  if (source == target || !visible.contains(target)) return;
  final slots = [...visible, if (!visible.contains(source)) source]
    ..sort(manualOrder);
  if (slots.map((t) => t['order'] ?? 0).toSet().length != slots.length) {
    final ordered = all.toList()..sort(manualOrder);
    for (var i = 0; i < ordered.length; i++) {
      ordered[i]['order'] = (i + 1) * 1000;
    }
    slots.sort(manualOrder);
  }
  final values = slots.map((t) => t['order'] ?? 0).toList();
  final result = visible.toList()..remove(source);
  result.insert(result.indexOf(target) + (before ? 0 : 1), source);
  for (var i = 0; i < result.length; i++) {
    result[i]['order'] = values[i];
  }
}
