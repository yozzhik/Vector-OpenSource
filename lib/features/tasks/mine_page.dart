import 'dart:async';

import 'package:vector/shared/vector_motion.dart';
import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';
import 'package:vector/shared/workspace_ui.dart';

import '../../core/save_change.dart';
import '../../shared/calendar_date.dart';
import '../../data/vector_document.dart';
import '../../data/workspace_store.dart';
import '../../domain/task_center.dart';
import '../../domain/task_status.dart';
import 'task_appearance.dart';
import '../../shared/vector_icon.dart';
import '../../shared/vector_palette.dart';
import '../../shared/vector_view_toggle.dart';
import 'list_tasks.dart';
import 'task_view_state.dart';
import 'inline_task_fields.dart';
import 'task_surface.dart';
import '../../shared/context_actions.dart';

export 'task_view_state.dart';

part 'task_toolbar.dart';
part 'task_row.dart';
part 'task_actions.dart';

class MinePage extends StatefulWidget {
  const MinePage({
    super.key,
    required this.store,
    required this.state,
    this.selected,
    this.onDeleted,
    required this.onRowChange,
    this.onViewChange,
    required this.openTask,
    required this.openSource,
    required this.revision,
  });
  final WorkspaceStore store;
  final TaskViewState state;
  final ValueChanged<JsonObject>? onDeleted;
  final String? selected;
  final int revision;
  final VoidCallback onRowChange;
  final VoidCallback? onViewChange;
  final ValueChanged<JsonObject> openTask;
  final ValueChanged<String> openSource;
  @override
  MinePageState createState() => MinePageState();
}

typedef _Completion = ({TaskActionTarget target, TaskStatusChange change});

class MinePageState extends State<MinePage> {
  bool get _tiles {
    final look = context.appearance;
    return look.separateTasks || !look.explicitList && state.tiles;
  }

  Color _c(VectorColor role) => context.appearance.color(role);
  TextStyle get _muted => TextStyle(fontSize: 12, color: _c(VectorColor.text3));
  TaskViewState get state => widget.state;
  late final input = TextEditingController(text: state.draft);
  late final search = TextEditingController(text: state.query);
  final searchFocus = FocusNode();
  late final scroll = ScrollController(initialScrollOffset: state.scroll);
  final rows = <Object>[];
  static const priorities = inlinePriorities;
  final focus = FocusNode();
  late TaskCenter view;
  late String today, tomorrow;
  bool writing = false;
  _Completion? _last;
  MenuController? activeActions;
  Timer? clock;

