import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:vector/data/vector_document.dart';
import 'package:vector/data/workspace_store.dart';
import 'package:vector/domain/event_time.dart';
import 'package:vector/domain/ics_import.dart';
import 'package:vector/domain/day_plan.dart';
import 'package:vector/domain/task_source.dart';
import 'package:vector/features/calendar/events_page.dart';

class _Store extends Fake implements WorkspaceStore {
  @override
  final document = VectorDocument.decode('{"projects":[],"tasks":[]}');
  @override
  Stream<void> get changes => const Stream.empty();
  bool fail = false;
  int saves = 0;
  @override
  Future<void> save() async {
    if (fail) throw const FileSystemException();
    saves++;
  }
}

const date = '2031-12-31', tomorrow = '2032-01-01';
EventHours hours({
  String day = date,
  String? last,
  String begin = '18:30',
  String finish = '19:15',
  String? zone = 'UTC',
  bool allDay = false,
}) => (
  start: day,
  end: last ?? day,
  begin: begin,
  finish: finish,
  zone: zone,
  allDay: allDay,
);
DayWindow window({
  String day = date,
  int start = 1080,
  int end = 1260,
  int minutes = 90,
  String zone = 'UTC',
}) => (day: day, zone: zone, start: start, end: end, minutes: minutes);
final now = DateTime.utc(2031, 12, 30);

