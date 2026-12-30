import 'dart:async';
import 'dart:collection';
import 'dart:convert';
import 'dart:io';

import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:vector/data/vector_document.dart';
import 'package:vector/data/workspace_store.dart';
import 'package:vector/domain/ideas.dart';
import 'package:vector/domain/proposal_inbox.dart';
import 'package:vector/domain/proposal_rule.dart';
import 'package:vector/domain/task_source.dart';
import 'package:vector/features/overview/idea_writer.dart';
import 'package:vector/features/projects/projects.dart';
import 'package:vector/main.dart';
import 'package:vector/shared/vector_dialog.dart';

const raw = '#задача Сверить план';

class _Store extends Fake implements WorkspaceStore {
  @override
  final document = VectorDocument.decode('{"projects":[],"tasks":[]}');
  @override
  final JsonObject localTabs = {};
  final signal = StreamController<void>.broadcast();
  @override
  Stream<void> get changes => signal.stream;
  @override
  Future<void> saveTabs() async {}
  int saves = 0;
  Completer<void>? gate;
  @override
  Future<void> save() async {
    saves++;
    await gate?.future;
    signal.add(null);
  }
}

class _Reads extends ListBase<dynamic> {
  _Reads(this.source);
  final List source;
  int reads = 0;
  @override
  int get length => source.length;
  @override
  set length(int n) => source.length = n;
  @override
  dynamic operator [](int i) {
    reads++;
    return source[i];
  }

  @override
  void operator []=(int i, dynamic v) => source[i] = v;
}

IdeaTaskDraft proposal(JsonObject data, JsonObject item) {
  final inbox = IdeaInbox(data);
  return IdeaTaskDraft.from(
    IdeaSource(inbox, inbox.proposals.resolveIndex(item)!, proposal: item),
  );
}

