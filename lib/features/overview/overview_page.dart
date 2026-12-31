import 'dart:async';
import 'dart:math' as math;

import 'package:vector/shared/vector_motion.dart';
import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';
import 'package:vector/shared/workspace_ui.dart';
import 'package:vector/shared/vector_dialog.dart';

import '../../core/save_change.dart';
import '../../data/vector_document.dart';
import '../../data/workspace_store.dart';
import '../../data/draft_book.dart';
import '../../shared/recovery_strip.dart';
import '../../domain/ideas.dart';
import '../../domain/proposal_inbox.dart';
import '../../domain/task_source.dart';
import '../../domain/task_status.dart';
import '../../shared/calendar_date.dart';
import '../../shared/vector_icon.dart';
import '../../shared/vector_palette.dart';
import '../focus/focus_links.dart';
import '../chat/proposal_dialog.dart';
import '../tasks/list_tasks.dart';
import 'day_plan_dialog.dart';
import 'idea_writer.dart';
import 'overview_data.dart';
import 'overview_tasks.dart';

part 'overview_ideas.dart';
part 'idea_note.dart';
part 'proposal_list.dart';
part 'idea_task_dialog.dart';
part 'idea_task_rows.dart';
part 'overview_today.dart';

final _button = IconButton.styleFrom(
  minimumSize: const Size(30, 30),
  padding: EdgeInsets.zero,
  tapTargetSize: MaterialTapTargetSize.shrinkWrap,
  visualDensity: VisualDensity.standard,
);

/// Live input is scoped to the tab. A pending save can finish after the
/// user has left the overview or has already returned to a new editor.
class OverviewDraft {
  TextEditingValue _saved = TextEditingValue.empty;
  JsonObject? destination;
  String? sourceProject, sourceFolder;
  TextEditingController? _active;
  bool get empty => (_active?.text ?? _saved.text).isEmpty;

  TextEditingController _attach() =>
      _active = TextEditingController.fromValue(_saved);

  void _detach(TextEditingController input) {
    _saved = input.value.copyWith(composing: TextRange.empty);
    _active = null;
    input.dispose();
  }

  void _committed(String? text) {
    if (_active == null) {
      if (_saved.text == text) _saved = TextEditingValue.empty;
    } else if (_active!.text == text) {
      _active!.clear();
    }
  }
}

class OverviewPage extends StatefulWidget {
  const OverviewPage({
    super.key,
    required this.store,
    required this.revision,
    required this.ideas,
    required this.draft,
    required this.openTask,
    required this.openMessage,
    required this.openProject,
    required this.openProjects,
    required this.openFocus,
    required this.openEvents,
    required this.openEvent,
    required this.openHome,
    required this.openLab,
    this.editCapture,
    this.returnAction,
    required this.openGoal,
    required this.createProject,
    required this.createEvent,
    required this.opened,
  });
  final WorkspaceStore store;
  final IdeaWriter ideas;
  final OverviewDraft draft;
  final List<String> opened;
  final int revision;
  final ValueChanged<JsonObject> openTask;
  final ValueChanged<ChatQuote> openMessage;
  final ValueChanged<String> openProject, openEvent;
  final ValueChanged<String?> openGoal;
  final void Function(JsonObject, [String?]) openLab;
  final void Function(JsonObject, JsonObject, {required bool fromInput})?
  editCapture;
  final ({String label, VoidCallback back})? returnAction;
  final VoidCallback openFocus,
      openProjects,
      openEvents,
      openHome,
      createProject,
      createEvent;
  @override
  State<OverviewPage> createState() => OverviewPageState();
}

class OverviewPageState extends State<OverviewPage> {
  Color _c(VectorColor role) => context.appearance.color(role);
  TextStyle get _muted => TextStyle(fontSize: 12, color: _c(VectorColor.text3));
  late final TextEditingController input;
  final focus = FocusNode();
  late OverviewData data;
  late List<JsonObject> writableProjects;
  late DateTime now;
  JsonObject? get destination => widget.draft.destination;
  set destination(JsonObject? value) => widget.draft.destination = value;
  bool writing = false, _showAllIdeas = false;
  Timer? clock;
  final _scroll = ScrollController();

