import 'dart:convert';

import 'package:vector/shared/project_tints.dart';
import 'package:vector/shared/vector_motion.dart';
import 'package:flutter/services.dart';

import '../../shared/context_actions.dart';
import '../../shared/calendar_date.dart';

import 'package:flutter/gestures.dart' show GestureBinding, PointerScrollEvent;
import 'package:material_ui/material_ui.dart';
import 'package:vector/shared/workspace_ui.dart';
import 'package:vector/shared/vector_dialog.dart';

import '../../shared/vector_icon.dart';
import '../../shared/workspace_layout.dart';
import '../../shared/vector_palette.dart';
import '../../domain/planning_tree.dart';
import '../../domain/task_status.dart';
import '../../domain/quick_task.dart';
import 'project_quick_field.dart';
import 'task_columns.dart';
import '../../domain/stage_dependencies.dart';
import '../../data/vector_document.dart';
import '../../data/draft_book.dart';
import '../../shared/recovery_strip.dart';
import '../../data/workspace_store.dart';
import '../calendar/events_page.dart';
import '../chat/general_chat.dart';
import '../tasks/list_tasks.dart';
import '../tasks/task_due_picker.dart' show taskDay;
import '../tasks/inline_task_fields.dart';
import '../tasks/task_surface.dart';
import '../tasks/task_reveal.dart';
import '../../domain/task_list_target.dart';
import '../../domain/task_center.dart';
import 'projects.dart';
import 'project_work.dart';

part 'project_header.dart';
part 'project_roadmap.dart';
part 'project_stage_rail.dart';
part 'project_task_draft.dart';
part 'stage_inspector.dart';
part 'project_board.dart';

enum ProjectView { list, board, calendar, chat }

/// Transient state owned by the working tab, scoped to this project.
class ProjectSession {
  final _entries = <DraftTarget, _ProjectTaskDraft>{};
  bool get hasUnsavedInput => _entries.values.any(
    (entry) =>
        entry.controller.text.isNotEmpty &&
        entry.book?.status(entry) == DraftStatus.memoryOnly,
  );
  void close() {
    for (final entry in _entries.values) {
      entry.release();
    }
    _entries.clear();
  }

  final drafts = <(String, String?), TextEditingValue>{};
  final picks = <(String, String?), QuickBindings>{};
  final groups = <String, String>{};
  final folded = <String>{};
  String person = 'all', boardFilter = 'all';
  String? expandedScope;
}

class ProjectWorkspace extends StatefulWidget {
  const ProjectWorkspace({
    super.key,
    required this.store,
    required this.project,
    required this.open,
    required this.changed,
    required this.openLab,
    required this.menu,
    required this.selected,
    this.openDiary,
    this.calendarDay,
    this.calendarReturn,
    this.onCalendarChanged,
    this.revealTask,
    this.openPlan,
    this.session,
    this.view,
    this.stageId,
    this.onChatTask,
    this.chatReveal,
    this.onStage,
    this.openPredecessor,
    this.lab,
    this.navigate,
  });
  final WorkspaceStore store;
  final JsonObject project;
  final ValueChanged<JsonObject?> open;
  final VoidCallback changed, openLab;
  final void Function(JsonObject, Offset) menu;
  final String? selected;
  final ValueChanged<String>? openPlan, openDiary;
  final String? calendarDay, calendarReturn;
  final void Function(String?, bool, String?)? onCalendarChanged;
  final ProjectSession? session;
  final TaskReveal? revealTask;
  final ProjectView? view;
  final String? stageId;
  final ChatDraft? onChatTask;
  final ChatReveal? chatReveal;
  final ValueChanged<String>? onStage;
  final ValueChanged<StageRef>? openPredecessor;
  final Widget Function(Widget header)? lab;
  final ValueChanged<ProjectView>? navigate;
  @override
  State<ProjectWorkspace> createState() => _WorkspaceState();
}

