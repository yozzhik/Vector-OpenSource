part of 'idea_writer.dart';

class IdeaTaskItem {
  IdeaTaskItem._(this.id, this.title, this.note, [this.taskId, this.task]);

  final String id;
  String title, note;
  bool selected = false;
  final String? taskId;
  final JsonObject? task;
  bool get created => taskId != null;
}

/// Detached review. Persist the exact remaining items with the new links;
/// never regenerate them from a possibly edited source on the second pass.
class IdeaTaskList {
  IdeaTaskList(IdeaTaskDraft single)
    : destination = IdeaTaskDraft.from(single.origin),
      _original = single.origin.slot {
    final slot = _original;
    final tasks = single.origin.indexTasks();
    final taskIds = <String>{};
    void linked(String key, String taskId) {
      if (taskId.isEmpty ||
          !taskIds.add(taskId) ||
          tasks.containsKey(taskId) && tasks[taskId] == null) {
        throw StateError('Неоднозначная связь с задачей.');
      }
      final task = tasks[taskId];
      _items.add(
        IdeaTaskItem._(
          key,
          task?['title']?.toString() ?? 'Задача удалена',
          '',
          taskId,
          task,
        ),
      );
    }

    if (slot == null || slot is String) {
      id = newEntityId('review');
      if (slot is String) linked(newEntityId('item'), slot);
      // A repeated quote opens the existing task. "Добавить пункт" is
      // the explicit path to another task, including one with equal text.
      if (slot is String && single.origin is QuoteSource) return;
      for (final title in suggestions(single.draftText)) {
        add(title);
      }
      return;
    }
    Never invalid() =>
        throw StateError('Список повреждён. Проверьте резервную копию.');
    if (slot is! Map ||
        slot['id'] is! String ||
        slot['id'] == '' ||
        slot['items'] is! List) {
      invalid();
    }
    id = slot['id'];
    final seen = <String>{};
    for (final row in slot['items']) {
      if (row is! Map ||
          row['id'] is! String ||
          row['id'] == '' ||
          !seen.add(row['id'])) {
        invalid();
      }
      if (row['taskId'] is String) {
        linked(row['id'], row['taskId']);
      } else if (row['taskId'] == null &&
          row['title'] is String &&
          row['note'] is String) {
        _items.add(IdeaTaskItem._(row['id'], row['title'], row['note']));
      } else {
        invalid();
      }
    }
    // Stable grouping keeps completed links separate from mergeable rows.
    final remaining = pending.toList();
    _items.removeWhere((row) => !row.created);
    _items.addAll(remaining);
  }

  final IdeaTaskDraft destination;
  final Object? _original;
  late final String id;
  final _items = <IdeaTaskItem>[];
  Iterable<IdeaTaskItem> get items => _items;
  Iterable<IdeaTaskItem> get pending => _items.where((e) => !e.created);
  Iterable<IdeaTaskItem> get selected => pending.where((e) => e.selected);

  static final _marker = RegExp(
    r'^(?:(?:[-*+•–—▪◦]|\d+[.)])(?:\s+|$)(?:\[[ xXхХ]\](?:\s+|$))?|\[[ xXхХ]\](?:\s+|$))',
  );
  static Iterable<String> suggestions(String source) {
    final lines = source
        .split(RegExp(r'[\r\n]+'))
        .map((s) => s.trim())
        .where((s) => s.isNotEmpty);
    final marked = lines.where(_marker.hasMatch);
    return marked.isEmpty
        ? lines
        : marked
              .map((s) => s.replaceFirst(_marker, '').trim())
              .where((s) => s.isNotEmpty);
  }

  IdeaTaskItem add(String title, [String note = '']) {
    final item = IdeaTaskItem._(newEntityId('item'), title, note);
    _items.add(item);
    return item;
  }

  int _check(IdeaTaskItem item) {
    final index = _items.indexOf(item);
    if (item.created || index < 0) throw StateError('Пункт недоступен.');
    return index;
  }

  void remove(IdeaTaskItem item) => _items.removeAt(_check(item));

  void mergeUp(IdeaTaskItem item) {
    final index = _check(item);
    if (index == 0 || _items[index - 1].created) {
      throw StateError('Нет предыдущего пункта.');
    }
    final previous = _items[index - 1];
    previous.title = [previous.title, item.title].join(' · ');
    previous.note = [
      previous.note,
      item.note,
    ].where((s) => s.isNotEmpty).join('\n');
    previous.selected = previous.selected && item.selected;
    _items.removeAt(index);
  }

  static bool canSplit(String title, int offset) =>
      offset > 0 &&
      offset < title.length &&
      title.substring(0, offset).trim().isNotEmpty &&
      title.substring(offset).trim().isNotEmpty &&
      _boundary(title, offset);

  static bool _boundary(String text, int offset) {
    for (final character in text.characters) {
      offset -= character.length;
      if (offset <= 0) return offset == 0;
    }
    return false;
  }

  void split(IdeaTaskItem item, int offset) {
    final index = _check(item);
    if (!canSplit(item.title, offset)) {
      throw StateError('Поставьте курсор между словами.');
    }
    final rest = item.title.substring(offset).trimLeft();
    item.title = item.title.substring(0, offset).trimRight();
    _items.insert(index + 1, IdeaTaskItem._(newEntityId('item'), rest, ''));
  }
}
