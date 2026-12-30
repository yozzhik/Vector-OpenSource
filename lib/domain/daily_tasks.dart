import '../data/vector_document.dart';
import 'task_center.dart';

enum DailyFilter {
  all('Все'),
  late('Просрочено'),
  today('Сегодня'),
  important('Важные'),
  finished('Готово сегодня');

  const DailyFilter(this.label);
  final String label;
}

enum DailyGroup {
  late('Просрочено'),
  today('Сегодня'),
  week('На неделе'),
  later('Дальше'),
  undated('Без срока'),
  high('Высокая'),
  medium('Средняя'),
  low('Низкая'),
  normal('Без приоритета'),
  finished('Готово сегодня'),
  archive('Выполнено');

  const DailyGroup(this.label);
  final String label;
}

/// Counts refer to the current list and assignee, independent of the selected
/// shortcut. Groups contain the original tasks, never copies or row indices.
class DailyTasks {
  DailyTasks(
    Iterable<JsonObject> tasks, {
    required DateTime now,
    required bool hideDone,
    required bool byPriority,
    required DailyFilter filter,
    String? member,
  }) {
    final day = DateTime(now.year, now.month, now.day);
    _start = day.millisecondsSinceEpoch;
    _end = DateTime(now.year, now.month, now.day + 1).millisecondsSinceEpoch;
    final today = day.toIso8601String().substring(0, 10);
    final week = DateTime.utc(
      now.year,
      now.month,
      now.day + 7,
    ).toIso8601String().substring(0, 10);
    for (var i = 0; i < 7; i++) {
      final day = DateTime.utc(now.year, now.month, now.day + i);
      upcoming[day.toIso8601String().substring(0, 10)] = 0;
    }
    final buckets = <DailyGroup, List<JsonObject>>{};
    for (final task in tasks) {
      final done = task['status'] == 'done';
      if (!done) {
        openCount++;
        if (task['assignee'] case final String id) {
          openByPerson[id] = (openByPerson[id] ?? 0) + 1;
        }
      }
      if (member != null && task['assignee'] != member) continue;
      final finished = _finishedToday(task);
      final due = task['due']?.toString();
      final dated = due != null && due.isNotEmpty;
      final late = !done && dated && due.compareTo(today) < 0;
      final dueToday = !done && due == today;
      final important = !done && task['priority'] == 'high';
      if (!done && due != null && upcoming.containsKey(due)) {
        upcoming[due] = upcoming[due]! + 1;
      }
      _count(DailyFilter.all);
      if (late) _count(DailyFilter.late);
      if (dueToday) _count(DailyFilter.today);
      if (important) _count(DailyFilter.important);
      if (finished) _count(DailyFilter.finished);
      if (!switch (filter) {
        DailyFilter.all => true,
        DailyFilter.late => late,
        DailyFilter.today => dueToday,
        DailyFilter.important => important,
        DailyFilter.finished => finished,
      }) {
        continue;
      }
      final group = switch (filter) {
        DailyFilter.finished => DailyGroup.finished,
        _ when done && (hideDone || !finished) => DailyGroup.archive,
        _ when byPriority => switch (task['priority']) {
          'high' => DailyGroup.high,
          'med' => DailyGroup.medium,
          'low' => DailyGroup.low,
          _ => DailyGroup.normal,
        },
        _ when late => DailyGroup.late,
        _ when dueToday || finished => DailyGroup.today,
        _ when !dated => DailyGroup.undated,
        _ when due.compareTo(week) <= 0 => DailyGroup.week,
        _ => DailyGroup.later,
      };
      (buckets[group] ??= []).add(task);
    }
    for (final group in DailyGroup.values) {
      final rows = buckets[group];
      if (rows == null) continue;
      rows.sort(_compare);
      groups[group] = rows;
    }
  }

  late final int _start, _end;

  bool _finishedToday(JsonObject task) {
    final stamp = task['completed'];
    return task['status'] == 'done' &&
        stamp is int &&
        stamp >= _start &&
        stamp < _end;
  }

  String? completionTime(JsonObject task) {
    if (!_finishedToday(task)) return null;
    final time = DateTime.fromMillisecondsSinceEpoch(task['completed'] as int);
    return time.toIso8601String().substring(11, 16);
  }

  /// Open deadlines by local calendar date, scoped to the same person as
  /// the filter counts. Include empty days, even across a month boundary.
  final upcoming = <String, int>{};
  int openCount = 0;
  final openByPerson = <String, int>{};
  final counts = {for (final filter in DailyFilter.values) filter: 0};
  final groups = <DailyGroup, List<JsonObject>>{};
  void _count(DailyFilter filter) => counts[filter] = counts[filter]! + 1;

  static int _compare(JsonObject a, JsonObject b) {
    final done = a['status'] == 'done';
    if (done != (b['status'] == 'done')) return done ? 1 : -1;
    if (done) {
      int time(JsonObject task) =>
          task['completed'] is int ? task['completed'] as int : -1;
      final result = time(b).compareTo(time(a));
      if (result != 0) return result;
    }
    final result = compareTaskDeadlines(a, b);
    return result != 0 ? result : '${a['id']}'.compareTo('${b['id']}');
  }
}
