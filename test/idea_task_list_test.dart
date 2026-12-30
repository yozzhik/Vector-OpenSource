import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:vector/data/vector_document.dart';
import 'package:vector/data/workspace_store.dart';
import 'package:vector/domain/ideas.dart';
import 'package:vector/features/overview/idea_writer.dart';
import 'package:vector/features/projects/projects.dart';
import 'package:vector/features/tasks/task_inspector.dart';
import 'package:vector/main.dart';
import 'package:vector/shared/vector_dialog.dart';

const source = 'Запись\n- [ ] Завтра !!! @Я\n• Звук\n2) Звук\n— Обложка';

class _Store extends Fake implements WorkspaceStore {
  @override
  final document = VectorDocument.decode('{"projects":[],"tasks":[]}');
  @override
  final JsonObject localTabs = {};
  @override
  Stream<void> get changes => const Stream.empty();
  @override
  Future<void> saveTabs() async {}
  Completer<void>? gate;
  int saves = 0;
  @override
  Future<void> save() async {
    saves++;
    await gate?.future;
  }
}

JsonObject project(String id) =>
    createProject(title: 'Студия', color: '#f2a66c', stages: true)
      ..['id'] = id
      ..['stages'] = [
        <String, dynamic>{'id': 's$id', 'title': 'Монтаж'},
      ];

