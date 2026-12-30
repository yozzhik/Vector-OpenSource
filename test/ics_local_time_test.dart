import 'dart:async';
import 'dart:io';

import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:vector/core/save_change.dart';
import 'package:vector/data/vector_document.dart';
import 'package:vector/data/workspace_store.dart';
import 'package:vector/domain/ics_import.dart';
import 'package:vector/features/calendar/events_page.dart';
import 'package:vector/features/projects/projects.dart';

class _LocalStore extends Fake implements WorkspaceStore {
  @override
  final document = VectorDocument.decode('{"projects":[],"tasks":[]}');
  @override
  Stream<void> get changes => const Stream.empty();
  @override
  Future<void> save() async {}
}

void main() {
  late Directory root;
  late File input;
  setUp(() {
    root = Directory.systemTemp.createTempSync('vector_local_series_');
    input = File.fromUri(root.uri.resolve('Берлин.ics'));
  });
  tearDown(() => root.deleteSync(recursive: true));

  IcsFile ics(List<String> events, {String header = ''}) {
    input.writeAsStringSync(
      [
        'BEGIN:VCALENDAR',
        'VERSION:2.0',
        header,
        for (final body in events) ...[
          'BEGIN:VEVENT',
          if (!body.contains('UID:')) 'UID:team',
          'SUMMARY:Планёрка',
          body,
          'END:VEVENT',
        ],
        'END:VCALENDAR',
        '',
      ].join('\n').replaceAll('\n', '\r\n'),
    );
    return IcsFile.read(input.path);
  }

  const berlin = ';TZID=Europe/Berlin';
  const spring =
      'DTSTART$berlin:20270321T090000\nDTEND$berlin:20270321T100000\nRRULE:FREQ=WEEKLY;COUNT=2;BYDAY=SU';
  const autumn =
      'DTSTART$berlin:20271024T090000\nDURATION:PT1H\nRRULE:FREQ=WEEKLY;UNTIL=20271031T080000Z';
  const floating =
      'DTSTART:20270321T090000\nDURATION:PT1H\nRRULE:FREQ=WEEKLY;UNTIL=20270328T090000';
  const move =
      'RECURRENCE-ID$berlin:20270328T090000\nDTSTART$berlin:20270329T110000\nDURATION:PT1H\nSEQUENCE:2';
  const cancel = 'RECURRENCE-ID$berlin:20270321T090000\nSTATUS:CANCELLED';
  List<dynamic> field(List<IcsRow> rows, String key) => [
    for (final row in rows) row.values!['icsImport'][key],
  ];

  test('Sunday 09:00 Berlin spans both transitions. COUNT and UTC UNTIL include the last original slot', () {
    final rows = ics([spring, 'UID:autumn\n$autumn']).review([]);
    expect(
      rows.map((r) => r.values!['time']),
      everyElement('09:00 Europe/Berlin'),
    );
    expect(field(rows, 'from'), [
      '2027-03-21T08:00:00.000Z',
      '2027-03-28T07:00:00.000Z',
      '2027-10-24T07:00:00.000Z',
      '2027-10-31T08:00:00.000Z',
    ]);
    expect(field(rows, 'seconds'), everyElement(3600));
    expect(field(rows, 'slot'), [
      '20270321T090000',
      '20270328T090000',
      '20271024T090000',
      '20271031T090000',
    ]);
    for (final d in ['20270328T070000Z', '20270328T065959Z']) {
      final until = spring.replaceFirst('COUNT=2', 'UNTIL=$d');
      expect(ics([until]).review([]), hasLength(d.endsWith('59Z') ? 1 : 2));
    }
    expect(
      ics([autumn.replaceFirst('080000Z', '075959Z')]).review([]),
      hasLength(1),
    );
  }, skip: !Platform.isWindows);

  test('DTEND fixes elapsed length, nominal P1D preserves local end, PT24H stays 24 hours', () {
    const start = 'DTSTART$berlin:20270327T090000';
    const rule = 'RRULE:FREQ=DAILY;COUNT=3';
    List<IcsRow> span(String spec) => ics(['$start\n$spec\n$rule']).review([]);
    final exact = span('DTEND$berlin:20270328T090000');
    expect(field(exact, 'seconds'), [82800, 82800, 82800]);
    expect(field(exact, 'endLabel')[1], contains('08:00'));
    expect(field(span('DURATION:P1D'), 'seconds'), [82800, 86400, 86400]);
    expect(field(span('DURATION:PT24H'), 'seconds'), everyElement(86400));
    final fall = ics(['DTSTART$berlin:20271030T090000\nDURATION:P1D\n$rule'])
        .review([]);
    expect(field(fall, 'seconds'), [90000, 86400, 86400]);
  }, skip: !Platform.isWindows);

  test('Daily and weekly slots use each supported system zone, including non-European daylight changes', () {
    for (final pair in {
      'America/New_York': ['14', '13'],
      'Europe/Moscow': ['06', '06'],
      'Asia/Tokyo': ['00', '00'],
      'Europe/London': ['09', '09'],
    }.entries) {
      final file = ics([
        'DTSTART;TZID=${pair.key}:20270313T090000\nRRULE:FREQ=DAILY;COUNT=2',
      ]);
      expect(field(file.review([]), 'from'), [
        '2027-03-13T${pair.value.first}:00:00.000Z',
        '2027-03-14T${pair.value.last}:00:00.000Z',
      ]);
    }
    final winter = ics([
      'DTSTART;TZID=Asia/Tokyo:20271231T003000\nDURATION:PT1H\nRRULE:FREQ=DAILY;COUNT=2',
    ]).review([]);
    expect(field(winter, 'from'), [
      '2027-12-30T15:30:00.000Z',
      '2027-12-31T15:30:00.000Z',
    ]);
    expect(winter.last.values!['start'], '2028-01-01');
    final leap = ics([
      'DTSTART$berlin:20280228T230000\nDURATION:PT1H\nRRULE:FREQ=DAILY;COUNT=3',
    ]).review([]);
    expect(leap.map((r) => r.values!['end']), [
      '2028-02-28',
      '2028-02-29',
      '2028-03-01',
    ]);
  }, skip: !Platform.isWindows);

  test('Floating time needs a choice. Local UNTIL, EXDATE and a changed interpretation never auto-duplicate', () {
    final file = ics(['$floating\nEXDATE:20270321T090000']);
    expect(file.floating, isTrue);
    expect(file.review([]).single.status, contains('Выберите часовой пояс'));
    final rows = file.review([], zone: 'Europe/Berlin');
    expect(rows.first.allowed, isFalse);
    expect(rows.last.values!['icsImport']['from'], '2027-03-28T07:00:00.000Z');
    final events = [rows.last.values!];
    final changed = file.review(events, zone: 'Europe/Moscow').last;
    expect(changed.slot, rows.last.slot);
    expect(changed.selected, isFalse);
    expect(changed.status, 'Изменения');
    expect(file.review(events, zone: 'Europe/Berlin').last.allowed, isFalse);
    final moveLocal = move.replaceAll(berlin, '');
    final moved = ics([moveLocal, floating]).review([], zone: 'Europe/Berlin');
    expect(moved.last.slot, '20270328T090000');
    expect(moved.last.values!['icsImport']['from'], '2027-03-29T09:00:00.000Z');
  }, skip: !Platform.isWindows);

  test('Invalid local time, mixed reference frames and exceptions reject the whole UID only', () {
    const gap = 'DTSTART$berlin:20270321T023000\nRRULE:FREQ=WEEKLY;COUNT=2';
    const fold = 'DTSTART$berlin:20271024T023000\nRRULE:FREQ=WEEKLY;COUNT=2';
    const other = 'UID:one\nDTSTART;VALUE=DATE:20280101';
    for (final group in [
      [gap],
      [fold],
      ['$gap\nEXDATE$berlin:20270328T023000'],
      [gap, move.replaceFirst('T090000', 'T023000')],
      [spring, move.replaceFirst('20270329T110000', '20270328T023000')],
      [spring.replaceAll('Europe/Berlin', 'Unknown/City')],
      [spring.replaceFirst('COUNT=2', 'UNTIL=20270328T090000')],
      ['${floating}Z'],
      ['$spring\nEXDATE:20270328T070000Z'],
      [
        spring,
        'RECURRENCE-ID;TZID=Europe/Moscow:20270328T090000\nSTATUS:CANCELLED',
      ],
      [spring, move.replaceFirst('DTSTART$berlin', 'DTSTART')],
      ['$spring\nRDATE$berlin:20270402T090000'],
      [spring.replaceFirst('DTEND$berlin', 'DTEND;TZID=Europe/London')],
    ]) {
      final rows = ics([...group, other]).review([], zone: 'UTC');
      expect(rows, hasLength(2), reason: group.toString());
      expect(rows.first.allowed, false, reason: group.toString());
      expect(rows.last.selected, true);
    }
    expect(ics([gap]).review([]).single.status, contains('Несуществующее'));
    expect(ics([fold]).review([]).single.status, contains('Неоднозначное'));
    final custom = ics([
      spring,
      other,
    ], header: 'BEGIN:VTIMEZONE\nTZID:Europe/Berlin\nEND:VTIMEZONE').review([]);
    expect(custom.first.status, contains('VTIMEZONE'));
    expect(custom.last.allowed, true);
  }, skip: !Platform.isWindows);

  test('Reordered detached components target the original wall time, preserving local edits across retries and changed rules', () {
    final original = ics([spring]);
    final events = original.review([]).map((row) => row.values!).toList();
    events[1]['title'] = 'Местный вариант';
    final updates = ics([move, cancel, spring])
        .review(events.reversed.toList());
    expect(updates.every((r) => !r.selected), isTrue);
    expect(updates.first.allowed, false);
    expect(updates.first.status, contains('сохранена'));
    expect(updates.last.prior!['title'], 'Местный вариант');
    expect(updates.last.values!['start'], '2027-03-29');
    expect(updates.last.slot, '20270328T090000');
    expect(updates.last.allowed, true);
    events.add(updates.last.values!);
    expect(
      ics([spring, move, cancel])
          .review(events.reversed.toList())
          .every((r) => !r.allowed),
      true,
    );
    expect(
      ics(['$spring\nEXDATE$berlin:20270328T090000'])
          .review(events)
          .last
          .status,
      contains('сохранена'),
    );
    final revised = ics([spring.replaceFirst('COUNT=2', 'COUNT=3')])
        .review(events);
    expect(revised.every((r) => !r.selected), true);
    expect(revised.last.status, 'Новая дата серии');
    expect(events[1]['title'], 'Местный вариант');
  }, skip: !Platform.isWindows);

  test('Bounded local recurrence validates every generated slot, even in a 100-instance series', () {
    for (final n in [1, 20, 100, 101]) {
      final result = ics([spring.replaceFirst('COUNT=2', 'COUNT=$n')])
          .review([]);
      expect(result.where((r) => r.allowed), hasLength(n > 100 ? 0 : n));
      if (n <= 100) expect(field(result, 'slot').toSet(), hasLength(n));
    }
    final file = ics([spring.replaceFirst('COUNT=2;', '')]);
    expect(file.review([]).single.allowed, false);
    expect(file.review([], limit: 4), hasLength(4));
  }, skip: !Platform.isWindows);

  test('Save failure, retry, duplicate submission, restart and reimport keep local slots and DATE records', () async {
    final path = Directory.fromUri(root.uri.resolve('data/'));
    var store = await WorkspaceStore.open(path);
    try {
      final data = store.document.data;
      final file = ics([
        spring,
        'UID:autumn\n$autumn',
        'UID:day\nDTSTART;VALUE=DATE:20271231\nRRULE:FREQ=DAILY;COUNT=2',
      ]);
      final destination = IcsDestination(data);
      final batch = (file: file, rows: file.review(destination.previous));
      String id() => newEntityId('ev');
      final block = Directory.fromUri(path.uri.resolve('workspace.json.tmp/'))
        ..createSync();
      expect(
        await saveOrRollback(
          store,
          destination.apply(data, batch, null, id).rollback,
        ),
        isA<FileSystemException>(),
      );
      expect(data['events'], isEmpty);
      block.deleteSync();
      final change = destination.apply(data, batch, null, id);
      expect(() => destination.apply(data, batch, null, id), throwsStateError);
      expect(await saveOrRollback(store, change.rollback), isNull);
      await store.close();
      store = await WorkspaceStore.open(path);
      final events = (store.document.data['events'] as List).cast<JsonObject>();
      expect(events, hasLength(6));
      expect(events.last['start'], '2028-01-01');
      expect(events.map((e) => e['id']).toSet(), hasLength(6));
      expect(
        file.review(events, zone: 'Asia/Tokyo').every((r) => !r.allowed),
        true,
      );
    } finally {
      await store.close();
    }
  }, skip: !Platform.isWindows);

  for (final size in [const Size(800, 650), const Size(1440, 900)]) {
    testWidgets(
      'No zone guessed, both offsets visible after zone choice, Ctrl+Enter and replay $size',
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
        ics([floating]);
        final store = _LocalStore();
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

        await tap('Импорт .ics');
        expect(find.text('Добавить · 0'), findsOneWidget);
        await tap('Выберите пояс');
        await tap('Europe/Berlin');
        expect(find.text('Добавить · 2'), findsOneWidget);
        expect(find.textContaining('09:00 UTC+01:00'), findsWidgets);
        expect(find.textContaining('09:00 UTC+02:00'), findsWidgets);
        await t.sendKeyDownEvent(LogicalKeyboardKey.controlLeft);
        await t.sendKeyEvent(LogicalKeyboardKey.enter);
        await t.sendKeyUpEvent(LogicalKeyboardKey.controlLeft);
        await t.pumpAndSettle();
        expect(store.document.data['events'], hasLength(2));
        await tap('Импорт .ics');
        await tap('Выберите пояс');
        await tap('Europe/Berlin');
        expect(find.text('Добавить · 0'), findsOneWidget);
        await t.sendKeyEvent(LogicalKeyboardKey.escape);
        await t.pumpAndSettle();
        expect(store.document.data['events'], hasLength(2));
        await t.pumpWidget(const SizedBox());
      },
      skip: !Platform.isWindows,
    );
  }
}
