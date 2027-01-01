import 'dart:convert';

import '../data/calendar_zones.dart';
import '../data/vector_document.dart';
import '../data/workspace_store.dart';
import 'ics_import.dart';
import 'event_access.dart';

const availabilityLabels = {
  'OPAQUE': 'Занят',
  'TRANSPARENT': 'Свободен',
  'UNKNOWN': 'Не указано',
};

/// The file describes the source. Never change its revision on local edit.
String eventAvailability(JsonObject e) {
  final meta = e['icsImport'];
  final value = e['localTransp'] ?? (meta is Map ? meta['transp'] : null);
  return availabilityLabels.containsKey(value) ? value as String : 'UNKNOWN';
}

String _day(DateTime d) => d.toIso8601String().substring(0, 10);

/// HTML dates include the final displayed day. Do not convert a date to
/// the system zone. Unrecognised input stays invalid until the user edits it.
String eventDay(Object? raw) {
  final s = raw?.toString() ?? '';
  if (s.length == 10 && s[4] == '-' && s[7] == '-') return s;
  final old = RegExp(r'^(\d{2})\.(\d{2})\.(\d{4})$').firstMatch(s);
  return old == null ? s : '${old[3]}-${old[2]}-${old[1]}';
}

/// Calendar views may expose only accessible titles. Planning still reads
/// the complete busy intervals (with inaccessible names removed).
Iterable<JsonObject> visibleCalendarEvents(JsonObject data) {
  final ids = {for (final p in calendarProjects(data)) p['id']};
  return (data['events'] as List).whereType<JsonObject>().where(
    (e) =>
        e['projectId'] == null ||
        e['projectId'] == '' ||
        ids.contains(e['projectId']),
  );
}

/// Within a civil date, explicit all-day records precede exact instants.
/// Unconfirmed legacy times remain untimed, never interpreted as midnight.
int compareCalendarEvents(JsonObject a, JsonObject b) {
  final byDate = eventDay(a['start']).compareTo(eventDay(b['start']));
  if (byDate != 0) return byDate;
  int order(JsonObject e) {
    final interval = e['taskPlan'] ?? e['localInterval'] ?? e['icsImport'];
    if (interval is Map) {
      if (interval['allDay'] == true) return -0x7fffffffffffffff;
      final instant = DateTime.tryParse(interval['from']?.toString() ?? '');
      if (instant != null && instant.isUtc) {
        return instant.microsecondsSinceEpoch;
      }
    }
    return 0x7fffffffffffffff;
  }

  return order(a).compareTo(order(b));
}

DateTime _parseDay(String raw) {
  final result = DateTime.tryParse('${raw}T00:00:00Z');
  if (result == null ||
      result.year < 1970 ||
      result.year > 2099 ||
      _day(result) != raw) {
    throw const FormatException('Укажите корректные даты с 1970 по 2099 год.');
  }
  return result;
}

final _clock = RegExp(r'^([01]?\d|2[0-3]):([0-5]\d)$');
String? eventClock(String raw) {
  final m = _clock.firstMatch(raw.trim());
  return m == null ? null : '${m[1]!.padLeft(2, '0')}:${m[2]}';
}

typedef EventHours = ({
  String start,
  String end,
  bool allDay,
  String begin,
  String finish,
  String? zone,
});

/// The form uses inclusive last day for DATE, actual end date for timed events.
/// An exact midnight end does not occupy a lane on the following day.
JsonObject resolveHours(EventHours h) {
  final day = _parseDay(h.start), end = _parseDay(h.end);
  if (end.isBefore(day)) {
    throw const FormatException('Окончание раньше начала.');
  }
  if (h.allDay) {
    return <String, dynamic>{
      'start': h.start,
      'end': h.end,
      'time': '',
      'localInterval': <String, dynamic>{
        'allDay': true,
        'from': h.start,
        'until': _day(end.add(const Duration(days: 1))),
      },
    };
  }
  final begin = eventClock(h.begin),
      finish = eventClock(h.finish),
      zone = h.zone;
  if (begin == null || finish == null) {
    throw const FormatException('Введите начало и окончание в формате ЧЧ:ММ.');
  }
  if (zone == null || !calendarZones.containsKey(zone)) {
    throw const FormatException('Выберите часовой пояс.');
  }
  final a = DateTime.parse('${h.start}T$begin:00Z'),
      b = DateTime.parse('${h.end}T$finish:00Z');
  if (!b.isAfter(a)) {
    throw const FormatException(
      'Окончание должно быть позже начала. После полуночи выберите следующую дату.',
    );
  }
  final zones = CalendarZones();
  try {
    final from = zones.instant(a, zone), until = zones.instant(b, zone);
    if (!until.isAfter(from)) {
      throw const FormatException('Окончание должно быть позже начала.');
    }
    final last = _day(b.subtract(const Duration(seconds: 1)));
    return <String, dynamic>{
      'start': h.start,
      'end': last,
      'time': '$begin–$finish $zone',
      'localInterval': <String, dynamic>{
        'allDay': false,
        'zone': zone,
        'from': from.toIso8601String(),
        'until': until.toIso8601String(),
        'begin': begin,
        'finish': finish,
        'endDay': h.end,
      },
    };
  } finally {
    zones.close();
  }
}

