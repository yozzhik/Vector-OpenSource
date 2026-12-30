import 'package:flutter/widgets.dart' show StringCharacters;

import '../../core/save_change.dart';
import '../../data/vector_document.dart';
import '../../data/workspace_store.dart';
import '../../domain/ideas.dart';
import '../../domain/proposal_rule.dart';
import '../../domain/task_source.dart';
import '../projects/projects.dart';
import '../tasks/list_tasks.dart';

part 'idea_task_list.dart';

/// Local working copy. A retained draft cannot silently target a different
/// row, workspace or another project's stage after the picker closes.
class IdeaTaskDraft {
  IdeaTaskDraft(IdeaInbox inbox, int index)
    : this.from(IdeaSource(inbox, index));
  IdeaTaskDraft.from(this.origin) {
    if (origin case ChatSource chat when chat.proposal != null) {
      projectId = chat.quote.room;
    }
    final text = draftText.trim();
    final lineEnd = text.indexOf(RegExp(r'[\r\n]'));
    final first = lineEnd < 0 ? text : text.substring(0, lineEnd).trimRight();
    title = first.characters.take(80).toString().trimRight();
    if (title.length < first.length && first[title.length].trim().isNotEmpty) {
      final space = title.lastIndexOf(RegExp(r'\s'));
      if (space > 0) title = title.substring(0, space).trimRight();
    }
    description = first.length > title.length
        ? draftText
        : lineEnd < 0
        ? ''
        : text.substring(lineEnd).trimLeft();
  }

  final TaskSource origin;
  String get source => origin.text;
  String get draftText => switch (origin) {
    ChatSource chat => chat.draftText,
    IdeaSource idea => idea.draftText,
    _ => source,
  };
  late String title, description;
  String? projectId;
  ({String project, String id})? stage;
  DateTime? due;
  String? priority;

  static bool selectable(JsonObject p) =>
      p['id'] is String &&
      p['id'] != '' &&
      p['hidden'] != true &&
      p['archived'] != true;

  bool canSelect(JsonObject p) {
    final source = origin;
    if (source is IdeaSource &&
        source.proposal != null &&
        (p['members'] is! List || !(p['members'] as List).contains('me'))) {
      return false;
    }
    return selectable(p) && (source is! ChatSource || source.allows(p));
  }

  JsonObject? project(JsonObject data) => (data['projects'] as List)
      .cast<JsonObject>()
      .where((p) => p['id'] == projectId && canSelect(p))
      .singleOrNull;

  Iterable<JsonObject> stages(JsonObject? project) =>
      project?['stagesOn'] == true && project?['stages'] is List
      ? (project!['stages'] as List).whereType<JsonObject>().where(selectable)
      : const [];

  JsonObject build(
    VectorDocument document, {
    IdeaTaskItem? item,
    num? afterOrder,
  }) {
    final name = (item?.title ?? title).trim();
    final p = project(document.data);
    if (name.isEmpty) throw StateError('Введите название задачи.');
    if (projectId != null && p == null) {
      throw StateError(
        'Проект недоступен. Выберите другой проект или личный список.',
      );
    }
    final selected = stage;
    if (selected != null &&
        (selected.project != projectId ||
            stages(p).where((s) => s['id'] == selected.id).singleOrNull ==
                null)) {
      throw StateError('Этап недоступен в этом проекте. Выберите этап заново.');
    }
    if (!const {null, 'low', 'med', 'high'}.contains(priority)) {
      throw StateError('Выберите важность заново.');
    }
    final includeSchedule = item == null || origin is ChatSource;
    final day = includeSchedule ? due : null;
    return buildListTask(
      document,
      'personal',
      (
        title: name,
        due: day == null
            ? null
            : DateTime.utc(
                day.year,
                day.month,
                day.day,
              ).toIso8601String().substring(0, 10),
        priority: includeSchedule ? priority : null,
        assignee: null,
        stageId: selected?.id,
        groupId: null,
      ),
      DateTime.now(),
      project: p,
      afterOrder: afterOrder,
    )..['note'] = item?.note ?? description;
  }
}

/// Shared by all open draft entry points. Do not start a second inbox mutation
/// while the first may still roll back, or switch spaces during that write.
class IdeaWriter {
  IdeaWriter(this.store);
  final WorkspaceStore store;
  Future<Object?>? _pending;

