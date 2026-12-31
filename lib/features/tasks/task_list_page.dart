import 'dart:async';

import 'package:material_ui/material_ui.dart';
import 'package:vector/shared/workspace_ui.dart';
import 'package:vector/shared/vector_dialog.dart';

import '../../shared/vector_view_toggle.dart';
import '../../shared/vector_palette.dart';
import '../../domain/task_status.dart';
import '../../data/vector_document.dart';
import '../../core/save_change.dart';
import '../../data/workspace_store.dart';
import '../../data/draft_book.dart';
import '../../shared/recovery_strip.dart';
import 'list_tasks.dart';
import '../../domain/daily_tasks.dart';
import '../../shared/calendar_date.dart';
import 'daily_view_state.dart';
import 'task_due_picker.dart';
import 'inline_task_fields.dart';
import 'task_surface.dart';
import 'task_reveal.dart';
import '../../domain/task_list_target.dart';
import '../../domain/task_center.dart';

part 'daily_controls.dart';
part 'home_panel.dart';
part 'daily_actions.dart';

class TaskListPage extends StatefulWidget {
  const TaskListPage({
    super.key,
    required this.store,
    required this.list,
    required this.onOpen,
    this.onDeleted,
    this.inspectedTask,
    this.revealTask,
    this.view,
    this.onViewChange,
    required this.revision,
    required this.onRowChange,
  });
  final WorkspaceStore store;
  final String list;
  final JsonObject? inspectedTask;
  final TaskReveal? revealTask;
  final DailyViewState? view;
  final VoidCallback? onViewChange;
  final ValueChanged<JsonObject?> onOpen;
  final ValueChanged<JsonObject>? onDeleted;
  final int revision;
  final VoidCallback onRowChange;
  @override
  State<TaskListPage> createState() => TaskListPageState();
}

