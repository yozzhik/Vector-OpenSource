part of 'ics_import.dart';

/// The range refers to original slots, before exclusions and moves.
typedef IcsSeries = ({
  String uid,
  String cadence,
  String first,
  String last,
  int total,
  int excluded,
  int moved,
  bool limited,
});

class _Instance {
  _Instance(
    this.event, {
    this.slot,
    this.series,
    this.omitted,
    this.moved = false,
  });
  final _Event event;
  final String? slot, omitted;
  final IcsSeries? series;
  final bool moved;
}

const _weekdays = ['MO', 'TU', 'WE', 'TH', 'FR', 'SA', 'SU'];
const _span = 3660;

String _key(DateTime value, {required bool date, required bool utc}) {
  final s = value.toIso8601String().replaceAll('-', '').replaceAll(':', '');
  if (date) return s.substring(0, 8);
  return s.substring(0, 15) + (utc ? 'Z' : '');
}

String _shortDate(DateTime d) => _day(d).split('-').reversed.join('.');

/// Use the original local time for identity, even after moving a meeting.
/// The selected interpretation of a floating time belongs to its version.
class _SeriesClock {
  _SeriesClock(_Field first, this.zones, this.zone)
    : date = first.params['VALUE']?.toUpperCase() == 'DATE',
      utc = first.value.endsWith('Z'),
      tzid = first.params['TZID'];

  final CalendarZones zones;
  final String zone;
  final String? tzid;
  final bool date, utc;

  DateTime parse(_Field f) {
    if (f.params.keys.any((key) => key != 'VALUE' && key != 'TZID') ||
        (f.params['VALUE'] ?? 'DATE-TIME').toUpperCase() !=
            (date ? 'DATE' : 'DATE-TIME') ||
        f.params['TZID'] != tzid ||
        f.value.endsWith('Z') != utc) {
      throw const FormatException(
        'Проверьте тип времени и TZID всех дат серии',
      );
    }
    return _parseDate(f.value, date: date);
  }

  String slot(DateTime wall) => _key(wall, date: date, utc: utc);
  DateTime instant(DateTime wall) => date ? wall : zones.instant(wall, zone);

  DateTime until(String text) {
    final absolute = utc || tzid != null;
    if (absolute != text.endsWith('Z')) {
      throw FormatException(
        absolute
            ? 'Для TZID и UTC нужен UNTIL в UTC с Z'
            : 'UNTIL должен быть без пояса, как DTSTART',
      );
    }
    return _parseDate(text, date: date);
  }
}

class _Rule {
  _Rule(_Field field) {
    if (field.params.isNotEmpty) {
      throw const FormatException('Параметры RRULE не поддержаны');
    }
    for (final item in field.value.toUpperCase().split(';')) {
      final pair = item.split('=');
      if (pair.length != 2 ||
          pair.last.isEmpty ||
          parts.containsKey(pair.first)) {
        throw const FormatException('Ошибка или повтор параметра RRULE');
      }
      if (!const {
        'FREQ',
        'INTERVAL',
        'COUNT',
        'UNTIL',
        'BYDAY',
        'WKST',
      }.contains(pair.first)) {
        throw FormatException('Не поддерживается ${pair.first}');
      }
      parts[pair.first] = pair.last;
    }
    if (!weekly && parts['FREQ'] != 'DAILY') {
      throw const FormatException('Только DAILY и WEEKLY');
    }
    if (parts.containsKey('COUNT') && parts.containsKey('UNTIL')) {
      throw const FormatException('Нельзя совмещать COUNT и UNTIL');
    }
    // Reject oversized COUNT before resolving a Windows time zone.
    count = parts.containsKey('COUNT') ? number('COUNT', icsEventLimit) : null;
    if (parts.containsKey('WKST') && (!weekly || parts['WKST'] != 'MO')) {
      throw const FormatException('WKST только MO для WEEKLY');
    }
    if (!weekly && parts.containsKey('BYDAY')) {
      throw const FormatException('BYDAY только для WEEKLY');
    }
  }
  late final int? count;
  final parts = <String, String>{};
  bool get weekly => parts['FREQ'] == 'WEEKLY';
  bool get open => !parts.containsKey('COUNT') && !parts.containsKey('UNTIL');
  int number(String name, int maximum) {
    final s = parts[name]!;
    if (!RegExp(r'^\d{1,10}$').hasMatch(s) ||
        int.parse(s) < 1 ||
        int.parse(s) > maximum) {
      throw FormatException('$name от 1 до $maximum');
    }
    return int.parse(s);
  }

