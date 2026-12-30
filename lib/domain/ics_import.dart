import 'dart:convert';

import 'package:path/path.dart' as p;

import '../data/calendar_zones.dart';
import '../data/local_import_file.dart';
import '../data/vector_document.dart';
import '../data/workspace_store.dart';
import 'task_source.dart';

part 'ics_time.dart';
part 'ics_series.dart';

const icsEventLimit = 100;
typedef _Field = ({String value, Map<String, String> params});

/// Folded octets can split a UTF-8 sequence. Unfold before decoding.
List<int> _unfold(List<int> bytes) {
  final out = <int>[];
  int lines = 0, column = 0;
  for (int i = 0; i < bytes.length; i++) {
    final b = bytes[i];
    if (b == 13 || b == 10) {
      if (++lines > 20000) throw const FormatException('Больше 20 000 строк');
      if (b == 13 && i + 1 < bytes.length && bytes[i + 1] == 10) i++;
      if (i + 1 < bytes.length && (bytes[i + 1] == 32 || bytes[i + 1] == 9)) {
        i++;
        continue;
      }
      out.add(10);
      column = 0;
    } else {
      if (++column > 16384) {
        throw const FormatException('Строка длиннее 16 КиБ');
      }
      out.add(b);
    }
  }
  return out;
}

String _text(String value) => value.replaceAllMapped(
  RegExp(r'\\([nN,;\\])'),
  (m) => m[1]!.toLowerCase() == 'n' ? '\n' : m[1]!,
);

class _Event {
  final fields = <String, _Field>{};
  final exceptions = <_Field>[];
  String? error;
  String get uid => fields['UID']?.value ?? '';
  String get title => _text(fields['SUMMARY']?.value ?? '').trim();
  void add(String line) {
    final colon = line.indexOf(':');
    if (colon < 1) {
      error = 'Повреждённая строка';
      return;
    }
    final head = line.substring(0, colon).split(';');
    final name = head.first.toUpperCase();
    if (name == 'RDATE' || name == 'EXRULE') {
      error = '$name не поддерживается';
      return;
    }
    // Everything else (including ATTACH, URL, ORGANIZER and ATTENDEE)
    // is inert. Only the fields below can enter the local event.
    if (!const {
      'UID',
      'DTSTART',
      'DTEND',
      'DURATION',
      'SUMMARY',
      'DESCRIPTION',
      'LOCATION',
      'STATUS',
      'TRANSP',
      'SEQUENCE',
      'DTSTAMP',
      'RRULE',
      'EXDATE',
      'RECURRENCE-ID',
    }.contains(name)) {
      return;
    }
    if (fields.containsKey(name)) {
      if (name == 'UID') throw const FormatException('Несколько UID у события');
      error = 'Повтор поля $name';
      return;
    }
    final params = <String, String>{};
    for (final part in head.skip(1)) {
      final pos = part.indexOf('=');
      if (pos <= 0) {
        error = 'Параметры $name';
        return;
      }
      final key = part.substring(0, pos).toUpperCase();
      var v = part.substring(pos + 1);
      if (v.startsWith('"') && v.endsWith('"') && v.length >= 2) {
        v = v.substring(1, v.length - 1);
      }
      if (params.containsKey(key) ||
          key == 'ENCODING' ||
          (key == 'CHARSET' && v.toUpperCase() != 'UTF-8')) {
        error = 'Не поддерживается $key';
        return;
      }
      params[key] = v;
    }
    final field = (value: line.substring(colon + 1), params: params);
    if (name == 'TRANSP' &&
        !const {'OPAQUE', 'TRANSPARENT'}.contains(field.value.toUpperCase())) {
      error = 'Неизвестное значение TRANSP';
      return;
    }
    if (name == 'EXDATE') {
      exceptions.add(field);
    } else {
      fields[name] = field;
    }
  }
}

/// One immutable file snapshot. Switching the floating zone never reads
/// the path again or resolves a link from the file.
class IcsFile {
  IcsFile._(this.name, this.source, this.size);
  final String name, source;
  final int size;
  final _events = <_Event>[];
  final _custom = <String>{};
  bool _unknownZone = false;
  String _method = '';
  int other = 0;
  bool get needsLimit => _events.any((e) {
    final field = e.fields['RRULE'];
    if (field == null) return false;
    try {
      return _Rule(field).open;
    } on FormatException {
      return false;
    }
  });
  bool get floating => _events.any(
    (e) => ['DTSTART', 'DTEND'].any((k) {
      final f = e.fields[k];
      return f != null &&
          f.value.contains('T') &&
          !f.value.endsWith('Z') &&
          !f.params.containsKey('TZID');
    }),
  );

