part of 'ideas.dart';

/// A picker may remain open across workspace changes. Keep the actual objects
/// as well as the displayed path to avoid writing into a replacement folder.
class IdeaDestination {
  IdeaDestination._(this.project, this.folder, this.path)
    : projectId = project['id'] as String,
      folderId = folder?['id'] as String?;
  final JsonObject project;
  final JsonObject? folder;
  final String projectId, path;
  final String? folderId;

  static bool _writable(Map row) =>
      row['hidden'] != true &&
      row['archived'] != true &&
      row['readOnly'] != true &&
      row['readonly'] != true;

  static List<JsonObject> writableProjects(JsonObject data) {
    if (!TaskActionTarget.canWriteWorkspace(data)) return const [];
    final unique = <Object?, JsonObject?>{};
    for (final project in (data['projects'] as List).whereType<JsonObject>()) {
      final id = project['id'];
      if (id is! String || id.isEmpty) continue;
      unique[id] = unique.containsKey(id) ? null : project;
    }
    return unique.values.whereType<JsonObject>().where((project) {
      final members = project['members'];
      return _writable(project) &&
          members is List &&
          members.contains('me') &&
          project['notes'] is List;
    }).toList();
  }

  static bool canWrite(JsonObject data, JsonObject project) =>
      writableProjects(data).contains(project);

  static Iterable<IdeaDestination> all(JsonObject data) sync* {
    final projects = {for (final p in writableProjects(data)) p['id']: p};
    for (final p in projects.values) {
      final chain = <String>[];
      final seen = <Object?>{p['id']};
      var parent = projects[p['parentId']];
      while (parent != null && seen.add(parent['id'])) {
        chain.add(parent['title']?.toString() ?? 'Без названия');
        parent = projects[parent['parentId']];
      }
      final path = [
        ...chain.reversed,
        p['title']?.toString() ?? 'Без названия',
      ].join(' / ');
      yield* _places(p, path);
    }
  }

  static Iterable<IdeaDestination> choices(
    JsonObject data,
    JsonObject project,
  ) => all(data).where((candidate) => identical(candidate.project, project));

  static Iterable<IdeaDestination> _places(
    JsonObject project,
    String root,
  ) sync* {
    yield IdeaDestination._(project, null, root);
    final raw = project['labFolders'];
    if (raw is! List) return;
    final index = <String, JsonObject?>{};
    for (final item in raw.whereType<JsonObject>()) {
      final id = item['id'];
      if (id is! String || id.isEmpty) continue;
      index[id] = index.containsKey(id) || !_writable(item) ? null : item;
    }
    for (final folder in index.values.whereType<JsonObject>()) {
      final parts = <String>[];
      final seen = <String>{};
      Object? id = folder['id'];
      while (id is String && seen.add(id)) {
        final node = index[id];
        if (node == null) break;
        parts.add(node['name']?.toString() ?? 'Без названия');
        id = node['parentId'];
      }
      if (id == null) {
        yield IdeaDestination._(
          project,
          folder,
          [root, ...parts.reversed].join(' / '),
        );
      }
    }
  }

  bool current(JsonObject data) => choices(data, project).any(
    (candidate) =>
        candidate.projectId == projectId &&
        candidate.folderId == folderId &&
        identical(candidate.folder, folder) &&
        candidate.path == path,
  );
}