  ({List<DateTime> dates, String caption}) slots(
    DateTime start,
    _SeriesClock clock,
    int? limit,
  ) {
    final step = parts.containsKey('INTERVAL') ? number('INTERVAL', _span) : 1;
    final by = parts['BYDAY']?.split(',') ?? [_weekdays[start.weekday - 1]];
    if (by.length > 7 ||
        by.toSet().length != by.length ||
        !by.every(_weekdays.contains) ||
        !by.contains(_weekdays[start.weekday - 1])) {
      throw const FormatException('Проверьте BYDAY и день начала');
    }
    final days = by.map(_weekdays.indexOf).toList()..sort();
    final maxSlots = open ? limit : count;
    final raw = parts['UNTIL'];
    // RFC 5545 §3.3.10: TZID recurrences have a UTC UNTIL. A floating
    // UNTIL is compared as a civil time, even after choosing a zone.
    final last = raw == null ? null : clock.until(raw);
    final localEnd = last != null && clock.tzid != null
        ? clock.zones.civil(last, clock.zone)
        : last;
    if (last != null &&
        localEnd != null &&
        (last.isBefore(clock.tzid != null ? clock.instant(start) : start) ||
            localEnd.difference(start).inDays > _span)) {
      throw const FormatException('UNTIL вне диапазона 0–3660 дней');
    }
    if (open && (limit == null || limit < 1 || limit > icsEventLimit)) {
      throw const FormatException('Серия без конца. Укажите число первых дат.');
    }
    final slots = <DateTime>[];
    // Jump by interval. A partial first week counts only days from DTSTART.
    outer:
    for (int i = 0; ; i++) {
      for (final day in days) {
        final delta = weekly
            ? i * step * 7 + day + 1 - start.weekday
            : i * step;
        if (delta < 0) continue;
        // start holds the calendar fields, not the UTC instant.
        final wall = start.add(Duration(days: delta));
        if (localEnd != null &&
            wall.isAfter(localEnd) &&
            (clock.tzid == null || _day(wall) != _day(localEnd))) {
          break outer;
        }
        if (delta > _span || wall.year > 2099) {
          throw const FormatException(
            'Серия выходит за 3660 дней или 2099 год',
          );
        }
        // Validate even slots replaced by a detached component. Never
        // silently choose one side of a fold or normalize a missing hour.
        final instant = clock.instant(wall);
        if (last != null && clock.tzid != null && instant.isAfter(last)) {
          break outer;
        }
        if (slots.length == icsEventLimit) {
          throw const FormatException('Больше 100 дат в серии');
        }
        slots.add(wall);
        if (slots.length == maxSlots) break outer;
      }
    }
    final caption = weekly
        ? '${step == 1 ? 'Еженедельно' : 'Интервал $step нед.'} · ${days.map((d) => const ['Пн', 'Вт', 'Ср', 'Чт', 'Пт', 'Сб', 'Вс'][d]).join(', ')}'
        : step == 1
        ? 'Ежедневно'
        : 'Интервал $step дн.';
    return (dates: slots, caption: caption);
  }
}

