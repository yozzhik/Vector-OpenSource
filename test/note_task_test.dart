import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:vector/data/vector_document.dart';
import 'package:vector/data/workspace_store.dart';
import 'package:vector/domain/ideas.dart';
import 'package:vector/domain/task_source.dart';
import 'package:vector/features/overview/idea_writer.dart';
import 'package:vector/features/projects/projects.dart';
import 'package:vector/features/tasks/task_inspector.dart';
import 'package:vector/main.dart';
import 'package:vector/shared/vector_dialog.dart';

const source = 'Вступление\n- **Повтор**\n- **Повтор**\nЛишнее';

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

JsonObject seed(WorkspaceStore store) {
  final data = store.document.data;
  final p = project('p');
  p['notes'] = [
    for (final id in ['n', 'n2'])
      <String, dynamic>{
        'id': id,
        'title': 'Студия ночью',
        'body': source,
        'created': 1,
        'updated': 1,
        'pinned': false,
        'folderId': null,
        'labOrder': 1000,
      },
  ];
  data['projects'] = [p, project('q')];
  data['ideas'] = ['**Повтор**'];
  return data;
}

NoteSource pick(
  JsonObject data, {
  int note = 0,
  bool last = false,
  bool both = false,
}) {
  final p = data['projects'].first;
  final n = p['notes'][note];
  final start = both
      ? source.indexOf('- ')
      : last
      ? source.lastIndexOf('**Повтор**')
      : source.indexOf('**Повтор**');
  return NoteSource(
    data,
    p,
    n,
    source,
    start,
    both ? source.lastIndexOf('\n') : start + '**Повтор**'.length,
  );
}