  static IcsFile read(String path) {
    int bytes = 0;
    final text = LocalImportReader('.ics')
        .read(path, (length) => bytes = length, unfold: _unfold);
    final file = IcsFile._(
      p.basename(path),
      textRevision(p.normalize(path).toLowerCase()),
      bytes,
    );
    final stack = <String>[];
    bool started = false, hasZone = false;
    for (final line in text.split('\n')) {
      if (line.isEmpty) continue;
      final delimiter = line.indexOf(':');
      final key = delimiter < 0
          ? ''
          : line.substring(0, delimiter).toUpperCase();
      final value = line.substring(delimiter + 1);
      if (key == 'BEGIN') {
        final type = value.toUpperCase();
        if (stack.isEmpty) {
          if (started || type != 'VCALENDAR') {
            throw const FormatException('Ожидается один VCALENDAR');
          }
          started = true;
        } else if (stack.length == 1) {
          if (type == 'VEVENT') {
            if (file._events.length >= icsEventLimit) {
              throw const FormatException(
                'Больше 100 событий. Разделите файл.',
              );
            }
            file._events.add(_Event());
          } else if (type == 'VTIMEZONE') {
            hasZone = false;
          } else {
            file.other++;
          }
        } else if (stack.length > 6 ||
            type == 'VEVENT' ||
            type == 'VCALENDAR') {
          throw const FormatException('Некорректная вложенность ICS');
        }
        stack.add(type);
      } else if (key == 'END') {
        if (stack.isEmpty || stack.removeLast() != value.toUpperCase()) {
          throw const FormatException('Не совпадают BEGIN и END');
        }
        if (stack.length == 1 &&
            value.toUpperCase() == 'VTIMEZONE' &&
            !hasZone) {
          file._unknownZone = true;
        }
      } else if (stack.isEmpty) {
        throw const FormatException('Данные вне VCALENDAR');
      } else if (stack.length == 1) {
        if (key == 'METHOD') {
          if (file._method.isNotEmpty) {
            throw const FormatException('Несколько METHOD');
          }
          file._method = value.toUpperCase();
        }
        if (key == 'VERSION' && value != '2.0') {
          throw const FormatException('Требуется iCalendar 2.0');
        }
      } else if (stack.length == 2) {
        if (stack.last == 'VEVENT') file._events.last.add(line);
        if (stack.last == 'VTIMEZONE' && key == 'TZID') {
          file._custom.add(value);
          hasZone = true;
        }
      }
    }
    if (!started || stack.isNotEmpty) {
      throw const FormatException('Файл неполный');
    }
    if (file._events.isEmpty) throw const FormatException('Нет событий VEVENT');
    return file;
  }

  List<IcsRow> review(List<JsonObject> previous, {String? zone, int? limit}) {
    final groups = <String, List<_Event>>{};
    for (final e in _events) {
      if (e.uid.trim().isEmpty && e.fields.containsKey('RECURRENCE-ID')) {
        throw const FormatException(
          'Невозможно сопоставить исключение без UID',
        );
      }
      (groups[e.uid] ??= []).add(e);
    }
    final prior = <String, List<JsonObject>>{};
    final local = <String, JsonObject>{};
    for (final event in previous) {
      final meta = event['icsImport'];
      if (meta is Map && meta['uid'] is String) {
        (prior[meta['uid']] ??= []).add(event);
      }
      local['${event['start']}\u0000${event['title']}'] = event;
    }
    final zones = CalendarZones();
    try {
      final rows = <IcsRow>[];
      int total = 0;
      for (final group in groups.values) {
        final first = group.firstWhere(
          (e) => !e.fields.containsKey('RECURRENCE-ID'),
          orElse: () => group.first,
        );
        final name = first.title.isEmpty ? 'Без названия' : first.title;
        late List<_Instance> entries;
        try {
          if (_method == 'CANCEL' ||
              group.any(
                (e) =>
                    !e.fields.containsKey('RECURRENCE-ID') &&
                    e.fields['STATUS']?.value.toUpperCase() == 'CANCELLED',
              )) {
            throw const FormatException('Отменено в источнике');
          }
          entries = _expand(group, limit, zones, zone, _custom, _unknownZone);
        } on FormatException catch (ex) {
          rows.add(IcsRow(name, ex.message));
          continue;
        }
        total += entries.length;
        if (total > icsEventLimit) {
          throw const FormatException(
            'В файле больше 100 дат до исключений. Разделите файл.',
          );
        }
        final existing = prior[first.uid] ?? [];
        final series = entries.first.series;
        final batch = [
          for (final entry in entries)
            _row(entry, zones, zone, existing, local),
        ];
        if (series != null && batch.any((r) => r.values == null)) {
          rows.add(
            IcsRow(
              name,
              'Серия пропущена · ${batch.firstWhere((r) => r.values == null).status}',
            ),
          );
          continue;
        }
        rows.addAll(batch);
        if (series != null && !series.limited) {
          final known = entries.map((e) => e.slot).toSet();
          final removed = <String>{};
          for (final old in existing) {
            final meta = old['icsImport'];
            final slot = meta['slot'];
            if (meta['source'] == source &&
                slot is String &&
                !known.contains(slot) &&
                removed.add(slot)) {
              if (removed.length > icsEventLimit) {
                rows.add(
                  IcsRow(name, 'Есть и другие прежние даты. Они сохранены.'),
                );
                break;
              }
              rows.add(
                IcsRow(
                  name,
                  'Дата убрана из серии · запись сохранена',
                  prior: old,
                  slot: slot,
                  series: series,
                ),
              );
            }
          }
        }
      }
      return rows;
    } finally {
      zones.close();
    }
  }

