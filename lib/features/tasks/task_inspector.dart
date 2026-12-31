import 'dart:async';
import 'dart:math';

import 'package:vector/shared/vector_icon.dart';
import 'package:vector/shared/vector_motion.dart';
import 'package:flutter/foundation.dart' show mapEquals;
import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';

import '../../shared/vector_palette.dart';
import '../../domain/task_status.dart';
import '../../domain/task_center.dart';
import '../../core/save_change.dart';
import '../../data/draft_book.dart';
import '../../shared/recovery_strip.dart';
import '../../data/vector_document.dart';
import '../../data/workspace_store.dart';
import '../../shared/calendar_date.dart';
import '../../shared/context_actions.dart';
import 'inline_task_fields.dart';
import 'task_due_picker.dart';

part 'inspector_properties.dart';

enum _InspectorField { title, description, subtask, comment }

/// Scope transient selection and unsubmitted input to one task in one tab.
class TaskInspectorDraft {
  TextEditingValue _subtask = TextEditingValue.empty;
  double _scroll = 0;
  ({_InspectorField field, TextEditingValue value})? _resume;
}

class TaskInspector extends StatefulWidget {
  const TaskInspector({
    super.key,
    required this.store,
    required this.task,
    required this.onChanged,
    required this.onClose,
    this.focusNode,
    this.commentDrafts,
    this.draft,
    this.onOpenIdea,
    this.onOpenQuote,
    this.onOpenChat,
    this.onOpenProject,
    this.onCalendarSource,
    this.onShowInList,
  });
  final VoidCallback? onCalendarSource, onShowInList;
  final Expando<TextEditingValue>? commentDrafts;
  final TaskInspectorDraft? draft;

  static void rememberFocus(BuildContext? context) {
    final inspector = context?.findAncestorStateOfType<_TaskInspectorState>();
    final editable = context?.findAncestorWidgetOfExactType<EditableText>();
    if (inspector == null || editable == null) return;
    for (final entry in inspector._inputs.entries) {
      if (identical(editable.controller, entry.value)) {
        if (entry.key == _InspectorField.subtask &&
            inspector.widget.draft != null) {
          inspector._rememberSubtask(checkpoint: true);
        }
        inspector.widget.draft?._resume = (
          field: entry.key,
          value: entry.value.value,
        );
        return;
      }
    }
  }

  final FocusNode? focusNode;
  final VoidCallback? onOpenIdea, onOpenQuote, onOpenChat, onOpenProject;
  final WorkspaceStore store;
  final JsonObject task;
  final VoidCallback onChanged, onClose;
  @override
  State<TaskInspector> createState() => _TaskInspectorState();
}

class _TaskInspectorState extends State<TaskInspector> {
  final _sub = TextEditingController(), _comment = TextEditingController();
  final _focus = {
    for (final field in _InspectorField.values) field: FocusNode(),
  };
  late final ScrollController _scroll = ScrollController(
    initialScrollOffset: widget.draft?._scroll ?? 0,
    keepScrollOffset: false,
  )..addListener(() => widget.draft?._scroll = _scroll.offset);
  Map<_InspectorField, TextEditingController> get _inputs => {
    _InspectorField.title: _title,
    _InspectorField.description: _description,
    _InspectorField.subtask: _sub,
    _InspectorField.comment: _comment,
  };
  Timer? _timer;
  late final _title = TextEditingController(text: task['title']?.toString());
  late final _description = TextEditingController(
    text: task['note']?.toString(),
  );
  ({
    String field,
    String before,
    Map<String, dynamic> original,
    String? latest,
  })?
  _editing;

  bool _busy = false;
  bool get _writable =>
      TaskActionTarget(widget.store.document.data, task).current;
  void _stale() {
    if (!mounted) return;
    setState(() {});
    _messenger?.showSnackBar(
      const SnackBar(
        content: Text('Задача или права изменились. Проверьте данные.'),
      ),
    );
  }

