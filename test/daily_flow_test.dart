import 'dart:io';

import 'package:flutter/gestures.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:vector/data/vector_document.dart';
import 'package:vector/data/workspace_store.dart';
import 'package:vector/features/projects/projects.dart' show createProject;
import 'package:vector/features/tasks/list_tasks.dart';
import 'package:vector/features/tasks/task_due_picker.dart';
import 'package:vector/features/tasks/task_inspector.dart';
import 'package:vector/features/tasks/task_list_page.dart';
import 'package:vector/main.dart';

class _Store extends Fake implements WorkspaceStore {
  @override
  final document = VectorDocument.decode('{"projects":[],"tasks":[]}');
  bool failWrite = false;
  int writes = 0;
  @override
  Future<void> save() async {
    writes++;
    if (failWrite) throw StateError('test write failure');
  }
}

JsonObject _add(
  WorkspaceStore store,
  String title, {
  String list = 'home',
  JsonObject? project,
}) {
  final task = createListTask(
    store.document,
    list,
    title,
    DateTime.now(),
    project: project,
  );
  store.document.data['tasks'].add(task);
  return task;
}

Finder _key(String value) => find.byKey(ValueKey(value));

Future<void> _tap(WidgetTester t, Finder target) async {
  await t.tap(target);
  await t.pumpAndSettle();
}

Future<void> _shortcut(
  WidgetTester t,
  LogicalKeyboardKey key, [
  LogicalKeyboardKey modifier = LogicalKeyboardKey.controlLeft,
]) async {
  await t.sendKeyDownEvent(modifier);
  await t.sendKeyEvent(key);
  await t.sendKeyUpEvent(modifier);
  await t.pumpAndSettle();
}

Future<void> _show(
  WidgetTester t,
  _Store store, {
  String list = 'home',
  double? width,
  double scale = 1,
  JsonObject? inspectedTask,
}) async {
  await t.pumpWidget(
    MaterialApp(
      home: Scaffold(
        body: MediaQuery(
          data: MediaQueryData(
            size: const Size(1440, 900),
            textScaler: TextScaler.linear(scale),
          ),
          child: SizedBox(
            width: width,
            child: TaskListPage(
              store: store,
              list: list,
              inspectedTask: inspectedTask,
              onOpen: (_) => fail('Unexpected inspector'),
              revision: 0,
              onRowChange: () {},
            ),
          ),
        ),
      ),
    ),
  );
  await t.pumpAndSettle();
}

