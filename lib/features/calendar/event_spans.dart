import '../../data/vector_document.dart';
import '../../domain/event_time.dart';

typedef EventSpan = ({
  JsonObject event,
  int lane,
  int first,
  int last,
  bool continuesLeft,
  bool continuesRight,
});

List<List<EventSpan>> calendarWeeks(
  List<String> days,
  List<JsonObject> events, {
  int? maxLanes,
}) {
  final weeks = List.generate(days.length ~/ 7, (_) => <EventSpan>[]);
  final ordered =
      events
          .where(
            (e) =>
                e['start'] is String &&
                eventDay(e['start']).compareTo(days.last) <= 0 &&
                eventDay(e['end'] ?? e['start']).compareTo(days.first) >= 0,
          )
          .toList()
        ..sort(compareCalendarEvents);
  final ends = <String>[];
  for (final event in ordered) {
    final start = eventDay(event['start']),
        end = eventDay(event['end'] ?? event['start']);
    var lane = ends.indexWhere((d) => d.compareTo(start) < 0);
    if (lane < 0) {
      // Hidden events remain in the day index, never inflate the grid.
      if (maxLanes != null && ends.length >= maxLanes) continue;
      lane = ends.length;
      ends.add(end);
    } else {
      ends[lane] = end;
    }
    for (var w = 0; w < weeks.length; w++) {
      final week = days.sublist(w * 7, w * 7 + 7);
      final first = week.indexWhere((d) => d.compareTo(start) >= 0);
      final last = week.lastIndexWhere((d) => d.compareTo(end) <= 0);
      if (first < 0 || last < first) continue;
      weeks[w].add((
        event: event,
        lane: lane,
        first: first,
        last: last,
        continuesLeft: start.compareTo(week.first) < 0,
        continuesRight: end.compareTo(week.last) > 0,
      ));
    }
  }
  return weeks;
}