class _WorkspaceState extends State<ProjectWorkspace> {
  JsonObject get p => widget.project;
  List<JsonObject> get tasks =>
      (widget.store.document.data['tasks'] as List).cast<JsonObject>();
  List<JsonObject> get stages => (p['stages'] as List).cast<JsonObject>();
  List<JsonObject> get groups => (p['groups'] as List).cast<JsonObject>();
  List get members => p['members'];
  List<JsonObject> get people =>
      (widget.store.document.data['members'] as List).cast<JsonObject>();
  bool get staged => p['stagesOn'] == true;
  Color color(VectorColor role) => context.appearance.color(role);
  Color tint(dynamic hex) => Color(
    int.tryParse('ff${hex?.toString().replaceFirst('#', '')}', radix: 16) ??
        0xfff2a66c,
  );
  // A list draft and the three board columns belong to their destination.
  // Switching filters never silently retargets a pending submission.
  final _local = ProjectSession();
  QuickBindings picks(String? column) => column == null
      ? _listEntry.bindings
      : (widget.session ?? _local).picks.putIfAbsent((
          boardFilter,
          column,
        ), QuickBindings.new);

  List<QuickTarget>? quickTargets() {
    final data = widget.store.document.data;
    final target = TaskActionTarget(data, {'id': '', 'projectId': p['id']});
    if (!target.writable || !(data['projects'] as List).contains(p)) {
      return null;
    }
    return projectTargets(people, members, staged ? stages : [], groups);
  }

  final _drafts = <(String, String?), TextEditingController>{};
  String get _listFilter => selectedGroups[scope] ?? scope;
  TextEditingController get input => _listEntry.controller;
  TextEditingController cardInput(String column) => _draft(boardFilter, column);
  TextEditingController _draft(String filter, String? column) =>
      _drafts.putIfAbsent((filter, column), TextEditingController.new);

  final folded = <String>{};
  final selectedGroups = <String, String>{};
  String scope = 'all', person = 'all', boardFilter = 'all';
  bool expanded = false, busy = false;
  ProjectView localView = ProjectView.list;
  ProjectView get view => widget.view ?? localView;
  final _stageScroll = ScrollController();
  final _stageFocus = <String, FocusNode>{};
  final _boardScroll = ScrollController();
  final _stageEdges = ValueNotifier((left: false, right: false));

  @override
  void initState() {
    super.initState();
    if (widget.stageId != null) _restoreStage();
    final saved = widget.session;
    if (saved == null) return;
    for (final entry in saved.drafts.entries) {
      _drafts[entry.key] = TextEditingController.fromValue(entry.value);
    }
    selectedGroups.addAll(saved.groups);
    folded.addAll(saved.folded);
    expanded = saved.expandedScope == scope;
    person = saved.person;
    boardFilter = saved.boardFilter;
    _validateFilters();
  }

  void _restoreStage({bool animate = false}) {
    final id = widget.stageId;
    scope =
        staged &&
            id != null &&
            (id == 'none' || stages.any((s) => s['id'] == id))
        ? id
        : 'all';
    expanded = false;
    _revealStage(animate: animate);
  }

  (bool, double, double)? _stageViewport;
  bool _savingLayout = false;
  final _layoutButton = FocusNode(debugLabel: 'Stage orientation');

  // The target may be far outside the lazy viewport and have no element yet.
  void _revealStage({bool animate = false}) {
    final id = scope;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted ||
          view != ProjectView.list ||
          scope != id ||
          !_stageScroll.hasClients ||
          _stageViewport == null) {
        return;
      }
      final index = stages.indexWhere((s) => s['id'] == id);
      if (index < 0) return;
      final extent = _stageViewport!.$2;
      final pos = _stageScroll.position;
      final start = index * extent;
      final end = start + extent;
      if (start >= pos.pixels && end <= pos.pixels + pos.viewportDimension) {
        return;
      }
      final target = (start + (extent - pos.viewportDimension) / 2).clamp(
        0.0,
        pos.maxScrollExtent,
      );
      if (animate &&
          !MediaQuery.disableAnimationsOf(context) &&
          (pos.pixels - target).abs() < pos.viewportDimension) {
        pos.animateTo(
          target,
          duration: const Duration(milliseconds: 125),
          curve: Curves.easeOutCubic,
        );
      } else {
        pos.jumpTo(target);
      }
    });
  }

  void _selectStage(String id) {
    if (widget.onStage != null) {
      widget.onStage!(id);
    } else {
      refresh(() {
        scope = id;
        expanded = false;
      });
      _revealStage();
    }
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted || scope != id || !TickerMode.valuesOf(context).enabled) {
        return;
      }
      final node = _stageFocus[id];
      if (node?.context != null) node!.requestFocus();
    });
  }

  void refresh(VoidCallback change) => setState(change);
  void navigate(ProjectView next) {
    if (widget.lab == null && staged) {
      if (view == next) return;
      if (view == ProjectView.list && next == ProjectView.board) {
        boardFilter = _listFilter;
      } else if (view == ProjectView.board && next == ProjectView.list) {
        final group = groups.where((g) => g['id'] == boardFilter).firstOrNull;
        final stage = group == null
            ? boardFilter
            : (group['stageId'] as String? ?? 'none');
        if (group == null) {
          selectedGroups.remove(stage);
        } else {
          selectedGroups[stage] = boardFilter;
        }
        // Use the existing stage route so Back and restored tabs agree.
        if (widget.onStage != null) {
          widget.onStage!(stage);
          return;
        }
        scope = stage;
        expanded = false;
        _revealStage();
      }
    }
    if (widget.navigate != null) {
      widget.navigate!(next);
    } else {
      setState(() => localView = next);
    }
  }

  @override
  void didUpdateWidget(ProjectWorkspace oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.stageId != widget.stageId ||
        (widget.stageId != null && !staged && scope != 'all')) {
      _restoreStage(animate: true);
    } else if (!staged) {
      scope = 'all';
    }
    _validateFilters();
  }

  void _validateFilters() {
    bool validScope(String id) =>
        id == 'all' ||
        staged && (id == 'none' || stages.any((s) => s['id'] == id));
    if (!validScope(scope)) scope = 'all';
    selectedGroups.removeWhere(
      (stage, id) =>
          !validScope(stage) ||
          !groups.any(
            (g) => g['id'] == id && (g['stageId'] ?? 'none') == stage,
          ),
    );
    if (!validScope(boardFilter) &&
        !groups.any((g) => g['id'] == boardFilter)) {
      boardFilter = 'all';
    }
    if (members.length < 2 || (person != 'none' && !members.contains(person))) {
      person = 'all';
    }
  }

  @override
  void dispose() {
    final saved = widget.session;
    if (saved != null) {
      saved.drafts.clear();
      for (final entry in _drafts.entries) {
        if (entry.value.text.isNotEmpty) {
          saved.drafts[entry.key] = entry.value.value;
        }
      }
      saved.groups
        ..clear()
        ..addAll(selectedGroups);
      saved.folded
        ..clear()
        ..addAll(folded);
      saved.person = person;
      saved.boardFilter = boardFilter;
      saved.expandedScope = expanded ? scope : null;
    }
    for (final node in _stageFocus.values) {
      node.dispose();
    }
    _stageScroll.dispose();
    _layoutButton.dispose();
    _boardScroll.dispose();
    _stageEdges.dispose();
    _local.close();
    for (final c in _drafts.values) {
      c.dispose();
    }
    super.dispose();
  }

  Future<bool> commit(
    VoidCallback change,
    VoidCallback rollback, {
    String? undo,
  }) async {
    if (busy) return false;
    setState(() {
      change();
      busy = true;
    });
    try {
      await widget.store.save();
      if (mounted) {
        widget.changed();
        if (undo != null) {
          ScaffoldMessenger.of(context)
            ..removeCurrentSnackBar()
            ..showSnackBar(
              SnackBar(
                content: Text(undo),
                action: SnackBarAction(
                  label: 'Отменить',
                  onPressed: () {
                    if (mounted) commit(rollback, change);
                  },
                ),
              ),
            );
        }
      }
      return true;
    } catch (error) {
      rollback();
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text('Не удалось сохранить проект. $error')),
        );
      }
      return false;
    } finally {
      if (mounted) setState(() => busy = false);
    }
  }

  Future<bool> patch(JsonObject item, JsonObject values, {String? undo}) {
    final old = {for (final k in values.keys) k: item[k]};
    return commit(
      () => item.addAll(values),
      () => item.addAll(old),
      undo: undo,
    );
  }

  Future<String?> ask(String label, [String value = '']) =>
      showVectorDialog<String>(
        context: context,
        builder: (ctx) => StatefulBuilder(
          builder: (ctx, update) => VectorDialog(
            icon: label == 'Название проекта'
                ? Icons.layers_outlined
                : label == 'Название этапа'
                ? Icons.flag_outlined
                : Icons.folder_outlined,
            title: Text(label),
            content: TextFormField(
              initialValue: value,
              autofocus: true,
              decoration: InputDecoration(
                hintText: label == 'Название этапа'
                    ? 'Например, Подготовка'
                    : label == 'Название группы'
                    ? 'Например, Материалы'
                    : 'Название',
              ),
              onChanged: (v) {
                final flip = value.trim().isEmpty != v.trim().isEmpty;
                value = v;
                if (flip) update(() {});
              },
              onFieldSubmitted: (v) {
                if (v.trim().isNotEmpty) Navigator.pop(ctx, v.trim());
              },
            ),
            confirmLabel: 'Сохранить',
            onConfirm: value.trim().isEmpty
                ? null
                : () => Navigator.pop(ctx, value.trim()),
          ),
        ),
      );
  Future<void> rename(JsonObject item, String label) async {
    final text = await ask(label, item['title'] ?? '');
    if (mounted && _canEditStages && text != null && text.isNotEmpty) {
      await patch(item, {'title': text});
    }
  }

  Future<String?> menuAt(
    Offset pos,
    Map<String, String> labels, {
    Set<String> checked = const {},
    Set<String> headings = const {},
  }) {
    return showMenu<String>(
      popUpAnimationStyle: VectorMotion.menu(context),
      clipBehavior: Clip.antiAlias,
      context: context,
      position: menuAnchor(context, pos),
      items: [
        for (final entry in labels.entries)
          PopupMenuItem<String>(
            value: entry.key,
            height: headings.contains(entry.key) ? 28 : 34,
            enabled: !headings.contains(entry.key),
            padding: const EdgeInsets.symmetric(horizontal: 12),
            child: CommandLabel(
              entry.key,
              entry.value,
              danger: entry.key == 'delete',
              checked: checked.contains(entry.key),
              heading: headings.contains(entry.key),
            ),
          ),
      ],
    );
  }

  Future<void> addTask(String raw, QuickTask parsed, {String? column}) async {
    if (raw.trim().isEmpty || busy) return;
    final entry = column == null ? _listEntry : null;
    if (entry != null && !entry.canSubmit(raw)) return;
    final controller = column == null ? input : cardInput(column);
    final choices = picks(column);
    final destination = column == null ? _listFilter : boardFilter;
    final t = buildListTask(
      widget.store.document,
      'project',
      parsed,
      DateTime.now(),
      project: p,
      fallbackTitle: raw,
    );
    final selected = column == null ? selectedGroups[scope] : boardFilter;
    if (t['groupId'] == null && t['stageId'] == null) {
      final g = groups.where((g) => g['id'] == selected).firstOrNull;
      final stage = column == null ? scope : boardFilter;
      t['groupId'] = g?['id'];
      t['stageId'] = g != null
          ? g['stageId']
          : staged && stages.any((s) => s['id'] == stage)
          ? stage
          : null;
    }
    if (members.contains(person)) t['assignee'] ??= person;
    t['status'] = column ?? 'todo';
    if (column == 'done') {
      t['completed'] = DateTime.now().millisecondsSinceEpoch;
    }
    if (entry != null) t['id'] = entry.begin(raw);
    final targetTasks = tasks;
    final success = await commit(
      () => targetTasks.add(t),
      () => targetTasks.remove(t),
    );
    entry?.complete(success);
    if (success && mounted) {
      if (entry == null && controller.text == raw) {
        choices.clear();
        controller.clear();
      }
      if (destination != (column == null ? _listFilter : boardFilter) ||
          view != (column == null ? ProjectView.list : ProjectView.board)) {
        return;
      }
      setState(() {
        if (!matchesPerson(t)) person = 'all';
        if (column != null && !matchesBoard(t)) boardFilter = 'all';
        if (column == null &&
            scope != 'all' &&
            (t['stageId'] ?? 'none') != scope) {
          scope = 'all';
        }
        if (column == null && selectedGroups[scope] != t['groupId']) {
          selectedGroups.remove(scope);
        }
      });
      if (column == null && widget.stageId != null && scope == 'all') {
        widget.onStage?.call('all');
      }
    }
  }

  bool matchesPerson(JsonObject t) =>
      person == 'all' || (t['assignee'] ?? 'none') == person;
  bool matchesBoard(JsonObject t) =>
      boardFilter == 'all' ||
      (boardFilter == 'none' && !stages.any((s) => s['id'] == t['stageId'])) ||
      t['stageId'] == boardFilter ||
      t['groupId'] == boardFilter;
  Widget avatar(String? id, {double radius = 13}) {
    final m = people.where((x) => x['id'] == id).firstOrNull;
    final name = m?['name']?.toString() ?? '';
    return Tooltip(
      message: name.isEmpty ? 'Без исполнителя' : name,
      child: Container(
        width: radius * 2,
        height: radius * 2,
        alignment: Alignment.center,
        decoration: BoxDecoration(
          shape: BoxShape.circle,
          border: m == null
              ? Border.all(color: color(VectorColor.stroke4))
              : null,
          color: m == null
              ? Colors.transparent
              : m['color'] == null
              ? participantColor(id ?? '')
              : tint(m['color']),
        ),

        child: Text(
          name.isEmpty ? '?' : name.characters.first,
          style: TextStyle(
            fontSize: 11,
            fontWeight: FontWeight.w600,
            color: m == null ? color(VectorColor.text3) : Colors.black,
          ),
        ),
      ),
    );
  }

  Widget participantAvatars() => SizedBox(
    width: 22 + 18.0 * (members.length.clamp(1, 4) - 1),
    height: 22,
    child: Stack(
      children: [
        for (final (i, id) in members.take(4).indexed)
          Positioned(left: 18.0 * i, child: avatar(id, radius: 11)),
      ],
    ),
  );
  Widget memberMenu() => PopupMenuButton<String>(
    popUpAnimationStyle: VectorMotion.menu(context),
    clipBehavior: Clip.antiAlias,
    tooltip: 'Участники',
    padding: EdgeInsets.zero,
    constraints: const BoxConstraints.tightFor(width: 30, height: 30),
    icon: const VectorIcon(Icons.person_add_alt_outlined, size: 16),
    itemBuilder: (_) => [
      for (final m in people)
        CheckedPopupMenuItem(
          value: m['id'],
          checked: members.contains(m['id']),
          enabled: m['id'] != 'me',
          child: Text(m['name']),
        ),
    ],
    onSelected: (id) {
      final old = members.toList();
      final affected = tasks
          .where((t) => t['projectId'] == p['id'] && t['assignee'] == id)
          .toList();
      commit(
        () {
          if (members.remove(id)) {
            for (final t in affected) {
              t['assignee'] = null;
            }
            if (person == id || members.length < 2) person = 'all';
          } else {
            members.add(id);
          }
        },
        () {
          p['members'] = old;
          for (final t in affected) {
            t['assignee'] = id;
          }
        },
      );
    },
  );
  Widget filter(
    String label,
    String current,
    Map<String, String> values,
    ValueChanged<String> choose, {
    String? prefix,
    bool brief = false,
  }) => PopupMenuButton<String>(
    popUpAnimationStyle: VectorMotion.menu(context),
    clipBehavior: Clip.antiAlias,
    tooltip: label,
    borderRadius: VectorTab.round,
    onSelected: choose,
    itemBuilder: (_) => [
      for (final e in values.entries)
        CheckedPopupMenuItem(
          value: e.key,
          checked: e.key == current,
          child: Text(e.value),
        ),
    ],
    child: brief
        ? Padding(
            padding: const EdgeInsets.all(8),
            child: VectorIcon(
              Icons.people_outline,
              size: 16,
              color: color(
                current == 'all' ? VectorColor.text2 : VectorColor.accent,
              ),
            ),
          )
        : Container(
            height: 28,
            decoration: prefix == null
                ? null
                : BoxDecoration(
                    color: color(VectorColor.bg2),
                    border: Border.all(color: color(VectorColor.stroke2)),
                    borderRadius: BorderRadius.circular(8),
                  ),
            padding: EdgeInsets.symmetric(horizontal: prefix == null ? 6 : 10),
            child: Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                VectorIcon(
                  prefix == null ? Icons.people_outline : Icons.layers_outlined,
                  size: 14,
                ),
                const SizedBox(width: 7),
                ConstrainedBox(
                  constraints: BoxConstraints(
                    maxWidth: prefix == null ? 105 : 165,
                  ),
                  child: Text(
                    '${prefix ?? ''}${values[current] ?? ''}',
                    overflow: TextOverflow.ellipsis,
                    style: const TextStyle(fontSize: 12.5),
                  ),
                ),
                const SizedBox(width: 4),
                VectorIcon(
                  Icons.expand_more,
                  size: 14,
                  color: color(VectorColor.text3),
                ),
              ],
            ),
          ),
  );
  Widget peopleFilter({bool brief = false}) => filter(
    'Фильтр по исполнителю',
    person,
    {
      'all': 'Все исполнители',
      'none': 'Без исполнителя',
      for (final m in people)
        if (members.contains(m['id']))
          m['id']: m['id'] == 'me' ? 'Только мои' : m['name'],
    },
    (v) {
      widget.revealTask?.dismiss();
      setState(() => person = v);
    },
    brief: brief,
  );
  ButtonStyle get smallTool => IconButton.styleFrom(
    minimumSize: const Size(32, 32),
    padding: EdgeInsets.zero,
    tapTargetSize: MaterialTapTargetSize.shrinkWrap,
    foregroundColor: color(VectorColor.text2),
    shape: const RoundedRectangleBorder(borderRadius: VectorTab.round),
  );
  Widget modes({bool labels = false}) => Container(
    padding: const EdgeInsets.all(2),
    decoration: BoxDecoration(
      borderRadius: BorderRadius.circular(8),
      border: Border.all(color: color(VectorColor.stroke1)),
      color: color(VectorColor.bg1),
    ),
    child: Row(
      spacing: 2,
      mainAxisSize: MainAxisSize.min,
      children: [
        for (final (mode, label, icon) in [
          (ProjectView.list, 'Список', Icons.list),
          (ProjectView.board, 'Доска', Icons.view_kanban_outlined),
          (
            ProjectView.calendar,
            'Календарь проекта',
            Icons.calendar_month_outlined,
          ),
        ])
          IconButton(
            tooltip: context.ui(label),
            style: IconButton.styleFrom(
              shape: RoundedRectangleBorder(borderRadius: VectorTab.round),
              backgroundColor: view == mode
                  ? color(VectorColor.accentSoft)
                  : null,
              foregroundColor: color(
                view == mode ? VectorColor.accent : VectorColor.text3,
              ),
              minimumSize: const Size(30, 30),
              tapTargetSize: MaterialTapTargetSize.shrinkWrap,
              padding: EdgeInsets.zero,
            ),
            onPressed: () => navigate(mode),
            icon: labels
                ? Padding(
                    padding: const EdgeInsets.symmetric(horizontal: 10),
                    child: Row(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        VectorIcon(icon, size: 15),
                        const SizedBox(width: 6),
                        Text(
                          context.ui(
                            mode == ProjectView.calendar ? 'Календарь' : label,
                          ),
                          style: const TextStyle(fontSize: 13),
                        ),
                      ],
                    ),
                  )
                : VectorIcon(icon, size: 16),
          ),
      ],
    ),
  );
  @override
  Widget build(BuildContext context) {
    final id = p['id'] as String;
    final doc = widget.store.document;
    final readable = {
      for (final item in (doc.data['projects'] as List).whereType<JsonObject>())
        if (readableTaskProject(item)) item['id'],
    };
    final all = projectRows(doc, id)
        .where(
          (row) => visibleTaskRow(row) && readable.contains(row['projectId']),
        )
        .toList();
    final tree = all.where(matchesPerson).toList();
    if (widget.lab != null) return widget.lab!(header(tree));
    if (view == ProjectView.chat) {
      return ChatWorkspace(
        key: ValueKey('project-room-$id'),
        store: widget.store,
        initialRoom: id,
        projectHeader: Padding(
          padding: EdgeInsets.fromLTRB(
            16,
            context.appearance.compact ? 10 : 16,
            16,
            0,
          ),
          child: header(tree),
        ),
        reveal: widget.chatReveal,
        onTask: widget.onChatTask,
      );
    }
    final direct = all;
    final graph =
        view == ProjectView.list &&
            (staged || all.any((t) => t['stageId'] != null))
        ? StageDependencies(widget.store.document.data, (
            projectId: id,
            stageId: scope,
          ))
        : null;
    return LayoutBuilder(
      builder: (_, bounds) {
        final showStages = view == ProjectView.list && staged;
        final railMax = (bounds.maxWidth - 596).clamp(204.0, 420.0);
        final railWidth = context.appearance.secondaryWidth.toDouble().clamp(
          204.0,
          railMax,
        );
        final fitsRail =
            bounds.maxWidth >= railWidth + 456 && bounds.maxHeight >= 280;
        final vertical = showStages && fitsRail && _prefersRail;
        Widget mainPane(BuildContext context, BoxConstraints size) {
          final width = size.maxWidth;
          final margin = width > 950
              ? 28.0
              : width > 600
              ? 16.0
              : 10.0;
          // A normal list fits a short window. Giving it a 640 px canvas
          // hides its last rows below a second, independent scrollbar.
          final shortList = view == ProjectView.list && size.maxHeight < 520;
          final needsCanvas =
              shortList &&
              (size.maxHeight < 420 ||
                  width < 380 ||
                  MediaQuery.textScalerOf(context).scale(1) > 1 ||
                  widget.revealTask != null ||
                  (doc.data['planning'] as List?)?.whereType<JsonObject>().any(
                        (node) =>
                            node['projectId'] == id &&
                            isPlanningProjectBranch(node),
                      ) ==
                      true);
          final content = Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              RepaintBoundary(child: header(tree)),
              if (showStages && !vertical)
                // Keep hover and selection ink local to the strip.
                RepaintBoundary(
                  child: Material(
                    type: MaterialType.transparency,
                    child: roadmap(
                      direct,
                      all.length,
                      graph!,
                      fitsRail: fitsRail,
                    ),
                  ),
                ),
              Expanded(
                child: switch (view) {
                  ProjectView.list => RepaintBoundary(
                    child: taskList(tree, direct, graph, width - 2 * margin),
                  ),
                  ProjectView.board => board(
                    direct
                        .where((t) => matchesPerson(t) && matchesBoard(t))
                        .toList()
                      ..sort(manualOrder),
                  ),
                  ProjectView.chat => throw StateError(
                    'Project chat has a dedicated workspace',
                  ),
                  ProjectView.calendar => EventsPage(
                    initialDay: widget.calendarDay,
                    initialWeekReturn: widget.calendarReturn,
                    onViewChanged: widget.onCalendarChanged,
                    openDiary: widget.openDiary,
                    store: widget.store,
                    revision: 0,
                    tabMode: true,
                    projectMode: true,
                    tabProjectId: id,
                    tabTaskProjects: {id},
                    openTask: widget.open,
                  ),
                },
              ),
            ],
          );
          return Padding(
            padding: EdgeInsets.fromLTRB(
              margin,
              width > 900 ? 22 : 12,
              margin,
              0,
            ),
            child: needsCanvas || size.maxHeight < 330
                ? SingleChildScrollView(
                    child: SizedBox(height: 640, child: content),
                  )
                : content,
          );
        }

        final main = LayoutBuilder(builder: mainPane);
        return Row(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            if (vertical)
              WorkspacePane(
                maximum: railMax,
                child: RepaintBoundary(
                  child: roadmap(
                    direct,
                    all.length,
                    graph!,
                    vertical: true,
                    fitsRail: true,
                  ),
                ),
              ),
            Expanded(
              child: view == ProjectView.list
                  ? ReadingArea(standard: 1180, child: main)
                  : main,
            ),
          ],
        );
      },
    );
  }
}