void main() {
  testWidgets(
    'Only the inspected row is accented after jumping from a calendar',
    (t) async {
      final store = _Store();
      _add(store, 'Collect keys', list: 'personal')['due'] = taskDay(
        DateTime.now(),
      );
      final later = _add(store, 'Return keys', list: 'personal')
        ..['due'] = taskDay(DateTime.now(), offset: 4);
      bool active(String title) =>
          t.widget<Text>(find.text(title)).style?.fontWeight == FontWeight.w600;
      await _show(t, store, list: 'personal');
      expect(active('Collect keys'), isTrue);
      expect(active('Return keys'), isFalse);
      await _show(t, store, list: 'personal', inspectedTask: later);
      expect(active('Collect keys'), isFalse);
      expect(active('Return keys'), isTrue);
      await _show(t, store, list: 'personal');
      expect(active('Collect keys'), isTrue);
      expect(active('Return keys'), isFalse);
      expect(store.writes, 0);
    },
  );

  testWidgets(
    'Enter submits explicit fields, commands win and a failed save keeps the draft',
    (t) async {
      final store = _Store();
      await _show(t, store, list: 'personal');
      final input = find.byType(TextField);
      await t.enterText(input, 'Заказать тираж');
      await _tap(t, _key('daily-new-due'));
      await _tap(t, _key('pick-due-tomorrow'));
      await _tap(t, _key('daily-new-priority'));
      await _tap(t, _key('pick-priority-high'));
      store.failWrite = true;
      await t.testTextInput.receiveAction(TextInputAction.done);
      await t.pumpAndSettle();
      final tasks = store.document.data['tasks'] as List;
      expect(tasks, isEmpty);
      expect(t.widget<TextField>(input).controller!.text, 'Заказать тираж');
      store.failWrite = false;
      await _tap(t, find.byTooltip('Добавить дело (Ctrl+N)'));
      expect(tasks.single['due'], taskDay(DateTime.now(), offset: 1));
      expect(tasks.single['priority'], 'high');
      expect(tasks.single['list'], 'personal');
      await _tap(t, _key('daily-filter-today'));
      await t.enterText(input, 'Договор !завтра !важно');
      await t.testTextInput.receiveAction(TextInputAction.done);
      await t.pumpAndSettle();
      expect(tasks.last['title'], 'Договор');
      expect(tasks.last['due'], taskDay(DateTime.now(), offset: 1));
      expect(tasks.last['priority'], 'high');
      expect(
        find.text('Новое дело не входит в текущий фильтр'),
        findsOneWidget,
      );
      expect(find.text('На сегодня дел нет'), findsOneWidget);
    },
  );

  testWidgets(
    'First visible action, complete, restore from an empty filter and guard stale undo',
    (t) async {
      final store = _Store();
      final locked = _add(store, 'Согласовано')..['readOnly'] = true;
      final task = _add(store, 'Корректура')..['priority'] = 'high';
      final next = _key("daily-next-${task['id']}");
      await _show(t, store);
      expect(_key("daily-next-${locked['id']}"), findsNothing);
      await _tap(t, _key('daily-filter-important'));
      await _tap(t, next);
      expect(task['status'], 'doing');
      await _tap(t, next);
      expect(task['status'], 'done');
      expect(task['completed'], isA<int>());
      expect(find.text('Важных дел нет'), findsOneWidget);
      await _tap(t, find.text('Отменить'));
      expect(task['status'], 'doing');
      expect(task['completed'], isNull);
      await _tap(t, next);
      task['priority'] = 'low';
      await _tap(t, find.text('Отменить'));
      expect(task['status'], 'done');
      expect(task['priority'], 'low');
      expect(store.writes, 4);
      await _tap(t, _key('daily-filter-finished'));
      expect(find.text('Корректура'), findsOneWidget);
    },
  );

  testWidgets(
    'Right click and Shift+F10 act on the original task after regrouping',
    (t) async {
      final store = _Store();
      final task = _add(store, 'Передать обложку')..['due'] = '2000-01-02';
      final other = _add(store, 'Другой тираж');
      await _show(t, store);
      await _tap(t, _key('daily-filter-late'));
      final title = find.text('Передать обложку');
      await t.tap(
        title,
        buttons: kSecondaryMouseButton,
        kind: PointerDeviceKind.mouse,
      );
      await t.pumpAndSettle();
      await _tap(t, find.text('На завтра'));
      expect(task['due'], taskDay(DateTime.now(), offset: 1));
      expect(title, findsNothing);
      await _tap(t, find.text('Отменить'));
      expect(task['due'], '2000-01-02');
      Focus.of(t.element(title)).requestFocus();
      await t.pumpAndSettle();
      await _shortcut(t, LogicalKeyboardKey.f10, LogicalKeyboardKey.shiftLeft);
      await _tap(t, find.text('Высокий приоритет'));
      expect(task['priority'], 'high');
      expect(other['priority'], isNull);
      store.failWrite = true;
      await _tap(t, find.text('Отменить'));
      expect(task['priority'], 'high');
      expect(other['due'], isNull);
    },
  );

  testWidgets(
    'Shift+F10 changes a deadline by keyboard and undo restores the filtered row',
    (t) async {
      final store = _Store();
      final task = _add(store, 'Подготовить каталог')..['due'] = '2000-01-02';
      await _show(t, store);
      await _tap(t, _key('daily-filter-late'));
      final title = find.text('Подготовить каталог');
      Focus.of(t.element(title)).requestFocus();
      await t.pumpAndSettle();
      await _shortcut(t, LogicalKeyboardKey.f10, LogicalKeyboardKey.shiftLeft);
      Future<void> select(String key) async {
        final item = find.byWidgetPredicate(
          (w) => w is PopupMenuItem<String> && w.value == key,
        );
        expect(item, findsOneWidget);
        for (var i = 0; i < 15; i++) {
          await t.sendKeyEvent(LogicalKeyboardKey.arrowDown);
          await t.pumpAndSettle();
          final focused = FocusManager.instance.primaryFocus?.context;
          if (focused
                  ?.findAncestorWidgetOfExactType<PopupMenuItem<String>>()
                  ?.value ==
              key) {
            await t.sendKeyEvent(LogicalKeyboardKey.enter);
            await t.pumpAndSettle();
            return;
          }
        }
        fail('Cannot reach $key with arrow keys');
      }

      await select('dueField');
      await select('tomorrow');
      expect(task['due'], taskDay(DateTime.now(), offset: 1));
      expect(title, findsNothing);
      expect(find.text('Срок изменён · Подготовить каталог'), findsOneWidget);
      await _tap(t, find.text('Отменить'));
      expect(task['due'], '2000-01-02');
      expect(title, findsOneWidget);
      expect(store.writes, 2);
    },
  );

  testWidgets(
    'Owner submenu stays near right click and supports undo under a member filter',
    (t) async {
      final store = _Store();
      store.document.data['members'].add({'id': 'art', 'name': 'Дизайнер'});
      final task = _add(store, 'Проверить поля')..['assignee'] = 'me';
      final other = _add(store, 'Второе дело')..['assignee'] = 'art';
      t.view.physicalSize = const Size(1440, 900);
      t.view.devicePixelRatio = 1;
      addTearDown(t.view.resetPhysicalSize);
      addTearDown(t.view.resetDevicePixelRatio);
      await _show(t, store);
      await _tap(t, _key('home-person-me'));
      final title = find.text('Проверить поля');
      final point = t.getCenter(title);
      await t.tapAt(
        point,
        buttons: kSecondaryMouseButton,
        kind: PointerDeviceKind.mouse,
      );
      await t.pumpAndSettle();
      await _tap(t, find.text('Исполнитель…'));
      final choice = _key('pick-owner-art');
      final bounds = t.getRect(choice);
      expect(point.dx, inInclusiveRange(bounds.left - 10, bounds.right + 10));
      await _tap(t, choice);
      expect(task['assignee'], 'art');
      expect(title, findsNothing);
      await _tap(t, find.text('Отменить'));
      expect(title, findsOneWidget);
      expect(task['assignee'], 'me');
      expect(other['assignee'], 'art');
      expect(store.writes, 2);
    },
  );

  testWidgets(
    'Field menu cancels cleanly, rolls back a failed write and guards stale undo',
    (t) async {
      final store = _Store();
      final task = _add(store, 'Передать макет', list: 'personal');
      await _show(t, store, list: 'personal', width: 374, scale: 1.5);
      Future<void> menu() async {
        await t.tap(
          find.text('Передать макет'),
          buttons: kSecondaryMouseButton,
        );
        await t.pumpAndSettle();
        expect(find.text('Исполнитель…'), findsNothing);
        await _tap(t, find.text('Статус…'));
      }

      await menu();
      await t.sendKeyEvent(LogicalKeyboardKey.escape);
      await t.pumpAndSettle();
      expect(store.writes, 0);
      store.failWrite = true;
      await menu();
      await _tap(t, _key('pick-status-done'));
      expect(task['status'], 'todo');
      expect(task['completed'], isNull);
      expect(find.text('Отменить'), findsNothing);
      store.failWrite = false;
      await menu();
      await _tap(t, _key('pick-status-done'));
      expect(task['status'], 'done');
      expect(task['completed'], isA<int>());
      task['priority'] = 'med';
      await _tap(t, find.text('Отменить'));
      expect(task['status'], 'done');
      expect(task['priority'], 'med');
      expect(store.writes, 2);
    },
  );

  testWidgets('Reused ID and revoked write permission block stale actions', (
    t,
  ) async {
    final store = _Store();
    final task = _add(store, 'Проверка');
    await _show(t, store);
    await t.tap(find.text('Проверка'), buttons: kSecondaryMouseButton);
    await t.pumpAndSettle();
    final replacement = {...task, 'title': 'Подмена'};
    store.document.data['tasks'][0] = replacement;
    await _tap(t, find.text('На сегодня'));
    expect(replacement['due'], isNull);
    expect(task['due'], isNull);
    store.document.data['tasks'][0] = task;
    await t.tap(find.text('Проверка'), buttons: kSecondaryMouseButton);
    await t.pumpAndSettle();
    store.document.data['readOnly'] = true;
    await _tap(t, find.text('Начать дело'));
    expect(task['status'], 'todo');
    await t.pumpWidget(const SizedBox());
    await _show(t, store);
    expect(t.widget<TextField>(find.byType(TextField)).enabled, isFalse);
    expect(t.widget<Checkbox>(find.byType(Checkbox)).onChanged, isNull);
    expect(find.text('Начать'), findsNothing);
    expect(store.writes, 0);
  });

  testWidgets(
    'A narrow list beside an inspector keeps actions at enlarged text size',
    (t) async {
      final store = _Store();
      _add(
          store,
          'Проверить длинное название перед отправкой материалов в печать',
        )
        ..['status'] = 'doing'
        ..['assignee'] = 'me'
        ..['due'] = taskDay(DateTime.now());
      _add(store, 'Выполнено')
        ..['status'] = 'done'
        ..['completed'] = DateTime.now().millisecondsSinceEpoch;
      for (final scale in [1.0, 1.25, 1.5]) {
        for (final width in [374.0, 560.0, 800.0]) {
          await _show(t, store, width: width, scale: scale);
          expect(t.takeException(), isNull);
          expect(_key('daily-new-due').hitTestable(), findsOneWidget);
          expect(find.byType(Checkbox).first.hitTestable(), findsOneWidget);
        }
      }
    },
  );

  testWidgets(
    'Ctrl+N, search both sources, back, close the store and reopen the same filtered list',
    (t) async {
      t.view.devicePixelRatio = 1;
      t.view.physicalSize = const Size(1440, 900);
      addTearDown(t.view.resetPhysicalSize);
      addTearDown(t.view.resetDevicePixelRatio);
      var store = (await t.runAsync(
        () async => WorkspaceStore.open(
          await Directory.systemTemp.createTemp('vector-daily-'),
        ),
      ))!;
      final dir = store.directory;
      final data = store.document.data;
      final project = createProject(
        title: 'Издательство',
        color: '#87b9a2',
        stages: false,
      );
      data['projects'].add(project);
      final proof = _add(store, 'Сверить верстку', project: project);
      final personal = _add(store, 'Получить письмо', list: 'personal');
      final task = _add(store, 'Согласовать тираж')
        ..['priority'] = 'high'
        ..['assignee'] = 'me';
      _add(store, 'Важное без исполнителя')['priority'] = 'high';
      _add(store, 'Низкий приоритет')['assignee'] = 'me';
      final id = data['activeWs'];
      store.localTabs[id] = <String, dynamic>{
        'active': 0,
        'tabs': [
          {
            'position': 0,
            'history': [
              {'page': 'home'},
            ],
          },
        ],
        'appearance': {'theme': 'aura', 'compact': true},
      };
      Future<void> start() async {
        await t.pumpWidget(MyApp(store: store, enableAutomaticUpdates: false));
        await t.pumpAndSettle();
      }

      void checkView() {
        expect(find.text('Важное без исполнителя'), findsNothing);
        expect(find.text('Низкий приоритет'), findsNothing);
        expect(find.text('Согласовать тираж'), findsOneWidget);
        expect(_key('list-group-Высокая'), findsOneWidget);
      }

      try {
        await start();
        await _tap(t, find.byTooltip('Фильтр по исполнителю'));
        await _tap(
          t,
          find.byWidgetPredicate(
            (w) => w is CheckedPopupMenuItem<String> && w.value == 'me',
          ),
        );
        await _tap(t, _key('daily-filter-important'));
        await _tap(t, find.text('По важности'));
        checkView();
        await _shortcut(t, LogicalKeyboardKey.keyN);
        expect(
          t.widget<TextField>(find.byType(TextField)).focusNode!.hasFocus,
          isTrue,
        );
        await t.enterText(find.byType(TextField), 'Рукопись');
        for (final hit in [proof, personal]) {
          await _shortcut(t, LogicalKeyboardKey.keyK);
          final input = find.descendant(
            of: find.byType(Dialog),
            matching: find.byType(TextField),
          );
          await t.enterText(input, hit['title']);
          await t.pumpAndSettle();
          await t.testTextInput.receiveAction(TextInputAction.done);
          await t.pumpAndSettle();
          expect(
            t.widget<TaskInspector>(find.byType(TaskInspector)).task,
            same(hit),
          );
          await _shortcut(
            t,
            LogicalKeyboardKey.arrowLeft,
            LogicalKeyboardKey.altLeft,
          );
          checkView();
          expect(find.text('Рукопись'), findsOneWidget);
        }
        await _tap(t, _key('list-group-Высокая'));
        expect(find.text('Согласовать тираж'), findsNothing);
        await t.pumpWidget(const SizedBox());
        store = (await t.runAsync(() async {
          await store.save();
          await store.saveTabs();
          await store.close();
          return WorkspaceStore.open(dir);
        }))!;
        expect(store.localTabs.toString(), isNot(contains('Рукопись')));
        expect(store.localTabs[id]['appearance']['compact'], isTrue);
        expect(store.localTabs[id]['appearance']['theme'], 'aura');
        expect(store.document.data['tasks'], hasLength(5));
        await start();
        expect(find.text('Согласовать тираж'), findsNothing);
        await _tap(t, _key('list-group-Высокая'));
        checkView();
        expect(_key("daily-next-${task['id']}"), findsOneWidget);
        expect(find.text('Рукопись'), findsNothing);
      } finally {
        await t.pumpWidget(const SizedBox());
        await t.runAsync(() async {
          await store.close();
          await dir.delete(recursive: true);
        });
      }
    },
  );
}