List<_Instance> _expand(
  List<_Event> group,
  int? limit,
  CalendarZones zones,
  String? floating,
  Set<String> custom,
  bool unknownZone,
) {
  final masters = group.where((e) => !e.fields.containsKey('RECURRENCE-ID'));
  if (masters.length != 1) {
    throw const FormatException('Нужна одна основная запись на UID');
  }
  final master = masters.single;
  final rule = master.fields['RRULE'];
  if (group.any((e) => e.error != null)) {
    throw FormatException(group.firstWhere((e) => e.error != null).error!);
  }
  if (rule == null) {
    if (group.length > 1 || master.exceptions.isNotEmpty) {
      throw const FormatException('Исключения без RRULE');
    }
    return [_Instance(master)];
  }
  final first = master.fields['DTSTART'];
  if (first == null) throw const FormatException('Нет начала DTSTART');
  final parsed = _Rule(rule);
  // Reuse the single-event checks, including Windows rule availability,
  // unsupported embedded zones and the original start/end interval.
  final base = _interval(master.fields, zones, floating, custom, unknownZone);
  final clock = _SeriesClock(first, zones, base.meta['zone'] as String);
  final start = clock.parse(first);
  final end = master.fields['DTEND'];
  if (end != null) clock.parse(end);
  final result = parsed.slots(start, clock, limit);
  final slots = {for (final d in result.dates) clock.slot(d): d};
  final excluded = <String>{}, changes = <String, _Event>{};
  for (final field in master.exceptions) {
    for (final v in field.value.split(',')) {
      final k = clock.slot(clock.parse((value: v, params: field.params)));
      if (!slots.containsKey(k)) {
        throw const FormatException('EXDATE вне выбранных дат');
      }
      excluded.add(k);
    }
  }
  for (final e in group) {
    if (identical(e, master)) continue;
    final k = clock.slot(clock.parse(e.fields['RECURRENCE-ID']!));
    if (!slots.containsKey(k) ||
        excluded.contains(k) ||
        changes.containsKey(k) ||
        e.fields.containsKey('RRULE') ||
        e.exceptions.isNotEmpty) {
      throw const FormatException('Конфликт или неизвестный RECURRENCE-ID');
    }
    if (e.fields['STATUS']?.value.toUpperCase() == 'CANCELLED') {
      excluded.add(k);
    } else {
      final moved = e.fields['DTSTART'];
      if (moved == null ||
          e.title.isEmpty ||
          !(e.fields.containsKey('DTEND') ||
              e.fields.containsKey('DURATION'))) {
        throw const FormatException(
          'Для переноса нужны название, начало и окончание',
        );
      }
      clock.parse(moved);
      if (e.fields['DTEND'] case final dt?) clock.parse(dt);
      changes[k] = e;
    }
  }
  // RFC 5545 §3.8.5.3: DTEND fixes elapsed duration across the
  // series. Keep DURATION on the original event for nominal day arithmetic.
  final elapsed = Duration(seconds: base.meta['seconds'] as int);
  _Field endAt(DateTime wall) => (
    value: _key(
      clock.instant(wall).add(elapsed),
      date: clock.date,
      utc: !clock.date,
    ),
    params: clock.date ? end!.params : const <String, String>{},
  );
  final info = (
    uid: master.uid,
    cadence: result.caption,
    first: _shortDate(result.dates.first),
    last: _shortDate(result.dates.last),
    total: slots.length,
    excluded: excluded.length,
    moved: changes.length,
    limited: parsed.open,
  );
  return [
    for (final entry in slots.entries)
      _Instance(
        changes[entry.key] ??
            (_Event()
              ..fields.addAll({
                ...master.fields,
                'DTSTART': (value: entry.key, params: first.params),
                if (end != null) 'DTEND': endAt(entry.value),
              })),
        slot: entry.key,
        series: info,
        omitted: excluded.contains(entry.key) ? 'Исключено в файле' : null,
        moved: changes.containsKey(entry.key),
      ),
  ];
}
