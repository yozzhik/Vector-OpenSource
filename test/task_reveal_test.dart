import 'dart:async';

import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:vector/app/working_tabs.dart';
import 'package:vector/data/vector_document.dart';
import 'package:vector/data/workspace_store.dart';
import 'package:vector/domain/daily_tasks.dart';
import 'package:vector/domain/task_list_target.dart';
import 'package:vector/features/projects/projects.dart' show createProject;
import 'package:vector/features/tasks/task_inspector.dart';
import 'package:vector/features/tasks/task_list_page.dart';
import 'package:vector/features/tasks/task_surface.dart';
import 'package:vector/features/tasks/task_due_picker.dart';
import 'package:vector/main.dart';

class _Store extends Fake implements WorkspaceStore {
  @override
  final document = VectorDocument.decode('{"projects":[],"tasks":[]}');
  @override
  final JsonObject localTabs = {};
  @override
  Stream<void> changes = const Stream.empty();
  @override
  Future<void> saveTabs() async {}
  @override
  Future<void> save() async {
    fail('A reveal must never save the document');
  }

  JsonObject get data => document.data;
  final tabs = <JsonObject>[];
  void tab(String page, {String? id, JsonObject? settings}) {
    tabs.add({
      'history': [
        {'page': page, 'id': ?id},
      ],
      'position': 0,
      ...?settings,
    });
  }

  JsonObject task(
    String id, {
    String? title,
    String? project,
    String list = 'personal',
    String? due,
    bool done = false,
  }) {
    final row = <String, dynamic>{
      'id': id,
      'title': title ?? id,
      'order': data['tasks'].length * 100,
      if (project != null) 'projectId': project else 'list': list,
      'subs': [],
      'comments': [],
      'priority': 'med',
      'status': done ? 'done' : 'todo',
      'due': ?due,
    };
    data['tasks'].add(row);
    return row;
  }

  Future<void> mount(
    WidgetTester t, {
    Size size = const Size(1440, 900),
    int scale = 100,
  }) async {
    t.view.devicePixelRatio = 1;
    t.view.physicalSize = size;
    addTearDown(t.view.resetPhysicalSize);
    addTearDown(t.view.resetDevicePixelRatio);
    localTabs[data['activeWs']] = <String, dynamic>{
      'active': 0,
      'tabs': tabs,
      'appearance': {'scale': scale},
    };
    await t.pumpWidget(MyApp(store: this, enableAutomaticUpdates: false));
    await t.pumpAndSettle();
  }
}

Finder key(String id) => find.byKey(ValueKey(id));
Future<void> tap(WidgetTester t, Finder f) async {
  await t.ensureVisible(f);
  await t.pumpAndSettle();
  await t.tap(f);
  await t.pumpAndSettle();
}

Future<void> press(WidgetTester t, LogicalKeyboardKey key) async {
  await t.sendKeyEvent(key);
  await t.pumpAndSettle();
}

Future<void> typeQuery(WidgetTester t, String query) async {
  await t.sendKeyDownEvent(LogicalKeyboardKey.controlLeft);
  await t.sendKeyEvent(LogicalKeyboardKey.keyK);
  await t.sendKeyUpEvent(LogicalKeyboardKey.controlLeft);
  await t.pumpAndSettle();
  await typeInSearch(t, query);
}

Future<void> typeInSearch(WidgetTester t, String query) async {
  await t.enterText(
    find.descendant(of: find.byType(Dialog), matching: find.byType(TextField)),
    query,
  );
  await t.pumpAndSettle();
  await t.pump(const Duration(milliseconds: 200));
  await t.pumpAndSettle();
}

Future<void> search(WidgetTester t, String query) async {
  await typeQuery(t, query);
  await t.testTextInput.receiveAction(TextInputAction.done);
  await t.pumpAndSettle();
}

void located(WidgetTester t, JsonObject task) {
  expect(find.byType(TaskInspector), findsNothing);
  expect(key('reveal-current').hitTestable(), findsOneWidget);
  final row = find.descendant(
    of: key('reveal-current'),
    matching: find.byType(TaskSurface),
  );
  expect(t.widget<TaskSurface>(row).task, same(task));
  expect(key('reveal-return').hitTestable(), findsOneWidget);
  expect(t.takeException(), isNull);
}