class TaskListPageState extends State<TaskListPage>
    with WidgetsBindingObserver {
  final _input = TextEditingController();
  final _focus = FocusNode();
  late final _scroll = ScrollController(
    initialScrollOffset: _view.scroll,
    keepScrollOffset: false,
  )..addListener(_rememberOffset);
  void _rememberOffset() {
    if (_scroll.hasClients) {
      _view.scroll = _scroll.offset.clamp(0.0, double.infinity);
    }
  }

  void focusNewTask() {
    if (!_canAdd) return;
    final visit = widget.revealTask;
    if (visit == null) {
      _focus.requestFocus();
    } else {
      visit.dismiss();
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted && TickerMode.valuesOf(context).enabled) {
          _focus.requestFocus();
        }
      });
    }
  }

  late DailyViewState _view;
  bool _busy = false;
  late DailyTasks _daily;
  JsonObject? _next;
  Timer? _midnight;
  String? get _memberFilter => _view.member;
  bool get _byPriority => _view.byPriority;
  DailyGroup? get _group => _view.group;
  set _group(DailyGroup? group) => _view.group = group;
  bool get _canAdd =>
      TaskActionTarget.canWriteWorkspace(widget.store.document.data);

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    _load();
    _schedule();
  }

  void _load() {
    _view = widget.view ?? DailyViewState();
    _input.text = _view.draft;
    _refresh();
  }

  DraftTarget get _target =>
      draftTarget(widget.list == 'home' ? DraftKind.home : DraftKind.personal);

  void _checkpoint() {
    final book = widget.store.recovery;
    if (book == null) return;
    if (_input.text.isEmpty) {
      book.finish(_view);
      return;
    }
    book.stage(
      _view,
      _target,
      _input.text,
      priority: _priority,
      due: _due,
      offset: _input.selection.extentOffset,
    );
  }

  Widget _resumeTask() => RecoveryStrip(
    book: widget.store.recovery,
    owner: _view,
    target: _target,
    showStatus: true,
    available: () => _canAdd && !_busy && _input.text.isEmpty,
    restore: (draft) {
      _draftChanged(() {
        _view.due = draft.due;
        _view.priority = draft.priority;
        _view.draft = draft.text;
        _input.value = resumedValue(draft);
      });
      _focus.requestFocus();
    },
  );

  void _schedule() {
    _midnight?.cancel();
    final now = DateTime.now();
    _midnight = Timer(
      DateTime(now.year, now.month, now.day + 1).difference(now),
      () {
        if (mounted) {
          setState(_refresh);
          _schedule();
        }
      },
    );
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.resumed) {
      setState(_refresh);
      _schedule();
    }
  }

  @override
  void didUpdateWidget(TaskListPage oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (widget.list != oldWidget.list ||
        widget.store != oldWidget.store ||
        widget.view != oldWidget.view) {
      _load();
    } else if (widget.revision != oldWidget.revision) {
      _refresh();
    }
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    _midnight?.cancel();
    _scroll.dispose();
    _input.dispose();
    _focus.dispose();
    super.dispose();
  }

  void _draftChanged(VoidCallback change) => setState(change);

  void _changeView(VoidCallback change, {bool reset = true}) {
    if (reset) widget.revealTask?.dismiss();
    if (reset && _scroll.hasClients) _scroll.jumpTo(0);
    setState(() {
      final scope = (_memberFilter, _view.filter, _byPriority);
      change();
      if (scope != (_memberFilter, _view.filter, _byPriority)) _group = null;
      _refresh();
    });
    widget.onViewChange?.call();
  }

  void _refresh({JsonObject? added}) {
    final doc = widget.store.document;
    if (_memberFilter != null &&
        (widget.list != 'home' ||
            (doc.data['members'] as List)
                    .whereType<JsonObject>()
                    .where((m) => m['id'] == _memberFilter)
                    .length !=
                1)) {
      _view.member = null;
    }
    _daily = DailyTasks(
      listTasks(doc, widget.list).where(visibleTaskRow),
      now: DateTime.now(),
      hideDone: doc.data['settings']['hideDone'] == true,
      byPriority: _byPriority,
      filter: _view.filter,
      member: _memberFilter,
    );
    if (!_daily.groups.containsKey(_group) || added != null) _group = null;
    _next = null;
    for (final entry in _daily.groups.entries) {
      if (added != null && entry.value.contains(added)) {
        _view.folded.remove((_view.filter, entry.key));
      }
      if (_group != null && entry.key != _group || _view.isFolded(entry.key)) {
        continue;
      }
      _next ??= entry.value
          .where(
            (task) =>
                task['status'] != 'done' &&
                TaskActionTarget(doc.data, task).writable,
          )
          .firstOrNull;
    }
  }

  Widget _heading(DailyGroup group, List<JsonObject> rows, double available) {
    final label = group.label;
    final finished = group == DailyGroup.today
        ? rows.where((row) => row['status'] == 'done').length
        : 0;
    final count = rows.length - finished;
    final narrow =
        available < MediaQuery.textScalerOf(context).scale(13) * 23 + 50;
    final folded = _view.isFolded(group);
    final appearance = context.appearance;
    final c = appearance.color;
    final tone = switch (group) {
      DailyGroup.late => VectorColor.danger,
      DailyGroup.today => VectorColor.accent,
      DailyGroup.finished || DailyGroup.archive => VectorColor.success,
      DailyGroup.high => VectorColor.warn,
      _ => VectorColor.text2,
    };
    final tinted = appearance.tintedGroups;
    return Padding(
      padding: EdgeInsets.only(top: appearance.compact ? 6 : 10, bottom: 2),
      child: Semantics(
        expanded: !folded,
        button: true,
        child: Material(
          color: tinted
              ? c(switch (tone) {
                  VectorColor.danger => VectorColor.dangerSoft,
                  VectorColor.accent => VectorColor.accentSoft,
                  _ => VectorColor.bg3,
                })
              : Colors.transparent,
          borderRadius: BorderRadius.circular(5),
          child: InkWell(
            key: ValueKey('list-group-$label'),
            borderRadius: BorderRadius.circular(5),
            focusColor: c(VectorColor.accentSoft),
            onTap: () => _changeView(() {
              final key = (_view.filter, group);
              if (!_view.folded.remove(key)) _view.folded.add(key);
            }, reset: false),
            child: ConstrainedBox(
              constraints: BoxConstraints(
                minHeight: appearance.compact ? 27 : 32,
              ),
              child: Row(
                children: [
                  const SizedBox(width: 4),
                  Icon(
                    folded ? Icons.chevron_right : Icons.expand_more,
                    size: 16,
                    color: c(tone),
                  ),
                  const SizedBox(width: 6),
                  ConstrainedBox(
                    constraints: BoxConstraints(
                      maxWidth:
                          (available -
                                  (finished > 0 ? (narrow ? 200 : 245) : 115))
                              .clamp(54.0, double.infinity),
                    ),
                    child: Text(
                      label,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: TextStyle(
                        fontSize: 14,
                        fontWeight: FontWeight.w700,
                        color: c(tone),
                      ),
                    ),
                  ),
                  const SizedBox(width: 9),
                  WorkCount(count, tone: c(tone)),
                  if (finished > 0)
                    Text(
                      narrow ? ' · ✓ $finished' : ' · готово $finished',
                      semanticsLabel: 'Готово $finished',
                      style: TextStyle(
                        fontSize: 12,
                        color: c(VectorColor.text3),
                      ),
                    ),
                  const SizedBox(width: 12),
                  if (!tinted)
                    Expanded(child: Divider(color: c(VectorColor.stroke2))),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }

  Future<bool> _edit(
    VoidCallback change,
    VoidCallback rollback, {
    JsonObject? added,
  }) async {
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
          _refresh(added: added);
        });
      }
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

  Widget _memberPicker({bool iconOnly = false}) {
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
        _changeView(() => _view.member = selected);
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
      child: iconOnly
          ? const SizedBox.square(
              dimension: 28,
              child: Icon(Icons.person_search_outlined, size: 17),
            )
          : Padding(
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

  RevealSection? _locatedGroup(double width) {
    final visit = widget.revealTask;
    final doc = widget.store.document;
    if (visit == null ||
        visit.target.list != widget.list ||
        visit.target.project != null ||
        !visit.target.current(doc.data)) {
      return null;
    }
    final target = visit.target.task;
    // Keep an existing group (including a collapsed group) if possible.
    // Only the temporary projection may look outside the current filters.
    MapEntry<DailyGroup, List<JsonObject>>? locate(DailyTasks daily) =>
        daily.groups.entries.where((e) => e.value.contains(target)).firstOrNull;
    final existing = locate(_daily);
    final group =
        existing ??
        locate(
          DailyTasks(
            listTasks(doc, widget.list).where(visibleTaskRow),
            now: DateTime.now(),
            hideDone: doc.data['settings']['hideDone'] == true,
            byPriority: _byPriority,
            filter: DailyFilter.all,
          ),
        );
    if (group == null) return null;
    final rows = group.value;
    final back = _view.filter != DailyFilter.all
        ? _view.filter.label
        : _group?.label;
    final outside = existing == null || _group != null && _group != group.key;
    final reason = outside
        ? 'Вне фильтра'
        : _view.isFolded(group.key)
        ? 'Группа открыта'
        : 'Временно';
    final name = group.key == DailyGroup.today && target['status'] == 'done'
        ? DailyGroup.finished.label
        : group.key.label;
    return (
      title: '$reason · $name  ${rows.indexOf(target) + 1}/${rows.length}',
      back: back == null ? 'К списку' : 'Вернуть «$back»',
      rows: rows,
      buildRow: (row, active) => _task(row, width, located: active),
      open: () {
        if (visit.target.current(doc.data)) widget.onOpen(target);
      },
    );
  }

  Widget _task(JsonObject task, double available, {bool? located}) {
    final done = task['status'] == 'done';
    final c = context.appearance.color;
    final title = task['title']?.toString() ?? '';
    final writable = TaskActionTarget(
      widget.store.document.data,
      task,
    ).writable;
    final selected = located ?? identical(widget.inspectedTask, task);
    // Keep the quick action on the suggested task, but never mark a
    // different row as active while a task inspector is open.
    final accented = located == null && widget.inspectedTask == null
        ? identical(_next, task)
        : selected;
    return TaskSurface(
      quickActions: _quickActions(task),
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
          color: accented
              ? c(VectorColor.accentSoft).withValues(alpha: .065)
              : null,
          border: Border(
            bottom: BorderSide(color: c(VectorColor.stroke1)),
            left: BorderSide(
              width: 3,
              color: accented ? c(VectorColor.accent) : Colors.transparent,
            ),
          ),
        ),
        child: Row(
          children: [
            Checkbox(
              value: done,
              onChanged: _busy || !writable
                  ? null
                  : (_) => _setStatus(task, done ? 'todo' : 'done'),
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
                  child: Semantics(
                    selected: selected,
                    child: Text(
                      title,
                      maxLines: 2,
                      overflow: TextOverflow.ellipsis,
                      style: TextStyle(
                        fontSize: 14,
                        height: 1.35,
                        fontWeight: accented ? FontWeight.w600 : null,
                        color: c(done ? VectorColor.text3 : VectorColor.text1),
                        decoration: done ? TextDecoration.lineThrough : null,
                      ),
                    ),
                  ),
                ),
              ),
            ),
            if (located == null && identical(_next, task))
              _nextAction(task, available),
            if (_daily.completionTime(task) case final time?
                when available >= 520)
              Tooltip(
                message: 'Выполнено сегодня в $time',
                child: Text(
                  'Готово в $time',
                  style: TextStyle(fontSize: 12, color: c(VectorColor.text2)),
                ),
              ),
            InlineTaskFields(
              store: widget.store,
              task: task,
              commit: (change, rollback) => _editFields(task, change, rollback),
              busy: _busy,
              ownerLabel:
                  available >= 740 && MediaQuery.sizeOf(context).width >= 1000,
              dueWidth: available < 420 ? 76 : 96,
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
    final groups = {
      for (final e in _daily.groups.entries)
        if (_group == null || e.key == _group) e.key: e.value,
    };
    final filtered = _memberFilter != null || _view.filter != DailyFilter.all;
    final hint = TextStyle(color: color(VectorColor.text3), fontSize: 13);
    return Align(
      alignment: Alignment.topCenter,
      child: ConstrainedBox(
        constraints: BoxConstraints(
          maxWidth: context.appearance.listWidth(1480),
        ),
        child: Padding(
          padding: MediaQuery.sizeOf(context).width < 950
              ? const EdgeInsets.fromLTRB(14, 12, 14, 0)
              : const EdgeInsets.fromLTRB(24, 22, 24, 0),
          child: LayoutBuilder(
            builder: (context, bounds) {
              final dockable =
                  home && bounds.maxWidth >= 820 && bounds.maxHeight >= 385;
              final docked = dockable && !_view.panelHidden;
              final limit = (bounds.maxWidth - 620).clamp(176.0, 310.0);
              final left = docked ? _view.panelWidth.clamp(176.0, limit) : 0.0;
              final wide =
                  (!home ||
                      _daily.counts[DailyFilter.all] != 0 ||
                      _memberFilter != null) &&
                  bounds.maxWidth >= (docked ? left + 808 : 990) &&
                  bounds.maxHeight >= 515 &&
                  MediaQuery.textScalerOf(context).scale(14) <= 17.5;
              final panelWidth = ((bounds.maxWidth - left) * .245).clamp(
                238.0,
                334.0,
              );
              return Row(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  if (docked) ...[
                    SizedBox(
                      width: left,
                      child: _homePanel(() => _toggleHomePanel(true)),
                    ),
                    _panelDivider(limit),
                  ],
                  Expanded(
                    key: const ValueKey('daily-main'),
                    child: LayoutBuilder(
                      builder: (context, box) => Column(
                        crossAxisAlignment: CrossAxisAlignment.stretch,
                        children: [
                          Wrap(
                            alignment: WrapAlignment.spaceBetween,
                            crossAxisAlignment: WrapCrossAlignment.center,
                            spacing: 10,
                            runSpacing: 6,
                            children: [
                              if (home && !docked)
                                IconButton(
                                  tooltip: 'Показать панель «Дома»',
                                  onPressed: () => _toggleHomePanel(dockable),
                                  icon: const Icon(
                                    Icons.view_sidebar_outlined,
                                    size: 19,
                                  ),
                                  padding: EdgeInsets.zero,
                                  constraints: const BoxConstraints.tightFor(
                                    width: 30,
                                    height: 30,
                                  ),
                                ),
                              if (box.maxWidth < 700)
                                Text(
                                  home ? 'Дом' : 'Личные задачи',
                                  style: const TextStyle(
                                    fontWeight: FontWeight.w700,
                                    fontSize: 22,
                                  ),
                                )
                              else
                                WorkspaceTitle(
                                  home ? 'Дом' : 'Личные задачи',
                                  home
                                      ? Icons.home_outlined
                                      : Icons.check_circle_outline,
                                ),
                              if (home && !docked)
                                ConstrainedBox(
                                  constraints: const BoxConstraints(
                                    maxWidth: 195,
                                  ),
                                  child: _memberPicker(),
                                ),
                              VectorViewToggle(
                                icons:
                                    box.maxWidth <
                                        MediaQuery.textScalerOf(context)
                                                    .scale(14) *
                                                19 +
                                            56
                                    ? (
                                        Icons.calendar_today_outlined,
                                        Icons.flag_outlined,
                                      )
                                    : null,
                                first: 'По датам',
                                second: 'По важности',
                                showSecond: _byPriority,
                                onChanged: (value) =>
                                    _changeView(() => _view.byPriority = value),
                              ),
                            ],
                          ),
                          if (!wide) ...[const SizedBox(height: 9), _filters()],
                          if (_group != null && !docked)
                            Align(
                              alignment: Alignment.centerLeft,
                              child: TextButton.icon(
                                onPressed: () =>
                                    _changeView(() => _group = null),
                                icon: const Icon(Icons.close, size: 15),
                                label: Text('Группа · ${_group!.label}'),
                              ),
                            ),
                          SizedBox(height: box.maxWidth < 700 ? 8 : 14),
                          Expanded(
                            child: TaskRevealSlot(
                              visit: widget.revealTask,
                              section: _locatedGroup(box.maxWidth),
                              child: Column(
                                crossAxisAlignment: CrossAxisAlignment.stretch,
                                children: [
                                  _composer(),
                                  Expanded(
                                    child: CustomScrollView(
                                      controller: _scroll,
                                      slivers: [
                                        SliverToBoxAdapter(
                                          child: _resumeTask(),
                                        ),
                                        for (final entry in groups.entries) ...[
                                          SliverToBoxAdapter(
                                            child: _heading(
                                              entry.key,
                                              entry.value,
                                              box.maxWidth,
                                            ),
                                          ),
                                          if (!_view.isFolded(entry.key))
                                            SliverList.builder(
                                              itemCount: entry.value.length,
                                              itemBuilder: (_, i) => _task(
                                                entry.value[i],
                                                box.maxWidth,
                                              ),
                                            ),
                                        ],
                                        if (groups.isEmpty ||
                                            (groups.length == 1 &&
                                                groups.containsKey(
                                                  DailyGroup.archive,
                                                ) &&
                                                _view.isFolded(
                                                  DailyGroup.archive,
                                                )))
                                          SliverToBoxAdapter(
                                            child: Padding(
                                              padding: const EdgeInsets.only(
                                                top: 54,
                                              ),
                                              child: Column(
                                                children: [
                                                  Icon(
                                                    filtered
                                                        ? Icons
                                                              .filter_alt_outlined
                                                        : Icons
                                                              .check_circle_outline,
                                                    size: 23,
                                                    color: color(
                                                      VectorColor.text3,
                                                    ),
                                                  ),
                                                  const SizedBox(height: 12),
                                                  Text(
                                                    filtered
                                                        ? switch (_view
                                                              .filter) {
                                                            DailyFilter.all => 'Нет активных дел у исполнителя',
                                                            DailyFilter.today => 'На сегодня дел нет',
                                                            DailyFilter.late => 'Просроченных дел нет',
                                                            DailyFilter
                                                                .important =>
                                                              'Важных дел нет',
                                                            DailyFilter
                                                                .finished =>
                                                              'Сегодня ещё нет выполненных дел',
                                                          }
                                                        : 'Активных дел нет',
                                                    textAlign: TextAlign.center,
                                                    style: const TextStyle(
                                                      fontSize: 16,
                                                      fontWeight:
                                                          FontWeight.w600,
                                                    ),
                                                  ),
                                                  const SizedBox(height: 8),
                                                  if (filtered)
                                                    Center(
                                                      child: TextButton(
                                                        onPressed: () =>
                                                            _changeView(() {
                                                              if (_view
                                                                      .filter ==
                                                                  DailyFilter
                                                                      .all) {
                                                                _view.member =
                                                                    null;
                                                              }
                                                              _view.filter =
                                                                  DailyFilter
                                                                      .all;
                                                            }),
                                                        child: const Text(
                                                          'Сбросить фильтр',
                                                        ),
                                                      ),
                                                    )
                                                  else
                                                    Text(
                                                      'Введите название в поле выше и нажмите Enter.',
                                                      textAlign:
                                                          TextAlign.center,
                                                      style: hint,
                                                    ),
                                                ],
                                              ),
                                            ),
                                          ),
                                      ],
                                    ),
                                  ),
                                ],
                              ),
                            ),
                          ),
                        ],
                      ),
                    ),
                  ),
                  if (wide) ...[
                    const SizedBox(width: 24),
                    SizedBox(width: panelWidth, child: _dayPanel()),
                  ],
                ],
              );
            },
          ),
        ),
      ),
    );
  }
}
