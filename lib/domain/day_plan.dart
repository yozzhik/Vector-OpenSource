import 'dart:convert';

import '../data/calendar_zones.dart';
import '../data/vector_document.dart';
import '../data/workspace_store.dart';
import 'ics_import.dart';
import 'event_time.dart';
import 'stage_dependencies.dart';
import 'task_center.dart';

part 'block_move.dart';

/// A plan is an independent calendar event. A deadline alone is never busy.
JsonObject? existingPlan(JsonObject data, String id) => (data['events'] as List)
    .whereType<JsonObject>()
    .where((e) => e['taskPlan'] is Map && e['taskPlan']['taskId'] == id)
    .firstOrNull;

List<JsonObject> readyTasks(JsonObject data) {
  final tasks = (data['tasks'] as List).whereType<JsonObject>();
  final projects = {for (final p in calendarProjects(data)) p['id']: p};
  final ids = <String>{}, ambiguous = <String>{};
  for (final t in tasks) {
    final id = t['id'];
    if (id is String && !ids.add(id)) ambiguous.add(id);
  }
  StageDependencies? graph;
  final result = <JsonObject>[];
  for (final t in tasks) {
    final id = t['id'], pid = t['projectId'], sid = t['stageId'];
    final p = projects[pid];
    if (id is! String ||
        id.isEmpty ||
        ambiguous.contains(id) ||
        t['title'] is! String ||
        (t['title'] as String).trim().isEmpty ||
        !const {'todo', 'doing'}.contains(t['status']) ||
        (pid == null ? t['list'] != 'personal' : p == null) ||
        effectiveOwner(t, p) != 'me') {
      continue;
    }
    if (p?['stagesOn'] == true && sid != null && sid != '' && sid != 'none') {
      if (pid is! String || sid is! String) continue;
      final ref = (projectId: pid, stageId: sid);
      graph ??= StageDependencies(data, ref);
      if (!graph.canStart(ref)) continue;
    }
    result.add(t);
  }
  return result..sort(compareTaskDeadlines);
}

String planClock(int minute) =>
    '${(minute ~/ 60).toString().padLeft(2, '0')}:${(minute % 60).toString().padLeft(2, '0')}';
typedef MinuteRange = ({int start, int end});
String planRange(MinuteRange r) => '${planClock(r.start)}–${planClock(r.end)}';

typedef DayWindow = ({
  String day,
  String zone,
  int start,
  int end,
  int minutes,
});

/// Work with half-open intervals. Round busy time outwards so seconds
/// cannot be lost when the UI proposes whole-minute starts.
class DayReview {
  DayReview._(this.window, this.origin, this.earliest, this._snapshot);
  final List<_Entry> _snapshot;
  bool _matches(List<_Entry> items) =>
      items.length == _snapshot.length &&
      items.indexed.every((pair) => _snapshot[pair.$1] == pair.$2);
  final DayWindow window;
  final DateTime origin;
  final int earliest;
  final busy = <MinuteRange>[];
  final markers = <String>{};
  final warnings = <String>{};
  final blockers = <String>{};
  int transparent = 0;
  List<MinuteRange> gaps(Set<String> avoid, {int? minimum}) {
    final needed = minimum ?? window.minutes;
    if (blockers.isNotEmpty || markers.any(avoid.contains)) return [];
    var cursor = earliest;
    final free = <MinuteRange>[];
    for (final span in busy) {
      if (span.start - cursor >= needed) {
        free.add((start: cursor, end: span.start));
      }
      if (span.end > cursor) cursor = span.end;
    }
    if (window.end - cursor >= needed) {
      free.add((start: cursor, end: window.end));
    }
    return free;
  }

  MinuteRange slot(int start) => (start: start, end: start + window.minutes);
  DateTime instant(int minute) => origin.add(Duration(minutes: minute));
}

// No document or notes are sent to the zone worker.
typedef _Entry = ({
  String day,
  String end,
  String? title,
  String? from,
  String? until,
  bool date,
  bool changed,
  String? transp,
});