  late double inlineToolsWidth;
  late double roomyPeriodsWidth;

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    // Reserve room for search even with wide fonts. Measure labels once per
    // inherited style change, not on every keystroke or filter switch.
    // Reserve room for three-digit counts before choosing the padding.
    // Searching must not shift the entry field when counts shrink.
    roomyPeriodsWidth =
        TextPainter.computeWidth(
          text: TextSpan(
            text: TaskWindow.values.map((p) => '${p.title}888').join(),
            style: DefaultTextStyle.of(context).style
                .copyWith(fontSize: 16, fontWeight: FontWeight.w600),
          ),
          textDirection: Directionality.of(context),
        ) +
        TaskWindow.values.length * (26 + 9) +
        5 * 12 +
        68;
    final labels = TaskOwner.values.map((o) => '${o.title}999').join();
    inlineToolsWidth =
        TextPainter.computeWidth(
          text: TextSpan(
            text: '$labels Фильтры · 3 ${TaskGrouping.person.title}',
            style: DefaultTextStyle.of(context).style
                .copyWith(fontSize: 13.5, fontWeight: FontWeight.w500),
          ),
          textDirection: Directionality.of(context),
        ) +
        4 * 27 +
        40 +
        38; // owner tabs, filters and grouping insets
  }

  void updateUi(VoidCallback action) {
    setState(action);
    widget.onViewChange?.call();
  }

  void focusSearch() {
    searchFocus.requestFocus();
    search.selection = TextSelection(
      baseOffset: 0,
      extentOffset: search.text.length,
    );
  }

  void find(String text) => filter(() => state.query = text);

  void reset() {
    search.clear();
    filter(() {
      state.query = '';
      state.priority = state.source = state.person = null;
      state.owner = TaskOwner.all;
      state.period = TaskWindow.active;
      state.target = 'personal';
      state.folded.clear();
    });
  }

  void filter(VoidCallback action) {
    if (scroll.hasClients && scroll.offset != 0) scroll.jumpTo(0);
    state.scroll = 0;
    change(action);
    widget.onViewChange?.call();
  }

  @override
  void initState() {
    super.initState();
    refresh();
    scheduleClock();
  }

  void scheduleClock() {
    final n = DateTime.now();
    clock = Timer(DateTime(n.year, n.month, n.day + 1).difference(n), () {
      if (mounted) {
        setState(refresh);
        scheduleClock();
      }
    });
  }

  @override
  void dispose() {
    clock?.cancel();
    input.dispose();
    search.dispose();
    searchFocus.dispose();
    scroll.dispose();
    focus.dispose();
    super.dispose();
  }

  @override
  void didUpdateWidget(MinePage oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (widget.revision != oldWidget.revision) refresh();
  }

  void refresh() {
    final doc = widget.store.document.data;
    final now = DateTime.now();
    today = now.toIso8601String().substring(0, 10);
    tomorrow = DateTime(
      now.year,
      now.month,
      now.day + 1,
    ).toIso8601String().substring(0, 10);
    view = TaskCenter(
      doc,
      now: now,
      owner: state.owner,
      period: state.period,
      grouping: state.grouping,
      source: state.source,
      priority: state.priority,
      person: state.person,
      query: state.query,
    );
    if (!view.sources.containsKey(state.target)) state.target = 'personal';
    if (state.source != null && !view.sources.containsKey(state.source)) {
      state.source = null;
      return refresh();
    }
    if (state.person != null && !view.members.containsKey(state.person)) {
      state.person = null;
      return refresh();
    }
    indexRows();
  }

  // Keep the viewport lazy even when grouping thousands of tasks by project.
  void indexRows() {
    rows.clear();
    for (final group in view.groups.entries) {
      rows.add(group.key);
      if (!state.folded.contains((state.grouping, group.key))) {
        rows.addAll(group.value);
      }
    }
  }

  void fold(String id) => updateUi(() {
    final key = (state.grouping, id);
    if (!state.folded.remove(key)) state.folded.add(key);
    indexRows();
  });

  void change(VoidCallback action) => setState(() {
    action();
    refresh();
  });

  void _saveStatus(TaskActionTarget item, String value) {
    if (writing) return;
    final data = widget.store.document.data;
    final change = item.applyStatus(data, value);
    _saveRow(
      () => undoTaskStatus(data, change),
      completion: value == 'done' || change.previousStatus == 'done'
          ? (target: TaskActionTarget(data, item.task), change: change)
          : null,
    );
  }

  bool _current(_Completion action) =>
      identical(widget.store.document.data, action.target.data) &&
      action.target.current &&
      action.target.task['completed'] == action.change.completed;

  void _undo(_Completion action) {
    if (writing || _last != action) return;
    final target = action.target;
    final change = action.change;
    if (!_current(action) || !undoTaskStatus(target.data, change)) {
      this.change(() => _last = null);
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(
          content: Text('Задача или доступ изменились. Проверьте список.'),
        ),
      );
      return;
    }
    final task = target.task;
    // A failed undo must leave the saved transition available for retry.
    _saveRow(() {
      if (task['status'] == change.previousStatus &&
          task['completed'] == change.previousCompleted) {
        task['status'] = change.status;
        task['completed'] = change.completed;
      }
    });
  }

  Widget _feedback(_Completion action) {
    final status = action.change.status;
    final label = status == 'done'
        ? 'В «Готово»'
        : _TaskActionsState.labels[status]!;
    return Material(
      color: _c(VectorColor.bg3),
      borderRadius: BorderRadius.circular(6),
      child: Padding(
        padding: const EdgeInsets.only(left: 14, right: 4),
        child: Row(
          children: [
            VectorIcon(
              status == 'done' ? Icons.check_circle_outline : Icons.replay,
              size: 17,
              color: _c(VectorColor.accent),
            ),
            const SizedBox(width: 9),
            Expanded(
              child: Semantics(
                liveRegion: true,
                child: Text(
                  '$label · ${action.target.task['title']}',
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(color: _c(VectorColor.text1), fontSize: 14),
                ),
              ),
            ),
            TextButton(
              autofocus: true,
              onPressed: writing ? null : () => _undo(action),
              style: TextButton.styleFrom(
                foregroundColor: _c(VectorColor.accent),
              ),
              child: const Text('Отменить'),
            ),
            IconButton(
              tooltip: 'Закрыть уведомление',
              onPressed: () => setState(() => _last = null),
              icon: VectorIcon(
                Icons.close,
                size: 16,
                color: _c(VectorColor.text2),
              ),
            ),
          ],
        ),
      ),
    );
  }

  Future<bool> _saveRow(
    VoidCallback undo, {
    TaskActionTarget? reassigned,
    _Completion? completion,
  }) async {
    change(() => writing = true);
    widget.onRowChange();
    final error = await saveOrRollback(widget.store, undo);
    if (!mounted) return error == null;
    setState(() {
      writing = false;
      if (error != null) {
        refresh();
      } else {
        _last = completion;
      }
    });
    if (error != null) {
      widget.onRowChange();
      showSaveError(context, error, 'Не удалось сохранить задачу');
    } else if (reassigned != null &&
        identical(widget.store.document.data, reassigned.data) &&
        reassigned.space == reassigned.data['activeWs'] &&
        TickerMode.valuesOf(context).enabled) {
      final hidden = !rows.contains(reassigned.task);
      final due = reassigned.task['due'];
      final dueChanged = reassigned.due != due;
      if (!hidden && !dueChanged) return true;
      final deadline = due == null
          ? 'Срок снят'
          : 'Срок · ${shortCalendarDate(due.toString(), today)}';
      final name = view.members[reassigned.task['assignee']];
      ScaffoldMessenger.of(context)
        ..hideCurrentSnackBar()
        ..showSnackBar(
          SnackBar(
            duration: const Duration(seconds: 3),
            content: Text(
              dueChanged
                  ? hidden
                        ? '$deadline. Задача скрыта фильтром.'
                        : '$deadline · ${reassigned.task['title']}'
                  : reassigned.priority != reassigned.task['priority']
                  ? 'Приоритет изменён. Задача скрыта фильтром.'
                  : name == null
                  ? 'Назначение снято. Задача скрыта фильтром.'
                  : 'Исполнитель — $name. Задача скрыта фильтром.',
              maxLines: 2,
              overflow: TextOverflow.ellipsis,
            ),
          ),
        );
    }
    return error == null;
  }

  Future<void> add(String raw) async {
    if (writing || raw.trim().isEmpty) return;
    final doc = widget.store.document;
    final target = state.target;
    final project = (doc.data['projects'] as List)
        .cast<JsonObject>()
        .where((p) => p['id'] == target && p['archived'] != true)
        .firstOrNull;
    if (project == null && target != 'home' && target != 'personal') return;
    final task = createListTask(
      doc,
      target,
      raw,
      DateTime.now(),
      project: project,
    );
    final tasks = doc.data['tasks'] as List;
    tasks.add(task);
    change(() => writing = true);
    final error = await saveOrRollback(widget.store, () => tasks.remove(task));
    if (!mounted) return;
    setState(() {
      writing = false;
      if (error != null) refresh();
    });
    if (error != null) {
      showSaveError(context, error, 'Не удалось добавить задачу');
      return;
    }
    if (input.text == raw) {
      input.clear();
      state.draft = '';
    }
    if (!TickerMode.valuesOf(context).enabled) return;
    focus.requestFocus();
    if (!view.groups.values.any((g) => g.contains(task))) {
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: const Text('Задача создана вне текущего фильтра'),
          action: SnackBarAction(
            label: 'Открыть',
            onPressed: () {
              if (mounted &&
                  TickerMode.valuesOf(context).enabled &&
                  tasks.contains(task)) {
                widget.openTask(task);
              }
            },
          ),
        ),
      );
    }
  }

  Widget empty() {
    final first = view.total == 0;
    final onlyCompleted =
        !first &&
        state.period == TaskWindow.active &&
        view.periods[TaskWindow.done]! > 0;
    final done = state.period == TaskWindow.done;
    return Center(
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          VectorIcon(
            first || onlyCompleted
                ? Icons.check_circle_outline
                : Icons.search_off_outlined,
            color: _c(
              first || onlyCompleted ? VectorColor.accent : VectorColor.text3,
            ),
            size: 28,
          ),
          const SizedBox(height: 10),
          Text(
            first
                ? 'Задач пока нет'
                : onlyCompleted
                ? 'Все найденные задачи выполнены'
                : 'По этим условиям задач нет',
            textAlign: TextAlign.center,
            style: const TextStyle(fontWeight: FontWeight.w600, fontSize: 17),
          ),
          const SizedBox(height: 6),
          if (first)
            TextButton(
              onPressed: focus.requestFocus,
              child: const Text('Добавить первую задачу'),
            )
          else
            Wrap(
              alignment: WrapAlignment.center,
              children: [
                if (onlyCompleted)
                  TextButton(
                    onPressed: () =>
                        filter(() => state.period = TaskWindow.done),
                    child: const Text('Показать выполненные'),
                  ),
                if (done ||
                    state.filters > 0 ||
                    state.query.trim().isNotEmpty ||
                    state.owner != TaskOwner.all ||
                    state.period != TaskWindow.active)
                  TextButton(
                    onPressed: reset,
                    child: const Text('Сбросить фильтры'),
                  ),
              ],
            ),
        ],
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final scale = MediaQuery.textScalerOf(context).scale(14) / 14;
    final appearance = TaskAppearance.read(widget.store);
    return Material(
      color: _c(VectorColor.bg1),
      child: Center(
        child: ConstrainedBox(
          constraints: BoxConstraints(
            maxWidth: context.appearance.listWidth(1192),
          ),
          child: LayoutBuilder(
            builder: (context, box) {
              final pad = box.maxWidth >= 980 ? 32.0 : 16.0;
              final width = (box.maxWidth - 2 * pad) / scale;
              final header = RepaintBoundary(
                child: Material(
                  color: _c(VectorColor.bg1),
                  child: toolbar(width),
                ),
              );
              final list = rows.isEmpty
                  ? SliverFillRemaining(hasScrollBody: false, child: empty())
                  : SliverFixedExtentList.builder(
                      // The viewport already isolates the list. Reuse its
                      // layer for the short, uniform rows on filter changes.
                      addRepaintBoundaries: false,
                      itemExtent:
                          (context.appearance.compact ? 40 : 46) *
                          scale.clamp(1.0, 3.0),
                      itemCount: rows.length,
                      itemBuilder: (_, i) {
                        final item = rows[i];
                        return item is String
                            ? groupHeader(item, box.maxWidth - 2 * pad)
                            : row(item as JsonObject, width, scale, appearance);
                      },
                    );
              final pin = box.maxHeight >= 455 * scale && width >= 480;
              return Padding(
                padding: EdgeInsets.symmetric(horizontal: pad),
                child: Column(
                  children: [
                    if (pin) header,
                    Expanded(
                      child: NotificationListener<ScrollEndNotification>(
                        onNotification: (event) {
                          if (event.depth == 0 &&
                              event.metrics.axis == Axis.vertical &&
                              state.scroll != event.metrics.pixels) {
                            state.scroll = event.metrics.pixels;
                            widget.onViewChange?.call();
                          }
                          return false;
                        },
                        child: CustomScrollView(
                          key: const PageStorageKey('task-list'),
                          controller: scroll,
                          scrollCacheExtent: const ScrollCacheExtent.pixels(92),
                          slivers: [
                            if (!pin) SliverToBoxAdapter(child: header),
                            list,
                            if (rows.isNotEmpty)
                              const SliverToBoxAdapter(
                                child: SizedBox(height: 16),
                              ),
                          ],
                        ),
                      ),
                    ),
                    if (_last case final action? when _current(action))
                      Padding(
                        padding: const EdgeInsets.only(bottom: 8),
                        child: _feedback(action),
                      ),
                  ],
                ),
              );
            },
          ),
        ),
      ),
    );
  }
}
