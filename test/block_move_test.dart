import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:vector/data/vector_document.dart';
import 'package:vector/data/workspace_store.dart';
import 'package:vector/domain/day_plan.dart';
import 'package:vector/domain/event_time.dart';
import 'package:vector/features/calendar/events_page.dart';

class _Local extends Fake implements WorkspaceStore {
  @override
  final document = VectorDocument.decode('{"projects":[],"tasks":[]}');
  @override
  Stream<void> get changes => updates.stream;
  final updates = StreamController<void>.broadcast();
  int saves = 0;
  @override
  Future<void> save() async {
    saves++;
  }
}

void main() {
  late _Local store;
  late JsonObject data;
  late List events;
  late List<JsonObject> tasks;
  final now = DateTime.utc(2031, 12, 28, 8);
  const win = (
    day: '2031-12-28',
    zone: 'UTC',
    start: 1080,
    end: 1260,
    minutes: 25,
  );
  void seed(WorkspaceStore local, [int n = 3]) {
    data = local.document.data;
    events = data['events'] as List;
    tasks = List.generate(
      n,
      (i) => <String, dynamic>{
        'id': 't$i',
        'status': 'todo',
        'title': 'Монтаж $i',
        'list': 'personal',
        'priority': i == 0 ? 'high' : 'med',
        'due': '2031-12-27',
        'order': i,
        'subs': [],
        'comments': [],
      },
    );
    (data['tasks'] as List).addAll(tasks);
  }

  setUp(() {
    store = _Local();
    seed(store);
    addTearDown(store.updates.close);
  });
  JsonObject busy(
    String a,
    String b, {
    String zone = 'UTC',
    String type = 'OPAQUE',
    String day = '2031-12-28',
  }) => <String, dynamic>{
    'title': 'Студия',
    'localTransp': type,
    ...resolveHours((
      start: day,
      end: day,
      allDay: false,
      begin: a,
      finish: b,
      zone: zone,
    )),
  };

  Future<void> prepare(
    WorkspaceStore local, {
    String zone = 'UTC',
    String day = '2031-12-28',
  }) async {
    final w = (
      day: day,
      zone: zone,
      start: win.start,
      end: win.end,
      minutes: 25,
    );
    events.add(busy('18:30', '19:30', zone: zone, day: day));
    for (final (i, start) in [1080, 1170].indexed) {
      final r = await reviewDay(data, w, now: DateTime.utc(2020));
      await DayPlanner(data, tasks[i]).confirm(
        local,
        r,
        start,
        {},
        () => i == 0 ? 'A' : 'B',
        clock: () => DateTime.utc(2020),
      );
    }
    events[1]['note'] = 'Уточнить цитаты';
  }

  BlockMove open() =>
      BlockMove.open(EventEdit(data, events[1], 'A'), tasks.first)!;
  DateTime clock() => now;
  Future<MovePreview> check(BlockMove move, int start) =>
      move.preview(store, win.day, start, clock: clock);

  test('Moscow A may overlap itself but not B, opaque, unknown or inaccessible meetings', () async {
    await prepare(store, zone: 'Europe/Moscow');
    final before = jsonEncode(tasks),
        b = jsonEncode(events[2]),
        m = jsonEncode(events.first);
    final move = open();
    for (final start in [1086, 1170, 1194]) {
      final result = await check(move, start);
      expect(result.problem, contains('Пересечение'));
      await expectLater(
        move.confirm(store, result, clock: clock),
        throwsFormatException,
      );
    }
    final unknown = busy(
      '18:10',
      '18:15',
      zone: 'Europe/Moscow',
      type: 'UNKNOWN',
    )..addAll({'projectId': 'deleted', 'title': 'Частная встреча'});
    events.add(unknown);
    final blocked = await check(move, 1085);
    expect(blocked.problem, isNotNull);
    expect(blocked.review.warnings.join(), isNot(contains('Частная')));
    expect(visibleCalendarEvents(data), isNot(contains(unknown)));
    unknown['localTransp'] = 'TRANSPARENT';
    final r = await check(move, 1085);
    expect(r.problem, isNull);
    final a = await move.confirm(store, r, clock: clock);
    expect(a['id'], 'A');
    expect(a['note'], 'Уточнить цитаты');
    expect(a['time'], '18:05–18:30 Europe/Moscow');
    expect(a['taskPlan'], {
      'taskId': 't0',
      'from': '2031-12-28T15:05:00.000Z',
      'until': '2031-12-28T15:30:00.000Z',
      'zone': 'Europe/Moscow',
    });
    expect(events.length, 4);
    expect(jsonEncode(tasks), before);
    expect(jsonEncode(events[2]), b);
    expect(jsonEncode(events.first), m);
  }, skip: !Platform.isWindows);

  test('No implicit swap or bulk exclusion of matching tasks. Ambiguous source IDs refused', () async {
    await prepare(store);
    events[2]['taskPlan']['taskId'] = 't0';
    final move = open();
    expect((await check(move, 1170)).problem, isNotNull);
    events.add(JsonObject.of(events[1]));
    expect(
      BlockMove.open(EventEdit(data, events[1], 'A'), tasks.first),
      isNull,
    );
    await expectLater(check(move, 1085), throwsFormatException);
    events.removeLast();
    events[1]['taskPlan']['from'] = '2031-12-28T18:05:00.000Z';
    expect(
      BlockMove.open(EventEdit(data, events[1], 'A'), tasks.first),
      isNull,
    );
  });

  test('New occupancy, changed source, deadline, access, workspace and task status invalidate the proposal', () async {
    final p = <String, dynamic>{
      'id': 'p',
      'title': 'Студия',
      'members': ['me'],
      'stagesOn': true,
      'stages': <JsonObject>[
        {'id': 'one'},
        {'id': 'two'},
      ],
    };
    (data['projects'] as List).add(p);
    tasks.first.addAll({'projectId': 'p', 'stageId': 'two'});
    await prepare(store);
    final move = open(), r = await check(move, 1085);
    final ws = data['activeWs'];
    Future<void> fail() async {
      final before = jsonEncode(events);
      await expectLater(
        move.confirm(store, r, clock: clock),
        throwsFormatException,
      );
      expect(jsonEncode(events), before);
      expect(store.saves, 2);
    }

    events.add(busy('18:20', '18:30'));
    await fail();
    events.removeLast();
    tasks.first['status'] = 'done';
    await fail();
    tasks.first['status'] = 'todo';
    tasks.first['due'] = '2032-01-01';
    await fail();
    tasks.first['due'] = '2031-12-27';
    data['activeWs'] = 'other';
    await fail();
    data['activeWs'] = ws;
    p['members'] = ['other'];
    await fail();
    p['members'] = ['me'];
    p['stages'][1]['predecessors'] = [
      {'projectId': 'p', 'stageId': 'one'},
    ];
    await fail();
    p['stages'][1].remove('predecessors');
    events[1]['taskPlan']['until'] = '2031-12-28T18:20:00.000Z';
    await fail();
    events.removeAt(1);
    await fail();
  });

  test(
    'A meeting added during zone lookup also invalidates the move',
    () async {
      await prepare(store);
      final move = open(), r = await check(move, 1085);
      final run = WorkspaceStore.runIsolated, gate = Completer<void>();
      WorkspaceStore.runIsolated = <T>(FutureOr<T> Function() task) async {
        await gate.future;
        return task();
      };
      try {
        final saving = move.confirm(store, r, clock: clock);
        events.add(busy('18:25', '18:30'));
        gate.complete();
        await expectLater(saving, throwsFormatException);
        expect(events[1]['time'], '18:00–18:25 UTC');
      } finally {
        WorkspaceStore.runIsolated = run;
      }
    },
  );

  test('Unknown day, explicit transparent marker, day change and exact midnight end', () async {
    await prepare(store);
    const date = '2032-01-01';
    final old = <String, dynamic>{'title': 'Смена', 'start': date, 'end': date};
    events.add(old);
    final move = open();
    Future<MovePreview> midnight() =>
        move.preview(store, date, 1415, clock: clock);
    expect((await midnight()).problem, contains('неизвестна'));
    await expectLater(
      move.preview(store, date, 1416, clock: clock),
      throwsFormatException,
    );
    await expectLater(check(move, 1080), throwsFormatException);
    old['localTransp'] = 'TRANSPARENT';
    final r = await midnight();
    expect(r.problem, isNull);
    expect(r.review.warnings.single, contains('часы не указаны'));
    final changed = await move.confirm(store, r, clock: clock);
    expect(changed['time'], '23:35–24:00 UTC');
    expect(changed['end'], date);
    expect(changed['taskPlan']['until'], '2032-01-02T00:00:00.000Z');
    expect(open().original.minutes, 25);
  });

  test('DST gaps and folds rejected, ordinary days keep local hours and actual duration', () async {
    await prepare(store, zone: 'Europe/Berlin');
    final move = open();
    for (final day in ['2032-03-28', '2032-10-31']) {
      await expectLater(
        move.preview(store, day, 130, clock: clock),
        throwsFormatException,
      );
    }
    final r = await move.preview(store, '2032-04-04', 540, clock: clock);
    final result = await move.confirm(store, r, clock: clock);
    expect(result['taskPlan']['from'], '2032-04-04T07:00:00.000Z');
    expect(result['taskPlan']['until'], '2032-04-04T07:25:00.000Z');
  }, skip: !Platform.isWindows);

  test('Disk refusal restores source. Retry, double confirm and restart preserve identity and task fields', () async {
    final temp = Directory.systemTemp.createTempSync('vector_move_');
    var real = await WorkspaceStore.open(temp);
    try {
      seed(real);
      await prepare(real);
      await real.save();
      final original = jsonEncode(events);
      final previous = jsonEncode(tasks);
      final move = open();
      final r = await move.preview(real, win.day, 1085, clock: clock);
      final block = Directory.fromUri(temp.uri.resolve('workspace.json.tmp/'))
        ..createSync();
      await expectLater(
        move.confirm(real, r, clock: clock),
        throwsFormatException,
      );
      expect(jsonEncode(events), original);
      expect(
        jsonEncode(
          jsonDecode(
            File.fromUri(temp.uri.resolve('workspace.json')).readAsStringSync(),
          )['events'],
        ),
        original,
      );
      block.deleteSync();
      final first = move.confirm(real, r, clock: clock);
      await expectLater(
        move.confirm(real, r, clock: clock),
        throwsFormatException,
      );
      await first;
      await expectLater(
        move.confirm(real, r, clock: clock),
        throwsFormatException,
      );
      final after = jsonEncode(events);
      await real.close();
      real = await WorkspaceStore.open(temp);
      expect(jsonEncode(real.document.data['events']), after);
      expect(jsonEncode(real.document.data['tasks']), previous);
      expect(existingPlan(real.document.data, 't0')!['id'], 'A');
      expect(
        existingPlan(real.document.data, 't0')!['time'],
        '18:05–18:30 UTC',
      );
    } finally {
      await real.close();
      temp.deleteSync(recursive: true);
    }
  });

  test('Civil dates precede exact instants, then unverified times', () async {
    await prepare(store);
    events.addAll([
      <String, dynamic>{'title': 'No zone', 'start': win.day, 'time': '07:05'},
      <String, dynamic>{
        'title': 'Смена',
        'start': win.day,
        'icsImport': {'allDay': true},
      },
      <String, dynamic>{
        'title': 'Berlin',
        'start': win.day,
        'icsImport': {'from': '2031-12-28T17:55:00.000Z'},
      },
    ]);
    final sorted = visibleCalendarEvents(data).toList()
      ..sort(compareCalendarEvents);
    expect(sorted.map((e) => e['title']), [
      'Смена',
      'Berlin',
      'Монтаж 0',
      'Студия',
      'Монтаж 1',
      'No zone',
    ]);
    expect(events.first['title'], 'Студия');
  });
  for (final size in [const Size(1440, 900), const Size(800, 650)]) {
    testWidgets('Block card, cancel and conflict, Ctrl+Enter at $size', (
      t,
    ) async {
      final run = WorkspaceStore.runIsolated;
      WorkspaceStore.runIsolated = <T>(FutureOr<T> Function() task) async =>
          task();
      t.view.devicePixelRatio = 1;
      t.view.physicalSize = size;
      t.platformDispatcher.accessibilityFeaturesTestValue =
          const FakeAccessibilityFeatures(disableAnimations: true);
      addTearDown(() {
        WorkspaceStore.runIsolated = run;
        t.view.resetDevicePixelRatio();
        t.view.resetPhysicalSize();
        t.platformDispatcher.clearAccessibilityFeaturesTestValue();
      });
      final d = BlockMove.isoDate(DateTime.now().add(const Duration(days: 2)));
      await prepare(store, zone: 'Europe/Moscow', day: d);
      final snapshot = jsonEncode(tasks), initial = jsonEncode(events);
      Future<void> openCard() async {
        await t.pumpWidget(
          MaterialApp(
            key: UniqueKey(),
            home: Scaffold(
              body: EventsPage(
                store: store,
                initialEventId: 'A',
                revision: 0,
                openTask: (_) {},
              ),
            ),
          ),
        );
        await t.pumpAndSettle();
        expect(find.text('Открыть задачу'), findsOneWidget);
        await t.tap(find.text('Перенести блок').hitTestable().first);
        await t.pumpAndSettle();
        expect(find.textContaining('Срок задачи не меняется'), findsOneWidget);
      }

      Future<void> settle() async {
        await t.pump(const Duration(milliseconds: 200));
        await t.pumpAndSettle();
      }

      await openCard();
      await t.tap(find.text('+5 мин'));
      await settle();
      expect(find.text('18:05–18:30'), findsOneWidget);
      await t.sendKeyEvent(LogicalKeyboardKey.escape);
      await t.pumpAndSettle();
      expect(find.text('Сохранить перенос'), findsNothing);
      expect(jsonEncode(events), initial);
      expect(store.saves, 2);
      await openCard();
      final field = find.byType(TextField).hitTestable().first;
      await t.enterText(field, '19:30');
      await settle();
      expect(find.textContaining('Пересечение ·'), findsOneWidget);
      await t.tap(find.text('Сохранить перенос'));
      await settle();
      expect(jsonEncode(events), initial);
      await t.enterText(field, '18:05');
      await settle();
      expect(find.text('Пересечений в календаре нет.'), findsOneWidget);
      await t.sendKeyDownEvent(LogicalKeyboardKey.controlLeft);
      await t.sendKeyEvent(LogicalKeyboardKey.enter);
      await t.sendKeyUpEvent(LogicalKeyboardKey.controlLeft);
      await t.pumpAndSettle();
      expect(events.length, 3);
      expect(events[1]['time'], '18:05–18:30 Europe/Moscow');
      expect(events[1]['id'], 'A');
      expect(jsonEncode(tasks), snapshot);
      expect(store.saves, 3);
      await t.pumpWidget(const SizedBox());
    }, skip: !Platform.isWindows);
  }
  testWidgets('Project calendar drag changes only the deadline', (t) async {
    t.view.devicePixelRatio = 1;
    t.view.physicalSize = const Size(1440, 900);
    addTearDown(() {
      t.view.resetPhysicalSize();
      t.view.resetDevicePixelRatio();
    });
    final today = DateTime.now();
    String day(int i) =>
        BlockMove.isoDate(DateTime(today.year, today.month, i));
    tasks[0]['due'] = day(8);
    events.add({
      'id': 'A',
      'title': 'Монтаж 0',
      'start': day(8),
      'end': day(8),
      'time': '18:00–18:25 UTC',
      'taskPlan': {'taskId': 't0'},
    });
    final before = jsonEncode(events);
    await t.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: EventsPage(
            store: store,
            revision: 0,
            tabMode: true,
            openTask: (_) {},
          ),
        ),
      ),
    );
    await t.pumpAndSettle();
    expect(
      find.textContaining('Изменить срок · перетащите строку'),
      findsOneWidget,
    );
    final row = find.byType(Draggable<JsonObject>).hitTestable().first;
    final target = find.byKey(ValueKey('calendar-day:${day(9)}'));
    final start = t.getCenter(row);
    await t.dragFrom(start, t.getCenter(target) - start);
    await t.pumpAndSettle();
    expect(tasks[0]['due'], day(9));
    expect(jsonEncode(events), before);
    expect(store.saves, 1);
    await t.pumpWidget(const SizedBox());
  });
}
