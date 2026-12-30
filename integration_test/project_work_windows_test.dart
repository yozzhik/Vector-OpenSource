import 'dart:io';
import 'dart:ui' as ui;

import 'package:flutter/rendering.dart';
import 'package:vector/features/tasks/list_tasks.dart';
import 'package:vector/features/projects/projects.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:integration_test/integration_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:vector/data/workspace_store.dart';
import 'package:vector/main.dart';

void main() {
  IntegrationTestWidgetsFlutterBinding.ensureInitialized();
  testWidgets('Windows roadmap, board, filters and restart', (tester) async {
    final directory = await Directory.systemTemp.createTemp(
      'vector-project-ui-',
    );
    final store = await WorkspaceStore.open(directory);
    final frame = GlobalKey();
    final capture = const String.fromEnvironment('VECTOR_CAPTURE_DIR');
    tester.view.devicePixelRatio = 1;
    tester.view.physicalSize = const Size(1440, 900);
    tester.testTextInput.register();
    Future<void> screenshot(String name) async {
      if (capture.isEmpty) return;
      final boundary =
          frame.currentContext!.findRenderObject()! as RenderRepaintBoundary;
      final image = await boundary.toImage();
      try {
        final bytes = await image.toByteData(format: ui.ImageByteFormat.png);
        await File.fromUri(Directory(capture).uri.resolve(name))
            .writeAsBytes(bytes!.buffer.asUint8List());
      } finally {
        image.dispose();
      }
    }

    final data = store.document.data;
    final p = createProject(title: 'Прототип', color: '#9dccb8', stages: true)
      ..addAll({
        'id': 'p',
        'members': ['me', 'a'],
        'stages': <Map<String, dynamic>>[
          {'id': 's1', 'title': 'Подготовка'},
          {'id': 's2', 'title': 'Запуск'},
        ],
        'groups': <Map<String, dynamic>>[
          {'id': 'g', 'title': 'Макеты', 'stageId': 's1'},
        ],
      });
    data['projects'].add(p);
    data['members'].add({'id': 'a', 'name': 'Анна', 'color': '#9dccb8'});
    for (final (i, title) in ['Эскиз', 'Сборка', 'Замеры'].indexed) {
      data['tasks'].add(
        createListTask(
          store.document,
          'project',
          title,
          DateTime.now(),
          project: p,
        )..addAll({
          'id': 't$i',
          'status': ['todo', 'doing', 'done'][i],
          'stageId': i == 2 ? 's2' : 's1',
          'groupId': i == 0 ? 'g' : null,
          'assignee': ['me', 'a', null][i],
        }),
      );
    }
    Future<void> settle() async {
      await tester.pumpAndSettle();
      await store.save();
      await tester.pumpAndSettle();
    }

    Future<void> tap(Finder f) async {
      await tester.tap(f);
      await settle();
    }

    Future<void> choose(String tip, String item) async {
      await tap(find.byTooltip(tip));
      await tap(find.widgetWithText(CheckedPopupMenuItem<String>, item));
    }

    Future<void> add(Finder field, String title) async {
      await tester.enterText(field, title);
      await tester.testTextInput.receiveAction(TextInputAction.done);
      await settle();
    }

    try {
      await tester.pumpWidget(
        RepaintBoundary(
          key: frame,
          child: MyApp(store: store, enableAutomaticUpdates: false),
        ),
      );
      await settle();
      await tester.tapAt(
        tester.getTopLeft(find.text('Прототип').first) + const Offset(10, 8),
      );
      await settle();
      await screenshot('work-tasks-flutter.png');
      Future<void> move(String title, Finder target, [double dy = 0]) async {
        final start = tester.getCenter(find.text(title));
        final mouse = await tester.startGesture(
          start,
          kind: ui.PointerDeviceKind.mouse,
        );
        await mouse.moveBy(const Offset(20, 0));
        await tester.pump();
        await mouse.moveTo(tester.getCenter(target) + Offset(0, dy));
        await tester.pump();
        await mouse.up();
        await settle();
      }

      final first = data['tasks'][0], second = data['tasks'][1];
      final original = first['order'];
      await choose('Сортировка задач', 'По алфавиту');
      expect(p['taskSort']['mode'], 'alpha');
      await tap(find.text('Отменить'));
      expect(p['taskSort']?['mode'] ?? 'manual', 'manual');
      await tester.tap(
        find.text('Сборка'),
        kind: ui.PointerDeviceKind.mouse,
        buttons: 2,
      );
      await settle();
      expect(find.text('Дублировать'), findsOneWidget);
      await tap(find.text('Подготовка / Макеты'));
      expect(second['groupId'], 'g');
      await tap(find.text('Отменить'));
      expect(second['groupId'], isNull);
      await move('Эскиз', find.text('Сборка'), 10);
      expect(first['order'], greaterThan(second['order'] as num));
      await tap(find.text('Отменить'));
      expect(first['order'], original);
      await move('Эскиз', find.text('Запуск'));
      expect(first['stageId'], 's2');
      expect(first['groupId'], isNull);
      await tap(find.text('Отменить'));
      expect(first['stageId'], 's1');
      expect(first['groupId'], 'g');
      await tap(find.text('Подготовка'));
      await move('Сборка', find.textContaining('Макеты  '));
      expect(second['groupId'], 'g');
      await tap(find.text('Отменить'));
      expect(second['groupId'], isNull);
      Future<void> contextAction(Finder target, String action) async {
        await tester.tap(target, kind: ui.PointerDeviceKind.mouse, buttons: 2);
        await settle();
        await tap(find.text(action));
      }

      await contextAction(find.textContaining('Макеты  '), 'Перенести в этап…');
      await tap(find.widgetWithText(PopupMenuItem<String>, 'Запуск'));
      expect(first['stageId'], 's2');
      expect(p['groups'].first['stageId'], 's2');
      await tap(find.text('Отменить'));
      expect(first['stageId'], 's1');
      expect(p['groups'].first['stageId'], 's1');
      await contextAction(find.textContaining('Макеты  '), 'Удалить группу');
      expect(first['groupId'], isNull);
      await tap(find.text('Отменить'));
      expect(first['groupId'], 'g');
      await contextAction(find.text('Подготовка'), 'Удалить этап');
      expect(first['stageId'], isNull);
      expect(p['groups'].first['stageId'], isNull);
      await tap(find.text('Отменить'));
      expect(first['stageId'], 's1');
      expect(p['groups'].first['stageId'], 's1');
      await tap(find.text('Подготовка'));
      await contextAction(find.text('Сборка'), 'Удалить');
      expect(data['tasks'], hasLength(2));
      await tap(find.text('Отменить'));
      expect(data['tasks'][1], same(second));
      for (final ratio in [1.25, 1.5]) {
        tester.view.devicePixelRatio = ratio;
        tester.view.physicalSize = const Size(1080, 900);
        await settle();
        await screenshot('narrow-$ratio.png');
        expect(tester.takeException(), isNull);
        await tap(find.byTooltip('Доска'));
        await screenshot('board-$ratio.png');
        await tap(find.byTooltip('Календарь проекта'));
        await screenshot('calendar-$ratio.png');
        expect(find.text('Событие'), findsOneWidget);
        await tap(find.text('Чат').last);
        expect(find.byTooltip('Отправить'), findsOneWidget);
        await screenshot('chat-$ratio.png');
        await tap(find.text('Задачи').last);
        expect(find.text('Сборка'), findsOneWidget);
        expect(tester.takeException(), isNull);
      }
      tester.view.devicePixelRatio = 1;
      tester.view.physicalSize = const Size(1440, 900);
      await settle();
      await tap(find.text('Все задачи').last);
      await tap(find.byTooltip('Доска'));
      await screenshot('work-board-flutter.png');
      await tap(find.byTooltip('Календарь проекта'));
      await screenshot('work-calendar-flutter.png');
      await tap(find.text('Чат').last);
      await screenshot('work-chat-flutter.png');
      await tap(find.text('Задачи').last);
      await tap(find.byTooltip('Доска'));
      await choose('Фильтр по исполнителю', 'Только мои');
      expect(find.text('Эскиз'), findsOneWidget);
      expect(find.text('Сборка'), findsNothing);
      await choose('Фильтр по исполнителю', 'Все исполнители');
      await choose('Фильтр по этапу или группе', 'Макеты');
      expect(find.text('Сборка'), findsNothing);
      await add(find.byKey(const ValueKey('add-doing')), 'Разметка');
      expect(data['tasks'].last['groupId'], 'g');
      expect(data['tasks'].last['status'], 'doing');
      final from = find.byKey(const ValueKey('card-t0'));
      await tester.drag(
        from,
        tester.getCenter(find.text('Готово')) - tester.getCenter(from),
      );
      await settle();
      expect(data['tasks'].first['status'], 'done');
      await tap(find.byTooltip('Список'));
      await tap(find.text('Подготовка'));
      await tap(find.textContaining('Макеты  '));
      await tester.pump(const Duration(milliseconds: 350));
      await settle();
      await add(find.byType(TextField), 'Правка');
      expect(data['tasks'].last['stageId'], 's1');
      expect(data['tasks'].last['groupId'], 'g');
      await tester.pumpWidget(const SizedBox());
      await store.close();
      final disk = await WorkspaceStore.open(directory);
      try {
        final tasks = disk.document.data['tasks'];
        expect(tasks.first['status'], 'done');
        expect(tasks.first['completed'], isNotNull);
        expect(tasks.last['groupId'], 'g');
        expect(tasks.last['title'], 'Правка');
      } finally {
        await disk.close();
      }
    } finally {
      await store.close();
      tester.view.resetPhysicalSize();
      tester.view.resetDevicePixelRatio();
      await directory.delete(recursive: true);
    }
  });
}
