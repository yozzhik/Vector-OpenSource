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
import 'package:vector/features/chat/general_chat.dart';
import 'package:vector/shared/vector_dialog.dart';

const source = 'Вступление\n- **Повтор**\n- **Повтор**\nЛишнее';

class _Store extends Fake implements WorkspaceStore {
  @override
  final document = VectorDocument.decode('{"projects":[],"tasks":[]}');
  @override
  final JsonObject localTabs = {};
  Stream<void> events = const Stream.empty();
  @override
  Stream<void> get changes => events;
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
  data['chat'] = [
    for (final room in ['general', 'p', 'q', 'dm:x'])
      <String, dynamic>{
        'id': 'n',
        'author': 'me',
        'at': 1,
        'room': room,
        'text': source,
      },
  ];
  return data;
}

IdeaTaskDraft draft(JsonObject data, int room, {int start = 0, int? end}) =>
    IdeaTaskDraft.from(
      ChatSource(data, data['chat'][room], start: start, end: end),
    );

void main() {
  test(
    'Same ID across rooms and identical text across ranges stay independent',
    () async {
      final store = _Store();
      final d = seed(store);
      final writer = IdeaWriter(store);
      final initial = jsonEncode(d['chat']);
      final first = await writer.createTask(draft(d, 0));
      expect(await writer.createTask(draft(d, 0)), same(first));
      expect(first['priority'], isNull);
      expect(first['assignee'], isNull);
      expect(first['due'], isNull);
      expect(first['projectId'], isNull);
      final project = await writer.createTask(draft(d, 1));
      final other = await writer.createTask(draft(d, 2));
      expect(project['id'], isNot(other['id']));
      expect(ChatQuote.forTask(d, other)!.resolve(d), same(d['chat'][2]));
      for (final i in [
        source.indexOf('Повтор'),
        source.lastIndexOf('Повтор'),
      ]) {
        final selected = draft(d, 1, start: i, end: i + 6);
        final task = await writer.createTask(selected);
        expect((selected.origin as ChatSource).quote.start, i);
        expect(ChatQuote.forTask(d, task)!.text, 'Повтор');
      }
      expect(d['tasks'], hasLength(5));
      expect(d['chatTaskLinks'], hasLength(5));
      expect(jsonEncode(d['chat']), initial);
    },
  );

  test('No DM, cross-project leak, stale workspace, forged author, duplicate, move or missing room', () async {
    final store = _Store();
    final d = seed(store);
    final writer = IdeaWriter(store);
    expect(() => draft(d, 3), throwsStateError);
    final plan = draft(d, 1)..projectId = 'q';
    await expectLater(writer.createTask(plan), throwsStateError);
    plan.projectId = 'p';
    plan.stage = (project: 'p', id: 'sq');
    await expectLater(writer.createTask(plan), throwsStateError);
    plan.stage = (project: 'p', id: 'sp');
    final task = await writer.createTask(plan);
    final quote = ChatQuote.forTask(d, task)!;
    final m = d['chat'][1] as JsonObject;
    final room = d['projects'][0] as JsonObject;
    room['title'] = 'Другое название';
    expect(quote.label(d), contains('Другое название'));
    for (final entry in {
      'text': '$source!',
      'room': 'moved',
      'author': 'x',
      'id': 'x',
      'at': 2,
    }.entries) {
      final old = m[entry.key];
      m[entry.key] = entry.value;
      expect(quote.resolve(d), isNull);
      expect(quote.text, source);
      await expectLater(writer.createTask(plan), throwsStateError);
      m[entry.key] = old;
    }
    d['chat'].add({...m});
    expect(quote.resolve(d), isNull);
    expect(() => draft(d, 1), throwsStateError);
    d['chat'].removeLast();
    for (final entry in <String, dynamic>{
      'members': ['x'],
      'hidden': true,
      'archived': true,
    }.entries) {
      final old = room[entry.key];
      room[entry.key] = entry.value;
      expect(quote.resolve(d), isNull);
      expect(quote.readable(d), isFalse);
      expect(() => draft(d, 1), throwsStateError);
      room[entry.key] = old;
    }
    d['settings']['hiddenSections'].add('chat');
    expect(() => draft(d, 0), throwsStateError);
    final space = d['activeWs'];
    d['activeWs'] = 'other';
    expect(quote.readable(d), isFalse);
    d['activeWs'] = space;
    d['chat'].remove(m);
    expect(quote.resolve(d), isNull);
    expect(quote.readable(d), isTrue);
    d['projects'].remove(room);
    expect(quote.readable(d), isFalse);
    expect(d['tasks'], hasLength(1));
  });

  test('Overlapping writes, explicit schedule and deliberate repeat', () async {
    final store = _Store();
    final d = seed(store);
    final writer = IdeaWriter(store);
    final list = IdeaTaskList(draft(d, 0));
    list.destination
      ..due = DateTime(2027, 1, 7)
      ..priority = 'med'
      ..projectId = 'p'
      ..stage = (project: 'p', id: 'sp');
    for (final item in list.pending) {
      item.selected = true;
    }
    store.gate = Completer<void>();
    final result = writer.createTasks(list);
    await expectLater(writer.createTasks(list), throwsStateError);
    store.gate!.complete();
    final rows = await result;
    expect(rows, hasLength(2));
    for (final task in rows) {
      expect(task['due'], '2027-01-07');
      expect(task['priority'], 'med');
      expect(task['assignee'], isNull);
      expect(task['stageId'], 'sp');
    }
    expect(await writer.createTasks(list), rows);
    final repeat = IdeaTaskList(draft(d, 0));
    expect(repeat.pending, isEmpty);
    repeat.add(rows.first['title']);
    repeat.pending.single.selected = true;
    await writer.createTasks(repeat);
    expect(d['tasks'], hasLength(3));
  });
  test('Workspace switch, blocked disk, partial selection, export, restart, old links', () async {
    final root = await Directory.systemTemp.createTemp('vector-chat-task-');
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
    final p = data['projects'].first;
    final note = await writer.createTask(
      IdeaTaskDraft.from(
        NoteSource(data, p, p['notes'].first, source, 0, source.length),
      ),
    );
    final list = IdeaTaskList(draft(data, 1));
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
    expect(data['tasks'], [old, note]);
    expect(data['chatTaskLinks'], isNull);
    final saved = await writer.createTasks(list);
    expect(await writer.createTasks(list), saved);
    await store.selectSpace('b', createName: 'Вторая');
    expect(store.document.data['chatTaskLinks'], isNull);
    await expectLater(writer.createTasks(list), throwsStateError);
    await store.selectSpace(space);
    final file = File.fromUri(root.uri.resolve('test.json'));
    await store.exportFile(file);
    await store.importFile(file);
    await store.close();
    store = await WorkspaceStore.open(dir);
    final restored = store.document.data;
    final resumed = IdeaTaskList(draft(restored, 1));
    expect(resumed.id, list.id);
    expect(resumed.pending.single.title, 'Позже');
    expect(resumed.items.first.task!['id'], saved.first['id']);
    expect(IdeaInbox(restored).taskAt(0)!['id'], old['id']);
    resumed.pending.single.selected = true;
    await IdeaWriter(store).createTasks(resumed);
    expect(restored['tasks'], hasLength(4));
    expect(
      NoteQuote.forTask(restored, note)?.resolve(restored)?['body'],
      source,
    );
    final quote = ChatQuote.forTask(restored, saved.first)!;
    expect(quote.resolve(restored), restored['chat'][1]);
    expect(ChatQuote.forTask(restored, old), isNull);
    expect(ChatQuote.forTask(restored, note), isNull);
    expect(NoteQuote.forTask(restored, saved.first), isNull);
  });

  const incoming = '#задача Сверить план\nПроверить подписи';
  JsonObject prepare(JsonObject d, int i) => (d['chat'][i] as JsonObject)
    ..['author'] = 'ol'
    ..['text'] = incoming;

  test('One selected incoming, exact token, room, durable refusal and no side effects', () async {
    final store = _Store();
    final d = seed(store);
    final p = ChatProposals(d, 'p'), q = ChatProposals(d, 'q');
    final message = prepare(d, 1), other = prepare(d, 2);
    final chat = jsonEncode(d['chat']);
    for (final room in ['general', 'dm:x', 'missing']) {
      expect(
        () => ChatProposals(d, room).configure('#задача', enable: true),
        throwsStateError,
      );
    }
    for (final text in [
      '#Задача А',
      'начало #задача Б',
      '#задачами В',
      '#задача\n  ',
      '#задача',
    ]) {
      expect(ChatProposals.accepts('#задача', text), isFalse);
    }
    expect(ChatProposals.accepts('#задача', '#задача\n- пункт'), isTrue);
    expect(() => p.submit(message), throwsStateError);
    expect(() => p.configure('.*', enable: true), throwsStateError);
    p.configure('#задача', enable: true);
    expect(p.pending, isEmpty);
    expect(q.enabled, isFalse);
    expect(() => p.submit(other), throwsStateError);
    message['author'] = 'me';
    expect(() => p.submit(message), throwsStateError);
    message['author'] = 'ol';
    final undo = p.submit(message);
    expect(() => p.submit(message), throwsStateError);
    undo();
    expect(p.pending, isEmpty);
    p.submit(message);
    final previous = p.pending.single;
    final draft = IdeaTaskDraft.from(
      ChatSource(d, message, proposal: previous),
    );
    p.decide(previous, dismiss: false);
    expect(p.pending.single['state'], 'later');
    expect(() => p.decide(previous, dismiss: true), throwsStateError);
    p.configure('#дело', enable: false);
    expect(p.pending.single['marker'], '#задача');
    p.decide(p.pending.single, dismiss: false);
    expect(p.pending.single['state'], 'new');
    p.decide(p.pending.single, dismiss: true);
    p.configure('#задача', enable: true);
    expect(() => p.submit(message), throwsStateError);
    await expectLater(IdeaWriter(store).createTask(draft), throwsStateError);
    expect(p.pending, isEmpty);
    q.configure('#задача', enable: true);
    q.submit(other);
    expect(q.pending.single['messageId'], 'n');
    expect(q.resolve(q.pending.single), same(other));
    expect(jsonEncode(d['chatProposals']), isNot(contains('Сверить')));
    expect(jsonEncode(d['chat']), chat);
    expect(d['tasks'], isEmpty);
  });

  test(
    'Source changed, missing, ambiguous or restricted never resolves or saves',
    () async {
      final store = _Store();
      final d = seed(store);
      final message = prepare(d, 1);
      final queue = ChatProposals(d, 'p')
        ..configure('#задача', enable: true)
        ..submit(message);
      final item = queue.pending.single;
      final proposal = IdeaTaskDraft.from(
        ChatSource(d, message, proposal: item),
      );
      final writer = IdeaWriter(store);
      for (final key in ['at', 'text', 'author', 'room', 'id']) {
        final value = message[key];
        message[key] = key == 'at' ? 5 : '$value!';
        expect(queue.resolve(item), isNull);
        await expectLater(writer.createTask(proposal), throwsStateError);
        message[key] = value;
      }
      d['chat'].add(<String, dynamic>{...message});
      expect(queue.resolve(item), isNull);
      d['chat'].removeLast();
      d['projects'][0]['members'] = ['ol'];
      expect(queue.pending, isEmpty);
      expect(queue.resolve(item), isNull);
      await expectLater(writer.createTask(proposal), throwsStateError);
      d['projects'][0]['members'] = ['me'];
      d['chat'].remove(message);
      expect(queue.resolve(item), isNull);
      await expectLater(writer.createTask(proposal), throwsStateError);
      expect(d['tasks'], isEmpty);
      expect(d['chatTaskLinks'], isNull);
    },
  );

  test('Queue, #71 manual fragment and task acceptance survive disk errors and restart', () async {
    final root = await Directory.systemTemp.createTemp('vector-proposals-');
    final dir = Directory.fromUri(root.uri.resolve('data/'));
    var store = await WorkspaceStore.open(dir);
    addTearDown(() async {
      await store.close();
      await root.delete(recursive: true);
    });
    final d = seed(store);
    final space = d['activeWs'];
    final writer = IdeaWriter(store);
    final a = prepare(d, 1), b = prepare(d, 2);
    final old = await writer.createTask(draft(d, 2, start: 8, end: 15));
    final q = ChatProposals(d, 'q')..configure('#задача', enable: true);
    expect(() => q.submit(b), throwsStateError);
    final p = ChatProposals(d, 'p')
      ..configure('#задача', enable: true)
      ..submit(a);
    final reject = <String, dynamic>{...a, 'id': 'declined'};
    d['chat'].add(reject);
    p.submit(reject);
    p.decide(p.pending.first, dismiss: true);
    await store.save();
    final edit = IdeaTaskDraft.from(
      ChatSource(d, a, proposal: p.pending.single),
    );
    expect(edit.title, 'Сверить план');
    expect(edit.description, 'Проверить подписи');
    expect(edit.source, incoming);
    expect(edit.projectId, 'p');
    expect(edit.stage, isNull);
    edit.title = 'Проверить проект';
    edit.stage = (project: 'p', id: 'sp');
    final block = Directory.fromUri(dir.uri.resolve('workspace.json.tmp/'));
    await block.create();
    try {
      await expectLater(
        writer.createTask(edit),
        throwsA(isA<FileSystemException>()),
      );
    } finally {
      await block.delete();
    }
    expect(p.pending, hasLength(1));
    expect(d['tasks'], [old]);
    final saved = await writer.createTask(edit);
    expect(await writer.createTask(edit), same(saved));
    expect(saved['stageId'], 'sp');
    expect(saved['title'], edit.title);
    for (final field in ['priority', 'due', 'assignee']) {
      expect(saved[field], isNull);
    }
    expect(p.pending, isEmpty);
    await store.selectSpace('other', createName: 'Вторая');
    expect(store.document.data['chatProposals'], isNull);
    await store.selectSpace(space);
    final file = File.fromUri(root.uri.resolve('copy.json'));
    await store.exportFile(file);
    await store.importFile(file);
    await store.close();
    store = await WorkspaceStore.open(dir);
    final restored = store.document.data;
    final queue = ChatProposals(restored, 'p');
    expect(queue.enabled, isTrue);
    expect(queue.pending, isEmpty);
    expect(() => queue.submit(restored['chat'][1]), throwsStateError);
    expect(() => queue.submit(restored['chat'].last), throwsStateError);
    expect(restored['tasks'], hasLength(2));
    expect(ChatQuote.forTask(restored, saved)!.text, incoming);
    expect(ChatQuote.forTask(restored, old)!.text, incoming.substring(8, 15));
  });
  Future<_Store> mount(
    WidgetTester t,
    Size size, {
    bool project = false,
    bool rule = false,
  }) async {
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
    if (rule) prepare(data, 1);
    store.localTabs[data['activeWs']] = {
      'tabs': [
        {
          'history': [
            if (project)
              {'page': 'projectChat', 'id': 'p'}
            else
              {'page': 'chat'},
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

  final button = find.byKey(const ValueKey('chat-task-n'));
  Future<void> tap(WidgetTester t, Finder f) async {
    await t.ensureVisible(f);
    await t.tap(f);
    await t.pumpAndSettle();
  }

  test('Only explicit items from the selected message, with review resumed manually', () async {
    final store = _Store();
    final d = seed(store);
    final m = prepare(d, 1)..['text'] = '#задача\n- Карта\n- Фотографии';
    final queue = ChatProposals(d, 'p')
      ..configure('#задача', enable: true)
      ..submit(m);
    final list = IdeaTaskList(
      IdeaTaskDraft.from(ChatSource(d, m, proposal: queue.pending.single)),
    );
    expect(list.pending.map((i) => i.title), ['Карта', 'Фотографии']);
    list.pending.first.selected = true;
    final writer = IdeaWriter(store);
    final task = (await writer.createTasks(list)).single;
    expect(task['projectId'], 'p');
    expect(ChatQuote.forTask(d, task)!.text, m['text']);
    expect(queue.pending, isEmpty);
    expect(() => queue.submit(m), throwsStateError);
    final manual = IdeaTaskList(draft(d, 1));
    expect(manual.pending.single.title, 'Фотографии');
    expect(manual.items.first.task, same(task));
  });
  testWidgets(
    'A replay cannot confirm a different item. A revoked room hides both dialogs',
    (t) async {
      final store = await mount(
        t,
        const Size(800, 650),
        project: true,
        rule: true,
      );
      final d = store.document.data;
      final events = StreamController<void>.broadcast();
      addTearDown(events.close);
      store.events = events.stream;
      final queue = ChatProposals(d, 'p');
      final open = find.byKey(const ValueKey('chat-proposals'));
      final check = find.byKey(const ValueKey('chat-check-n'));
      await tap(t, open);
      await tap(t, find.text('Включить правило'));
      await tap(t, check);
      await t.sendKeyEvent(LogicalKeyboardKey.escape);
      await t.pumpAndSettle();
      final other = <String, dynamic>{
        ...d['chat'][1],
        'id': 'second',
        'text': '#задача Другой пункт',
      };
      d['chat'].add(other);
      queue.submit(other);
      await tap(t, check);
      expect(find.text('К черновику'), findsNothing);
      expect(queue.pending, hasLength(2));
      await tap(t, find.text('К предложениям'));
      await tap(t, find.byTooltip('Следующее'));
      expect(find.text(incoming), findsWidgets);
      Future<void> access(bool allowed) async {
        d['projects'][0]['members'] = allowed ? ['me'] : ['ol'];
        events.add(null);
        await t.pumpAndSettle();
      }

      await access(false);
      expect(find.text('Чат или правило недоступны.'), findsOneWidget);
      expect(
        find.descendant(
          of: find.byType(VectorDialog),
          matching: find.text(incoming),
        ),
        findsNothing,
      );
      await access(true);
      await tap(t, find.text('К черновику'));
      expect(find.text('Сверить план'), findsOneWidget);
      await access(false);
      expect(find.text('Источник недоступен'), findsOneWidget);
      expect(find.text('Сверить план'), findsNothing);
      expect(find.text('Создать задачу'), findsNothing);
      expect(d['tasks'], isEmpty);
    },
  );

  testWidgets(
    'Changing or disabling a rule keeps the original marker and decision',
    (t) async {
      final store = await mount(
        t,
        const Size(1440, 900),
        project: true,
        rule: true,
      );
      final d = store.document.data;
      final queue = ChatProposals(d, 'p');
      final open = find.byKey(const ValueKey('chat-proposals'));
      final check = find.byKey(const ValueKey('chat-check-n'));
      await tap(t, open);
      await tap(t, find.text('Включить правило'));
      await tap(t, check);
      await tap(t, find.text('Правило · #задача'));
      await tap(t, find.text('#дело'));
      await tap(t, find.text('Сохранить'));
      await tap(t, open);
      expect(find.text('Маркер #задача в начале сообщения'), findsOneWidget);
      await tap(t, find.text('Правило · #дело'));
      await tap(t, find.text('Выключить правило'));
      expect(queue.enabled, isFalse);
      expect(check, findsNothing);
      await tap(t, open);
      await tap(t, find.text('Отклонить'));
      expect(queue.pending, isEmpty);
      await tap(t, find.text('Настроить правило'));
      await tap(t, find.text('#задача'));
      await tap(t, find.text('Включить правило'));
      await tap(t, check);
      expect(find.textContaining('уже проверено'), findsOneWidget);
      expect(queue.pending, isEmpty);
      expect(d['tasks'], isEmpty);
    },
  );

  for (final size in [const Size(800, 650), const Size(1440, 900)]) {
    testWidgets('Only a confirmed project proposal creates a task $size', (
      t,
    ) async {
      final store = await mount(t, size, project: true, rule: true);
      final d = store.document.data;
      final log = jsonEncode(d['chat']);
      final queue = ChatProposals(d, 'p');
      final open = find.byKey(const ValueKey('chat-proposals'));
      final check = find.byKey(const ValueKey('chat-check-n'));
      expect(check, findsNothing);
      await tap(t, open);
      await t.enterText(
        find.byKey(const ValueKey('proposal-example')),
        'Слова #задача А',
      );
      await t.pumpAndSettle();
      expect(find.textContaining('Нет совпадения'), findsOneWidget);
      await t.enterText(
        find.byKey(const ValueKey('proposal-example')),
        incoming,
      );
      await t.pumpAndSettle();
      expect(find.textContaining('Совпадение ·'), findsOneWidget);
      expect(store.saves, 0);
      await tap(t, find.text('Включить правило'));
      expect(queue.enabled, isTrue);
      expect(queue.pending, isEmpty);
      store.gate = Completer<void>();
      final point = t.getCenter(check);
      await t.tap(check);
      // The second physical click lands on the modal barrier.
      await t.tapAt(point);
      await t.pump();
      expect(store.saves, 2);
      store.gate!.completeError(StateError('Ошибка записи'));
      await t.pumpAndSettle();
      expect(queue.pending, isEmpty);
      expect(find.textContaining('Не удалось сохранить'), findsOneWidget);
      store.gate = null;
      await t.sendKeyEvent(LogicalKeyboardKey.escape);
      await t.pumpAndSettle();
      await tap(t, check);
      expect(queue.pending, hasLength(1));
      await tap(t, find.text('Пропустить'));
      await tap(t, find.text('Позже · 1'));
      await tap(t, find.text('Вернуть'));
      await tap(t, find.text('Новые · 1'));
      await tap(t, find.text('К черновику'));
      expect(find.text('Сверить план'), findsOneWidget);
      await t.sendKeyEvent(LogicalKeyboardKey.escape);
      await t.pumpAndSettle();
      expect(d['tasks'], isEmpty);
      expect(queue.pending, hasLength(1));
      await tap(t, open);
      await tap(t, find.text('К черновику'));
      await t.enterText(
        find.descendant(
          of: find.byType(DialogTitleField),
          matching: find.byType(TextField),
        ),
        'Новый заголовок',
      );
      await t.sendKeyDownEvent(LogicalKeyboardKey.controlLeft);
      await t.sendKeyEvent(LogicalKeyboardKey.enter);
      await t.sendKeyUpEvent(LogicalKeyboardKey.controlLeft);
      await t.pumpAndSettle();
      expect(queue.pending, isEmpty);
      expect(d['tasks'].single['title'], 'Новый заголовок');
      expect(d['tasks'].single['projectId'], 'p');
      expect(d['chatTaskLinks'].single['quote'], incoming);
      expect(jsonEncode(d['chat']), log);
      expect(find.byType(TaskInspector), findsOneWidget);
    });
    testWidgets(
      'Message, keyboard, cancellation, list, inspector and anchored return $size',
      (t) async {
        final store = await mount(t, size, project: size.width > 1000);
        final d = store.document.data;
        final log = jsonEncode(d['chat']);
        final input = find.descendant(
          of: find.byType(GeneralChat),
          matching: find.byType(TextField),
        );
        await t.enterText(input, 'Не отправлять');
        Focus.of(
          t.element(
            find.descendant(of: button, matching: find.text('В задачу')),
          ),
        ).requestFocus();
        await t.pumpAndSettle();
        await t.sendKeyEvent(LogicalKeyboardKey.enter);
        await t.pumpAndSettle();
        expect(find.byType(VectorDialog), findsOneWidget);
        await t.sendKeyEvent(LogicalKeyboardKey.escape);
        await t.pumpAndSettle();
        expect(store.saves, 0);
        await tap(t, button);
        await tap(t, find.text('Списком'));
        await tap(t, find.text('Выбрать все'));
        await tap(t, find.text('Создать · 2'));
        expect(d['tasks'], hasLength(2));
        expect(find.byType(TaskInspector), findsOneWidget);
        final room = size.width > 1000 ? 'p' : 'general';
        for (int i = 1; i <= 200; i++) {
          d['chat'].add(<String, dynamic>{
            'id': 'new$i',
            'at': i + 1,
            'room': room,
            'author': 'me',
            'text': 'Другой текст $i',
          });
        }
        await tap(t, find.text('Сообщение чата'));
        await tap(t, find.text('К сообщению'));
        expect(find.text('К задаче').hitTestable(), findsOneWidget);
        expect(t.widget<TextField>(input).controller!.text, 'Не отправлять');
        await tap(t, find.text('К задаче'));
        expect(find.byType(TaskInspector), findsOneWidget);
        expect(jsonEncode(d['chat'].take(4).toList()), log);
        if (room == 'p') {
          d['projects'][0]['members'] = <String>['x'];
        } else {
          d['chat'].removeAt(0);
        }
        await tap(t, find.text('Сообщение чата'));
        expect(find.text('К сообщению'), findsNothing);
        expect(
          find.descendant(
            of: find.byType(VectorDialog),
            matching: find.text(source),
          ),
          room == 'p' ? findsNothing : findsOneWidget,
        );
      },
    );
  }
  testWidgets('Context menu keeps the second occurrence and its exact range', (
    t,
  ) async {
    final store = await mount(t, const Size(1440, 900));
    final data = store.document.data;
    final paragraph = find.byWidgetPredicate(
      (w) => w is SelectableText && w.textSpan?.toPlainText() == source,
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
        selection: TextSelection(
          baseOffset: source.lastIndexOf('Повтор'),
          extentOffset: source.lastIndexOf('Повтор') + 6,
        ),
      ),
      SelectionChangedCause.keyboard,
    );
    await t.pumpAndSettle();
    state.showToolbar();
    await t.pumpAndSettle();
    await tap(t, find.text('В задачу').last);
    await tap(t, find.text('Создать задачу'));
    final saved = data['chatTaskLinks'].single;
    expect(saved['start'], source.lastIndexOf('Повтор'));
    expect(saved['quote'], 'Повтор');
    expect(data['tasks'].single['title'], 'Повтор');
    await tap(t, find.text('Сообщение чата'));
    await tap(t, find.text('К сообщению'));
    expect(find.text('К задаче').hitTestable(), findsOneWidget);
    final marked = t.widget<SelectableText>(paragraph).textSpan!.children!;
    expect(marked[1].toPlainText(), 'Повтор');
    expect(marked[0].toPlainText().length, source.lastIndexOf('Повтор'));
  });
  testWidgets(
    'Cold return from a personal task opens the correct project and restores the inspector',
    (t) async {
      t.view.devicePixelRatio = 1;
      t.view.physicalSize = const Size(800, 650);
      addTearDown(t.view.resetDevicePixelRatio);
      addTearDown(t.view.resetPhysicalSize);
      final store = _Store();
      final data = seed(store);
      final fromChat = draft(data, 1)..title = 'Открыть источник из списка';
      final task = await IdeaWriter(store).createTask(fromChat);
      data['projects'][0]['title'] = 'Переименованный проект';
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
      await tap(t, find.text(fromChat.title));
      await t.pump(const Duration(milliseconds: 500));
      await t.pumpAndSettle();
      await tap(t, find.text('Сообщение чата'));
      expect(find.textContaining('Переименованный проект'), findsWidgets);
      await tap(t, find.text('К сообщению'));
      expect(t.widget<GeneralChat>(find.byType(GeneralChat)).room, 'p');
      await tap(t, find.text('К задаче'));
      expect(
        t.widget<TaskInspector>(find.byType(TaskInspector)).task,
        same(task),
      );
      expect(find.byType(GeneralChat), findsNothing);
    },
  );
}
