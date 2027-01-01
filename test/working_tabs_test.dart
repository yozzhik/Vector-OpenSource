import 'dart:convert';
import 'dart:io';

import 'package:flutter/gestures.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:vector/app/app_page.dart';
import 'package:vector/app/working_tabs.dart';
import 'package:vector/data/workspace_store.dart';
import 'package:vector/core/updates/updates.dart' show vectorSaveBeforeUpdate;
import 'package:vector/features/projects/projects.dart' show createProject;
import 'package:vector/main.dart';
import 'package:vector/features/tasks/mine_page.dart';
import 'package:vector/domain/task_center.dart';
import 'package:vector/shared/vector_icon.dart';

void main() {
  const planning = (page: AppPage.planning, id: null);
  const home = (page: AppPage.home, id: null);
  const project = (page: AppPage.project, id: 'p');
  const board = (page: AppPage.projectBoard, id: 'p');
  final index = RouteIndex({
    'projects': [
      {'id': 'p', 'title': 'Атлас'},
    ],
    'customTabs': [],
  });

  test('Calendar keeps only the civil date and valid expanded filter in its own tab', () {
    const calendar = (page: AppPage.events, id: null);
    final tab = WorkingTab(calendar)..calendarDay = '2026-12-31';
    tab.dayView
      ..expanded = true
      ..filter = 2
      ..query = 'Synthetic private query'
      ..offset = 533;
    final saved = tab.encode();
    expect(jsonEncode(saved), isNot(contains('Synthetic private query')));
    final restored = WorkingTab.read(saved, index)!;
    expect(restored.calendarDay, '2026-12-31');
    expect(restored.dayView.expanded, isTrue);
    expect(restored.dayView.filter, 2);
    expect(restored.dayView.offset, 0);
    expect(restored.dayView.query, isEmpty);
    expect(WorkingTab(calendar).dayView.expanded, isFalse);
    saved['dayFilter'] = 42;
    expect(WorkingTab.read(saved, index)!.dayView.expanded, isFalse);
    tab.dayView.reset();
    expect(tab.encode().containsKey('dayFilter'), isFalse);
  });
  test(
    'Project entry resumes the last valid stage up to the history cursor',
    () {
      final stages = [
        <String, dynamic>{'id': 'one', 'title': 'Монтаж'},
      ];
      final data = RouteIndex({
        'projects': [
          {'id': 'p', 'stagesOn': true, 'stages': stages},
          {'id': 'q'},
        ],
        'customTabs': [],
      });
      final target = stageRoute('p', 'one');
      final tabs = WorkingTabs()
        ..visit(project)
        ..visit(target)
        ..visit((page: AppPage.project, id: 'q'));
      expect(tabs.projectEntry('p', data), target);
      final restored = WorkingTabs(saved: tabs.encode(), index: data);
      expect(restored.projectEntry('p', data), target);
      tabs.visit(project);
      expect(tabs.projectEntry('p', data), project);
      tabs.active.history.back();
      expect(tabs.projectEntry('p', data), target);
      tabs.visit(home, separate: true);
      expect(tabs.projectEntry('p', data), project);
      stages.clear();
      expect(restored.projectEntry('p', data), project);
    },
  );

  test('pinned views stay together and retain independent histories', () {
    final s = WorkingTabs();
    final first = s.active;
    s.visit(project);
    s.pin(first);
    s.visit(board);
    expect(s.tabs, [first]);
    s.visit(home);
    final second = s.active;
    s.visit(planning, background: true);
    final third = s.tabs.last;
    expect(s.active, second);
    s.move(third, first, true);
    expect(s.tabs, [first, second, third]);
    s.move(third, second, true);
    expect(s.tabs, [first, third, second]);
    s.close(first);
    expect(s.tabs.length, 3);
    s.close(second);
    expect(s.active, third);
    s.reopen();
    expect(s.active, second);
    s.active = first;
    expect(first.history.back(), isTrue);
    s.bookmark();
    s.links.single.name = 'Проект';
    final restored = WorkingTabs(saved: s.encode(), index: index);
    expect(restored.active.route, project);
    expect(restored.active.pinned, isTrue);
    expect(restored.active.history.forward(), isTrue);
    expect(restored.active.route, board);
    expect(restored.links.single.name, 'Проект');
    expect(index.title(board, full: true), 'Атлас · Доска');
    restored.visit(home, reuse: true);
    expect(restored.tabs.length, 3);
    expect(restored.active, restored.tabs.last);
  });

  test(
    'invalid routes are removed and history, closed stack and tabs are bounded',
    () {
      final s = WorkingTabs();
      for (var i = 0; i < 60; i++) {
        s.visit(i.isEven ? home : planning);
      }
      expect(s.active.history.routes.length, 40);
      for (var i = 1; i < 80; i++) {
        expect(s.visit(project, background: true), isTrue);
      }
      expect(s.visit(planning, separate: true), isFalse);
      for (var i = 0; i < 80; i++) {
        s.close(s.tabs.last);
      }
      expect(s.closed.length, 20);
      expect(s.active.route, overview);
      s.visit((page: AppPage.note, id: 'missing/%FF'));
      s.bookmark();
      final raw = s.encode();
      raw['active'] = 99;
      (raw['tabs'] as List).add({
        'history': [
          null,
          {'page': 'gone'},
        ],
      });
      final restored = WorkingTabs(saved: raw, index: index);
      expect(restored.tabs.length, 1);
      expect(restored.active.route, overview);
      expect(restored.links, isEmpty);
    },
  );

  test(
    'session is device-local and a damaged sidecar never blocks the workspace',
    () async {
      final path = await Directory.systemTemp.createTemp('vector-local-tabs-');
      try {
        var store = await WorkspaceStore.open(path);
        final s = WorkingTabs()
          ..visit(home)
          ..bookmark();
        store.localTabs['first'] = s.encode();
        store.localTabs['second'] = WorkingTabs().encode();
        await store.saveTabs();
        await store.close();
        store = await WorkspaceStore.open(path);
        expect(
          WorkingTabs(
            saved: store.localTabs['first'],
            index: index,
          ).active.route,
          home,
        );
        expect(
          WorkingTabs(
            saved: store.localTabs['second'],
            index: index,
          ).active.route,
          overview,
        );
        expect(store.document.encode(), isNot(contains('"history":[')));
        await store.close();
        await File.fromUri(path.uri.resolve('local-tabs.json'))
            .writeAsString('{broken');
        store = await WorkspaceStore.open(path);
        expect(store.localTabs, isEmpty);
        await store.close();
      } finally {
        await path.delete(recursive: true);
      }
    },
  );

  testWidgets(
    'a second copy of the same note cannot overwrite the latest edit on exit',
    (t) async {
      final dir = (await t.runAsync(
        () => Directory.systemTemp.createTemp('vector-note-tabs-'),
      ))!;
      final store = (await t.runAsync(() => openVectorWorkspace(dir)))!;
      t.view.physicalSize = const Size(1440, 900);
      t.view.devicePixelRatio = 1;
      addTearDown(() async {
        vectorSaveBeforeUpdate = null;
        t.view.resetPhysicalSize();
        t.view.resetDevicePixelRatio();
        await store.close();
        await dir.delete(recursive: true);
      });
      final p = createProject(title: 'Макет', color: '#9dccb8', stages: false);
      p['notes'] = [
        <String, dynamic>{
          'id': 'n1',
          'title': 'Черновик',
          'body': '',
          'updated': 1,
          'created': 1,
          'folderId': null,
          'pinned': false,
          'labOrder': 1000,
        },
      ];
      store.document.data['projects'].add(p);
      final route = (page: AppPage.note, id: "${p['id']}/n1");
      final tabs = WorkingTabs()
        ..visit(route)
        ..visit(route, background: true);
      final id = store.document.data['activeWs'] as String;
      store.localTabs[id] = tabs.encode();
      await t.pumpWidget(MyApp(store: store, enableAutomaticUpdates: false));
      await t.pumpAndSettle();
      Future<void> edit(String text) async {
        await t.tap(find.text('Редактировать'));
        await t.pumpAndSettle();
        await t.enterText(find.byKey(const ValueKey('note-body-input')), text);
        await t.runAsync(() => vectorSaveBeforeUpdate!());
        await t.pumpAndSettle();
      }

      await edit('Первая правка');
      await t.tap(find.byTooltip('Вкладка · Макет · Черновик').last);
      await t.pumpAndSettle();
      await edit('Вторая правка');
      await t.tap(find.byTooltip('Вкладка · Макет · Черновик').first);
      await t.pumpAndSettle();
      await t.runAsync(() => vectorSaveBeforeUpdate!());
      await t.pumpWidget(const SizedBox());
      await t.runAsync(() async {
        await store.close();
        final restarted = await WorkspaceStore.open(dir);
        expect(
          restarted.document.data['projects'].single['notes'].single['body'],
          'Вторая правка',
        );
        expect(restarted.localTabs[id]['tabs'].length, 2);
        expect(restarted.localTabs[id]['active'], 0);
        await restarted.close();
      });
    },
  );

  Future<void> shell(
    WidgetTester t,
    Future<void> Function(WorkspaceStore) body,
  ) async {
    t.view.devicePixelRatio = 1;
    t.view.physicalSize = const Size(1280, 790);
    final store = (await t.runAsync(
      () async => WorkspaceStore.open(
        await Directory.systemTemp.createTemp('vector-tabs-'),
      ),
    ))!;
    try {
      await t.pumpWidget(MyApp(store: store, enableAutomaticUpdates: false));
      await t.pumpAndSettle();
      await body(store);
    } finally {
      await t.pumpWidget(const SizedBox());
      await t.runAsync(() async {
        await store.close();
        await store.directory.delete(recursive: true);
      });
      t.view.resetPhysicalSize();
      t.view.resetDevicePixelRatio();
    }
  }

  Future<void> tap(WidgetTester t, String hint) async {
    await t.tap(find.byTooltip(hint));
    await t.pumpAndSettle();
  }

  Future<void> shortcut(
    WidgetTester t,
    LogicalKeyboardKey key, {
    bool shift = false,
    bool alt = false,
  }) async {
    final modifier = alt
        ? LogicalKeyboardKey.altLeft
        : LogicalKeyboardKey.controlLeft;
    await t.sendKeyDownEvent(modifier);
    if (shift) await t.sendKeyDownEvent(LogicalKeyboardKey.shiftLeft);
    await t.sendKeyEvent(key);
    if (shift) await t.sendKeyUpEvent(LogicalKeyboardKey.shiftLeft);
    await t.sendKeyUpEvent(modifier);
    await t.pumpAndSettle();
  }

  testWidgets(
    'background navigation, draft, history, pin and reopen',
    (t) => shell(t, (store) async {
      await tap(t, 'Личные задачи');
      await t.enterText(find.byType(TextField), 'Сохранить черновик');
      await t.sendKeyDownEvent(LogicalKeyboardKey.controlLeft);
      await tap(t, 'Дом');
      await t.sendKeyUpEvent(LogicalKeyboardKey.controlLeft);
      expect(find.text('Сохранить черновик'), findsOneWidget);
      await tap(t, 'Вкладка · Дом');
      expect(find.text('Сохранить черновик'), findsNothing);
      await tap(t, 'Глобальное планирование');
      await tap(t, 'Назад');
      expect(find.byTooltip('Вкладка · Дом'), findsOneWidget);
      await shortcut(t, LogicalKeyboardKey.tab);
      expect(find.text('Сохранить черновик'), findsOneWidget);
      await shortcut(t, LogicalKeyboardKey.tab, shift: true);
      await shortcut(t, LogicalKeyboardKey.keyW);
      expect(find.byTooltip('Вкладка · Дом'), findsNothing);
      await shortcut(t, LogicalKeyboardKey.keyT, shift: true);
      expect(find.byTooltip('Вкладка · Дом'), findsOneWidget);
      await tap(t, 'Вперёд');
      final chip = find.byTooltip('Вкладка · Глобальное планирование');
      await t.tap(chip, buttons: kSecondaryMouseButton);
      await t.pumpAndSettle();
      await t.tap(find.text('Закрепить вкладку'));
      await t.pumpAndSettle();
      expect(
        t.getCenter(chip).dx,
        lessThan(t.getCenter(find.byTooltip('Вкладка · Личные задачи')).dx),
      );
      await shortcut(t, LogicalKeyboardKey.keyW);
      expect(chip, findsOneWidget);
      await tap(t, 'Обзор');
      expect(chip, findsOneWidget);
      await tap(t, 'Вкладка · Личные задачи');
      expect(find.text('Сохранить черновик'), findsOneWidget);
    }),
  );

  test('Task presentation follows its own tab through history and reopen', () {
    const mine = (page: AppPage.mine, id: null);
    final old = WorkingTabs(
      saved: {
        'tabs': [
          {
            'history': [
              {'page': 'mine'},
            ],
            'position': 0,
          },
        ],
      },
      index: index,
    );
    expect(old.active.taskView.tiles, isFalse);
    final prefs = old.active.taskView;
    prefs
      ..tiles = true
      ..query = 'Монтаж'
      ..owner = TaskOwner.all
      ..period = TaskWindow.week
      ..priority = 'med'
      ..source = 'p'
      ..target = 'p'
      ..grouping = TaskGrouping.source
      ..expanded = true
      ..draft = 'Черновик'
      ..scroll = 184;
    prefs.folded.add((TaskGrouping.source, 'p'));
    old.visit(project);
    old.visit(mine, separate: true);
    expect(old.active.taskView.tiles, isFalse);
    old.close(old.tabs.first);
    final restored = WorkingTabs(
      saved: jsonDecode(jsonEncode(old.encode())),
      index: index,
    );
    expect(restored.active.taskView.encode(), isEmpty);
    restored.reopen(index: index);
    expect(restored.active.route, project);
    expect(restored.active.history.routes.first, mine);
    expect(restored.active.taskView.encode(), prefs.encode());
    expect(restored.active.taskView.draft, isEmpty);
    final damaged = WorkingTabs(
      saved: {
        'tabs': [
          {
            'history': [
              {'page': 'mine'},
            ],
            'taskView': {
              'tiles': 1,
              'scroll': -1,
              'priority': 'bad',
              'folded': [
                42,
                ['oops', 'x'],
              ],
              'owner': true,
            },
          },
        ],
      },
      index: index,
    );
    expect(damaged.active.taskView.encode(), isEmpty);
  });

  testWidgets(
    'Empty groups lack disclosure. Real groups fold from the keyboard',
    (t) => shell(t, (store) async {
      expect(find.byTooltip('Свернуть «Проекты»'), findsNothing);
      expect(find.byTooltip('Свернуть «Мои вкладки»'), findsNothing);
      expect(find.byTooltip('Новая вкладка'), findsOneWidget);
      expect(find.byTooltip('Проекты'), findsNothing);
      await t.tap(find.text('Проекты').first);
      await t.pumpAndSettle();
      expect(find.byTooltip('Вкладка · Проекты'), findsOneWidget);
      final fold = find.byTooltip('Свернуть «Органайзер»');
      final label = find.descendant(
        of: fold,
        matching: find.text('Органайзер'),
      );
      Focus.of(t.element(label)).requestFocus();
      await t.pump();
      await t.sendKeyEvent(LogicalKeyboardKey.enter);
      await t.pumpAndSettle();
      expect(find.byTooltip('Дом'), findsNothing);
      await t.sendKeyEvent(LogicalKeyboardKey.space);
      await t.pumpAndSettle();
      expect(find.byTooltip('Дом'), findsOneWidget);
    }),
  );

  for (final size in [const Size(1440, 900), const Size(800, 650)]) {
    testWidgets(
      'Switch task presentation without losing filters, actions or scroll $size',
      (t) => shell(t, (store) async {
        t.view.physicalSize = size;
        t.binding.platformDispatcher.accessibilityFeaturesTestValue =
            const FakeAccessibilityFeatures(disableAnimations: true);
        addTearDown(
          t.binding.platformDispatcher.clearAccessibilityFeaturesTestValue,
        );
        final tasks = store.document.data['tasks'] as List;
        for (int i = 0; i < 60; i++) {
          tasks.add(<String, dynamic>{
            'id': 't$i',
            'title':
                'Монтаж $i — очень длинная запись с пояснением для выпуска в четверг',
            'list': 'personal',
            'status': 'todo',
            'due': '2031-12-17',
            'order': i,
          });
        }
        final before = jsonEncode(tasks);
        await tap(t, 'Задачи');
        final search = find.byKey(const ValueKey('task-search'));
        await t.enterText(search, 'Монтаж');
        await t.pumpAndSettle();
        final list = find.byKey(const PageStorageKey('task-list'));
        await t.drag(list, const Offset(0, -320));
        await t.pumpAndSettle();
        final scroll = t.widget<CustomScrollView>(list).controller!;
        final y = scroll.offset;
        expect(y, greaterThan(0));
        final tiles = find.byTooltip('Плашки');
        final icon = find.descendant(
          of: tiles,
          matching: find.byType(VectorIcon),
        );
        Focus.of(t.element(icon)).requestFocus();
        await t.pump();
        await t.sendKeyEvent(LogicalKeyboardKey.enter);
        await t.pumpAndSettle();
        final state = t.state<MinePageState>(find.byType(MinePage)).state;
        expect(state.tiles, isTrue);
        expect(scroll.offset, closeTo(y, 0.1));
        expect(state.query, 'Монтаж');
        expect(state.scroll, closeTo(y, 0.1));
        await tap(t, 'Список');
        expect(state.tiles, isFalse);
        await tap(t, 'Плашки');
        await t.tap(find.byKey(const ValueKey('task-actions-t9')));
        await t.pumpAndSettle();
        expect(find.text('В работе'), findsOneWidget);
        await t.sendKeyEvent(LogicalKeyboardKey.escape);
        await t.pumpAndSettle();
        await tap(t, 'Обзор');
        await tap(t, 'Назад');
        expect(t.widget<TextField>(search).controller!.text, 'Монтаж');
        expect(
          t.widget<CustomScrollView>(list).controller!.offset,
          closeTo(y, 0.1),
        );
        expect(jsonEncode(tasks), before);
        final current = store.document.data['activeWs'];
        final restored = WorkingTabs(
          saved: store.localTabs[current],
          index: RouteIndex(store.document.data),
        );
        expect(restored.active.taskView.tiles, isTrue);
        expect(restored.active.taskView.query, 'Монтаж');
        expect(restored.active.history.routes.last.page, AppPage.overview);
      }),
    );
  }

  testWidgets(
    'quick links, group visibility, picker cancel, middle click and compact rail',
    (t) => shell(t, (store) async {
      await tap(t, 'Глобальное планирование');
      await shortcut(t, LogicalKeyboardKey.keyD);
      await tap(t, 'Быстрые ссылки');
      expect(find.text('Убрать из быстрых ссылок'), findsOneWidget);
      await t.sendKeyEvent(LogicalKeyboardKey.escape);
      await t.pumpAndSettle();
      await tap(t, 'Дом');
      await shortcut(t, LogicalKeyboardKey.digit1, alt: true);
      expect(
        find.byTooltip('Вкладка · Глобальное планирование'),
        findsOneWidget,
      );
      await tap(t, 'Свернуть «Органайзер»');
      expect(find.byTooltip('Дом'), findsNothing);
      await tap(t, 'Развернуть «Органайзер»');
      await t.tap(
        find.byTooltip('Дом'),
        buttons: kMiddleMouseButton,
        kind: PointerDeviceKind.mouse,
      );
      await t.pumpAndSettle();
      expect(find.byTooltip('Вкладка · Дом'), findsOneWidget);
      await tap(t, 'Новая рабочая вкладка (Ctrl+T)');
      await t.sendKeyEvent(LogicalKeyboardKey.escape);
      await t.pumpAndSettle();
      final saved = store.localTabs[store.document.data['activeWs'].toString()];
      expect(saved['tabs'].length, 2);
      await shortcut(t, LogicalKeyboardKey.keyB);
      expect(find.text('Органайзер'), findsNothing);
      expect(find.byTooltip('Пространства'), findsOneWidget);
      await tap(t, 'Дом');
      t.view.physicalSize = const Size(620, 560);
      await t.pumpAndSettle();
      expect(t.takeException(), isNull);
    }),
  );
  testWidgets(
    'search in a new tab, reorder by mouse, and remove a quick link',
    (t) => shell(t, (store) async {
      await shortcut(t, LogicalKeyboardKey.keyK);
      await t.enterText(find.byType(TextField).last, 'Планирование');
      await t.pumpAndSettle();
      await shortcut(t, LogicalKeyboardKey.enter);
      final first = find.byTooltip('Вкладка · Обзор');
      final last = find.byTooltip('Вкладка · Глобальное планирование');
      expect(first, findsOneWidget);
      expect(last, findsOneWidget);
      final drag = await t.startGesture(
        t.getCenter(last),
        kind: PointerDeviceKind.mouse,
      );
      await drag.moveBy(const Offset(-26, 0));
      await t.pump();
      await drag.moveTo(t.getCenter(first) - const Offset(12, 0));
      await t.pump();
      await drag.up();
      await t.pumpAndSettle();
      expect(t.getCenter(last).dx, lessThan(t.getCenter(first).dx));
      await tap(t, 'Быстрые ссылки');
      await t.tap(find.text('Добавить в быстрые ссылки'));
      await t.pumpAndSettle();
      await tap(t, 'Быстрые ссылки');
      await tap(t, 'Изменить ссылку');
      await t.tap(find.text('Удалить ссылку'));
      await t.pumpAndSettle();
      await tap(t, 'Быстрые ссылки');
      expect(find.text('Добавить в быстрые ссылки'), findsOneWidget);
      await t.sendKeyEvent(LogicalKeyboardKey.escape);
      await t.pumpAndSettle();
      await t.tap(
        last,
        buttons: kMiddleMouseButton,
        kind: PointerDeviceKind.mouse,
      );
      await t.pumpAndSettle();
      expect(first, findsOneWidget);
      expect(last, findsNothing);
    }),
  );

  testWidgets(
    'narrow window, horizontal overflow, drawer and scaled display',
    (t) => shell(t, (store) async {
      t.view.physicalSize = const Size(1024, 840);
      t.view.devicePixelRatio = 1.6;
      await t.pumpAndSettle();
      await tap(t, 'Свернуть или развернуть панель');
      expect(find.text('Органайзер'), findsOneWidget);
      await t.tap(find.text('Глобальное планирование'));
      await t.pumpAndSettle();
      expect(find.text('Органайзер'), findsNothing);
      for (final page in [
        'Задачи',
        'Чат',
        'Дом',
        'События',
        'Обзор',
        'Приоритеты',
      ]) {
        await t.tap(
          find.byTooltip(page),
          buttons: kMiddleMouseButton,
          kind: PointerDeviceKind.mouse,
        );
        await t.pumpAndSettle();
      }
      await shortcut(t, LogicalKeyboardKey.digit9);
      final last = find.byTooltip('Вкладка · Приоритеты');
      expect(last.hitTestable(), findsOneWidget);
      await shortcut(t, LogicalKeyboardKey.digit1);
      expect(
        find.byTooltip('Вкладка · Глобальное планирование').hitTestable(),
        findsOneWidget,
      );
      expect(t.takeException(), isNull);
    }),
  );

  testWidgets(
    'switching spaces restores each set of tabs and quick links',
    (t) => shell(t, (store) async {
      final original = store.document.data['activeWs'] as String;
      await t.runAsync(() async {
        await store.selectSpace('second', createName: 'Second');
        await store.selectSpace(original);
      });
      Future<void> change(String id) async {
        final picker = t.widget<PopupMenuButton<String>>(
          find.byWidgetPredicate(
            (w) => w is PopupMenuButton<String> && w.tooltip == 'Пространства',
          ),
        );
        await t.runAsync(() async {
          final changed = store.changes.firstWhere(
            (_) => store.document.data['activeWs'] == id,
          );
          picker.onSelected!(id);
          await changed.timeout(const Duration(seconds: 5));
        });
        await t.pumpAndSettle();
      }

      await tap(t, 'Глобальное планирование');
      await shortcut(t, LogicalKeyboardKey.keyD);
      await t.tap(
        find.byTooltip('Дом'),
        buttons: kMiddleMouseButton,
        kind: PointerDeviceKind.mouse,
      );
      await t.pumpAndSettle();
      await change('second');
      expect(find.byTooltip('Вкладка · Глобальное планирование'), findsNothing);
      await tap(t, 'Личные задачи');
      await change(original);
      expect(
        find.byTooltip('Вкладка · Глобальное планирование'),
        findsOneWidget,
      );
      expect(find.byTooltip('Вкладка · Дом'), findsOneWidget);
      expect(store.localTabs[original]['links'].length, 1);
      await change('second');
      expect(find.byTooltip('Вкладка · Личные задачи'), findsOneWidget);
      expect(store.localTabs['second']['links'], isEmpty);
    }),
  );
}
