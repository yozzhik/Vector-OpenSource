import 'dart:io';
import 'dart:ui' as ui;

import 'package:flutter/rendering.dart';
import 'package:flutter/gestures.dart';
import 'package:vector/features/projects/projects.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:integration_test/integration_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:vector/data/workspace_store.dart';
import 'package:vector/main.dart';
import 'package:vector/features/focus/focus_links.dart';

void main() {
  IntegrationTestWidgetsFlutterBinding.ensureInitialized();
  testWidgets('Windows project creation, quick entry and durable restart', (
    tester,
  ) async {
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

    try {
      await tester.pumpWidget(
        RepaintBoundary(
          key: frame,
          child: MyApp(store: store, enableAutomaticUpdates: false),
        ),
      );
      await tester.pumpAndSettle();
      await screenshot('overview-flutter-dark-1440x900.png');
      final now = DateTime.now();
      final monday = DateTime(now.year, now.month, 8);
      final week = monday.subtract(Duration(days: monday.weekday - 1));
      String day(int offset) => DateTime(
        week.year,
        week.month,
        week.day + offset,
      ).toIso8601String().substring(0, 10);
      final ranges = [
        {
          'id': 'range-a',
          'title': 'Переход недели',
          'start': day(5),
          'end': day(9),
          'time': '',
          'note': 'Две недели',
        },
        {
          'id': 'range-b',
          'title': 'Наложение',
          'start': day(6),
          'end': day(8),
          'time': '',
          'note': '',
        },
      ];
      (store.document.data['events'] as List).addAll(ranges);
      await tester.tap(find.byTooltip('События'));
      await tester.pumpAndSettle();
      expect(find.text('Переход недели'), findsAtLeastNWidgets(2));
      await screenshot('events-ranges-flutter-dark-1440x900.png');
      await tester.tap(find.text('Переход недели').first);
      await tester.pumpAndSettle();
      expect(find.text('Две недели'), findsOneWidget);
      await tester.tap(find.text('Отмена'));
      await tester.pumpAndSettle();
      (store.document.data['events'] as List).removeWhere(
        (e) => ranges.contains(e),
      );
      await tester.tap(find.byTooltip('Задачи'));
      await tester.pumpAndSettle();
      expect(find.text('Нет активных задач'), findsOneWidget);
      await screenshot('mine-flutter-dark-1440x900.png');
      await tester.tap(find.byTooltip('События'));
      await tester.pumpAndSettle();
      await screenshot('events-flutter-dark-1440x900.png');
      await tester.tap(find.text('Событие').last);
      await tester.pumpAndSettle();
      await tester.enterText(find.byType(TextFormField).first, 'Встреча');
      await tester.enterText(find.byType(TextFormField).last, 'Повестка');
      await tester.pump();
      await tester.tap(find.text('Добавить событие'));
      await tester.pumpAndSettle();
      expect(find.textContaining('Встреча'), findsWidgets);
      await tester.tap(find.byTooltip('Проекты'));
      await tester.pumpAndSettle();
      await screenshot('projects-flutter-dark-1440x900.png');
      await tester.tap(find.text('Новый проект').first);
      await tester.pumpAndSettle();
      await tester.enterText(find.byType(TextFormField), 'Макет');
      await tester.pump();
      await tester.tap(find.text('Создать проект'));
      await tester.pumpAndSettle();
      for (
        var i = 0;
        i < 50 && find.text('Добавить задачу').evaluate().isEmpty;
        i++
      ) {
        await tester.pump(const Duration(milliseconds: 100));
      }
      expect(find.text('Добавить задачу'), findsOneWidget);
      await screenshot('project-tasks-flutter-dark-1440x900.png');
      await tester.enterText(find.byType(TextField), 'Сверить !сегодня @я');
      await tester.testTextInput.receiveAction(TextInputAction.done);
      await store.save();
      await tester.pumpAndSettle();
      expect(find.text('Сверить'), findsOneWidget);
      await tester.tap(find.byTooltip('Календарь проекта'));
      await tester.pumpAndSettle();
      expect(find.text('Сверить'), findsOneWidget);
      expect(find.textContaining('Встреча'), findsNothing);
      await tester.tap(find.byTooltip('Список'));
      await tester.pumpAndSettle();
      expect(find.text('Добавить задачу'), findsOneWidget);
      await tester.tap(find.byTooltip('Задачи'));
      await tester.pumpAndSettle();
      expect(find.text('Сверить'), findsOneWidget);
      final extra = createProject(
        title: 'Дополнительный',
        color: '#9dccb8',
        stages: false,
      );
      final projects = store.document.data['projects'] as List;
      projects.add(extra);
      await store.save();
      await tester.pumpAndSettle();
      final source = find.text('Дополнительный').first;
      final target = find.text('Макет').first;
      final mouse = await tester.startGesture(
        tester.getCenter(source),
        kind: PointerDeviceKind.mouse,
      );
      await mouse.moveBy(const Offset(0, -12));
      await tester.pump();
      await mouse.moveTo(tester.getTopLeft(target) + const Offset(8, 2));
      await tester.pump();
      await mouse.up();
      await tester.pumpAndSettle();
      expect(projects.first['id'], extra['id']);
      projects.remove(extra);
      await store.save();
      await tester.pumpAndSettle();
      final contextMenu = await tester.startGesture(
        tester.getCenter(find.byTooltip('Дом')),
        kind: PointerDeviceKind.mouse,
        buttons: kSecondaryMouseButton,
      );
      await contextMenu.up();
      await tester.pumpAndSettle();
      await tester.tap(find.text('Скрыть «Дом»'));
      await tester.pumpAndSettle();
      expect(find.byTooltip('Дом'), findsNothing);
      await tester.tap(find.byTooltip('Настройки'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Показать «Дом»'));
      await tester.pumpAndSettle();
      expect(find.byTooltip('Дом'), findsOneWidget);
      await tester.tap(find.byTooltip('Приоритеты'));
      await tester.pumpAndSettle();
      await screenshot('focus-flutter-dark-1440x900.png');
      await tester.tap(find.text('Добавить приоритет'));
      await tester.pumpAndSettle();
      await tester.enterText(find.byType(TextFormField).first, 'Запуск');
      await tester.tap(find.byTooltip('Добавить связь'));
      await tester.pumpAndSettle();
      await tester.tap(
        find.widgetWithText(CheckedPopupMenuItem<TargetKey>, 'Макет'),
      );
      await tester.pumpAndSettle();
      expect(find.text('0/1'), findsOneWidget);
      await screenshot('focus-project-link-flutter-dark-1440x900.png');
      await tester.tap(find.text('Макет').last);
      await tester.pumpAndSettle();
      expect(find.text('Добавить задачу'), findsOneWidget);
      await tester.tap(find.byTooltip('Чат'));
      await tester.pumpAndSettle();
      await screenshot('chat-flutter-dark-1440x900.png');
      await tester.enterText(find.byType(TextField), 'Сообщение для проверки');
      await tester.tap(find.byTooltip('Отправить'));
      await tester.pumpAndSettle();
      await store.save();
      await tester.tap(find.byTooltip('Пространства'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Новое пространство'));
      await tester.pumpAndSettle();
      await tester.enterText(
        find.descendant(
          of: find.byType(AlertDialog),
          matching: find.byType(TextField),
        ),
        'Отдельное',
      );
      await tester.tap(find.text('Создать'));
      await tester.pumpAndSettle();
      for (
        var i = 0;
        i < 50 && store.document.data['workspace'] != 'Отдельное';
        i++
      ) {
        await tester.pump(const Duration(milliseconds: 100));
      }
      expect(store.document.data['focus'], isEmpty);
      await tester.pumpAndSettle();
      await tester.tap(find.byTooltip('Пространства'));
      await tester.pumpAndSettle();
      await tester.tap(
        find.widgetWithText(
          CheckedPopupMenuItem<String>,
          'Личное пространство',
        ),
      );
      await tester.pumpAndSettle();
      for (var i = 0; i < 50 && store.document.data['focus'].isEmpty; i++) {
        await tester.pump(const Duration(milliseconds: 100));
      }
      expect(store.document.data['focus'].single['title'], 'Запуск');
      await tester.pumpWidget(const SizedBox());
      await store.close();
      final reopened = await WorkspaceStore.open(directory);
      try {
        final event = reopened.document.data['events'].single;
        expect(event['title'], 'Встреча');
        expect(event['note'], 'Повестка');
        await tester.pumpWidget(
          MyApp(store: reopened, enableAutomaticUpdates: false),
        );
        await tester.pumpAndSettle();
        await tester.tap(find.textContaining('Встреча'));
        await tester.pumpAndSettle();
        expect(find.byType(AlertDialog), findsOneWidget);
        expect(find.text('Повестка'), findsOneWidget);
        await tester.tap(find.text('Отмена'));
        await tester.pumpAndSettle();
        expect(find.textContaining('Встреча'), findsWidgets);
        await tester.pumpWidget(const SizedBox());
        final project = reopened.document.data['projects'].single;
        final task = reopened.document.data['tasks'].single;
        expect(
          reopened.document.data['chat'].single['text'],
          'Сообщение для проверки',
        );
        final priority = reopened.document.data['focus'].single;
        expect(priority['title'], 'Запуск');
        expect(priority['links'].single, {
          'type': 'project',
          'id': project['id'],
        });
        expect(project['title'], 'Макет');
        expect(task['projectId'], project['id']);
        expect(task['assignee'], 'me');
        expect(task['list'], isNull);
      } finally {
        await reopened.close();
      }
    } finally {
      await store.close();
      tester.view.resetPhysicalSize();
      tester.view.resetDevicePixelRatio();
      await directory.delete(recursive: true);
    }
  });
}
