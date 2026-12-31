import 'dart:io';

import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:vector/data/vector_document.dart';
import 'package:vector/app/working_tabs.dart';
import 'package:vector/app/app_page.dart';
import 'package:vector/data/workspace_store.dart';
import 'package:vector/domain/calendar_week.dart';
import 'package:vector/domain/event_time.dart';
import 'package:vector/features/calendar/events_page.dart';
import 'package:vector/features/calendar/week_overview.dart';

const focus = '2031-12-31',
    first = '2031-12-29',
    last = '2032-01-04',
    eighth = '2032-01-05';
JsonObject task(String id, String due, {String? project}) => <String, dynamic>{
  'id': id,
  'title': id,
  'status': 'todo',
  'due': due,
  if (project != null) 'projectId': project else 'list': 'personal',
};
JsonObject meeting(String id, String day, String end, {String? project}) =>
    <String, dynamic>{
      'id': id,
      'title': id,
      'start': day,
      'end': end,
      'projectId': project,
    };

class _Store extends Fake implements WorkspaceStore {
  @override
  final document = VectorDocument.decode('{"projects":[],"tasks":[]}');
  @override
  Stream<void> get changes => const Stream.empty();
}

void main() {
  CalendarWeek view({
    String day = focus,
    String today = '2026-03-26',
    bool rolling = false,
    List<JsonObject> events = const [],
    List<JsonObject> tasks = const [],
  }) => CalendarWeek(
    anchor: day,
    today: today,
    rolling: rolling,
    events: events,
    tasks: tasks,
  );
  test(
    'A civil week follows the selected year. First and seventh in, eighth out',
    () {
      final w = view(
        tasks: [
          task('outside', eighth),
          task('Sunday', last),
          task('Monday', first),
          task('before', '2031-12-28'),
          task('done', focus)..['status'] = 'done',
          task('legacy', focus)..['done'] = true,
        ],
      );
      expect(w.days, [
        first,
        '2031-12-30',
        focus,
        '2032-01-01',
        '2032-01-02',
        '2032-01-03',
        last,
      ]);
      expect(w.openTasks.map((e) => e['id']), ['Monday', 'Sunday']);
      expect(w.load(focus), 0);
      for (final d in w.days) {
        expect(view(day: d).days, w.days);
      }
      expect(view(day: eighth).first, eighth);
    },
  );
  test('Exactly seven from today across month, DST and leap day', () {
    for (final base in [
      '2026-03-26',
      '2026-10-23',
      '2028-02-26',
      '2031-12-31',
    ]) {
      final w = view(
        rolling: true,
        today: base,
        tasks: [
          for (final i in [-1, 0, 6, 7]) task('n$i', shiftCalendarDay(base, i)),
        ],
      );
      expect(w.first, base);
      expect(w.days.toSet(), hasLength(7));
      expect(w.openTasks.map((e) => e['id']), ['n0', 'n6']);
      expect(w.last, shiftCalendarDay(base, 6));
    }
    expect(view(day: '2028-02-29').days, contains('2028-02-29'));
  });
  test('Spans appear on each covered date, once per interval, without a second copy in later days', () {
    final ongoing = meeting('session', '2031-12-10', focus);
    final rows = [
      ongoing,
      meeting('other', last, eighth),
      meeting('future', eighth, eighth),
    ];
    final w = view(events: rows);
    expect(w.meetings, hasLength(2));
    expect(w.entries.first.day, first);
    expect(w.entries.first.item, same(ongoing));
    expect(w.eventsOn.keys, [first, '2031-12-30', focus, last]);
    expect(
      calendarEntries(
        eighth,
        '2032-03-01',
        rows,
        [],
        includeContinuations: false,
      ).single.item['id'],
      'future',
    );
  });
  test(
    'Events follow local civil end days even when UTC rolls into the next week',
    () {
      JsonObject timed(String zone, String finish) => resolveHours((
        start: last,
        end: eighth,
        begin: '23:30',
        finish: finish,
        zone: zone,
        allDay: false,
      ));
      final a = timed('America/New_York', '00:00'),
          b = timed('Europe/Moscow', '00:30');
      expect(view(events: [a, b]).meetings, hasLength(2));
      expect(view(day: eighth, events: [a, b]).meetings.single, same(b));
      expect(a['localInterval']['from'], startsWith(eighth));
    },
    skip: !Platform.isWindows,
  );

  test(
    'Stored calendar positions belong only to their tab and accessible route',
    () {
      final project = <String, dynamic>{
        'id': 'p',
        'title': 'Проект',
        'members': ['me'],
      };
      final index = RouteIndex({
        'projects': [project],
        'customTabs': [],
      });
      const route = (page: AppPage.projectCalendar, id: 'p');
      final tab = WorkingTab(route);
      tab.calendarDay = first;
      tab.calendarReturn = last;
      tab.embeddedCalendar = (owner: route, day: focus, origin: eighth);
      final restored = WorkingTab.read(tab.encode(), index)!;
      expect(restored.calendarDay, first);
      expect(restored.calendarReturn, last);
      expect(restored.embeddedDay, focus);
      expect(restored.embeddedReturn, eighth);
      final malformed = tab.encode();
      malformed['embeddedCalendar']['day'] = '2031-02-29';
      expect(WorkingTab.read(malformed, index)!.embeddedDay, isNull);
      project['members'] = [];
      expect(WorkingTab.read(tab.encode(), index)!.embeddedCalendar, isNull);
    },
  );
  test(
    'Leap week skips invalid civil dates and can find the next active day',
    () {
      final w = view(
        day: '2028-02-29',
        tasks: [task('never', '2028-02-31')],
        events: [meeting('invalid', '2028-02-30', '2028-03-01')],
      );
      expect(w.entries, isEmpty);
      expect(
        w.nextPlannedDay(
          [meeting('far', '2029-01-02', '2029-01-02')],
          [
            task('closed', '2028-03-06')..['status'] = 'done',
            task('active', '2028-04-04'),
          ],
        ),
        '2028-04-04',
      );
    },
  );
  Finder key(String id) => find.byKey(ValueKey(id));
  CalendarWeek current(WidgetTester t) =>
      t.widget<WeekOverview>(find.byType(WeekOverview)).week;
  Future<void> tap(WidgetTester t, Finder f) async {
    await t.ensureVisible(f);
    await t.pumpAndSettle();
    await t.tap(f);
    await t.pumpAndSettle();
  }

  _Store fixture() {
    final s = _Store();
    final data = s.document.data;
    data['projects'] = [
      for (final id in ['press', 'child', 'locked', 'archived'])
        <String, dynamic>{
          'id': id,
          'title': id,
          'members': [if (id != 'locked') 'me'],
          if (id == 'archived') 'archived': true,
        },
    ];
    data['tasks'] = [
      task('First', first, project: 'press'),
      task('Personal', focus),
      task('Last', last, project: 'child'),
      task('Done', focus, project: 'press')..['status'] = 'done',
      task('Outside', eighth),
      task('Restricted', focus, project: 'locked'),
      task('Archived', focus, project: 'archived'),
      task('Hidden', focus)..['hidden'] = true,
    ];
    data['events'] = [
      meeting('Overnight', '2031-12-30', focus, project: 'press'),
      meeting('Private', focus, focus, project: 'locked'),
      meeting('Later', eighth, eighth),
    ];
    return s;
  }

  for (final size in [const Size(1440, 900), const Size(480, 410)]) {
    testWidgets(
      'Week, list, focused day and return from seven days agree at $size',
      (t) async {
        await t.binding.setSurfaceSize(size);
        addTearDown(() => t.binding.setSurfaceSize(null));
        final store = fixture(), before = store.document.encode();
        JsonObject? opened;
        String? returnDay;
        await t.pumpWidget(
          MaterialApp(
            home: Scaffold(
              body: EventsPage(
                store: store,
                revision: 0,
                initialDay: focus,
                openTask: (r) => opened = r,
                onViewChanged: (_, _, origin) => returnDay = origin,
              ),
            ),
          ),
        );
        await t.pumpAndSettle();
        final page = t.state<EventsPageState>(find.byType(EventsPage));
        expect(current(t).first, first);
        expect(find.text('29 дек 2031 — 4 янв 2032'), findsOneWidget);
        expect(current(t).openTasks, hasLength(3));
        expect(current(t).meetings.single['id'], 'Overnight');
        for (final id in ['Hidden', 'Private', 'Restricted', 'Archived']) {
          expect(find.text(id), findsNothing);
        }
        final panel = key('calendar-selected-day');
        expect(
          find.descendant(of: panel, matching: find.text('Done')),
          findsOneWidget,
        );
        await tap(
          t,
          find.descendant(of: panel, matching: find.text('Personal')),
        );
        expect(opened, same(store.document.data['tasks'][1]));
        await tap(t, find.text('Список'));
        expect(page.selected, focus);
        expect(find.text('Personal'), findsOneWidget);
        expect(find.text('Overnight'), findsOneWidget);
        expect(find.text('Outside'), findsNothing);
        expect(find.text('Last'), findsOneWidget);
        await tap(t, key('calendar-later'));
        expect(find.text('Outside'), findsOneWidget);
        expect(current(t).openTasks, hasLength(3));
        await tap(t, key('week-switch'));
        expect(returnDay, focus);
        expect(current(t).rolling, isTrue);
        expect(page.selected, current(t).first);
        await tap(t, key('week-switch'));
        expect(page.selected, focus);
        expect(page.agenda, isTrue);
        await tap(t, key('agenda-select:$last'));
        expect(page.selected, last);
        await tap(t, key('week-day:$first'));
        await t.sendKeyEvent(LogicalKeyboardKey.arrowRight);
        await t.pumpAndSettle();
        expect(page.selected, '2031-12-30');
        await t.sendKeyEvent(LogicalKeyboardKey.end);
        await t.pumpAndSettle();
        expect(page.selected, last);
        await t.sendKeyEvent(LogicalKeyboardKey.arrowRight);
        await t.pumpAndSettle();
        expect(page.selected, eighth);
        expect(current(t).first, eighth);
        await tap(t, key('week-back'));
        expect(current(t).first, first);
        await tap(t, find.text('Месяц'));
        expect(page.selected, first);
        expect(store.document.encode(), before);
        expect(t.takeException(), isNull);
      },
    );
  }

  testWidgets(
    'Empty week jumps to the first plan, long project week expands in place',
    (t) async {
      final s = fixture();
      s.document.data['tasks'] = [
        for (var i = 1; i <= 14; i++) task('Plan $i', first, project: 'press'),
      ];
      await t.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: EventsPage(
              store: s,
              revision: 0,
              initialDay: '2031-12-01',
              tabMode: true,
              projectMode: true,
              tabProjectId: 'press',
              tabTaskProjects: const {'press'},
              openTask: (_) {},
            ),
          ),
        ),
      );
      await t.pumpAndSettle();
      expect(current(t).entries, isEmpty);
      await tap(t, key('week-next-planned'));
      final page = t.state<EventsPageState>(find.byType(EventsPage));
      expect(page.selected, first);
      expect(current(t).openTasks, hasLength(14));
      await tap(t, key('calendar-clear-day'));
      final panel = key('calendar-week-tasks');
      Finder rows() =>
          find.descendant(of: panel, matching: find.textContaining('Plan '));
      expect(rows(), findsNWidgets(12));
      await tap(t, key('week-more-tasks'));
      expect(rows(), findsNWidgets(14));
      expect(key('week-more-tasks'), findsNothing);
      expect(t.takeException(), isNull);
    },
  );

  testWidgets(
    'Project scope is applied before totals. ACL revocation prevents drill-down and drag',
    (t) async {
      final s = fixture();
      Future<void> render(int revision) async {
        await t.pumpWidget(
          MaterialApp(
            home: Scaffold(
              body: EventsPage(
                store: s,
                revision: revision,
                initialDay: focus,
                tabMode: true,
                projectMode: true,
                tabProjectId: 'press',
                tabTaskProjects: const {'press'},
                openTask: (_) {},
              ),
            ),
          ),
        );
        await t.pumpAndSettle();
      }

      await render(0);
      expect(current(t).openTasks.single['id'], 'First');
      expect(current(t).meetings.single['id'], 'Overnight');
      expect(find.text('Personal'), findsNothing);
      final project = s.document.data['projects'].first;
      project['readOnly'] = true;
      await render(1);
      expect(find.byType(Draggable<JsonObject>), findsNothing);
      expect(current(t).openTasks, hasLength(1));
      project['members'].clear();
      await render(2);
      expect(current(t).openTasks, isEmpty);
      expect(current(t).meetings, isEmpty);
      expect(find.text('First'), findsNothing);
      expect(find.text('Overnight'), findsNothing);
      expect(t.takeException(), isNull);
    },
  );
}
