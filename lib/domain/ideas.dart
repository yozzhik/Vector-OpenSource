import '../data/vector_document.dart';
import 'proposal_rule.dart';
import 'task_center.dart' show TaskActionTarget;

part 'idea_destination.dart';

part 'idea_proposals.dart';

/// The HTML schema stores plain strings, including legitimate equal entries.
/// Replace the list on each change so stale menus cannot act on shifted rows.
class IdeaInbox {
  IdeaInbox(this._data) : _source = _data['ideas'], _space = _data['activeWs'];

  final JsonObject _data;
  final Object? _source, _space;

  List get entries => _source is List ? _source : const [];
  late final proposals = IdeaProposals(_data);
  bool get available => _source is List;

  // Aligned with schema-1 strings. A slot is null, a #67 task ID, or
  // a review with stable item IDs, pending drafts and completed links.
  List? get _links {
    final ids = _data['ideaTaskIds'];
    return ids is List && ids.length == entries.length ? ids : null;
  }

  Map<String, JsonObject?> indexTasks() => indexDraftTasks(_data);
  Object? slotAt(int index) => _links?[index];

  bool hasListAt(int index) => slotAt(index) is Map;

  String? taskIdAt(int index) {
    final id = _links?[index];
    return id is String && id.isNotEmpty ? id : null;
  }

  JsonObject? taskAt(int index) {
    final id = taskIdAt(index);
    if (id == null) return null;
    final matches = (_data['tasks'] as List).cast<JsonObject>().where(
      (t) => t['id'] == id,
    );
    if (matches.isEmpty) return null;
    final task = matches.singleOrNull;
    if (task == null || sourceOf(task) == null) {
      throw StateError('Задачу нельзя определить однозначно.');
    }
    return task;
  }

  String? sourceOf(JsonObject task) {
    final id = task['id'];
    final links = _links;
    if (id is! String || links == null || !available) return null;
    int? index;
    for (var i = 0; i < links.length; i++) {
      final slot = links[i];
      if (slot == id) {
        if (index != null) return null;
        index = i;
      } else if (slot is Map && slot['items'] is List) {
        for (final row in (slot['items'] as List).whereType<Map>()) {
          if (row['taskId'] != id) continue;
          if (index != null) return null;
          index = i;
        }
      }
    }
    if (index == null) return null;
    final item = entries[index];
    return item is String ? item : null;
  }

  void checkCurrent(JsonObject current, int? index) {
    if (!identical(_data, current) ||
        _space != current['activeWs'] ||
        !identical(_source, current['ideas']) ||
        !available) {
      throw StateError('Список мыслей изменился. Откройте мысль заново.');
    }
    if (index != null &&
        (index < 0 || index >= entries.length || entries[index] is! String)) {
      throw StateError('Мысль больше недоступна.');
    }
    if (_data['ideaTaskIds'] != null && _links == null) {
      throw StateError('Связи мыслей повреждены. Проверьте резервную копию.');
    }
  }

  void Function() linkTasks(
    JsonObject current,
    int index,
    List<JsonObject> added,
    Object slot,
  ) {
    checkCurrent(current, index);
    final previous = _links;
    final next = previous == null
        ? List<dynamic>.filled(entries.length, null)
        : List<dynamic>.of(previous);
    next[index] = slot;
    return attachTaskLinks(current, added, 'ideaTaskIds', next);
  }

