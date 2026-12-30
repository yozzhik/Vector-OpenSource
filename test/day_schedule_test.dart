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
import 'package:vector/features/overview/day_plan_dialog.dart';
import 'package:vector/shared/vector_dialog.dart';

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
    minutes: 1,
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
  List<DayRequest> requests(List<int> minutes) => [
    for (final (i, n) in minutes.indexed) (task: tasks[i], minutes: n),
  ];
  String id(String t) => 'ev-$t';
  Future<DaySchedule> preview([
    List<int> durations = const [25, 90, 30],
  ]) async => DaySchedule.preview(
    data,
    await reviewDay(data, win, now: now),
    {},
    requests(durations),
    id,
  );
  test('Moscow overlap, priority, partial fit and stale proposal, without changing deadlines', () async {
    const zone = 'Europe/Moscow';
    final last = busy('19:30', '20:00', zone: zone, type: 'TRANSPARENT');
    events.addAll([
      busy('18:30', '19:15', zone: zone),
      busy('19:00', '19:30', zone: zone),
      last,
    ]);
    final snapshot = jsonEncode(tasks);
    Future<DayReview> check() => reviewDay(data, (
      day: win.day,
      zone: zone,
      start: 1080,
      end: 1260,
      minutes: 90,
    ), now: now);
    final r = await check();
    final selected = requests([25, 90, 30]);
    final draft = DaySchedule.preview(data, r, {}, selected, id);
    expect(draft.placed.map((e) => planRange(e.range)), [
      '18:00–18:25',
      '19:30–21:00',
    ]);
    expect(draft.skipped.single.task, tasks[2]);
    final changed = DaySchedule.preview(data, r, {}, [
      selected.last,
      selected.first,
      (task: tasks[1], minutes: 65),
    ], id);
    expect(changed.placed.map((e) => planRange(e.range)), [
      '18:00–18:30',
      '19:30–19:55',
      '19:55–21:00',
    ]);
    last['localTransp'] = 'OPAQUE';
    await expectLater(
      draft.confirm(store, clock: () => now),
      throwsFormatException,
    );
    expect(store.saves, 0);
    final adjusted = DaySchedule.preview(data, await check(), {}, selected, id);
    expect(adjusted.skipped.single.task, tasks[1]);
    final saved = await adjusted.confirm(store, clock: () => now);
    expect(saved.map((e) => e['time']), [
      '18:00–18:25 Europe/Moscow',
      '20:00–20:30 Europe/Moscow',
    ]);
    expect(store.saves, 1);
    expect(jsonEncode(tasks), snapshot);
  }, skip: !Platform.isWindows);

  test(
    'Unverified hours, explicit workday markers and unknown availability',
    () async {
      events.add(<String, dynamic>{
        'title': 'Смена',
        'start': '28.12.2031',
        'time': '12:00',
      });
      expect((await preview()).placed, isEmpty);
      events.single['time'] = '';
      expect((await preview()).placed, isEmpty);
      events.single['localTransp'] = 'TRANSPARENT';
      final r = await reviewDay(data, win, now: now);
      expect(
        DaySchedule.preview(data, r, {'Смена'}, requests([25]), id).placed,
        isEmpty,
      );
      events.add(busy('18:00', '19:00', type: 'UNKNOWN'));
      final p = await preview();
      expect(p.placed.first.range.start, 1140);
      expect(p.review.warnings.join(), contains('Уточните'));
      expect(p.review.markers, contains('Смена'));
      await expectLater(
        p.confirm(store, clock: () => DateTime.utc(2031, 12, 28, 19, 1)),
        throwsFormatException,
      );
    },
  );

  test('The last task losing access, its dependencies or status prevents the whole batch', () async {
    final b = <String, dynamic>{'id': 'b'};
    final project = <String, dynamic>{
      'id': 'p',
      'title': 'Тест',
      'members': ['me'],
      'stagesOn': true,
      'stages': <JsonObject>[
        {'id': 'a'},
        b,
      ],
    };
    (data['projects'] as List).add(project);
    tasks.last.addAll({'projectId': 'p', 'stageId': 'b'});
    final p = await preview();
    Future<void> reject() async {
      await expectLater(
        p.confirm(store, clock: () => now),
        throwsFormatException,
      );
      expect(events, isEmpty);
      expect(store.saves, 0);
    }

    project['members'] = ['other'];
    await reject();
    project['members'] = ['me'];
    b['predecessors'] = [
      {'projectId': 'p', 'stageId': 'a'},
    ];
    await reject();
    b.remove('predecessors');
    tasks.last['status'] = 'done';
    await reject();
    tasks.last['status'] = 'todo';
    tasks.last['assignee'] = 'other';
    await reject();
    tasks.last.remove('assignee');
    data['activeWs'] = 'w2';
    await reject();
  });

  test('A meeting added while resolving the zone cancels the write, old blocks survive', () async {
    final first = await preview([25]);
    final earlier = (await first.confirm(store, clock: () => now)).single;
    final snapshot = jsonEncode(earlier);
    expect(unplannedTasks(data), isNot(contains(tasks.first)));
    final p = DaySchedule.preview(
      data,
      await reviewDay(data, win, now: now),
      {},
      requests([1, 25, 30]).skip(1).toList(),
      id,
    );
    expect(p.placed.first.range.start, 1105);
    final run = WorkspaceStore.runIsolated, gate = Completer<void>();
    WorkspaceStore.runIsolated = <T>(FutureOr<T> Function() task) async {
      await gate.future;
      return task();
    };
    try {
      final pending = p.confirm(store, clock: () => now);
      events.add(busy('18:25', '18:50'));
      gate.complete();
      await expectLater(pending, throwsFormatException);
      expect(events, hasLength(2));
      expect(jsonEncode(earlier), snapshot);
    } finally {
      WorkspaceStore.runIsolated = run;
    }
  });

  test('Bounded requests, duplicate tasks and colliding block IDs', () async {
    (data['tasks'] as List).clear();
    seed(store, 21);
    final r = await reviewDay(data, win, now: now);
    final one = requests([25]).single;
    for (final invalid in [
      <DayRequest>[],
      [one, one],
      requests([0]),
      requests([1441]),
      requests(List.filled(21, 1)),
    ]) {
      expect(
        () => DaySchedule.preview(data, r, {}, invalid, id),
        throwsFormatException,
      );
    }
    expect((await preview(List.filled(20, 9))).placed.length, 20);
    final conflict = DaySchedule.preview(
      data,
      r,
      {},
      requests([10, 10]),
      (_) => 'duplicate',
    );
    await expectLater(
      conflict.confirm(store, clock: () => now),
      throwsFormatException,
    );
    expect(events, isEmpty);
  });

  test('Disk refusal, retry, competing confirmations and restart leave exactly one set', () async {
    final temp = Directory.systemTemp.createTempSync('schedule_');
    var real = await WorkspaceStore.open(temp);
    try {
      seed(real);
      events.add(busy('18:30', '19:30'));
      final old = jsonEncode(tasks);
      await real.save();
      final p = await preview(), concurrent = await preview();
      final block = Directory.fromUri(temp.uri.resolve('workspace.json.tmp/'))
        ..createSync();
      await expectLater(
        p.confirm(real, clock: () => now),
        throwsFormatException,
      );
      expect(events, hasLength(1));
      block.deleteSync();
      final saving = p.confirm(real, clock: () => now);
      await expectLater(
        p.confirm(real, clock: () => now),
        throwsFormatException,
      );
      final saved = await saving;
      expect(saved.map((e) => e['id']), ['ev-t0', 'ev-t1']);
      await expectLater(
        concurrent.confirm(real, clock: () => now),
        throwsFormatException,
      );
      await real.close();
      real = await WorkspaceStore.open(temp);
      final fresh = real.document.data;
      expect(fresh['events'], hasLength(3));
      expect(unplannedTasks(fresh).single['id'], 't2');
      expect(existingPlan(fresh, 't1')!['time'], '19:30–21:00 UTC');
      expect(jsonEncode(fresh['tasks']), old);
    } finally {
      await real.close();
      temp.deleteSync(recursive: true);
    }
  });
  for (final size in [const Size(1440, 900), const Size(800, 650)]) {
    testWidgets(
      'Keyboard review, change order, remove, stale calendar and recalculate at $size',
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
        final d = DateTime.now()
            .add(const Duration(days: 1))
            .toIso8601String()
            .substring(0, 10);
        final late = busy(
          '19:30',
          '20:00',
          zone: 'Europe/Moscow',
          day: d,
          type: 'TRANSPARENT',
        );
        events.addAll([
          busy('18:30', '19:30', zone: 'Europe/Moscow', day: d),
          late,
        ]);
        await t.pumpWidget(
          MaterialApp(
            home: MediaQuery(
              data: MediaQueryData(size: size, disableAnimations: true),
              child: Scaffold(
                body: Builder(
                  builder: (ctx) => TextButton(
                    onPressed: () => showVectorDialog<int>(
                      context: ctx,
                      builder: (_) => DayScheduleDialog(store: store),
                    ),
                    child: const Text('Открыть'),
                  ),
                ),
              ),
            ),
          ),
        );
        Future<void> tap(Finder f) async {
          await t.tap(f.hitTestable().first);
          await t.pumpAndSettle();
        }

        Future<void> press() async {
          await t.sendKeyDownEvent(LogicalKeyboardKey.controlLeft);
          await t.sendKeyEvent(LogicalKeyboardKey.enter);
          await t.sendKeyUpEvent(LogicalKeyboardKey.controlLeft);
          await t.pumpAndSettle();
        }

        await tap(find.text('Открыть'));
        await tap(find.text('Монтаж 0'));
        await t.sendKeyEvent(LogicalKeyboardKey.escape);
        await t.pumpAndSettle();
        expect(store.saves, 0);
        await tap(find.text('Открыть'));
        await tap(find.byTooltip('Следующий день'));
        await tap(find.text('18:00–21:00'));
        for (int i = 0; i < 3; i++) {
          await tap(find.text('Монтаж $i'));
        }
        await tap(find.byTooltip('Выше · 2'));
        await tap(find.byTooltip('Ниже · 1'));
        final fields = find.byWidgetPredicate(
          (w) => w is TextField && w.decoration?.labelText == 'Мин',
        );
        await t.enterText(fields.at(1), '90');
        await t.enterText(fields.at(2), '30');
        await t.pumpAndSettle();
        await press();
        expect(find.text('18:00–18:25'), findsOneWidget);
        expect(find.text('19:30–21:00'), findsOneWidget);
        expect(find.text('Вне плана · 1'), findsOneWidget);
        expect(store.saves, 0);
        late['localTransp'] = 'OPAQUE';
        await press();
        expect(find.text('Пересчитать'), findsOneWidget);
        expect(t.widget<TextField>(fields.at(1)).controller!.text, '90');
        await tap(find.text('Пересчитать'));
        expect(find.text('20:00–20:30'), findsOneWidget);
        await tap(find.text('Изменить'));
        await tap(find.byTooltip('Исключить · 2'));
        await press();
        await press();
        expect(store.saves, 1);
        expect(existingPlan(data, 't1'), isNull);
        expect(existingPlan(data, 't2')!['time'], '20:00–20:30 Europe/Moscow');
        expect(t.takeException(), isNull);
        await t.pumpWidget(const SizedBox());
      },
      skip: !Platform.isWindows,
    );
  }
  testWidgets(
    'A scrolled queue keeps edited minutes. Removed tasks are unavailable, never silently skipped.',
    (t) async {
      (data['tasks'] as List).clear();
      seed(store, 21);
      t.view.devicePixelRatio = 1;
      t.view.physicalSize = const Size(800, 650);
      addTearDown(t.view.resetPhysicalSize);
      addTearDown(t.view.resetDevicePixelRatio);
      await t.pumpWidget(
        MaterialApp(
          home: Scaffold(body: DayScheduleDialog(store: store)),
        ),
      );
      await t.pumpAndSettle();
      ScrollController rows(double extent) => t
          .widget<ListView>(
            find.byWidgetPredicate(
              (w) => w is ListView && w.itemExtent == extent,
            ),
          )
          .controller!;
      final fields = find.byWidgetPredicate(
        (w) => w is TextField && w.decoration?.labelText == 'Мин',
      );
      for (var i = 0; i < 20; i++) {
        final list = rows(54);
        list.jumpTo((i * 54.0).clamp(0, list.position.maxScrollExtent));
        await t.pumpAndSettle();
        await t.tap(find.text('Монтаж $i').hitTestable().first);
        await t.pumpAndSettle();
        if (i == 0) {
          await t.enterText(fields.first, '37');
          await t.pumpAndSettle();
        }
      }
      expect(find.text('20 / 20'), findsOneWidget);
      rows(66).jumpTo(0);
      await t.pumpAndSettle();
      expect(t.widget<TextField>(fields.first).controller!.text, '37');
      tasks.first['status'] = 'done';
      store.updates.add(null);
      await t.pumpAndSettle();
      expect(find.textContaining('Недоступна'), findsOneWidget);
      expect(find.text('Монтаж 0'), findsNothing);
      expect(store.saves, 0);
      expect(t.takeException(), isNull);
      await t.pumpWidget(const SizedBox());
    },
  );
}