void main() {
  late Directory temp;
  late _Store store;
  late JsonObject data;
  late List<JsonObject> events;
  var count = 0;
  String uid() => 'ev${count++}';
  IcsFile ics({String transp = 'OPAQUE', bool repeat = false}) {
    final f = File.fromUri(temp.uri.resolve('local.ics'));
    f.writeAsStringSync(
      [
        'BEGIN:VCALENDAR',
        'VERSION:2.0',
        'BEGIN:VEVENT',
        'UID:test',
        'SUMMARY:Смена',
        'DTSTART:20311231T193000Z',
        'DTEND:20311231T200000Z',
        'TRANSP:$transp',
        if (repeat) 'RRULE:FREQ=DAILY;COUNT=2',
        'END:VEVENT',
        'END:VCALENDAR',
      ].join('\r\n'),
    );
    return IcsFile.read(f.path);
  }

  JsonObject importOne({bool repeat = false}) {
    final f = ics(repeat: repeat);
    return IcsDestination(data)
        .apply(data, (file: f, rows: f.review([])), null, uid)
        .events
        .first;
  }

  Future<JsonObject?> edit(
    EventHours? h, {
    JsonObject? e,
    String? busy = 'OPAQUE',
    String title = 'Репетиция',
  }) => EventEdit(data, e, e?['id'] ?? uid()).commit(
    store,
    title: title,
    note: '',
    projectId: null,
    localTransp: busy,
    hours: h,
  );
  setUp(() {
    temp = Directory.systemTemp.createTempSync('vector_event_');
    store = _Store();
    data = store.document.data;
    events = (data['events'] as List).cast<JsonObject>();
  });
  tearDown(() => temp.deleteSync(recursive: true));

  test(
    'Real isolate returns civil time or the actionable clock error',
    () async {
      expect(await calculateEventEnd(hours(begin: '23:30'), 60), (
        end: tomorrow,
        finish: '00:30',
      ));
      await expectLater(
        calculateEventEnd(hours(zone: null), 30),
        throwsFormatException,
      );
    },
  );

  test('Elapsed presets preserve civil dates across year and midnight', () {
    final h = hours(begin: '23:30');
    expect(eventEndAfter(h, 30), (end: tomorrow, finish: '00:00'));
    expect(eventEndAfter(h, 60), (end: tomorrow, finish: '00:30'));
    expect(
      resolveHours(
        hours(begin: '23:30', finish: '00:00', last: tomorrow),
      )['end'],
      date,
    );
    expect(
      () => eventEndAfter(hours(day: '2099-12-31', begin: '23:30'), 60),
      throwsFormatException,
    );
    expect(() => eventEndAfter(hours(zone: null), 30), throwsFormatException);
    expect(() => eventEndAfter(hours(begin: '1:'), 30), throwsFormatException);
    expect(() => eventEndAfter(h, 0), throwsFormatException);
  });

  test('Elapsed presets cross the skipped hour and reject ambiguous ends', () {
    const zone = 'Europe/Berlin';
    expect(
      eventEndAfter(hours(day: '2026-03-29', begin: '01:30', zone: zone), 60),
      (end: '2026-03-29', finish: '03:30'),
    );
    expect(
      () => eventEndAfter(
        hours(day: '2026-10-25', begin: '01:30', zone: zone),
        60,
      ),
      throwsFormatException,
    );
  }, skip: !Platform.isWindows);

  test(
    'Changes during editing and duplicate identities prevent save and delete',
    () async {
      final e = (await edit(hours()))!;
      final op = EventEdit(data, e, e['id']);
      e['note'] = 'Новее';
      expect(op.available(data, null), isFalse);
      await expectLater(
        op.commit(
          store,
          title: 'Старое',
          note: '',
          projectId: null,
          delete: true,
        ),
        throwsFormatException,
      );
      expect(events.single['note'], 'Новее');
      final next = EventEdit(data, e, e['id']);
      events.add({...e});
      expect(next.available(data, null), isFalse);
    },
  );

  test('Manual Moscow meeting, overlaps, transparent interval, then busy. Task deadline is independent', () async {
    const zone = 'Europe/Moscow';
    final w = window(zone: zone);
    final task = <String, dynamic>{
      'id': 't',
      'list': 'personal',
      'status': 'todo',
      'title': 'Монтаж',
      'due': date,
    };
    (data['tasks'] as List).add(task);
    final first = await edit(hours(zone: zone));
    expect(first!['localInterval']['from'], '2031-12-31T15:30:00.000Z');
    expect(first['localInterval']['until'], '2031-12-31T16:15:00.000Z');
    await edit(hours(begin: '19:00', finish: '19:30', zone: zone));
    final last = hours(begin: '19:30', finish: '20:00', zone: zone);
    final item = await edit(last, busy: 'TRANSPARENT');
    final preview = await reviewDay(data, w, now: now);
    expect(preview.busy, [(start: 1110, end: 1170)]);
    expect(preview.gaps({}).map(planRange), ['19:30–21:00']);
    expect(
      (await reviewDay(
        data,
        window(minutes: 25, zone: zone),
        now: now,
      )).gaps({}).map(planRange),
      ['18:00–18:30', '19:30–21:00'],
    );
    await edit(last, e: item);
    expect((await reviewDay(data, w, now: now)).gaps({}), isEmpty);
    await expectLater(
      DayPlanner(
        data,
        task,
      ).confirm(store, preview, 1170, {}, uid, clock: () => now),
      throwsFormatException,
    );
    expect(events, hasLength(3));
    expect(task['due'], date);
  }, skip: !Platform.isWindows);

  test('Exclusive midnight and date ranges use inclusive lanes, independent of OS clock', () async {
    final midnight = await edit(
      hours(begin: '23:30', last: tomorrow, finish: '00:00'),
    );
    expect(midnight!['end'], date);
    expect(midnight['localInterval']['endDay'], tomorrow);
    final w = window(day: tomorrow, start: 0, end: 120, minutes: 30);
    expect((await reviewDay(data, w, now: now)).busy, isEmpty);
    await edit(hours(begin: '23:40', last: tomorrow, finish: '00:15'));
    expect((await reviewDay(data, w, now: now)).busy.single, (
      start: 0,
      end: 15,
    ));
    final mark = await edit(
      hours(allDay: true),
      busy: 'TRANSPARENT',
      title: 'Смена',
    );
    expect(mark!['localInterval']['until'], tomorrow);
    final day = await reviewDay(data, window(), now: now);
    expect(day.markers, contains('Смена'));
    expect(day.gaps({}), isNotEmpty);
    expect(day.gaps({'Смена'}), isEmpty);
    expect((await reviewDay(data, w, now: now)).markers, isEmpty);
    await edit(hours(allDay: true), e: mark);
    expect(
      (await reviewDay(data, window(), now: now)).blockers.single,
      contains('весь день'),
    );
    expect((await reviewDay(data, w, now: now)).blockers, isEmpty);
  });

  test('No guessing: missing clocks, backwards range, invalid days or missing zone. Old clock can be clarified', () async {
    for (final h in [
      hours(begin: ''),
      hours(finish: ''),
      hours(zone: null),
      hours(begin: '24:00'),
      hours(day: '2031-02-29'),
      hours(begin: '22:15', finish: '00:00'),
      hours(begin: '19:15'),
    ]) {
      await expectLater(edit(h), throwsFormatException);
    }
    expect(events, isEmpty);
    final e = <String, dynamic>{
      'id': 'old',
      'title': 'Репетиция',
      'time': '18:30',
      'start': '31.12.2031',
      'end': '31.12.2031',
    };
    events.add(e);
    expect(
      (await reviewDay(data, window(), now: now)).blockers.single,
      contains('интервала'),
    );
    final changed = await edit(hours(), e: e, busy: 'UNKNOWN');
    final day = await reviewDay(data, window(), now: now);
    expect(day.warnings.single, contains('неизвестна'));
    expect(day.busy.single, (start: 1110, end: 1155));
    await edit(hours(), e: changed, busy: 'TRANSPARENT');
    expect((await reviewDay(data, window(), now: now)).busy, isEmpty);
    expect(events.single['id'], 'old');
  });

  test('Reject Berlin gap and fold at either boundary. Accept a real interval over the transition', () async {
    const zone = 'Europe/Berlin';
    for (final d in ['2027-03-28', '2027-10-31']) {
      await expectLater(
        edit(hours(day: d, zone: zone, begin: '02:10')),
        throwsFormatException,
      );
      await expectLater(
        edit(hours(day: d, zone: zone, begin: '01:00', finish: '02:30')),
        throwsFormatException,
      );
    }
    final e = await edit(
      hours(day: '2027-03-28', zone: zone, begin: '01:30', finish: '03:30'),
    );
    expect(e!['localInterval']['from'], '2027-03-28T00:30:00.000Z');
    expect(e['localInterval']['until'], '2027-03-28T01:30:00.000Z');
  }, skip: !Platform.isWindows);
  test('Legacy source without TRANSP keeps revision, local choice is explicit. Resolve, rollback and replay', () async {
    final old = importOne();
    final raw = old['icsImport'] as JsonObject;
    raw.removeWhere(
      (k, v) => k == 'transp' || k.startsWith('source') && k != 'source',
    );
    raw['version'] = textRevision(
      jsonEncode([old['title'], '', '', 'UTC', raw['from'], raw['until']]),
    );
    final snapshot = jsonEncode(raw);
    final local = await edit(
      null,
      e: old,
      busy: 'TRANSPARENT',
      title: 'Моё название',
    );
    expect(jsonEncode(local!['icsImport']), snapshot);
    expect((await reviewDay(data, window(), now: now)).busy, isEmpty);
    final d = IcsDestination(data);
    final f = ics();
    final row = f.review(d.previous).single;
    expect(row.busyConflict, true);
    expect(row.selected, false);
    row.selected = true;
    final batch = (file: f, rows: [row]);
    expect(() => d.apply(data, batch, null, uid), throwsStateError);
    row.keepLocal = true;
    final change = d.apply(data, batch, null, uid);
    expect(eventAvailability(events.single), 'TRANSPARENT');
    expect(events.single['icsImport']['transp'], 'OPAQUE');
    expect(f.review(events).single.allowed, false);
    change.rollback();
    expect(jsonEncode(local['icsImport']), snapshot);
    expect(local.containsKey('localTranspReviewed'), false);
    row.keepLocal = false;
    d.apply(data, batch, null, uid);
    expect(eventAvailability(events.single), 'OPAQUE');
    expect(events.single.containsKey('localTransp'), false);
    expect(events.single['title'], 'Моё название');
    expect(events.single['id'], old['id']);
    expect((await reviewDay(data, window(), now: now)).busy.single.start, 1170);
  });

  test('Unchanged file and transparency-only update respect local choice per original slot', () async {
    final e = importOne(repeat: true);
    final local = await edit(null, e: e, busy: 'UNKNOWN');
    final same = ics(repeat: true).review(events);
    expect(same.first.busyConflict, true);
    expect(same.last.allowed, false);
    final f = ics(repeat: true, transp: 'TRANSPARENT');
    final d = IcsDestination(data);
    final rows = f.review(d.previous);
    expect(rows.first.busyConflict, true);
    expect(rows.last.busyConflict, false);
    for (final r in rows) {
      r.selected = true;
    }
    rows.first.keepLocal = true;
    d.apply(data, (file: f, rows: rows), null, uid);
    expect(events, hasLength(2));
    expect(eventAvailability(local!), 'UNKNOWN');
    expect(eventAvailability(events.last), 'TRANSPARENT');
    expect(f.review(events).every((r) => !r.allowed), true);
  });

  test('Loss of project during validation, deleted event and protected task plan cannot be overwritten', () async {
    final p = <String, dynamic>{
      'id': 'p',
      'members': ['me'],
    };
    (data['projects'] as List).add(p);
    final action = EventEdit(data, null, uid(), originProject: 'p');
    final saving = action.commit(
      store,
      title: 'Событие',
      note: '',
      projectId: 'p',
      hours: hours(),
    );
    p['members'] = ['other'];
    await expectLater(saving, throwsFormatException);
    expect(events, isEmpty);
    (data['projects'] as List).clear();
    expect(action.available(data, null), false);
    final e = await edit(hours());
    final stale = EventEdit(data, e, uid());
    events.clear();
    expect(stale.available(data, null), false);
    final plan = <String, dynamic>{
      'id': 'plan',
      'taskPlan': {'taskId': 't'},
    };
    events.add(plan);
    await expectLater(edit(hours(), e: plan), throwsFormatException);
    expect(events.single, plan);
  });

  test('A failed write leaves a retryable draft. Double submit and restart preserve exactly one event', () async {
    final path = Directory.fromUri(temp.uri.resolve('db/'));
    var real = await WorkspaceStore.open(path);
    try {
      final d = real.document.data;
      final edit = EventEdit(d, null, 'local-test');
      Future<JsonObject?> commit() => edit.commit(
        real,
        title: 'Репетиция',
        note: 'Сцена 2',
        hours: hours(),
        localTransp: 'OPAQUE',
        projectId: null,
      );
      final block = Directory.fromUri(path.uri.resolve('workspace.json.tmp/'))
        ..createSync();
      await expectLater(commit(), throwsFormatException);
      expect(d['events'], isEmpty);
      block.deleteSync();
      final first = commit();
      await expectLater(commit(), throwsFormatException);
      final event = await first;
      await expectLater(commit(), throwsFormatException);
      await real.close();
      real = await WorkspaceStore.open(path);
      expect((real.document.data['events'] as List).single, event);
      expect(
        (await reviewDay(
          real.document.data,
          window(),
          now: now,
        )).busy.single.end,
        1155,
      );
    } finally {
      await real.close();
    }
  });
  for (final size in [const Size(800, 650), const Size(1440, 900)]) {
    testWidgets(
      'Calendar edit, Esc keeps original, retry and Ctrl+Enter. Reduced motion $size',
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
        final old = importOne();
        final source = jsonEncode(old['icsImport']);
        Future<void> open() async {
          await t.pumpWidget(
            MaterialApp(
              home: MediaQuery(
                data: MediaQueryData(size: size, disableAnimations: true),
                child: Scaffold(
                  body: EventsPage(
                    key: UniqueKey(),
                    store: store,
                    revision: 0,
                    initialEventId: old['id'],
                    openTask: (_) {},
                  ),
                ),
              ),
            ),
          );
          await t.pumpAndSettle();
          await t.tap(find.text('Свободен').hitTestable().first);
          await t.pumpAndSettle();
          expect(find.text('Не сохранено'), findsOneWidget);
        }

        await open();
        await t.sendKeyEvent(LogicalKeyboardKey.escape);
        await t.pumpAndSettle();
        expect(events.single, old);
        expect(store.saves, 0);
        await open();
        store.fail = true;
        await t.tap(find.text('Сохранить').hitTestable().first);
        await t.pumpAndSettle();
        expect(events.single, old);
        expect(find.textContaining('Не удалось записать'), findsOneWidget);
        store.fail = false;
        await t.sendKeyDownEvent(LogicalKeyboardKey.controlLeft);
        await t.sendKeyEvent(LogicalKeyboardKey.enter);
        await t.sendKeyUpEvent(LogicalKeyboardKey.controlLeft);
        await t.pumpAndSettle();
        expect(store.saves, 1);
        expect(events.single['localTransp'], 'TRANSPARENT');
        expect(jsonEncode(events.single['icsImport']), source);
        expect(t.takeException(), isNull);
        await t.pumpWidget(const SizedBox());
      },
    );
  }
}