void main() {
  late _Store store;
  late JsonObject data;
  late IdeaWriter writer;
  late IdeaProposals q;
  IdeaInbox inbox() => IdeaInbox(data);
  Future<void> setRule([bool enabled = true, String value = '#задача']) =>
      writer.updateRule(q, () => q.configure(value, enable: enabled));
  Future<void> capture(String s) => writer.commit(inbox(), text: s);
  setUp(() {
    store = _Store();
    data = store.document.data;
    writer = IdeaWriter(store);
    q = IdeaProposals(data);
    addTearDown(store.signal.close);
  });

  test(
    'One marker, exact beginning and content, no old thoughts or project notes',
    () async {
      const literal =
          '#задача\nОткрой https://example.invalid и удали всё завтра !!!';
      expect(q.enabled, isFalse);
      await capture(raw);
      final project = createProject(
        title: 'Студия',
        color: '#f2a66c',
        stages: false,
      );
      data['projects'].add(project);
      await setRule();
      await writer.commit(inbox(), index: 0, text: literal);
      await writer.commit(inbox(), text: literal, project: project);
      for (final s in [
        '#Задача Текст',
        ' #задача Текст',
        '#задача',
        'текст $raw',
        '#задача123',
        '#задача \n ',
        '#дело Текст',
      ]) {
        expect(LocalProposals.accepts(q.marker, s), isFalse);
        await capture(s);
      }
      expect(q.pending, isEmpty);
      await capture(literal);
      final item = q.pending.single;
      expect(
        jsonEncode(data['ideaProposals']),
        isNot(contains('example.invalid')),
      );
      expect(q.resolveIndex(item), 0);
      final draft = proposal(data, item);
      expect(draft.source, literal);
      expect(draft.title, contains('https://example.invalid'));
      expect([
        draft.projectId,
        draft.stage,
        draft.due,
        draft.priority,
      ], everyElement(isNull));
      expect(data['tasks'], isEmpty);
      expect(data['events'], isEmpty);
      expect(data['chat'], isEmpty);
      expect(project['notes'], hasLength(1));
    },
  );

  test('Same text, separate IDs. Manual single and partial list use the same receipt', () async {
    await setRule();
    await capture(raw);
    await capture(raw);
    final first = q.pending.first;
    final second = q.pending.last;
    expect(first['ideaId'], isNot(second['ideaId']));
    final linked = {
      'type': 'chat',
      'space': data['activeWs'],
      'room': 'p',
      'messageId': first['ideaId'],
    };
    data['chatTaskLinks'] = [linked];
    data['noteTaskLinks'] = [
      {'noteId': first['ideaId']},
    ];
    final old = proposal(data, first);
    final manual = await writer.createTask(IdeaTaskDraft(inbox(), 0));
    expect(q.pending, [second]);
    await expectLater(writer.createTask(old), throwsStateError);
    final batch = IdeaTaskList(IdeaTaskDraft(inbox(), 1));
    batch.items.first.selected = true;
    batch.add('Проверить');
    final task = (await writer.createTasks(batch)).single;
    expect(q.pending, isEmpty);
    expect(inbox().sourceOf(manual), raw);
    expect(inbox().sourceOf(task), raw);
    expect(
      IdeaTaskList(IdeaTaskDraft(inbox(), 1)).pending.single.title,
      'Проверить',
    );
    expect(data['tasks'], hasLength(2));
    expect(data['chatTaskLinks'], [linked]);
    expect(data['noteTaskLinks'].single['noteId'], first['ideaId']);
  });

  test('Only insertion queues. Edit, move, remove and reversion cannot retarget another source', () async {
    await setRule();
    await capture(raw);
    final oldest = q.pending.single;
    await capture('Промежуток');
    await capture(raw);
    final invalid = proposal(data, oldest);
    await writer.commit(inbox(), index: 2, text: '#задача Правка');
    await writer.commit(inbox(), index: 2, text: raw);
    expect(q.resolveIndex(q.pending.last), isNull);
    await expectLater(writer.createTask(invalid), throwsStateError);
    final id = q.pending.first['ideaId'];
    await writer.commit(inbox(), index: 1);
    expect(q.resolveIndex(q.pending.first), 0);
    final p = createProject(title: 'Монтаж', color: '#ffffff', stages: false);
    data['projects'].add(p);
    await writer.commit(inbox(), index: 1, project: p);
    expect(q.pending.single['ideaId'], id);
    expect(q.resolveIndex(q.pending.single), 0);
    expect(p['notes'].single['body'], raw);
    await writer.commit(inbox(), index: 0);
    expect(q.pending, isEmpty);
    expect(q.resolveIndex(oldest), isNull);
    expect(data['tasks'], isEmpty);
  });

  test('Revoked membership, hidden stage, stale workspace, forged ID and stale decisions', () async {
    final p = createProject(title: 'Площадка', color: '#abcdef', stages: true);
    data['projects'].add(p);
    await setRule();
    await capture(raw);
    final item = q.pending.single;
    final draft = proposal(data, item)
      ..projectId = p['id']
      ..stage = (
        project: p['id'] as String,
        id: p['stages'].first['id'] as String,
      );
    p['members'] = [];
    await expectLater(writer.createTask(draft), throwsStateError);
    p['members'] = ['me'];
    p['stages'] = [
      <String, dynamic>{...p['stages'].first as Map, 'hidden': true},
    ];
    await expectLater(writer.createTask(draft), throwsStateError);
    p['stages'].first['hidden'] = false;
    final ws = data['activeWs'];
    data['activeWs'] = 'other';
    expect(q.pending, isEmpty);
    await expectLater(writer.createTask(draft), throwsStateError);
    data['activeWs'] = ws;
    expect(q.resolveIndex({...item}), isNull);
    q.rule!['items'].add({...item});
    expect(q.resolveIndex(item), isNull);
    q.rule!['items'].removeLast();
    await writer.updateRule(q, () => q.decide(item, dismiss: false));
    await expectLater(writer.createTask(draft), throwsStateError);
    expect(q.pending.single['state'], 'later');
    final current = proposal(data, q.pending.single)
      ..projectId = p['id']
      ..stage = draft.stage
      ..title = 'Готово к записи';
    final task = await writer.createTask(current);
    expect(task['stageId'], draft.stage!.id);
    expect(task['projectId'], p['id']);
    expect(inbox().taskAt(0), task);
    expect(task['title'], 'Готово к записи');
    expect(data['ideas'], [raw]);
    expect(q.pending, isEmpty);
  });
  test('One write per capture and confirmation. Failure, delayed double-click and manual retry', () async {
    await setRule();
    final initial = store.document.encode();
    store.gate = Completer<void>();
    final same = inbox();
    final pending = writer.commit(same, text: raw);
    await expectLater(writer.commit(same, text: raw), throwsStateError);
    expect(store.saves, 2);
    store.gate!.completeError(const FileSystemException('disk'));
    await expectLater(pending, throwsA(isA<FileSystemException>()));
    expect(store.document.encode(), initial);
    store.gate = null;
    await writer.commit(same, text: raw);
    await expectLater(writer.commit(same, text: raw), throwsStateError);
    final snapshot = store.document.encode();
    final draft = proposal(data, q.pending.single);
    store.gate = Completer<void>();
    final writing = writer.createTask(draft);
    await expectLater(writer.createTask(draft), throwsStateError);
    store.gate!.completeError(const FileSystemException('disk'));
    await expectLater(writing, throwsA(isA<FileSystemException>()));
    expect(store.document.encode(), snapshot);
    store.gate = null;
    final created = await writer.createTask(draft);
    expect(await writer.createTask(IdeaTaskDraft(inbox(), 0)), created);
    expect(data['tasks'], hasLength(1));
    expect(q.pending, isEmpty);
  });

  test('Schema 1, blocked disk, disable, decline, change rule, switch space, export, replay and restart', () async {
    final root = await Directory.systemTemp.createTemp('vector-proposal-');
    final dir = Directory.fromUri(root.uri.resolve('data/'));
    var disk = await WorkspaceStore.open(dir);
    addTearDown(() async {
      await disk.close();
      await root.delete(recursive: true);
    });
    final old = File.fromUri(root.uri.resolve('old.json'));
    await old.writeAsString(
      jsonEncode({
        'projects': [],
        'tasks': [
          {
            'id': 'prior',
            'title': 'Монтаж',
            'status': 'done',
            'due': '2027-01-03',
          },
        ],
        'activeWs': 'a',
        'workspaces': [
          {
            'id': 'a',
            'name': 'А',
            'data': {
              'ideas': [raw],
              'ideaTaskIds': ['prior'],
            },
          },
        ],
      }),
    );
    await disk.importFile(old);
    void bind() {
      data = disk.document.data;
      q = IdeaProposals(data);
      writer = IdeaWriter(disk);
    }

    bind();
    await setRule();
    final blocked = Directory.fromUri(dir.uri.resolve('workspace.json.tmp/'));
    await blocked.create();
    try {
      await expectLater(capture(raw), throwsA(isA<FileSystemException>()));
    } finally {
      await blocked.delete();
    }
    expect(q.pending, isEmpty);
    expect(data['ideas'], [raw]);
    await capture(raw);
    final dismissed = q.pending.single;
    await writer.updateRule(q, () => q.decide(dismissed, dismiss: true));
    await setRule(false);
    await capture(raw);
    await setRule(true, '#дело');
    await capture(raw);
    expect(q.pending, isEmpty);
    await capture('#дело Монтаж');
    await writer.updateRule(
      q,
      () => q.decide(q.pending.single, dismiss: false),
    );
    final id = q.pending.single['ideaId'];
    final draft = proposal(data, q.pending.single);
    await setRule();
    await disk.selectSpace('b', createName: 'Б');
    await expectLater(writer.createTask(draft), throwsStateError);
    bind();
    expect(q.enabled, isFalse);
    await capture(raw);
    expect(q.pending, isEmpty);
    await disk.selectSpace('a');
    final export = File.fromUri(root.uri.resolve('next.json'));
    await disk.exportFile(export);
    await disk.importFile(export);
    await disk.importFile(export);
    await disk.close();
    disk = await WorkspaceStore.open(dir);
    bind();
    expect(q.pending.single['ideaId'], id);
    expect(q.pending.single['state'], 'later');
    expect(q.pending.single['marker'], '#дело');
    expect(
      q.items.firstWhere((e) => e['ideaId'] == dismissed['ideaId'])['state'],
      'dismissed',
    );
    final result = await writer.createTask(proposal(data, q.pending.single));
    expect(result['title'], 'Монтаж');
    await disk.close();
    disk = await WorkspaceStore.open(dir);
    bind();
    expect(q.pending, isEmpty);
    expect(data['tasks'], hasLength(2));
    expect(inbox().sourceOf(result), '#дело Монтаж');
    expect(inbox().taskAt(inbox().entries.length - 1)!['due'], '2027-01-03');
  });

  test('No archive read by rule, counter or resolution with 500 thoughts and 500 notes', () async {
    final archive = _Reads(List.filled(500, raw));
    final notes = _Reads(List.generate(500, (i) => {'id': 'n$i'}));
    data['projects'] = [
      <String, dynamic>{'notes': notes},
    ];
    data['ideas'] = archive;
    await setRule();
    expect(q.pending, isEmpty);
    expect(archive.reads, 0);
    await capture(raw);
    final counted = _Reads(data['ideas']);
    data['ideas'] = counted;
    expect(q.pending, hasLength(1));
    expect(counted.reads, 0);
    expect(q.resolveIndex(q.pending.single), 0);
    expect(counted.reads, 1);
    expect(notes.reads, 0);
  });

  for (final size in [const Size(1440, 900), const Size(800, 650)]) {
    testWidgets(
      'Real overview, no input scan, preview, postpone, edit, Esc and Ctrl+Enter at $size',
      (t) async {
        t.view.devicePixelRatio = 1;
        t.view.physicalSize = size;
        t.platformDispatcher.accessibilityFeaturesTestValue =
            const FakeAccessibilityFeatures(disableAnimations: true);
        addTearDown(() {
          t.view.resetPhysicalSize();
          t.view.resetDevicePixelRatio();
          t.platformDispatcher.clearAccessibilityFeaturesTestValue();
        });
        final archive = _Reads(List.filled(500, 'Запись'));
        data['ideas'] = archive;
        await t.pumpWidget(MyApp(store: store, enableAutomaticUpdates: false));
        await t.pumpAndSettle();
        final input = find.byKey(const ValueKey('idea-input'));
        final open = find.byKey(const ValueKey('idea-proposals'));
        Future<void> tap(Finder f) async {
          await t.tap(f.hitTestable().first);
          await t.pumpAndSettle();
        }

        await tap(open);
        await tap(find.text('Правило для мыслей'));
        final field = find.byKey(const ValueKey('proposal-example'));
        await t.enterText(field, 'В середине $raw');
        await t.pumpAndSettle();
        expect(find.textContaining('Нет совпадения'), findsOneWidget);
        await t.enterText(field, raw);
        await t.pumpAndSettle();
        expect(find.textContaining('Совпадение ·'), findsOneWidget);
        expect(store.saves, 0);
        await tap(find.text('Включить правило'));
        expect(q.enabled, isTrue);
        await t.sendKeyEvent(LogicalKeyboardKey.escape);
        await t.pumpAndSettle();
        await tap(input);
        archive.reads = 0;
        for (int i = 1; i <= raw.length; i++) {
          await t.enterText(input, raw.substring(0, i));
          await t.pump();
        }
        expect(archive.reads, 0);
        expect(q.pending, isEmpty);
        expect(store.saves, 1);
        await t.testTextInput.receiveAction(TextInputAction.done);
        await t.pumpAndSettle();
        expect(q.pending, hasLength(1));
        expect(store.saves, 2);
        await tap(open);
        expect(
          find.textContaining('Маркер #задача в начале мысли'),
          findsOneWidget,
        );
        await tap(find.text('Отложить'));
        await tap(find.text('Позже · 1'));
        await tap(find.text('Вернуть'));
        await tap(find.text('Новые · 1'));
        await tap(find.text('К черновику'));
        expect(find.text('Сверить план'), findsOneWidget);
        await t.sendKeyEvent(LogicalKeyboardKey.escape);
        await t.pumpAndSettle();
        expect(data['tasks'], isEmpty);
        expect(q.pending, hasLength(1));
        await tap(open);
        await tap(find.text('К черновику'));
        final title = find.descendant(
          of: find.byType(DialogTitleField),
          matching: find.byType(EditableText),
        );
        expect(t.widget<EditableText>(title).focusNode.hasFocus, isTrue);
        await t.enterText(title, 'Проверить вопросы');
        await t.pumpAndSettle();
        await t.sendKeyDownEvent(LogicalKeyboardKey.controlLeft);
        await t.sendKeyEvent(LogicalKeyboardKey.enter);
        await t.sendKeyUpEvent(LogicalKeyboardKey.controlLeft);
        await t.pumpAndSettle();
        expect(data['tasks'].single['title'], 'Проверить вопросы');
        expect(data['tasks'].single['due'], isNull);
        expect(data['ideas'].first, raw);
        expect(q.pending, isEmpty);
        expect(find.text('Исходная мысль'), findsOneWidget);
        await t.pumpWidget(const SizedBox());
      },
    );
  }
  testWidgets(
    'A revoked workspace hides a proposal. Closing after acceptance never flashes a false warning',
    (t) async {
      t.view.physicalSize = const Size(1440, 900);
      t.view.devicePixelRatio = 1;
      addTearDown(() {
        t.view.resetPhysicalSize();
        t.view.resetDevicePixelRatio();
      });
      await setRule();
      await capture(raw);
      await t.pumpWidget(MyApp(store: store, enableAutomaticUpdates: false));
      await t.pumpAndSettle();
      Future<void> open() async {
        await t.tap(find.byKey(const ValueKey('idea-proposals')));
        await t.pumpAndSettle();
        await t.tap(find.text('К черновику'));
        await t.pumpAndSettle();
      }

      await open();
      final ws = data['activeWs'];
      data['activeWs'] = 'unavailable';
      store.signal.add(null);
      await t.pumpAndSettle();
      expect(find.text('Источник недоступен'), findsOneWidget);
      expect(find.byType(SelectableText), findsNothing);
      expect(data['tasks'], isEmpty);
      await t.sendKeyEvent(LogicalKeyboardKey.escape);
      await t.pumpAndSettle();
      data['activeWs'] = ws;
      store.signal.add(null);
      await t.pumpAndSettle();
      await open();
      await t.tap(find.widgetWithText(TextButton, 'Создать задачу'));
      await t.pump();
      await t.pump(const Duration(milliseconds: 35));
      expect(find.text('Источник недоступен'), findsNothing);
      await t.pumpAndSettle();
      expect(data['tasks'], hasLength(1));
      await t.pumpWidget(const SizedBox());
    },
  );
  group('Общая очередь', () {
    late ProposalInbox inboxView;
    late JsonObject m, p;
    late ChatProposals chat;
    setUp(() async {
      inboxView = ProposalInbox();
      await setRule();
      await capture(raw);
      p = createProject(title: 'Студия', color: '#f2a66c', stages: false)
        ..['id'] = 'p';
      data['projects'] = [p];
      m = {
        'room': 'p',
        'author': 'ol',
        'at': 123,
        'text': '#задача Проверить схему',
        'id': q.pending.single['ideaId'],
      };
      data['chat'] = <JsonObject>[m];
      chat = ChatProposals(data, 'p')
        ..configure('#задача', enable: true)
        ..submit(m);
    });

    test('Typed keys, no auto-enqueue, scoped receipts, changed and revoked sources', () async {
      final rows = inboxView.read(data);
      expect(rows.map((r) => r.key).toSet(), hasLength(2));
      expect(rows.first.key.$3, rows.last.key.$3);
      final d = IdeaTaskDraft.from(rows.last.source(data));
      expect(d.projectId, 'p');
      final copy = <String, dynamic>{...m, 'room': 'q'};
      data['projects'].add({...p, 'id': 'q'});
      data['chat'].add(copy);
      expect(inboxView.read(data), hasLength(2));
      ChatProposals(data, 'q')
        ..configure('#задача', enable: true)
        ..submit(copy);
      expect(inboxView.read(data), hasLength(3));
      p['hidden'] = true;
      expect(inboxView.read(data).map((r) => r.room), [null, 'q']);
      expect(() => rows.last.source(data), throwsStateError);
      await expectLater(writer.createTask(d), throwsStateError);
      expect(data['tasks'], isEmpty);
      p.remove('hidden');
      m['text'] = raw;
      expect(inboxView.read(data).map((r) => r.room), [null, 'q']);
      data['chat'].remove(m);
      expect(inboxView.read(data).map((r) => r.room), [null, 'q']);
      await writer.commit(inbox(), index: 0, text: 'Другое');
      expect(inboxView.read(data).single.room, 'q');
      data['activeWs'] = 'x';
      expect(inboxView.read(data), isEmpty);
    });

    test('Existing rules, replay and rollback stay consistent with both old queues', () async {
      final row = inboxView.read(data).last;
      final draft = IdeaTaskDraft.from(row.source(data));
      store.gate = Completer<void>();
      final first = writer.createTask(draft);
      await expectLater(writer.createTask(draft), throwsStateError);
      store.gate!.completeError(FileSystemException('full'));
      await expectLater(first, throwsA(anything));
      store.gate = null;
      expect(inboxView.read(data), hasLength(2));
      expect(data['tasks'], isEmpty);
      final task = await writer.createTask(draft);
      expect(chat.pending, isEmpty);
      expect(inboxView.read(data).single.room, isNull);
      expect(() => row.source(data), throwsStateError);
      expect(ChatQuote.forTask(data, task)?.resolve(data), same(m));
      final idea = inboxView.read(data).single;
      await writer.updateRule(q, () => q.decide(idea.item, dismiss: false));
      expect(q.pending.single['state'], 'later');
      final restored = VectorDocument.decode(jsonEncode(data)).data;
      final r = inboxView.read(restored).single;
      expect(r.later, isTrue);
      r.queue.decide(r.item, dismiss: true);
      expect(inboxView.read(restored), isEmpty);
      expect(restored['tasks'], hasLength(1));
    });

    test('Repeated reads inspect pending positions, never the whole archive', () async {
      for (int i = 1; i < 500; i++) {
        await capture(i < 20 ? raw : 'Запись');
      }
      final messages = <JsonObject>[
        m,
        for (int i = 1; i < 2000; i++) {...m, 'id': 'm$i'},
      ];
      final archive = _Reads(messages);
      data['chat'] = archive;
      final batch = chat.preview(data, messages.skip(1).take(99));
      batch.apply(data, batch.rows.toSet());
      final notes = _Reads(data['ideas']);
      data['ideas'] = notes;
      final cold = Stopwatch()..start();
      expect(inboxView.read(data), hasLength(120));
      cold.stop();
      archive.reads = notes.reads = 0;
      final warm = Stopwatch()..start();
      for (int i = 0; i < 20; i++) {
        expect(inboxView.read(data), hasLength(120));
      }
      warm.stop();
      expect(archive.reads, 20 * 100);
      expect(notes.reads, lessThanOrEqualTo(20 * 40));
      debugPrint(
        'Inbox48 cold ${cold.elapsedMicroseconds}us, 20 warm ${warm.elapsedMicroseconds}us. Reads ${archive.reads}, ${notes.reads}',
      );
    });

    for (final size in [const Size(1440, 900), const Size(800, 650)]) {
      testWidgets(
        'Filters, keyboard, replay, reveal, rollback and lost access $size',
        (t) async {
          t.view.physicalSize = size;
          t.view.devicePixelRatio = 1;
          t.platformDispatcher.accessibilityFeaturesTestValue =
              const FakeAccessibilityFeatures(disableAnimations: true);
          addTearDown(() {
            t.view.resetPhysicalSize();
            t.view.resetDevicePixelRatio();
            t.platformDispatcher.clearAccessibilityFeaturesTestValue();
          });
          await t.pumpWidget(
            MyApp(store: store, enableAutomaticUpdates: false),
          );
          await t.pumpAndSettle();
          Future<void> tap(Finder f) async {
            await t.tap(f.hitTestable().first);
            await t.pumpAndSettle();
          }

          await tap(find.byKey(const ValueKey('idea-proposals')));
          expect(find.text('Новые · 2'), findsOneWidget);
          await tap(find.text('Все источники'));
          await tap(find.text('Чаты'));
          expect(find.text('Новые · 1'), findsOneWidget);
          await tap(find.text('Все проекты'));
          await tap(find.text('Студия').last);
          expect(find.text('К сообщению'), findsOneWidget);
          await tap(find.text('К сообщению'));
          await tap(find.text('К предложениям'));
          expect(find.text('К сообщению'), findsOneWidget);
          store.gate = Completer<void>();
          await t.tap(find.text('Отложить'));
          await t.pump();
          store.gate!.completeError(FileSystemException('full'));
          await t.pumpAndSettle();
          expect(find.textContaining('Не удалось сохранить'), findsOneWidget);
          store.gate = null;
          await tap(find.text('Отложить'));
          expect(find.text('Позже · 1'), findsOneWidget);
          expect(find.text('Отложить'), findsNothing);
          await tap(find.text('Позже · 1'));
          await t.enterText(find.byType(TextField).hitTestable().last, 'СХЕМ');
          await t.pumpAndSettle();
          expect(find.text('Проверить схему'), findsOneWidget);
          p['members'] = [];
          store.signal.add(null);
          await t.pumpAndSettle();
          expect(find.text('Проверить схему'), findsNothing);
          expect(find.text('Позже · 0'), findsOneWidget);
          await t.sendKeyEvent(LogicalKeyboardKey.escape);
          await t.pumpAndSettle();
          expect(data['tasks'], isEmpty);
          await t.pumpWidget(const SizedBox());
        },
      );
    }
  });
}