List<_Entry> _entries(JsonObject data, {JsonObject? exclude}) {
  final projects = {for (final p in calendarProjects(data)) p['id']};
  final rows = <_Entry>[];
  for (final e in (data['events'] as List).whereType<JsonObject>()) {
    if (identical(e, exclude)) continue;
    final local = e['localInterval'];
    final raw = e['taskPlan'] ?? local ?? e['icsImport'];
    final m = raw is Map ? raw : null;
    final source = e['icsImport'];
    if ((source is Map && source['status'] == 'CANCELLED') ||
        e['status'] == 'CANCELLED') {
      continue;
    }
    final pid = e['projectId'];
    final isImport = source is Map && local == null;
    final time = e['time']?.toString() ?? '';
    rows.add((
      day: eventDay(e['start']),
      end: eventDay(e['end'] ?? e['start']),
      title: pid == null || projects.contains(pid)
          ? e['title']?.toString()
          : null,
      from: m?['from']?.toString(),
      until: m?['until']?.toString(),
      date: m == null ? time.isEmpty : m['allDay'] == true,
      changed:
          isImport &&
          m!.containsKey('sourceStart') &&
          (m['sourceStart'] != e['start'] ||
              m['sourceEnd'] != e['end'] ||
              m['sourceTime'] != time),
      transp: e['taskPlan'] is Map ? 'OPAQUE' : eventAvailability(e),
    ));
  }
  return rows;
}

DayReview _review(List<_Entry> entries, DayWindow w, DateTime now) {
  final day = DateTime.tryParse('${w.day}T00:00:00Z');
  if (day == null ||
      day.year < 1970 ||
      day.year > 2099 ||
      day.toIso8601String().substring(0, 10) != w.day ||
      !calendarZones.containsKey(w.zone) ||
      w.start < 0 ||
      w.end > 1440 ||
      w.start >= w.end ||
      w.minutes <= 0 ||
      w.minutes > 1440) {
    throw const FormatException('Проверьте дату, длительность и границы окна');
  }
  final zones = CalendarZones();
  late DateTime start, end;
  try {
    start = zones.instant(day.add(Duration(minutes: w.start)), w.zone);
    end = zones.instant(day.add(Duration(minutes: w.end)), w.zone);
    if (end.difference(start).inMinutes != w.end - w.start) {
      throw const FormatException(
        'В окне перевод часов. Выберите время по одну сторону перехода.',
      );
    }
  } finally {
    zones.close();
  }
  final origin = start.subtract(Duration(minutes: w.start));
  int ceil(DateTime t) =>
      (t.difference(origin).inMicroseconds / Duration.microsecondsPerMinute)
          .ceil();
  final out = DayReview._(w, origin, ceil(now).clamp(w.start, w.end), entries);
  final blocks = <MinuteRange>[];
  for (final e in entries) {
    final today = e.day.compareTo(w.day) <= 0 && e.end.compareTo(w.day) >= 0;
    final label = e.title ?? 'Событие';
    if (e.date) {
      if (!today) continue;
      if (e.changed) {
        out.blockers.add('Проверьте изменённые даты «$label».');
      } else if (e.transp == 'OPAQUE') {
        out.blockers.add('$label · занято весь день');
      } else if (e.transp == 'TRANSPARENT') {
        if (e.title != null) out.markers.add(label);
        out.warnings.add('$label, часы не указаны');
      } else {
        out.blockers.add(
          'Занятость за день неизвестна. Уточните «$label» в календаре.',
        );
      }
      continue;
    }
    final from = DateTime.tryParse(e.from ?? ''),
        until = DateTime.tryParse(e.until ?? '');
    if (e.changed ||
        from == null ||
        until == null ||
        !from.isUtc ||
        !until.isUtc ||
        until.isBefore(from)) {
      if (today ||
          (from != null &&
              until != null &&
              from.isBefore(end) &&
              until.isAfter(start))) {
        out.blockers.add(
          'У события «$label» нет проверенного интервала. Уточните время в календаре.',
        );
      }
      continue;
    }
    if (!from.isBefore(end) || !until.isAfter(start) || from == until) continue;
    if (e.transp == 'TRANSPARENT') {
      out.transparent++;
      continue;
    }
    if (e.transp != 'OPAQUE') {
      out.warnings.add(
        'Занятость неизвестна · интервал исключён. Уточните «$label» в календаре.',
      );
    }
    blocks.add((
      start: from.isBefore(start) ? w.start : from.difference(origin).inMinutes,
      end: until.isAfter(end) ? w.end : ceil(until),
    ));
  }
  blocks.sort((a, b) => a.start.compareTo(b.start));
  for (final b in blocks) {
    if (out.busy.isEmpty || out.busy.last.end < b.start) {
      out.busy.add(b);
    } else if (b.end > out.busy.last.end) {
      out.busy.last = (start: out.busy.last.start, end: b.end);
    }
  }
  return out;
}

