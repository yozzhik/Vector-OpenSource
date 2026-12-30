import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:vector/data/vector_document.dart';
import 'package:vector/data/workspace_store.dart';
import 'package:vector/domain/day_plan.dart';
import 'package:vector/domain/ics_import.dart';
import 'package:vector/domain/task_source.dart';
import 'package:vector/features/overview/day_plan_dialog.dart';
import 'package:vector/shared/vector_dialog.dart';

class _LocalStore extends Fake implements WorkspaceStore {
  @override
  final document = VectorDocument.decode('{"projects":[],"tasks":[]}');
  @override
  Future<void> save() async {}
}

void main() {
  late Directory temp;
  late File input;
  late JsonObject data, task;
  late _LocalStore store;
  final now = DateTime.utc(2031, 12, 28, 8);
  DayWindow window([int minutes = 90, String zone = 'UTC']) =>
      (day: '2031-12-28', zone: zone, start: 1080, end: 1260, minutes: minutes);
  String uid() => 'event-${(data['events'] as List).length}';
  IcsFile file(List<String> rows) {
    input.writeAsStringSync(
      [
        'BEGIN:VCALENDAR',
        'VERSION:2.0',
        for (final (i, body) in rows.indexed) ...[
          'BEGIN:VEVENT',
          'UID:day-$i',
          'SUMMARY:${i == 3 ? 'Смена' : 'Встреча $i'}',
          body,
          'END:VEVENT',
        ],
        'END:VCALENDAR',
      ].join('\r\n'),
    );
    return IcsFile.read(input.path);
  }

  List<String> studio({String zone = '', String last = 'TRANSPARENT'}) {
    String span(String a, String b) =>
        'DTSTART$zone:20311228T${a}00${zone.isEmpty ? 'Z' : ''}\nDTEND$zone:20311228T${b}00${zone.isEmpty ? 'Z' : ''}';
    return [
      span('1830', '1915'),
      '${span('1900', '1930')}\nTRANSP:OPAQUE',
      '${span('1930', '2000')}\nTRANSP:$last',
      'DTSTART;VALUE=DATE:20311228\nDTEND;VALUE=DATE:20311229\nTRANSP:TRANSPARENT\nRRULE:FREQ=DAILY;INTERVAL=6;COUNT=2',
      '${span('2000', '2100')}\nSTATUS:CANCELLED',
    ];
  }

  List<JsonObject> load(IcsFile source) {
    var i = 0;
    final dest = IcsDestination(data);
    return dest
        .apply(
          data,
          (file: source, rows: source.review(dest.previous)),
          null,
          () => 'e${i++}',
        )
        .events;
  }

  setUp(() {
    temp = Directory.systemTemp.createTempSync('vector_day_');
    input = File.fromUri(temp.uri.resolve('day.ics'));
    store = _LocalStore();
    data = store.document.data;
    task = <String, dynamic>{
      'id': 't',
      'list': 'personal',
      'status': 'todo',
      'title': 'Монтаж',
      'due': '2031-12-28',
    };
    (data['tasks'] as List).add(task);
  });
  tearDown(() => temp.deleteSync(recursive: true));

  test('OPAQUE by default, invalid or duplicate TRANSP rejects the whole series. #78 needs explicit review', () async {
    for (final value in ['FREE', 'OPAQUE\nTRANSP:TRANSPARENT']) {
      final row = file([
        'DTSTART:20311228T090000Z\nRRULE:FREQ=DAILY;COUNT=2\nTRANSP:$value',
      ]).review([]).single;
      expect(row.allowed, false);
      expect(row.status, contains('TRANSP'));
    }
    final ics = file([studio().first]);
    final e = load(ics).single;
    final meta = e['icsImport'] as JsonObject;
    expect(meta['transp'], 'OPAQUE');
    final version = meta['version'];
    meta.removeWhere(
      (k, v) => k == 'transp' || k.startsWith('source') && k != 'source',
    );
    meta['version'] = textRevision(
      jsonEncode([e['title'], '', '', 'UTC', meta['from'], meta['until']]),
    );
    final before = await reviewDay(data, window(25), now: now);
    expect(before.warnings.single, contains('неизвестна'));
    expect(before.busy.single, (start: 1110, end: 1155));
    e['title'] = 'Местная правка';
    final d = IcsDestination(data);
    final row = ics.review(d.previous).single;
    expect(row.updateBusy, true);
    expect(row.selected, false);
    row.selected = true;
    final change = d.apply(data, (file: ics, rows: [row]), null, uid);
    expect(e['icsImport']['version'], version);
    expect(e['title'], 'Местная правка');
    expect(ics.review([e]).single.allowed, false);
    expect(
      () => d.apply(data, (file: ics, rows: [row]), null, uid),
      throwsStateError,
    );
    change.rollback();
    expect(e['icsImport']['transp'], isNull);
    expect(data['events'], hasLength(1));
  });

  test('Moscow merges overlaps. Transparent marker and event, cancellation, same UID transparency update, retry', () async {
    const zone = 'Europe/Moscow';
    final w = window(90, zone);
    final events = load(file(studio(zone: ';TZID=$zone')));
    expect(events, hasLength(5));
    final r = await reviewDay(data, w, now: now);
    expect(r.busy, [(start: 1110, end: 1170)]);
    expect(r.transparent, 1);
    expect(r.warnings, contains('Смена, часы не указаны'));
    expect(r.gaps({'Смена'}), isEmpty);
    expect(r.gaps({}).map(planRange), ['19:30–21:00']);
    expect(r.instant(1170), DateTime.utc(2031, 12, 28, 16, 30));
    final shorter = await reviewDay(data, window(25, zone), now: now);
    expect(shorter.gaps({}).map(planRange), ['18:00–18:30', '19:30–21:00']);
    final old = events[2];
    final change = file(studio(zone: ';TZID=$zone', last: 'OPAQUE'));
    final dest = IcsDestination(data);
    final rows = change.review(dest.previous.reversed.toList());
    final row = rows.singleWhere((r) => r.allowed);
    expect(row.selected, false);
    expect(row.updateBusy, true);
    expect(row.prior!['id'], old['id']);
    row.selected = true;
    dest.apply(data, (file: change, rows: rows), null, uid);
    expect(data['events'], hasLength(5));
    expect(change.review(events).every((e) => !e.allowed), true);
    expect((await reviewDay(data, w, now: now)).gaps({}), isEmpty);
    await expectLater(
      DayPlanner(data, task).confirm(store, r, 1170, {}, uid, clock: () => now),
      throwsFormatException,
    );
  }, skip: !Platform.isWindows);

  test('Deadlines are not events, opaque dates block separately and a partial second never rounds to a gap', () async {
    final w = window();
    expect((await reviewDay(data, w, now: now)).gaps({}).single, (
      start: 1080,
      end: 1260,
    ));
    final events = load(file(['DTSTART;VALUE=DATE:20311228']));
    final day = await reviewDay(data, w, now: now);
    expect(day.busy, isEmpty);
    expect(day.gaps({}), isEmpty);
    events.single['icsImport'].remove('transp');
    expect(
      (await reviewDay(data, w, now: now)).blockers.single,
      contains('неизвестна'),
    );
    (data['events'] as List).clear();
    final after = load(
      file(['DTSTART:20311227T230000Z\nDTEND:20311228T193001Z']),
    );
    expect((await reviewDay(data, w, now: now)).busy.single.end, 1171);
    after.single['time'] = '10:00';
    expect((await reviewDay(data, w, now: now)).blockers, isNotEmpty);
    after.single['icsImport']['status'] = 'CANCELLED';
    expect((await reviewDay(data, w, now: now)).busy, isEmpty);
  });
  test('Ready, personal or accessible, open stage only. Recheck task, membership, day and workspace', () async {
    final project = <String, dynamic>{
      'id': 'p',
      'title': 'Монтаж',
      'members': ['me'],
      'stagesOn': true,
      'stages': <JsonObject>[
        {'id': 'a'},
        {
          'id': 'b',
          'predecessors': [
            {'projectId': 'p', 'stageId': 'a'},
          ],
        },
      ],
    };
    (data['projects'] as List).add(project);
    task.addAll({'projectId': 'p', 'stageId': 'b'});
    expect(readyTasks(data), isEmpty);
    task['stageId'] = 'a';
    expect(readyTasks(data), [task]);
    final r = await reviewDay(data, window(), now: now);
    final planner = DayPlanner(data, task);
    Future<void> fails() => expectLater(
      planner.confirm(store, r, 1080, {}, uid, clock: () => now),
      throwsFormatException,
    );
    task['status'] = 'done';
    await fails();
    task['status'] = 'todo';
    project['members'] = ['other'];
    await fails();
    project['members'] = ['me'];
    data['activeWs'] = 'another';
    await fails();
    data['activeWs'] = planner.space;
    task['title'] = 'Другая задача';
    await fails();
    task['title'] = 'Монтаж';
    await expectLater(
      planner.confirm(
        store,
        r,
        1080,
        {},
        uid,
        clock: () => DateTime.utc(2031, 12, 28, 18, 1),
      ),
      throwsFormatException,
    );
    load(file([studio().first]));
    await fails();
    expect(data['events'], hasLength(1));
  });

  test('One link through disk failure, retry, double confirm and restart. A second task respects that plan', () async {
    final path = Directory.fromUri(temp.uri.resolve('data/'));
    var real = await WorkspaceStore.open(path);
    try {
      data = real.document.data;
      (data['tasks'] as List).add(task);
      final old = jsonEncode(task);
      load(file(studio()));
      await real.save();
      final planner = DayPlanner(data, task);
      final r = await reviewDay(data, window(), now: now);
      Future<JsonObject> plan() =>
          planner.confirm(real, r, 1170, {}, uid, clock: () => now);
      final block = Directory.fromUri(path.uri.resolve('workspace.json.tmp/'))
        ..createSync();
      await expectLater(plan(), throwsFormatException);
      expect(existingPlan(data, 't'), isNull);
      block.deleteSync();
      final saving = plan();
      await expectLater(plan(), throwsFormatException);
      final event = await saving;
      expect(event['time'], '19:30–21:00 UTC');
      expect(event['taskPlan']['taskId'], 't');
      expect(jsonEncode(task), old);
      await real.close();
      real = await WorkspaceStore.open(path);
      data = real.document.data;
      expect(existingPlan(data, 't')!['id'], event['id']);
      final resumed = readyTasks(data).singleWhere((e) => e['id'] == 't');
      expect(resumed['due'], '2031-12-28');
      final again = await reviewDay(data, window(25), now: now);
      expect(again.gaps({}).map(planRange), ['18:00–18:30']);
      await expectLater(
        DayPlanner(
          data,
          resumed,
        ).confirm(real, again, 1080, {}, uid, clock: () => now),
        throwsFormatException,
      );
    } finally {
      await real.close();
    }
  });

  test(
    'The calendar may change while Windows resolves the time zone',
    () async {
      final r = await reviewDay(data, window(), now: now);
      final run = WorkspaceStore.runIsolated;
      final wait = Completer<void>();
      WorkspaceStore.runIsolated = <T>(FutureOr<T> Function() task) async {
        await wait.future;
        return task();
      };
      try {
        final saving = DayPlanner(
          data,
          task,
        ).confirm(store, r, 1080, {}, uid, clock: () => now);
        (data['events'] as List).add(<String, dynamic>{
          'start': '2031-12-28',
          'title': 'Смена',
        });
        wait.complete();
        await expectLater(saving, throwsFormatException);
        expect(existingPlan(data, 't'), isNull);
      } finally {
        WorkspaceStore.runIsolated = run;
      }
    },
  );

  test('Reimport cannot replace metadata after project access is lost', () {
    final project = <String, dynamic>{
      'id': 'p',
      'members': ['me'],
    };
    (data['projects'] as List).add(project);
    final e = load(file([studio().first])).single;
    e['projectId'] = 'p';
    final dest = IcsDestination(data);
    final source = file(['${studio().first}\nTRANSP:TRANSPARENT']);
    final row = source.review(dest.previous).single;
    expect(row.updateBusy, isTrue);
    row.selected = true;
    project['members'] = ['other'];
    expect(dest.mayUpdate(row), false);
    expect(
      () => dest.apply(data, (file: source, rows: [row]), null, uid),
      throwsStateError,
    );
    expect(e['icsImport']['transp'], 'OPAQUE');
  });

  test(
    'A planning window crossing a clock change must be split explicitly',
    () async {
      await expectLater(
        reviewDay(data, (
          day: '2027-03-28',
          zone: 'Europe/Berlin',
          start: 60,
          end: 240,
          minutes: 25,
        ), now: DateTime.utc(2027)),
        throwsFormatException,
      );
    },
    skip: !Platform.isWindows,
  );

  for (final size in [const Size(800, 650), const Size(1440, 900)]) {
    testWidgets(
      'Pick a task interval, cancel with Esc and confirm via keyboard at $size',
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
        await t.pumpWidget(
          MaterialApp(
            home: MediaQuery(
              data: MediaQueryData(size: size, disableAnimations: true),
              child: Scaffold(
                body: Builder(
                  builder: (ctx) => TextButton(
                    onPressed: () => showVectorDialog<Object>(
                      context: ctx,
                      builder: (_) =>
                          DayPlanDialog(store: store, initial: task),
                    ),
                    child: const Text('Подбор'),
                  ),
                ),
              ),
            ),
          ),
        );
        Future<void> tap(String title) async {
          await t.tap(find.text(title).hitTestable().first);
          await t.pumpAndSettle();
        }

        await tap('Подбор');
        await t.sendKeyEvent(LogicalKeyboardKey.escape);
        await t.pumpAndSettle();
        expect(data['events'], isEmpty);
        await tap('Подбор');
        // Use tomorrow, independent of the time the suite is launched.
        await t.tap(find.byTooltip('Следующий день'));
        await t.pumpAndSettle();
        await tap('18:00–21:00');
        await tap('90 мин');
        await t.pump(const Duration(milliseconds: 300));
        await t.pumpAndSettle();
        expect(t.takeException(), isNull);
        expect(find.text('18:00–19:30'), findsOneWidget);
        await t.sendKeyDownEvent(LogicalKeyboardKey.controlLeft);
        await t.sendKeyEvent(LogicalKeyboardKey.enter);
        await t.sendKeyUpEvent(LogicalKeyboardKey.controlLeft);
        await t.pumpAndSettle();
        expect(existingPlan(data, 't'), isNotNull);
        await tap('Подбор');
        expect(find.text('Задача уже запланирована'), findsOneWidget);
        await t.pumpWidget(const SizedBox());
      },
      skip: !Platform.isWindows,
    );
  }
}
