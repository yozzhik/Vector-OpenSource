import '../data/vector_document.dart';
import 'event_time.dart';

typedef _Interval = ({JsonObject row, DateTime from, DateTime until});

_Interval? _timed(JsonObject row) {
  final origin = row['icsImport'];
  final data = row['taskPlan'] ?? row['localInterval'] ?? origin;
  if (data is! Map ||
      data['allDay'] == true ||
      row['status'] == 'CANCELLED' ||
      origin is Map && origin['status'] == 'CANCELLED' ||
      row['taskPlan'] == null && eventAvailability(row) == 'TRANSPARENT') {
    return null;
  }
  if (identical(origin, data) &&
      data.containsKey('sourceStart') &&
      (data['sourceStart'] != row['start'] ||
          data['sourceEnd'] != row['end'] ||
          data['sourceTime'] != row['time'])) {
    return null;
  }
  final from = DateTime.tryParse(data['from']?.toString() ?? '');
  final until = DateTime.tryParse(data['until']?.toString() ?? '');
  if (from == null ||
      until == null ||
      !from.isUtc ||
      !until.isUtc ||
      !from.isBefore(until)) {
    return null;
  }
  return (row: row, from: from, until: until);
}

/// A new event has no ID yet. An edit must not conflict with its source.
JsonObject? firstCalendarConflict(
  JsonObject draft,
  Iterable<JsonObject> visible, {
  required String exclude,
}) {
  final candidate = _timed(draft);
  if (candidate == null) return null;
  for (final row in visible) {
    if (row['id'] == exclude ||
        row['hidden'] == true ||
        row['archived'] == true) {
      continue;
    }
    final other = _timed(row);
    if (other != null &&
        candidate.from.isBefore(other.until) &&
        other.from.isBefore(candidate.until)) {
      return row;
    }
  }
  return null;
}

/// Only the visible events of this civil day. Compare their actual instants.
/// Keeping the furthest end marks nested intervals in one sorted sweep.
Set<JsonObject> calendarConflicts(Iterable<JsonObject> events) {
  final timed = events.map(_timed).nonNulls.toList()
    ..sort((a, b) => a.from.compareTo(b.from));
  final result = Set<JsonObject>.identity();
  _Interval? longest;
  for (final current in timed) {
    if (longest != null && current.from.isBefore(longest.until)) {
      result.add(longest.row);
      result.add(current.row);
    }
    if (longest == null || longest.until.isBefore(current.until)) {
      longest = current;
    }
  }
  return result;
}
