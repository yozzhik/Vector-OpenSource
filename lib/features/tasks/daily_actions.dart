part of 'task_list_page.dart';

extension _DailyActions on TaskListPageState {
  Future<void> _add(String text) async {
    if (text.trim().isEmpty || _busy || !_canAdd) return;
    final doc = widget.store.document;
    final view = _view;
    final book = widget.store.recovery;
    final task = createListTask(doc, widget.list, text, DateTime.now());
    final target = TaskActionTarget(doc.data, task);
    if (!target.writable) return;
    if (_memberFilter != null && !target.people.containsKey(_memberFilter)) {
      _changeView(() => view.member = null);
      return;
    }
    // Explicit quick commands such as !завтра and !важно take precedence.
    if (_due.isNotEmpty) task['due'] ??= _due;
    if (_priority.isNotEmpty) task['priority'] ??= _priority;
    task['assignee'] ??= _memberFilter;
    final tasks = doc.data['tasks'] as List;
    if (!await _edit(
      () => tasks.add(task),
      () => tasks.remove(task),
      added: task,
    )) {
      return;
    }
    // A route may have been closed during the write. Never resurrect a
    // submitted draft on Back, or clear a newer one typed during the save.
    book?.finish(view, matching: text);
    if (book != null) unawaited(book.flush());
    if (view.draft == text) {
      view.draft = '';
      view.due = view.priority = null;
    }
    if (!mounted || !identical(doc, widget.store.document) || view != _view) {
      return;
    }
    if (_input.text == text) _draftChanged(_input.clear);
    widget.onViewChange?.call();
    _focus.requestFocus();
    if (!_daily.groups.values.any((rows) => rows.contains(task))) {
      ScaffoldMessenger.of(context)
        ..removeCurrentSnackBar()
        ..showSnackBar(
          SnackBar(
            content: const Text('Новое дело не входит в текущий фильтр'),
            action: SnackBarAction(
              label: 'Открыть',
              onPressed: () {
                if (mounted &&
                    identical(doc, widget.store.document) &&
                    TaskActionTarget(doc.data, task).current) {
                  widget.onOpen(task);
                }
              },
            ),
          ),
        );
    }
  }

  /// Keep the snapshot that produced the menu. TaskSurface checks it again
  /// after dismissal, even if a filter or a project changed in the meantime.
  Map<String, ({String label, IconData icon, VoidCallback run})> _quickActions(
    JsonObject task,
  ) {
    final done = task['status'] == 'done';
    final doing = task['status'] == 'doing';
    final high = task['priority'] == 'high';
    return {
      'status': (
        label: done
            ? 'Вернуть в работу'
            : doing
            ? 'Завершить дело'
            : 'Начать дело',
        icon: doing ? Icons.done : Icons.play_arrow_outlined,
        run: () => _setStatus(task, doing ? 'done' : 'doing'),
      ),
      if (!done) ...{
        'today': (
          label: 'На сегодня',
          icon: Icons.today_outlined,
          run: () => _changeField(task, due: taskDay(DateTime.now())),
        ),
        'tomorrow': (
          label: 'На завтра',
          icon: Icons.arrow_forward,
          run: () =>
              _changeField(task, due: taskDay(DateTime.now(), offset: 1)),
        ),
        'important': (
          label: high ? 'Снять приоритет' : 'Высокий приоритет',
          icon: Icons.flag_outlined,
          run: () => _changeField(task, priority: high ? '' : 'high'),
        ),
      },
    };
  }

  void _setStatus(JsonObject task, String value) {
    final data = widget.store.document.data;
    final target = TaskActionTarget(data, task);
    if (_busy || !target.current || target.status == value) return;
    late TaskStatusChange change;
    _editFields(
      task,
      () => change = target.applyStatus(data, value),
      () => undoTaskStatus(data, change),
    );
  }

  void _changeField(JsonObject task, {String? due, String? priority}) {
    final data = widget.store.document.data;
    final target = TaskActionTarget(data, task);
    if (_busy || !target.current || due != null && target.due == due) return;
    late VoidCallback restore;
    _editFields(
      task,
      () => restore = due != null
          ? target.rescheduleDue(data, due)
          : target.prioritize(data, priority!),
      () => restore(),
    );
  }

  /// The original rollback also serves as undo. If persisting that undo
  /// fails, restore only the modified fields and only on the same live task.
  Future<bool> _editFields(
    JsonObject task,
    VoidCallback change,
    VoidCallback rollback,
  ) async {
    final data = widget.store.document.data;
    final before = TaskActionTarget(data, task);
    if (_busy || !before.current) return false;
    late TaskActionTarget after;
    late JsonObject changed;
    final ok = await _edit(() {
      change();
      after = TaskActionTarget(data, task);
      changed = {
        if (before.status != after.status ||
            before.completed != after.completed) ...{
          'status': after.status,
          'completed': after.completed,
        },
        if (before.priority != after.priority) 'priority': after.priority,
        if (before.due != after.due) 'due': after.due,
        if (before.assignee != after.assignee) 'assignee': after.assignee,
      };
    }, rollback);
    bool valid(TaskActionTarget snapshot) =>
        mounted &&
        identical(widget.store.document.data, data) &&
        snapshot.current &&
        snapshot.due == task['due'];
    if (!mounted || !ok || changed.isEmpty || !valid(after)) return ok;
    final messenger = ScaffoldMessenger.of(context);
    final message = changed.containsKey('status')
        ? inlineStatuses[after.status]
        : changed.containsKey('due')
        ? 'Срок изменён'
        : changed.containsKey('priority')
        ? 'Приоритет изменён'
        : 'Исполнитель изменён';
    messenger
      ..removeCurrentSnackBar()
      ..showSnackBar(
        SnackBar(
          content: Text(
            '$message · ${task['title']}',
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
          ),
          action: SnackBarAction(
            label: 'Отменить',
            onPressed: () {
              if (!valid(after) ||
                  _busy ||
                  changed.containsKey('assignee') &&
                      before.assignee != null &&
                      !after.people.containsKey(before.assignee)) {
                if (messenger.mounted) {
                  messenger.showSnackBar(
                    const SnackBar(
                      content: Text(
                        'Дело или доступ изменились. Проверьте список.',
                      ),
                    ),
                  );
                }
                return;
              }
              _edit(rollback, () {
                if (valid(before)) task.addAll(changed);
              });
            },
          ),
        ),
      );
    return true;
  }
}
