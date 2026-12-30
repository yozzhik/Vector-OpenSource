import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:vector/core/save_change.dart';
import 'package:vector/data/vector_document.dart';
import 'package:vector/data/workspace_store.dart';
import 'package:vector/domain/ics_import.dart';
import 'package:vector/features/calendar/events_page.dart';
import 'package:vector/features/calendar/event_spans.dart';
import 'package:vector/features/projects/projects.dart';
import 'package:vector/features/projects/remove_project.dart';

class _Store extends Fake implements WorkspaceStore {
  @override
  final document = VectorDocument.decode('{"projects":[],"tasks":[]}');
  final events = StreamController<void>.broadcast();
  @override
  Stream<void> get changes => events.stream;
  int saves = 0;
  @override
  Future<void> save() async {
    saves++;
    if (saves == 1) throw const FileSystemException('Ошибка');
    events.add(null);
  }
}

void main() {
  late Directory root;
  late File input;
  String id() => newEntityId('ev');
  String calendar(List<String> rows, {String header = ''}) => [
    'BEGIN:VCALENDAR',
    'VERSION:2.0',
    header,
    for (final (i, body) in rows.indexed) ...[
      'BEGIN:VEVENT',
      'UID:id$i',
      'SUMMARY:Сбор студии',
      body,
      'END:VEVENT',
    ],
    'END:VCALENDAR',
    '',
  ].join('\n').replaceAll('\n', '\r\n');
  IcsFile prepare(List<String> events, {String header = ''}) {
    input.writeAsStringSync(calendar(events, header: header));
    return IcsFile.read(input.path);
  }

  setUp(() {
    root = Directory.systemTemp.createTempSync('vector_ics_');
    input = File.fromUri(root.uri.resolve('план.ics'));
  });
  tearDown(() => root.deleteSync(recursive: true));
  const utc = 'DTSTART:20270131T233000Z\nDTEND:20270201T000000Z';
  const date = 'DTSTART;VALUE=DATE:20261231\nDTEND;VALUE=DATE:20270103';
  const floating = 'DTSTART:20270104T120000\nDURATION:PT1H30M';
  test(
    'Exclusive ends, same summary distinct UID, no duration and leap month',
    () {
      final rows = prepare([
        date,
        utc,
        'DTSTART;VALUE=DATE:20240229',
        'DTSTART:20270101T120000Z',
        'DTSTART:20230229T030000Z',
      ]).review([]);
      expect(rows.where((r) => r.selected), hasLength(4));
      expect(rows.last.allowed, false);
      final days = rows.first.values!;
      expect(days['end'], '2027-01-02');
      expect(days['icsImport']['until'], '2027-01-03');
      expect(days['icsImport']['seconds'], 259200);
      expect(
        calendarWeeks(
          [
            '2026-12-28',
            '2026-12-29',
            '2026-12-30',
            '2026-12-31',
            '2027-01-01',
            '2027-01-02',
            '2027-01-03',
          ],
          [days],
        ).single.single.last,
        5,
      );
      expect(rows[1].values!['end'], '2027-01-31');
      expect(rows[1].values!['icsImport']['seconds'], 1800);
      expect(rows[2].values!['end'], '2024-02-29');
      expect(rows[3].values!['icsImport']['seconds'], 0);
    },
  );
  test(
    'DST gaps and folds rejected, nominal days and elapsed hours differ',
    () {
      final rows = prepare([
        'DTSTART;TZID=Europe/Berlin:20260329T013000\nDTEND;TZID=Europe/Berlin:20260329T033000',
        'DTSTART;TZID=Europe/Berlin:20260329T023000',
        'DTSTART;TZID=Europe/Berlin:20261025T023000',
        'DTSTART;TZID=America/New_York:20260307T120000\nDURATION:P1D',
        'DTSTART;TZID=America/New_York:20260307T120000\nDURATION:PT24H',
        'DTSTART;TZID="Europe/Moscow":20260101T003000\nDTEND:20251231T230000Z',
        'DTSTART;TZID=Europe/London:20261025T003000\nDTEND;TZID=Europe/London:20261025T023000',
      ]).review([]);
      expect(rows[0].values!['icsImport']['seconds'], 3600);
      expect(rows[1].status, contains('Несуществующее'));
      expect(rows[2].status, contains('Неоднозначное'));
      expect(rows[3].values!['icsImport']['seconds'], 23 * 3600);
      expect(rows[4].values!['icsImport']['seconds'], 24 * 3600);
      expect(rows[5].values!['icsImport']['from'], '2025-12-31T21:30:00.000Z');
      expect(rows[6].values!['icsImport']['seconds'], 3 * 3600);
    },
    skip: !Platform.isWindows,
  );

  test('Floating needs explicit zone. Overrides, recurrence, cancellation and invalid records stay excluded', () {
    final doc = prepare([
      floating,
      'DTSTART;TZID=Europe/Moscow:20270104T120000',
      'DTSTART;TZID=Unknown:20270104T120000',
      for (final key in ['EXDATE', 'RRULE', 'RDATE', 'RECURRENCE-ID', 'EXRULE'])
        '$utc\n$key:20270101',
      '$utc\nSTATUS:CANCELLED',
      '$utc\nSEQUENCE:-1',
      '$utc\nDTSTAMP:20261010T010000',
      '$utc\nDTEND:20270130T000000Z',
      'DTSTART:20261231T230000Z\nDURATION:-PT1H',
    ], header: 'BEGIN:VTIMEZONE\nTZID:Europe/Moscow\nEND:VTIMEZONE');
    expect(doc.floating, true);
    expect(doc.review([]).every((r) => !r.allowed), true);
    final rows = doc.review([], zone: 'UTC');
    expect(
      rows.where((r) => r.allowed).single.values!['icsImport']['seconds'],
      5400,
    );
    expect(rows[1].status, contains('VTIMEZONE'));
    expect(
      prepare([utc], header: 'METHOD:CANCEL').review([]).single.allowed,
      false,
    );
    expect(
      prepare([utc], header: 'METHOD:REPLY').review([]).single.allowed,
      false,
    );
  });

  test('Byte-level folding, Cyrillic, escapes, no remote fields or alarms', () {
    final text = calendar([
      '$utc\nLOCATION:Точка\\, дом 1\nDESCRIPTION:Речь\\nСтро\n ка\nURL:https://example.invalid\nATTACH:file:///outside\nBEGIN:VALARM\nACTION:EMAIL\nTRIGGER:-PT15M\nEND:VALARM',
    ]);
    final bytes = utf8.encode(text).toList();
    bytes.insertAll(bytes.indexOf(0xd0) + 1, [13, 10, 9]);
    input.writeAsBytesSync(bytes);
    final event = IcsFile.read(input.path).review([]).single.values!;
    expect(event['title'], 'Сбор студии');
    expect(event['note'], 'Точка, дом 1\nРечь\nСтрока');
    expect(
      jsonEncode(event),
      isNot(matches(RegExp('invalid|outside|EMAIL|TRIGGER|план.ics'))),
    );
  });

  test('Bounded input and duplicate UID fail closed', () {
    expect(() => prepare(List.filled(101, utc)), throwsFormatException);
    expect(
      () => prepare(['$utc\nDESCRIPTION:${'a' * 17000}']),
      throwsFormatException,
    );
    for (final bad in [
      'a' * 1048577,
      'bad\x00data',
      'BEGIN:VCALENDAR\nBEGIN:VEVENT',
    ]) {
      input.writeAsStringSync(bad);
      expect(() => IcsFile.read(input.path), throwsFormatException);
    }
    input.writeAsStringSync(
      calendar([utc, date]).replaceFirst('UID:id1', 'UID:id0'),
    );
    expect(IcsFile.read(input.path).review([]).every((r) => !r.allowed), true);
  });
  test(
    'Atomic retry and replay, local edits, review versions and project removal',
    () async {
      final dir = Directory.fromUri(root.uri.resolve('data/'));
      var store = await WorkspaceStore.open(dir);
      try {
        final data = store.document.data;
        final project = createProject(
          title: 'Студия',
          color: '#f2a66c',
          stages: false,
        );
        data['projects'] = [project];
        final plain = {
          'id': 'e',
          'title': 'Сбор студии',
          'start': '2027-01-31',
          'end': '2027-01-31',
          'time': '12:00',
          'projectId': null,
          'note': '',
        };
        data['events'] = <JsonObject>[plain];
        await store.save();
        prepare(['$utc\nSEQUENCE:2\nDTSTAMP:20261010T010000Z', date]);
        final dest = IcsDestination(data);
        final batch = await reviewIcs(input.path, dest.previous);
        expect(batch.rows.first.selected, false);
        batch.rows.first.selected = true;
        final pid = project['id'] as String;
        project['members'] = [];
        expect(() => dest.apply(data, batch, pid, id), throwsStateError);
        project['members'] = ['me'];
        final block = Directory.fromUri(dir.uri.resolve('workspace.json.tmp/'))
          ..createSync();
        expect(
          await saveOrRollback(
            store,
            dest.apply(data, batch, pid, id).rollback,
          ),
          isA<FileSystemException>(),
        );
        block.deleteSync();
        expect(data['events'], [plain]);
        final change = dest.apply(data, batch, pid, id);
        expect(() => dest.apply(data, batch, pid, id), throwsStateError);
        expect(await saveOrRollback(store, change.rollback), isNull);
        await store.close();
        store = await WorkspaceStore.open(dir);
        final d = store.document.data;
        final events = (d['events'] as List).cast<JsonObject>();
        expect(events, hasLength(3));
        expect(events.last['projectId'], pid);
        expect(events.first, plain);
        events[1]['title'] = 'Местная правка';
        expect(
          (await reviewIcs(input.path, events)).rows.every((r) => !r.allowed),
          true,
        );
        final old = prepare(['DTSTART:20270130T120000Z\nSEQUENCE:1']);
        expect(old.review(events).single.status, contains('старая'));
        final dest2 = IcsDestination(d);
        final next = prepare(['DTSTART:20270202T090000Z\nSEQUENCE:3']);
        final updated = (file: next, rows: next.review(dest2.previous));
        final row = updated.rows.single;
        expect(row.selected, false);
        expect(row.prior?['title'], 'Местная правка');
        removeProject(store.document, d['projects'][0]);
        expect(dest2.available(d, pid), false);
        expect(events.last['projectId'], isNull);
        row.selected = true;
        final dest3 = IcsDestination(d);
        final more = dest3.apply(d, updated, null, id);
        expect(more.events.single['projectId'], isNull);
        expect(events, hasLength(4));
        expect(events[1]['title'], 'Местная правка');
        expect(next.review(events).single.allowed, false);
        expect(d['tasks'], isEmpty);
      } finally {
        await store.close();
      }
    },
  );
  test('Scope UID to file, protect stale stamps and local changes even across a workspace switch', () {
    final data = <String, dynamic>{
      'activeWs': 'one',
      'projects': [],
      'events': <JsonObject>[],
    };
    final doc = prepare(['$utc\nSEQUENCE:2\nDTSTAMP:20261010T010000Z']);
    final dest = IcsDestination(data);
    final batch = (file: doc, rows: doc.review([]));
    data['activeWs'] = 'two';
    expect(() => dest.apply(data, batch, null, id), throwsStateError);
    data['activeWs'] = 'one';
    final rows = dest.apply(data, batch, null, id).events;
    final copy = input.copySync(
      File.fromUri(root.uri.resolve('другой.ics')).path,
    );
    final other = IcsFile.read(copy.path).review(rows).single;
    expect(other.selected, false);
    expect(other.status, 'UID из другого файла');
    final stale = prepare([
      'DTSTART:20270101T120000Z\nSEQUENCE:2\nDTSTAMP:20261009T010000Z',
    ]);
    expect(stale.review(rows).single.allowed, false);
    final again = IcsDestination(data);
    rows.single['title'] = 'Изменение во время просмотра';
    expect(again.unchanged(data, null), false);
  });

  const shifts = '''BEGIN:VCALENDAR
VERSION:2.0
PRODID:-//Vector TEST//Studio//RU
BEGIN:VEVENT
UID:shift-0@example.invalid
DTSTAMP:20261229T010000Z
SUMMARY:Смена
DTSTART;VALUE=DATE:20311228
DTEND;VALUE=DATE:20311229
RRULE:FREQ=DAILY;INTERVAL=6;UNTIL=20320103
END:VEVENT
BEGIN:VEVENT
UID:shift-1@example.invalid
DTSTAMP:20261229T010000Z
SUMMARY:Смена
DTSTART;VALUE=DATE:20311229
DTEND;VALUE=DATE:20311230
RRULE:FREQ=DAILY;INTERVAL=6;UNTIL=20320104
END:VEVENT
BEGIN:VEVENT
UID:shift-2@example.invalid
DTSTAMP:20261229T010000Z
SUMMARY:Смена
DTSTART;VALUE=DATE:20311230
DTEND;VALUE=DATE:20311231
RRULE:FREQ=DAILY;INTERVAL=6;UNTIL=20320105
END:VEVENT
BEGIN:VEVENT
UID:shift-3@example.invalid
DTSTAMP:20261229T010000Z
SUMMARY:Смена
DTSTART;VALUE=DATE:20311231
DTEND;VALUE=DATE:20320101
RRULE:FREQ=DAILY;INTERVAL=6;UNTIL=20320106
END:VEVENT
BEGIN:VEVENT
UID:extra@example.invalid
DTSTAMP:20261229T010000Z
SUMMARY:Смена
DTSTART;VALUE=DATE:20320102
DTEND;VALUE=DATE:20320103
END:VEVENT
END:VCALENDAR
''';
  IcsFile ics(String source) {
    input.writeAsStringSync(source.replaceAll('\n', '\r\n'));
    return IcsFile.read(input.path);
  }

  const work = 'DTSTART;VALUE=DATE:20311228\nDTEND;VALUE=DATE:20311229';
  const pattern = 'RRULE:FREQ=DAILY;INTERVAL=6;COUNT=3';
  const sunday = '20311228';
  List<String> dates(List<IcsRow> rows) => [
    for (final row in rows)
      if (row.selected) row.values!['start'] as String,
  ]..sort();

  test('4/2 across New Year has 9 occupied dates and an empty January 1', () {
    final file = ics(shifts);
    const expected = [
      '2031-12-28',
      '2031-12-29',
      '2031-12-30',
      '2031-12-31',
      '2032-01-02',
      '2032-01-03',
      '2032-01-04',
      '2032-01-05',
      '2032-01-06',
    ];
    for (final zone in [null, 'UTC', 'Europe/Berlin', 'Asia/Tokyo']) {
      final rows = file.review([], zone: zone);
      expect(dates(rows), expected);
      expect(rows.where((r) => r.series != null), hasLength(8));
      expect(
        rows.where((r) => r.slot != null).map((r) => r.series!.uid).toSet(),
        hasLength(4),
      );
      final events = rows.map((r) => r.values!).toList();
      expect(events.every((e) => e['start'] == e['end']), isTrue);
      final weeks = calendarWeeks([
        '2031-12-29',
        '2031-12-30',
        '2031-12-31',
        '2032-01-01',
        '2032-01-02',
        '2032-01-03',
        '2032-01-04',
      ], events);
      final spans = weeks.single;
      expect(spans.map((s) => s.last).toList()..sort(), [0, 1, 2, 4, 5, 6]);
      expect(file.review(events).every((r) => !r.allowed), isTrue);
    }
  });

  test('WEEKLY starts on Monday, partial first week, interval, inclusive leap boundary and UTC', () {
    final week = prepare([
      '$work\nRRULE:FREQ=WEEKLY;BYDAY=SU,MO;INTERVAL=2;COUNT=4;WKST=MO',
    ]);
    expect(dates(week.review([])), [
      '2031-12-28',
      '2032-01-05',
      '2032-01-11',
      '2032-01-19',
    ]);
    expect(
      dates(prepare(['$work\nRRULE:FREQ=WEEKLY;UNTIL=20320104']).review([])),
      ['2031-12-28', '2032-01-04'],
    );
    final leap = prepare([
      'DTSTART;VALUE=DATE:20320228\nDURATION:P2D\nRRULE:FREQ=DAILY;UNTIL=20320301',
    ]);
    final rows = leap.review([]);
    expect(dates(rows), ['2032-02-28', '2032-02-29', '2032-03-01']);
    expect(rows[1].values!['end'], '2032-03-01');
    final clock = prepare(['$utc\nRRULE:FREQ=DAILY;UNTIL=20270201T233000Z'])
        .review([]);
    expect(clock.last.slot, '20270201T233000Z');
    expect(clock.last.values!['end'], '2027-02-01');
    expect(
      clock.last.values!['icsImport']['until'],
      '2027-02-02T00:00:00.000Z',
    );
  });

  test('No implicit upper limit, no truncation or fallback singleton', () {
    final open = prepare(['$work\nRRULE:FREQ=DAILY;INTERVAL=6']);
    expect(open.needsLimit, true);
    expect(open.review([]).single.allowed, false);
    expect(open.review([], limit: 4).last.slot, '20320115');
    expect(open.review([], limit: 100), hasLength(100));
    expect(open.review([], limit: 101).single.allowed, false);
    final tooMany = prepare(['$work\nRRULE:FREQ=DAILY;COUNT=100', utc]);
    expect(() => tooMany.review([]), throwsFormatException);
    for (final rule in [
      'COUNT=0',
      'COUNT=101',
      'COUNT=1000000000',
      'INTERVAL=0;COUNT=3',
      'COUNT=2;COUNT=2',
      'COUNT=2;UNTIL=20320101',
      'UNTIL=20311227',
      'UNTIL=20320101T120000Z',
      'UNTIL=20320230',
      'UNTIL=20990102',
      'COUNT=3;INTERVAL=3660',
      'COUNT=2;BYMONTHDAY=1',
      'COUNT=2;BYDAY=SU',
      'COUNT=1;BYSETPOS=1',
    ]) {
      expect(
        prepare(['$work\nRRULE:FREQ=DAILY;$rule']).review([]).single.allowed,
        false,
        reason: rule,
      );
    }
    for (final body in [
      '$work\nRDATE;VALUE=DATE:20311230',
      '$work\n$pattern\nRDATE;VALUE=DATE:20311230',
      '$work\nRRULE:FREQ=MONTHLY;COUNT=2',
      '$work\nRRULE:FREQ=WEEKLY;BYDAY=MO;COUNT=2',
      '$work\nRRULE:FREQ=WEEKLY;BYDAY=1SU;COUNT=3',
      '$work\nRRULE:FREQ=WEEKLY;WKST=SU;COUNT=3',
      '$work\n$pattern\n$pattern',
      '$utc\nRRULE:FREQ=DAILY;UNTIL=20270201T233000',
      'DTSTART;TZID=Europe/Berlin:20260328T023000\nRRULE:FREQ=DAILY;COUNT=2',
      'DTSTART;TZID=Unknown/City:20260328T023000\n$pattern',
      '$work\n$pattern\nEXDATE;VALUE=DATE:20311229',
    ]) {
      expect(
        prepare([body]).review([], zone: 'UTC').single.allowed,
        false,
        reason: body,
      );
    }
  });

  String withOverrides(String master, List<String> extra) =>
      calendar([master, ...extra])
          .replaceAll('\r\n', '\n')
          .replaceAll(RegExp('UID:id[0-9]+'), 'UID:id0');
  const moved =
      'RECURRENCE-ID;VALUE=DATE:20320103\nDTSTART;VALUE=DATE:20320104\nDURATION:P1D';
  const cancel = 'RECURRENCE-ID;VALUE=DATE:20320109\nSTATUS:CANCELLED';
  test('EXDATE is applied after COUNT, overrides address original slots, conflicts reject the entire UID', () {
    final master = '$work\n$pattern';
    final rows = ics(
      withOverrides('$master\nEXDATE;VALUE=DATE:$sunday', [moved, cancel]),
    ).review([]);
    expect(dates(rows), ['2032-01-04']);
    expect(rows[1].slot, '20320103');
    expect(rows[1].moved, true);
    expect(rows[1].series!.excluded, 2);
    expect(rows[1].series!.moved, 1);
    expect(rows.last.allowed, false);
    final many = prepare([
      '$master\nEXDATE;VALUE=DATE:20311228,20320103\nEXDATE;VALUE=DATE:20320103',
    ]).review([]);
    expect(dates(many), ['2032-01-09']);
    for (final bad in [
      [moved, moved],
      [cancel, cancel],
      [moved.replaceFirst('20320103', '20320105')],
      [moved.replaceFirst(';VALUE', ';RANGE=THISANDFUTURE;VALUE')],
      [moved.replaceFirst('P1D', 'P0D')],
      ['$moved\n$pattern'],
      ['RECURRENCE-ID;VALUE=DATE:20320103'],
    ]) {
      expect(
        ics(withOverrides(master, bad)).review([]).single.allowed,
        false,
        reason: bad.toString(),
      );
    }
    expect(
      ics(withOverrides('$master\nEXDATE;VALUE=DATE:20320103', [moved]))
          .review([])
          .single
          .allowed,
      false,
    );
    final timed = ics(
      withOverrides('$utc\nRRULE:FREQ=DAILY;COUNT=3\nEXDATE:20270201T233000Z', [
        'RECURRENCE-ID:20270202T233000Z\nDTSTART:20270203T003000Z\nDURATION:PT2H',
      ]),
    ).review([]);
    expect(dates(timed), ['2027-01-31', '2027-02-03']);
    expect(timed.last.slot, '20270202T233000Z');
  });

  test('Changed series or exception remains opt-in, preserves earlier/local values and independent UIDs', () {
    final previous = prepare(['$work\n$pattern'])
        .review([])
        .map((r) => r.values!)
        .toList();
    previous[1]['title'] = 'Местная правка';
    final revised = ics(
      withOverrides('$work\n$pattern\nEXDATE;VALUE=DATE:$sunday', [
        moved,
        cancel,
      ]),
    );
    final rows = revised.review(previous);
    expect(dates(rows), isEmpty);
    expect(rows[0].status, contains('сохранена'));
    expect(rows[1].allowed, true);
    expect(rows[1].prior?['title'], 'Местная правка');
    expect(rows[1].slot, '20320103');
    expect(rows[2].status, contains('сохранена'));
    expect(
      revised.review([...previous, rows[1].values!]).every((r) => !r.allowed),
      true,
    );
    final reduced = prepare(['$work\nRRULE:FREQ=DAILY;COUNT=2'])
        .review(previous);
    expect(dates(reduced), isEmpty);
    expect(reduced.last.status, contains('убрана'));
    expect(reduced[1].suggested, false);
    final two = prepare(['$work\n$pattern', '$work\n$pattern']).review([]);
    expect(two.where((r) => r.selected), hasLength(6));
    expect(two[0].series!.uid, isNot(two[3].series!.uid));
  });

  test('Atomic 4/2 retry, double confirm and reload on disk', () async {
    final dir = Directory.fromUri(root.uri.resolve('shifts/'));
    var store = await WorkspaceStore.open(dir);
    try {
      final data = store.document.data;
      final dest = IcsDestination(data);
      final file = ics(shifts);
      final batch = (file: file, rows: file.review(dest.previous));
      final block = Directory.fromUri(dir.uri.resolve('workspace.json.tmp/'))
        ..createSync();
      expect(
        await saveOrRollback(store, dest.apply(data, batch, null, id).rollback),
        isA<FileSystemException>(),
      );
      expect(data['events'], isEmpty);
      block.deleteSync();
      final applied = dest.apply(data, batch, null, id);
      expect(() => dest.apply(data, batch, null, id), throwsStateError);
      expect(await saveOrRollback(store, applied.rollback), isNull);
      await store.close();
      store = await WorkspaceStore.open(dir);
      final saved = (store.document.data['events'] as List).cast<JsonObject>();
      expect(saved.map((e) => e['id']).toSet(), hasLength(9));
      expect(file.review(saved).every((r) => !r.allowed), true);
      expect(saved.where((e) => e['icsImport']['slot'] != null), hasLength(8));
    } finally {
      await store.close();
    }
  });

  for (final size in [const Size(800, 650), const Size(1440, 900)]) {
    testWidgets(
      'Open limits, 4/2 via keyboard, retry, repeat and change review $size',
      (t) async {
        final run = WorkspaceStore.runIsolated;
        WorkspaceStore.runIsolated = <T>(FutureOr<T> Function() task) async =>
            task();
        addTearDown(() {
          WorkspaceStore.runIsolated = run;
        });
        t.view.devicePixelRatio = 1;
        t.view.physicalSize = size;
        addTearDown(t.view.resetPhysicalSize);
        addTearDown(t.view.resetDevicePixelRatio);
        prepare(['$work\nRRULE:FREQ=DAILY']);
        final store = _Store();
        final data = store.document.data;
        final project = createProject(
          title: 'Студия',
          color: '#f2a66c',
          stages: false,
        );
        data['projects'] = [project];
        await t.pumpWidget(
          MaterialApp(
            home: MediaQuery(
              data: MediaQueryData(size: size, disableAnimations: true),
              child: Scaffold(
                body: EventsPage(
                  store: store,
                  openTask: (_) {},
                  revision: 0,
                  pickIcs: () async => input.path,
                ),
              ),
            ),
          ),
        );
        await t.pumpAndSettle();
        Future<void> tap(String title) async {
          await t.tap(find.text(title).hitTestable().first);
          await t.pumpAndSettle();
        }

        Future<void> ctrl(LogicalKeyboardKey key, {bool shift = false}) async {
          await t.sendKeyDownEvent(LogicalKeyboardKey.controlLeft);
          if (shift) await t.sendKeyDownEvent(LogicalKeyboardKey.shiftLeft);
          await t.sendKeyEvent(key);
          if (shift) await t.sendKeyUpEvent(LogicalKeyboardKey.shiftLeft);
          await t.sendKeyUpEvent(LogicalKeyboardKey.controlLeft);
          await t.pumpAndSettle();
        }

        await ctrl(LogicalKeyboardKey.keyI, shift: true);
        expect(find.text('Добавить · 0'), findsOneWidget);
        await tap('Укажите предел');
        await tap('Первые даты · 4');
        expect(find.textContaining('только часть'), findsOneWidget);
        expect(find.text('Добавить · 4'), findsOneWidget);
        await t.sendKeyEvent(LogicalKeyboardKey.escape);
        await t.pumpAndSettle();
        expect(store.saves, 0);
        ics(shifts);
        await ctrl(LogicalKeyboardKey.keyI, shift: true);
        expect(find.textContaining('Серий: 4'), findsOneWidget);
        expect(find.text('Добавить · 9'), findsOneWidget);
        await ctrl(LogicalKeyboardKey.enter);
        expect(data['events'], isEmpty);
        expect(find.textContaining('Пакет отменён'), findsOneWidget);
        await ctrl(LogicalKeyboardKey.enter);
        expect(data['events'], hasLength(9));
        expect(find.text('Декабрь 2031'), findsOneWidget);
        expect(find.text('Смена').hitTestable(), findsAtLeast(7));
        await t.tap(find.byTooltip('Следующий месяц'));
        await t.pumpAndSettle();
        expect(find.text('Январь 2032'), findsOneWidget);
        expect(find.text('Смена').hitTestable(), findsAtLeast(8));
        await tap('Импорт .ics');
        expect(find.text('Добавить · 0'), findsOneWidget);
        await ctrl(LogicalKeyboardKey.enter);
        await tap('Отмена');
        expect(store.saves, 2);
        ics(
          shifts
              .replaceFirst(
                'UNTIL=20320103',
                'UNTIL=20320103\nEXDATE;VALUE=DATE:20320103',
              )
              .replaceFirst('SUMMARY:Смена', 'SUMMARY:Смена студии'),
        );
        await tap('Импорт .ics');
        expect(find.textContaining('Исключений: 1'), findsOneWidget);
        expect(find.text('Добавить · 0'), findsOneWidget);
        expect(find.text('Изменения'), findsOneWidget);
        await tap('Отмена');
        expect(data['events'], hasLength(9));
        expect(store.saves, 2);
        await t.pumpWidget(const SizedBox());
        await store.events.close();
      },
    );
    testWidgets(
      'Calendar review, cancel, restart after rollback, assignment and conflict $size',
      (t) async {
        final run = WorkspaceStore.runIsolated;
        WorkspaceStore.runIsolated = <T>(FutureOr<T> Function() task) async =>
            task();
        addTearDown(() {
          WorkspaceStore.runIsolated = run;
        });
        t.view.devicePixelRatio = 1;
        t.view.physicalSize = size;
        addTearDown(t.view.resetPhysicalSize);
        addTearDown(t.view.resetDevicePixelRatio);
        prepare([utc, floating, date]);
        final store = _Store();
        final data = store.document.data;
        final project = createProject(
          title: 'Студия',
          color: '#f2a66c',
          stages: false,
        );
        data['projects'] = [project];
        await t.pumpWidget(
          MaterialApp(
            home: MediaQuery(
              data: MediaQueryData(size: size, disableAnimations: true),
              child: Scaffold(
                body: EventsPage(
                  store: store,
                  openTask: (_) {},
                  revision: 0,
                  pickIcs: () async => input.path,
                ),
              ),
            ),
          ),
        );
        await t.pumpAndSettle();
        Future<void> tap(String title) async {
          await t.tap(find.text(title).hitTestable().first);
          await t.pumpAndSettle();
        }

        Future<void> ctrl(LogicalKeyboardKey key, {bool shift = false}) async {
          await t.sendKeyDownEvent(LogicalKeyboardKey.controlLeft);
          if (shift) await t.sendKeyDownEvent(LogicalKeyboardKey.shiftLeft);
          await t.sendKeyEvent(key);
          if (shift) await t.sendKeyUpEvent(LogicalKeyboardKey.shiftLeft);
          await t.sendKeyUpEvent(LogicalKeyboardKey.controlLeft);
          await t.pumpAndSettle();
        }

        await ctrl(LogicalKeyboardKey.keyI, shift: true);
        expect(find.text('Добавить · 2'), findsOneWidget);
        await tap('Снять выбор');
        expect(find.text('Добавить · 0'), findsOneWidget);
        await tap('Выбрать новые');
        expect(find.text('Добавить · 2'), findsOneWidget);
        await t.sendKeyEvent(LogicalKeyboardKey.escape);
        await t.pumpAndSettle();
        expect(store.saves, 0);
        await tap('Импорт .ics');
        await tap('Личные события');
        await tap('Студия');
        await tap('Выберите пояс');
        await tap('UTC');
        expect(find.text('Добавить · 3'), findsOneWidget);
        await ctrl(LogicalKeyboardKey.enter);
        expect(find.textContaining('Пакет отменён'), findsOneWidget);
        expect(data['events'], isEmpty);
        await tap('Добавить · 3');
        expect(data['events'], hasLength(3));
        expect(
          (data['events'] as List).every(
            (e) => e['projectId'] == project['id'],
          ),
          true,
        );
        expect(data['tasks'], isEmpty);
        expect(find.text('Январь 2027'), findsOneWidget);
        await t.fling(
          find.byType(SingleChildScrollView).first,
          const Offset(0, 600),
          900,
        );
        await t.pumpAndSettle();
        prepare(['DTSTART:20270130T080000Z\nSEQUENCE:2']);
        await tap('Импорт .ics');
        expect(find.text('Изменения'), findsOneWidget);
        expect(find.text('Добавить · 0'), findsOneWidget);
        await tap('Личные события');
        await tap('Студия');
        project['members'] = [];
        store.events.add(null);
        await t.pumpAndSettle();
        expect(find.textContaining('проект недоступны'), findsOneWidget);
        expect(store.saves, 2);
        await t.pumpWidget(const SizedBox());
        await store.events.close();
      },
    );
  }
}
