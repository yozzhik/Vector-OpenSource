import 'dart:async';
import 'dart:io';

import 'package:flutter/gestures.dart';
import 'package:flutter/rendering.dart' show RenderRepaintBoundary;
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:vector/core/updates/updates.dart' show vectorSaveBeforeUpdate;
import 'package:vector/data/vector_document.dart';
import 'package:vector/data/workspace_store.dart';
import 'package:vector/domain/planning_tree.dart';
import 'package:vector/features/planning/planning_page.dart';
import 'package:vector/features/projects/projects.dart' show createProject;
import 'package:vector/features/tasks/task_inspector.dart';
import 'package:vector/main.dart';
import 'package:vector/shared/vector_palette.dart';

class _Disk extends Fake implements WorkspaceStore {
  @override
  final document = VectorDocument.decode('{"projects":[],"tasks":[]}');
  Completer<void>? write;
  @override
  Future<void> save() => write?.future ?? Future.value();
}

void _seed(JsonObject data) {
  data['projects'] = [
    createProject(title: 'Монтаж', color: '#f2a66c', stages: false)
      ..addAll({'id': 'other', 'archived': true}),
    createProject(title: 'Студия', color: '#f2a66c', stages: true)..addAll({
      'id': 'p',
      'stages': [
        <String, dynamic>{'id': 's', 'title': 'Подготовка комнаты'},
      ],
    }),
  ];
  data['tasks'] = <JsonObject>[
    {
      'id': 't',
      'title': 'Обмеры',
      'projectId': 'p',
      'stageId': 's',
      'status': 'todo',
      'order': 1,
      'subs': [],
      'comments': [],
    },
    {
      'id': 'h',
      'title': 'Обмеры',
      'list': 'home',
      'status': 'todo',
      'order': 2,
      'subs': [],
      'comments': [],
    },
  ];
  data['planning'] = [
    {'id': 'g', 'title': 'Выпуск', 'due': '2027-01-21'},
    {'id': 'b', 'title': 'Запись', 'parent': 'g', 'due': '2027-01-06'},
    {
      'id': 'a',
      'title': 'Акустика',
      'parent': 'b',
      'taskId': 't',
      'projectId': 'other',
      'due': '2026-12-29',
    },
    {'id': 'far', 'title': 'Дальше', 'x': 2400, 'y': 1800},
  ];
}

