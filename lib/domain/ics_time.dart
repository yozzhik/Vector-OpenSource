part of 'ics_import.dart';

// UTC containers keep date-only and civil arithmetic independent of the OS
// default zone. A real instant is produced only by CalendarZones.instant.
DateTime _parseDate(String value, {required bool date}) {
  final format = date ? RegExp(r'^\d{8}$') : RegExp(r'^\d{8}T\d{6}Z?$');
  if (!format.hasMatch(value)) {
    throw const FormatException('Неверный формат даты');
  }
  int number(int a, int b) => int.parse(value.substring(a, b));
  final y = number(0, 4), m = number(4, 6), d = number(6, 8);
  final h = date ? 0 : number(9, 11),
      minute = date ? 0 : number(11, 13),
      s = date ? 0 : number(13, 15);
  final result = DateTime.utc(y, m, d, h, minute, s);
  if (y < 1970 ||
      y > 2099 ||
      result.day != d ||
      result.month != m ||
      h > 23 ||
      minute > 59 ||
      s > 59) {
    throw const FormatException('Некорректная дата или год вне 1970–2099');
  }
  return result;
}

String _day(DateTime d) => d.toIso8601String().substring(0, 10);
String _clock(DateTime d) =>
    d.toIso8601String().substring(11, d.second == 0 ? 16 : 19);
String _offset(DateTime wall, DateTime instant) {
  final minutes = wall.difference(instant).inMinutes;
  return 'UTC${minutes < 0 ? '−' : '+'}${(minutes.abs() ~/ 60).toString().padLeft(2, '0')}:${(minutes.abs() % 60).toString().padLeft(2, '0')}';
}

typedef _Interval = ({String start, String end, String time, JsonObject meta});
_Interval _interval(
  Map<String, _Field> fields,
  CalendarZones zones,
  String? floating,
  Set<String> custom,
  bool unknownZone,
) {
  final start = fields['DTSTART'],
      end = fields['DTEND'],
      duration = fields['DURATION'];
  if (start == null) throw const FormatException('Нет начала DTSTART');
  if (end != null && duration != null) {
    throw const FormatException('Одновременно DTEND и DURATION');
  }
  final date = start.params['VALUE']?.toUpperCase() == 'DATE';
  String zoneOf(_Field f) {
    if ((f.params['VALUE'] ?? 'DATE-TIME').toUpperCase() !=
        (date ? 'DATE' : 'DATE-TIME')) {
      throw const FormatException('Разные или неподдержанные типы дат');
    }
    final id = f.params['TZID'];
    if (id != null && (date || f.value.endsWith('Z'))) {
      throw const FormatException('Противоречивый TZID');
    }
    if (date) return '';
    if (f.value.endsWith('Z')) return 'UTC';
    if (id != null && (unknownZone || custom.contains(id))) {
      throw const FormatException('Собственный VTIMEZONE');
    }
    final zone = id ?? floating;
    if (zone == null) throw const FormatException('Выберите часовой пояс');
    if (!calendarZones.containsKey(zone)) {
      throw FormatException('Неизвестный пояс $zone');
    }
    return zone;
  }

  final zone = zoneOf(start);
  final first = _parseDate(start.value, date: date);
  final from = date ? first : zones.instant(first, zone);
  DateTime until;
  if (end != null) {
    final endZone = zoneOf(end);
    final wall = _parseDate(end.value, date: date);
    until = date ? wall : zones.instant(wall, endZone);
  } else if (duration != null) {
    final m = RegExp(
      r'^\+?P(?:(\d{1,5})W|(?:(\d{1,5})D)?(?:T(?:(\d{1,6})H)?(?:(\d{1,8})M)?(?:(\d{1,9})S)?)?)$',
    ).firstMatch(duration.value);
    if (m == null ||
        duration.value.endsWith('T') ||
        (date && duration.value.contains('T'))) {
      throw const FormatException('Неверная длительность');
    }
    int unit(int i) => int.parse(m[i] ?? '0');
    // Days/weeks are nominal. Time components are elapsed seconds.
    final days = first.add(Duration(days: unit(1) * 7 + unit(2)));
    if (days.year > 2099) {
      throw const FormatException('Слишком большая длительность');
    }
    until = (date ? days : zones.instant(days, zone)).add(
      Duration(hours: unit(3), minutes: unit(4), seconds: unit(5)),
    );
  } else {
    until = date ? first.add(const Duration(days: 1)) : from;
  }
  if ((end != null || duration != null) && !until.isAfter(from)) {
    throw const FormatException('Окончание не позже начала');
  }
  if (until.year > 2100) {
    throw const FormatException('Слишком большая длительность');
  }
  final last = date ? until : zones.civil(until, zone);
  final included = until == from
      ? first
      : date
      ? until.subtract(const Duration(days: 1))
      : zones.civil(until.subtract(const Duration(seconds: 1)), zone);
  String label(DateTime wall, DateTime utc) {
    final day = _day(wall).split('-').reversed.join('.');
    if (date) return day;
    return '$day  ${_clock(wall)}${zone == 'UTC' ? '' : '  ${_offset(wall, utc)}'}';
  }

  final delta = until.difference(from);
  final elapsed = date
      ? '${delta.inDays} дн.'
      : [
          if (delta.inHours > 0) '${delta.inHours} ч',
          if (delta.inMinutes % 60 > 0) '${delta.inMinutes % 60} мин',
          if (delta.inSeconds % 60 > 0) '${delta.inSeconds % 60} с',
          if (delta == Duration.zero) '0 мин',
        ].join(' ');
  return (
    start: _day(first),
    end: _day(included),
    time: date ? '' : '${_clock(first)} $zone',
    meta: <String, dynamic>{
      'allDay': date,
      'zone': zone,
      'from': date ? _day(first) : from.toIso8601String(),
      'until': date ? _day(until) : until.toIso8601String(),
      'seconds': delta.inSeconds,
      'beginLabel': label(first, from),
      'endLabel': label(last, until),
      'duration': elapsed,
    },
  );
}