// Keep the isolate closure independent of the widget tree and its controllers.
Future<({String end, String finish})> calculateEventEnd(
  EventHours hours,
  int minutes,
) => WorkspaceStore.runIsolated(() => eventEndAfter(hours, minutes));

/// A duration is elapsed time, not an addition on the wall clock. Round
/// trip the result so a repeated local hour is never silently selected.
({String end, String finish}) eventEndAfter(EventHours hours, int minutes) {
  final begin = eventClock(hours.begin);
  if (begin == null) {
    throw const FormatException('Введите время начала в формате ЧЧ:ММ.');
  }
  final zone = hours.zone;
  if (zone == null || !calendarZones.containsKey(zone)) {
    throw const FormatException('Выберите часовой пояс для расчёта окончания.');
  }
  if (minutes <= 0) {
    throw const FormatException('Укажите длительность больше нуля.');
  }
  final zones = CalendarZones();
  try {
    _parseDay(hours.start);
    final wall = DateTime.parse('${hours.start}T$begin:00Z');
    final until = zones.instant(wall, zone).add(Duration(minutes: minutes));
    final result = zones.civil(until, zone);
    _parseDay(_day(result));
    if (zones.instant(result, zone) != until) {
      throw const FormatException('Проверьте время окончания.');
    }
    return (
      end: _day(result),
      finish: result.toIso8601String().substring(11, 16),
    );
  } finally {
    zones.close();
  }
}

Future<JsonObject> resolveEventHours(EventHours h) =>
    WorkspaceStore.runIsolated(() => resolveHours(h));

/// One dialog, one operation. Keep its draft out of the workspace until
/// validation succeeds, including a second access check after zone resolution.
class EventEdit {
  EventEdit(this.data, this.original, this.id, {this.originProject})
    : space = data['activeWs'],
      revision = jsonEncode(original);

  final JsonObject data;
  final JsonObject? original;
  final String id, revision;
  final Object? space, originProject;
  bool saving = false, committed = false;

  bool available(JsonObject current, Object? target) {
    if (!identical(data, current) || data['activeWs'] != space) return false;
    if (!canEditEvent(data, original, originProject, target)) return false;
    final events = (data['events'] as List).whereType<JsonObject>();
    if (original == null) return !events.any((e) => e['id'] == id);
    return events.contains(original) &&
        jsonEncode(original) == revision &&
        (original!['id'] == null ||
            events.where((e) => e['id'] == original!['id']).length == 1);
  }

  Future<JsonObject?> commit(
    WorkspaceStore store, {
    required String title,
    required String note,
    required Object? projectId,
    String? localTransp,
    EventHours? hours,
    bool delete = false,
  }) async {
    if (saving || committed) {
      throw const FormatException('Запись уже обработана.');
    }
    saving = true;
    try {
      void check() {
        if (!available(store.document.data, delete ? null : projectId)) {
          throw const FormatException(
            'Событие, доступ или проект изменились. Откройте календарь заново.',
          );
        }
      }

      check();
      JsonObject? next;
      if (delete) {
        if (original == null) {
          throw const FormatException('Событие не найдено.');
        }
      } else {
        if (original?['taskPlan'] != null) {
          throw const FormatException('Этот интервал связан с задачей.');
        }
        if (title.trim().isEmpty) {
          throw const FormatException('Введите название события.');
        }
        if (localTransp != null &&
            !availabilityLabels.containsKey(localTransp)) {
          throw const FormatException('Проверьте занятость.');
        }
        if (hours == null && original?['icsImport'] == null) {
          throw const FormatException('Уточните даты и время.');
        }
        next = <String, dynamic>{
          ...?original,
          'id': original?['id'] ?? id,
          if (original?['title'] != title) 'title': title.trim(),
          if ((original?['note'] ?? '') != note || original == null)
            'note': note,
          if (original?['projectId'] != projectId || original == null)
            'projectId': projectId,
          'localTransp': ?localTransp,
        };
        if (localTransp != null && localTransp != original?['localTransp']) {
          next.remove('localTranspReviewed');
        }
        if (hours != null) {
          next.addAll(await resolveEventHours(hours));
          check();
        }
      }
      final events = data['events'] as List;
      final at = original == null ? events.length : events.indexOf(original);
      if (delete) {
        events.removeAt(at);
      } else if (original == null) {
        events.add(next!);
      } else {
        events[at] = next!;
      }
      try {
        await store.save();
      } catch (_) {
        if (delete) {
          events.insert(at, original);
        } else if (original == null) {
          events.remove(next);
        } else {
          events[at] = original;
        }
        throw const FormatException(
          'Не удалось записать событие. Черновик сохранён в этом окне, повторите попытку.',
        );
      }
      committed = true;
      return next;
    } finally {
      saving = false;
    }
  }
}