  IcsRow _row(
    _Instance entry,
    CalendarZones zones,
    String? zone,
    List<JsonObject> previous,
    Map<String, JsonObject> local,
  ) {
    final e = entry.event;
    final fields = e.fields;
    final state = (fields['STATUS']?.value ?? '').toUpperCase();
    final title = e.title.isEmpty ? 'Без названия' : e.title;
    IcsRow skip(String why) => IcsRow(title, why);
    if (state == 'CANCELLED' || _method == 'CANCEL') {
      return skip('Отменено в источнике');
    }
    if (!const {'', 'PUBLISH', 'REQUEST'}.contains(_method)) {
      return skip('Метод $_method не поддерживается');
    }
    if (e.error != null) return skip(e.error!);
    if (e.uid.trim().isEmpty || e.uid.length > 1024) {
      return skip('Отсутствует или некорректен UID');
    }

    if (!const {'', 'CONFIRMED', 'TENTATIVE'}.contains(state)) {
      return skip('Неизвестный статус');
    }
    try {
      final when = _interval(fields, zones, zone, _custom, _unknownZone);
      final raw = fields['SEQUENCE']?.value;
      if (raw != null &&
          (!RegExp(r'^\d{1,10}$').hasMatch(raw) ||
              int.parse(raw) > 2147483647)) {
        return skip('Некорректный SEQUENCE');
      }
      final seq = int.parse(raw ?? '0');
      final stamp = fields['DTSTAMP']?.value;
      if (stamp != null) {
        if (!stamp.endsWith('Z') ||
            fields['DTSTAMP']!.params.containsKey('TZID')) {
          return skip('Некорректный DTSTAMP');
        }
        _parseDate(stamp, date: false);
      }
      final note = [
        for (final key in ['LOCATION', 'DESCRIPTION'])
          if (fields[key] != null) _text(fields[key]!.value),
      ].join('\n');
      // Only a freshly parsed VEVENT has an RFC 5545 default. An old
      // workspace cannot tell us whether the original file was transparent.
      final transp = fields['TRANSP']?.value.toUpperCase() ?? 'OPAQUE';
      String revision(String? value) => textRevision(
        jsonEncode([
          title,
          note,
          state,
          when.meta['zone'],
          when.meta['from'],
          when.meta['until'],
          ?value,
        ]),
      );
      final version = revision(transp);
      final meta = <String, dynamic>{
        'transp': transp,
        'sourceStart': when.start,
        'sourceEnd': when.end,
        'sourceTime': when.time,
        'source': source,
        'uid': e.uid,
        if (entry.slot != null) 'slot': entry.slot,
        'version': version,
        'sequence': seq,
        'stamp': stamp,
        'status': state,
        ...when.meta,
      };
      final values = <String, dynamic>{
        'title': title,
        'note': note,
        'start': when.start,
        'end': when.end,
        'time': when.time,
        'icsImport': meta,
      };
      IcsRow result(
        String status, {
        bool valid = true,
        bool auto = false,
        JsonObject? prior,
        bool updateBusy = false,
      }) => IcsRow(
        title,
        status,
        values: values,
        allowed: valid,
        selected: auto,
        prior: prior,
        updateBusy: updateBusy,
        series: entry.series,
        slot: entry.slot,
        moved: entry.moved,
      );
      final matches = previous
          .where((v) => v['icsImport']['slot'] == entry.slot)
          .toList();
      if (entry.omitted != null) {
        final old = matches
            .where((v) => v['icsImport']['source'] == source)
            .lastOrNull;
        return result(
          old == null ? entry.omitted! : 'Исключено · прежняя запись сохранена',
          valid: false,
          prior: old,
        );
      }
      JsonObject? latest;
      for (final existing in matches) {
        final old = existing['icsImport'];
        if (old['source'] != source) continue;
        if (old['version'] == version) {
          if (existing['localTransp'] != null &&
              existing['localTransp'] != transp &&
              existing['localTranspReviewed'] != version) {
            return result(
              'Занятость отличается',
              prior: existing,
              updateBusy: true,
            );
          }
          return result('Уже добавлено', valid: false, prior: existing);
        }
        final n = old['sequence'];
        final t = old['stamp'];
        if (n is int &&
            (n > seq ||
                (n == seq &&
                    stamp != null &&
                    t is String &&
                    t.compareTo(stamp) > 0))) {
          return result('Более старая версия', valid: false, prior: existing);
        }
        latest = existing;
      }
      if (matches.isNotEmpty) {
        if (latest != null) {
          final old = latest['icsImport'] as Map;
          final priorTransp = old['transp'];
          // Match the exact #78 revision too. Keep the event ID, local
          // title, notes and project. Never append a conflicting twin.
          if ((priorTransp == null ||
                  priorTransp == 'OPAQUE' ||
                  priorTransp == 'TRANSPARENT') &&
              old['version'] == revision(priorTransp) &&
              priorTransp != transp) {
            if (matches
                        .where(
                          (e) =>
                              e['icsImport']['source'] == source &&
                              e['icsImport']['version'] == old['version'],
                        )
                        .length !=
                    1 ||
                latest['id'] is! String ||
                (latest['localInterval'] == null &&
                    (latest['start'] != when.start ||
                        latest['end'] != when.end ||
                        latest['time'] != when.time))) {
              return result(
                'Проверьте время и копии в календаре',
                valid: false,
                prior: latest,
              );
            }
            return result(
              priorTransp == null
                  ? 'Уточнить занятость'
                  : 'Изменилась занятость',
              prior: latest,
              updateBusy: true,
            );
          }
        }
        return result(
          latest == null ? 'UID из другого файла' : 'Изменения',
          prior: latest ?? matches.last,
        );
      }
      if (previous.isNotEmpty) {
        final sameSource = previous.where(
          (v) => v['icsImport']['source'] == source,
        );
        if (sameSource.isEmpty) {
          return result('UID из другого файла', prior: previous.last);
        }
        final old = sameSource.last;
        if (entry.slot == null ||
            sameSource.any((v) => v['icsImport']['slot'] == null)) {
          return result('Изменился тип события', prior: old);
        }
        return result('Новая дата серии', prior: old);
      }
      final same = local['${when.start}\u0000$title'];
      if (same != null) return result('Похожее событие', prior: same);
      if (e.title.isEmpty) return result('Нет названия');
      if (state == 'TENTATIVE') return result('Предварительно');
      return result('Новое', auto: true);
    } on FormatException catch (ex) {
      return skip(ex.message);
    }
  }
}

