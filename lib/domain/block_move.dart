part of 'day_plan.dart';

/// Only records produced by the task planner can move. A free-form time
/// string does not establish a task link, duration or time zone.
class BlockMove {
  BlockMove._(this.edit, this.task, this.original, this._from, this._until)
    : _taskRevision = jsonEncode(task);

  final EventEdit edit;
  final JsonObject task;
  final DayWindow original;
  final String _taskRevision;
  final DateTime _from, _until;
  bool _saving = false, _committed = false;

  static BlockMove? open(EventEdit edit, JsonObject task) {
    final event = edit.original;
    if (event == null ||
        event['id'] != edit.id ||
        edit.id.isEmpty ||
        event['status'] == 'CANCELLED' ||
        event['icsImport'] != null ||
        event['localInterval'] != null ||
        event['projectId'] != task['projectId']) {
      return null;
    }
    final plan = event['taskPlan'];
    if (plan is! Map || plan['taskId'] != task['id']) return null;
    final zone = plan['zone'];
    final from = DateTime.tryParse('${plan['from']}'),
        until = DateTime.tryParse('${plan['until']}');
    final day = eventDay(event['start']);
    final date = DateTime.tryParse('${day}T00:00:00Z');
    if (zone is! String ||
        !calendarZones.containsKey(zone) ||
        date == null ||
        date.year < 1970 ||
        date.year > 2099 ||
        isoDate(date) != day ||
        eventDay(event['end']) != day ||
        from == null ||
        until == null ||
        !from.isUtc ||
        !until.isUtc ||
        !until.isAfter(from) ||
        from.microsecondsSinceEpoch % Duration.microsecondsPerMinute != 0 ||
        until.microsecondsSinceEpoch % Duration.microsecondsPerMinute != 0) {
      return null;
    }
    final minutes = until.difference(from).inMinutes;
    final time = event['time']?.toString() ?? '';
    final clock = eventClock(time.split('–').first);
    if (clock == null) return null;
    final start =
        int.parse(clock.substring(0, 2)) * 60 + int.parse(clock.substring(3));
    final end = start + minutes;
    if (end > 1440 || time != '${planRange((start: start, end: end))} $zone') {
      return null;
    }
    final move = BlockMove._(
      edit,
      task,
      (day: day, zone: zone, start: start, end: end, minutes: minutes),
      from,
      until,
    );
    return move.available(edit.data) ? move : null;
  }

  static String isoDate(DateTime day) => day.toIso8601String().substring(0, 10);

  bool available(JsonObject data) =>
      edit.available(data, task['projectId']) &&
      readyTasks(data).contains(task) &&
      jsonEncode(task) == _taskRevision;

  void _check(WorkspaceStore store) {
    if (_committed || !available(store.document.data)) {
      throw const FormatException(
        'Блок, задача или доступ изменились. Откройте блок заново.',
      );
    }
  }

  Future<MovePreview> preview(
    WorkspaceStore store,
    String day,
    int start, {
    DateTime Function()? clock,
  }) async {
    _check(store);
    final target = (
      day: day,
      zone: original.zone,
      start: start,
      end: start + original.minutes,
      minutes: original.minutes,
    );
    if (start < 0 || target.end > 1440) {
      throw const FormatException(
        'Выберите время, чтобы блок закончился до конца дня.',
      );
    }
    if (target == original) {
      throw const FormatException('Выберите другое начало или дату.');
    }
    final items = _entries(edit.data, exclude: edit.original);
    final now = clock ?? DateTime.now;
    final review = await _checkWindows(
      items,
      original,
      target,
      _from,
      _until,
      now(),
    );
    _check(store);
    if (!review._matches(_entries(edit.data, exclude: edit.original))) {
      throw _stale;
    }
    return MovePreview._(this, review);
  }

  static const _stale = FormatException(
    'Календарь изменился. Проверьте новое время ещё раз.',
  );

  Future<JsonObject> confirm(
    WorkspaceStore store,
    MovePreview value, {
    DateTime Function()? clock,
  }) async {
    if (_saving ||
        _committed ||
        !identical(this, value._owner) ||
        value.problem != null) {
      throw const FormatException('Сначала проверьте доступный интервал.');
    }
    _saving = true;
    try {
      final now = clock ?? DateTime.now;
      final w = value.review.window;
      final fresh = await preview(store, w.day, w.start, clock: now);
      // Re-read after the asynchronous zone check, immediately before
      // replacing the one event. The previous array slot is kept for rollback.
      _check(store);
      final originalEvent = edit.original!;
      final current = _entries(edit.data, exclude: originalEvent);
      final begin = fresh.review.instant(w.start);
      if (!value.review._matches(current) ||
          !fresh.review._matches(current) ||
          value.review.origin != fresh.review.origin ||
          fresh.problem != null ||
          begin.isBefore(now())) {
        throw _stale;
      }
      final next = <String, dynamic>{
        ...originalEvent,
        'start': w.day,
        'end': w.day,
        'time': '${planRange((start: w.start, end: w.end))} ${w.zone}',
        'taskPlan': <String, dynamic>{
          ...originalEvent['taskPlan'] as Map,
          'from': begin.toIso8601String(),
          'until': fresh.review.instant(w.end).toIso8601String(),
        },
      };
      final events = edit.data['events'] as List;
      final index = events.indexOf(originalEvent);
      events[index] = next;
      try {
        await store.save();
      } catch (_) {
        final at = events.indexOf(next);
        if (at >= 0) events[at] = originalEvent;
        throw const FormatException(
          'Не удалось сохранить перенос. Блок остался на месте.',
        );
      }
      _committed = true;
      return next;
    } finally {
      _saving = false;
    }
  }
}

Future<DayReview> _checkWindows(
  List<_Entry> items,
  DayWindow original,
  DayWindow target,
  DateTime from,
  DateTime until,
  DateTime now,
) => WorkspaceStore.runIsolated(() {
  final source = _review([], original, now);
  if (source.instant(original.start) != from ||
      source.instant(original.end) != until) {
    throw const FormatException(
      'Исходные часы не совпадают с сохранённым интервалом.',
    );
  }
  return _review(items, target, now);
});

class MovePreview {
  MovePreview._(this._owner, this.review);
  final BlockMove _owner;
  final DayReview review;
  String? get problem {
    if (review.blockers.isNotEmpty) return review.blockers.first;
    if (review.earliest > review.window.start) {
      return 'Начало уже прошло. Выберите более позднее время.';
    }
    if (review.busy.isNotEmpty) {
      return 'Пересечение · ${planRange(review.busy.first)}. Выберите другое время.';
    }
    return null;
  }
}