Future<DayReview> _compute(List<_Entry> items, DayWindow w, DateTime now) =>
    WorkspaceStore.runIsolated(() => _review(items, w, now));

Future<DayReview> reviewDay(JsonObject data, DayWindow w, {DateTime? now}) =>
    _compute(_entries(data), w, now ?? DateTime.now());

/// A dialog is scoped to the original document, workspace and task.
/// Re-resolve the calendar on confirmation. Verify the input again after
/// the asynchronous Windows lookup, then insert without another await.
class DayPlanner {
  DayPlanner(this.data, this.task)
    : space = data['activeWs'],
      revision = jsonEncode(task);
  final JsonObject data, task;
  final Object? space;
  final String revision;
  bool _saving = false;
  bool available(JsonObject current) =>
      identical(current, data) &&
      current['activeWs'] == space &&
      readyTasks(current).contains(task) &&
      revision == jsonEncode(task);

  Future<JsonObject> confirm(
    WorkspaceStore store,
    DayReview preview,
    int start,
    Set<String> avoid,
    String Function() id, {
    DateTime Function()? clock,
  }) async {
    final now = clock ?? DateTime.now;
    if (_saving) throw const FormatException('Запись уже выполняется');
    _saving = true;
    try {
      final result = await DaySchedule._(data, space, preview, avoid, [
        _Placement(
          (task: task, minutes: preview.window.minutes),
          preview.slot(start),
          revision,
          id(),
        ),
      ]).confirm(store, clock: now);
      return result.single;
    } finally {
      _saving = false;
    }
  }
}

Set<String> _planned(JsonObject data) => {
  for (final event in (data['events'] as List).whereType<JsonObject>())
    if (event['taskPlan'] case {'taskId': String id}) id,
};

List<JsonObject> unplannedTasks(JsonObject data) {
  final ids = _planned(data);
  return readyTasks(data)..removeWhere((task) => ids.contains(task['id']));
}

typedef DayRequest = ({JsonObject task, int minutes});

class _Placement {
  _Placement(this.request, this.range, this.revision, this.id);
  final DayRequest request;
  final MinuteRange? range;
  final String revision, id;
}

/// One immutable proposal. Selection order is chronological. A task which
/// cannot fit consumes no time and never pushes an existing event aside.
class DaySchedule {
  static const limit = 20;
  DaySchedule._(
    this._data,
    this._space,
    this.review,
    Set<String> avoid,
    this._rows,
  ) : _avoid = Set.unmodifiable(avoid);

  factory DaySchedule.preview(
    JsonObject data,
    DayReview review,
    Set<String> avoid,
    List<DayRequest> requests,
    String Function(String taskId) id,
  ) {
    if (requests.isEmpty || requests.length > limit) {
      throw const FormatException('Выберите от 1 до 20 задач.');
    }
    final ready = unplannedTasks(data).toSet();
    final gaps = review.gaps(avoid, minimum: 1);
    var cursor = review.earliest;
    final rows = <_Placement>[];
    for (final request in requests) {
      final task = request.task;
      if (!ready.remove(task)) {
        throw const FormatException('Проверьте доступность и повторы задач.');
      }
      if (request.minutes < 1 || request.minutes > 1440) {
        throw const FormatException(
          'Укажите от 1 до 1440 минут для каждой задачи.',
        );
      }
      MinuteRange? range;
      for (final gap in gaps) {
        final start = cursor > gap.start ? cursor : gap.start;
        final end = start + request.minutes;
        if (end <= gap.end) {
          range = (start: start, end: end);
          cursor = end;
          break;
        }
      }
      rows.add(
        _Placement(
          request,
          range,
          jsonEncode(task),
          range == null ? '' : id(task['id'] as String),
        ),
      );
    }
    return DaySchedule._(data, data['activeWs'], review, avoid, rows);
  }