  void focusIdea() {
    if (!IdeaInbox(widget.store.document.data).available) return;
    if (_scroll.hasClients) _scroll.jumpTo(0);
    focus.requestFocus();
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted && focus.hasFocus && focus.context != null) {
        Scrollable.ensureVisible(
          focus.context!,
          alignmentPolicy: ScrollPositionAlignmentPolicy.keepVisibleAtEnd,
        );
      }
    });
  }

  final _proposalsIndex = ProposalInbox();
  ProposalKey? _returnTo;
  void openProposals() => _proposals(initial: _returnTo);

  @override
  void initState() {
    super.initState();
    input = widget.draft._attach();
    refresh();
    scheduleClock();
    HardwareKeyboard.instance.addHandler(handleNewTaskKey);
  }

  void refresh() {
    now = DateTime.now();
    data = OverviewData(widget.store.document, now, widget.opened);
    writableProjects = IdeaDestination.writableProjects(
      widget.store.document.data,
    );
    if (!writableProjects.contains(destination)) destination = null;
  }

  void _checkpoint() {
    final book = widget.store.recovery;
    if (book == null) return;
    if (input.text.isEmpty) {
      book.finish(widget.draft);
      return;
    }
    final id = destination?['id'] ?? widget.draft.sourceProject;
    book.stage(
      widget.draft,
      draftTarget(
        DraftKind.idea,
        project: id,
        id: destination == null ? widget.draft.sourceFolder : null,
      ),
      input.text,
      toProject: destination != null,
      offset: input.selection.extentOffset,
    );
  }

  Widget _resumeIdea(IdeaInbox inbox) => RecoveryStrip(
    book: widget.store.recovery,
    owner: widget.draft,
    showStatus: true,
    target: draftTarget(DraftKind.idea),
    available: () => inbox.available && input.text.isEmpty && !writing,
    restore: (draft) {
      final target = draft.target;
      _edit(() {
        destination = draft.toProject
            ? writableProjects
                  .where((p) => p['id'] == target.project)
                  .singleOrNull
            : null;
        widget.draft.sourceProject = target.project;
        widget.draft.sourceFolder = draft.toProject ? null : target.id;
        input.value = resumedValue(draft);
      });
      focus.requestFocus();
    },
  );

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
  void didUpdateWidget(OverviewPage oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (widget.revision != oldWidget.revision) refresh();
  }

  @override
  void dispose() {
    HardwareKeyboard.instance.removeHandler(handleNewTaskKey);
    clock?.cancel();
    _scroll.dispose();
    widget.draft._detach(input);
    focus.dispose();
    super.dispose();
  }

  bool handleNewTaskKey(KeyEvent event) {
    final keyboard = HardwareKeyboard.instance;
    if (event is KeyDownEvent &&
        focus.hasFocus &&
        TickerMode.valuesOf(context).enabled &&
        keyboard.isControlPressed &&
        !keyboard.isShiftPressed &&
        !keyboard.isAltPressed &&
        !keyboard.isMetaPressed &&
        event.logicalKey == LogicalKeyboardKey.enter &&
        input.value.composing.isCollapsed &&
        data.projects.isNotEmpty &&
        ModalRoute.of(context)?.isCurrent == true) {
      _makeNote(IdeaInbox(widget.store.document.data));
      return true;
    }
    if (!TickerMode.valuesOf(context).enabled ||
        event is! KeyDownEvent ||
        keyboard.isControlPressed ||
        keyboard.isAltPressed ||
        keyboard.isMetaPressed ||
        !{'n', 'т'}.contains(event.character?.toLowerCase()) ||
        writing ||
        ModalRoute.of(context)?.isCurrent != true) {
      return false;
    }
    final active = FocusManager.instance.primaryFocus?.context;
    if (active?.widget is EditableText ||
        active?.findAncestorWidgetOfExactType<EditableText>() != null) {
      return false;
    }
    newTask();
    return true;
  }

  Future<void> _schedule() async {
    final count = await showVectorDialog<int>(
      context: context,
      builder: (_) => DayScheduleDialog(store: widget.store),
    );
    if (!mounted || count == null) return;
    setState(refresh);
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(
        content: Text('Блоки добавлены в календарь · $count'),
        action: SnackBarAction(label: 'События', onPressed: widget.openEvents),
      ),
    );
  }

  Future<void> _plan(JsonObject task) async {
    final result = await showVectorDialog<({JsonObject event, bool created})>(
      context: context,
      builder: (_) => DayPlanDialog(store: widget.store, initial: task),
    );
    if (!mounted || result == null) return;
    final id = result.event['id'] as String;
    if (!result.created) {
      widget.openEvent(id);
      return;
    }
    setState(refresh);
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(
        content: Text('Запланировано · ${result.event['time']}'),
        action: SnackBarAction(
          label: 'Открыть',
          onPressed: () => widget.openEvent(id),
        ),
      ),
    );
  }

  Future<void> newTask([String initialTitle = '']) async {
    var title = initialTitle, note = '', target = 'personal';
    final confirmed = await showVectorDialog<bool>(
      context: context,
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, update) => VectorDialog(
          title: const Text('Новая задача'),
          content: Column(
            spacing: 12,
            mainAxisSize: MainAxisSize.min,
            children: [
              DialogTitleField(
                label: 'Название задачи',
                initialValue: initialTitle,
                onChanged: (v) => update(() => title = v),
                onSubmitted: (v) {
                  if (v.trim().isNotEmpty) Navigator.pop(ctx, true);
                },
              ),
              TextField(
                decoration: const InputDecoration(labelText: 'Описание'),
                minLines: 1,
                maxLines: 4,
                onChanged: (v) => note = v,
              ),
              DropdownButtonFormField<String>(
                decoration: const InputDecoration(labelText: 'Добавить в'),
                initialValue: target,
                isExpanded: true,
                items: [
                  const DropdownMenuItem(
                    value: 'personal',
                    child: Text('Личные задачи'),
                  ),
                  const DropdownMenuItem(value: 'home', child: Text('Дом')),
                  for (final p in data.projects)
                    DropdownMenuItem(
                      value: 'p:${p['id']}',
                      child: Text(p['title'], overflow: TextOverflow.ellipsis),
                    ),
                ],
                onChanged: (v) => update(() => target = v ?? target),
              ),
            ],
          ),
          confirmLabel: 'Создать задачу',
          onConfirm: title.trim().isEmpty
              ? null
              : () => Navigator.pop(ctx, true),
        ),
      ),
    );
    if (confirmed != true || !mounted) return;
    final project = data.projects
        .where((p) => 'p:${p['id']}' == target)
        .firstOrNull;
    final task = createListTask(
      widget.store.document,
      target,
      title,
      DateTime.now(),
      project: project,
    )..['note'] = note;
    final tasks = widget.store.document.data['tasks'] as List;
    tasks.add(task);
    await _saveTask(() => tasks.remove(task));
  }

  Future<void> _saveTask(VoidCallback rollback) async {
    setState(() {
      writing = true;
      refresh();
    });
    final error = await saveOrRollback(widget.store, rollback);
    if (!mounted) return;
    setState(() {
      writing = false;
      refresh();
    });
    if (error != null) {
      showSaveError(context, error, 'Не удалось сохранить задачу');
    }
  }

  void _edit(VoidCallback action) => setState(action);

  Widget _head(
    String label,
    VoidCallback? go, {
    Widget? action,
    bool first = false,
    IconData icon = Icons.chevron_right,
  }) {
    return Padding(
      padding: EdgeInsets.only(top: first ? 0 : 16, bottom: 4),
      child: Row(
        mainAxisAlignment: MainAxisAlignment.spaceBetween,
        children: [
          Flexible(
            child: InkWell(
              onTap: go,
              borderRadius: BorderRadius.circular(6),
              child: ConstrainedBox(
                constraints: const BoxConstraints(minHeight: 28),
                child: Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Flexible(
                      child: WorkspaceTitle(label, switch (label) {
                        'Проекты' => Icons.layers_outlined,
                        'Последние заметки' => Icons.description_outlined,
                        'События' => Icons.calendar_month_outlined,
                        'Приоритеты' => Icons.track_changes,
                        'Дом' => Icons.home_outlined,
                        _ => Icons.book_outlined,
                      }, small: true),
                    ),
                    if (go != null) ...[
                      const SizedBox(width: 8),
                      VectorIcon(icon, size: 15, color: _muted.color),
                    ],
                  ],
                ),
              ),
            ),
          ),
          ?action,
        ],
      ),
    );
  }

  Widget _line(
    String title,
    VoidCallback go, {
    Widget? leading,
    Widget? trailing,
    double indent = 6,
  }) {
    return InkWell(
      onTap: go,
      child: Container(
        padding: EdgeInsets.fromLTRB(indent, 5, 6, 5),
        constraints: const BoxConstraints(minHeight: 40),
        decoration: BoxDecoration(
          border: Border(bottom: BorderSide(color: _c(VectorColor.stroke1))),
        ),
        child: Row(
          children: [
            if (leading != null) ...[leading, const SizedBox(width: 10)],
            Expanded(
              child: Text(
                title,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: const TextStyle(fontSize: 14),
              ),
            ),
            if (trailing != null) ...[const SizedBox(width: 8), trailing],
          ],
        ),
      ),
    );
  }

  Widget _plus(String hint, VoidCallback go) => IconButton(
    style: _button,
    tooltip: hint,
    onPressed: go,
    padding: EdgeInsets.zero,
    icon: VectorIcon(Icons.add, color: _muted.color, size: 16),
  );

  Widget _project(JsonObject p, bool wide) {
    final progress = data.targets[(type: 'project', id: p['id'] as String)]!;
    final color = Color(
      int.tryParse(
            'ff${p['color']?.toString().replaceFirst('#', '')}',
            radix: 16,
          ) ??
          0xfff2a66c,
    );
    return _line(
      '${p['title']}',
      () => widget.openProject(p['id']),
      indent: p['parentId'] == null ? 6 : 24,
      leading: DecoratedBox(
        decoration: BoxDecoration(shape: BoxShape.circle, color: color),
        child: const SizedBox.square(dimension: 9),
      ),
      trailing: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          if (wide)
            SizedBox(
              width: 112,
              child: LinearProgressIndicator(
                value: progress.total == 0 ? 0 : progress.done / progress.total,
                color: _c(VectorColor.accent),
                backgroundColor: _c(VectorColor.stroke2),
                borderRadius: BorderRadius.circular(5),
              ),
            ),
          const SizedBox(width: 12),
          Text('${progress.done} / ${progress.total}', style: _muted),
          const SizedBox(width: 10),
          Tooltip(
            message: 'Заметки проекта «${p['title']}»',
            child: InkWell(
              onTap: () => widget.openLab(p),
              child: Padding(
                padding: const EdgeInsets.all(6),
                child: Row(
                  children: [
                    VectorIcon(
                      Icons.description_outlined,
                      size: 16,
                      color: _muted.color,
                    ),
                    const SizedBox(width: 5),
                    Text('${p['notes'].length}', style: _muted),
                  ],
                ),
              ),
            ),
          ),
        ],
      ),
    );
  }

  String _goalDate(JsonObject goal) {
    final date = DateTime.tryParse(goal['due']?.toString() ?? '');
    return date == null
        ? ''
        : '${date.day} ${fullDate(date).split(' ')[2]}${date.year == now.year ? '' : ' ${date.year}'}';
  }

  Widget _side() {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        _head(
          'События',
          widget.openEvents,
          first: true,
          action: data.events.isEmpty
              ? null
              : _plus('Новое событие', widget.createEvent),
        ),
        if (data.events.isEmpty)
          _link('Запланировать событие', widget.createEvent),
        for (final e in data.events) _event(e),
        _head('Приоритеты', widget.openFocus),
        if (data.priorities.isEmpty) _link('Выбрать главное', widget.openFocus),
        for (final (i, p) in data.priorities.indexed) _priority(i, p),
        _head('Глобальные цели', () => widget.openGoal(null)),
        if (data.goals.isEmpty)
          _link('Открыть планирование', () => widget.openGoal(null)),
        for (final goal in data.goals)
          _line(
            '${goal['title']}',
            () => widget.openGoal(goal['id']),
            leading: VectorIcon(
              Icons.track_changes,
              size: 16,
              color: _muted.color,
            ),
            trailing: Text(_goalDate(goal), style: _muted),
          ),
        if (data.home.isNotEmpty || data.projects.isNotEmpty)
          _head('Дом', widget.openHome),
        if (data.home.isEmpty && data.projects.isNotEmpty)
          Text('Всё сделано', style: _muted),
        for (final t in data.home)
          _line(
            '${t['title']}',
            () => widget.openTask(t),
            leading: Checkbox(
              value: false,
              onChanged: writing
                  ? null
                  : (_) {
                      final doc = widget.store.document.data;
                      final rollback = runTaskStatus(
                        doc,
                        (d) => toggleTaskStatus(
                          d,
                          spaceId: d['activeWs'],
                          taskId: t['id'],
                        ),
                      );
                      _saveTask(rollback);
                    },
            ),
          ),
      ],
    );
  }

  Widget _link(String label, VoidCallback go) => Align(
    alignment: Alignment.centerLeft,
    child: TextButton(
      onPressed: go,
      style: TextButton.styleFrom(padding: EdgeInsets.zero),
      child: Text(label),
    ),
  );

  Widget _priority(int i, JsonObject p) {
    final result = focusProgress(focusLinks(p), data.targets);
    final percent = result.total == 0
        ? 0
        : (100 * result.done / result.total).round();
    return _line(
      '${p['title']}',
      widget.openFocus,
      leading: Text(
        '0${i + 1}',
        style: _muted.copyWith(color: _c(VectorColor.accent)),
      ),
      trailing: Text('$percent%', style: _muted),
    );
  }

  Widget _event(JsonObject e) {
    final date = DateTime.tryParse('${e['start']}');
    const months = [
      'янв',
      'фев',
      'мар',
      'апр',
      'май',
      'июн',
      'июл',
      'авг',
      'сен',
      'окт',
      'ноя',
      'дек',
    ];
    return _line(
      '${e['title']}',
      () => widget.openEvent(e['id']),
      leading: date == null
          ? null
          : Container(
              width: 40,
              padding: const EdgeInsets.symmetric(vertical: 3),
              decoration: BoxDecoration(
                border: Border(
                  left: BorderSide(color: _c(VectorColor.accentLine), width: 2),
                ),
              ),
              child: Column(
                children: [
                  Text(
                    '${date.day}',
                    style: TextStyle(
                      fontWeight: FontWeight.w600,
                      fontSize: 17,
                      color: _c(VectorColor.accent),
                    ),
                  ),
                  Text(months[date.month - 1], style: _muted),
                ],
              ),
            ),
      trailing: Text('${e['time'] ?? ''}', style: _muted),
    );
  }

  @override
  Widget build(BuildContext context) {
    final inbox = IdeaInbox(widget.store.document.data);
    final showProjects =
        widget.store.document.data['settings']['showProjects'] != false;
    return Material(
      color: _c(VectorColor.bg0),
      child: Align(
        alignment: Alignment.topCenter,
        child: ConstrainedBox(
          constraints: BoxConstraints(
            maxWidth: context.appearance.listWidth(1480),
          ),
          child: LayoutBuilder(
            builder: (ctx, box) {
              final wide = box.maxWidth >= 740, roomy = box.maxWidth >= 940;
              final padding = roomy ? 32.0 : 16.0;
              final width = box.maxWidth - 2 * padding;
              final first = data.projects.isEmpty && data.next == null;
              final pinToday =
                  box.maxHeight >= 530 &&
                  MediaQuery.textScalerOf(context).scale(16) <= 20;
              final left = <Widget>[
                if (!pinToday)
                  SliverToBoxAdapter(
                    child: Padding(
                      padding: const EdgeInsets.only(bottom: 16),
                      child: _today(wide ? width * .55 : width, first),
                    ),
                  ),
                SliverToBoxAdapter(child: _captureRow(inbox)),
                SliverToBoxAdapter(child: _resumeIdea(inbox)),
                if (!inbox.available || inbox.entries.isNotEmpty)
                  SliverToBoxAdapter(
                    child: _head(
                      'Мысли',
                      focusIdea,
                      icon: Icons.add,
                      action: inbox.entries.length <= 3
                          ? null
                          : TextButton(
                              style: vectorActionStyle(
                                appearance: context.appearance,
                              ),
                              onPressed: () =>
                                  _edit(() => _showAllIdeas = !_showAllIdeas),
                              child: Text(
                                _showAllIdeas
                                    ? 'Свернуть'
                                    : 'Все мысли · ${inbox.entries.length}',
                              ),
                            ),
                    ),
                  ),
                if (!inbox.available)
                  SliverToBoxAdapter(
                    child: Text(
                      'Не удалось прочитать список мыслей',
                      style: _muted,
                    ),
                  )
                else if (inbox.entries.isNotEmpty)
                  SliverList.builder(
                    itemCount: _showAllIdeas
                        ? inbox.entries.length
                        : math.min(3, inbox.entries.length),
                    itemBuilder: (_, i) => _idea(inbox, i),
                  ),
                if (showProjects && data.projects.isNotEmpty) ...[
                  SliverToBoxAdapter(
                    child: _head('Проекты', widget.openProjects),
                  ),
                  SliverList.builder(
                    itemCount: data.projects.length,
                    itemBuilder: (_, i) => _project(data.projects[i], roomy),
                  ),
                ],
                if (data.projects.isNotEmpty)
                  SliverToBoxAdapter(
                    child: _head(
                      'Последние заметки',
                      data.recent.isEmpty
                          ? null
                          : () => widget.openLab(
                              data.recent.first.project,
                              data.recent.first.note['id'],
                            ),
                    ),
                  ),
                if (data.projects.isNotEmpty && data.recent.isEmpty)
                  SliverToBoxAdapter(
                    child: Text(
                      'Выберите проект в строке ввода, чтобы создать заметку.',
                      style: _muted,
                    ),
                  ),
                for (final r in data.recent)
                  SliverToBoxAdapter(
                    child: LayoutBuilder(
                      builder: (_, bounds) => _line(
                        '${r.note['title']}',
                        () => widget.openLab(r.project, r.note['id']),
                        leading: VectorIcon(
                          Icons.description_outlined,
                          size: 16,
                          color: _muted.color,
                        ),
                        trailing: ConstrainedBox(
                          constraints: BoxConstraints(
                            maxWidth: bounds.maxWidth * .36,
                          ),
                          child: Text(
                            '${r.project['title']}',
                            style: _muted,
                            overflow: TextOverflow.ellipsis,
                          ),
                        ),
                      ),
                    ),
                  ),
                if (!wide)
                  SliverToBoxAdapter(
                    child: Padding(
                      padding: const EdgeInsets.only(top: 24),
                      child: _side(),
                    ),
                  ),
                const SliverToBoxAdapter(child: SizedBox(height: 32)),
              ];
              return Padding(
                padding: EdgeInsets.fromLTRB(padding, 13, padding, 0),
                child: Column(
                  children: [
                    _toolbar(width, first),
                    const SizedBox(height: 12),
                    if (pinToday) ...[
                      _today(width, first),
                      const SizedBox(height: 21),
                    ],
                    Expanded(
                      child: Row(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Expanded(
                            flex: roomy ? 158 : 134,
                            child: CustomScrollView(
                              controller: _scroll,
                              slivers: left,
                            ),
                          ),
                          if (wide) ...[
                            SizedBox(width: roomy ? 24 : 16),
                            Expanded(
                              flex: 100,
                              child: SingleChildScrollView(
                                primary: false,
                                child: Container(
                                  padding: EdgeInsets.all(roomy ? 20 : 12),
                                  decoration: context.workPanel(
                                    base: VectorColor.bg1,
                                  ),
                                  child: _side(),
                                ),
                              ),
                            ),
                          ],
                        ],
                      ),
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