void main() {
  IdeaTaskList review(WorkspaceStore store, [int index = 0]) =>
      IdeaTaskList(IdeaTaskDraft(IdeaInbox(store.document.data), index));

  test(
    'Only explicit lines or bullets, never split prose or infer metadata',
    () {
      expect(IdeaTaskList.suggestions(source), [
        'Завтра !!! @Я',
        'Звук',
        'Звук',
        'Обложка',
      ]);
      expect(IdeaTaskList.suggestions('План. Текст!\r\n\n ещё '), [
        'План. Текст!',
        'ещё',
      ]);
      expect(
        IdeaTaskList.suggestions(
          'Заголовок\n+ Плюс\n* [x] Крестик\n1. Один\n[ ] Список\n– Тире',
        ),
        ['Плюс', 'Крестик', 'Один', 'Список', 'Тире'],
      );
      expect(IdeaTaskList.suggestions('   '), isEmpty);
      expect(IdeaTaskList.suggestions('План\n- [ ]\n•\n2)\n[x]'), isEmpty);
      final long = 'Текст 👩‍🔬 ' * 2000;
      expect(IdeaTaskList.suggestions('- $long').single, long.trim());
      expect(IdeaTaskList.canSplit('a👩‍🔬b', 3), isFalse);
    },
  );

  test(
    'Merge, split and remove stay local. Select only confirmed items',
    () async {
      final store = _Store();
      final data = store.document.data..['ideas'] = [source, source];
      final writer = IdeaWriter(store);
      final list = review(store);
      final first = list.pending.first
        ..note = 'Раз'
        ..selected = true;
      final second = list.pending.elementAt(1)..note = 'Два';
      list.mergeUp(second);
      expect(first.note, 'Раз\nДва');
      expect(first.selected, isFalse);
      list.split(first, 6);
      expect(list.pending.first.id, first.id);
      expect(list.pending.elementAt(1).id, isNot(second.id));
      list.remove(list.pending.last);
      list.add('Ещё');
      expect(data['tasks'], isEmpty);
      expect(data['ideaTaskIds'], isNull);
      await expectLater(writer.createTasks(list), throwsStateError);
      final other = review(store, 1);
      for (final item in other.pending) {
        item.selected = true;
      }
      final tasks = await writer.createTasks(other);
      expect(tasks.map((e) => e['title']), IdeaTaskList.suggestions(source));
      expect(tasks.map((e) => e['id']).toSet(), hasLength(4));
      expect(tasks.map((e) => e['order']).toSet(), hasLength(4));
      expect(
        tasks.every(
          (t) =>
              t['due'] == null &&
              t['priority'] == null &&
              t['assignee'] == null &&
              t['projectId'] == null &&
              t['status'] == 'todo',
        ),
        isTrue,
      );
      first.selected = true;
      await writer.createTasks(list);
      expect(review(store).items.length, 4);
      expect(review(store).items.first.task!['note'], 'Раз\nДва');
      expect(review(store, 1).pending, isEmpty);
      expect(data['ideas'], [source, source]);
    },
  );

  test('Entire set validates before apply. Duplicate submit and stale tabs are safe', () async {
    final store = _Store();
    final p = project('a'), q = project('b');
    final data = store.document.data
      ..['ideas'] = [source]
      ..['projects'] = [p, q];
    final writer = IdeaWriter(store);
    final list = review(store), stale = review(store);
    list.pending.first.selected = true;
    list.pending.last.selected = true;
    list.destination
      ..projectId = 'a'
      ..stage = (project: 'b', id: 'sb');
    Future<void> reject() async {
      await expectLater(writer.createTasks(list), throwsStateError);
      expect(data['tasks'], isEmpty);
      expect(data['ideaTaskIds'], isNull);
      expect(store.saves, 0);
    }

    await reject();
    list.destination.stage = (project: 'a', id: 'sa');
    final stage = p['stages'].removeLast();
    await reject();
    p['stages'].add(stage);
    data['projects'].remove(p);
    await reject();
    data['projects'].add(p);
    stage['title'] = 'Переименован';
    p['title'] = 'Проект';
    list.pending.last.title = ' ';
    await reject();
    list.pending.last.title = 'Позже';
    store.gate = Completer<void>();
    final first = writer.createTasks(list);
    await expectLater(writer.createTasks(list), throwsStateError);
    store.gate!.complete();
    final saved = await first;
    expect(
      saved.every((t) => t['projectId'] == 'a' && t['stageId'] == 'sa'),
      isTrue,
    );
    expect(await writer.createTasks(list), saved);
    stale.pending.last.selected = true;
    await expectLater(writer.createTasks(stale), throwsStateError);
    await expectLater(writer.createTask(stale.destination), throwsStateError);
    expect(store.saves, 1);
    data['tasks'].removeLast();
    final reopened = review(store);
    expect(reopened.items.elementAt(1).created, isTrue);
    expect(reopened.items.elementAt(1).task, isNull);
    expect(() => reopened.remove(reopened.items.first), throwsStateError);
    await expectLater(writer.createTasks(list), throwsStateError);
    expect(store.saves, 1);
    data['ideaTaskIds'][0]['items'].add(data['ideaTaskIds'][0]['items'].first);
    expect(() => review(store), throwsStateError);
  });

  test(
    'Upgrade #67, failed disk write, retry, workspaces, export and restart',
    () async {
      final root = await Directory.systemTemp.createTemp('vector-idea-task-');
      final dir = Directory.fromUri(root.uri.resolve('data/'));
      var store = await WorkspaceStore.open(dir);
      addTearDown(() async {
        await store.close();
        await root.delete(recursive: true);
      });
      final file = File.fromUri(root.uri.resolve('previous.json'));
      final prior = {
        'id': 'existing',
        'title': 'Чужая задача',
        'assignee': 'other',
        'status': 'done',
        'due': '2027-01-03',
        'comments': [],
        'subs': [],
      };
      await file.writeAsString(
        jsonEncode({
          'schema': 1,
          'activeWs': 'a',
          'projects': [],
          'tasks': [prior],
          'workspaces': [
            {
              'id': 'a',
              'name': 'А',
              'data': {
                'ideas': [source],
                'ideaTaskIds': ['existing'],
              },
            },
          ],
        }),
      );
      await store.importFile(file);
      IdeaInbox inbox() => IdeaInbox(store.document.data);
      final writer = IdeaWriter(store);
      final list = review(store);
      expect(list.items.first.task!['id'], 'existing');
      list.pending.first.selected = true;
      list.pending.elementAt(1).selected = true;
      list.pending.last
        ..title = 'Изменено'
        ..note = 'Описание';
      final block = Directory.fromUri(dir.uri.resolve('workspace.json.tmp/'));
      await block.create();
      try {
        await expectLater(
          writer.createTasks(list),
          throwsA(isA<FileSystemException>()),
        );
      } finally {
        await block.delete();
      }
      expect(store.document.data['tasks'], [prior]);
      expect(inbox().taskIdAt(0), 'existing');
      final tasks = await writer.createTasks(list);
      expect(await writer.createTasks(list), tasks);
      tasks.first['title'] = 'Правка после создания';
      await writer.commit(inbox(), index: 0, text: 'Новый текст');
      await store.selectSpace('b', createName: 'Б');
      await expectLater(writer.createTasks(list), throwsStateError);
      await writer.commit(inbox(), text: source);
      expect(review(store).items.where((e) => e.created), isEmpty);
      await store.selectSpace('a');
      final out = File.fromUri(root.uri.resolve('next.json'));
      await store.exportFile(out);
      await store.importFile(out);
      await store.importFile(out);
      await store.close();
      store = await WorkspaceStore.open(dir);
      final resumed = review(store);
      expect(resumed.id, list.id);
      expect(resumed.pending.last.id, list.pending.last.id);
      expect(resumed.pending.last.title, 'Изменено');
      expect(resumed.pending.last.note, 'Описание');
      expect(resumed.selected, isEmpty);
      expect(resumed.items.elementAt(1).title, 'Правка после создания');
      for (final task in [prior, ...tasks]) {
        expect(inbox().sourceOf(task), 'Новый текст');
      }
      expect(store.document.data['tasks'], [prior, ...tasks]);
      resumed.pending.first.selected = true;
      final added = await IdeaWriter(store).createTasks(resumed);
      expect(added.single['title'], 'Звук');
      expect(store.document.data['tasks'], [prior, ...tasks, ...added]);
      expect(review(store).pending.single.title, 'Изменено');
    },
  );

  Future<_Store> mount(WidgetTester t, Size size, {int projects = 0}) async {
    t.view.devicePixelRatio = 1;
    t.view.physicalSize = size;
    t.platformDispatcher.accessibilityFeaturesTestValue =
        const FakeAccessibilityFeatures(disableAnimations: true);
    addTearDown(() {
      t.view.resetDevicePixelRatio();
      t.view.resetPhysicalSize();
      t.platformDispatcher.clearAccessibilityFeaturesTestValue();
    });
    final store = _Store();
    if (projects > 0) {
      store.document.data['projects'] = [
        for (var i = 0; i < projects; i++) project(i.toString()),
      ];
    }
    await t.pumpWidget(MyApp(store: store, enableAutomaticUpdates: false));
    await t.pumpAndSettle();
    return store;
  }

  final action = find.byKey(const ValueKey('idea-task-0'));
  final dialog = find.byType(VectorDialog);
  for (final size in [const Size(800, 650), const Size(1440, 900)]) {
    testWidgets('Review, edit, Esc, save and open source on $size', (t) async {
      final store = await mount(t, size, projects: 1);
      final data = store.document.data;
      Future<void> tap(Finder f) async {
        await t.pumpAndSettle();
        await t.ensureVisible(f);
        await t.tap(f);
        await t.pumpAndSettle();
      }

      await t.enterText(find.byKey(const ValueKey('idea-input')), source);
      await t.testTextInput.receiveAction(TextInputAction.done);
      await t.pumpAndSettle();
      await tap(action);
      await tap(find.text('Списком'));
      expect(
        ModalRoute.of(t.element(dialog))!.transitionDuration,
        Duration.zero,
      );
      expect(
        t
            .widget<TextButton>(find.widgetWithText(TextButton, 'Создать · 0'))
            .onPressed,
        isNull,
      );
      await tap(find.text('Добавить пункт'));
      final title = find
          .descendant(
            of: find.byType(VectorDialog).last,
            matching: find.byType(EditableText),
          )
          .first;
      expect(t.widget<EditableText>(title).focusNode.hasFocus, isTrue);
      await t.enterText(title, 'Новый пункт');
      await tap(find.widgetWithText(TextButton, 'Добавить').last);
      expect(find.byType(VectorDialog), findsOneWidget);
      expect(find.text('Новый пункт').hitTestable(), findsOneWidget);
      await tap(find.byTooltip('Объединить с предыдущим').first);
      await tap(find.byTooltip('Изменить или разделить').first);
      await t.enterText(title, 'Раз Два');
      t.widget<EditableText>(title).controller.selection =
          const TextSelection.collapsed(offset: 3);
      await t.pumpAndSettle();
      await tap(find.text('Разделить у курсора'));
      expect(find.text('Два'), findsOneWidget);
      await tap(find.byTooltip('Убрать пункт').first);
      await t.sendKeyEvent(LogicalKeyboardKey.escape);
      await t.pumpAndSettle();
      expect(data['tasks'], isEmpty);
      expect(data['ideaTaskIds'], isNull);
      await tap(action);
      await tap(find.text('Списком'));
      await tap(find.byType(Checkbox).first);
      await tap(find.byType(Checkbox).at(1));
      await tap(find.byKey(const ValueKey('idea-Проект-')));
      await tap(find.text('Студия').last);
      await tap(find.byKey(const ValueKey('idea-Этап-')));
      await tap(find.text('Монтаж').last);
      await t.sendKeyDownEvent(LogicalKeyboardKey.controlLeft);
      await t.sendKeyEvent(LogicalKeyboardKey.enter);
      await t.sendKeyUpEvent(LogicalKeyboardKey.controlLeft);
      await t.pumpAndSettle();
      expect(data['tasks'], hasLength(2));
      expect(data['tasks'].last['stageId'], 's0');
      expect(find.byType(TaskInspector), findsOneWidget);
      await tap(find.byTooltip('Открыть проект').last);
      await tap(find.text('Исходная мысль'));
      expect(
        t
            .widget<SelectableText>(
              find.descendant(
                of: dialog,
                matching: find.byType(SelectableText),
              ),
            )
            .data,
        source,
      );
      await t.sendKeyEvent(LogicalKeyboardKey.escape);
      await t.pumpAndSettle();
      await tap(action);
      expect(find.text('Создано · 2'), findsOneWidget);
      await tap(find.byTooltip('Открыть задачу').last);
      expect(
        t.widget<TaskInspector>(find.byType(TaskInspector)).task,
        same(data['tasks'].last),
      );
      expect(data['tasks'], hasLength(2));
    });
  }
}
