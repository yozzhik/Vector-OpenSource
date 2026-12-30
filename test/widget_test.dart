import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';
import 'package:vector/data/workspace_store.dart';
import 'package:vector/core/updates/updates.dart' show vectorSaveBeforeUpdate;
import 'package:vector/features/projects/projects.dart' show createProject;
import 'package:vector/main.dart';

void main() {
  testWidgets('update flushes the active note before the autosave timer', (
    tester,
  ) async {
    tester.view.physicalSize = const Size(1440, 900);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    final directory = (await tester.runAsync(
      () => Directory.systemTemp.createTemp('vector-update-'),
    ))!;
    final store = (await tester.runAsync(
      () => openVectorWorkspace(directory),
    ))!;
    addTearDown(() async {
      vectorSaveBeforeUpdate = null;
      await store.close();
      await directory.delete(recursive: true);
    });
    final project = createProject(
      title: 'Проверка',
      color: '#9dccb8',
      stages: false,
    );
    project['notes'] = <Map<String, dynamic>>[
      {
        'id': 'n1',
        'title': 'Черновик',
        'body': '',
        'updated': 1,
        'created': 1,
        'pinned': false,
        'folderId': null,
        'labOrder': 1000,
      },
    ];
    store.document.data['projects'].add(project);
    await tester.pumpWidget(MyApp(store: store, enableAutomaticUpdates: false));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Проверка').first);
    await tester.pumpAndSettle();
    await tester.tap(find.text('Лаборатория'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Черновик').first);
    await tester.pumpAndSettle();
    await tester.tap(find.text('Редактировать'));
    await tester.pumpAndSettle();
    await tester.enterText(
      find.byKey(const ValueKey('note-body-input')),
      'Перед обновлением',
    );
    await tester.runAsync(() => vectorSaveBeforeUpdate!());
    final saved = File.fromUri(directory.uri.resolve('workspace.json'))
        .readAsStringSync();
    await tester.pumpWidget(const SizedBox());
    expect(saved, contains('Перед обновлением'));
  });

  testWidgets(
    'personal task persists and shell navigation opens data settings',
    (tester) async {
      final directory = (await tester.runAsync(
        () => Directory.systemTemp.createTemp('vector-ui-'),
      ))!;
      final store = (await tester.runAsync(
        () => WorkspaceStore.open(directory),
      ))!;
      await tester.pumpWidget(
        MyApp(store: store, enableAutomaticUpdates: false),
      );
      await tester.pumpAndSettle();
      await tester.sendKeyEvent(LogicalKeyboardKey.keyN, character: 'т');
      await tester.pumpAndSettle();
      expect(find.byType(AlertDialog), findsOneWidget);
      await tester.tap(find.text('Отмена'));
      await tester.pumpAndSettle();
      await tester.tap(find.byType(TextField));
      await tester.sendKeyEvent(LogicalKeyboardKey.keyN, character: 'n');
      await tester.pumpAndSettle();
      expect(find.byType(AlertDialog), findsNothing);
      await tester.tap(find.byTooltip('Личные задачи'));
      await tester.pumpAndSettle();
      expect(find.text('Активных дел нет'), findsOneWidget);
      await tester.enterText(find.byType(TextField), 'Сверить !сегодня !важно');
      await tester.runAsync(() async {
        await tester.testTextInput.receiveAction(TextInputAction.done);
        await store.save();
      });
      await tester.pumpAndSettle();
      expect(find.text('Сверить'), findsOneWidget);
      await tester.tap(find.byTooltip('Дом'));
      await tester.pumpAndSettle();
      expect(find.text('Активных дел нет'), findsOneWidget);
      await tester.tap(find.byTooltip('Фильтр по исполнителю'));
      await tester.pumpAndSettle();
      await tester.tap(
        find.byWidgetPredicate(
          (w) => w is CheckedPopupMenuItem<String> && w.value == 'me',
        ),
      );
      await tester.pumpAndSettle();
      await tester.enterText(find.byType(TextField), 'Домашнее дело');
      await tester.runAsync(() async {
        await tester.testTextInput.receiveAction(TextInputAction.done);
        await store.save();
      });
      await tester.pumpAndSettle();
      expect(find.text('Домашнее дело'), findsOneWidget);
      await tester.tap(find.text('Домашнее дело'));
      await tester.pump(const Duration(milliseconds: 350));
      await tester.pumpAndSettle();
      Finder field(String hint) => find.byWidgetPredicate(
        (w) => w is TextField && w.decoration?.hintText == hint,
      );
      await tester.enterText(
        field('Добавить описание'),
        'Описание для проверки',
      );
      await tester.enterText(field('Добавить подзадачу'), 'Первый шаг');
      await tester.runAsync(() async {
        await tester.testTextInput.receiveAction(TextInputAction.done);
        await store.save();
      });
      await tester.pumpAndSettle();
      await tester.ensureVisible(field('Написать комментарий — Enter'));
      await tester.enterText(field('Написать комментарий — Enter'), 'Готово');
      await tester.runAsync(() async {
        await tester.testTextInput.receiveAction(TextInputAction.done);
        await store.save();
      });
      await tester.pumpAndSettle();
      await tester.ensureVisible(find.byTooltip('Закрыть (Esc)'));
      await tester.tap(find.byTooltip('Закрыть (Esc)'));
      await tester.pumpAndSettle();
      await tester.tap(find.byTooltip('Настройки'));
      await tester.pumpAndSettle();
      expect(find.text('Экспорт в файл'), findsOneWidget);
      await tester.tap(find.byTooltip('Назад'));
      await tester.pumpAndSettle();
      expect(find.text('Домашнее дело'), findsOneWidget);
      await tester.pumpWidget(const SizedBox());
      await tester.runAsync(() async {
        await store.close();
        final reopened = await WorkspaceStore.open(directory);
        final tasks = reopened.document.data['tasks'] as List;
        expect(tasks.last['assignee'], 'me');
        expect(tasks.last['note'], 'Описание для проверки');
        expect(tasks.last['subs'].single['title'], 'Первый шаг');
        expect(tasks.last['comments'].single['text'], 'Готово');
        final task = tasks.first;
        expect(task['priority'], 'high');
        expect(task['list'], 'personal');
        await reopened.close();
        await directory.delete(recursive: true);
      });
    },
  );
}
