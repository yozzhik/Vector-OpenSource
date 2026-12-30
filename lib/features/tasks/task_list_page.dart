import 'package:material_ui/material_ui.dart';
import 'package:vector/shared/vector_dialog.dart';

import '../../shared/vector_view_toggle.dart';
import '../../shared/vector_palette.dart';
import '../../domain/task_status.dart';
import '../../data/vector_document.dart';
import '../../core/save_change.dart';
import '../../data/workspace_store.dart';
import 'list_tasks.dart';
import 'inline_task_fields.dart';
import 'task_surface.dart';
import '../../domain/task_center.dart';

class TaskListPage extends StatefulWidget {
  const TaskListPage({
    super.key,
    required this.store,
    required this.list,
    required this.onOpen,
    this.onDeleted,
    required this.revision,
    required this.onRowChange,
  });
  final WorkspaceStore store;
  final String list;
  final ValueChanged<JsonObject?> onOpen;
  final ValueChanged<JsonObject>? onDeleted;
  final int revision;
  final VoidCallback onRowChange;
  @override
  State<TaskListPage> createState() => _TaskListPageState();
}

class _TaskListPageState extends State<TaskListPage> {
  final _input = TextEditingController();
  final _focus = FocusNode();
  String? _memberFilter;
  bool _byPriority = false;
  bool _busy = false;
  bool _showDone = false;
  late List<JsonObject> _rows;
  int _completed = 0;
  Map<int, String> _headings = {};
  @override
  void initState() {
    super.initState();
    _refresh();
  }

  @override
  void didUpdateWidget(TaskListPage oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (widget.revision != oldWidget.revision) _refresh();
  }

  @override
  void dispose() {
    _input.dispose();
    _focus.dispose();
    super.dispose();
  }

  void _refresh() {
    final all = listTasks(widget.store.document, widget.list);
    final now = DateTime.now();
    final today = now.toIso8601String().substring(0, 10);
    final week = DateTime(
      now.year,
      now.month,
      now.day + 7,
    ).toIso8601String().substring(0, 10);
    final hideDone = widget.store.document.data['settings']['hideDone'] == true;
    final archived = <JsonObject>[];
    final visible = <JsonObject>[];
    for (final task in all) {
      if (_memberFilter != null && task['assignee'] != _memberFilter) continue;
      final completed = task['completed'];
      final inline =
          !hideDone &&
          completed is int &&
          DateTime.fromMillisecondsSinceEpoch(completed)
              .toIso8601String()
              .startsWith(today);
      if (task['status'] == 'done' && !inline) {
        archived.add(task);
      } else {
        visible.add(task);
      }
    }
    const priority = {'high': 0, 'med': 1, 'low': 2};
    visible.sort((a, b) {
      final rank = (priority[a['priority']] ?? 3).compareTo(
        priority[b['priority']] ?? 3,
      );
      if (_byPriority && rank != 0) return rank;
      final due = (a['due']?.toString() ?? '9999').compareTo(
        b['due']?.toString() ?? '9999',
      );
      if (due != 0) return due;
      if (rank != 0) return rank;
      return ((a['order'] is num ? a['order'] : 0) as num).compareTo(
        b['order'] is num ? b['order'] : 0,
      );
    });
    String group(JsonObject t) {
      if (_byPriority) {
        return const {
              'high': 'Высокая',
              'med': 'Средняя',
              'low': 'Низкая',
            }[t['priority']] ??
            'Без приоритета';
      }
      final due = t['due']?.toString() ?? '';
      if (due.isEmpty) return 'Без срока';
      if (due.compareTo(today) < 0) return 'Просрочено';
      if (due == today) return 'Сегодня';
      return due.compareTo(week) <= 0 ? 'На неделе' : 'Дальше';
    }

    _completed = archived.length;
    _rows = [];
    _headings = {};
    String? last;
    for (final t in visible) {
      final title = group(t);
      if (last != title) {
        _headings[_rows.length] = title;
        last = title;
      }
      _rows.add(t);
    }
    if (_showDone && archived.isNotEmpty) {
      _headings[_rows.length] = 'Выполнено';
      archived.sort(
        (a, b) => ((b['completed'] as num?) ?? 0).compareTo(
          (a['completed'] as num?) ?? 0,
        ),
      );
      _rows.addAll(archived);
    }
  }

  Future<bool> _edit(VoidCallback change, VoidCallback rollback) async {
    if (_busy) return false;
    setState(() {
      _busy = true;
      change();
      _refresh();
    });
    try {
      final error = await saveOrRollback(widget.store, rollback);
      if (error == null) {
        if (mounted) widget.onRowChange();
        return true;
      }
      if (mounted) showSaveError(context, error, 'Не удалось сохранить.');
      return false;
    } finally {
      if (mounted) {
        setState(() {
          _busy = false;
          _refresh();
        });
      }
    }
  }

