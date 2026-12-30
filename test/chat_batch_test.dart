import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:vector/core/save_change.dart';
import 'package:vector/data/vector_document.dart';
import 'package:vector/data/workspace_store.dart';
import 'package:vector/domain/task_source.dart';
import 'package:vector/features/overview/idea_writer.dart';
import 'package:vector/features/projects/projects.dart';
import 'package:vector/main.dart';
import 'package:vector/shared/vector_dialog.dart';

class _Store extends Fake implements WorkspaceStore {
  @override
  final document = VectorDocument.decode('{"projects":[],"tasks":[]}');
  @override
  final JsonObject localTabs = {};
  final events = StreamController<void>.broadcast();
  @override
  Stream<void> get changes => events.stream;
  @override
  Future<void> saveTabs() async {}
  int saves = 0;
  Completer<void>? gate;
  @override
  Future<void> save() async {
    saves++;
    await gate?.future;
    events.add(null);
  }
}

const prompt = '#задача Сверить смету';
List<JsonObject> seedBatch(JsonObject data) {
  data['projects'] = [
    for (final room in ['p', 'q'])
      createProject(title: 'Студия', color: '#f2a66c', stages: true)
        ..['id'] = room,
  ];
  final rows = <JsonObject>[
    for (int i = 0; i < 101; i++)
      {
        'id': 'm$i',
        'text': i == 2 ? 'Первая строка\n$prompt' : prompt,
        'author': 'ol',
        'at': 999 - i,
        'room': 'p',
      },
  ];
  data['chat'] = <JsonObject>[
    ...rows,
    {...rows.first, 'room': 'q'},
    {...rows.first, 'id': 'self', 'author': 'me'},
  ];
  ChatProposals(data, 'p').configure('#задача', enable: true);
  return rows;
}

