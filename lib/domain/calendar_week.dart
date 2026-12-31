import '../data/vector_document.dart';
import 'event_time.dart';
import 'task_center.dart' show compareTaskDeadlines;

/// Calendar dates are civil labels. Never step through local time in 24-hour
/// intervals: midnight offsets may change. The event editor already converts
/// an exclusive midnight to the last occupied day in the event's own zone.
String shiftCalendarDay(String day, int delta) {
  final date = DateTime.parse('${day}T00:00:00Z');
  return DateTime.utc(
    date.year,
    date.month,
    date.day + delta,
  ).toIso8601String().substring(0, 10);
}

bool inCalendarRange(String value, String first, String last) =>
    value.compareTo(first) >= 0 && value.compareTo(last) <= 0;

bool validCalendarDay(String value) {
  if (value.length != 10) return false;
  final parsed = DateTime.tryParse('${value}T00:00:00Z');
  return parsed != null && parsed.toIso8601String().substring(0, 10) == value;
}

typedef CalendarEntry = ({String day, JsonObject item, bool event});

/// The caller supplies only visible rows from the active calendar. A span
/// counts once in the period and once on each day that it occupies.
class CalendarWeek {
  CalendarWeek({
    required String anchor,
    required String today,
    required this.rolling,
    required List<JsonObject> events,
    required List<JsonObject> tasks,
  }) {
    final monday = 1 - DateTime.parse('${anchor}T00:00:00Z').weekday;
    days = List.generate(
      7,
      (i) => shiftCalendarDay(
        rolling ? today : anchor,
        (rolling ? 0 : monday) + i,
      ),
      growable: false,
    );
    entries = calendarEntries(first, last, events, tasks);
    for (final row in entries) {
      if (row.event) {
        meetings.add(row.item);
        final end = eventDay(row.item['end'] ?? row.item['start']);
        for (final day in days) {
          if (inCalendarRange(day, row.day, end)) {
            (eventsOn[day] ??= []).add(row.item);
          }
        }
      } else {
        openTasks.add(row.item);
        (tasksOn[row.day] ??= []).add(row.item);
      }
    }
  }

  /// A sparse calendar should not require paging through empty weeks.
  String? nextPlannedDay(List<JsonObject> events, List<JsonObject> tasks) {
    String? next;
    void consider(String day) {
      if (day.compareTo(last) > 0 &&
          (next == null || day.compareTo(next!) < 0) &&
          validCalendarDay(day)) {
        next = day;
      }
    }

    for (final e in events) {
      consider(eventDay(e['start']));
    }
    for (final t in tasks) {
      if (t['status'] != 'done' && t['done'] != true && t['due'] is String) {
        consider(t['due']);
      }
    }
    return next;
  }

  final bool rolling;
  late final List<String> days;
  late final List<CalendarEntry> entries;
  final openTasks = <JsonObject>[], meetings = <JsonObject>[];
  final eventsOn = <String, List<JsonObject>>{},
      tasksOn = <String, List<JsonObject>>{};
  String get first => days.first;
  String get last => days.last;
  int load(String day) =>
      (tasksOn[day]?.length ?? 0) + (eventsOn[day]?.length ?? 0);
  bool contains(String day) => inCalendarRange(day, first, last);
}

List<CalendarEntry> calendarEntries(
  String first,
  String last,
  List<JsonObject> events,
  List<JsonObject> tasks, {
  bool includeContinuations = true,
}) {
  final rows = <CalendarEntry>[];
  for (final e in events) {
    final start = eventDay(e['start']), end = eventDay(e['end'] ?? e['start']);
    if (start.isEmpty ||
        start.compareTo(last) > 0 ||
        end.compareTo(first) < 0 ||
        end.compareTo(start) < 0 ||
        !validCalendarDay(start) ||
        !validCalendarDay(end)) {
      continue;
    }
    if (!includeContinuations && start.compareTo(first) < 0) continue;
    rows.add((
      day: start.compareTo(first) < 0 ? first : start,
      item: e,
      event: true,
    ));
  }
  for (final t in tasks) {
    if (t['status'] == 'done' || t['done'] == true) continue;
    if (t['due'] case final String day
        when inCalendarRange(day, first, last) && validCalendarDay(day)) {
      rows.add((day: day, item: t, event: false));
    }
  }
  rows.sort((a, b) {
    final dates = a.day.compareTo(b.day);
    if (dates != 0) return dates;
    if (a.event != b.event) return a.event ? -1 : 1;
    return a.event
        ? compareCalendarEvents(a.item, b.item)
        : compareTaskDeadlines(a.item, b.item);
  });
  return rows;
}