  bool get busy => _pending != null;
  Future<void> flush() async {
    final error = await _pending;
    if (error != null) throw error;
  }

  Future<JsonObject?> commit(
    IdeaInbox inbox, {
    int? index,
    String? text,
    JsonObject? project,
    IdeaDestination? destination,
    String? noteTitle,
  }) async {
    if (_pending != null) throw StateError('Дождитесь сохранения мысли.');
    final change = inbox.apply(
      store.document.data,
      index: index,
      text: text,
      project: project,
      destination: destination,
      noteTitle: noteTitle,
      nextId: () => newEntityId('idea'),
      noteId: project == null ? null : newEntityId('n'),
    );
    await _save(change.rollback);
    return change.note;
  }

  Future<void> updateRule(
    LocalProposals queue,
    void Function() Function() change,
  ) async {
    if (busy || !queue.readable(store.document.data)) {
      throw StateError('Предложения недоступны.');
    }
    final rollback = change();
    try {
      await _save(rollback);
    } catch (_) {
      throw StateError(
        'Не удалось сохранить изменения. Проверьте доступ к диску и повторите.',
      );
    }
  }

  VectorDocument _check(IdeaTaskDraft draft) {
    if (busy) throw StateError('Дождитесь сохранения.');
    final document = store.document;
    final data = document.data;
    draft.origin.check(data);
    return document;
  }

  Future<JsonObject> createTask(IdeaTaskDraft draft) async {
    final document = _check(draft);
    final slot = draft.origin.slot;
    if (slot != null && slot is! String) {
      throw StateError('Откройте список задач заново.');
    }
    final origin = draft.origin;
    final existing = origin is IdeaSource
        ? origin.inbox.taskAt(origin.index)
        : slot == null
        ? null
        : origin.indexTasks()[slot];
    if (origin is QuoteSource && slot != null && existing == null) {
      throw StateError('Прежняя задача удалена. Добавьте отдельный пункт.');
    }
    if (existing != null) return existing;
    final task = draft.build(document);
    await _apply(document, draft, [task], task['id']);
    return task;
  }

  Future<List<JsonObject>> createTasks(IdeaTaskList list) async {
    final draft = list.destination;
    final document = _check(draft);
    final current = draft.origin.slot;
    final selected = list.selected.toList();
    if (selected.isEmpty) throw StateError('Выберите хотя бы один пункт.');
    if (!identical(list._original, current)) {
      // A repeated submit may see its own committed revision. Never apply
      // an outdated working copy over another tab's pending edits.
      final saved = IdeaTaskList(draft);
      if (saved.id == list.id) {
        final tasks = {for (final row in saved.items) row.id: row.task};
        final previous = selected
            .map((row) => tasks[row.id])
            .whereType<JsonObject>()
            .toList();
        if (previous.length == selected.length) return previous;
      }
      throw StateError('Список изменился. Откройте его заново.');
    }
    final added = <JsonObject>[];
    final rows = <JsonObject>[];
    final seen = <String>{};
    for (final row in list.items) {
      if (!seen.add(row.id)) throw StateError('Повторяющийся пункт.');
      var taskId = row.taskId;
      if (taskId == null && row.selected) {
        final task = draft.build(
          document,
          item: row,
          afterOrder: added.lastOrNull?['order'],
        );
        added.add(task);
        taskId = task['id'];
      }
      rows.add({
        'id': row.id,
        if (taskId != null)
          'taskId': taskId
        else ...{
          'title': row.title,
          'note': row.note,
        },
      });
    }
    await _apply(document, draft, added, {'id': list.id, 'items': rows});
    return added;
  }

  Future<void> _apply(
    VectorDocument document,
    IdeaTaskDraft draft,
    List<JsonObject> added,
    Object slot,
  ) async {
    final rollback = draft.origin.attach(document.data, added, slot);
    await _save(rollback);
    if (!identical(document, store.document)) {
      throw StateError('Пространство изменилось.');
    }
  }

  Future<void> _save(void Function() rollback) async {
    try {
      final error = await (_pending = saveOrRollback(store, rollback));
      if (error != null) throw error;
    } finally {
      _pending = null;
    }
  }
}