class IcsRow {
  IcsRow(
    this.title,
    this.status, {
    this.values,
    this.allowed = false,
    bool selected = false,
    this.prior,
    this.series,
    this.slot,
    this.moved = false,
    this.updateBusy = false,
  }) : selected = selected,
       suggested = selected;
  final IcsSeries? series;
  final String? slot;
  final bool moved, updateBusy;
  final String title, status;
  final JsonObject? values, prior;
  final bool allowed, suggested;
  bool selected;
  // A decision applies only to this source, UID and original occurrence.
  bool? keepLocal;
  bool get busyConflict {
    if (!allowed || prior?['localTransp'] == null || values == null) {
      return false;
    }
    final old = prior!['icsImport'], fresh = values!['icsImport'];
    return old is Map &&
        fresh is Map &&
        old['source'] == fresh['source'] &&
        old['uid'] == fresh['uid'] &&
        old['slot'] == fresh['slot'] &&
        prior!['localTransp'] != fresh['transp'];
  }

  bool get unresolved => selected && busyConflict && keepLocal == null;
}

typedef IcsReview = ({IcsFile file, List<IcsRow> rows});
Future<IcsReview> reviewIcs(
  String path,
  List<JsonObject> previous, {
  IcsFile? snapshot,
  int? limit,
  String? zone,
}) => WorkspaceStore.runIsolated(() {
  final file = snapshot ?? IcsFile.read(path);
  return (file: file, rows: file.review(previous, zone: zone, limit: limit));
});