JsonObject _personal(_Store store) {
  const day = '2032-01-04';
  store.tab('events', settings: {'calendarDay': day, 'agenda': true});
  store.tab(
    'personal',
    settings: {
      'personal': {'filter': 'today'},
    },
  );
  store.task('now', title: 'Ключи', due: taskDay(DateTime.now()));
  store.task('other', title: 'Макет', due: '2031-02-01');
  return store.task('right', title: 'Макет', due: day);
}

Future<void> fromCalendar(WidgetTester t, JsonObject task) async {
  await tap(t, find.text('Макет'));
  await tap(t, key('calendar-task-source'));
  expect(t.widget<TaskInspector>(find.byType(TaskInspector)).task, same(task));
  await tap(t, key('reveal-task'));
  located(t, task);
}

JsonObject _project(_Store s) {
  final p = createProject(title: 'Студия', color: '#f2a66c', stages: true)
    ..addAll({
      'id': 'p',
      'stages': [
        <String, dynamic>{'id': 's', 'title': 'Печать'},
      ],
      'groups': [
        <String, dynamic>{'id': 'ink', 'stageId': 's', 'title': 'Краски'},
      ],
    });
  s.data['projects'].add(p);
  return p;
}

Future<void> shortcutTab(WidgetTester t) async {
  await t.sendKeyDownEvent(LogicalKeyboardKey.controlLeft);
  await t.sendKeyEvent(LogicalKeyboardKey.tab);
  await t.sendKeyUpEvent(LogicalKeyboardKey.controlLeft);
  await t.pumpAndSettle();
}

