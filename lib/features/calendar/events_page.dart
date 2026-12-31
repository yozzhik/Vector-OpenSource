import 'package:flutter/services.dart';

import '../../domain/day_plan.dart';
import '../../domain/ics_import.dart' show calendarProjects;
import '../../domain/task_center.dart' show compareTaskDeadlines;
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

class EventsPage extends StatefulWidget {
  const EventsPage({
    super.key,
    required this.store,
    this.openDiary,
    this.initialEventId,
    this.initialDay,
    this.initialAgenda = false,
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
  final void Function(String?, bool)? onViewChanged;
  final Set<String>? tabTaskProjects;
  final bool tabMode, projectMode;
  final int revision;
  final ValueChanged<JsonObject> openTask;
  @override
  State<EventsPage> createState() => EventsPageState();
}

class EventsPageState extends State<EventsPage> {
  final _firstImported = GlobalKey();
  final _pageScroll = ScrollController();
  final _sideScroll = ScrollController();

  void _rememberView() => widget.onViewChanged?.call(selected, agenda);

  void showDay(String iso) {
    final date = DateTime.tryParse(iso);
    if (date == null || isoDay(date) != iso) return;
    month = DateTime(date.year, date.month);
    agenda = false;
    _pickDay(iso, reveal: true);
  }

  final _selectedScroll = ScrollController();

  void _pickDay(String? day, {bool goToday = false, bool reveal = false}) {
    setState(() {
      _reveal = null;
      selected = day;
      if (goToday) {
        month = DateTime.now();
        agenda = false;
      }
    });
    _rememberView();
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted || selected != day) return;
      if (_sideScroll.hasClients) _sideScroll.jumpTo(0);
      if (_selectedScroll.hasClients) _selectedScroll.jumpTo(0);
      if (day != null &&
          !widget.tabMode &&
          (reveal || (context.size?.width ?? 1000) < 870) &&
          _pageScroll.hasClients) {
        _pageScroll.jumpTo(0);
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
    HardwareKeyboard.instance.removeHandler(_importShortcut);
    _sideScroll.dispose();
    _pageScroll.dispose();
    _selectedScroll.dispose();
    super.dispose();
  }

  DateTime month = DateTime.now();
  String? selected;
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
      visibleCalendarEvents(widget.store.document.data).toList();
  List<JsonObject> get tasks {
    final data = widget.store.document.data;
    final accessible = {for (final p in calendarProjects(data)) p['id']};
    return (data['tasks'] as List)
        .whereType<JsonObject>()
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
    HardwareKeyboard.instance.addHandler(_importShortcut);
    final id = widget.initialEventId;
    if (id == null) {
      selected = widget.initialDay;
      month = DateTime.tryParse(selected ?? '') ?? month;
      agenda = widget.initialAgenda;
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
    final now = DateTime.now();
    // A month change clears selection. Stay in the displayed month
    // instead of silently creating an event in today's calendar.
    if (!agenda && (month.year != now.year || month.month != now.month)) {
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

  Future<void> edit([JsonObject? existing, LocalDraft? resume]) async {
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
          ),
        );
        if (mounted && result != null) {
          final day = result.event?['start'];
          if (day is String) {
            final date = eventDay(day);
            if (!agenda || resume != null) {
              showDay(date);
            } else {
              setState(() {
                selected = date;
                month = DateTime.tryParse(date) ?? month;
              });
              _rememberView();
            }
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
          selected = event['start'];
          month = DateTime.parse(selected!);
        });
        _rememberView();
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Text(
              'Блок перенесён · ${shortCalendarDate(selected!, isoDay(DateTime.now()))} · ${event["time"]}',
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
    return Row(
      children: [
        Icon(icon, size: 10, color: tint),
        const SizedBox(width: 4),
        Expanded(
          child: Text(
            label,
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: TextStyle(color: tint, fontSize: 12),
          ),
        ),
      ],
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
    final today = isoDay(DateTime.now()), color = context.appearance.color;
    final first = DateTime(month.year, month.month);
    final start = DateTime(first.year, first.month, 2 - first.weekday);
    final days = DateTime(month.year, month.month + 1, 0).day;
    final count = ((first.weekday - 1 + days + 6) ~/ 7) * 7;
    final byDay = <String, List<JsonObject>>{};
    for (final t in tasks) {
      if (t['due'] case final String due) (byDay[due] ??= []).add(t);
    }
    for (final rows in byDay.values) {
      rows.sort(compareTaskDeadlines);
    }
    final eventsByDay = <String, List<JsonObject>>{};
    final visibleDays = [
      for (int i = 0; i < count; i++)
        DateTime(start.year, start.month, start.day + i),
    ];
    final from = isoDay(visibleDays.first), to = isoDay(visibleDays.last);
    for (final e in events) {
      final a = eventDay(e['start']), b = eventDay(e['end'] ?? e['start']);
      if (a.compareTo(to) > 0 || b.compareTo(from) < 0) continue;
      for (final day in visibleDays) {
        final key = isoDay(day);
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

    Widget entry(JsonObject item, {required bool event, String? date}) {
      final title = item['title']?.toString() ?? '';
      final time = item['time']?.toString() ?? '';
      final done = !event && item['status'] == 'done';
      final planned = event && item['taskPlan'] != null;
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
        if (event && time.isNotEmpty) time,
        if (event &&
            time.isEmpty &&
            (item['localInterval'] != null || item['icsImport'] != null))
          'Весь день',
        if (planned) 'Блок задачи',
        if (event && !planned) availabilityLabels[eventAvailability(item)]!,
        if (done) 'Выполнено',
        source(item, event),
      ].where((v) => v.isNotEmpty).join(' · ');
      return Semantics(
        button: true,
        child: Material(
          color: Colors.transparent,
          child: InkWell(
            onTap: () => event ? edit(item) : widget.openTask(item),
            borderRadius: BorderRadius.circular(8),
            child: Padding(
              padding: const EdgeInsets.symmetric(vertical: 7, horizontal: 5),
              child: Row(
                children: [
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
                ],
              ),
            ),
          ),
        ),
      );
    }

    Widget box(
      String title,
      List<Widget> children, {
      Key? key,
      Widget? action,
      String? subtitle,
    }) => Container(
      key: key,
      margin: const EdgeInsets.only(bottom: 12),
      padding: const EdgeInsets.all(14),
      decoration: context.workPanel(base: VectorColor.bg1),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Row(
            children: [
              Expanded(
                child: WorkspaceTitle(
                  title,
                  title == 'Дела на неделю'
                      ? Icons.check_circle_outline
                      : Icons.calendar_month_outlined,
                  small: true,
                ),
              ),
              ?action,
            ],
          ),
          if (subtitle != null)
            Padding(
              padding: const EdgeInsets.only(top: 3),
              child: Text(
                subtitle,
                style: TextStyle(fontSize: 12, color: color(VectorColor.text3)),
              ),
            ),
          const SizedBox(height: 8),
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
    final upcoming =
        events
            .where(
              (e) => eventDay(e['end'] ?? e['start']).compareTo(today) >= 0,
            )
            .toList()
          ..sort(compareCalendarEvents);
    final nowForWeek = DateTime.now();
    final week = isoDay(
      DateTime(nowForWeek.year, nowForWeek.month, nowForWeek.day + 7),
    );
    final soon =
        tasks
            .where(
              (t) =>
                  t['status'] != 'done' &&
                  t['due'] != null &&
                  t['due'].toString().compareTo(today) >= 0 &&
                  t['due'].toString().compareTo(week) <= 0,
            )
            .toList()
          ..sort(compareTaskDeadlines);
    final picked = selected;
    final dayEvents = picked == null
        ? <JsonObject>[]
        : eventsByDay[picked] ?? <JsonObject>[];
    final dayTasks = picked == null
        ? <JsonObject>[]
        : byDay[picked] ?? <JsonObject>[];
    Widget journal(String day) => Tooltip(
      message: 'Открыть личный дневник за ${shortCalendarDate(day, today)}',
      child: TextButton.icon(
        key: ValueKey('calendar-journal:$day'),
        style: vectorActionStyle(appearance: context.appearance),
        onPressed: () => widget.openDiary?.call(day),
        icon: VectorIcon(
          Icons.menu_book_outlined,
          size: 16,
          color: color(VectorColor.accent),
        ),
        label: const Text('Дневник'),
      ),
    );
    final pickedPanel = picked == null
        ? null
        : box(
            picked == today
                ? 'Сегодня, ${shortCalendarDate(picked, today)}'
                : shortCalendarDate(picked, today),
            [
              Wrap(
                alignment: WrapAlignment.center,
                children: [
                  if (widget.openDiary != null && picked.compareTo(today) <= 0)
                    journal(picked),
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
                    child: SingleChildScrollView(
                      controller: _selectedScroll,
                      primary: false,
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.stretch,
                        children: [
                          for (final e in dayEvents) entry(e, event: true),
                          for (final t in dayTasks) entry(t, event: false),
                        ],
                      ),
                    ),
                  ),
                ),
            ],
            key: const ValueKey('calendar-selected-day'),
            subtitle:
                'События: ${dayEvents.length}  ·  Задачи: ${dayTasks.length}',
            action: IconButton(
              key: const ValueKey('calendar-clear-day'),
              tooltip: 'Сбросить выбор дня',
              constraints: const BoxConstraints.tightFor(width: 30, height: 30),
              padding: EdgeInsets.zero,
              icon: const VectorIcon(Icons.close, size: 15),
              onPressed: () => _pickDay(null),
            ),
          );
    final upcomingPanel = box('Ближайшие события', [
      if (upcoming.isEmpty) empty('Событий пока нет.'),
      for (final e in upcoming.take(12))
        entry(e, event: true, date: eventDay(e['start'])),
      if (upcoming.length > 12)
        empty('Ещё ${upcoming.length - 12} · в календаре'),
    ], subtitle: 'Сегодня и дальше');
    final weekPanel = box(
      'Дела на неделю',
      [
        if (soon.isEmpty) empty('Нет открытых задач со сроком.'),
        for (final t in soon.take(12))
          entry(t, event: false, date: t['due'].toString()),
        if (soon.length > 12)
          empty('Ещё ${soon.length - 12} · откройте список'),
      ],
      key: const ValueKey('calendar-week-tasks'),
      subtitle:
          '${shortCalendarDate(today, today)} – ${shortCalendarDate(week, today)}  ·  ${soon.length}',
    );
    final side = Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [pickedPanel ?? upcomingPanel, weekPanel],
    );
    final now = DateTime.now();
    final agendaFrom = isoDay(DateTime(now.year, now.month, now.day - 7)),
        agendaTo = isoDay(DateTime(now.year, now.month, now.day + 60));
    final entries = agenda
        ? [
            for (final e in events)
              if (eventDay(e['start']).compareTo(agendaTo) <= 0 &&
                  eventDay(e['end'] ?? e['start']).compareTo(agendaFrom) >= 0)
                (day: eventDay(e['start']), item: e, event: true),
            for (final t in tasks)
              if (t['status'] != 'done' &&
                  t['due'] != null &&
                  t['due'].toString().compareTo(agendaFrom) >= 0 &&
                  t['due'].toString().compareTo(agendaTo) <= 0)
                (day: t['due'].toString(), item: t, event: false),
          ]
        : <({String day, JsonObject item, bool event})>[];
    entries.sort((a, b) {
      final dates = a.day.compareTo(b.day);
      if (dates != 0) return dates;
      if (a.event != b.event) return a.event ? -1 : 1;
      return a.event
          ? compareCalendarEvents(a.item, b.item)
          : compareTaskDeadlines(a.item, b.item);
    });
    final weeks = calendarWeeks(visibleDays.map(isoDay).toList(), events);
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
    // Reserve room for the shell, the calendar controls and the confirmation.
    // Busy weeks still grow to fit all event lanes and the existing task rows.
    final minWeekHeight = widget.tabMode
        ? 112.0
        : ((MediaQuery.sizeOf(context).height - 248) / weeks.length - 6).clamp(
            66.0,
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
            tasks.clamp(0, 3) * 18 +
            (tasks > 3 ? 16 : 0);
        if (h > height) height = h;
      }
      return height;
    }

    Widget taskLine(JsonObject task) {
      final line = InkWell(
        onTap: () => widget.openTask(task),
        child: Text(
          task['title'].toString(),
          maxLines: 1,
          overflow: TextOverflow.ellipsis,
          style: const TextStyle(fontSize: 11),
        ),
      );
      if (!widget.tabMode) return line;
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
            : iso == today && selected == null
            ? Color.alphaBlend(
                color(VectorColor.accentSoft),
                color(VectorColor.bg2),
              )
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
                for (final t in ts.take(3)) taskLine(t),
                if (ts.length > 3)
                  InkWell(
                    key: ValueKey('calendar-overflow:$iso'),
                    onTap: () => _pickDay(iso),
                    child: Tooltip(
                      message: 'Все задачи дня: ${ts.length}',
                      child: Text(
                        '+${ts.length - 3} ещё',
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
            widget.tabMode && !busy && tasks.contains(d.data),
        onAcceptWithDetails: (d) async {
          if (!widget.tabMode || busy || !this.tasks.contains(d.data)) return;
          final t = d.data, old = t['due'];
          setState(() => t['due'] = iso);
          try {
            await widget.store.save();
          } catch (e) {
            t['due'] = old;
            if (mounted) {
              setState(() {});
              ScaffoldMessenger.of(this.context).showSnackBar(
                SnackBar(content: Text('Не удалось изменить срок: $e')),
              );
            }
          }
        },
        builder: (_, _, _) => tile,
      );
    }

    Widget calendar() => Column(
      children: [
        Row(
          children: [
            for (final name in ['ПН', 'ВТ', 'СР', 'ЧТ', 'ПТ', 'СБ', 'ВС'])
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
                        final lanes =
                            weeks[w].fold(
                              0,
                              (n, s) => n > s.lane ? n : s.lane,
                            ) +
                            1;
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
        final wide = bounds.maxWidth >= 870;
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
            Row(
              children: [
                IconButton(
                  tooltip: 'Предыдущий месяц',
                  constraints: widget.projectMode
                      ? const BoxConstraints.tightFor(width: 28, height: 28)
                      : null,
                  padding: widget.projectMode ? EdgeInsets.zero : null,
                  onPressed: () => setState(() {
                    month = DateTime(month.year, month.month - 1);
                    _reveal = null;
                    selected = null;
                    agenda = false;
                    _rememberView();
                  }),
                  icon: const VectorIcon(Icons.chevron_left, size: 16),
                ),
                Expanded(
                  child: Row(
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
                        padding: widget.projectMode ? EdgeInsets.zero : null,
                        onPressed: () => setState(() {
                          month = DateTime(month.year, month.month + 1);
                          _reveal = null;
                          selected = null;
                          agenda = false;
                          _rememberView();
                        }),
                        icon: const VectorIcon(Icons.chevron_right, size: 16),
                      ),
                    ],
                  ),
                ),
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
                        month.month != DateTime.now().month ||
                        month.year != DateTime.now().year))
                  TextButton(
                    onPressed: () => setState(() {
                      month = DateTime.now();
                      selected = null;
                    }),
                    child: const Text('Сегодня'),
                  )
                else if (!widget.tabMode) ...[
                  TextButton(
                    key: const ValueKey('calendar-today'),
                    onPressed: () => _pickDay(today, goToday: true),
                    child: const Text('Сегодня'),
                  ),
                  VectorViewToggle(
                    first: 'Месяц',
                    second: 'Список',
                    showSecond: agenda,
                    onChanged: (value) => setState(() {
                      agenda = value;
                      if (value) {
                        selected = null;
                        _reveal = null;
                      }
                      _rememberView();
                    }),
                  ),
                ],
              ],
            ),
            if (widget.tabMode && byDay.isNotEmpty)
              Padding(
                padding: const EdgeInsets.only(top: 3, bottom: 7),
                child: Row(
                  children: [
                    Icon(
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
            if (((!wide && !widget.tabMode) ||
                    (widget.tabMode && !widget.projectMode)) &&
                pickedPanel != null &&
                _reveal == null)
              pickedPanel,
            if (!agenda)
              calendar()
            else if (entries.isEmpty)
              const Center(child: Text('Нет запланированных событий и дел'))
            else
              for (var i = 0; i < entries.length; i++) ...[
                if (i == 0 || entries[i - 1].day != entries[i].day)
                  Container(
                    key: ValueKey('calendar-agenda-day:${entries[i].day}'),
                    padding: const EdgeInsets.fromLTRB(6, 14, 6, 5),
                    child: Row(
                      children: [
                        Expanded(
                          child: Text(
                            shortCalendarDate(entries[i].day, today),
                            style: TextStyle(
                              fontSize: 15,
                              fontWeight: FontWeight.w600,
                              color: color(VectorColor.text2),
                            ),
                          ),
                        ),
                        if (widget.openDiary != null &&
                            entries[i].day.compareTo(today) <= 0)
                          journal(entries[i].day),
                      ],
                    ),
                  ),
                entry(entries[i].item, event: entries[i].event),
              ],
          ],
        );
        if (widget.tabMode) {
          return SingleChildScrollView(
            padding: widget.projectMode
                ? EdgeInsets.zero
                : const EdgeInsets.symmetric(horizontal: 32),
            child: widget.projectMode
                ? Column(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [body, if (picked != null) side],
                  )
                : body,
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
                const SizedBox(height: 12),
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
          padding: const EdgeInsets.all(24),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              heading,
              drafts,
              const SizedBox(height: 12),
              if (wide) ...[
                body,
                side,
              ] else ...[
                body,
                const SizedBox(height: 12),
                if (pickedPanel == null) upcomingPanel,
                if (pickedPanel != null && _reveal != null) pickedPanel,
                weekPanel,
              ],
            ],
          ),
        );
      },
    );
  }
}