  Future<void> _add(String text) async {
    if (text.trim().isEmpty || _busy) return;
    final task = createListTask(
      widget.store.document,
      widget.list,
      text,
      DateTime.now(),
    );
    final tasks = widget.store.document.data['tasks'] as List;
    task['assignee'] ??= _memberFilter;
    if (await _edit(() => tasks.add(task), () => tasks.remove(task)) &&
        mounted) {
      if (_input.text == text) _input.clear();
      _focus.requestFocus();
    }
  }

  Future<void> _rename(JsonObject task) async {
    final target = TaskActionTarget(widget.store.document.data, task);
    if (!target.current) return;
    final old = task['title'] as String? ?? '';
    var title = old;
    final result = await showVectorDialog<String>(
      context: context,
      builder: (ctx) => VectorDialog(
        title: const Text('Переименовать дело'),
        content: TextFormField(
          initialValue: old,
          autofocus: true,
          onChanged: (v) => title = v,
          onFieldSubmitted: (v) => Navigator.pop(ctx, v),
        ),
        confirmLabel: 'Сохранить',
        onConfirm: () => Navigator.pop(ctx, title),
      ),
    );
    if (!mounted || result == null || result.trim().isEmpty) return;
    if (!identical(widget.store.document.data, target.data) ||
        !target.current ||
        task['title'] != old) {
      return;
    }
    await _edit(() => task['title'] = result.trim(), () => task['title'] = old);
  }

