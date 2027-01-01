import 'package:flutter/gestures.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:vector/core/updates/updates.dart' show vectorSaveBeforeUpdate;
import 'package:vector/domain/event_time.dart';
import 'package:vector/features/calendar/event_dialog.dart';
import 'package:vector/features/calendar/events_page.dart';
import 'package:vector/features/overview/overview_tasks.dart';
import 'package:vector/features/projects/projects.dart' show createProject;

import 'support/workspace_probe.dart';

void main() => windowsFocusTests('Calendar from Home', (p) async {
  final t = p.t, mode = p.mode, store = p.store, data = store.document.data;
  final now = DateTime.now();
  final day = isoDay(now);
  final tomorrow = isoDay(DateTime(now.year, now.month, now.day + 1));
  data['projects'] = [
    createProject(title: 'Студия', color: '#f2a66c', stages: false)
      ..['id'] = 'studio',
  ];
  const target = 'Отправить макет';
  data['tasks'] = [
    for (var i = 0; i < 4000; i++)
      <String, dynamic>{
        'id': 't$i',
        'projectId': 'studio',
        'title': i == 0 ? target : 'Проверить дорожку $i',
        'assignee': 'me',
        'order': i + 1,
        'priority': i == 0 ? 'high' : 'low',
        'status': i > 225 && i < 240 ? 'done' : 'todo',
        'comments': [],
        'subs': [],
        'desc': '',
        'due': i < 240
            ? day
            : isoDay(DateTime(now.year, now.month + 2, 1 + i % 90)),
      },
  ];
  data['events'] = [
    for (final (i, pair) in const [
      ('09:00', '09:45', 'Встреча с командой'),
      ('09:30', '10:15', 'Проба звука'),
      ('11:00', '11:30', 'Согласование афиши'),
      ('13:00', '13:30', 'Обед'),
      ('14:00', '14:30', 'Созвон со студией'),
      ('15:00', '15:30', 'Прослушивание'),
      ('16:00', '17:00', 'Репетиция'),
    ].indexed)
      <String, dynamic>{
        'id': 'ev$i',
        'title': pair.$3,
        'localTransp': 'OPAQUE',
        ...resolveHours((
          start: day,
          end: day,
          allDay: false,
          begin: pair.$1,
          finish: pair.$2,
          zone: 'UTC',
        )),
      },
  ];
  store.localTabs[data['activeWs']] = <String, dynamic>{
    'active': 0,
    'tabs': [
      {
        'position': 0,
        'history': [
          {'page': 'home'},
        ],
      },
    ],
    'appearance': {'scale': p.narrow ? 150 : 100},
  };
  final overflow = p.key('calendar-overflow:$day');
  final query = p.key('agenda-query');
  final page = find.byType(EventsPage);
  Future<void> reveal(Finder f) async {
    if (f.hitTestable().evaluate().isEmpty) {
      await t.ensureVisible(f);
      await t.pumpAndSettle();
    }
    expect(f.hitTestable(), findsOneWidget);
  }

  Future<void> tap(Finder f) async {
    await reveal(f);
    await t.tap(f, kind: PointerDeviceKind.mouse);
    await t.pumpAndSettle(const Duration(milliseconds: 16));
  }

  Future<void> menu(Finder f) async {
    await reveal(f);
    await t.tap(
      f,
      kind: PointerDeviceKind.mouse,
      buttons: kSecondaryMouseButton,
    );
    await t.pumpAndSettle();
  }

  Future<void> openDay(int n) async {
    if (overflow.hitTestable().evaluate().isEmpty) {
      await Scrollable.ensureVisible(t.element(overflow), alignment: .8);
      await t.pumpAndSettle();
    }
    await reveal(overflow);
    if (n == 0) await p.shot('month');
    final watch = Stopwatch()..start();
    await t.tap(overflow, kind: PointerDeviceKind.mouse);
    await t.pump();
    final first = watch.elapsedMicroseconds;
    await t.pumpAndSettle(const Duration(milliseconds: 16));
    final ready = watch.elapsedMicroseconds;
    final direct = query.evaluate().isNotEmpty;
    final built = find.textContaining('Проверить дорожку').evaluate().length;
    if (n == 0) await p.shot('overflow');
    expect(direct, isTrue);
    expect(built, lessThan(40));
    expect(query, findsOneWidget);
    debugPrint(
      'OPEN $mode n=$n first=$first ready=$ready total=$ready direct=$direct built=$built',
    );
  }

  await p.start();
  await p.shot('home');
  await tap(find.byTooltip('События').first);
  await openDay(0);
  await p.shot('day');
  for (int n = 1; n < 10; n++) {
    await p.tap(p.key('agenda-back'));
    await openDay(n);
  }
  const title = 'Показать версию клиенту';
  await tap(p.key('agenda-create'));
  final titleField = find
      .descendant(
        of: find.byType(EventDialog),
        matching: find.byType(TextField),
      )
      .first;
  await t.enterText(titleField, title);
  expect(p.key('event-begin'), findsOneWidget);
  await t.enterText(p.key('event-begin'), '11:15');
  await t.enterText(p.key('event-finish'), '12:00');
  await tap(p.key('event-zone'));
  await p.tap(find.text('UTC').last);
  for (var i = 0; i < 80 && p.key('event-overlap').evaluate().isEmpty; i++) {
    await t.pump(const Duration(milliseconds: 35));
  }
  expect(p.key('event-overlap'), findsOneWidget);
  expect(find.textContaining('Согласование афиши').last, findsOneWidget);
  await p.shot('edit');
  await p.combo(LogicalKeyboardKey.enter);
  for (
    var i = 0;
    i < 80 && find.byType(EventDialog).evaluate().isNotEmpty;
    i++
  ) {
    await t.pump(const Duration(milliseconds: 50));
  }
  await t.pumpAndSettle();
  await p.shot('saved');
  expect((data['events'] as List), hasLength(8));
  expect(data['events'].last['start'], day);
  expect(data['events'].last['time'], '11:15–12:00 UTC');
  expect(p.key('calendar-overlap:ev0'), findsOneWidget);
  expect(p.key('calendar-overlap:ev1'), findsOneWidget);
  expect(p.key('calendar-overlap:ev2'), findsOneWidget);
  await tap(p.key('agenda-filter-2'));
  final task = find.text(target).first;
  await menu(task);
  await p.shot('menu');
  final quick = p.key('pick-due-tomorrow');
  expect(quick, findsOneWidget);
  await tap(quick);
  final undo = find.widgetWithText(SnackBarAction, 'Отменить');
  Future<void> waitFor(Finder f) async {
    for (var i = 0; i < 80 && f.hitTestable().evaluate().isEmpty; i++) {
      await t.pump(const Duration(milliseconds: 40));
    }
    await t.pumpAndSettle();
    expect(f.hitTestable(), findsOneWidget);
  }

  await waitFor(undo);
  await p.shot('moved');
  expect(data['tasks'][0]['due'], tomorrow);
  expect(
    (data['tasks'] as List).where((row) => row['due'] == tomorrow),
    hasLength(1),
  );
  await tap(undo);
  await waitFor(task);
  await vectorSaveBeforeUpdate!();
  expect(data['tasks'][0]['due'], day);
  await p.shot('undo');
  await p.combo(LogicalKeyboardKey.keyF);
  await t.enterText(query, 'Проверить дорожку');
  await t.pumpAndSettle();
  final list = find.descendant(of: page, matching: find.byType(ListView)).first;
  await t.drag(list, const Offset(0, -510));
  await t.pumpAndSettle();
  double offset() => t.widget<ListView>(list).controller!.offset;
  final position = offset();
  expect(position, greaterThan(240));
  await t.pumpAndSettle();
  await p.shot('scroll');
  if (p.narrow) {
    await p.tap(find.byTooltip('Свернуть или развернуть панель').first);
  }
  await p.shot('navigation');
  if (find.text('Студия').hitTestable().evaluate().isEmpty) {
    await Scrollable.ensureVisible(
      t.element(find.text('Студия').last),
      alignment: .5,
    );
    await t.pumpAndSettle();
  }
  await p.tap(find.text('Студия').hitTestable().first);
  expect(page, findsNothing);
  await tap(find.byTooltip('События').first);
  await p.shot('return');
  debugPrint(
    'RETURN $mode selected=${t.state<EventsPageState>(page).selected} full=${query.evaluate().length}',
  );
  expect(query, findsOneWidget);
  expect(p.field(query).controller!.text, 'Проверить дорожку');
  expect(offset(), closeTo(position, 1));
  debugPrint('SCROLL $mode start=$position end=${offset()}');
  expect(t.state<EventsPageState>(page).selected, day);
  await vectorSaveBeforeUpdate!();
  await p.restart(diaryClock: DateTime.now);
  await p.shot('restart');
  expect(p.store.document.data['tasks'][0]['due'], day);
  expect(query, findsOneWidget);
  expect(p.field(query).controller!.text, isEmpty);
  expect(task, findsOneWidget);
  expect(t.state<EventsPageState>(page).selected, day);
  expect((p.store.document.data['events'] as List), hasLength(8));
  await tap(p.key('agenda-filter-3'));
  await t.enterText(query, '239');
  await t.pumpAndSettle();
  expect(find.text('Проверить дорожку 239'), findsOneWidget);
  await p.shot('last');
  await p.esc();
  await tap(p.key('agenda-filter-2'));
  // Enter from the search result, Tab to the date action, Shift+F10.
  await p.combo(LogicalKeyboardKey.keyF);
  await t.enterText(query, target);
  await t.pumpAndSettle();
  await t.testTextInput.receiveAction(TextInputAction.search);
  await t.pumpAndSettle();
  final row = t.widget<InkWell>(p.key('calendar-entry:task:t0'));
  expect(row.focusNode!.hasPrimaryFocus, isTrue);
  await p.tab();
  await p.shot('focus');
  await t.sendKeyDownEvent(
    LogicalKeyboardKey.shiftLeft,
    physicalKey: PhysicalKeyboardKey.shiftLeft,
  );
  await t.sendKeyEvent(
    LogicalKeyboardKey.f10,
    physicalKey: PhysicalKeyboardKey.f10,
  );
  await t.sendKeyUpEvent(
    LogicalKeyboardKey.shiftLeft,
    physicalKey: PhysicalKeyboardKey.shiftLeft,
  );
  await t.pumpAndSettle();
  expect(quick, findsOneWidget);
  await p.shot('keyboard');
  await p.esc();
  expect(p.store.document.data['tasks'][0]['due'], day);
  await p.combo(LogicalKeyboardKey.enter);
  expect(find.byType(EventDialog), findsOneWidget);
  await p.esc();
  expect((p.store.document.data['events'] as List), hasLength(8));
});
