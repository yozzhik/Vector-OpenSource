/// Puts the project [source] before or after [target] inside their common
/// parent list. Returns the previous order, or null when nothing changes.
List<dynamic>? reorderProject(
  List<dynamic> projects, {
  required String source,
  required String target,
  required bool before,
}) {
  final from = projects.indexWhere((p) => p['id'] == source),
      to = projects.indexWhere((p) => p['id'] == target);
  if (from < 0 ||
      to < 0 ||
      from == to ||
      projects[from]['parentId'] != projects[to]['parentId']) {
    return null;
  }
  final old = List.of(projects);
  final item = projects.removeAt(from);
  projects.insert(
    projects.indexWhere((p) => p['id'] == target) + (before ? 0 : 1),
    item,
  );
  return old;
}