  final JsonObject _data;
  final Object? _space;
  final DayReview review;
  final Set<String> _avoid;
  final List<_Placement> _rows;
  bool _saving = false, _committed = false;

  Iterable<({DayRequest request, MinuteRange range})> get placed sync* {
    for (final row in _rows) {
      if (row.range case final range?) {
        yield (request: row.request, range: range);
      }
    }
  }

  Iterable<DayRequest> get skipped =>
      _rows.where((r) => r.range == null).map((r) => r.request);

  void _check(JsonObject current) {
    if (!identical(_data, current) || current['activeWs'] != _space) {
      throw const FormatException(
        'Рабочее пространство изменилось. Откройте план заново.',
      );
    }
    final ready = unplannedTasks(current).toSet();
    final ids = {
      for (final e in (current['events'] as List).whereType<JsonObject>())
        e['id'],
    };
    for (final row in _rows) {
      if (!ready.remove(row.request.task) ||
          jsonEncode(row.request.task) != row.revision) {
        throw const FormatException(
          'Задачи, доступ или планы изменились. Проверьте выбор и пересчитайте план.',
        );
      }
      if (row.range != null && (row.id.isEmpty || !ids.add(row.id))) {
        throw const FormatException('Блок уже существует. Пересчитайте план.');
      }
    }
  }

  Future<List<JsonObject>> confirm(
    WorkspaceStore store, {
    DateTime Function()? clock,
  }) async {
    if (_saving || _committed || placed.isEmpty) {
      throw const FormatException('Нет новых блоков для записи.');
    }
    _saving = true;
    final now = clock ?? DateTime.now;
    try {
      _check(store.document.data);
      final w = review.window;
      final fresh = await reviewDay(_data, w, now: now());
      _check(store.document.data);
      final current = _entries(_data);
      const conflict = FormatException(
        'Время или занятость изменились. Пересчитайте план.',
      );
      if (!review._matches(current) ||
          !fresh._matches(current) ||
          fresh.origin != review.origin) {
        throw conflict;
      }
      final gaps = fresh.gaps(_avoid, minimum: 1);
      final proposals = <JsonObject>[];
      var cursor = fresh.earliest;
      final checkedAt = now();
      for (final row in _rows) {
        final range = row.range;
        if (range == null) continue;
        final start = fresh.instant(range.start);
        if (range.start < cursor ||
            range.end - range.start != row.request.minutes ||
            start.isBefore(checkedAt) ||
            !gaps.any(
              (gap) => gap.start <= range.start && range.end <= gap.end,
            )) {
          throw conflict;
        }
        cursor = range.end;
        final task = row.request.task;
        proposals.add({
          'id': row.id,
          'projectId': task['projectId'],
          'title': task['title'],
          'note': '',
          'start': w.day,
          'end': w.day,
          'time': '${planRange(range)} ${w.zone}',
          'taskPlan': <String, dynamic>{
            'taskId': task['id'],
            'from': start.toIso8601String(),
            'until': fresh.instant(range.end).toIso8601String(),
            'zone': w.zone,
          },
        });
      }
      // Publish a single workspace snapshot. A retry uses the same event IDs.
      final events = _data['events'] as List;
      events.addAll(proposals);
      try {
        await store.save();
      } catch (_) {
        final rejected = proposals.toSet();
        events.removeWhere(rejected.contains);
        throw const FormatException(
          'Не удалось сохранить план. Повторите попытку.',
        );
      }
      _committed = true;
      return proposals;
    } finally {
      _saving = false;
    }
  }
}
