import 'dart:async';

import 'package:vector/shared/vector_motion.dart';
import 'package:flutter/services.dart';

import '../../core/save_change.dart';
import '../../domain/calendar_conflicts.dart';
import '../../domain/day_plan.dart';
import '../tasks/task_due_picker.dart';
import '../tasks/inline_task_fields.dart' show TaskField, TaskFieldMenu;
import 'calendar_day_view.dart';
import '../../domain/calendar_week.dart';
import 'week_overview.dart';
import '../../domain/ics_import.dart' show calendarProjects;
import '../../domain/task_center.dart'
    show compareTaskDeadlines, TaskActionTarget;
import 'event_spans.dart';
import 'event_dialog.dart';
import 'task_block_dialog.dart';
import '../../domain/event_time.dart';
import 'ics_dialog.dart';

import 'package:material_ui/material_ui.dart';
import 'package:vector/shared/workspace_ui.dart';
import 'package:vector/shared/vector_dialog.dart';

import '../../shared/calendar_date.dart';
import '../../shared/vector_view_toggle.dart';
import '../../shared/vector_icon.dart';
import '../../shared/vector_palette.dart';
import '../../data/vector_document.dart';
import '../../data/draft_book.dart';
import '../../data/workspace_store.dart';
import '../overview/overview_tasks.dart';
import '../projects/projects.dart';

part 'event_recovery.dart';
part 'day_agenda.dart';
part 'calendar_deadline.dart';

class EventsPage extends StatefulWidget {
  const EventsPage({
    super.key,
    required this.store,
    this.openDiary,
    this.initialEventId,
    this.initialDay,
    this.dayView,
    this.clock = DateTime.now,
    this.initialAgenda = false,
    this.initialWeekReturn,
    this.onViewChanged,
    this.pickIcs,
    this.tabProjectId,
    this.tabTaskProjects,
    this.tabMode = false,
    this.projectMode = false,
    required this.openTask,
    required this.revision,
  });
  final ValueChanged<String>? openDiary;
  final WorkspaceStore store;
  final Future<String?> Function()? pickIcs;
  final String? initialEventId, tabProjectId, initialDay;
  final bool initialAgenda;
  final CalendarDayView? dayView;
  final DateTime Function() clock;
  final String? initialWeekReturn;
  final void Function(String?, bool, String?)? onViewChanged;
  final Set<String>? tabTaskProjects;
  final bool tabMode, projectMode;
  final int revision;
  final ValueChanged<JsonObject> openTask;
  @override
  State<EventsPage> createState() => EventsPageState();
}

class EventsPageState extends State<EventsPage> with WidgetsBindingObserver {
  final _localView = CalendarDayView();
  CalendarDayView get _view => widget.dayView ?? _localView;
  Timer? _midnight;
  late String _today;
  bool _moving = false;
  void _markMoving(bool value) => setState(() => _moving = value);
  void _scheduleMidnight() {
    _midnight?.cancel();
    final now = widget.clock();
    _today = isoDay(now);
    final next = DateTime(now.year, now.month, now.day + 1);
    _midnight = Timer(next.difference(now), _refreshToday);
  }