  /// Adds, edits, removes or moves an idea in a single document revision.
  /// A move derives its entire body from the selected entry, never its title.
  IdeaChange apply(
    JsonObject current, {
    int? index,
    String? text,
    JsonObject? project,
    String? noteId,
    IdeaDestination? destination,
    String? noteTitle,
    String Function()? nextId,
  }) {
    checkCurrent(current, index);
    if (!TaskActionTarget.canWriteWorkspace(current)) {
      throw StateError('Пространство доступно только для чтения.');
    }
    if (text != null && text.trim().isEmpty || index == null && text == null) {
      throw ArgumentError('Пустая мысль');
    }
    final next = List<dynamic>.of(entries);
    JsonObject? note;
    List? notes;
    if (destination != null &&
        (!identical(destination.project, project) ||
            !destination.current(current))) {
      throw StateError('Папка или права изменились. Выберите место заново.');
    }
    if (project != null) {
      if (!IdeaDestination.canWrite(current, project) ||
          noteId == null ||
          noteId.isEmpty) {
        throw StateError('Проект недоступен.');
      }
      notes = project['notes'] as List;
      if (notes.whereType<Map>().any((n) => n['id'] == noteId)) {
        throw StateError('Заметка уже существует.');
      }
      final body = index == null ? text! : entries[index] as String;
      if (body.trim().isEmpty) throw ArgumentError('Пустая мысль');
      final title = body.trim().split(RegExp(r'[\r\n]')).first.trimRight();
      final now = DateTime.now().millisecondsSinceEpoch;
      note = {
        'id': noteId,
        'title': noteTitle?.trim().isNotEmpty == true
            ? noteTitle!.trim()
            : String.fromCharCodes(title.runes.take(72)),
        'body': body,
        'created': now,
        'updated': now,
        'folderId': destination?.folderId,
        'pinned': false,
        'labOrder': _nextNoteOrder(project, destination?.folderId),
      };
      if (index != null) next.removeAt(index);
    } else if (index == null) {
      next.insert(0, text!);
    } else if (text == null) {
      next.removeAt(index);
    } else {
      next[index] = text;
    }
    final undoProposal = project != null && index == null
        ? null
        : proposals.change(index, project == null ? text : null, nextId);
    if (note != null) notes!.add(note);
    final links = _links;
    if (links != null && next.length != entries.length) {
      final adjusted = List<dynamic>.of(links);
      if (index == null) {
        adjusted.insert(0, null);
      } else {
        adjusted.removeAt(index);
      }
      current['ideaTaskIds'] = adjusted;
    }
    current['ideas'] = next;
    return IdeaChange(note, () {
      if (identical(current['ideas'], next)) {
        undoProposal?.call();
        current['ideas'] = _source;
        if (links != null) current['ideaTaskIds'] = links;
      }
      if (note != null) notes!.remove(note);
    });
  }
}

class IdeaChange {
  const IdeaChange(this.note, this.rollback);
  final JsonObject? note;
  final void Function() rollback;
}

int _nextNoteOrder(JsonObject project, String? folderId) {
  var max = 0;
  for (final field in ['notes', 'labFolders', 'attachments']) {
    final parent = field == 'labFolders' ? 'parentId' : 'folderId';
    for (final item in (project[field] as List? ?? const []).whereType<Map>()) {
      if (item[parent] != folderId) continue;
      final order = item['labOrder'];
      if (order is num && order.isFinite && order > max) max = order.ceil();
    }
  }
  return max + 1000;
}

/// Tasks and the corresponding source revision enter and leave the document
/// together. A failed write must not erase a later, unrelated change.
void Function() attachTaskLinks(
  JsonObject current,
  List<JsonObject> added,
  String field,
  List next,
) {
  final tasks = current['tasks'] as List;
  final ids = added.map((t) => t['id']).toSet();
  if (ids.length != added.length || tasks.any((t) => ids.contains(t['id']))) {
    throw StateError('Задача уже существует.');
  }
  final previous = current[field];
  current[field] = next;
  tasks.addAll(added);
  return () {
    tasks.removeWhere(added.toSet().contains);
    if (identical(current[field], next)) {
      if (previous == null) {
        current.remove(field);
      } else {
        current[field] = previous;
      }
    }
  };
}

// Duplicate task IDs cannot safely be opened, even after an import.
Map<String, JsonObject?> indexDraftTasks(JsonObject data) {
  final index = <String, JsonObject?>{};
  for (final task in (data['tasks'] as List).whereType<JsonObject>()) {
    final id = task['id'];
    if (id is String) index[id] = index.containsKey(id) ? null : task;
  }
  return index;
}