  @override
  void initState() {
    super.initState();
    if (_writable) {
      _comment.value = widget.commentDrafts?[task] ?? TextEditingValue.empty;
      final draft = widget.draft;
      if (draft != null) {
        _sub.value = draft._subtask;
        final resume = draft._resume;
        draft._resume = null;
        if (resume != null &&
            _inputs[resume.field]!.text == resume.value.text) {
          _inputs[resume.field]!.selection = resume.value.selection;
          WidgetsBinding.instance.addPostFrameCallback((_) {
            if (!mounted || ModalRoute.of(context)?.isCurrent != true) return;
            _focusField(resume.field, resume.value);
          });
        }
        _sub.addListener(_rememberSubtask);
      }
    }
    _comment.addListener(_rememberComment);
  }

  // Desktop fields select all on keyboard focus. Restore only once,
  // after the editor has handled that transition.
  void _focusField(_InspectorField field, TextEditingValue value) {
    final node = _focus[field]!;
    if (node.context == null || !node.canRequestFocus || node.hasFocus) return;
    void restore() {
      node.removeListener(restore);
      final controller = _inputs[field]!;
      if (node.hasFocus && controller.text == value.text) {
        controller.selection = value.selection;
      }
    }

    node.addListener(restore);
    node.requestFocus();
  }

  void _rememberComment() {
    widget.commentDrafts?[task] = _comment.text.isEmpty ? null : _comment.value;
  }

  DraftTarget get _subTarget => draftTarget(
    DraftKind.subtask,
    id: task['id'],
    project: task['projectId'],
    origin: task['list'],
  );

  void _rememberSubtask({bool checkpoint = false}) {
    final draft = widget.draft!;
    final changed = draft._subtask.text != _sub.text;
    draft._subtask = _sub.value.copyWith(composing: TextRange.empty);
    if (!changed && (!checkpoint || _sub.text.isEmpty)) return;
    final book = widget.store.recovery;
    if (_sub.text.isEmpty) {
      book?.finish(draft);
    } else {
      book?.stage(
        draft,
        _subTarget,
        _sub.text,
        offset: _sub.selection.extentOffset,
      );
    }
  }

  Future<bool> _commit(VoidCallback apply, VoidCallback rollback) async {
    if (!mounted || _busy) return false;
    if (!_writable) {
      _stale();
      return false;
    }
    setState(() {
      apply();
      _busy = true;
    });
    widget.onChanged();
    final error = await saveOrRollback(widget.store, rollback);
    if (mounted) {
      setState(() => _busy = false);
      if (error != null) {
        widget.onChanged();
        _messenger?.showSnackBar(
          const SnackBar(
            content: Text(
              'Не удалось сохранить изменение. Попробуйте ещё раз.',
            ),
          ),
        );
      }
    }
    return error == null;
  }