void main() {
  test('Two positions, two notes, legacy ideas and deliberate repeats are distinct', () async {
    final store = _Store();
    final data = seed(store);
    final writer = IdeaWriter(store);
    final idea = await writer.createTask(IdeaTaskDraft(IdeaInbox(data), 0));
    final a = pick(data);
    final draft = IdeaTaskDraft.from(a);
    final first = await writer.createTask(draft);
    expect(
      await writer.createTask(IdeaTaskDraft.from(pick(data))),
      same(first),
    );
    final second = await writer.createTask(
      IdeaTaskDraft.from(pick(data, last: true)),
    );
    final other = await writer.createTask(
      IdeaTaskDraft.from(pick(data, note: 1)),
    );
    expect(<String>{
      for (final t in [idea, first, second, other]) t['id'],
    }, hasLength(4));
    expect(NoteQuote.forTask(data, idea), isNull);
    expect(IdeaInbox(data).sourceOf(first), isNull);
    expect(IdeaInbox(data).sourceOf(idea), a.text);
    final review = IdeaTaskList(IdeaTaskDraft.from(pick(data)));
    expect(review.pending, isEmpty);
    expect(review.items.single.task, same(first));
    review.add(draft.title).selected = true;
    final extra = (await writer.createTasks(review)).single;
    expect(extra['title'], first['title']);
    expect(NoteQuote.forTask(data, extra)!.start, a.quote.start);
    expect(NoteQuote.forTask(data, second)!.start, greaterThan(a.quote.start));
    expect(NoteQuote.forTask(data, other)!.noteId, 'n2');
    expect(data['tasks'], hasLength(5));
    expect(data['projects'][0]['notes'][0]['body'], source);
  });

  test('Renames work by ID, stale or absent source and missing destinations fail closed', () async {
    final store = _Store();
    final data = seed(store);
    final writer = IdeaWriter(store);
    final note = data['projects'][0]['notes'][0];
    final origin = pick(data);
    final draft = IdeaTaskDraft.from(origin)
      ..projectId = 'q'
      ..stage = (project: 'p', id: 'sp');
    await expectLater(writer.createTask(draft), throwsStateError);
    draft.stage = (project: 'q', id: 'sq');
    data['projects'][1]['stages'].clear();
    await expectLater(writer.createTask(draft), throwsStateError);
    data['projects'].removeLast();
    draft.stage = null;
    await expectLater(writer.createTask(draft), throwsStateError);
    draft.projectId = 'p';
    draft.stage = (project: 'p', id: 'sp');
    note['title'] = 'Новое имя';
    final t = await writer.createTask(draft);
    expect(t['stageId'], 'sp');
    expect(t['due'], isNull);
    expect(t['priority'], isNull);
    final quote = NoteQuote.forTask(data, t)!;
    expect(quote.resolve(data)!['title'], 'Новое имя');
    expect(quote.matches(source), isTrue);
    note['body'] = source.replaceFirst('Вступление', 'Обсуждение');
    expect(quote.matches(note['body']), isFalse);
    final changed = NoteSource(
      data,
      data['projects'][0],
      note,
      note['body'],
      quote.start,
      quote.end,
    );
    expect(changed.earlierVersion, isTrue);
    expect(changed.slot, isNull);
    expect(quote.matches(source.substring(1)), isFalse);
    await expectLater(writer.createTask(draft), throwsStateError);
    data['projects'][0]['notes'].removeAt(0);
    expect(quote.resolve(data), isNull);
    expect(NoteQuote.forTask(data, t)!.text, '**Повтор**');
    expect(data['tasks'], hasLength(1));
  });

  test('Atomic retry and double submit on a draft selection', () async {
    final store = _Store();
    final data = seed(store);
    final p = data['projects'][0];
    final writer = IdeaWriter(store);
    final body = 'Приватное начало\n${'Я' * 70000}\nПлан';
    final src = NoteSource(
      data,
      p,
      p['notes'][0],
      body,
      body.length - 4,
      body.length,
    );
    expect(src.draftOnly, isTrue);
    final draft = IdeaTaskDraft.from(src);
    store.gate = Completer<void>();
    final saving = writer.createTask(draft);
    await expectLater(writer.createTask(draft), throwsStateError);
    store.gate!.completeError(StateError('blocked'));
    await expectLater(saving, throwsStateError);
    expect(data['tasks'], isEmpty);
    expect(data.containsKey('noteTaskLinks'), isFalse);
    store.gate = null;
    final a = await writer.createTask(draft);
    expect(await writer.createTask(draft), same(a));
    expect(a['title'], 'План');
    expect(store.document.encode(), isNot(contains('Приватное начало')));
    expect(p['notes'][0]['body'], source);
    expect(
      () => NoteSource(data, p, p['notes'][0], body, 0, 0),
      throwsStateError,
    );
  });

  test('Workspace switch, blocked disk, partial selection, export, restart, old links', () async {
    final root = await Directory.systemTemp.createTemp('vector-note-task-');
    final dir = Directory.fromUri(root.uri.resolve('data/'));
    var store = await WorkspaceStore.open(dir);
    addTearDown(() async {
      await store.close();
      await root.delete(recursive: true);
    });
    final data = seed(store);
    final space = data['activeWs'];
    final writer = IdeaWriter(store);
    final old = await writer.createTask(IdeaTaskDraft(IdeaInbox(data), 0));
    final list = IdeaTaskList(IdeaTaskDraft.from(pick(data, both: true)));
    list.pending.first.selected = true;
    list.pending.last.title = 'Позже';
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
    expect(data['tasks'], [old]);
    expect(data['noteTaskLinks'], isNull);
    final saved = await writer.createTasks(list);
    expect(await writer.createTasks(list), saved);
    await store.selectSpace('b', createName: 'Вторая');
    expect(store.document.data['noteTaskLinks'], isNull);
    await expectLater(writer.createTasks(list), throwsStateError);
    await store.selectSpace(space);
    final file = File.fromUri(root.uri.resolve('test.json'));
    await store.exportFile(file);
    await store.importFile(file);
    await store.close();
    store = await WorkspaceStore.open(dir);
    final restored = store.document.data;
    final resumed = IdeaTaskList(
      IdeaTaskDraft.from(pick(restored, both: true)),
    );
    expect(resumed.id, list.id);
    expect(resumed.pending.single.title, 'Позже');
    expect(resumed.items.first.task!['id'], saved.first['id']);
    expect(IdeaInbox(restored).taskAt(0)!['id'], old['id']);
    resumed.pending.single.selected = true;
    await IdeaWriter(store).createTasks(resumed);
    expect(restored['tasks'], hasLength(3));
  });
  Future<_Store> mount(WidgetTester t, Size size) async {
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
    final data = seed(store);
    store.localTabs[data['activeWs']] = {
      'tabs': [
        {
          'history': [
            {'page': 'note', 'id': 'p/n'},
          ],
          'position': 0,
        },
      ],
      'active': 0,
    };
    await t.pumpWidget(MyApp(store: store, enableAutomaticUpdates: false));
    await t.pumpAndSettle();
    return store;
  }

  final plain = find.byKey(const ValueKey('note-body-input'));
  Future<void> tap(WidgetTester t, Finder f) async {
    await t.ensureVisible(f);
    await t.tap(f);
    await t.pumpAndSettle();
  }

  Future<void> shortcut(WidgetTester t) async {
    await t.sendKeyDownEvent(LogicalKeyboardKey.controlLeft);
    await t.sendKeyDownEvent(LogicalKeyboardKey.shiftLeft);
    await t.sendKeyEvent(LogicalKeyboardKey.keyJ);
    await t.sendKeyUpEvent(LogicalKeyboardKey.shiftLeft);
    await t.sendKeyUpEvent(LogicalKeyboardKey.controlLeft);
    await t.pumpAndSettle();
  }

  for (final size in [const Size(800, 650), const Size(1440, 900)]) {
    testWidgets(
      'Lab selection, review, task and back to exact instance $size',
      (t) async {
        final store = await mount(t, size);
        final data = store.document.data;
        final before = jsonEncode(data['projects']);
        await tap(t, find.text('Редактировать'));
        final ctrl = t.widget<TextField>(plain).controller!;
        final start = source.indexOf('- ');
        final range = TextSelection(
          baseOffset: start,
          extentOffset: source.lastIndexOf('\n'),
        );
        ctrl.selection = range;
        await t.pumpAndSettle();
        await tap(t, find.text('В задачу'));
        expect(find.text('Задача из заметки'), findsOneWidget);
        expect(find.byType(VectorDialog), findsOneWidget);
        await t.sendKeyEvent(LogicalKeyboardKey.escape);
        await t.pumpAndSettle();
        expect(ctrl.selection, range);
        expect(store.saves, 0);
        await shortcut(t);
        await tap(t, find.text('Списком'));
        await tap(t, find.text('Выбрать все'));
        await tap(t, find.text('Создать · 2'));
        expect(data['tasks'], hasLength(2));
        expect(find.byType(TaskInspector), findsOneWidget);
        await tap(t, find.text('Фрагмент заметки'));
        expect(find.text('К фрагменту'), findsOneWidget);
        await tap(t, find.text('К фрагменту'));
        expect(ctrl.selection.start, start);
        expect(ctrl.selection.end, range.end);
        expect(find.text('К задаче'), findsOneWidget);
        await tap(t, find.text('К задаче'));
        expect(find.byType(TaskInspector), findsOneWidget);
        expect(jsonEncode(data['projects']), before);
        expect(data['ideas'], ['**Повтор**']);
      },
    );
  }
  testWidgets('Opening a quote does not persist the rest of an unsaved draft', (
    t,
  ) async {
    final store = await mount(t, const Size(800, 650));
    final data = store.document.data;
    await tap(t, find.text('Редактировать'));
    final draft = 'Личные детали\nЗаказать звук';
    await t.enterText(plain, draft);
    final ctrl = t.widget<TextField>(plain).controller!;
    ctrl.selection = TextSelection(
      baseOffset: draft.indexOf('Заказать'),
      extentOffset: draft.length,
    );
    await t.pump();
    await tap(t, find.text('В задачу'));
    await t.sendKeyEvent(LogicalKeyboardKey.escape);
    await t.pumpAndSettle();
    expect(store.saves, 0);
    expect(ctrl.text, draft);
    await shortcut(t);
    await t.pump(const Duration(seconds: 2));
    expect(store.saves, 0);
    expect(find.textContaining('Из черновика'), findsOneWidget);
    await tap(t, find.text('Создать задачу'));
    await t.pump(const Duration(seconds: 2));
    expect(store.saves, 1);
    expect(ctrl.text, draft);
    expect(data['tasks'].single['title'], 'Заказать звук');
    expect(store.document.encode(), isNot(contains('Личные детали')));
    await tap(t, find.text('Фрагмент заметки'));
    expect(find.textContaining('Точное место не подтверждено'), findsOneWidget);
    expect(find.text('К фрагменту'), findsNothing);
    expect(data['projects'][0]['notes'][0]['body'], source);
  });
  testWidgets('Live line offset and selection survive cancel and submit', (
    t,
  ) async {
    final store = await mount(t, const Size(1440, 900));
    await tap(t, find.text('Редактировать'));
    await tap(t, find.text('Live Preview'));
    await tap(t, find.byKey(const ValueKey('lab-live-block-2')));
    final field = find.byKey(const ValueKey('lab-live-source-2'));
    final ctrl = t.widget<TextField>(field).controller!;
    ctrl.selection = TextSelection(
      baseOffset: 2,
      extentOffset: ctrl.text.length,
    );
    await t.pumpAndSettle();
    await tap(t, find.text('В задачу'));
    await t.sendKeyEvent(LogicalKeyboardKey.escape);
    await t.pumpAndSettle();
    expect(field, findsOneWidget);
    expect(ctrl.selection.textInside(ctrl.text), '**Повтор**');
    await shortcut(t);
    await tap(t, find.text('Создать задачу'));
    final data = store.document.data;
    expect(
      NoteQuote.forTask(data, data['tasks'].single)!.start,
      source.lastIndexOf('**Повтор**'),
    );
    expect(data['projects'][0]['notes'][0]['body'], source);
  });
  testWidgets(
    'Reader quotes a real text range using its paragraph, then reports deletion',
    (t) async {
      final store = await mount(t, const Size(1440, 900));
      final data = store.document.data;
      final paragraph = find.byWidgetPredicate(
        (w) => w is SelectableText && w.textSpan?.toPlainText() == 'Вступление',
      );
      final field = find.descendant(
        of: paragraph,
        matching: find.byType(EditableText),
      );
      final state = t.state<EditableTextState>(field);
      await t.tap(paragraph);
      await t.pumpAndSettle();
      state.userUpdateTextEditingValue(
        state.textEditingValue.copyWith(
          selection: const TextSelection(baseOffset: 2, extentOffset: 7),
        ),
        SelectionChangedCause.keyboard,
      );
      await t.pumpAndSettle();
      state.showToolbar();
      await t.pumpAndSettle();
      await tap(t, find.text('В задачу'));
      await tap(t, find.text('Создать задачу'));
      expect(data['tasks'].single['title'], 'тупле');
      expect(data['noteTaskLinks'].single['start'], 2);
      data['projects'][0]['notes'].removeAt(0);
      await tap(t, find.text('Фрагмент заметки'));
      expect(find.textContaining('Заметка удалена'), findsOneWidget);
      expect(find.text('К фрагменту'), findsNothing);
      expect(find.text('тупле'), findsWidgets);
    },
  );
  testWidgets(
    'Cold source jump from personal tasks reveals the correct occurrence and returns',
    (t) async {
      t.view.devicePixelRatio = 1;
      t.view.physicalSize = const Size(800, 650);
      addTearDown(t.view.resetDevicePixelRatio);
      addTearDown(t.view.resetPhysicalSize);
      final store = _Store();
      final data = seed(store);
      final project = data['projects'][0];
      final note = project['notes'][0];
      final body =
          '${'Повтор в начале\n' * 1300}Здесь Повтор\n${'Повтор в конце\n' * 140}';
      note['body'] = body;
      final start = body.indexOf('Здесь Повтор') + 6;
      final pick = NoteSource(data, project, note, body, start, start + 6);
      final draft = IdeaTaskDraft.from(pick)
        ..title = 'Открыть источник из списка';
      final task = await IdeaWriter(store).createTask(draft);
      note['title'] = 'Переименованный материал';
      store.localTabs[data['activeWs']] = {
        'tabs': [
          {
            'history': [
              {'page': 'personal'},
            ],
            'position': 0,
          },
        ],
        'active': 0,
      };
      await t.pumpWidget(MyApp(store: store, enableAutomaticUpdates: false));
      await t.pumpAndSettle();
      await tap(t, find.text(draft.title));
      await t.pump(const Duration(milliseconds: 500));
      await t.pumpAndSettle();
      await tap(t, find.text('Фрагмент заметки'));
      expect(find.text('Переименованный материал'), findsOneWidget);
      await tap(t, find.text('К фрагменту'));
      final field = t.state<EditableTextState>(
        find.descendant(of: plain, matching: find.byType(EditableText)),
      );
      expect(field.textEditingValue.selection.start, start);
      final render = field.renderEditable;
      final caret = render.localToGlobal(
        render.getLocalRectForCaret(TextPosition(offset: start)).center,
      );
      expect(caret.dy, inInclusiveRange(155, 620));
      await tap(t, find.text('К задаче'));
      expect(
        t.widget<TaskInspector>(find.byType(TaskInspector)).task,
        same(task),
      );
      expect(plain, findsNothing);
      expect(note['body'], body);
    },
  );
  testWidgets(
    'Split shares one note with the review, return and unsaved draft',
    (t) async {
      final store = await mount(t, const Size(800, 650));
      await tap(t, find.text('Редактировать'));
      await tap(t, find.text('Два окна'));
      final ctrl = t.widget<TextField>(plain).controller!;
      final start = source.lastIndexOf('Повтор');
      ctrl.selection = TextSelection(
        baseOffset: start,
        extentOffset: start + 6,
      );
      await t.pumpAndSettle();
      await shortcut(t);
      await tap(t, find.text('Создать задачу'));
      await tap(t, find.text('Фрагмент заметки'));
      await tap(t, find.text('К фрагменту'));
      expect(ctrl.selection.start, start);
      expect(ctrl.selection.end, start + 6);
      expect(t.widget<TextField>(plain).controller, same(ctrl));
      expect(t.widget<TextField>(plain).focusNode!.hasFocus, isTrue);
      final draft = 'Заметки к сборке\n$source';
      await t.enterText(plain, draft);
      ctrl.selection = const TextSelection(baseOffset: 0, extentOffset: 7);
      await t.pump();
      await shortcut(t);
      await t.pump(const Duration(seconds: 2));
      await t.sendKeyEvent(LogicalKeyboardKey.escape);
      await t.pumpAndSettle();
      await t.pump(const Duration(seconds: 2));
      expect(store.saves, 1);
      expect(ctrl.text, draft);
      expect(store.document.data['projects'][0]['notes'][0]['body'], source);
      expect(store.document.data['noteTaskLinks'].single['start'], start);
      expect(store.document.data['tasks'], hasLength(1));
    },
  );
}
