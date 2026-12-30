import 'dart:io';
import 'dart:ui' as ui;

import 'package:flutter/gestures.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:integration_test/integration_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:vector/data/workspace_store.dart';
import 'package:vector/features/projects/projects.dart';
import 'package:vector/features/tasks/list_tasks.dart';
import 'package:vector/features/tasks/task_inspector.dart';
import 'package:vector/main.dart';

void main() {
  IntegrationTestWidgetsFlutterBinding.ensureInitialized();
  testWidgets('Windows custom tabs, laboratory editor, tree and files', (
    tester,
  ) async {
    final dir = await Directory.systemTemp.createTemp('vector-tab-ui-');
    final store = await WorkspaceStore.open(dir);
    final project = createProject(
      title: 'Архитектура',
      color: '#9dccb8',
      stages: false,
    )..['id'] = 'p';
    project['notes'] = <Map<String, dynamic>>[
      {
        'id': 'n1',
        'title': 'Черновик',
        'body': '# Спецификация платы',
        'updated': 1,
        'created': 1,
        'pinned': false,
        'folderId': null,
        'labOrder': 1000,
      },
    ];
    project['attachments'] = <Map<String, dynamic>>[
      {
        'id': 'a0',
        'name': 'Схема.txt',
        'ownerId': 'me',
        'type': 'text/plain',
        'size': 2,
        'data': 'data:text/plain;base64,T0s=',
        'labOrder': 2000,
        'created': 2,
      },
      {
        'id': 'a1',
        'name': 'dot.png',
        'ownerId': 'me',
        'type': 'image/png',
        'size': 68,
        'data': 'data:image/png;base64,iVBORw0KGgoAAAANSUhEUgAAAAEAAAABCAQAAAC1HAwCAAAAC0lEQVR42mNkYAAAAAYAAjCB0C8AAAAASUVORK5CYII=',
        'labOrder': 3000,
        'created': 3,
      },
    ];
    store.document.data['projects'].add(project);
    store.document.data['tasks'].add(
      createListTask(
        store.document,
        'project',
        'Собрать схему',
        DateTime.now(),
        project: project,
      )..['id'] = 't1',
    );
    final frame = GlobalKey();
    tester.view.devicePixelRatio = 1;
    tester.view.physicalSize = const Size(1440, 900);
    tester.testTextInput.register();

    Future<void> tap(Finder f) async {
      await tester.tap(f);
      await tester.pumpAndSettle();
    }

    Future<void> settle() async {
      await tester.pumpAndSettle();
      await store.save();
      await tester.pumpAndSettle();
    }

    Future<void> rightClick(Finder f) async {
      final gesture = await tester.startGesture(
        tester.getCenter(f),
        kind: PointerDeviceKind.mouse,
        buttons: kSecondaryMouseButton,
      );
      await gesture.up();
      await tester.pumpAndSettle();
    }

    Future<void> drag(Finder source, Offset targetOffset) async {
      final gesture = await tester.startGesture(
        tester.getCenter(source),
        kind: PointerDeviceKind.mouse,
      );
      await gesture.moveBy(const Offset(12, 0));
      await tester.pump();
      await gesture.moveTo(targetOffset);
      await tester.pump();
      await gesture.up();
      await tester.pumpAndSettle();
    }

    Future<void> wait(int milliseconds) async {
      await Future<void>.delayed(Duration(milliseconds: milliseconds));
      await tester.pumpAndSettle();
    }

    Future<void> until(bool Function() ready) async {
      final end = DateTime.now().add(const Duration(milliseconds: 4000));
      while (DateTime.now().isBefore(end)) {
        await tester.pump(const Duration(milliseconds: 50));
        if (ready()) return;
        await Future<void>.delayed(const Duration(milliseconds: 50));
      }
      await tester.pumpAndSettle();
    }

    Future<void> search(String q) async {
      Focus.of(tester.element(find.byType(Scaffold).first)).requestFocus();
      await tester.pump();
      for (var attempt = 0; attempt < 3; attempt++) {
        await tester.sendKeyDownEvent(LogicalKeyboardKey.controlLeft);
        await tester.sendKeyEvent(LogicalKeyboardKey.keyK);
        await tester.sendKeyUpEvent(LogicalKeyboardKey.controlLeft);
        await tester.pumpAndSettle();
        if (find.byType(Dialog).evaluate().isNotEmpty) break;
        await wait(250);
      }
      await tester.enterText(
        find
            .descendant(
              of: find.byType(Dialog),
              matching: find.byType(TextField),
            )
            .first,
        q,
      );
      await tester.pumpAndSettle();
    }

    Future<void> capture(String name) async {
      const folder = String.fromEnvironment('VECTOR_CAPTURE_DIR');
      if (folder.isEmpty) return;
      ScaffoldMessenger.of(tester.element(find.byType(Scaffold).first))
          .removeCurrentSnackBar();
      await tester.pumpAndSettle();
      final image =
          await (frame.currentContext!.findRenderObject()
                  as RenderRepaintBoundary)
              .toImage();
      try {
        final bytes = await image.toByteData(format: ui.ImageByteFormat.png);
        await File.fromUri(Directory(folder).uri.resolve(name))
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
      await tap(find.byTooltip('Пространства'));
      await tap(find.text('Создать вкладку'));
      await tester.enterText(find.byType(TextFormField).first, 'План недели');
      await tester.enterText(
        find.byType(TextFormField).last,
        '# План обсуждения',
      );
      await tap(find.text('Создать вкладку'));
      await until(() => find.byType(SelectableText).evaluate().isNotEmpty);
      expect(find.byType(SelectableText), findsWidgets);
      await capture('custom-note-flutter-dark-1440x900.png');
      await tap(find.byTooltip('Новая вкладка'));
      await tester.enterText(find.byType(TextFormField).first, 'Вторая');
      await tester.pumpAndSettle();
      await tap(find.text('Создать вкладку'));
      await wait(260);
      final source = find.byTooltip('Вторая'),
          target = find.byTooltip('План недели');
      final dragTab = await tester.startGesture(
        tester.getCenter(source),
        kind: PointerDeviceKind.mouse,
      );
      await dragTab.moveBy(const Offset(0, -12));
      await tester.pump();
      await dragTab.moveTo(tester.getTopLeft(target) + const Offset(7, 2));
      await tester.pump();
      await dragTab.up();
      await tester.pumpAndSettle();
      expect(store.document.data['customTabs'].first['title'], 'Вторая');
      await tap(find.byTooltip('Удалить вкладку'));
      await wait(260);
      await tap(find.byTooltip('План недели'));
      await tap(find.text('Настроить'));
      await tap(find.widgetWithText(ChoiceChip, 'Задачи'));
      await tap(find.text('Сохранить'));
      await wait(260);
      expect(find.text('Задачи  1'), findsOneWidget);
      await tap(find.text('Настроить'));
      await tap(find.widgetWithText(ChoiceChip, 'Календарь'));
      await tap(find.text('Сохранить'));
      await tester.pumpAndSettle();
      expect(find.byTooltip('Предыдущий месяц'), findsOneWidget);
      await tap(find.text('Настроить'));
      await tap(find.widgetWithText(ChoiceChip, 'Проект'));
      await tap(find.byType(DropdownButtonFormField<String>));
      await tap(find.text('Архитектура').last);
      await tap(find.text('Сохранить'));
      await wait(250);
      expect(find.text('Добавить задачу'), findsOneWidget);
      await search('ПЛАТЫ');
      await tester.sendKeyEvent(LogicalKeyboardKey.arrowDown);
      await tester.pumpAndSettle();
      await tester.testTextInput.receiveAction(TextInputAction.done);
      await tester.pumpAndSettle();
      expect(
        find.descendant(
          of: find.byType(AlertDialog),
          matching: find.text('ПЛАТЫ'),
        ),
        findsOneWidget,
      );
      await tap(find.text('Отмена'));
      await search('ПЛАТЫ');
      await capture('note-search-flutter-dark-1440x900.png');
      expect(find.text('Черновик'), findsOneWidget);
      await tester.testTextInput.receiveAction(TextInputAction.done);
      await tester.pumpAndSettle();
      expect(find.text('Редактировать'), findsOneWidget);
      await capture('lab-note-flutter-dark-1440x900.png');

      // Inline editor: autosave and link suggestions.
      await tap(find.text('Редактировать'));
      final titleField = find.byKey(const ValueKey('note-title-input'));
      final bodyField = find.byKey(const ValueKey('note-body-input'));
      expect(titleField, findsOneWidget);
      expect(bodyField, findsOneWidget);
      await tester.tap(titleField);
      await tester.enterText(titleField, 'Черновик');
      await tester.enterText(bodyField, '# Новый текст');
      await until(() => find.text('Сохранено').evaluate().isNotEmpty);
      expect(find.text('Сохранено'), findsOneWidget);
      expect(project['notes'][0]['body'], '# Новый текст');
      await tester.enterText(bodyField, '# Новый текст\nСм. [[');
      await wait(250);
      expect(find.text('Заметка · Черновик'), findsOneWidget);
      await capture('lab-editor-hint-flutter.png');
      await tap(find.text('Заметка · Черновик'));
      expect(
        tester.widget<TextField>(bodyField).controller!.text,
        contains('[[note:n1|Черновик]]'),
      );
      await capture('lab-editor-suggestions-flutter.png');

      // Live Preview edits one block at a time.
      await tester.enterText(bodyField, '## Заголовок\nОбычный текст');
      await tap(find.text('Live Preview'));
      expect(bodyField, findsNothing);
      expect(find.text('Заголовок'), findsOneWidget);
      await capture('lab-live-flutter.png');
      await tap(find.byKey(const ValueKey('lab-live-block-0')));
      final liveSource = find.byKey(const ValueKey('lab-live-source-0'));
      expect(liveSource, findsOneWidget);
      await tester.enterText(liveSource, '## Правка в блоке');
      await tester.pump();
      await tester.tap(titleField);
      await until(
        () => project['notes'][0]['body'] == '## Правка в блоке\nОбычный текст',
      );
      expect(project['notes'][0]['body'], '## Правка в блоке\nОбычный текст');

      // Two panes preview and Ctrl+Enter save.
      await tap(find.text('Два окна'));
      expect(bodyField, findsOneWidget);
      expect(find.text('Правка в блоке'), findsWidgets);
      await tester.enterText(
        bodyField,
        '## Правка в блоке\n[[task:t1|Сделать схему]]\n[[Будущее]]\n![[dot.png]]',
      );
      await wait(300);
      expect(find.text('Сделать схему'), findsWidgets);
      await capture('lab-editor-split-flutter.png');
      await tester.tap(bodyField);
      await tester.pump();
      await tester.sendKeyDownEvent(LogicalKeyboardKey.controlLeft);
      await tester.sendKeyEvent(LogicalKeyboardKey.enter);
      await tester.sendKeyUpEvent(LogicalKeyboardKey.controlLeft);
      await tester.pumpAndSettle();
      expect(bodyField, findsNothing);
      expect(project['notes'][0]['body'], contains('![[dot.png]]'));
      expect(find.byType(Image), findsOneWidget);
      await capture('lab-note-links-flutter.png');

      // Link to a task opens its inspector; back returns to the note.
      await tap(find.text('Сделать схему'));
      expect(find.byType(TaskInspector), findsOneWidget);
      expect(find.text('Собрать схему'), findsWidgets);
      await tap(find.byTooltip('Назад'));
      expect(find.text('Редактировать'), findsOneWidget);

      // Unresolved link creates a missing note and resolves.
      await tap(find.text('Будущее'));
      expect(find.text('«Будущее» ещё не существует'), findsOneWidget);
      await tap(find.text('Создать заметку в проекте'));
      expect(project['notes'], hasLength(2));
      expect(project['notes'].last['title'], 'Будущее');
      await tap(find.text('Будущее').first);
      expect(find.text('Будущее'), findsWidgets);
      await tap(find.text('Черновик').first);
      expect(find.text('Редактировать'), findsOneWidget);

      // Tree: inline folder creation, selection and new note in folder.
      await tap(find.byTooltip('Новая папка'));
      final inline = find.byKey(const ValueKey('lab-inline-rename'));
      await until(() => inline.evaluate().isNotEmpty);
      expect(inline, findsOneWidget);
      await tester.enterText(inline, 'Исследования');
      await tester.testTextInput.receiveAction(TextInputAction.done);
      await tester.pumpAndSettle();
      expect(project['labFolders'].single['name'], 'Исследования');
      await tap(find.text('Исследования'));
      await tap(find.text('Исследования'));
      await tap(find.byTooltip('Новая заметка'));
      await tester.enterText(titleField, 'Замеры');
      await tester.enterText(
        bodyField,
        'Стенд включён [[note:n1|К черновику]]',
      );
      await tap(find.text('Готово'));
      expect(bodyField, findsNothing);
      final folderId = project['labFolders'].single['id'];
      expect(project['notes'].last['title'], 'Замеры');
      expect(project['notes'].last['folderId'], folderId);
      await tap(find.byTooltip('Закрепить заметку'));
      expect(project['notes'].last['pinned'], true);

      // Wiki link and backlink navigation.
      await tap(find.text('К черновику'));
      expect(find.text('Ссылки сюда'), findsOneWidget);
      expect(find.text('Замеры'), findsWidgets);
      await tap(find.text('Замеры').last);
      expect(find.byTooltip('Открепить заметку'), findsOneWidget);

      // Graph uses resolved links to notes, tasks and files.
      await tap(find.text('Карта связей'));
      expect(
        find.textContaining(RegExp(r'^\d+ записей · \d+ связей$')),
        findsOneWidget,
      );
      await capture('lab-graph-flutter.png');
      await tap(find.text('Будущее').last);
      expect(find.text('Редактировать'), findsOneWidget);

      // File catalog: filters, star, linked images, tree and undo delete.
      await tap(find.text('Файлы'));
      expect(find.text('Файлы проекта · 2'), findsOneWidget);
      expect(find.text('Схема.txt'), findsOneWidget);
      expect(find.text('dot.png'), findsOneWidget);
      await tap(find.byTooltip('Избранное').first);
      await settle();
      expect(
        project['attachments'].firstWhere((a) => a['id'] == 'a0')['starred'],
        true,
      );
      await tap(find.text('Избранное'));
      expect(find.text('Схема.txt'), findsOneWidget);
      expect(find.text('dot.png'), findsNothing);
      await tap(find.text('Вложения заметок'));
      expect(find.text('dot.png'), findsOneWidget);
      expect(find.text('Схема.txt'), findsNothing);
      await tap(find.text('Дерево'));
      expect(find.text('Исследования'), findsOneWidget);
      await capture('lab-files-flutter.png');
      await tap(find.text('Все'));
      await tap(find.text('Миниатюры'));
      await tap(find.byTooltip('Удалить файл').first);
      expect(project['attachments'], hasLength(1));
      expect(find.text('Файл удалён'), findsOneWidget);
      await tap(find.text('Отменить'));
      await settle();
      expect(project['attachments'], hasLength(2));

      // Materials tree: drag into and out of a folder, sorting and rename.
      await tap(find.text('Материалы'));
      await drag(
        find.text('Черновик').first,
        tester.getCenter(find.text('Исследования')),
      );
      await settle();
      expect(project['notes'].first['folderId'], folderId);
      await drag(
        find.text('Черновик').first,
        tester.getCenter(find.text('Будущее').first) + const Offset(0, -10),
      );
      await settle();
      expect(project['notes'].first['folderId'], isNull);
      final n1 = project['notes'].first;
      final n2 = project['notes'].last;
      expect((n1['labOrder'] as num) < (n2['labOrder'] as num), isTrue);

      await rightClick(find.text('Исследования'));
      await tap(find.text('Сортировка'));
      await tap(find.text('По алфавиту'));
      await settle();
      expect(project['labFolders'].single['sort'], 'name');

      await rightClick(find.text('Исследования'));
      await tap(find.text('Переименовать'));
      await until(
        () => find
            .byKey(const ValueKey('lab-inline-rename'))
            .evaluate()
            .isNotEmpty,
      );
      await tester.enterText(
        find.byKey(const ValueKey('lab-inline-rename')),
        'Лаборатория',
      );
      await tester.testTextInput.receiveAction(TextInputAction.done);
      await tester.pumpAndSettle();
      expect(project['labFolders'].single['name'], 'Лаборатория');

      await rightClick(find.text('Лаборатория').last);
      await tap(find.text('Удалить'));
      expect(project['labFolders'], isEmpty);
      expect(find.text('Замеры'), findsWidgets);
      await tap(find.text('Отменить'));
      await settle();
      expect(project['labFolders'], hasLength(1));
      expect(project['notes'].last['folderId'], folderId);

      for (final ratio in [1.25, 1.5]) {
        tester.view.devicePixelRatio = ratio;
        tester.view.physicalSize = const Size(1080, 900);
        await tester.pumpAndSettle();
        await capture('lab-materials-$ratio.png');
        await tap(find.text('Файлы'));
        expect(find.text('Схема.txt'), findsOneWidget);
        await tap(find.text('Материалы'));
        expect(tester.takeException(), isNull);
      }
      tester.view.devicePixelRatio = 1;
      tester.view.physicalSize = const Size(1440, 900);
      await tester.pumpAndSettle();

      // Final edit relies on autosave only before the restart check.
      await tap(find.text('Черновик').first);
      await tap(find.text('Редактировать'));
      await tester.enterText(bodyField, '# Финальный текст');
      await until(() => find.text('Сохранено').evaluate().isNotEmpty);
      expect(find.text('Сохранено'), findsOneWidget);
      expect(project['notes'].first['body'], '# Финальный текст');
      await tester.pumpWidget(const SizedBox());
      await tester.pumpAndSettle();
      await store.save();

      // Project context menu confirmation and undo.
      await tester.pumpWidget(
        RepaintBoundary(
          key: frame,
          child: MyApp(store: store, enableAutomaticUpdates: false),
        ),
      );
      await tester.pumpAndSettle();
      await tap(find.byTooltip('Проекты'));
      await rightClick(find.text('Архитектура').last);
      await tap(find.text('Удалить проект'));
      await tap(find.text('Удалить'));
      await wait(300);
      expect(store.document.data['projects'], isEmpty);
      await tap(find.text('Отменить'));
      await settle();
      await tester.pumpWidget(const SizedBox());
      await store.save();
      await store.close();

      final reopened = await WorkspaceStore.open(dir);
      try {
        final p = reopened.document.data['projects'].single;
        expect(p['attachments'], hasLength(2));
        expect(
          (p['attachments'] as List).firstWhere(
            (a) => a['id'] == 'a0',
          )['starred'],
          true,
        );
        expect(p['notes'].first['body'], '# Финальный текст');
        expect(
          reopened.document.data['customTabs'].single['projectId'],
          project['id'],
        );
      } finally {
        await reopened.close();
      }
    } finally {
      await store.close();
      tester.view.resetPhysicalSize();
      tester.view.resetDevicePixelRatio();
      await dir.delete(recursive: true);
    }
  });

  testWidgets(
    'calendar tab includes descendant tasks and moves only the dragged deadline',
    (tester) async {
      final dir = await Directory.systemTemp.createTemp('vector-tab-range-');
      final store = await WorkspaceStore.open(dir);
      final project = createProject(
        title: 'Источник',
        color: '#9dccb8',
        stages: false,
      );
      final child = createProject(
        title: 'Подпроект',
        color: '#9dccb8',
        stages: false,
        parentId: project['id'],
      );
      final now = DateTime.now();
      String day(int d) =>
          DateTime(now.year, now.month, d).toIso8601String().substring(0, 10);
      final task = <String, dynamic>{
        'id': 'child-task',
        'title': 'Перенести срок',
        'projectId': child['id'],
        'due': day(8),
        'status': 'todo',
        'subs': [],
        'comments': [],
      };
      final other = <String, dynamic>{
        'id': 'personal-task',
        'title': 'Вне проекта',
        'list': 'personal',
        'due': day(8),
        'status': 'todo',
        'subs': [],
        'comments': [],
      };
      final data = store.document.data;
      data['projects'].addAll([project, child]);
      data['tasks'].addAll([task, other]);
      data['customTabs'].add({
        'id': 'cal',
        'type': 'calendar',
        'title': 'Календарь источника',
        'projectId': project['id'],
      });
      data['events'].addAll([
        {
          'id': 'e',
          'title': 'Событие проекта',
          'projectId': project['id'],
          'start': day(8),
          'end': day(9),
        },
        {
          'id': 'out',
          'title': 'Другое событие',
          'projectId': null,
          'start': day(8),
          'end': day(9),
        },
      ]);
      tester.view.physicalSize = const Size(1440, 900);
      tester.view.devicePixelRatio = 1;
      try {
        await tester.pumpWidget(
          MyApp(store: store, enableAutomaticUpdates: false),
        );
        await tester.pumpAndSettle();
        await tester.tap(find.byTooltip('Календарь источника'));
        await tester.pumpAndSettle();
        expect(find.text('Вне проекта'), findsNothing);
        expect(find.text('Другое событие'), findsNothing);
        expect(find.text('Событие проекта'), findsWidgets);
        final source = find.text('Перенести срок'),
            target = find.byKey(ValueKey('calendar-day:${day(10)}'));
        final drag = await tester.startGesture(
          tester.getCenter(source),
          kind: PointerDeviceKind.mouse,
        );
        await drag.moveBy(const Offset(12, 0));
        await tester.pump();
        await drag.moveTo(tester.getCenter(target));
        await tester.pump();
        await drag.up();
        await tester.pumpAndSettle();
        expect(task['due'], day(10));
        expect(other['due'], day(8));
        await store.save();
        await tester.pumpWidget(const SizedBox());
        await store.close();
        final reopened = await WorkspaceStore.open(dir);
        try {
          expect(reopened.document.data['tasks'].first['due'], day(10));
        } finally {
          await reopened.close();
        }
      } finally {
        await store.close();
        tester.view.resetPhysicalSize();
        tester.view.resetDevicePixelRatio();
        await dir.delete(recursive: true);
      }
    },
  );
}