void main() {
  final action = find.byKey(const ValueKey('plan-node-a'));
  final task = find.byTooltip('Открыть задачу');
  final project = find.byTooltip('Открыть проект');
  final title = find.byKey(const ValueKey('plan-title'));
  final back = find.byTooltip('Назад');
  void screen(WidgetTester t) {
    t.view.devicePixelRatio = 1;
    t.view.physicalSize = const Size(1440, 900);
    addTearDown(t.view.resetPhysicalSize);
    addTearDown(t.view.resetDevicePixelRatio);
  }

  Future<void> tap(WidgetTester t, Finder f) async {
    await t.tap(f);
    await t.pumpAndSettle();
  }

  test(
    'path stops on invalid imports and task stage tracks its actual project',
    () {
      final data = _Disk().document.data;
      _seed(data);
      final nodes = {for (final n in planningNodes(data)) n['id'] as String: n};
      expect(planningPath(nodes, 'a').map((n) => n['id']), ['a', 'b', 'g']);
      nodes['g']!['parent'] = 'a';
      expect(planningPath(nodes, 'a'), isEmpty);
      nodes['g']!['parent'] = 'unknown';
      expect(planningPath(nodes, 'a'), isEmpty);
      final linked = planningTaskLink(data, nodes['a']!)!.target!;
      final target = planningTaskContext(data, linked);
      expect(target.project?['id'], 'p');
      expect(target.stage?['id'], 's');
      target.project!['stagesOn'] = false;
      expect(planningTaskContext(data, linked).stage, isNull);
      target.project!['stagesOn'] = true;
      linked['stageId'] = 'removed';
      expect(planningTaskContext(data, linked).stage, isNull);
      expect(planningProjectLink(data, nodes['a']!)!.archived, isTrue);
      expect(planningTaskLink(data, {'taskId': 'removed'})!.target, isNull);
    },
  );

  testWidgets(
    'route stays usable with panel hidden and reports the linked stage blocker',
    (t) async {
      screen(t);
      t.view.physicalSize = const Size(800, 650);
      final disk = _Disk();
      final data = disk.document.data;
      _seed(data);
      final stages = data['projects'][1]['stages'] as List;
      stages.first['predecessors'] = [
        <String, dynamic>{'projectId': 'p', 'stageId': 'b'},
      ];
      stages.add(<String, dynamic>{
        'id': 'b',
        'title': 'Запись',
        'predecessors': [
          <String, dynamic>{'projectId': 'p', 'stageId': 'a'},
        ],
      });
      stages.add(<String, dynamic>{'id': 'a', 'title': 'Эскиз'});
      data['tasks'].add(<String, dynamic>{
        'id': 'prec',
        'projectId': 'p',
        'stageId': 'b',
        'status': 'todo',
        'title': 'Микрофон',
      });
      data['planning'][2]['title'] = 'Проверить длинное название действия и переход к цели при открытом инспекторе';
      final before = disk.document.encode();
      await t.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: PlanningPage(
              store: disk,
              initialNodeId: 'a',
              openLinked: (_, _) {},
            ),
          ),
        ),
      );
      await t.pumpAndSettle();
      final goal = find.byTooltip('Перейти к цели · Выпуск');
      expect(goal.hitTestable(), findsOneWidget);
      expect(find.text('Ждёт · Запись').hitTestable(), findsOneWidget);
      expect(t.widget<TextField>(title).maxLines, 3);
      await t.sendKeyEvent(LogicalKeyboardKey.keyI);
      await t.pumpAndSettle();
      expect(title, findsNothing);
      expect(goal.hitTestable(), findsOneWidget);
      await t.sendKeyEvent(LogicalKeyboardKey.keyF);
      await t.pumpAndSettle();
      await t.sendKeyEvent(LogicalKeyboardKey.escape);
      await t.pumpAndSettle();
      expect(title, findsNothing);
      await t.sendKeyEvent(LogicalKeyboardKey.f2);
      await t.pumpAndSettle();
      expect(t.widget<TextField>(title).focusNode!.hasFocus, isTrue);
      await tap(t, goal);
      expect(t.widget<TextField>(title).controller!.text, 'Выпуск');
      await t.sendKeyEvent(LogicalKeyboardKey.arrowDown);
      await t.pumpAndSettle();
      expect(t.widget<TextField>(title).controller!.text, 'Запись');
      expect(disk.document.encode(), before);
    },
  );

  testWidgets(
    'a deep route brings the chosen overlapping card forward without moving it',
    (t) async {
      screen(t);
      t.view.physicalSize = const Size(800, 650);
      final disk = _Disk();
      final data = disk.document.data;
      _seed(data);
      final nodes = planningNodes(data).map(JsonObject.from).toList();
      data['planning'] = nodes;
      nodes[1]['parent'] = 'extra';
      nodes[2].addAll({'x': 100, 'y': 120});
      nodes.add({
        'id': 'extra',
        'title': 'Черновая запись',
        'parent': 'g',
        'x': 100,
        'y': 120,
      });
      final before = disk.document.encode();
      await t.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: PlanningPage(store: disk, initialNodeId: 'a'),
          ),
        ),
      );
      await t.pumpAndSettle();
      final other = find.byKey(const ValueKey('plan-node-extra'));
      expect(action.hitTestable(), findsOneWidget);
      expect(other.hitTestable(), findsNothing);
      await tap(t, find.byTooltip('Промежуточные узлы'));
      await tap(
        t,
        find.widgetWithText(PopupMenuItem<String>, 'Черновая запись'),
      );
      expect(t.widget<TextField>(title).controller!.text, 'Черновая запись');
      expect(other.hitTestable(), findsOneWidget);
      expect(action.hitTestable(), findsNothing);
      expect(disk.document.encode(), before);
    },
  );

  testWidgets(
    'stage, task inspector and Back preserve the active camera and node',
    (t) async {
      screen(t);
      final dir = (await t.runAsync(
        () => Directory.systemTemp.createTemp('vector-link-'),
      ))!;
      final disk = (await t.runAsync(() => openVectorWorkspace(dir)))!;
      addTearDown(() async {
        vectorSaveBeforeUpdate = null;
        await disk.close();
        await dir.delete(recursive: true);
      });
      _seed(disk.document.data);
      await t.pumpWidget(MyApp(store: disk, enableAutomaticUpdates: false));
      await t.pumpAndSettle();
      await tap(t, find.byTooltip('Глобальное планирование'));
      await tap(t, action);
      await tap(t, find.byTooltip('Увеличить'));
      final beforePan = t.getCenter(action);
      final mouse = await t.startGesture(
        const Offset(700, 500),
        kind: PointerDeviceKind.mouse,
      );
      await mouse.moveBy(const Offset(-40, -32));
      await t.pump();
      await mouse.up();
      await t.pumpAndSettle();
      final start = t.getCenter(action);
      expect(
        (start - beforePan - const Offset(-40, -32)).distance,
        lessThan(1),
      );
      expect(planningNodes(disk.document.data)[2].containsKey('x'), isFalse);
      await tap(t, find.text('Подготовка комнаты'));
      expect(
        find.text('Добавить задачу в «Подготовка комнаты»'),
        findsOneWidget,
      );
      expect(find.byType(TaskInspector), findsNothing);
      await tap(t, back);
      expect(t.getCenter(action), start);
      expect(find.text('110%'), findsOneWidget);
      expect(t.widget<TextField>(title).controller!.text, 'Акустика');
      await tap(t, find.text('Хронология'));
      await tap(t, find.text('Месяцы'));
      final timelinePosition = t.getCenter(action);
      await tap(t, task);
      expect(find.byType(TaskInspector), findsOneWidget);
      expect(
        find.text('Добавить задачу в «Подготовка комнаты»'),
        findsOneWidget,
      );
      await tap(t, find.byKey(const ValueKey('reveal-task')));
      expect(
        find.byKey(const ValueKey('reveal-current')).hitTestable(),
        findsOneWidget,
      );
      await tap(t, find.byKey(const ValueKey('reveal-return')));
      await t.sendKeyDownEvent(LogicalKeyboardKey.altLeft);
      await t.sendKeyEvent(LogicalKeyboardKey.arrowLeft);
      await t.sendKeyUpEvent(LogicalKeyboardKey.altLeft);
      await t.pumpAndSettle();
      expect(find.byType(TaskInspector), findsNothing);
      expect(find.text('Месяцы'), findsOneWidget);
      expect(t.getCenter(action), timelinePosition);
      await tap(t, project);
      expect(find.text('Монтаж'), findsWidgets);
      await tap(t, back);
      await tap(t, find.text('Выпуск').last);
      expect(t.widget<TextField>(title).controller!.text, 'Выпуск');
      await t.pumpWidget(const SizedBox());
    },
  );

  testWidgets(
    'disk failure keeps the draft, retry opens once and stale links are ignored',
    (t) async {
      screen(t);
      final disk = _Disk();
      _seed(disk.document.data);
      final opened = <PlanningDestination>[];
      await t.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: PlanningPage(
              store: disk,
              initialNodeId: 'a',
              openLinked: (view, target) => opened.add(target),
            ),
          ),
        ),
      );
      await t.pumpAndSettle();
      disk.write = Completer();
      await t.enterText(title, 'Новый замер');
      await t.tap(task);
      await t.pump();
      expect(opened, isEmpty);
      disk.write!.completeError(StateError('disk'));
      await t.pumpAndSettle();
      expect(opened, isEmpty);
      expect(t.widget<TextField>(title).controller!.text, 'Новый замер');
      final node = planningNodes(disk.document.data)[2];
      expect(node['title'], 'Акустика');
      disk.write = Completer();
      await t.tap(task);
      await t.tap(task);
      disk.write!.complete();
      await t.pumpAndSettle();
      expect(opened.single.task?['id'], 't');
      expect(opened.single.stageId, 's');
      expect(opened.single.projectId, 'p');
      expect(node['title'], 'Новый замер');
      await tap(t, project);
      expect(opened.last.projectId, 'other');
      expect(opened.last.task, isNull);
      disk.write = Completer();
      await t.enterText(title, 'Новая запись');
      await t.tap(task);
      node['taskId'] = 'h';
      disk.write!.complete();
      await t.pumpAndSettle();
      expect(opened, hasLength(2));
    },
  );

  testWidgets(
    'same task title can be disambiguated by location without relinking the project',
    (t) async {
      screen(t);
      final disk = _Disk();
      _seed(disk.document.data);
      final opened = <PlanningDestination>[];
      await t.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: PlanningPage(
              store: disk,
              initialNodeId: 'a',
              openLinked: (view, target) => opened.add(target),
            ),
          ),
        ),
      );
      await t.pumpAndSettle();
      await tap(t, find.text('Обмеры'));
      final dialog = find.byType(Dialog);
      expect(
        find.descendant(of: dialog, matching: find.text('Обмеры')),
        findsNWidgets(2),
      );
      await t.enterText(
        find.descendant(of: dialog, matching: find.byType(TextField)),
        'дом',
      );
      await t.pumpAndSettle();
      await tap(t, find.descendant(of: dialog, matching: find.text('Обмеры')));
      expect(find.text('Подготовка комнаты'), findsNothing);
      await tap(t, task);
      expect(opened.single.task?['id'], 'h');
      expect(opened.single.projectId, isNull);
      expect(opened.single.stageId, isNull);
      expect(planningNodes(disk.document.data)[2]['projectId'], 'other');
    },
  );

  testWidgets(
    'link search keeps focus, scrolls with the keyboard and only unlinks explicitly',
    (t) async {
      screen(t);
      final disk = _Disk();
      final data = disk.document.data;
      _seed(data);
      final node = planningNodes(data)[2];
      for (var i = 0; i < 1200; i++) {
        data['tasks'].add(<String, dynamic>{
          'id': 'r$i',
          'title': 'Съёмка $i',
          'projectId': 'p',
        });
      }
      await t.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: PlanningPage(store: disk, initialNodeId: 'a'),
          ),
        ),
      );
      await t.pumpAndSettle();
      final dialog = find.byType(Dialog);
      final query = find.descendant(
        of: dialog,
        matching: find.byType(TextField),
      );
      await tap(t, find.text('Обмеры'));
      expect(find.text('Съёмка 1100'), findsNothing);
      for (var i = 0; i < 14; i++) {
        await t.sendKeyEvent(LogicalKeyboardKey.arrowDown);
        await t.pump();
      }
      await t.sendKeyEvent(LogicalKeyboardKey.arrowUp);
      await t.pumpAndSettle();
      expect(find.text('Съёмка 11').hitTestable(), findsOneWidget);
      await t.testTextInput.receiveAction(TextInputAction.search);
      await t.pumpAndSettle();
      expect(node['taskId'], 'r11');
      await tap(t, find.text('Съёмка 11'));
      await t.enterText(query, 'нет совпадений');
      await t.pumpAndSettle();
      expect(find.text('Снять связь'), findsNothing);
      expect(find.text('Ничего не найдено'), findsOneWidget);
      await t.testTextInput.receiveAction(TextInputAction.search);
      await t.pumpAndSettle();
      expect(dialog, findsOneWidget);
      await t.enterText(query, 'подготовка комнаты');
      await t.pumpAndSettle();
      expect(find.text('Студия · Подготовка комнаты'), findsOneWidget);
      await t.sendKeyEvent(LogicalKeyboardKey.escape);
      await t.pumpAndSettle();
      expect(dialog, findsNothing);
      expect(node['taskId'], 'r11');
      await tap(t, find.text('Съёмка 11'));
      await t.enterText(query, 'съемка 1199');
      await t.pumpAndSettle();
      await t.testTextInput.receiveAction(TextInputAction.search);
      await t.pumpAndSettle();
      expect(node['taskId'], 'r1199');
      await tap(t, find.text('Съёмка 1199'));
      await tap(t, find.text('Снять связь'));
      expect(node['taskId'], isNull);
      expect(node['projectId'], 'other');
    },
  );

  for (final dpr in [1.0, 1.25, 1.5]) {
    testWidgets(
      'fit, focus and reset preserve manual positions and links at ${dpr}x',
      (t) async {
        screen(t);
        t.view.devicePixelRatio = dpr;
        final disk = _Disk();
        _seed(disk.document.data);
        final data = disk.document.data;
        final nodes = planningNodes(data);
        nodes[0] = Map<String, dynamic>.from(nodes[0])
          ..addAll({'x': 935, 'y': 380});
        nodes[2] = Map<String, dynamic>.from(nodes[2])
          ..addAll({'x': 160, 'y': 120});
        data['planning'] = nodes.take(3).toList();
        final before = disk.document.encode();
        t.view.physicalSize = const Size(800, 650) * dpr;
        t.platformDispatcher.accessibilityFeaturesTestValue =
            const FakeAccessibilityFeatures(disableAnimations: true);
        addTearDown(t.platformDispatcher.clearAccessibilityFeaturesTestValue);
        await t.pumpWidget(
          MaterialApp(
            home: Scaffold(
              body: PlanningPage(
                store: disk,
                initialNodeId: 'a',
                openLinked: (_, _) {},
              ),
            ),
          ),
        );
        await t.pumpAndSettle();
        await tap(t, find.byTooltip('Увеличить'));
        final mouse = await t.startGesture(
          const Offset(450, 380),
          kind: PointerDeviceKind.mouse,
        );
        await mouse.moveBy(const Offset(-85, -40));
        await mouse.up();
        await t.pumpAndSettle();
        final start = t.getCenter(action);
        await tap(t, find.text('Вся карта'));
        final fitGoal = find.byKey(const ValueKey('fit-g'));
        expect(fitGoal.hitTestable(), findsOneWidget);
        expect(title, findsNothing);
        await t.drag(fitGoal, const Offset(-75, 50));
        await t.pumpAndSettle();
        expect(fitGoal, findsOneWidget);
        await t.sendKeyEvent(LogicalKeyboardKey.escape);
        await t.pumpAndSettle();
        expect(t.getCenter(action), start);
        expect(find.text('110%'), findsOneWidget);
        await t.sendKeyEvent(LogicalKeyboardKey.keyF);
        await t.pumpAndSettle();
        t.view.physicalSize = const Size(1440, 900) * dpr;
        await t.pumpAndSettle();
        expect(fitGoal.hitTestable(), findsOneWidget);
        t.view.physicalSize = const Size(800, 650) * dpr;
        await t.pumpAndSettle();
        await tap(t, fitGoal);
        final goal = find.byKey(const ValueKey('plan-node-g'));
        expect(goal.hitTestable(), findsOneWidget);
        expect(t.widget<TextField>(title).controller!.text, 'Выпуск');
        expect(find.text('100%'), findsOneWidget);
        await tap(t, find.text('Вся карта'));
        await t.sendKeyEvent(LogicalKeyboardKey.digit0);
        await t.pumpAndSettle();
        expect(goal.hitTestable(), findsOneWidget);
        await tap(t, find.text('Вся карта'));
        await tap(t, find.byKey(const ValueKey('fit-a')));
        expect(action.hitTestable(), findsOneWidget);
        expect(find.text('Подготовка комнаты'), findsOneWidget);
        expect(disk.document.encode(), before);
      },
    );
  }

  testWidgets(
    'toolbar repaints reuse the fitted drawing until the viewport changes',
    (t) async {
      screen(t);
      final disk = _Disk();
      _seed(disk.document.data);
      disk.document.data['planning'] = [
        ...planningNodes(disk.document.data),
        for (int i = 0; i < 1000; i++)
          <String, dynamic>{'id': 'n$i', 'title': 'Тема $i', 'parent': 'g'},
      ];
      await t.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: PlanningPage(store: disk, initialNodeId: 'a'),
          ),
        ),
      );
      await t.pumpAndSettle();
      await tap(t, find.text('Вся карта'));
      final layer = find.byKey(const ValueKey('planning-fit-layer'));
      final boundary = t.renderObject<RenderRepaintBoundary>(layer);
      final initialSize = boundary.size;
      final picture = boundary.debugLayer!.firstChild;
      expect(picture, isNotNull);
      boundary.debugResetMetrics();
      // Invalidate the parent, as when a toolbar ink animation ticks.
      for (var i = 0; i < 4; i++) {
        boundary.parent!.markNeedsPaint();
        await t.pump(const Duration(milliseconds: 16));
      }
      expect(boundary.debugAsymmetricPaintCount, greaterThanOrEqualTo(4));
      expect(boundary.debugSymmetricPaintCount, 0);
      expect(boundary.debugLayer!.firstChild, same(picture));
      t.view.physicalSize = const Size(800, 650);
      await t.pumpAndSettle();
      expect(boundary.size.width, lessThan(initialSize.width));
      expect(boundary.debugLayer!.firstChild, isNot(same(picture)));
      await t.sendKeyEvent(LogicalKeyboardKey.escape);
      await t.pumpAndSettle();
      expect(action.hitTestable(), findsOneWidget);
    },
  );

  testWidgets(
    'miniature keeps hit testing aligned with an offscreen branch after resize',
    (t) async {
      screen(t);
      final disk = _Disk();
      final data = disk.document.data;
      data['planning'] = [
        for (int i = 0; i < 250; i++)
          <String, dynamic>{
            'id': 'n$i',
            'title': 'Тема $i',
            if (i.isOdd) 'parent': 'n${i - 1}',
            'x': i.isOdd ? 40 : 290,
            'y': 60 + (i ~/ 2) * 92,
          },
      ];
      final before = disk.document.encode();
      await t.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: PlanningPage(store: disk, initialNodeId: 'n1'),
          ),
        ),
      );
      await t.pumpAndSettle();
      await tap(t, find.text('Вся карта'));
      t.view.physicalSize = const Size(800, 650);
      await t.pumpAndSettle();
      final view = t.getRect(find.byKey(const ValueKey('planning-fit-layer')));
      // Positions are in graph coordinates before the painter's transform.
      // The first row belongs to the selected route. Check that the selected
      // nodes are separate from regular nodes and are drawn last.
      final graph = find.descendant(
        of: find.byKey(const ValueKey('planning-fit-layer')),
        matching: find.byType(CustomPaint),
      );
      final color = VectorTheme.dark.color;
      expect(
        graph,
        paints
          ..path(style: PaintingStyle.stroke)
          ..path(style: PaintingStyle.stroke)
          ..path(
            color: color(VectorColor.text3),
            includes: [const Offset(135, 152), const Offset(135, 11468)],
            excludes: [const Offset(135, 60)],
          )
          ..path(
            color: color(VectorColor.text1),
            includes: [const Offset(385, 152), const Offset(385, 11468)],
            excludes: [const Offset(385, 60)],
          )
          ..path(
            color: color(VectorColor.accent),
            includes: [const Offset(135, 60), const Offset(385, 60)],
          ),
      );
      // Bottom-right root. The narrow viewport fits vertically with a 16 px inset.
      final z = (view.height - 32) / (124 * 92 + 60);
      await t.tapAt(
        Offset(view.center.dx + 125 * z, view.bottom - 16 - 30 * z),
      );
      await t.pumpAndSettle();
      expect(t.widget<TextField>(title).controller!.text, 'Тема 248');
      expect(
        find.byKey(const ValueKey('plan-node-n248')).hitTestable(),
        findsOneWidget,
      );
      expect(disk.document.encode(), before);
    },
  );

  testWidgets(
    'large fit uses a single drawing and restores the selected action',
    (t) async {
      screen(t);
      final disk = _Disk();
      _seed(disk.document.data);
      final data = disk.document.data;
      data['planning'] = [
        ...planningNodes(data),
        for (int i = 0; i < 1000; i++)
          <String, dynamic>{'id': 'p$i', 'title': 'Узел $i'},
      ];
      await t.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: PlanningPage(store: disk, initialNodeId: 'a'),
          ),
        ),
      );
      await t.pumpAndSettle();
      await tap(t, find.text('Вся карта'));
      expect(find.byKey(const ValueKey('fit-a')), findsNothing);
      expect(find.text('Узел 999'), findsNothing);
      await tap(t, find.byTooltip('Сбросить масштаб'));
      expect(action.hitTestable(), findsOneWidget);
    },
  );

  testWidgets(
    'zoom holds a world point under the cursor and does not change data',
    (t) async {
      screen(t);
      final disk = _Disk();
      _seed(disk.document.data);
      final before = disk.document.encode();
      await t.pumpWidget(
        MaterialApp(
          home: Scaffold(body: PlanningPage(store: disk)),
        ),
      );
      await t.pumpAndSettle();
      final cursor = t.getCenter(find.byKey(const ValueKey('plan-node-g')));
      await t.sendKeyDownEvent(LogicalKeyboardKey.altLeft);
      await t.sendEventToBinding(
        PointerScrollEvent(
          position: cursor,
          scrollDelta: const Offset(0, -120),
        ),
      );
      await t.sendKeyUpEvent(LogicalKeyboardKey.altLeft);
      await t.pumpAndSettle();
      expect(find.text('110%'), findsOneWidget);
      expect(
        (t.getCenter(find.byKey(const ValueKey('plan-node-g'))) - cursor)
            .distance,
        lessThan(1),
      );
      expect(disk.document.encode(), before);
    },
  );
}