/// A short-lived snapshot while the user is comparing the file with the
/// calendar. There is no background importer or automatic reconciliation.
class IcsDestination {
  IcsDestination(this.data)
    : space = data['activeWs'],
      previous = [
        for (final event in (data['events'] as List).cast<JsonObject>())
          JsonObject.of(event),
      ];
  final JsonObject data;
  final Object? space;
  final List<JsonObject> previous;
  List<JsonObject> get projects => calendarProjects(data);

  bool available(JsonObject current, String? projectId) =>
      identical(data, current) &&
      data['activeWs'] == space &&
      (projectId == null || projects.any((p) => p['id'] == projectId));

  bool mayUpdate(IcsRow row) {
    if (!row.updateBusy && !row.busyConflict) return true;
    final prior = row.prior!, pid = prior['projectId'];
    return (pid == null || projects.any((p) => p['id'] == pid)) &&
        previous.where((e) => e['id'] == prior['id']).length == 1;
  }

  bool unchanged(JsonObject current, String? projectId) {
    if (!available(current, projectId)) return false;
    final events = data['events'] as List;
    return events.length == previous.length &&
        previous.asMap().entries.every((e) {
          final item = events[e.key] as JsonObject;
          return item.length == e.value.length &&
              e.value.entries.every((pair) => item[pair.key] == pair.value);
        });
  }

  ({List<JsonObject> events, void Function() rollback}) apply(
    JsonObject current,
    IcsReview review,
    String? projectId,
    String Function() id,
  ) {
    if (!unchanged(current, projectId)) throw StateError('Calendar changed');
    final selected = review.rows
        .where((row) => row.allowed && row.selected)
        .toList();
    if (selected.isEmpty || selected.length > icsEventLimit) {
      throw StateError('Invalid event selection');
    }
    final events = (data['events'] as List).cast<JsonObject>();
    final updates = <JsonObject, IcsRow>{};
    final added = <JsonObject>[];
    for (final row in selected) {
      if (row.unresolved || !mayUpdate(row)) {
        throw StateError('Review availability');
      }
      if (!row.updateBusy) {
        added.add({
          ...row.values!,
          'id': id(),
          'projectId': projectId,
          if (row.busyConflict && row.keepLocal == true) ...{
            'localTransp': row.prior!['localTransp'],
            'localTranspReviewed': row.values!['icsImport']['version'],
          },
        });
        continue;
      }
      final event = events.singleWhere((e) => e['id'] == row.prior!['id']);
      if (updates.containsKey(event)) throw StateError('Repeated revision');
      updates[event] = row;
    }
    final original = {for (final e in updates.keys) e: JsonObject.of(e)};
    final undo = appendLocalImport(data, 'events', added);
    for (final e in updates.keys) {
      final row = updates[e]!;
      final old = e['icsImport'] as JsonObject;
      final fresh = row.values!['icsImport'] as JsonObject;
      if (old['version'] != fresh['version']) {
        e['icsImport'] = {...old, ...fresh};
      }
      if (row.busyConflict) {
        if (row.keepLocal!) {
          e['localTranspReviewed'] = fresh['version'];
        } else {
          e.remove('localTransp');
          e.remove('localTranspReviewed');
        }
      }
    }
    return (
      events: [...added, ...updates.keys],
      rollback: () {
        undo();
        for (final e in original.keys) {
          for (final k in ['icsImport', 'localTransp', 'localTranspReviewed']) {
            if (original[e]!.containsKey(k)) {
              e[k] = original[e]![k];
            } else {
              e.remove(k);
            }
          }
        }
      },
    );
  }
}

List<JsonObject> calendarProjects(JsonObject data) {
  final ps = (data['projects'] as List).cast<JsonObject>();
  final ids = <String>{}, repeated = <String>{};
  for (final p in ps) {
    final id = p['id'];
    if (id is String && !ids.add(id)) repeated.add(id);
  }
  return [
    for (final p in ps)
      if (p['id'] is String &&
          p['id'] != '' &&
          !repeated.contains(p['id']) &&
          p['hidden'] != true &&
          p['archived'] != true &&
          p['members'] is List &&
          (p['members'] as List).contains('me'))
        p,
  ];
}