void main() {
  test(
    'One bounded review, overlapping batches and stable decisions',
    () async {
      final store = _Store();
      final d = store.document.data;
      final m = seedBatch(d);
      final log = jsonEncode(d['chat']);
      final queue = ChatProposals(d, 'p');
      expect(() => queue.preview(d, []), throwsStateError);
      expect(() => queue.preview(d, m), throwsStateError);
      expect(() => queue.preview(d, [m.first, m.first]), throwsStateError);
      expect(
        () => queue.preview(d, [m.first, d['chat'].last]),
        throwsStateError,
      );
      expect(() => queue.preview(d, [d['chat'][101]]), throwsStateError);
      final a = queue.preview(d, m.take(100));
      expect(a.rows, hasLength(100));
      expect(a.rows[2].group, ChatGroup.skipped);
      expect(() => a.apply(d, {a.rows[2]}), throwsStateError);
      final b = queue.preview(d, [m[1], m[3]]);
      expect(() => a.apply(d, {b.rows.first}), throwsStateError);
      a.apply(d, {a.rows[0], a.rows[1]});
      expect(() => a.apply(d, {a.rows[0]}), throwsStateError);
      expect(() => b.apply(d, b.rows.toSet()), throwsStateError);
      expect(queue.pending, hasLength(2));
      queue.decide(queue.pending.first, dismiss: true);
      queue.decide(queue.pending.single, dismiss: false);
      final c = queue.preview(d, m.take(4));
      expect(c.rows.map((r) => r.group), [
        ChatGroup.handled,
        ChatGroup.handled,
        ChatGroup.skipped,
        ChatGroup.matched,
      ]);
      expect(c.rows.first.reason, 'Отклонено');
      expect(c.rows[1].reason, 'Отложено');
      c.apply(d, {c.rows.last});
      final manual = IdeaTaskDraft.from(ChatSource(d, m[4], start: 8, end: 15));
      await IdeaWriter(store).createTask(manual);
      expect(queue.preview(d, [m[4]]).rows.single.group, ChatGroup.handled);
      final q = ChatProposals(d, 'q')..configure('#задача', enable: true);
      q.submit(d['chat'][101]);
      expect(q.pending.single['messageId'], 'm0');
      expect(queue.pending, hasLength(2));
      expect(jsonEncode(d['chat']), log);
      expect(jsonEncode(d['chatProposals']), isNot(contains('смету')));
    },
  );

  test(
    'Revalidate room, workspace, rule, identity and revision before writing',
    () {
      final d = _Store().document.data;
      final m = seedBatch(d);
      final queue = ChatProposals(d, 'p');
      final review = queue.preview(d, m.take(2));
      void blocked() {
        expect(() => review.apply(d, review.rows.toSet()), throwsStateError);
        expect(d['chatProposals'].single['items'], isEmpty);
      }

      queue.configure('#дело', enable: true);
      blocked();
      queue.configure('#задача', enable: false);
      blocked();
      queue.configure('#задача', enable: true);
      d['projects'][0]['members'] = ['ol'];
      blocked();
      d['projects'][0]['members'] = ['me'];
      final ws = d['activeWs'];
      d['activeWs'] = 'other';
      blocked();
      d['activeWs'] = ws;
      for (final key in ['room', 'id', 'text', 'at', 'author']) {
        final old = m[1][key];
        m[1][key] = key == 'at' ? 44 : '$old!';
        blocked();
        m[1][key] = old;
      }
      d['chat'].add(<String, dynamic>{...m[1]});
      blocked();
      d['chat'].removeLast();
      d['chat'].remove(m[1]);
      blocked();
      expect(d['tasks'], isEmpty);
    },
  );

  test(
    'Blocked disk, retry, restart and earlier single-message decisions',
    () async {
      final root = await Directory.systemTemp.createTemp('vector-batch-');
      final dir = Directory.fromUri(root.uri.resolve('data/'));
      var store = await WorkspaceStore.open(dir);
      addTearDown(() async {
        await store.close();
        await root.delete(recursive: true);
      });
      final d = store.document.data;
      final m = seedBatch(d);
      final queue = ChatProposals(d, 'p')..submit(m[5]);
      queue.decide(queue.pending.single, dismiss: true);
      await store.save();
      final review = queue.preview(d, m.take(20));
      final included = review.rows
          .where((row) => row.group == ChatGroup.matched)
          .toSet();
      final block = Directory.fromUri(dir.uri.resolve('workspace.json.tmp/'));
      await block.create();
      try {
        expect(
          await saveOrRollback(store, review.apply(d, included)),
          isA<FileSystemException>(),
        );
      } finally {
        await block.delete();
      }
      expect(queue.pending, isEmpty);
      expect(queue.items.single['state'], 'dismissed');
      expect(await saveOrRollback(store, review.apply(d, included)), isNull);
      await store.close();
      store = await WorkspaceStore.open(dir);
      final restored = store.document.data;
      final resumed = ChatProposals(restored, 'p');
      final duplicate = resumed.preview(
        restored,
        (restored['chat'] as List).cast<JsonObject>().take(20),
      );
      expect(
        duplicate.rows.where((r) => r.group == ChatGroup.matched),
        isEmpty,
      );
      expect(resumed.pending, hasLength(18));
      expect(restored['tasks'], isEmpty);
      final first = resumed.pending.first;
      final draft = IdeaTaskDraft.from(
        ChatSource(restored, resumed.resolve(first)!, proposal: first),
      )..title = 'Ручная правка';
      final task = await IdeaWriter(store).createTask(draft);
      expect(task['title'], 'Ручная правка');
      expect(ChatQuote.forTask(restored, task)!.text, prompt);
      expect(resumed.pending, hasLength(17));
    },
  );

  final entry = find.byKey(const ValueKey('chat-batch'));
  Future<_Store> mount(WidgetTester t, Size size) async {
    t.view.devicePixelRatio = 1;
    t.view.physicalSize = size;
    t.platformDispatcher.accessibilityFeaturesTestValue =
        const FakeAccessibilityFeatures(disableAnimations: true);
    final store = _Store();
    addTearDown(() async {
      t.view.resetDevicePixelRatio();
      t.view.resetPhysicalSize();
      t.platformDispatcher.clearAccessibilityFeaturesTestValue();
      await store.events.close();
    });
    final d = store.document.data;
    final m = seedBatch(d);
    ChatProposals(d, 'p').submit(m[4]);
    store.localTabs[d['activeWs']] = {
      'tabs': [
        {
          'history': [
            {'page': 'projectChat', 'id': 'p'},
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

  Future<void> tap(WidgetTester t, Finder f) async {
    await t.ensureVisible(f);
    await t.tap(f);
    await t.pumpAndSettle();
  }

  Future<void> ctrlEnter(WidgetTester t) async {
    await t.sendKeyDownEvent(LogicalKeyboardKey.controlLeft);
    await t.sendKeyEvent(LogicalKeyboardKey.enter);
    await t.sendKeyUpEvent(LogicalKeyboardKey.controlLeft);
    await t.pumpAndSettle();
  }

  for (final size in [const Size(800, 650), const Size(1440, 900)]) {
    testWidgets(
      'Select, inspect groups, deselect, cancel, queue and edit one $size',
      (t) async {
        final store = await mount(t, size);
        final d = store.document.data;
        final queue = ChatProposals(d, 'p');
        final log = jsonEncode(d['chat']);
        await tap(t, entry);
        await tap(t, find.text('Последние 100'));
        await ctrlEnter(t);
        expect(find.text('Совпали · 98'), findsOneWidget);
        await t.sendKeyEvent(LogicalKeyboardKey.escape);
        await t.pumpAndSettle();
        expect(store.saves, 0);
        await tap(t, entry);
        await tap(t, find.text('Последние 20'));
        await tap(t, find.text('Проверить · 20'));
        await tap(t, find.text('Пропущены · 1'));
        expect(find.textContaining('Нет #задача в начале'), findsOneWidget);
        await tap(t, find.text('Обработаны · 1'));
        expect(find.textContaining('Уже в очереди'), findsOneWidget);
        await tap(t, find.text('Совпали · 18'));
        await tap(t, find.byKey(const ValueKey('batch-row-m0')));
        await tap(t, find.text('К выбору'));
        expect(find.text('Проверить · 20'), findsOneWidget);
        await tap(t, find.text('Снять все'));
        for (int i = 0; i < 2; i++) {
          await tap(t, find.byKey(ValueKey('batch-row-m$i')));
        }
        await tap(t, find.text('Проверить · 2'));
        await tap(t, find.byKey(const ValueKey('batch-row-m0')));
        expect(store.saves, 0);
        final submit = find.text('В очередь · 1');
        final point = t.getCenter(submit);
        store.gate = Completer<void>();
        await t.tap(submit);
        await t.tapAt(point);
        await t.pump();
        expect(store.saves, 1);
        store.gate!.completeError(StateError('Ошибка'));
        await t.pumpAndSettle();
        expect(find.textContaining('Пакет не сохранён'), findsOneWidget);
        expect(queue.pending, hasLength(1));
        store.gate = null;
        await tap(t, submit);
        expect(queue.pending, hasLength(2));
        expect(queue.pending.first['messageId'], 'm1');
        expect(d['tasks'], isEmpty);
        await tap(t, find.text('К черновику'));
        await t.enterText(
          find.descendant(
            of: find.byType(DialogTitleField),
            matching: find.byType(TextField),
          ),
          'Отредактировано',
        );
        await ctrlEnter(t);
        expect(d['tasks'].single['title'], 'Отредактировано');
        expect(d['chatTaskLinks'].single['messageId'], 'm1');
        expect(jsonEncode(d['chat']), log);
      },
    );
  }
  testWidgets('Access lost with open preview removes quotes and commit', (
    t,
  ) async {
    final store = await mount(t, const Size(800, 650));
    final d = store.document.data;
    await tap(t, entry);
    await tap(t, find.text('Последние 20'));
    await tap(t, find.text('Проверить · 20'));
    d['projects'][0]['members'] = ['ol'];
    store.events.add(null);
    await t.pumpAndSettle();
    expect(find.text('Проверка остановлена'), findsOneWidget);
    expect(
      find.descendant(
        of: find.byType(VectorDialog),
        matching: find.text(prompt),
      ),
      findsNothing,
    );
    expect(find.textContaining('В очередь ·'), findsNothing);
    expect(store.saves, 0);
  });

  testWidgets(
    'A successful save must not flash an access warning while the dialog exits',
    (t) async {
      final store = await mount(t, const Size(800, 650));
      t.platformDispatcher.clearAccessibilityFeaturesTestValue();
      await t.pumpAndSettle();
      await tap(t, entry);
      await tap(t, find.byKey(const ValueKey('batch-row-m0')));
      await tap(t, find.text('Проверить · 1'));
      await t.tap(find.text('В очередь · 1'));
      await t.pump();
      await t.pump(const Duration(milliseconds: 20));
      expect(
        find.text('Проверка остановлена', skipOffstage: false),
        findsNothing,
      );
      await t.pumpAndSettle();
      expect(store.saves, 1);
      expect(find.text('Новые · 2'), findsOneWidget);
    },
  );
}
