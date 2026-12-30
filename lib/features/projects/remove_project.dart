import '../../data/vector_document.dart';

/// Removes one project and returns a targeted undo operation.
void Function() removeProject(VectorDocument doc, JsonObject project) {
  final data = doc.data, id = project['id'];
  final undo = <void Function()>[];
  void remove(List items, bool Function(dynamic) matches) {
    for (var i = items.length - 1; i >= 0; i--) {
      if (!matches(items[i])) continue;
      final index = i, item = items.removeAt(i);
      undo.add(() => items.insert(index.clamp(0, items.length), item));
    }
  }

  void reassign(Map item, String field, Object? value) {
    final old = item[field];
    item[field] = value;
    undo.add(() {
      if (item[field] == value) item[field] = old;
    });
  }

  for (final p in data['projects']) {
    if (p['parentId'] == id) reassign(p, 'parentId', project['parentId']);
  }
  remove(data['projects'], (p) => p['id'] == id);
  remove(data['tasks'], (t) => t['projectId'] == id);
  remove(data['chat'], (m) => m['room'] == id);
  for (final e in data['events']) {
    if (e['projectId'] == id) reassign(e, 'projectId', null);
  }
  for (final f in data['focus']) {
    if (f['links'] is List) {
      remove(f['links'], (l) => l['type'] == 'project' && l['id'] == id);
    }
  }
  return () {
    for (final restore in undo.reversed) {
      restore();
    }
    undo.clear();
  };
}