void main() {
  for (final number in [12, 13, 27]) {
    testWidgets(
      'Ctrl+K keyboard reaches task $number of 27 and returns to Today',
      (t) async {
        final s = _Store();
        s.tab(
          'personal',
          settings: {
            'personal': {'filter': 'today'},
          },
        );
        final tasks = [
          for (var i = 1; i <= 27; i++)
            s.task(
              'id$i',
              title: 'Тираж',
              due: '2032-01-${i.toString().padLeft(2, '0')}',
            ),
        ];
        await s.mount(t, size: const Size(800, 681), scale: 150);
        await typeQuery(t, 'Тираж');
        expect(find.text('Дела 12 из 27'), findsOneWidget);
        for (var i = 1; i < number; i++) {
          await press(t, LogicalKeyboardKey.arrowDown);
        }
        final count = number == 12
            ? 12
            : number == 13
            ? 24
            : 27;
        expect(find.text('Дела $count из 27'), findsOneWidget);
        expect(
          find.text('$number янв 2032 · Личные задачи').hitTestable(),
          findsOneWidget,
        );
        await t.testTextInput.receiveAction(TextInputAction.done);
        await t.pumpAndSettle();
        expect(
          t.widget<TaskInspector>(find.byType(TaskInspector)).task,
          same(tasks[number - 1]),
        );
        await tap(t, key('reveal-task'));
        located(t, tasks[number - 1]);
        await press(t, LogicalKeyboardKey.escape);
        expect(key('reveal-current'), findsNothing);
        expect(find.text('Тираж'), findsNothing);
        expect(t.takeException(), isNull);
      },
    );
  }

  testWidgets(
    'Next page keeps the query, focus, row, scroll and remaining count',
    (t) async {
      final s = _Store();
      s.tab('home');
      final tasks = [
        for (var i = 1; i <= 26; i++) s.task('id$i', title: 'Тираж $i'),
      ];
      await s.mount(t);
      await typeQuery(t, 'Тираж');
      for (var i = 1; i < 12; i++) {
        await press(t, LogicalKeyboardKey.arrowDown);
      }
      final more = find.text('Показать ещё 12');
      await t.ensureVisible(more);
      await t.pumpAndSettle();
      final selected = find.text('Тираж 12');
      final field = find.descendant(
        of: find.byType(Dialog),
        matching: find.byType(TextField),
      );
      final controller = t
          .widget<EditableText>(
            find.descendant(of: field, matching: find.byType(EditableText)),
          )
          .controller;
      const selection = TextSelection.collapsed(offset: 3);
      controller.selection = selection;
      await t.pumpAndSettle();
      final top = t.getTopLeft(selected);
      await t.tap(more);
      await t.pumpAndSettle();
      expect(t.getTopLeft(selected), top);
      expect(t.widget<TextField>(field).focusNode!.hasFocus, isTrue);
      expect(controller.text, 'Тираж');
      expect(controller.selection, selection);
      expect(find.text('Дела 24 из 26'), findsOneWidget);
      expect(find.text('Тираж 13').hitTestable(), findsOneWidget);
      await t.testTextInput.receiveAction(TextInputAction.done);
      await t.pumpAndSettle();
      expect(
        t.widget<TaskInspector>(find.byType(TaskInspector)).task,
        same(tasks[11]),
      );
    },
  );

  testWidgets(
    'Access revocation refreshes the open page and cannot retarget Enter',
    (t) async {
      final s = _Store();
      final changes = StreamController<void>.broadcast();
      addTearDown(changes.close);
      s.changes = changes.stream;
      s.tab('home');
      final p = _project(s);
      for (var i = 1; i <= 26; i++) {
        s.task('id$i', title: 'Оттиск $i', project: i == 13 ? 'p' : null);
      }
      await s.mount(t);
      await typeQuery(t, 'Оттиск');
      for (var i = 1; i < 13; i++) {
        await press(t, LogicalKeyboardKey.arrowDown);
      }
      expect(find.text('Оттиск 13').hitTestable(), findsOneWidget);
      expect(find.text('Дела 24 из 26'), findsOneWidget);
      expect(
        find.descendant(
          of: find.byType(Dialog),
          matching: find.textContaining('Студия'),
        ),
        findsOneWidget,
      );
      p['members'] = [];
      changes.add(null);
      await t.pumpAndSettle();
      expect(find.text('Дела 24 из 25'), findsOneWidget);
      expect(find.text('Оттиск 13'), findsNothing);
      expect(
        find.descendant(
          of: find.byType(Dialog),
          matching: find.textContaining('Студия'),
        ),
        findsNothing,
      );
      await t.testTextInput.receiveAction(TextInputAction.done);
      await t.pumpAndSettle();
      expect(find.byType(Dialog), findsOneWidget);
      expect(find.byType(TaskInspector), findsNothing);
      await typeInSearch(t, 'Оттиск 2');
      expect(find.text('Дела 8 из 8'), findsOneWidget);
      expect(find.textContaining('Показать ещё'), findsNothing);
      await typeInSearch(t, 'Оттиск');
      expect(find.text('Дела 12 из 25'), findsOneWidget);
      await press(t, LogicalKeyboardKey.escape);
      expect(t.takeException(), isNull);
    },
  );

  test('Reject stale IDs, duplicates, moved tasks and revoked membership without requiring write access', () {
    final s = _Store();
    final p = createProject(title: 'Галерея', color: '#f2a66c', stages: false)
      ..['readOnly'] = true;
    s.data['projects'].add(p);
    final row = s.task('abc', project: p['id']);
    final ref = TaskListTarget(s.data, row);
    expect(ref.current(s.data), isTrue);
    final members = s.data['members'];
    s.data['members'] = [];
    expect(ref.current(s.data), isFalse);
    s.data['members'] = members;
    final space = s.data['activeWs'];
    final active = (s.data['workspaces'] as List).singleWhere(
      (r) => r['id'] == space,
    );
    active['closed'] = true;
    expect(ref.current(s.data), isFalse);
    active.remove('closed');
    s.data['activeWs'] = 'elsewhere';
    expect(ref.current(s.data), isFalse);
    s.data['activeWs'] = space;
    final rows = s.data['tasks'] as List;
    rows.add({...row});
    expect(ref.current(s.data), isFalse);
    rows.removeAt(0);
    expect(ref.current(s.data), isFalse);
    rows[0] = row;
    for (final field in ['hidden', 'archived']) {
      row[field] = true;
      expect(ref.current(s.data), isFalse);
      row.remove(field);
    }
    row['projectId'] = 'unrelated';
    expect(ref.current(s.data), isFalse);
    row['projectId'] = p['id'];
    expect(ref.current({...s.data}), isFalse);
    p['members'] = [];
    expect(ref.current(s.data), isFalse);
    rows.clear();
    expect(ref.current(s.data), isFalse);
  });

  for (final (size, scale) in [
    (const Size(800, 681), 150),
    (const Size(1440, 900), 100),
    (const Size(1919, 1021), 80),
  ]) {
    testWidgets(
      'Calendar > exact namesake > prior filter and calendar date at $size, $scale%',
      (t) async {
        final s = _Store();
        final row = _personal(s);
        final before = s.document.encode();
        await s.mount(t, size: size, scale: scale);
        await fromCalendar(t, row);
        final page = t.widget<TaskListPage>(find.byType(TaskListPage));
        expect(page.view!.filter, DailyFilter.today);
        await tap(t, key('reveal-calendar'));
        expect(key('week-day:2032-01-04'), findsOneWidget);
        expect(find.text('Список'), findsWidgets);
        expect(s.document.encode(), before);
        final tabs = WorkingTabs(
          saved: s.localTabs[s.data['activeWs']],
          index: RouteIndex(s.data),
        );
        expect(tabs.tabs, hasLength(2));
        expect(tabs.active.calendarDay, '2032-01-04');
        expect(tabs.active.agenda, isTrue);
        expect(tabs.tabs.last.daily('personal').filter, DailyFilter.today);
      },
    );
  }

  testWidgets(
    'Ctrl+K distinguishes namesakes by date and destination before keyboard selection',
    (t) async {
      final s = _Store();
      _project(s);
      s.tab('home');
      const title = 'Сверить оттиск';
      s.task('first', title: title, due: '2031-02-01');
      final second = s.task(
        'second',
        title: title,
        due: '2032-01-04',
        project: 'p',
      )..['stageId'] = 's';
      await s.mount(t, size: const Size(800, 681), scale: 150);
      await typeQuery(t, title);
      expect(find.text('1 фев 2031 · Личные задачи'), findsOneWidget);
      expect(find.text('4 янв 2032 · Студия › Печать'), findsOneWidget);
      await press(t, LogicalKeyboardKey.arrowDown);
      await t.testTextInput.receiveAction(TextInputAction.done);
      await t.pumpAndSettle();
      expect(
        t.widget<TaskInspector>(find.byType(TaskInspector)).task,
        same(second),
      );
      await tap(t, key('reveal-task'));
      located(t, second);
    },
  );

  testWidgets('Explicit filter wins over temporary visit, even after Escape', (
    t,
  ) async {
    final s = _Store();
    final row = _personal(s);
    await s.mount(t);
    await fromCalendar(t, row);
    await tap(t, key('daily-filter-important'));
    expect(key('reveal-current'), findsNothing);
    await press(t, LogicalKeyboardKey.escape);
    expect(
      t.widget<TaskListPage>(find.byType(TaskListPage)).view!.filter,
      DailyFilter.important,
    );
  });

  testWidgets(
    'Search a folded Home group, keyboard Enter and Escape restore the same long list and draft',
    (t) async {
      final s = _Store();
      s.tab(
        'home',
        settings: {
          'home': {
            'folded': [
              ['all', 'later'],
            ],
          },
        },
      );
      for (int i = 0; i < 120; i++) {
        s.task('item-$i', list: 'home', due: taskDay(DateTime.now()));
      }
      for (int i = 0; i < 1400; i++) {
        s.task('card-$i', list: 'home', due: '2031-01-01');
      }
      final row = s.task(
        'needle',
        title: 'Макет выставки',
        list: 'home',
        due: '2032-01-04',
      );
      await s.mount(t);
      final state = t.widget<TaskListPage>(find.byType(TaskListPage)).view!;
      await t.enterText(find.byType(TextField).first, 'Запись до перехода');
      final scroll = t
          .widget<CustomScrollView>(
            find.descendant(
              of: key('daily-main'),
              matching: find.byType(CustomScrollView),
            ),
          )
          .controller!;
      scroll.jumpTo(1580);
      await t.pumpAndSettle();
      final offset = scroll.offset;
      expect(offset, greaterThan(1000));
      await search(t, 'Макет выставки');
      await tap(t, key('reveal-task'));
      located(t, row);
      expect(find.byType(TaskSurface).evaluate().length, lessThan(75));
      await press(t, LogicalKeyboardKey.enter);
      expect(
        t.widget<TaskInspector>(find.byType(TaskInspector)).task,
        same(row),
      );
      await press(t, LogicalKeyboardKey.escape);
      await press(t, LogicalKeyboardKey.escape);
      expect(key('reveal-current'), findsNothing);
      expect(state.isFolded(DailyGroup.later), isTrue);
      expect(state.draft, 'Запись до перехода');
      expect(scroll.offset, closeTo(offset, .5));
    },
  );

  testWidgets(
    'Direct calendar command needs no second inspector. Escape restores the original list',
    (t) async {
      final s = _Store();
      final task = _personal(s);
      await s.mount(t, size: const Size(800, 681), scale: 150);
      await tap(t, find.text('Макет'));
      await tap(t, key('reveal-task'));
      located(t, task);
      await press(t, LogicalKeyboardKey.escape);
      expect(key('reveal-current'), findsNothing);
      expect(find.text('Ключи'), findsOneWidget);
      expect(find.text('Макет'), findsNothing);
      expect(
        t.widget<TaskListPage>(find.byType(TaskListPage)).view!.filter,
        DailyFilter.today,
      );
    },
  );

  for (final permission in [true, false]) {
    testWidgets(
      'Reject stale inspector action on ${permission ? 'revoked membership' : 'delete and ID reuse'}',
      (t) async {
        final s = _Store();
        final p = _project(s);
        s.tab('overview');
        final task = s.task('press', title: 'Тираж', project: 'p');
        await s.mount(t);
        await search(t, 'Тираж');
        expect(
          t.widget<TaskInspector>(find.byType(TaskInspector)).task,
          same(task),
        );
        if (permission) {
          p['members'] = [];
        } else {
          s.data['tasks'].clear();
          s.task('press', title: 'Совсем другое дело', project: 'p');
        }
        await tap(t, key('reveal-task'));
        expect(key('reveal-current'), findsNothing);
        expect(find.byType(TaskInspector), findsNothing);
        expect(
          find.text('Объект удалён или больше недоступен'),
          findsOneWidget,
        );
        expect(find.text('Тираж'), findsNothing);
        expect(t.takeException(), isNull);
      },
    );
  }

  testWidgets(
    'Search opens the exact project record in filter-independent order, new assignee wins',
    (t) async {
      final s = _Store();
      final p = _project(s);
      p['members'].add('other');
      s.data['members'].add(<String, dynamic>{'id': 'other', 'name': 'Анна'});
      final task = s.task('proof', project: 'p', title: 'Согласовать пробу')
        ..addAll({'assignee': 'other', 'stageId': 's', 'groupId': 'ink'});
      s.task('marker', project: 'p', title: 'Проверить поля')['assignee'] =
          'me';
      s.tab('project', id: 'p');
      await s.mount(t);
      Future<void> filter(String value) async {
        await tap(t, find.byTooltip('Фильтр по исполнителю'));
        await tap(t, find.widgetWithText(CheckedPopupMenuItem<String>, value));
      }

      final quick = find.byType(TextField).first;
      await t.enterText(quick, 'Сохранить эскиз');
      await filter('Только мои');
      expect(find.text('Согласовать пробу'), findsNothing);
      await search(t, 'Согласовать пробу');
      await tap(t, key('reveal-task'));
      located(t, task);
      expect(find.textContaining('Печать › Краски'), findsWidgets);
      expect(find.byType(TextField), findsNothing);
      await filter('Анна');
      expect(t.widget<TextField>(quick).controller!.text, 'Сохранить эскиз');
      expect(key('reveal-current'), findsNothing);
      expect(find.text('Согласовать пробу'), findsOneWidget);
      expect(find.text('Проверить поля'), findsNothing);
      expect(t.takeException(), isNull);
    },
  );

  testWidgets(
    'Lab task link reuses a project list, temporarily opens completed work and preserves the collapsed group',
    (t) async {
      final s = _Store();
      final p = _project(s);
      final task = s.task('proof', project: 'p', title: 'Проверка', done: true)
        ..addAll({'stageId': 's', 'groupId': 'ink'});
      s.task('other', title: 'Проверка', project: 'p');
      p['notes'] = [
        <String, dynamic>{
          'id': 'n',
          'title': 'Черновик',
          'body': '[[task:proof|Результат тиража]]',
          'updated': 1,
          'created': 1,
          'pinned': false,
          'labOrder': 1000,
        },
      ];
      s.tab('note', id: 'p/n');
      s.tab('project', id: 'p');
      await s.mount(t);
      await tap(t, find.text('Результат тиража', findRichText: true));
      expect(
        t.widget<TaskInspector>(find.byType(TaskInspector)).task,
        same(task),
      );
      await tap(t, key('reveal-task'));
      located(t, task);
      expect(find.textContaining('Краски › Выполнено'), findsWidgets);
      await tap(t, key('reveal-return'));
      expect(find.text('Выполнено  1'), findsOneWidget);
      expect(
        t
            .widgetList<TaskSurface>(find.byType(TaskSurface))
            .any((w) => identical(w.task, task)),
        isFalse,
      );
      final state = WorkingTabs(
        saved: s.localTabs[s.data['activeWs']],
        index: RouteIndex(s.data),
      );
      expect(state.tabs, hasLength(2));
      await tap(t, find.byTooltip('Назад'));
      expect(find.text('Результат тиража', findRichText: true), findsOneWidget);
    },
  );

  testWidgets(
    'A personal planning link opens the linked object and returns to a retained filter',
    (t) async {
      final s = _Store();
      final task = s.task(
        'personal-plan',
        title: 'Отложенная встреча',
        due: '2031-12-24',
      );
      s.data['planning'] = [
        <String, dynamic>{
          'id': 'goal',
          'title': 'Тираж',
          'taskId': task['id'],
          'due': '2031-12-24',
        },
      ];
      s.tab('planning');
      s.tab(
        'personal',
        settings: {
          'personal': {'filter': 'today'},
        },
      );
      await s.mount(t);
      await tap(t, key('plan-node-goal'));
      await tap(t, find.byTooltip('Открыть задачу'));
      expect(
        t.widget<TaskInspector>(find.byType(TaskInspector)).task,
        same(task),
      );
      await tap(t, key('reveal-task'));
      located(t, task);
      await tap(t, key('reveal-return'));
      expect(find.text('Отложенная встреча'), findsNothing);
      expect(
        t.widget<TaskListPage>(find.byType(TaskListPage)).view!.filter,
        DailyFilter.today,
      );
      await tap(t, find.byTooltip('Назад'));
      expect(key('plan-node-goal'), findsOneWidget);
    },
  );

  testWidgets(
    'Project reveal cannot resurrect a removed task or reopen a revoked project on reactivation',
    (t) async {
      final s = _Store();
      final p = _project(s);
      s.task('proof', project: 'p', title: 'Проверить тираж');
      s.tab('overview');
      s.tab('project', id: 'p');
      await s.mount(t);
      await search(t, 'Проверить тираж');
      await tap(t, key('reveal-task'));
      expect(key('reveal-current'), findsOneWidget);
      await shortcutTab(t);
      p['members'] = [];
      await shortcutTab(t);
      expect(key('reveal-current'), findsNothing);
      expect(find.text('Проверить тираж'), findsNothing);
      expect(t.takeException(), isNull);
    },
  );
}