  Widget _memberPicker() {
    final members = (widget.store.document.data['members'] as List)
        .cast<JsonObject>();
    final value = _memberFilter;
    final name = members
        .where((m) => m['id'] == value)
        .firstOrNull?['name']
        ?.toString();
    const empty = 'Все исполнители';
    return PopupMenuButton<String>(
      tooltip: 'Фильтр по исполнителю',
      enabled: !_busy,
      onSelected: (id) {
        final selected = id.isEmpty ? null : id;
        setState(() {
          _memberFilter = selected;
          _refresh();
        });
      },
      itemBuilder: (_) => [
        CheckedPopupMenuItem(
          value: '',
          checked: value == null,
          child: Text(empty),
        ),
        for (final member in members)
          CheckedPopupMenuItem(
            value: member['id']?.toString(),
            checked: value == member['id'],
            child: Tooltip(
              message: member['name']?.toString() ?? '',
              child: Text(
                member['name']?.toString() ?? '',
                maxLines: 2,
                overflow: TextOverflow.ellipsis,
              ),
            ),
          ),
      ],
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 5),
        child: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            const Icon(Icons.people_outline, size: 15),
            const SizedBox(width: 6),
            Flexible(
              child: Text(
                name ?? empty,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: const TextStyle(fontSize: 13),
              ),
            ),
            const Icon(Icons.expand_more, size: 14),
          ],
        ),
      ),
    );
  }

  Widget _task(JsonObject task) {
    final done = task['status'] == 'done';
    final c = context.appearance.color;
    final title = task['title']?.toString() ?? '';
    return TaskSurface(
      host: context,
      key: ValueKey(task['id']),
      task: task,
      store: widget.store,
      busy: _busy,
      open: () => widget.onOpen(task),
      deleted: () => widget.onDeleted?.call(task),
      commit: _edit,
      child: Container(
        constraints: BoxConstraints(
          minHeight: context.appearance.compact ? 34 : 39,
        ),
        decoration: BoxDecoration(
          border: Border(bottom: BorderSide(color: c(VectorColor.stroke1))),
        ),
        child: Row(
          children: [
            Checkbox(
              value: done,
              onChanged:
                  _busy ||
                      !TaskActionTarget(
                        widget.store.document.data,
                        task,
                      ).writable
                  ? null
                  : (v) {
                      late bool Function() rollback;
                      _edit(
                        () => rollback = runTaskStatus(
                          widget.store.document.data,
                          (data) => toggleTaskStatus(
                            data,
                            spaceId: data['activeWs'] as String,
                            taskId: task['id'] as String,
                          ),
                        ),
                        () => rollback(),
                      );
                    },
            ),
            Expanded(
              child: InkWell(
                focusColor: c(VectorColor.accentSoft),
                hoverColor: c(VectorColor.hover),
                onTap: () => widget.onOpen(task),
                onDoubleTap: _busy ? null : () => _rename(task),
                child: Padding(
                  padding: EdgeInsets.symmetric(
                    vertical: context.appearance.compact ? 5 : 9,
                  ),
                  child: Text(
                    title,
                    maxLines: 2,
                    overflow: TextOverflow.ellipsis,
                    style: TextStyle(
                      fontSize: 14,
                      height: 1.35,
                      color: c(done ? VectorColor.text3 : VectorColor.text1),
                      decoration: done ? TextDecoration.lineThrough : null,
                    ),
                  ),
                ),
              ),
            ),
            InlineTaskFields(
              store: widget.store,
              task: task,
              commit: _edit,
              busy: _busy,
              ownerLabel: MediaQuery.sizeOf(context).width >= 1000,
            ),
          ],
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final color = context.appearance.color;
    final home = widget.list == 'home';
    final filtered = _memberFilter != null;
    final hint = TextStyle(color: color(VectorColor.text3), fontSize: 13);
    return Align(
      alignment: Alignment.topCenter,
      child: ConstrainedBox(
        constraints: BoxConstraints(
          maxWidth: context.appearance.listWidth(920),
        ),
        child: Padding(
          padding: const EdgeInsets.fromLTRB(24, 22, 24, 0),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Wrap(
                alignment: WrapAlignment.spaceBetween,
                crossAxisAlignment: WrapCrossAlignment.center,
                spacing: 10,
                runSpacing: 6,
                children: [
                  Text(
                    home ? 'Дом' : 'Личные задачи',
                    style: const TextStyle(
                      fontSize: 24,
                      fontWeight: FontWeight.w600,
                    ),
                  ),
                  if (home)
                    ConstrainedBox(
                      constraints: const BoxConstraints(maxWidth: 195),
                      child: _memberPicker(),
                    ),
                  VectorViewToggle(
                    first: 'По датам',
                    second: 'По важности',
                    showSecond: _byPriority,
                    onChanged: (value) => setState(() {
                      _byPriority = value;
                      _refresh();
                    }),
                  ),
                ],
              ),
              const SizedBox(height: 14),
              TextField(
                controller: _input,
                focusNode: _focus,
                onSubmitted: _add,
                style: const TextStyle(fontSize: 14),
                decoration: InputDecoration(
                  isDense: true,
                  filled: true,
                  fillColor: color(VectorColor.bg2),
                  hintStyle: hint,
                  hintText: 'Добавьте дело и нажмите Enter',
                  prefixIcon: Icon(
                    Icons.add,
                    size: 17,
                    color: color(VectorColor.accent),
                  ),
                  contentPadding: const EdgeInsets.symmetric(vertical: 11),
                  enabledBorder: OutlineInputBorder(
                    borderRadius: BorderRadius.circular(6),
                    borderSide: BorderSide(color: color(VectorColor.stroke2)),
                  ),
                  focusedBorder: OutlineInputBorder(
                    borderRadius: BorderRadius.circular(6),
                    borderSide: BorderSide(color: color(VectorColor.accent)),
                  ),
                ),
              ),
              if (_completed > 0)
                Align(
                  alignment: Alignment.centerRight,
                  child: TextButton.icon(
                    style: vectorActionStyle(appearance: context.appearance),
                    icon: Icon(
                      _showDone ? Icons.expand_less : Icons.expand_more,
                      size: 16,
                    ),
                    onPressed: () => setState(() {
                      _showDone = !_showDone;
                      _refresh();
                    }),
                    label: Text('Выполнено · $_completed'),
                  ),
                ),
              if (_rows.isEmpty)
                Expanded(
                  child: ListView(
                    padding: const EdgeInsets.only(top: 54),
                    children: [
                      Icon(
                        filtered
                            ? Icons.filter_alt_outlined
                            : Icons.check_circle_outline,
                        size: 23,
                        color: color(VectorColor.text3),
                      ),
                      const SizedBox(height: 12),
                      Text(
                        filtered
                            ? 'Нет активных дел у исполнителя'
                            : 'Активных дел нет',
                        textAlign: TextAlign.center,
                        style: const TextStyle(
                          fontSize: 16,
                          fontWeight: FontWeight.w600,
                        ),
                      ),
                      const SizedBox(height: 8),
                      if (filtered)
                        Center(
                          child: TextButton(
                            onPressed: () => setState(() {
                              _memberFilter = null;
                              _refresh();
                            }),
                            child: const Text('Сбросить фильтр'),
                          ),
                        )
                      else
                        Text(
                          'Введите название в поле выше и нажмите Enter.',
                          textAlign: TextAlign.center,
                          style: hint,
                        ),
                    ],
                  ),
                )
              else
                Expanded(
                  child: ListView.builder(
                    itemCount: _rows.length,
                    itemBuilder: (_, i) => Column(
                      crossAxisAlignment: CrossAxisAlignment.stretch,
                      children: [
                        if (_headings[i] case final heading?)
                          Padding(
                            padding: const EdgeInsets.only(top: 14, bottom: 3),
                            child: Text(
                              heading,
                              style: TextStyle(
                                fontSize: 13,
                                fontWeight: FontWeight.w600,
                                color: color(switch (heading) {
                                  'Просрочено' => VectorColor.danger,
                                  'Сегодня' => VectorColor.accent,
                                  _ => VectorColor.text2,
                                }),
                              ),
                            ),
                          ),
                        _task(_rows[i]),
                      ],
                    ),
                  ),
                ),
            ],
          ),
        ),
      ),
    );
  }
}
