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

const source = 'Записать завтра !!! @Я\nСпросить у гостя про маршрут';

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
  test(
    'Plain input stays literal, blank is rejected and long source is not cut',
    () async {
      final store = _Store();
      final long = 'Звук 🎧 ' * 1800;
      final data = store.document.data..['ideas'] = ['   ', long, source];
      final inbox = IdeaInbox(data);
      expect(() => IdeaTaskDraft(inbox, 0), throwsStateError);
      final lengthy = IdeaTaskDraft(inbox, 1);
      expect(lengthy.title.runes.length, lessThan(100));
      expect(lengthy.title.length, lessThan(long.length));
      expect(
        lengthy.title.endsWith('🎧') || lengthy.title.endsWith('Звук'),
        isTrue,
      );
      final words = IdeaTaskDraft(
        IdeaInbox({
          'ideas': ['${'а' * 78} длинное'],
        }),
        0,
      );
      expect(words.title, 'а' * 78);
      final emoji = IdeaTaskDraft(
        IdeaInbox({
          'ideas': ['👩‍🔬' * 90],
        }),
        0,
      );
      expect(emoji.title, '👩‍🔬' * 80);
      expect(lengthy.description, long);
      final draft = IdeaTaskDraft(inbox, 2);
      expect(draft.title, 'Записать завтра !!! @Я');
      expect(draft.description, 'Спросить у гостя про маршрут');
      final task = await IdeaWriter(store).createTask(draft);
      expect(task['title'], draft.title);
      expect(task['list'], 'personal');
      expect(task['note'], draft.description);
      for (final key in [
        'stageId',
        'projectId',
        'due',
        'priority',
        'assignee',
        'groupId',
      ]) {
        expect(task[key], isNull, reason: key);
      }
      expect(data['ideas'], ['   ', long, source]);
    },
  );

  test('Check ID pair at commit across renames, deleted stages, hidden and missing projects', () async {
    final store = _Store();
    final p = project('a'), q = project('b');
    final data = store.document.data
      ..['ideas'] = [source]
      ..['projects'] = [p, q];
    final writer = IdeaWriter(store);
    final draft = IdeaTaskDraft(IdeaInbox(data), 0)
      ..projectId = 'a'
      ..stage = (project: 'b', id: 'sb');
    Future<void> reject() async {
      await expectLater(writer.createTask(draft), throwsStateError);
      expect(data['tasks'], isEmpty);
      expect(data.containsKey('ideaTaskIds'), isFalse);
    }

    await reject();
    draft.stage = (project: 'a', id: 'sb');
    await reject();
    draft.stage = (project: 'a', id: 'sa');
    final removed = p['stages'].removeLast();
    await reject();
    p['stages'].add(removed);
    p['stagesOn'] = false;
    await reject();
    p['stagesOn'] = true;
    p['hidden'] = true;
    await reject();
    p['hidden'] = false;
    data['projects'].remove(p);
    await reject();
    data['projects'].add(p);
    p['title'] = 'Другое имя';
    removed['title'] = 'Редактура';
    final task = await writer.createTask(
      draft
        ..title = 'Редактура выпуска'
        ..description = 'Проверить звук'
        ..priority = 'med'
        ..due = DateTime(2028, 2, 29),
    );
    expect(task['projectId'], 'a');
    expect(task['stageId'], 'sa');
    expect(task['note'], 'Проверить звук');
    expect(task['due'], '2028-02-29');
    expect(task['priority'], 'med');
    expect(task['status'], 'todo');
    expect(data['ideas'], [source]);
  });

  test('Identical rows remain distinct after insert, edit, move, rollback and removal', () async {
    final store = _Store();
    final p = project('a');
    final data = store.document.data
      ..['ideas'] = [source, source]
      ..['projects'] = [p];
    final writer = IdeaWriter(store);
    IdeaInbox inbox() => IdeaInbox(data);
    final first = IdeaTaskDraft(inbox(), 0);
    final a = await writer.createTask(first);
    final b = await writer.createTask(IdeaTaskDraft(inbox(), 1));
    expect(a['id'], isNot(b['id']));
    expect(await writer.createTask(first), same(a));
    await writer.commit(inbox(), text: 'Вставка');
    await expectLater(writer.createTask(first), throwsStateError);
    await writer.commit(inbox(), index: 2, text: 'Версия Б');
    expect(inbox().sourceOf(a), source);
    expect(inbox().sourceOf(b), 'Версия Б');
    final change = inbox().apply(data, index: 1);
    expect(inbox().sourceOf(a), isNull);
    change.rollback();
    expect(inbox().sourceOf(a), source);
    await writer.commit(inbox(), index: 1, project: p);
    expect(inbox().sourceOf(a), isNull);
    expect(inbox().sourceOf(b), 'Версия Б');
    await writer.commit(inbox(), index: 0);
    expect(inbox().taskAt(0), same(b));
    expect(data['tasks'], [a, b]);
    data['tasks'].remove(b);
    expect(inbox().taskAt(0), isNull);
    final replacement = await writer.createTask(IdeaTaskDraft(inbox(), 0));
    expect(replacement['id'], isNot(b['id']));
    expect(inbox().sourceOf(replacement), 'Версия Б');
  });

  test(
    'Import schema 1, failed disk write, retry, workspaces, export and restart',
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
              },
            },
          ],
        }),
      );
      await store.importFile(file);
      IdeaInbox inbox() => IdeaInbox(store.document.data);
      final writer = IdeaWriter(store);
      final draft = IdeaTaskDraft(inbox(), 0);
      final block = Directory.fromUri(dir.uri.resolve('workspace.json.tmp/'));
      await block.create();
      try {
        await expectLater(
          writer.createTask(draft),
          throwsA(isA<FileSystemException>()),
        );
      } finally {
        await block.delete();
      }
      expect(store.document.data['tasks'], [prior]);
      expect(store.document.data.containsKey('ideaTaskIds'), isFalse);
      final pending = writer.createTask(draft);
      await expectLater(writer.createTask(draft), throwsStateError);
      await writer.flush();
      final task = await pending;
      await store.selectSpace('b', createName: 'Б');
      await expectLater(writer.createTask(draft), throwsStateError);
      await writer.commit(inbox(), text: source);
      expect(inbox().taskAt(0), isNull);
      await store.selectSpace('a');
      expect(inbox().taskAt(0), task);
      final out = File.fromUri(root.uri.resolve('next.json'));
      await store.exportFile(out);
      await store.selectSpace('b');
      await store.importFile(out);
      await store.importFile(out);
      await store.close();
      store = await WorkspaceStore.open(dir);
      expect(inbox().sourceOf(task), source);
      expect(
        await IdeaWriter(store).createTask(IdeaTaskDraft(inbox(), 0)),
        task,
      );
      expect(store.document.data['tasks'], [prior, task]);
      expect(inbox().entries, [source]);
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
  final title = find.descendant(
    of: find.byType(DialogTitleField),
    matching: find.byType(EditableText),
  );
  final save = find.widgetWithText(TextButton, 'Создать задачу');

  testWidgets(
    'Capture, Esc, edit, error, double submit, reopen and return to source',
    (t) async {
      final store = await mount(t, const Size(800, 650));
      final data = store.document.data;
      const idea = 'Подготовить выпуск завтра !!!';
      await t.enterText(find.byKey(const ValueKey('idea-input')), idea);
      await t.testTextInput.receiveAction(TextInputAction.done);
      await t.pumpAndSettle();
      expect(data['ideas'], [idea]);
      await t.tap(action);
      await t.pumpAndSettle();
      expect(
        ModalRoute.of(t.element(dialog))!.transitionDuration,
        Duration.zero,
      );
      expect(t.widget<EditableText>(title).focusNode.hasFocus, isTrue);
      await t.enterText(title, '   ');
      await t.pumpAndSettle();
      expect(t.widget<TextButton>(save).onPressed, isNull);
      await t.sendKeyEvent(LogicalKeyboardKey.escape);
      await t.pumpAndSettle();
      expect(data['tasks'], isEmpty);
      expect(data.containsKey('ideaTaskIds'), isFalse);
      await t.tap(action);
      await t.pumpAndSettle();
      await t.enterText(title, 'Свести звук');
      await t.enterText(
        find.descendant(of: dialog, matching: find.byType(TextFormField)).at(1),
        'В наушниках',
      );
      await t.pumpAndSettle();
      store.gate = Completer<void>();
      final tries = store.saves;
      await t.tap(save);
      await t.tap(save);
      await t.pump();
      expect(store.saves, tries + 1);
      expect(find.text('Сохранение…'), findsOneWidget);
      store.gate!.completeError(const FileSystemException('private'));
      await t.pumpAndSettle();
      expect(
        find.textContaining('Не удалось сохранить задачу'),
        findsOneWidget,
      );
      expect(data['tasks'], isEmpty);
      expect(data['ideas'], [idea]);
      store.gate = null;
      await t.tap(title);
      await t.sendKeyDownEvent(LogicalKeyboardKey.controlLeft);
      await t.sendKeyEvent(LogicalKeyboardKey.enter);
      await t.sendKeyUpEvent(LogicalKeyboardKey.controlLeft);
      await t.pumpAndSettle();
      expect(find.byType(TaskInspector), findsOneWidget);
      final task = data['tasks'].single;
      expect(task['title'], 'Свести звук');
      expect(task['note'], 'В наушниках');
      expect(task['due'], isNull);
      expect(task['priority'], isNull);
      await t.tap(find.text('Исходная мысль'));
      await t.pumpAndSettle();
      expect(
        find.descendant(of: dialog, matching: find.byType(SelectableText)),
        findsOneWidget,
      );
      await t.tap(find.widgetWithText(TextButton, 'Открыть задачу'));
      await t.pumpAndSettle();
      await t.tap(find.byTooltip('Закрыть (Esc)'));
      await t.pumpAndSettle();
      await t.tap(action);
      await t.pumpAndSettle();
      expect(
        t.widget<TaskInspector>(find.byType(TaskInspector)).task,
        same(task),
      );
      expect(data['tasks'], hasLength(1));
      expect(data['ideas'], [idea]);
    },
  );

  testWidgets('Capture offers the saved row even below a long projects list', (
    t,
  ) async {
    final store = await mount(t, const Size(800, 650), projects: 8);
    final data = store.document.data;

    await t.enterText(find.byKey(const ValueKey('idea-input')), 'Новая мысль');
    await t.testTextInput.receiveAction(TextInputAction.done);
    await t.pumpAndSettle();
    await t.tap(
      find.descendant(
        of: find.byType(SnackBarAction),
        matching: find.text('В задачу'),
      ),
    );
    await t.pumpAndSettle();
    expect(t.widget<EditableText>(title).controller.text, 'Новая мысль');
    await t.tap(find.text('Отмена'));
    await t.pumpAndSettle();
    expect(data['ideas'], ['Новая мысль']);
    expect(data['tasks'], isEmpty);
  });

  testWidgets(
    'Long text, choose and reset project and stage, inspector to project and source',
    (t) async {
      final store = await mount(t, const Size(1440, 900));
      final data = store.document.data;
      data['projects'] = [project('a'), project('b')];
      final text = 'Длинная мысль 🎙 ' * 120;
      await t.enterText(find.byKey(const ValueKey('idea-input')), text);
      await t.testTextInput.receiveAction(TextInputAction.done);
      await t.pumpAndSettle();
      await t.tap(action);
      await t.pumpAndSettle();
      Future<void> choose(String field, String label) async {
        await t.tap(find.byKey(ValueKey('idea-$field')));
        await t.pumpAndSettle();
        await t.tap(find.text(label).last);
        await t.pumpAndSettle();
      }

      await choose('Проект-', '1 · Студия');
      await choose('Этап-', 'Монтаж');
      await choose('Проект-a', '2 · Студия');
      expect(find.byKey(const ValueKey('idea-Этап-')), findsOneWidget);
      await choose('Этап-', 'Монтаж');
      await choose('Важность-', 'Высокая');
      await t.tap(find.byKey(const ValueKey('idea-due')));
      await t.pumpAndSettle();
      expect(find.byType(DatePickerDialog), findsOneWidget);
      await t.tap(
        find
            .text(
              MaterialLocalizations.of(t.element(find.byType(DatePickerDialog)))
                  .okButtonLabel,
            )
            .last,
      );
      await t.pumpAndSettle();
      await t.tap(find.byTooltip('Снять срок'));
      await t.pumpAndSettle();
      await t.enterText(title, 'Интервью');
      await t.tap(save);
      await t.pumpAndSettle();
      final task = data['tasks'].single;
      expect(task['projectId'], 'b');
      expect(task['stageId'], 'sb');
      expect(task['priority'], 'high');
      expect(task['due'], isNull);
      expect(task['note'], text);
      await t.tap(find.byTooltip('Открыть проект').last);
      await t.pumpAndSettle();
      expect(
        t.widget<TaskInspector>(find.byType(TaskInspector)).task,
        same(task),
      );
      await t.tap(find.text('Исходная мысль'));
      await t.pumpAndSettle();
      expect(
        t
            .widget<SelectableText>(
              find.descendant(
                of: dialog,
                matching: find.byType(SelectableText),
              ),
            )
            .data,
        text,
      );
      expect(data['ideas'], [text]);
      expect(t.takeException(), isNull);
    },
  );
}