  JsonObject get task => widget.task;
  bool get shared =>
      task['list'] == 'home' ||
      (_project?['members'] as List? ?? []).length > 1;
  JsonObject? get _project => (widget.store.document.data['projects'] as List)
      .cast<JsonObject>()
      .where((p) => p['id'] == task['projectId'])
      .firstOrNull;
  ScaffoldMessengerState? _messenger;

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    _messenger = ScaffoldMessenger.maybeOf(context);
  }

  Future<void> _save() async {
    _timer?.cancel();
    _timer = null;
    try {
      await widget.store.save();
    } catch (_) {
      if (_messenger?.mounted == true) {
        _messenger!.showSnackBar(
          SnackBar(
            content: const Text('Не удалось сохранить текст.'),
            action: SnackBarAction(
              label: 'Повторить',
              onPressed: () {
                if (mounted && _writable) _save();
              },
            ),
          ),
        );
      }
    }
  }

  void _edit(VoidCallback action) {
    if (!_writable) {
      _stale();
      return;
    }
    setState(action);
    widget.onChanged();
    unawaited(_save());
  }

  /// A discrete status command is rolled back on a failed save — only this
  /// command, never a newer edit. Text drafts stay in memory for a retry.
  void _status(TaskStatusChange Function(JsonObject data) transition) {
    if (!_writable) {
      _stale();
      return;
    }
    late bool Function() rollback;
    setState(() {
      rollback = runTaskStatus(widget.store.document.data, transition);
    });
    widget.onChanged();
    unawaited(
      widget.store.save().catchError((Object error) {
        if (rollback()) {
          widget.onChanged();
          if (mounted) setState(() {});
        }
        if (_messenger?.mounted == true) {
          _messenger!.showSnackBar(
            SnackBar(content: Text('Не удалось сохранить изменения. $error')),
          );
        }
      }),
    );
  }

  Widget _editor(String field, TextEditingController controller, Widget child) {
    return Focus(
      canRequestFocus: false,
      onFocusChange: (focused) {
        if (focused) {
          _editing = (
            field: field,
            before: controller.text,
            original: {if (task.containsKey(field)) field: task[field]},
            latest: task[field]?.toString(),
          );
        } else if (_editing?.field == field) {
          _editing = null;
          if (field == 'title' && controller.text.trim().isEmpty) {
            controller.text = task['title']?.toString() ?? '';
          }
        }
      },
      onKeyEvent: (_, event) {
        final edit = _editing;
        if (edit == null || edit.field != field || event is! KeyDownEvent) {
          return KeyEventResult.ignored;
        }
        final cancel = event.logicalKey == LogicalKeyboardKey.escape;
        final finish =
            event.logicalKey == LogicalKeyboardKey.enter &&
            HardwareKeyboard.instance.isControlPressed;
        if ((!cancel && !finish) || !_writable) return KeyEventResult.ignored;
        if (cancel && controller.text == edit.before) {
          return KeyEventResult.ignored;
        }
        if (cancel) {
          if (task[field]?.toString() != edit.latest) {
            _stale();
            return KeyEventResult.handled;
          }
          controller.text = edit.before;
          // Preserve the difference between absent, null and empty text.
          task.remove(field);
          task.addAll(edit.original);
          widget.onChanged();
          unawaited(_save());
        }
        if (_timer != null) {
          widget.onChanged();
          unawaited(_save());
        }
        FocusManager.instance.primaryFocus?.unfocus();
        return KeyEventResult.handled;
      },
      child: Tooltip(
        message:
            'Автосохранение · Ctrl+Enter — завершить · Esc — отменить правку',
        waitDuration: const Duration(milliseconds: 950),
        child: child,
      ),
    );
  }

  void _text(String key, String value) {
    if (!_writable) {
      _stale();
      return;
    }
    if (key == 'title' && value.trim().isEmpty) return;
    task[key] = key == 'title' ? value.trim() : value;
    final edit = _editing;
    if (edit != null && edit.field == key) {
      _editing = (
        field: key,
        before: edit.before,
        original: edit.original,
        latest: task[key]?.toString(),
      );
    }
    _timer?.cancel();
    _timer = Timer(const Duration(milliseconds: 250), () {
      widget.onChanged();
      unawaited(_save());
    });
  }

  @override
  void dispose() {
    if (_timer != null) unawaited(_save());
    _title.dispose();
    _scroll.dispose();
    for (final node in _focus.values) {
      node.dispose();
    }
    _description.dispose();
    _sub.dispose();
    _comment.dispose();
    super.dispose();
  }

  Widget _section(String text) => Padding(
    padding: const EdgeInsets.only(top: 20, bottom: 4, left: 6),
    child: Text(
      text,
      style: TextStyle(
        fontSize: 13.5,
        fontWeight: FontWeight.w600,
        color: context.appearance.color(VectorColor.text1),
      ),
    ),
  );

  void _addSub(String value) {
    if (value.trim().isEmpty) return;
    _edit(() {
      (task['subs'] as List).add({
        'id':
            's${DateTime.now().microsecondsSinceEpoch}_${Random.secure().nextInt(1 << 24)}',
        'title': value.trim(),
        'done': false,
      });
      _sub.clear();
    });
  }

  Future<void> _sendComment() async {
    final raw = _comment.text;
    if (raw.trim().isEmpty || _busy) return;
    final drafts = widget.commentDrafts;
    final source = task;
    final comments = task['comments'] as List;
    final entry = <String, dynamic>{
      'author': 'me',
      'at': DateTime.now().millisecondsSinceEpoch,
      'text': raw.trim(),
    };
    if (await _commit(
      () => comments.add(entry),
      () => comments.remove(entry),
    )) {
      if (mounted && _comment.text == raw) {
        _comment.clear();
      } else if (!mounted && drafts?[source]?.text == raw) {
        drafts?[source] = null;
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    final project = _project;
    final color = context.appearance.color;
    final target = TaskActionTarget(widget.store.document.data, task);
    final writable = target.writable;
    final memberNames = target.people;
    final owner = target.assignee ?? '';
    final due = target.due?.toString() ?? '';
    final rank = target.priority?.toString() ?? '';
    final list = task['list'] == 'home' ? 'Дом' : 'Личные задачи';
    final done = task['status'] == 'done';
    final subs = task['subs'] as List, comments = task['comments'] as List;
    return CallbackShortcuts(
      bindings: {
        const SingleActivator(LogicalKeyboardKey.escape): widget.onClose,
      },
      child: Focus(
        focusNode: widget.focusNode,
        autofocus: true,
        child: Container(
          decoration: BoxDecoration(
            color: color(VectorColor.bg1),
            border: Border(left: BorderSide(color: color(VectorColor.stroke1))),
          ),
          child: ListView(
            controller: _scroll,
            padding: const EdgeInsets.fromLTRB(16, 12, 16, 24),
            children: [
              Row(
                children: [
                  Expanded(
                    child: Wrap(
                      alignment: WrapAlignment.spaceBetween,
                      crossAxisAlignment: WrapCrossAlignment.center,
                      spacing: 6,
                      children: [
                        Text(
                          project?['title']?.toString() ?? list,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: TextStyle(
                            color: color(VectorColor.text3),
                            fontSize: 12.5,
                          ),
                        ),
                        if (widget.onShowInList != null)
                          TextButton.icon(
                            key: const ValueKey('reveal-task'),
                            style: TextButton.styleFrom(
                              minimumSize: const Size(0, 32),
                              padding: const EdgeInsets.symmetric(
                                horizontal: 6,
                              ),
                              foregroundColor: color(VectorColor.accent),
                              textStyle: const TextStyle(
                                fontSize: 12.5,
                                fontWeight: FontWeight.w600,
                              ),
                            ),
                            icon: const VectorIcon(Icons.list, size: 16),
                            label: const Text('Показать в списке'),
                            onPressed: widget.onShowInList,
                          ),
                      ],
                    ),
                  ),
                  if (widget.onCalendarSource != null)
                    IconButton(
                      key: const ValueKey('calendar-task-source'),
                      tooltip: project != null
                          ? 'Открыть проект'
                          : task['list'] == 'home'
                          ? 'Открыть «Дом»'
                          : 'Открыть личные задачи',
                      onPressed: widget.onCalendarSource,
                      icon: VectorIcon(
                        Icons.arrow_outward,
                        size: 16,
                        color: color(VectorColor.accent),
                      ),
                    )
                  else if ((widget.onOpenIdea != null ||
                          widget.onOpenChat != null ||
                          widget.onOpenQuote != null) &&
                      widget.onOpenProject != null &&
                      project != null)
                    IconButton(
                      tooltip: 'Открыть проект',
                      onPressed: widget.onOpenProject,
                      icon: VectorIcon(
                        Icons.arrow_outward,
                        size: 16,
                        color: color(VectorColor.accent),
                      ),
                    ),
                  if (!writable)
                    const Tooltip(
                      message: 'Только чтение',
                      child: VectorIcon(Icons.lock_outline, size: 15),
                    ),
                  IconButton(
                    constraints: const BoxConstraints.tightFor(
                      width: 32,
                      height: 32,
                    ),
                    padding: EdgeInsets.zero,
                    tooltip: 'Закрыть (Esc)',
                    onPressed: widget.onClose,
                    icon: const VectorIcon(Icons.close, size: 16),
                  ),
                ],
              ),
              if (widget.onOpenChat != null)
                Align(
                  alignment: Alignment.centerLeft,
                  child: TextButton.icon(
                    onPressed: widget.onOpenChat,
                    icon: const VectorIcon(Icons.chat_bubble_outline, size: 16),
                    label: const Text('Сообщение чата'),
                  ),
                ),
              if (widget.onOpenQuote != null)
                Align(
                  alignment: Alignment.centerLeft,
                  child: TextButton.icon(
                    onPressed: widget.onOpenQuote,
                    icon: const VectorIcon(Icons.format_quote, size: 16),
                    label: const Text('Фрагмент заметки'),
                  ),
                ),
              if (widget.onOpenIdea != null)
                Align(
                  alignment: Alignment.centerLeft,
                  child: TextButton.icon(
                    onPressed: widget.onOpenIdea,
                    icon: const VectorIcon(Icons.lightbulb_outline, size: 15),
                    label: const Text('Исходная мысль'),
                  ),
                ),
              Row(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Checkbox(
                    value: done,
                    visualDensity: VisualDensity.compact,
                    materialTapTargetSize: MaterialTapTargetSize.shrinkWrap,
                    onChanged: !writable || _busy
                        ? null
                        : (v) => _status(
                            (data) => toggleTaskStatus(
                              data,
                              spaceId: data['activeWs'] as String,
                              taskId: task['id'] as String,
                            ),
                          ),
                  ),
                  Expanded(
                    child: _editor(
                      'title',
                      _title,
                      TextField(
                        readOnly: !writable,
                        controller: _title,
                        selectAllOnFocus: false,
                        focusNode: _focus[_InspectorField.title],
                        maxLines: null,
                        decoration: InputDecoration(
                          hintText: 'Название дела',
                          contentPadding: const EdgeInsets.symmetric(
                            vertical: 4,
                          ),
                          border: InputBorder.none,
                          focusedBorder: UnderlineInputBorder(
                            borderSide: BorderSide(
                              color: color(VectorColor.accentLine),
                            ),
                          ),
                          isDense: true,
                        ),
                        style: TextStyle(
                          fontSize: 18,
                          height: 1.28,
                          fontWeight: FontWeight.w600,
                          decoration: done ? TextDecoration.lineThrough : null,
                        ),
                        onChanged: (v) => _text('title', v),
                      ),
                    ),
                  ),
                ],
              ),
              Padding(
                padding: const EdgeInsets.only(left: 32, top: 4, bottom: 12),
                child: _editor(
                  'note',
                  _description,
                  TextField(
                    readOnly: !writable,
                    controller: _description,
                    focusNode: _focus[_InspectorField.description],
                    minLines: 1,
                    maxLines: null,
                    decoration: InputDecoration(
                      hintText: 'Добавить описание',
                      isDense: true,
                      contentPadding: const EdgeInsets.symmetric(vertical: 6),
                      hintStyle: TextStyle(color: color(VectorColor.text3)),
                      border: InputBorder.none,
                      focusedBorder: UnderlineInputBorder(
                        borderSide: BorderSide(
                          color: color(VectorColor.accentLine),
                        ),
                      ),
                    ),
                    style: TextStyle(
                      fontSize: 13.5,
                      height: 1.35,
                      color: color(VectorColor.text2),
                    ),
                    onChanged: (v) => _text('note', v),
                  ),
                ),
              ),
              _location(
                target,
                'projectId',
                'Место',
                project == null
                    ? task['list'] ?? 'personal'
                    : 'p:${project['id']}',
              ),
              if (project?['stagesOn'] == true)
                _location(target, 'stageId', 'Этап', task['stageId'] ?? ''),
              if (project != null && (project['groups'] as List).isNotEmpty)
                _location(target, 'groupId', 'Группа', task['groupId'] ?? ''),
              if (project != null)
                _property(
                  target,
                  TaskField.status,
                  target.status ?? 'todo',
                  inlineStatuses,
                  icon: statusGlyph(context, target.status),
                ),
              _property(
                target,
                TaskField.due,
                due,
                taskDueChoices,
                display: due.isEmpty ? 'Без срока' : shortCalendarDate(due, ''),
              ),
              _property(
                target,
                TaskField.priority,
                rank,
                inlinePriorities,
                icon: rank.isEmpty
                    ? null
                    : TaskFieldMenu.priorityGlyph(context, rank),
              ),
              if (shared)
                _property(
                  target,
                  TaskField.owner,
                  owner,
                  memberNames,
                  icon: owner.isNotEmpty && memberNames.containsKey(owner)
                      ? _Avatar(memberNames[owner]!)
                      : null,
                ),
              _section(
                subs.isEmpty
                    ? 'Подзадачи'
                    : 'Подзадачи  ${subs.where((s) => s['done'] == true).length}/${subs.length}',
              ),
              for (final sub in subs)
                Row(
                  children: [
                    Checkbox(
                      value: sub['done'] == true,
                      onChanged: !writable
                          ? null
                          : (v) => _edit(() => sub['done'] = v == true),
                    ),
                    Expanded(
                      child: TextFormField(
                        key: ValueKey(sub['id']),
                        readOnly: !writable,
                        initialValue: sub['title']?.toString(),
                        decoration: const InputDecoration(
                          border: InputBorder.none,
                          isDense: true,
                        ),
                        onChanged: (v) {
                          if (!_writable) {
                            _stale();
                            return;
                          }
                          sub['title'] = v;
                          _timer?.cancel();
                          _timer = Timer(
                            const Duration(milliseconds: 250),
                            _save,
                          );
                        },
                      ),
                    ),
                    IconButton(
                      tooltip: 'Удалить подзадачу',
                      onPressed: !writable
                          ? null
                          : () => _edit(() => subs.remove(sub)),
                      icon: const VectorIcon(Icons.close, size: 14),
                    ),
                  ],
                ),
              if (writable)
                TextField(
                  controller: _sub,
                  selectAllOnFocus: false,
                  focusNode: _focus[_InspectorField.subtask],
                  onSubmitted: _addSub,
                  style: const TextStyle(fontSize: 13.5),
                  decoration: InputDecoration(
                    isDense: true,
                    contentPadding: const EdgeInsets.symmetric(vertical: 7),
                    hintText: 'Добавить подзадачу',
                    prefixIcon: const VectorIcon(Icons.add, size: 15),
                    prefixIconConstraints: const BoxConstraints.tightFor(
                      width: 30,
                    ),
                    focusedBorder: UnderlineInputBorder(
                      borderSide: BorderSide(
                        color: color(VectorColor.accentLine),
                      ),
                    ),
                    border: InputBorder.none,
                  ),
                ),
              if (writable && widget.draft != null)
                RecoveryStrip(
                  book: widget.store.recovery,
                  owner: widget.draft!,
                  target: _subTarget,
                  available: () => _sub.text.isEmpty && !_busy && _writable,
                  restore: (item) {
                    _sub.value = resumedValue(item);
                    _focusField(_InspectorField.subtask, _sub.value);
                  },
                ),
              if (shared) ...[
                _section('Комментарии'),
                for (final comment in comments)
                  Padding(
                    padding: const EdgeInsets.symmetric(
                      vertical: 5,
                      horizontal: 6,
                    ),
                    child: Row(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        _Avatar(memberNames[comment['author']] ?? ''),
                        const SizedBox(width: 8),
                        Expanded(
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Text(
                                memberNames[comment['author']] ?? 'Участник',
                                style: const TextStyle(
                                  fontSize: 12,
                                  fontWeight: FontWeight.w600,
                                ),
                              ),
                              SelectableText(
                                comment['text']?.toString() ?? '',
                                style: const TextStyle(fontSize: 13.5),
                              ),
                            ],
                          ),
                        ),
                      ],
                    ),
                  ),
                if (writable)
                  TextField(
                    controller: _comment,
                    selectAllOnFocus: false,
                    focusNode: _focus[_InspectorField.comment],
                    onSubmitted: (_) => _sendComment(),
                    style: const TextStyle(fontSize: 13.5),
                    decoration: InputDecoration(
                      isDense: true,
                      hintText: 'Написать комментарий — Enter',
                      contentPadding: const EdgeInsets.symmetric(
                        horizontal: 6,
                        vertical: 10,
                      ),
                      border: InputBorder.none,
                      enabledBorder: InputBorder.none,
                      focusedBorder: OutlineInputBorder(
                        borderSide: BorderSide(
                          color: color(VectorColor.accentLine),
                        ),
                        borderRadius: BorderRadius.circular(4),
                      ),
                      suffixIconConstraints: const BoxConstraints.tightFor(
                        width: 34,
                        height: 34,
                      ),
                      suffixIcon: ValueListenableBuilder(
                        valueListenable: _comment,
                        builder: (_, v, _) => IconButton(
                          padding: EdgeInsets.zero,
                          tooltip: 'Отправить',
                          color: color(VectorColor.accent),
                          onPressed: _busy || v.text.trim().isEmpty
                              ? null
                              : _sendComment,
                          icon: const VectorIcon(Icons.send_outlined, size: 16),
                        ),
                      ),
                    ),
                  ),
              ],
            ],
          ),
        ),
      ),
    );
  }
}
