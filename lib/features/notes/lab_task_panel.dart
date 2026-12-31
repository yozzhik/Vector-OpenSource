part of 'project_notes.dart';

extension _LabTaskPanel on _ProjectNotesState {
  bool get _panelAvailable =>
      widget.projectHeader != null &&
      widget.openTask != null &&
      widget.store != null &&
      _hasProject;

  void _dismissTasks() {
    _refresh(() => _tasksOpen = false);
    if (editing && !live) bodyFocus.requestFocus();
  }

  Future<void> _addFromLab() async {
    if (_tasksBusy || !_canWriteProject) return;
    final document = widget.store!.document;
    final space = document.data['activeWs'];
    final owner = widget.project;
    var name = '';
    final title = await showVectorDialog<String>(
      context: context,
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, update) {
          void finish() {
            if (name.isNotEmpty) Navigator.pop(ctx, name);
          }

          return VectorDialog(
            title: const Text('Добавить задачу'),
            content: DialogTitleField(
              key: const ValueKey('lab-task-title'),
              label: 'Название задачи',
              initialValue: '',
              onChanged: (v) => update(() => name = v.trim()),
              onSubmitted: (_) => finish(),
            ),
            confirmLabel: 'Добавить',
            onConfirm: name.isEmpty ? null : finish,
          );
        },
      ),
    );
    if (!mounted ||
        !_visible ||
        title == null ||
        !_panelAvailable ||
        !_canWriteProject ||
        !identical(widget.project, owner) ||
        !identical(document, widget.store!.document) ||
        document.data['activeWs'] != space) {
      return;
    }
    final task = createListTask(
      document,
      '',
      title,
      DateTime.now(),
      project: owner,
    );
    if ((task['title'] as String).trim().isEmpty) return;
    final list = document.data['tasks'] as List;
    _refresh(() => _tasksBusy = true);
    try {
      final ok = await (widget.commitTask ?? widget.commit)(
        () => list.add(task),
        () => list.remove(task),
      );
      if (ok && mounted && _taskFilter == 2) _refresh(() => _taskFilter = 1);
    } finally {
      if (mounted) _refresh(() => _tasksBusy = false);
    }
  }

  Future<void> _toggleFromLab(
    TaskActionTarget target,
    TaskListTarget row,
  ) async {
    if (!_visible ||
        _tasksBusy ||
        !_panelAvailable ||
        !_canWriteProject ||
        !row.current(widget.store!.document.data) ||
        !target.current) {
      return;
    }
    bool Function()? undo;
    _refresh(() => _tasksBusy = true);
    try {
      await (widget.commitTask ?? widget.commit)(() {
        undo = runTaskStatus(
          target.data,
          (d) => toggleTaskStatus(d, spaceId: target.space, taskId: target.id),
        );
      }, () => undo?.call());
    } finally {
      if (mounted) _refresh(() => _tasksBusy = false);
    }
  }

  Widget _projectTaskPane(bool floating) {
    final data = widget.store!.document.data;
    final ids = <String>{}, ambiguous = <String>{};
    for (final task in widget.tasks) {
      final id = task['id'];
      if (id is String && !ids.add(id)) ambiguous.add(id);
    }
    final all = widget.tasks
        .where(
          (t) =>
              t['projectId'] == widget.project['id'] &&
              t['id'] is String &&
              t['id'] != '' &&
              !ambiguous.contains(t['id']) &&
              visibleTaskRow(t),
        )
        .toList();
    final count = all.where((t) => t['status'] == 'done').length;
    final rows = all
        .where(
          (t) =>
              _taskFilter == 0 || (t['status'] == 'done') == (_taskFilter == 2),
        )
        .toList();
    const filters = ['Все', 'Активные', 'Готово'];
    return Material(
      color: _color(VectorColor.bg1),
      child: Container(
        padding: const EdgeInsets.fromLTRB(12, 9, 10, 8),
        decoration: BoxDecoration(
          border: Border(left: BorderSide(color: _color(VectorColor.stroke2))),
        ),
        child: FocusTraversalGroup(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Row(
                children: [
                  const Expanded(
                    child: Text(
                      'Задачи',
                      style: TextStyle(
                        fontSize: 15,
                        fontWeight: FontWeight.w600,
                      ),
                    ),
                  ),
                  if (all.isNotEmpty)
                    Text(
                      '$count / ${all.length}',
                      style: TextStyle(
                        fontSize: 13,
                        color: _color(VectorColor.text2),
                      ),
                    ),
                  const SizedBox(width: 8),
                  IconButton(
                    tooltip: 'Закрыть список задач',
                    autofocus: floating,
                    onPressed: _dismissTasks,
                    icon: const VectorIcon(Icons.close, size: 16),
                  ),
                ],
              ),
              if (all.isNotEmpty)
                LinearProgressIndicator(
                  value: count / all.length,
                  minHeight: 3,
                  color: _color(VectorColor.accent),
                  backgroundColor: _color(VectorColor.stroke2),
                ),
              const SizedBox(height: 12),
              Row(
                children: [
                  for (final (i, label) in filters.indexed)
                    Expanded(
                      flex: i == 1 ? 4 : 3,
                      child: Semantics(
                        selected: i == _taskFilter,
                        child: TextButton(
                          key: ValueKey('lab-filter-$i'),
                          style: TextButton.styleFrom(
                            backgroundColor: _taskFilter == i
                                ? _color(VectorColor.accent)
                                      .withValues(alpha: .12)
                                : null,
                            foregroundColor: _color(
                              _taskFilter == i
                                  ? VectorColor.accent
                                  : VectorColor.text2,
                            ),
                            padding: EdgeInsets.zero,
                            shape: RoundedRectangleBorder(
                              borderRadius: BorderRadius.circular(7),
                            ),
                          ),
                          onPressed: () => _refresh(() => _taskFilter = i),
                          child: Text(
                            label,
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: const TextStyle(fontSize: 13),
                          ),
                        ),
                      ),
                    ),
                ],
              ),
              const SizedBox(height: 7),
              Expanded(
                child: rows.isEmpty
                    ? Padding(
                        padding: const EdgeInsets.fromLTRB(6, 14, 0, 0),
                        child: Text(
                          all.isEmpty
                              ? 'В проекте пока нет задач'
                              : _taskFilter == 2
                              ? 'Нет выполненных задач'
                              : 'Все задачи выполнены',
                          style: TextStyle(
                            color: _color(VectorColor.text3),
                            fontSize: 13,
                          ),
                        ),
                      )
                    : ListView.builder(
                        primary: false,
                        key: ValueKey('lab-list-$_taskFilter'),
                        itemCount: rows.length,
                        itemBuilder: (_, index) {
                          final t = rows[index];
                          final row = TaskListTarget(data, t);
                          final action = TaskActionTarget(data, t);
                          final done = t['status'] == 'done';
                          final title = t['title']?.toString() ?? '';
                          return Row(
                            key: ValueKey('lab-row-${t['id']}'),
                            children: [
                              Checkbox(
                                key: ValueKey('lab-check-${t['id']}'),
                                value: done,
                                semanticLabel: done
                                    ? 'Вернуть в работу задание «$title»'
                                    : 'Выполнить задание «$title»',
                                visualDensity: VisualDensity.compact,
                                onChanged: !_tasksBusy && action.writable
                                    ? (_) => _toggleFromLab(action, row)
                                    : null,
                              ),
                              Expanded(
                                child: Tooltip(
                                  message: title,
                                  child: InkWell(
                                    borderRadius: BorderRadius.circular(6),
                                    onTap: () {
                                      if (!_panelAvailable ||
                                          !row.current(
                                            widget.store!.document.data,
                                          )) {
                                        return;
                                      }
                                      _refresh(() => _tasksOpen = false);
                                      widget.openTask!(t);
                                    },
                                    child: Padding(
                                      padding: const EdgeInsets.symmetric(
                                        vertical: 10,
                                        horizontal: 4,
                                      ),
                                      child: Text(
                                        title,
                                        maxLines: 2,
                                        overflow: TextOverflow.ellipsis,
                                        style: TextStyle(
                                          fontSize: 14,
                                          color: _color(
                                            done
                                                ? VectorColor.text3
                                                : VectorColor.text1,
                                          ),
                                          decoration: done
                                              ? TextDecoration.lineThrough
                                              : null,
                                        ),
                                      ),
                                    ),
                                  ),
                                ),
                              ),
                            ],
                          );
                        },
                      ),
              ),
              if (_canWriteProject)
                Align(
                  alignment: Alignment.centerLeft,
                  child: TextButton.icon(
                    key: const ValueKey('lab-task-add'),
                    onPressed: _tasksBusy ? null : _addFromLab,
                    icon: const VectorIcon(Icons.add, size: 17),
                    label: const Text('Добавить задачу'),
                  ),
                ),
            ],
          ),
        ),
      ),
    );
  }
}
