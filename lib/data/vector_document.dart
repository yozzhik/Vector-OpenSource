import 'dart:convert';
import 'dart:math';

typedef JsonObject = Map<String, dynamic>;

class UnsupportedVectorSchema extends FormatException {
  UnsupportedVectorSchema(Object? schema)
    : super('Неподдерживаемая версия документа Vector: $schema');
}

/// A fresh schema-1 document. Unknown fields survive export and re-import.
class VectorDocument {
  VectorDocument._(this.data);

  final JsonObject data;

  factory VectorDocument.decode(String source) {
    final data = jsonDecode(source);
    if (data is! JsonObject) {
      throw const FormatException('Ожидался документ Vector schema 1');
    }
    if (data['schema'] != null && data['schema'] != 1) {
      throw UnsupportedVectorSchema(data['schema']);
    }
    if (data.containsKey('vectorProject')) {
      throw const FormatException(
        'Используйте «Добавить проект» для файла проекта.',
      );
    }
    // A foreign JSON object must never silently become an empty workspace.
    if (data['projects'] is! List || data['tasks'] is! List) {
      throw const FormatException('Отсутствуют списки проектов или задач');
    }
    final members = _objects(data, 'members');
    if (!members.any((member) => member['id'] == 'me')) {
      members.insert(0, {'id': 'me', 'name': 'Я', 'color': '#f2a66c'});
    }
    for (final field in ['events', 'focus', 'chat', 'customTabs', 'planning']) {
      _list(data, field);
    }
    for (final project in _objects(data, 'projects')) {
      for (final field in ['notes', 'labFolders', 'labClosed', 'attachments']) {
        _list(project, field);
      }
      if (project['members'] is! List) project['members'] = ['me'];
      if (project['desc'] is! String) project['desc'] = '';
    }
    for (final task in _objects(data, 'tasks')) {
      _list(task, 'subs');
      _list(task, 'comments');
    }
    if (data['workspace'] is! String) data['workspace'] = '';
    if (data['demoData'] is! bool) data['demoData'] = true;
    if (data['settings'] is! JsonObject) data['settings'] = <String, dynamic>{};
    final settings = data['settings'] as JsonObject;
    settings['footerMode'] = settings['topbarMode'] = 'compact';
    settings['hideDone'] = _truthy(settings['hideDone']);
    settings['showDesc'] = settings['showDesc'] != false;
    settings['showProjects'] = settings['showProjects'] != false;
    _list(settings, 'hiddenSections');
    data['schema'] = 1;
    final spaces = _objects(data, 'workspaces');
    if (spaces.isEmpty) {
      final name = (data['workspace'] as String).trim();
      final now = DateTime.now();
      spaces.add({
        'id':
            'ws_${now.microsecondsSinceEpoch}_${Random.secure().nextInt(1 << 30)}',
        'name': name.isEmpty ? 'Личное пространство' : name,
        'created': now.millisecondsSinceEpoch,
        'data': null,
      });
    }
    _convertSubstages(data);
    for (final space in spaces) {
      if (space['name'] is! String || space['name'] == '') {
        space['name'] = 'Пространство';
      }
      final snapshot = space['data'];
      if (snapshot is JsonObject) {
        _convertSubstages(snapshot);
      } else {
        space['data'] = null;
      }
    }
    if (!spaces.any((space) => space['id'] == data['activeWs'])) {
      data['activeWs'] = spaces.first['id'];
    }
    // Older exports may carry ideas only in the active workspace snapshot.
    // An explicitly empty top-level list must override a stale snapshot.
    final active = spaces.firstWhere((w) => w['id'] == data['activeWs']);
    final saved = active['data']?['ideas'];
    if (data['ideas'] == null && saved is List) {
      data['ideas'] = List<dynamic>.of(saved);
      for (final key in ['ideaTaskIds', 'ideaProposals']) {
        final rows = active['data']?[key];
        if (rows is List) data[key] = List<dynamic>.of(rows);
      }
    }
    for (final key in [
      'noteTaskLinks',
      'chatTaskLinks',
      'chatProposals',
      'diaryNotes',
      'personalKnowledge',
    ]) {
      final links = active['data']?[key];
      if (data[key] == null && links is List) {
        data[key] = List<dynamic>.of(links);
      }
    }
    data['ideas'] ??= <dynamic>[];
    return VectorDocument._(data);
  }

  String encode() => jsonEncode(data);
}

bool _truthy(Object? value) =>
    value != null && value != false && value != '' && value != 0;

List<dynamic> _list(JsonObject object, String field) {
  if (object[field] is! List) object[field] = <dynamic>[];
  return object[field] as List;
}

List<JsonObject> _objects(JsonObject object, String field) {
  final list = _list(object, field);
  if (list.any((item) => item is! JsonObject)) {
    throw FormatException('Некорректная запись в "$field"');
  }
  return list.cast<JsonObject>();
}

void _convertSubstages(JsonObject workspace) {
  final byProject = <Object?, List<JsonObject>>{};
  if (workspace['tasks'] != null) {
    for (final task in _objects(workspace, 'tasks')) {
      (byProject[task['projectId']] ??= []).add(task);
    }
  }
  if (workspace['projects'] == null) return;
  for (final project in _objects(workspace, 'projects')) {
    final firstRun = project['groups'] is! List;
    final groups = _objects(project, 'groups');
    final stages = _objects(project, 'stages');
    final byId = {for (final stage in stages) stage['id']: stage};
    final groupById = {for (final group in groups) group['id']: group};
    final roots = stages.where((stage) => !_truthy(stage['parentId'])).toList();
    final rootIds = roots.map((stage) => stage['id']).toSet();
    for (final stage in stages) {
      if (!_truthy(stage['parentId']) || groupById.containsKey(stage['id'])) {
        continue;
      }
      final names = [stage['title']];
      final seen = {stage['id']};
      var parent = byId[stage['parentId']];
      while (parent != null &&
          _truthy(parent['parentId']) &&
          seen.add(parent['id'])) {
        names.add(parent['title']);
        parent = byId[parent['parentId']];
      }
      final group = JsonObject.of(stage)
        ..remove('parentId')
        ..remove('big');
      group['title'] = names.reversed.map((name) => name ?? '').join(' / ');
      group['stageId'] = parent != null && rootIds.contains(parent['id'])
          ? parent['id']
          : null;
      groups.add(group);
      groupById[group['id']] = group;
    }
    project['stages'] = roots;
    for (final group in groups) {
      if (_truthy(group['stageId']) && !rootIds.contains(group['stageId'])) {
        group['stageId'] = null;
      }
    }
    for (final task in byProject[project['id']] ?? const <JsonObject>[]) {
      final stageId = task['stageId'];
      if (_truthy(stageId) && groupById.containsKey(stageId)) {
        task['groupId'] = stageId;
      }
      final group = groupById[task['groupId']];
      if (group != null) {
        if (group.containsKey('stageId')) {
          task['stageId'] = group['stageId'];
        } else {
          task.remove('stageId');
        }
        continue;
      }
      task['groupId'] = null;
      if (_truthy(stageId) && !rootIds.contains(stageId)) {
        task['previousStageId'] = stageId;
        task['stageId'] = null;
      } else if (firstRun &&
          !_truthy(stageId) &&
          rootIds.contains(task['previousStageId'])) {
        task['stageId'] = task['previousStageId'];
      }
    }
  }
}