  void _refreshToday() {
    final previous = _today;
    _scheduleMidnight();
    if (previous == _today) return;
    setState(() {
      if (selected == null &&
          month.year == int.parse(previous.substring(0, 4)) &&
          month.month == int.parse(previous.substring(5, 7))) {
        month = widget.clock();
      }
      if (selected != null &&
          !inCalendarRange(selected!, _today, shiftCalendarDay(_today, 6))) {
        _returnDay = null;
      }
    });
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.resumed) _refreshToday();
  }

  final _firstImported = GlobalKey();
  final _dayKey = GlobalKey<_DayAgendaState>();
  final _selectedJournal = GlobalKey();
  final _pageScroll = ScrollController();
  final _sideScroll = ScrollController();

  String? _returnDay, _lastDay;
  bool _more = false;
  int _taskLimit = 12, _meetingLimit = 12;
  void _resetLists() {
    _taskLimit = _meetingLimit = 12;
    _more = false;
  }

  void _rememberView() =>
      widget.onViewChanged?.call(selected, agenda, _returnDay);

  String _anchor(String today) {
    if (selected != null) return selected!;
    if (_lastDay != null) return _lastDay!;
    final first = isoDay(DateTime.utc(month.year, month.month));
    return first.substring(0, 7) == today.substring(0, 7) ? today : first;
  }

  void _changeRange(String today) {
    final back = _returnDay;
    _returnDay = back == null ? _anchor(today) : null;
    _pickDay(back ?? today, reveal: true);
  }

  void _shiftMonth(int delta) {
    setState(() {
      _returnDay = null;
      _lastDay = null;
      _resetLists();
      month = DateTime(month.year, month.month + delta);
      _reveal = null;
      selected = agenda ? isoDay(month) : null;
    });
    _rememberView();
  }

  void showDay(String iso) {
    _view.reset();
    final date = DateTime.tryParse(iso);
    if (date == null || isoDay(date) != iso) return;
    _returnDay = null;
    agenda = false;
    _pickDay(iso, reveal: true);
  }

  final _selectedScroll = ScrollController();

  void _pickDay(String? day, {bool goToday = false, bool reveal = false}) {
    setState(() {
      _reveal = null;
      _resetLists();
      _lastDay = day ?? selected ?? _lastDay;
      selected = day;
      if (day != null) {
        month = DateTime.parse(day);
        final today = _today;
        if (goToday ||
            !inCalendarRange(day, today, shiftCalendarDay(today, 6))) {
          _returnDay = null;
        }
      }
    });
    _rememberView();
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted || selected != day) return;
      if (_sideScroll.hasClients) _sideScroll.jumpTo(0);
      if (_selectedScroll.hasClients) _selectedScroll.jumpTo(0);
      if (day != null &&
          (reveal || widget.tabMode || (context.size?.width ?? 1000) < 870) &&
          _pageScroll.hasClients) {
        _pageScroll.jumpTo(0);
        // When controls wrap, even the header of the chosen day can be
        // below the fold. Scroll only far enough to reach its diary button.
        final action = _selectedJournal.currentContext;
        if (action != null && !_sideScroll.hasClients) {
          Scrollable.ensureVisible(
            action,
            alignmentPolicy: ScrollPositionAlignmentPolicy.keepVisibleAtEnd,
          );
        }
      }
    });
  }

  String? _reveal;
  bool _importing = false;
  bool _importShortcut(KeyEvent event) {
    final kb = HardwareKeyboard.instance;
    if (!mounted ||
        event is! KeyDownEvent ||
        event.logicalKey != LogicalKeyboardKey.keyI ||
        !kb.isControlPressed ||
        !kb.isShiftPressed ||
        kb.isAltPressed ||
        kb.isMetaPressed ||
        widget.tabMode ||
        !TickerMode.valuesOf(context).enabled ||
        ModalRoute.of(context)?.isCurrent != true) {
      return false;
    }
    _import();
    return true;
  }

  Future<void> _import() async {
    if (busy || _importing) return;
    _importing = true;
    if (_reveal != null) ScaffoldMessenger.of(context).removeCurrentSnackBar();
    final previousIds = events.map((e) => e['id']).toSet();
    try {
      final added = await showIcsImport(
        context,
        widget.store,
        pick: widget.pickIcs,
      );
      if (!mounted ||
          added == null ||
          added.isEmpty ||
          !events.contains(added.first)) {
        return;
      }
      setState(() {
        agenda = false;
        _reveal = added.first['id'];
        _returnDay = null;
        selected = added.first['start'];
        month = DateTime.parse(selected!);
      });
      _rememberView();
      WidgetsBinding.instance.addPostFrameCallback((_) {
        final target = _firstImported.currentContext;
        if (target != null) {
          Scrollable.ensureVisible(
            target,
            alignmentPolicy: ScrollPositionAlignmentPolicy.keepVisibleAtEnd,
          );
        }
      });
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text(
            added.any((e) => previousIds.contains(e['id']))
                ? 'Изменения применены · ${added.length}'
                : 'Событий добавлено: ${added.length}',
          ),
        ),
      );
    } finally {
      _importing = false;
    }
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    _midnight?.cancel();
    HardwareKeyboard.instance.removeHandler(_importShortcut);
    _sideScroll.dispose();
    _pageScroll.dispose();
    _selectedScroll.dispose();
    super.dispose();
  }

  late DateTime month;
  String? selected;
  bool get _fullDay => _view.expanded;
  bool _weekGrid = false;
  void _viewDay(String date) {
    _view.expanded = true;
    _pickDay(date);
  }

  bool agenda = false, busy = false;
  static const months = [
    'Январь',
    'Февраль',
    'Март',
    'Апрель',
    'Май',
    'Июнь',
    'Июль',
    'Август',
    'Сентябрь',
    'Октябрь',
    'Ноябрь',
    'Декабрь',
  ];
  List<JsonObject> get events =>
      visibleCalendarEvents(widget.store.document.data)
          .where(_visible)
          .where((e) {
            final start = eventDay(e['start']),
                end = eventDay(e['end'] ?? e['start']);
            return validCalendarDay(start) &&
                validCalendarDay(end) &&
                start.compareTo(end) <= 0;
          })
          .toList();
  bool _visible(JsonObject row) =>
      row['hidden'] != true && row['archived'] != true;
  List<JsonObject> get tasks {
    final data = widget.store.document.data;
    final accessible = {for (final p in calendarProjects(data)) p['id']};
    return (data['tasks'] as List)
        .whereType<JsonObject>()
        .where(_visible)
        .where(
          (t) =>
              t['projectId'] == null ||
              t['projectId'] == '' ||
              accessible.contains(t['projectId']),
        )
        .toList();
  }

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    month = widget.clock();
    _scheduleMidnight();
    HardwareKeyboard.instance.addHandler(_importShortcut);
    final id = widget.initialEventId;
    if (id == null) {
      selected = validCalendarDay(widget.initialDay ?? '')
          ? widget.initialDay
          : null;
      month = DateTime.tryParse(selected ?? '') ?? month;
      agenda = widget.initialAgenda;
      final today = _today;
      if (selected != null &&
          inCalendarRange(selected!, today, shiftCalendarDay(today, 6))) {
        _returnDay = widget.initialWeekReturn;
      }
      return;
    }
    final event = events.where((item) => item['id'] == id).firstOrNull;
    if (event == null) return;
    selected = eventDay(event['start']);
    month = DateTime.tryParse(selected ?? '') ?? month;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted) edit(event);
    });
  }

  String get _creationDay {
    if (selected != null) return selected!;
    final now = widget.clock();
    // A month change clears selection. Stay in the displayed month
    // instead of silently creating an event in today's calendar.
    if (month.year != now.year || month.month != now.month) {
      return isoDay(DateTime(month.year, month.month));
    }
    return isoDay(now);
  }

  void revealDrafts() {
    if (_pageScroll.hasClients) _pageScroll.jumpTo(0);
  }

  void _unavailable() {
    if (mounted) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(
          content: Text(
            'Событие, доступ или версия изменились. Откройте календарь заново.',
          ),
        ),
      );
    }
  }

  Future<void> _restore(LocalDraft item) async {
    final t = item.target;
    final original = t.kind == DraftKind.eventEdit
        ? events.where((row) => row['id'] == t.id).singleOrNull
        : null;
    if (t.kind == DraftKind.eventEdit && original == null) {
      _unavailable();
      return;
    }
    await edit(original, item);
  }

  Future<void> edit([
    JsonObject? existing,
    LocalDraft? resume,
    bool timed = false,
  ]) async {
    if (busy || _importing) return;
    final store = widget.store;
    final book = store.recovery;
    final op = EventEdit(
      store.document.data,
      existing,
      existing?['id'] ?? resume?.target.id ?? newEntityId('ev'),
      originProject: resume == null
          ? widget.tabProjectId
          : resume.target.origin,
    );
    busy = true;
    try {
      if (existing == null || existing['taskPlan'] == null) {
        if (resume == null && existing != null && book != null) {
          final pending = book.pendingEvents
              .where(
                (e) =>
                    e.target.kind == DraftKind.eventEdit &&
                    e.target.id == existing['id'],
              )
              .firstOrNull;
          if (pending != null) {
            final choice = await showVectorDialog<bool>(
              context: context,
              builder: (ctx) => VectorDialog(
                title: const Text('Правки события'),
                content: const Text(
                  'Есть незавершённые правки. Восстановить их в форме? Изменения попадут в календарь только после сохранения.',
                ),
                confirmLabel: 'Восстановить',
                cancelLabel: 'Назад',
                onConfirm: () => Navigator.pop(ctx, true),
              ),
            );
            if (!mounted || choice != true) return;
            busy = false;
            await _restore(pending);
            return;
          }
        }
        if (resume != null &&
            (!op.available(store.document.data, resume.target.project) ||
                book == null ||
                !book.resume(op, resume))) {
          _unavailable();
          return;
        }
        final result = await showVectorDialog<({JsonObject? event})>(
          context: context,
          builder: (_) => EventDialog(
            store: store,
            edit: op,
            resume: resume,
            day: _creationDay,
            timed: timed,
          ),
        );
        if (mounted && result != null) {
          if (_fullDay && existing == null && result.event != null) {
            _dayKey.currentState?.showCreated();
          }
          final day = result.event?['start'];
          if (day is String) {
            final date = eventDay(day);
            _pickDay(date, reveal: true);
          } else {
            setState(() {});
          }
        }
        return;
      }
      final result = await showVectorDialog<String>(
        context: context,
        builder: (_) => TaskBlockDialog(store: store, edit: op),
      );
      if (!mounted || result == null) return;
      if (result == 'moved') {
        final event = events.where((e) => e['id'] == op.id).firstOrNull;
        if (event == null) return;
        setState(() {
          if (existing['start'] != event['start']) agenda = false;
          _returnDay = null;
          selected = event['start'];
          month = DateTime.parse(selected!);
        });
        _rememberView();
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Text(
              'Блок перенесён · ${shortCalendarDate(selected!, _today)} · ${event["time"]}',
            ),
          ),
        );
        return;
      }
      if (result == 'task') {
        final task = readyTasks(store.document.data)
            .where(
              (t) =>
                  t['id'] == existing['taskPlan']['taskId'] &&
                  t['projectId'] == existing['projectId'],
            )
            .firstOrNull;
        if (task != null &&
            op.available(store.document.data, existing['projectId'])) {
          widget.openTask(task);
        }
      } else if (result == 'delete') {
        await op.commit(
          store,
          title: '',
          note: '',
          projectId: null,
          delete: true,
        );
        if (mounted) setState(() {});
      }
    } on FormatException catch (e) {
      if (mounted) {
        ScaffoldMessenger.of(context)
            .showSnackBar(SnackBar(content: Text(e.message)));
      }
    } finally {
      if (op.committed) {
        book?.finish(op);
      } else {
        book?.parkEvent(op);
      }
      if (mounted) setState(() => busy = false);
    }
  }

  Widget _eventLabel(JsonObject e, Color tint) {
    final interval = e['localInterval'];
    final task = e['taskPlan'] != null;
    final icon = task
        ? Icons.schedule_outlined
        : switch (eventAvailability(e)) {
            'OPAQUE' => Icons.circle,
            'TRANSPARENT' => Icons.circle_outlined,
            _ => Icons.help_outline_rounded,
          };
    final label = task && e['time'] is String
        ? '${e["time"].split("–").first}  ${e["title"]}'
        : interval is Map && interval['allDay'] == false
        ? '${interval['begin']}  ${e['title']}'
        : [e['title'], if ((e['time'] ?? '') != '') e['time']].join(' · ');
    // A project colour can be almost white or black. It is an accent, not
    // necessarily a readable foreground on the active theme's surfaces.
    final palette = context.appearance;
    final ink = palette.color(VectorColor.text1);
    final background = Color.alphaBlend(
      tint.withValues(alpha: .16),
      palette.color(VectorColor.bg1),
    );
    final a = background.computeLuminance() + .05,
        b = tint.computeLuminance() + .05;
    final foreground = palette.contrast || (a > b ? a / b : b / a) < 4.5
        ? ink
        : tint;
    return LayoutBuilder(
      builder: (_, box) => Row(
        children: [
          if (box.maxWidth >= 90) ...[
            VectorIcon(icon, size: 10, color: foreground),
            const SizedBox(width: 4),
          ],
          Expanded(
            child: Text(
              label,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: TextStyle(color: foreground, fontSize: 12),
            ),
          ),
        ],
      ),
    );
  }

  String _caption(JsonObject e) {
    final time = e['time']?.toString() ?? '';
    return [
      if (time.isNotEmpty)
        time
      else if (e['localInterval'] != null || e['icsImport'] != null)
        'Весь день',
      if (e['taskPlan'] == null) availabilityLabels[eventAvailability(e)]!,
      e['title'],
    ].join(' · ');
  }

  @override
  Widget build(BuildContext context) {
    final events = widget.tabProjectId == null
        ? this.events
        : this.events
              .where((e) => e['projectId'] == widget.tabProjectId)
              .toList();
    final tasks = widget.tabTaskProjects == null
        ? this.tasks
        : this.tasks
              .where((t) => widget.tabTaskProjects!.contains(t['projectId']))
              .toList();
    final today = _today, color = context.appearance.color;
    final anchor = _anchor(today);
    late final week = CalendarWeek(
      anchor: anchor,
      today: today,
      rolling: _returnDay != null,
      events: events,
      tasks: tasks,
    );
    final first = DateTime.utc(month.year, month.month);
    final start = DateTime.utc(first.year, first.month, 2 - first.weekday);
    final days = DateTime(month.year, month.month + 1, 0).day;
    final count = ((first.weekday - 1 + days + 6) ~/ 7) * 7;
    final singleWeek = _weekGrid && !agenda;
    final expandedDay = _fullDay && selected != null && _reveal == null;
    final visibleDays = [
      if (expandedDay)
        DateTime.parse('${selected}T00:00:00Z')
      else if (singleWeek)
        for (final date in week.days) DateTime.parse('${date}T00:00:00Z')
      else
        for (int i = 0; i < count; i++)
          DateTime.utc(start.year, start.month, start.day + i),
    ];
    final keys = visibleDays.map(isoDay).toList();
    final from = keys.first, to = keys.last;
    final byDay = <String, List<JsonObject>>{};
    for (final t in tasks) {
      if (t['due'] case final String due when inCalendarRange(due, from, to)) {
        (byDay[due] ??= []).add(t);
      }
    }
    for (final rows in byDay.values) {
      rows.sort(compareTaskDeadlines);
    }
    final eventsByDay = <String, List<JsonObject>>{};
    for (final e in events) {
      final a = eventDay(e['start']), b = eventDay(e['end'] ?? e['start']);
      if (a.compareTo(to) > 0 || b.compareTo(from) < 0) continue;
      for (final key in keys) {
        if (key.compareTo(a) >= 0 && key.compareTo(b) <= 0) {
          (eventsByDay[key] ??= []).add(e);
        }
      }
    }
    for (final rows in eventsByDay.values) {
      rows.sort(compareCalendarEvents);
    }
    final projectNames = {
      for (final p in calendarProjects(widget.store.document.data))
        p['id']: p['title']?.toString() ?? '',
    };
    String source(JsonObject item, bool event) {
      final pid = item['projectId'];
      if (pid != null && pid != '') return projectNames[pid] ?? '';
      if (event) return 'Личное событие';
      return item['list'] == 'home' ? 'Дом' : 'Личные задачи';
    }

    final conflicts = selected == null
        ? <JsonObject>{}
        : calendarConflicts(eventsByDay[selected] ?? const []);
    Widget entry(
      JsonObject item, {
      required bool event,
      String? date,
      FocusNode? focus,
    }) {
      final title = item['title']?.toString() ?? '';
      final time = item['time']?.toString() ?? '';
      final done = !event && (item['status'] == 'done' || item['done'] == true);
      final planned = event && item['taskPlan'] != null;
      final overlap = event && conflicts.contains(item);
      final clock = event && _fullDay && time.isNotEmpty
          ? RegExp(r'^([0-2]?\d:\d\d)\s*[–-]\s*([0-2]?\d:\d\d)(.*)$')
                .firstMatch(time)
          : null;
      final tint = event
          ? color(VectorColor.accent)
          : done
          ? color(VectorColor.text4)
          : item['priority'] == 'high'
          ? color(VectorColor.warn)
          : color(VectorColor.success);
      final meta = [
        if (date != null &&
            (!event ||
                eventDay(item['start']) ==
                    eventDay(item['end'] ?? item['start'])))
          shortCalendarDate(date, today),
        if (event &&
            eventDay(item['start']) != eventDay(item['end'] ?? item['start']))
          '${shortCalendarDate(eventDay(item['start']), today)} – ${shortCalendarDate(eventDay(item['end'] ?? item['start']), today)}',
        if (clock != null)
          clock[3]!.trim()
        else if (event && time.isNotEmpty)
          time,
        if (!event && !done) 'Срок задачи',
        if (event &&
            time.isEmpty &&
            (item['localInterval'] != null || item['icsImport'] != null))
          'Весь день',
        if (planned) 'Блок задачи',
        if (event &&
            !planned &&
            (!_fullDay || eventAvailability(item) != 'UNKNOWN'))
          availabilityLabels[eventAvailability(item)]!,
        if (done) 'Выполнено',
        source(item, event),
      ].where((v) => v.isNotEmpty).join(' · ');
      final row = Semantics(
        button: true,
        child: Material(
          color: overlap
              ? color(VectorColor.warn).withValues(alpha: .065)
              : Colors.transparent,
          borderRadius: BorderRadius.circular(8),
          child: InkWell(
            focusNode: focus,
            key: ValueKey(
              'calendar-entry:${event ? "event" : "task"}:${item["id"]}',
            ),
            onTap: () => event ? edit(item) : widget.openTask(item),
            borderRadius: BorderRadius.circular(8),
            child: Padding(
              padding: const EdgeInsets.symmetric(vertical: 7, horizontal: 5),
              child: Row(
                children: [
                  if (clock != null)
                    Container(
                      width: 56,
                      padding: const EdgeInsets.only(right: 8),
                      decoration: BoxDecoration(
                        border: Border(
                          right: BorderSide(
                            width: 2,
                            color: color(
                              overlap ? VectorColor.warn : VectorColor.accent,
                            ),
                          ),
                        ),
                      ),
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.end,
                        children: [
                          Text(
                            clock[1]!,
                            style: TextStyle(
                              fontSize: 13,
                              fontWeight: FontWeight.w600,
                              color: color(VectorColor.text1),
                            ),
                          ),
                          Text(
                            clock[2]!,
                            style: TextStyle(
                              fontSize: 11,
                              color: color(VectorColor.text2),
                            ),
                          ),
                        ],
                      ),
                    )
                  else
                    Container(
                      width: 28,
                      height: 28,
                      decoration: BoxDecoration(
                        color: tint.withValues(alpha: .11),
                        borderRadius: BorderRadius.circular(8),
                      ),
                      child: VectorIcon(
                        event
                            ? Icons.calendar_month_outlined
                            : done
                            ? Icons.check_circle_outline
                            : Icons.radio_button_unchecked,
                        size: 15,
                        color: tint,
                      ),
                    ),
                  const SizedBox(width: 8),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          title,
                          maxLines: 2,
                          overflow: TextOverflow.ellipsis,
                          style: TextStyle(
                            fontSize: 13,
                            fontWeight: FontWeight.w500,
                            color: color(
                              done ? VectorColor.text3 : VectorColor.text1,
                            ),
                          ),
                        ),
                        if (meta.isNotEmpty)
                          Text(
                            meta,
                            maxLines: 2,
                            overflow: TextOverflow.ellipsis,
                            style: TextStyle(
                              fontSize: 11,
                              color: color(VectorColor.text3),
                            ),
                          ),
                      ],
                    ),
                  ),
                  if (overlap)
                    Padding(
                      padding: const EdgeInsets.only(left: 4),
                      child: Tooltip(
                        message: 'Время пересекается с другой записью',
                        child:
                            _fullDay && MediaQuery.sizeOf(context).width > 380
                            ? Text(
                                'Пересечение',
                                key: ValueKey('calendar-overlap:${item["id"]}'),
                                style: TextStyle(
                                  color: color(VectorColor.warn),
                                  fontSize: 12,
                                  fontWeight: FontWeight.w600,
                                ),
                              )
                            : VectorIcon(
                                Icons.warning_amber,
                                size: 16,
                                color: color(VectorColor.warn),
                              ),
                      ),
                    ),
                ],
              ),
            ),
          ),
        ),
      );
      return event || done ? row : _deadlineMenu(item, row, button: _fullDay);
    }

    Widget box(
      String title,
      List<Widget> children, {
      Key? key,
      Widget? action,
      Widget? tools,
      String? subtitle,
    }) => Container(
      key: key,
      margin: const EdgeInsets.only(bottom: 12),
      padding: const EdgeInsets.all(14),
      decoration: context.workPanel(base: VectorColor.bg1),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          LayoutBuilder(
            builder: (ctx, bounds) {
              final inline =
                  tools != null &&
                  bounds.maxWidth >=
                      390 * MediaQuery.textScalerOf(ctx).scale(1);
              final heading = WorkspaceTitle(
                title,
                key == const ValueKey('calendar-week-tasks')
                    ? Icons.check_circle_outline
                    : Icons.calendar_month_outlined,
                small: true,
              );
              final counts = subtitle == null
                  ? null
                  : Padding(
                      padding: const EdgeInsets.only(top: 3),
                      child: Text(
                        subtitle,
                        style: TextStyle(
                          fontSize: 12,
                          color: color(VectorColor.text2),
                        ),
                      ),
                    );
              return Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                mainAxisSize: MainAxisSize.min,
                children: [
                  Row(
                    children: [
                      Expanded(
                        child: inline
                            ? Column(
                                crossAxisAlignment: CrossAxisAlignment.start,
                                children: [heading, ?counts],
                              )
                            : heading,
                      ),
                      if (inline) tools,
                      ?action,
                    ],
                  ),
                  if (!inline) ...[?counts, const SizedBox(height: 8), ?tools],
                ],
              );
            },
          ),
          ...children,
        ],
      ),
    );
    Widget empty(String title) => Padding(
      padding: const EdgeInsets.symmetric(vertical: 12, horizontal: 5),
      child: Text(
        title,
        style: TextStyle(fontSize: 12, color: color(VectorColor.text3)),
      ),
    );
    final picked = selected;
    final dayEvents = picked == null
        ? <JsonObject>[]
        : eventsByDay[picked] ?? <JsonObject>[];
    final dayTasks = picked == null
        ? <JsonObject>[]
        : byDay[picked] ?? <JsonObject>[];
    final closed = dayTasks
        .where((t) => t['status'] == 'done' || t['done'] == true)
        .length;
    Widget journal(String day) => Tooltip(
      message: 'Открыть личный дневник за ${shortCalendarDate(day, today)}',
      child: TextButton.icon(
        key: ValueKey('calendar-journal:$day'),
        style: vectorActionStyle(appearance: context.appearance),
        onPressed: () {
          if (selected != day) _pickDay(day, reveal: true);
          widget.openDiary?.call(day);
        },
        icon: VectorIcon(
          Icons.menu_book_outlined,
          size: 16,
          color: color(VectorColor.accent),
        ),
        label: const Text('Дневник'),
      ),
    );
    if (expandedDay && picked != null) {
      return _DayAgenda(
        key: _dayKey,
        date: picked,
        events: dayEvents,
        tasks: dayTasks,
        source: source,
        entry: (row, event, focus) => entry(row, event: event, focus: focus),
        choose: _viewDay,
        view: _view,
        remember: _rememberView,
        add: () => edit(null, null, true),
        close: () {
          setState(_view.reset);
          _rememberView();
        },
        tools: [
          if (widget.openDiary != null && picked.compareTo(today) <= 0)
            IconButton(
              tooltip: 'Дневник',
              onPressed: () => widget.openDiary!(picked),
              icon: const VectorIcon(Icons.menu_book_outlined, size: 17),
            ),
          Tooltip(
            message: 'Добавить событие · Ctrl+Enter',
            child: TextButton.icon(
              key: const ValueKey('agenda-create'),
              style: vectorActionStyle(appearance: context.appearance),
              icon: const VectorIcon(Icons.add, size: 16),
              label: const Text('Событие'),
              onPressed: busy || _importing
                  ? null
                  : () => edit(null, null, true),
            ),
          ),
        ],
      );
    }
    final pickedPanel = picked == null
        ? null
        : box(
            picked == today
                ? 'Сегодня, ${shortCalendarDate(picked, today)}'
                : shortCalendarDate(picked, today),
            [
              Divider(height: 12, color: color(VectorColor.stroke2)),
              if (dayEvents.isEmpty && dayTasks.isEmpty)
                empty('На этот день ничего не запланировано.'),
              if (dayEvents.isNotEmpty || dayTasks.isNotEmpty)
                ConstrainedBox(
                  constraints: BoxConstraints(
                    maxHeight: MediaQuery.sizeOf(context).width < 900
                        ? 200
                        : 310,
                  ),
                  child: Scrollbar(
                    controller: _selectedScroll,
                    thumbVisibility: true,
                    child: ListView.builder(
                      controller: _selectedScroll,
                      primary: false,
                      shrinkWrap: true,
                      itemCount: dayEvents.length + dayTasks.length,
                      itemBuilder: (_, i) => i < dayEvents.length
                          ? entry(dayEvents[i], event: true)
                          : entry(dayTasks[i - dayEvents.length], event: false),
                    ),
                  ),
                ),
            ],
            tools: Wrap(
              alignment: WrapAlignment.center,
              children: [
                if (widget.openDiary != null && picked.compareTo(today) <= 0)
                  KeyedSubtree(key: _selectedJournal, child: journal(picked)),
                IconButton(
                  key: const ValueKey('calendar-day-expand'),
                  tooltip: 'Развернуть день',
                  onPressed: () => _viewDay(picked),
                  icon: const VectorIcon(Icons.fullscreen, size: 18),
                ),
                TextButton.icon(
                  key: const ValueKey('calendar-add-selected'),
                  onPressed: busy || _importing ? null : () => edit(),
                  style: vectorActionStyle(appearance: context.appearance),
                  icon: const VectorIcon(Icons.add, size: 15),
                  label: Text(
                    widget.openDiary != null && picked.compareTo(today) <= 0
                        ? 'Событие'
                        : 'Добавить событие',
                  ),
                ),
              ],
            ),
            key: const ValueKey('calendar-selected-day'),
            subtitle:
                'События · ${dayEvents.length}    Открытые задачи · ${dayTasks.length - closed}${closed == 0 ? '' : '    Готово · $closed'}',
            action: IconButton(
              key: const ValueKey('calendar-clear-day'),
              tooltip: 'Сбросить выбор дня',
              constraints: const BoxConstraints.tightFor(width: 30, height: 30),
              padding: EdgeInsets.zero,
              icon: const VectorIcon(Icons.close, size: 15),
              onPressed: () => _pickDay(null),
            ),
          );
    // Don't repeat the day inspector in the weekly lists.
    Widget showMore(int remaining, {required bool event}) => TextButton(
      key: ValueKey(event ? 'week-more-meetings' : 'week-more-tasks'),
      style: vectorActionStyle(appearance: context.appearance),
      onPressed: () => setState(() {
        if (event) {
          _meetingLimit += 12;
        } else {
          _taskLimit += 12;
        }
      }),
      child: Text('Показать ещё · ${remaining.clamp(1, 12)}'),
    );
    final others = week.openTasks.where((t) => t['due'] != picked).toList();
    final taskPanel = others.isEmpty
        ? null
        : box(picked == null ? 'Задачи недели' : 'Другие сроки недели', [
            for (final t in others.take(_taskLimit))
              entry(t, event: false, date: t['due']),
            if (others.length > _taskLimit)
              showMore(others.length - _taskLimit, event: false),
          ], key: const ValueKey('calendar-week-tasks'));
    final meetings = week.meetings;
    final eventPanel = meetings.isEmpty
        ? null
        : box('События недели', [
            for (final e in meetings.take(_meetingLimit))
              entry(e, event: true, date: eventDay(e['start'])),
            if (meetings.length > _meetingLimit)
              showMore(meetings.length - _meetingLimit, event: true),
          ]);
    final side = Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        ?pickedPanel,
        if (!agenda && taskPanel != null) taskPanel,
        if (picked == null && eventPanel != null) eventPanel,
      ],
    );
    final laterStart = shiftCalendarDay(week.last, 1);
    final laterEnd = shiftCalendarDay(week.last, 60);
    final List<CalendarEntry> later = agenda && _more
        ? calendarEntries(
            laterStart,
            laterEnd,
            events,
            tasks,
            includeContinuations: false,
          )
        : const [];
    final entries = agenda
        ? week.entries
              .where(
                (r) =>
                    r.day != picked &&
                    (!r.event || !dayEvents.contains(r.item)),
              )
              .toList()
        : <CalendarEntry>[];
    Widget agendaRows(List<CalendarEntry> rows) => Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        for (var i = 0; i < rows.length; i++) ...[
          if (i == 0 || rows[i - 1].day != rows[i].day)
            Container(
              key: ValueKey('calendar-agenda-day:${rows[i].day}'),
              padding: const EdgeInsets.only(top: 6),
              decoration: BoxDecoration(
                border: Border(
                  bottom: BorderSide(color: color(VectorColor.stroke2)),
                ),
              ),
              child: Row(
                children: [
                  Expanded(
                    child: Align(
                      alignment: Alignment.centerLeft,
                      child: TextButton.icon(
                        key: ValueKey('agenda-select:${rows[i].day}'),
                        style: vectorActionStyle(
                          appearance: context.appearance,
                        ),
                        onPressed: () => _pickDay(rows[i].day, reveal: true),
                        icon: const VectorIcon(
                          Icons.calendar_today_outlined,
                          size: 15,
                        ),
                        label: Text(
                          shortCalendarDate(rows[i].day, today),
                          style: const TextStyle(
                            fontWeight: FontWeight.w600,
                            fontSize: 14,
                          ),
                        ),
                      ),
                    ),
                  ),
                  if (widget.openDiary != null &&
                      rows[i].day.compareTo(today) <= 0)
                    journal(rows[i].day),
                ],
              ),
            ),
          entry(rows[i].item, event: rows[i].event),
        ],
      ],
    );
    final nextDay = week.entries.isEmpty
        ? week.nextPlannedDay(events, tasks)
        : null;
    final overview = WeekOverview(
      week: week,
      today: today,
      selected: picked,
      returnDay: _returnDay,
      choose: (day) => _pickDay(day, reveal: true),
      move: (delta) =>
          _pickDay(shiftCalendarDay(anchor, delta * 7), reveal: true),
      switchRange: () => _changeRange(today),
    );
    final weeks = calendarWeeks(keys, events, maxLanes: 2);
    final projectColors = {
      for (final p in widget.store.document.data['projects'])
        p['id']: p['color'],
    };
    int laneCount(Iterable<EventSpan> spans) =>
        spans.fold(0, (n, s) => n > s.lane ? n : s.lane + 1);
    int dayLanes(int index) => laneCount(
      weeks[index ~/ 7].where(
        (s) => s.first <= index % 7 && s.last >= index % 7,
      ),
    );
    // Cap the preview, not the day index. A spanning event can leave a
    // gap in lane zero. Count visible events separately from reserved lanes.
    int taskSlots(int i) => 3 - dayLanes(i);
    int remaining(int i) {
      final iso = isoDay(visibleDays[i]);
      final shown = weeks[i ~/ 7]
          .where((s) => s.first <= i % 7 && s.last >= i % 7)
          .length;
      final n = byDay[iso]?.length ?? 0;
      return (eventsByDay[iso]?.length ?? 0) -
          shown +
          n -
          n.clamp(0, taskSlots(i));
    }

    final minWeekHeight = singleWeek
        ? 90.0
        : widget.tabMode
        ? ((MediaQuery.sizeOf(context).height - 370) / weeks.length - 6).clamp(
            46.0,
            112.0,
          )
        : ((MediaQuery.sizeOf(context).height - 368) / weeks.length - 6).clamp(
            38.0,
            112.0,
          );
    double weekHeight(int week) {
      var height = minWeekHeight;
      for (var d = 0; d < 7; d++) {
        final i = week * 7 + d;
        final tasks = byDay[isoDay(visibleDays[i])]?.length ?? 0;
        final h =
            (widget.projectMode ? 46.0 : 38.0) +
            dayLanes(i) * 27 +
            tasks.clamp(0, taskSlots(i)) * 18 +
            (remaining(i) > 0 ? 23 : 0);
        if (h > height) height = h;
      }
      return height;
    }

    bool canMove(JsonObject task) => _canMove(task);
    Widget taskLine(JsonObject task) {
      final line = _deadlineMenu(
        task,
        InkWell(
          onTap: () => widget.openTask(task),
          child: Text(
            task['title'].toString(),
            style: TextStyle(
              fontSize: 11,
              decoration: task['status'] == 'done' || task['done'] == true
                  ? TextDecoration.lineThrough
                  : null,
            ),
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
          ),
        ),
      );
      if (!widget.tabMode || !canMove(task)) {
        return Tooltip(message: task['title'].toString(), child: line);
      }
      return Tooltip(
        message: 'Изменить срок · перетащите на дату',
        child: Draggable<JsonObject>(
          data: task,
          feedback: Material(
            color: color(VectorColor.bg3),
            borderRadius: BorderRadius.circular(5),
            child: Container(
              constraints: const BoxConstraints(maxWidth: 330),
              padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
              child: Text(
                'Изменить срок · ${task["title"]}',
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: TextStyle(
                  color: color(VectorColor.accent),
                  fontSize: 13,
                ),
              ),
            ),
          ),
          child: line,
        ),
      );
    }

    Widget dayCell(int i) {
      final day = visibleDays[i], iso = isoDay(day);
      final outside = day.month != month.month;
      final ts = byDay[iso] ?? <JsonObject>[];
      final tile = Material(
        color: iso == selected
            ? context.surfaceTint(color(VectorColor.accent), amount: .18)
            : week.contains(iso)
            ? context.surfaceTint(color(VectorColor.accent), amount: .065)
            : outside
            ? color(VectorColor.bg0)
            : i % 7 >= 5
            ? color(VectorColor.bg3)
            : color(VectorColor.bg1),
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(9),
          side: BorderSide(
            width: iso == selected ? 2 : 1,
            color: iso == selected
                ? color(VectorColor.accent)
                : color(VectorColor.stroke2),
          ),
        ),
        child: InkWell(
          onTap: () => _pickDay(selected == iso ? null : iso),
          borderRadius: BorderRadius.circular(9),
          child: Padding(
            padding: EdgeInsets.all(widget.projectMode ? 9 : 5),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Align(
                  alignment: Alignment.centerLeft,
                  child: Container(
                    width: 24,
                    height: 24,
                    alignment: Alignment.center,
                    decoration: BoxDecoration(
                      color: iso == today ? color(VectorColor.accent) : null,
                      borderRadius: BorderRadius.circular(6),
                    ),
                    child: Text(
                      '${day.day}',
                      style: TextStyle(
                        fontSize: 13,
                        fontWeight: iso == today
                            ? FontWeight.w700
                            : FontWeight.w500,
                        color: color(
                          iso == today
                              ? VectorColor.onAccent
                              : outside
                              ? VectorColor.text4
                              : VectorColor.text2,
                        ),
                      ),
                    ),
                  ),
                ),
                if (dayLanes(i) > 0) SizedBox(height: dayLanes(i) * 27.0),
                for (final t in ts.take(taskSlots(i))) taskLine(t),
                if (remaining(i) > 0)
                  InkWell(
                    key: ValueKey('calendar-overflow:$iso'),
                    onTap: () => _viewDay(iso),
                    child: Tooltip(
                      message:
                          'Открыть день · событий ${eventsByDay[iso]?.length ?? 0}, сроков ${ts.length}',
                      child: Text(
                        '+${remaining(i)}',
                        strutStyle: const StrutStyle(
                          fontSize: 13,
                          height: 1.55,
                        ),
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: TextStyle(
                          fontSize: 11,
                          color: color(VectorColor.accent),
                        ),
                      ),
                    ),
                  ),
              ],
            ),
          ),
        ),
      );
      return DragTarget<JsonObject>(
        key: ValueKey('calendar-day:$iso'),
        onWillAcceptWithDetails: (d) =>
            widget.tabMode &&
            !busy &&
            tasks.contains(d.data) &&
            canMove(d.data),
        onAcceptWithDetails: (d) {
          if (widget.tabMode && tasks.contains(d.data) && canMove(d.data)) {
            _moveDue(TaskActionTarget(widget.store.document.data, d.data), iso);
          }
        },
        builder: (_, _, _) => tile,
      );
    }

    Widget compactWeek() => Column(
      children: [
        for (final day in visibleDays)
          Builder(
            builder: (_) {
              final id = isoDay(day);
              final meetings = eventsByDay[id] ?? const <JsonObject>[];
              final open = (byDay[id] ?? const <JsonObject>[])
                  .where((t) => t['status'] != 'done' && t['done'] != true)
                  .toList();
              final event = meetings.firstOrNull;
              final task = open.firstOrNull;
              return Material(
                color: id == today
                    ? context.appearance.color(VectorColor.accentSoft)
                    : Colors.transparent,
                child: InkWell(
                  key: ValueKey('calendar-day:$id'),
                  onTap: () => _viewDay(id),
                  child: Container(
                    padding: const EdgeInsets.symmetric(
                      vertical: 10,
                      horizontal: 6,
                    ),
                    decoration: BoxDecoration(
                      border: Border(
                        bottom: BorderSide(color: color(VectorColor.stroke1)),
                      ),
                    ),
                    child: Row(
                      children: [
                        SizedBox(
                          width: 65,
                          child: Text(
                            "${const ['Пн', 'Вт', 'Ср', 'Чт', 'Пт', 'Сб', 'Вс'][day.weekday - 1]} ${day.day}",
                            style: TextStyle(
                              fontWeight: FontWeight.w600,
                              color: color(
                                id == today
                                    ? VectorColor.accent
                                    : VectorColor.text1,
                              ),
                            ),
                          ),
                        ),
                        Expanded(
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              if (event != null)
                                Text(
                                  [event['time'], event['title']]
                                      .whereType<String>()
                                      .where((s) => s.isNotEmpty)
                                      .join('  '),
                                  maxLines: 2,
                                  overflow: TextOverflow.ellipsis,
                                  style: TextStyle(
                                    color: color(VectorColor.text1),
                                    fontSize: 13,
                                  ),
                                ),
                              if (task != null)
                                Text(
                                  task['title'].toString(),
                                  maxLines: 2,
                                  overflow: TextOverflow.ellipsis,
                                  style: TextStyle(
                                    color: color(VectorColor.text2),
                                    fontSize: 13,
                                  ),
                                ),
                              if (event == null && task == null)
                                Text(
                                  'Свободно',
                                  style: TextStyle(
                                    color: color(VectorColor.text3),
                                    fontSize: 13,
                                  ),
                                ),
                            ],
                          ),
                        ),
                        const SizedBox(width: 6),
                        if (meetings.length + open.length > 0)
                          Text(
                            '${meetings.length + open.length}',
                            style: TextStyle(
                              color: color(VectorColor.text2),
                              fontSize: 13,
                            ),
                          ),
                        const VectorIcon(Icons.chevron_right, size: 15),
                      ],
                    ),
                  ),
                ),
              );
            },
          ),
      ],
    );
    Widget calendar() => Column(
      children: [
        Row(
          children: [
            for (final name
                in visibleDays
                    .take(7)
                    .map(
                      (date) => const [
                        'ПН',
                        'ВТ',
                        'СР',
                        'ЧТ',
                        'ПТ',
                        'СБ',
                        'ВС',
                      ][date.weekday - 1],
                    ))
              Expanded(
                child: Padding(
                  padding: const EdgeInsets.all(10),
                  child: Text(
                    name,
                    style: TextStyle(
                      fontSize: 12,
                      fontWeight: FontWeight.w700,
                      letterSpacing: .5,
                      color: color(
                        name == 'СБ' || name == 'ВС'
                            ? VectorColor.accent
                            : VectorColor.text2,
                      ),
                    ),
                  ),
                ),
              ),
          ],
        ),
        for (var w = 0; w < weeks.length; w++) ...[
          SizedBox(
            height: weekHeight(w),
            child: Stack(
              children: [
                Positioned.fill(
                  child: Row(
                    children: [
                      for (var d = 0; d < 7; d++) ...[
                        if (d > 0) const SizedBox(width: 6),
                        Expanded(
                          child: SizedBox.expand(child: dayCell(w * 7 + d)),
                        ),
                      ],
                    ],
                  ),
                ),
                if (weeks[w].isNotEmpty)
                  Positioned(
                    left: 0,
                    right: 0,
                    top: widget.projectMode ? 34 : 28,
                    child: LayoutBuilder(
                      builder: (context, bounds) {
                        final column = (bounds.maxWidth + 6) / 7;
                        final lanes = laneCount(weeks[w]);
                        return SizedBox(
                          height: lanes * 27,
                          child: Stack(
                            children: [
                              for (final span in weeks[w])
                                Positioned(
                                  left: span.first * column,
                                  top: span.lane * 27.0,
                                  width:
                                      (span.last - span.first + 1) * column - 6,
                                  height: 23,
                                  child: Builder(
                                    builder: (context) {
                                      final hex =
                                          projectColors[span.event['projectId']]
                                              ?.toString();
                                      final rgb = hex == null
                                          ? null
                                          : int.tryParse(
                                              hex.replaceFirst('#', ''),
                                              radix: 16,
                                            );
                                      final tint = rgb != null
                                          ? Color(0xff000000 | rgb)
                                          : color(
                                              eventAvailability(span.event) ==
                                                          'OPAQUE' ||
                                                      span.event['taskPlan'] !=
                                                          null
                                                  ? VectorColor.accent
                                                  : VectorColor.text2,
                                            );
                                      final radius = BorderRadius.horizontal(
                                        left: Radius.circular(
                                          span.continuesLeft ? 0 : 6,
                                        ),
                                        right: Radius.circular(
                                          span.continuesRight ? 0 : 6,
                                        ),
                                      );
                                      final chip = Material(
                                        key:
                                            span.event['id'] == _reveal &&
                                                _reveal != null &&
                                                !span.continuesLeft
                                            ? _firstImported
                                            : null,
                                        color: tint.withValues(alpha: .16),
                                        shape: RoundedRectangleBorder(
                                          borderRadius: radius,
                                          side: BorderSide(
                                            color: tint.withValues(alpha: .45),
                                          ),
                                        ),
                                        child: InkWell(
                                          onTap: () => edit(span.event),
                                          child: Padding(
                                            padding: const EdgeInsets.symmetric(
                                              horizontal: 6,
                                            ),
                                            child: _eventLabel(
                                              span.event,
                                              tint,
                                            ),
                                          ),
                                        ),
                                      );
                                      final info = span.event['icsImport'];
                                      if (info is! Map) {
                                        return Tooltip(
                                          message: _caption(span.event),
                                          child: chip,
                                        );
                                      }
                                      return Tooltip(
                                        message:
                                            "${_caption(span.event)}\nВ файле ICS · ${info['beginLabel']} — ${info['endLabel']}${info['allDay'] == true ? ' (не включая)' : '  ${info['zone']}'}",
                                        child: chip,
                                      );
                                    },
                                  ),
                                ),
                            ],
                          ),
                        );
                      },
                    ),
                  ),
              ],
            ),
          ),
          const SizedBox(height: 6),
        ],
      ],
    );
    return LayoutBuilder(
      builder: (ctx, bounds) {
        final wide =
            !widget.tabMode &&
            bounds.maxWidth >= 870 &&
            (pickedPanel != null ||
                !agenda && (eventPanel != null || taskPanel != null));
        final pinned =
            wide && bounds.hasBoundedHeight && bounds.maxHeight > 520;
        final book = widget.store.recovery;
        final drafts = book == null
            ? const SizedBox.shrink()
            : _EventRecovery(
                book: book,
                data: widget.store.document.data,
                project: widget.tabProjectId,
                restore: _restore,
              );
        final body = Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            if (widget.tabMode) drafts,
            if (widget.projectMode) const SizedBox(height: 7),
            Wrap(
              crossAxisAlignment: WrapCrossAlignment.center,
              alignment: WrapAlignment.spaceBetween,
              children: [
                Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    IconButton(
                      tooltip: 'Предыдущий месяц',
                      constraints: widget.projectMode
                          ? const BoxConstraints.tightFor(width: 28, height: 28)
                          : null,
                      padding: widget.projectMode ? EdgeInsets.zero : null,
                      onPressed: () => _shiftMonth(-1),
                      icon: const VectorIcon(Icons.chevron_left, size: 16),
                    ),
                    Flexible(
                      child: Row(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          Flexible(
                            child: SizedBox(
                              width: widget.projectMode ? 158 : null,
                              child: Text(
                                '${months[month.month - 1]} ${month.year}',
                                textAlign: widget.projectMode
                                    ? TextAlign.center
                                    : null,
                                style: widget.projectMode
                                    ? const TextStyle(
                                        fontSize: 15,
                                        fontWeight: FontWeight.w600,
                                      )
                                    : null,
                                overflow: TextOverflow.ellipsis,
                              ),
                            ),
                          ),
                          IconButton(
                            tooltip: 'Следующий месяц',
                            constraints: widget.projectMode
                                ? const BoxConstraints.tightFor(
                                    width: 28,
                                    height: 28,
                                  )
                                : null,
                            padding: widget.projectMode
                                ? EdgeInsets.zero
                                : null,
                            onPressed: () => _shiftMonth(1),
                            icon: const VectorIcon(
                              Icons.chevron_right,
                              size: 16,
                            ),
                          ),
                        ],
                      ),
                    ),
                    if (!agenda)
                      IconButton(
                        key: const ValueKey('calendar-week-grid'),
                        tooltip: _weekGrid
                            ? 'Весь месяц'
                            : 'Только выбранная неделя',
                        isSelected: _weekGrid,
                        constraints: const BoxConstraints.tightFor(
                          width: 32,
                          height: 32,
                        ),
                        padding: EdgeInsets.zero,
                        onPressed: () => setState(() => _weekGrid = !_weekGrid),
                        icon: VectorIcon(
                          _weekGrid
                              ? Icons.calendar_month_outlined
                              : Icons.date_range_outlined,
                          size: 17,
                          color: color(
                            _weekGrid ? VectorColor.accent : VectorColor.text2,
                          ),
                        ),
                      ),
                  ],
                ),
                Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    if (widget.projectMode)
                      TextButton.icon(
                        style: TextButton.styleFrom(
                          backgroundColor: color(VectorColor.bg3),
                          foregroundColor: color(VectorColor.text1),
                          side: BorderSide(color: color(VectorColor.stroke3)),
                          shape: RoundedRectangleBorder(
                            borderRadius: BorderRadius.circular(9),
                          ),
                          minimumSize: const Size(92, 26),
                          padding: const EdgeInsets.symmetric(horizontal: 8),
                          textStyle: const TextStyle(
                            fontSize: 12.5,
                            fontWeight: FontWeight.w600,
                          ),
                        ),
                        icon: const VectorIcon(Icons.add, size: 14),
                        label: const Text("Событие"),
                        onPressed: busy ? null : () => edit(),
                      ),
                    if (widget.tabMode &&
                        (!widget.projectMode ||
                            month.month != widget.clock().month ||
                            month.year != widget.clock().year))
                      TextButton(
                        onPressed: () => _pickDay(today, goToday: true),
                        child: const Text('Сегодня'),
                      )
                    else if (!widget.tabMode) ...[
                      TextButton(
                        key: const ValueKey('calendar-today'),
                        onPressed: () => _pickDay(today, goToday: true),
                        child: const Text('Сегодня'),
                      ),
                      VectorViewToggle(
                        first: _weekGrid ? 'Неделя' : 'Месяц',
                        second: 'Список',
                        showSecond: agenda,
                        onChanged: (value) => setState(() {
                          agenda = value;
                          _reveal = null;
                          _resetLists();
                          _rememberView();
                        }),
                      ),
                    ],
                  ],
                ),
              ],
            ),
            if (!pinned) overview,
            if (nextDay != null)
              Align(
                alignment: Alignment.centerLeft,
                child: TextButton.icon(
                  key: const ValueKey('week-next-planned'),
                  onPressed: () => _pickDay(nextDay, reveal: true),
                  style: vectorActionStyle(appearance: context.appearance),
                  icon: const VectorIcon(Icons.arrow_forward, size: 15),
                  label: Text(
                    'Ближайший день с планами · ${shortCalendarDate(nextDay, today)}',
                  ),
                ),
              ),
            if (!wide && pickedPanel != null && _reveal == null) pickedPanel,
            if (widget.tabMode &&
                visibleDays.any(
                  (day) => byDay[isoDay(day)]?.any(canMove) == true,
                ))
              Padding(
                padding: const EdgeInsets.only(top: 3, bottom: 7),
                child: Row(
                  children: [
                    VectorIcon(
                      Icons.drag_indicator,
                      size: 14,
                      color: color(VectorColor.text2),
                    ),
                    const SizedBox(width: 4),
                    Flexible(
                      child: Text(
                        'Изменить срок · перетащите строку задачи на дату',
                        style: TextStyle(
                          fontSize: 12,
                          color: color(VectorColor.text2),
                        ),
                      ),
                    ),
                  ],
                ),
              )
            else if (widget.projectMode)
              const SizedBox(height: 13),
            if (!agenda)
              singleWeek && !widget.tabMode && bounds.maxWidth < 760
                  ? compactWeek()
                  : calendar()
            else ...[
              if (entries.isEmpty && nextDay == null && picked == null)
                empty('На эти семь дней ничего не запланировано.')
              else if (entries.isNotEmpty) ...[
                if (picked != null)
                  Text(
                    'Остальные события и задачи',
                    style: TextStyle(
                      fontWeight: FontWeight.w600,
                      color: color(VectorColor.text2),
                    ),
                  ),
                agendaRows(entries),
              ],
              Align(
                alignment: Alignment.centerLeft,
                child: TextButton.icon(
                  key: const ValueKey('calendar-later'),
                  style: vectorActionStyle(appearance: context.appearance),
                  icon: VectorIcon(
                    _more ? Icons.expand_less : Icons.expand_more,
                    size: 17,
                  ),
                  label: Text(
                    _more
                        ? 'Свернуть следующие 60 дней'
                        : 'Показать следующие 60 дней',
                  ),
                  onPressed: () => setState(() => _more = !_more),
                ),
              ),
              if (_more) ...[
                Text(
                  '${shortCalendarDate(laterStart, laterEnd)} — ${shortCalendarDate(laterEnd, '')}',
                ),
                if (later.isEmpty)
                  empty('Нет событий и открытых задач.')
                else
                  agendaRows(later),
              ],
            ],
            if (!wide && pickedPanel != null && _reveal != null) pickedPanel,
            if (!wide && picked == null && !agenda) ...[
              ?taskPanel,
              ?eventPanel,
            ],
          ],
        );
        if (widget.tabMode) {
          return SingleChildScrollView(
            controller: _pageScroll,
            padding: widget.projectMode
                ? EdgeInsets.zero
                : const EdgeInsets.symmetric(horizontal: 32),
            child: body,
          );
        }
        final heading = Row(
          children: [
            const Expanded(
              child: WorkspaceTitle('События', Icons.calendar_month_outlined),
            ),
            Tooltip(
              message: 'Импорт из календаря · Ctrl+Shift+I',
              child: TextButton.icon(
                style: vectorActionStyle(appearance: context.appearance),
                onPressed: busy ? null : _import,
                icon: const VectorIcon(Icons.file_download_outlined, size: 16),
                label: const Text('Импорт .ics'),
              ),
            ),
            const SizedBox(width: 8),
            TextButton.icon(
              style: vectorActionStyle(
                appearance: context.appearance,
                primary: true,
              ),
              key: const ValueKey('calendar-create-event'),
              onPressed: busy ? null : () => edit(),
              icon: const VectorIcon(Icons.add, size: 15),
              label: const Text('Событие'),
            ),
          ],
        );
        // Keep the selected-day inspector visible when the last week is
        // below the fold. Each column keeps its own scroll position.
        if (wide && bounds.hasBoundedHeight) {
          return Padding(
            padding: const EdgeInsets.all(24),
            child: Column(
              children: [
                heading,
                drafts,
                if (pinned) overview else const SizedBox(height: 12),
                Expanded(
                  child: Row(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Expanded(
                        child: SingleChildScrollView(
                          controller: _pageScroll,
                          child: body,
                        ),
                      ),
                      const SizedBox(width: 24),
                      SizedBox(
                        width: 300,
                        child: SingleChildScrollView(
                          controller: _sideScroll,
                          child: side,
                        ),
                      ),
                    ],
                  ),
                ),
              ],
            ),
          );
        }
        return SingleChildScrollView(
          controller: _pageScroll,
          padding: EdgeInsets.symmetric(
            horizontal: bounds.maxWidth < 580 ? 12 : 24,
            vertical: bounds.maxWidth < 580 || bounds.maxHeight < 700 ? 12 : 24,
          ),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              heading,
              drafts,
              SizedBox(height: bounds.maxWidth < 580 ? 4 : 12),
              if (wide) ...[body, side] else body,
            ],
          ),
        );
      },
    );
  }
}
