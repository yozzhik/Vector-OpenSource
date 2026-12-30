import 'dart:async';
import 'dart:ui' show PointerDeviceKind;

import 'package:flutter/gestures.dart' show kSecondaryMouseButton;
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:vector/data/vector_document.dart';
import 'package:vector/data/workspace_store.dart';
import 'package:vector/domain/task_center.dart';
import 'package:vector/domain/day_plan.dart';
import 'package:vector/domain/task_status.dart';
import 'package:vector/features/tasks/mine_page.dart';
import 'package:vector/features/tasks/task_due_picker.dart';
import 'package:vector/features/projects/project_workspace.dart';

class _Store extends Fake implements WorkspaceStore {
  @override
  final document = VectorDocument.decode('{"projects":[],"tasks":[]}');
  @override
  final JsonObject localTabs = {};
  @override
  Stream<void> get changes => const Stream.empty();
  @override
  Future<void> saveTabs() async {}
  Completer<void>? pending;
  int saves = 0;
  @override
  Future<void> save() async {
    saves++;
    await pending?.future;
  }
}

void main() {
  late _Store store;
  late JsonObject t, p;
  late TaskViewState state;
  int opened = 0;
  setUp(() {
    store = _Store();
    opened = 0;
    state = TaskViewState();
    final data = store.document.data;
    data['members'] = [
      {'id': 'me', 'name': 'Я'},
      {'id': 'ol', 'name': 'Ольга'},
      {'id': 'alien', 'name': 'Другой проект'},
    ];
    p = {
      'id': 'p',
      'title': 'Монтаж',
      'members': <String>['me', 'ol'],
    };
    data['projects'] = [p];
    t = {
      'id': 'task',
      'title': 'Сверить монтаж и проверить список длинных русских названий',
      'status': 'todo',
      'assignee': 'me',
      'due': '2031-12-17',
      'projectId': 'p',
    };
    data['tasks'] = [
      t,
      <String, dynamic>{
        'id': 'self',
        'title': 'Личная',
        'list': 'personal',
        'status': 'todo',
      },
    ];
  });
  final trigger = find.byKey(const ValueKey('task-actions-task'));
  Finder choice(String key) => find.byKey(ValueKey('quick-$key'));
  Future<void> start(
    WidgetTester tester, {
    Size size = const Size(800, 650),
  }) async {
    tester.view.physicalSize = size;
    tester.view.devicePixelRatio = 1;
    tester.platformDispatcher.accessibilityFeaturesTestValue =
        const FakeAccessibilityFeatures(disableAnimations: true);
    addTearDown(() {
      tester.view.resetPhysicalSize();
      tester.view.resetDevicePixelRatio();
      tester.platformDispatcher.clearAccessibilityFeaturesTestValue();
    });
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: MinePage(
            store: store,
            state: state,
            onRowChange: () {},
            openTask: (_) => opened++,
            openSource: (_) {},
            revision: 0,
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();
  }

  Future<void> tap(WidgetTester tester, Finder f) async {
    await tester.tap(f);
    await tester.pumpAndSettle();
  }

  for (final size in [const Size(1440, 900), const Size(800, 650)]) {
    testWidgets(
      'Hover is read-only, scoped assignment respects filter and draft $size',
      (tester) async {
        state.draft = 'Черновик';
        state.query = 'Сверить';
        await start(tester, size: size);
        final mouse = await tester.createGesture(kind: PointerDeviceKind.mouse);
        await mouse.addPointer(location: Offset.zero);
        await mouse.moveTo(tester.getCenter(find.byType(Checkbox).first));
        await tester.pump(const Duration(milliseconds: 365));
        await tester.pumpAndSettle();
        expect(find.text('ИСПОЛНИТЕЛЬ'), findsOneWidget);
        expect(find.text('Другой проект'), findsNothing);
        expect(store.saves, 0);
        await mouse.moveTo(tester.getCenter(choice('owner-ol')));
        await tester.pump(const Duration(milliseconds: 400));
        await mouse.down(tester.getCenter(choice('owner-ol')));
        await mouse.up();
        await tester.pumpAndSettle();
        expect(t['assignee'], 'ol');
        expect(t['status'], 'todo');
        expect(t['due'], '2031-12-17');
        expect(state.draft, 'Черновик');
        expect(state.query, 'Сверить');
        expect(trigger, findsNothing);
        expect(
          find.textContaining('Ольга. Задача скрыта фильтром'),
          findsOneWidget,
        );
        expect(store.saves, 1);
        expect(opened, 0);
        await mouse.removePointer();
        await tester.pumpWidget(const SizedBox());
      },
    );
  }

  testWidgets('Tab, Enter, arrows, Escape and direct checkbox completion', (
    tester,
  ) async {
    state.owner = TaskOwner.all;
    await start(tester);
    final node = tester.widget<TextButton>(trigger).focusNode!;
    for (int i = 0; i < 35 && !node.hasFocus; i++) {
      await tester.sendKeyEvent(LogicalKeyboardKey.tab);
      await tester.pumpAndSettle();
    }
    expect(node.hasFocus, isTrue);
    Future<void> key(LogicalKeyboardKey key) async {
      await tester.sendKeyEvent(key);
      await tester.pumpAndSettle();
    }

    await key(LogicalKeyboardKey.enter);
    expect(choice('status-doing'), findsOneWidget);
    await key(LogicalKeyboardKey.escape);
    expect(choice('status-doing'), findsNothing);
    expect(node.hasFocus, isTrue);
    expect(store.saves, 0);
    await key(LogicalKeyboardKey.enter);
    await key(LogicalKeyboardKey.arrowDown);
    await key(LogicalKeyboardKey.enter);
    expect(t['status'], 'doing');
    expect(t['completed'], isNull);
    expect(t['assignee'], 'me');
    await key(LogicalKeyboardKey.enter);
    for (int i = 0; i < 5; i++) {
      await key(LogicalKeyboardKey.arrowDown);
    }
    await key(LogicalKeyboardKey.enter);
    expect(t['assignee'], 'ol');
    await tap(tester, find.byType(Checkbox).first);
    expect(t['status'], 'done');
    expect(t['completed'], isA<int>());
    expect(store.saves, 3);
    expect(opened, 0);
    await tester.pumpWidget(const SizedBox());
  });

  testWidgets(
    'Denied member, switched workspace, stale action and personal restrictions',
    (tester) async {
      await start(tester);
      await tap(tester, trigger);
      p['members'].remove('ol');
      await tap(tester, choice('owner-ol'));
      expect(t['assignee'], 'me');
      await tap(tester, trigger);
      store.document.data['activeWs'] = 'other';
      await tap(tester, choice('status-doing'));
      expect(store.saves, 0);
      expect(t['status'], 'todo');
      await tap(tester, find.byKey(const ValueKey('task-actions-self')));
      expect(find.text('ИСПОЛНИТЕЛЬ'), findsNothing);
      expect(choice('status-doing'), findsOneWidget);
      await tester.pumpWidget(const SizedBox());
    },
  );

  testWidgets('Disk failure rolls back only this change, retry and unassign', (
    tester,
  ) async {
    state.owner = TaskOwner.all;
    await start(tester);
    await tap(tester, trigger);
    store.pending = Completer<void>();
    await tap(tester, choice('owner-ol'));
    expect(t['assignee'], 'ol');
    expect(tester.widget<TextButton>(trigger).onPressed, isNull);
    t['note'] = 'Правка из инспектора';
    store.pending!.completeError(StateError('disk'));
    await tester.pumpAndSettle();
    expect(t['assignee'], 'me');
    expect(t['note'], 'Правка из инспектора');
    expect(find.textContaining('Не удалось сохранить задачу'), findsOneWidget);
    store.pending = null;
    await tap(tester, trigger);
    await tap(tester, choice('owner-'));
    expect(t['assignee'], isNull);
    expect(store.saves, 2);
    await tester.pumpWidget(const SizedBox());
  });
  final undo = find.widgetWithText(TextButton, 'Отменить');
  for (final tiles in [false, true]) {
    testWidgets(
      'Undo completion, reopen and undo in filtered view, tiles=$tiles',
      (tester) async {
        final data = store.document.data;
        t.addAll({'status': 'doing', 'stageId': 'b', 'note': '[[note:abc]]'});
        final before = {...t};
        final block = <String, dynamic>{
          'id': 'event',
          'taskPlan': {'taskId': 'task'},
        };
        data['events'] = [block];
        data['tasks'].add({
          ...t,
          'id': 'old',
          'due': '2011-01-01',
          'status': 'done',
          'completed': 10,
        });
        data['tasks'].add({
          ...t,
          'id': 'legacy',
          'due': '2010-01-01',
          'status': 'done',
        });
        state
          ..tiles = tiles
          ..source = 'p'
          ..query = 'Сверить'
          ..draft = 'Не отправлять';
        await start(
          tester,
          size: tiles ? const Size(800, 650) : const Size(1440, 900),
        );
        if (tiles) {
          await tap(tester, trigger);
          await tap(tester, choice('status-done'));
        } else {
          await tap(tester, find.byType(Checkbox).first);
        }
        expect(trigger, findsNothing);
        expect(find.textContaining('В «Готово»'), findsOneWidget);
        expect(existingPlan(data, 'task'), same(block));
        expect(readyTasks(data), isNot(contains(t)));
        for (
          int i = 0;
          i < 45 && !Focus.of(tester.element(find.text('Отменить'))).hasFocus;
          i++
        ) {
          await tester.sendKeyEvent(LogicalKeyboardKey.tab);
          await tester.pumpAndSettle();
        }
        await tester.sendKeyEvent(LogicalKeyboardKey.enter);
        await tester.pumpAndSettle();
        expect(t, before);
        expect(undo, findsNothing);
        await tap(tester, find.byType(Checkbox).first);
        final completed = t['completed'];
        await tap(tester, find.text('Готово').first);
        expect(state.period, TaskWindow.done);
        final page = tester.state<MinePageState>(find.byType(MinePage));
        expect(page.view.groups.values.single.map((r) => r['id']), [
          'task',
          'old',
          'legacy',
        ]);
        expect(page.view.periods[TaskWindow.done], 3);
        await tap(tester, find.byType(Checkbox).first);
        expect(t['status'], 'todo');
        expect(page.view.periods[TaskWindow.done], 2);
        await tap(tester, undo);
        expect(t, {...before, 'status': 'done', 'completed': completed});
        expect(state.tiles, tiles);
        expect(state.query, 'Сверить');
        expect(state.source, 'p');
        expect(state.draft, 'Не отправлять');
        expect(store.saves, 5);
        await tester.pumpWidget(const SizedBox());
      },
    );
  }

  testWidgets(
    'Completion and undo require durable save, retry preserves later edits',
    (tester) async {
      state.query = 'Сверить';
      await start(tester);
      store.pending = Completer<void>();
      await tap(tester, find.byType(Checkbox).first);
      expect(undo, findsNothing);
      store.pending!.completeError(StateError('disk'));
      await tester.pumpAndSettle();
      expect(t.containsKey('completed'), isFalse);
      expect(undo, findsNothing);
      await tester.pump(const Duration(seconds: 6));
      await tester.pumpAndSettle();
      store.pending = null;
      await tap(tester, find.byType(Checkbox).first);
      final completed = t['completed'];
      store.pending = Completer<void>();
      await tap(tester, undo);
      t['note'] = 'Правка из инспектора';
      store.pending!.completeError(StateError('disk'));
      await tester.pumpAndSettle();
      expect(t['status'], 'done');
      expect(t['completed'], completed);
      await tester.pump(const Duration(seconds: 6));
      await tester.pumpAndSettle();
      store.pending = null;
      await tap(tester, undo);
      expect(t['status'], 'todo');
      expect(t.containsKey('completed'), isFalse);
      expect(t['note'], 'Правка из инспектора');
      expect(store.saves, 4);
      await tester.pumpWidget(const SizedBox());
    },
  );

  testWidgets('Lost access prevents undo on stale row', (tester) async {
    state.query = 'Сверить';
    await start(tester);
    await tap(tester, find.byType(Checkbox).first);
    p['members'].remove('me');
    await tap(tester, undo);
    expect(t['status'], 'done');
    expect(store.saves, 1);
    expect(undo, findsNothing);
    await tester.pumpWidget(const SizedBox());
  });

  test('Identity, membership, completion and scoped rollback', () {
    final data = store.document.data;
    final target = TaskActionTarget(data, t);
    expect(() => target.assign(data, 'alien'), throwsStateError);
    data['tasks'].add({...t});
    expect(() => target.applyStatus(data, 'doing'), throwsStateError);
    data['tasks'].removeLast();
    final change = target.applyStatus(data, 'done');
    expect(t['completed'], isA<int>());
    expect(() => target.assign(data, 'ol'), throwsStateError);
    undoTaskStatus(data, change);
    expect(t.containsKey('completed'), isFalse);
    final undoOwner = target.assign(data, 'ol');
    t['assignee'] = null;
    undoOwner();
    expect(t['assignee'], isNull);
    expect(t['due'], '2031-12-17');
  });

  for (final tiles in [false, true]) {
    testWidgets(
      'Direct edits without opening task, filter and draft preserved tiles=$tiles',
      (tester) async {
        state.owner = TaskOwner.all;
        state.tiles = tiles;
        state.draft = 'Черновик';
        state.query = 'Сверить';
        final before = {...t};
        await start(
          tester,
          size: tiles ? const Size(1440, 900) : const Size(800, 650),
        );
        Finder key(String id) => find.byKey(ValueKey(id));
        Future<void> pick(String field, String value) async {
          await tap(tester, key('inline-$field-task'));
          await tap(tester, key('pick-$field-$value'));
        }

        await pick('priority', 'high');
        expect(t, {...before, 'priority': 'high'});
        expect(find.text('Высокая'), findsOneWidget);
        await pick('priority', 'high');
        expect(store.saves, 1);
        await tap(tester, trigger);
        await tap(tester, choice('status-doing'));
        await pick('owner', 'ol');
        expect(t, {
          ...before,
          'priority': 'high',
          'status': 'doing',
          'completed': null,
          'assignee': 'ol',
        });
        await pick('owner', '');
        await pick('priority', '');
        expect(t['priority'], isNull);
        expect(t['assignee'], isNull);
        expect(opened, 0);
        expect(store.saves, 5);
        expect(state.draft, 'Черновик');
        expect(state.query, 'Сверить');
        expect(state.tiles, tiles);
        await tester.pumpWidget(const SizedBox());
      },
    );
  }

  testWidgets(
    'Priority menu respects stale value, revoked access, disk failure and retry',
    (tester) async {
      final priority = find.byKey(const ValueKey('inline-priority-task'));
      final high = find.byKey(const ValueKey('pick-priority-high'));
      state.priority = '';
      await start(tester);
      await tap(tester, priority);
      t['priority'] = 'med';
      await tap(tester, high);
      expect(t['priority'], 'med');
      t.remove('priority');
      await tap(tester, priority);
      p['readOnly'] = true;
      await tap(tester, high);
      expect(store.saves, 0);
      p.remove('readOnly');
      await tap(tester, priority);
      store.pending = Completer<void>();
      await tap(tester, high);
      t['note'] = 'Правка';
      store.pending!.completeError(StateError('disk'));
      await tester.pumpAndSettle();
      expect(t.containsKey('priority'), false);
      expect(t['note'], 'Правка');
      expect(priority, findsOneWidget);
      store.pending = null;
      await tap(tester, priority);
      await tap(tester, high);
      expect(priority, findsNothing);
      expect(t['priority'], 'high');
      expect(state.priority, '');
      expect(store.saves, 2);
      expect(opened, 0);
      await tester.pumpWidget(const SizedBox());
    },
  );

  test('Legacy normal, readonly and competing changes', () {
    final data = store.document.data;
    t['priority'] = 'normal';
    final target = TaskActionTarget(data, t);
    expect(() => target.prioritize(data, 'urgent'), throwsStateError);
    target.prioritize(data, 'low')();
    expect(t['priority'], 'normal');
    final undo = target.prioritize(data, 'med');
    t['priority'] = 'high';
    undo();
    expect(t['priority'], 'high');
    data['readOnly'] = true;
    expect(
      () => TaskActionTarget(data, t).prioritize(data, ''),
      throwsStateError,
    );
  });

  testWidgets(
    'Drag on board field never drags the card. Edits move only status column',
    (tester) async {
      p.addAll({'stages': [], 'groups': []});
      t.addAll({'subs': [], 'comments': [], 'order': 1700});
      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: ProjectWorkspace(
              store: store,
              project: p,
              selected: 'task',
              view: ProjectView.board,
              open: (_) => opened++,
              changed: () {},
              openLab: () {},
              menu: (_, _) {},
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();
      Finder key(String id) => find.byKey(ValueKey(id));
      final priority = key('inline-priority-task');
      await tester.drag(key('inline-due-task'), const Offset(284, 0));
      await tester.pumpAndSettle();
      await tester.drag(priority, const Offset(284, 0));
      await tester.pumpAndSettle();
      expect(store.saves, 0);
      expect(opened, 0);
      await tap(tester, priority);
      await tap(tester, key('pick-priority-med'));
      await tap(tester, key('inline-owner-task'));
      await tap(tester, key('pick-owner-ol'));
      await tap(tester, key('inline-status-task'));
      await tap(tester, key('pick-status-doing'));
      expect(store.saves, 3);
      expect(opened, 0);
      expect(t['order'], 1700);
      expect(t['priority'], 'med');
      expect(t['assignee'], 'ol');
      expect(t['status'], 'doing');
      expect(t['due'], '2031-12-17');
      await tester.drag(find.text(t['title']), const Offset(-284, 0));
      await tester.pumpAndSettle();
      expect(t['status'], 'todo');
      expect(store.saves, 4);
      await tester.pumpWidget(const SizedBox());
    },
  );

  final trash = find.byKey(const ValueKey('remove-task-task'));
  final priorityButton = find.byKey(const ValueKey('inline-priority-task'));
  testWidgets(
    'Desktop hover and keyboard reveal empty slots without shifting the row',
    (tester) async {
      t.remove('due');

      await start(tester);
      double alpha(Finder button) => tester
          .widget<Opacity>(
            find.ancestor(of: button, matching: find.byType(Opacity)).first,
          )
          .opacity;
      final date = find.byKey(const ValueKey('inline-due-task'));
      final slots = [trash, priorityButton, date];
      final before = slots.map(tester.getRect).toList();
      expect(slots.map(alpha), everyElement(0));
      final mouse = await tester.createGesture(kind: PointerDeviceKind.mouse);
      await mouse.addPointer(location: const Offset(2, 2));
      await mouse.moveTo(tester.getCenter(priorityButton));
      await tester.pumpAndSettle();
      expect(slots.map(alpha), everyElement(1));
      expect(slots.map(tester.getRect), before);
      await mouse.removePointer();
      await tester.pumpAndSettle();
      expect(slots.map(alpha), everyElement(0));
      tester.widget<TextButton>(trigger).focusNode!.requestFocus();
      await tester.pumpAndSettle();
      expect(slots.map(alpha), everyElement(1));
      expect(slots.map(tester.getRect), before);
      await tester.sendKeyDownEvent(LogicalKeyboardKey.shiftLeft);
      await tester.sendKeyEvent(LogicalKeyboardKey.f10);
      await tester.sendKeyUpEvent(LogicalKeyboardKey.shiftLeft);
      await tester.pumpAndSettle();
      expect(find.text('Удалить задачу'), findsOneWidget);
      await tester.sendKeyEvent(LogicalKeyboardKey.escape);
      await tester.pumpAndSettle();
      expect(store.saves, 0);
      expect(opened, 0);
    },
    variant: TargetPlatformVariant.only(TargetPlatform.windows),
  );

  testWidgets('Secondary click, confirm, undo preserves identity and order', (
    tester,
  ) async {
    await start(tester);
    final list = store.document.data['tasks'] as List;
    final before = Map.of(t);
    await tester.tap(
      find.text(t['title']),
      buttons: kSecondaryMouseButton,
      kind: PointerDeviceKind.mouse,
    );
    await tester.pumpAndSettle();
    await tap(tester, find.text('Удалить задачу'));
    expect(list.first, same(t));
    await tap(tester, find.text('Удалить'));
    expect(list.length, 1);
    await tap(tester, find.text('Отменить'));
    expect(list.first, same(t));
    expect(t, before);
    expect(store.saves, 2);
    expect(opened, 0);
  });

  testWidgets('Touch menu can cancel and direct trash rechecks permission', (
    tester,
  ) async {
    await start(tester);
    await tester.longPress(find.text(t['title']));
    await tester.pumpAndSettle();
    await tap(tester, find.text('Удалить задачу'));
    await tap(tester, find.text('Отмена'));
    await tap(tester, trash);
    p['members'] = <String>['ol'];
    await tap(tester, find.text('Удалить'));
    expect(store.saves, 0);
    expect(opened, 0);
    expect(store.document.data['tasks'], contains(t));
  });

  testWidgets('Delete failure rolls back without success notice', (
    tester,
  ) async {
    await start(tester);
    await tap(tester, trash);
    final save = store.pending = Completer<void>();
    await tap(tester, find.text('Удалить'));
    save.completeError(StateError('disk'));
    await tester.pumpAndSettle();
    expect((store.document.data['tasks'] as List).first, same(t));
    expect(find.text('Задача удалена'), findsNothing);
    expect(store.saves, 1);
  });

  testWidgets('Readonly row cannot delete via menu or shortcut', (
    tester,
  ) async {
    p['readonly'] = true;
    await start(tester);
    expect(tester.widget<IconButton>(trash).onPressed, isNull);
    await tester.tap(
      find.text(t['title']),
      buttons: kSecondaryMouseButton,
      kind: PointerDeviceKind.mouse,
    );
    await tester.pumpAndSettle();
    expect(find.text('Удалить задачу'), findsNothing);
    expect(store.saves, 0);
  });

  testWidgets('Undo cannot reinsert after access loss', (tester) async {
    await start(tester);
    await tap(tester, trash);
    await tap(tester, find.text('Удалить'));
    p['members'] = <String>['ol'];
    await tap(tester, find.text('Отменить'));
    expect(store.saves, 1);
    expect(store.document.data['tasks'], isNot(contains(t)));
  });

  testWidgets('Keyboard priority, escape, reopen and choose', (tester) async {
    await start(tester);
    final node = tester.widget<TextButton>(trigger).focusNode!;
    node.requestFocus();
    await tester.pumpAndSettle();
    Future<void> key(LogicalKeyboardKey key) async {
      await tester.sendKeyEvent(key);
      await tester.pumpAndSettle();
    }

    final priority = find.byKey(const ValueKey('inline-priority-task'));
    for (
      int i = 0;
      i < 8 &&
          !Focus.of(
            tester.element(
              find
                  .descendant(of: priority, matching: find.byType(CustomPaint))
                  .last,
            ),
          ).hasFocus;
      i++
    ) {
      await key(LogicalKeyboardKey.tab);
    }
    await key(LogicalKeyboardKey.enter);
    final first = find.byKey(const ValueKey('pick-priority-high'));
    expect(first, findsOneWidget);
    await key(LogicalKeyboardKey.escape);
    expect(store.saves, 0);
    await key(LogicalKeyboardKey.enter);
    await key(LogicalKeyboardKey.arrowDown);
    await key(LogicalKeyboardKey.enter);
    expect(store.saves, 1);
    expect(opened, 0);
    expect(t['priority'], 'high');
    await tester.pumpWidget(const SizedBox());
  });

  final due = find.byKey(const ValueKey('inline-due-task'));
  Finder pick(String value) => find.byKey(ValueKey('pick-due-$value'));
  for (final tiles in [false, true]) {
    testWidgets(
      'Due from overdue to today, tomorrow and none, without touching plan tiles=$tiles',
      (tester) async {
        state.tiles = tiles;
        state.query = 'Сверить';
        state.draft = 'Черновик';
        state.source = 'p';
        t['due'] = '2000-02-29';
        final before = {...t};
        final data = store.document.data;
        final block = <String, dynamic>{
          'id': 'event',
          'taskPlan': {'taskId': 'task'},
          'start': '2032-03-20T18:00:00Z',
        };
        data['events'] = [block];
        await start(
          tester,
          size: tiles ? const Size(1440, 900) : const Size(800, 650),
        );
        final local = DateTime.now();
        for (final entry in {
          'today': taskDay(local),
          'tomorrow': taskDay(local, offset: 1),
          'none': null,
        }.entries) {
          await tap(tester, due);
          await tap(tester, pick(entry.key));
          expect(t, {...before, 'due': entry.value});
          expect(existingPlan(data, 'task'), same(block));
          expect(block['start'], '2032-03-20T18:00:00Z');
          expect(due, findsOneWidget);
        }
        await tap(tester, due);
        await tap(tester, pick('today'));
        expect(t['due'], taskDay(local));
        expect(store.saves, 4);
        expect(opened, 0);
        expect(state.draft, 'Черновик');
        expect(state.query, 'Сверить');
        expect(state.source, 'p');
        expect(state.tiles, tiles);
        await tester.pumpWidget(const SizedBox());
      },
    );
  }
  testWidgets(
    'Custom deadline: keyboard escape, cancel calendar, leap date and stale selection',
    (tester) async {
      t['due'] = '2032-02-20';
      await start(tester);
      tester.widget<TextButton>(trigger).focusNode!.requestFocus();
      await tester.pumpAndSettle();
      Future<void> key(LogicalKeyboardKey key) async {
        await tester.sendKeyEvent(key);
        await tester.pumpAndSettle();
      }

      for (
        int i = 0;
        i < 5 &&
            !Focus.of(
              tester.element(
                find.descendant(of: due, matching: find.byType(Text)).first,
              ),
            ).hasFocus;
        i++
      ) {
        await key(LogicalKeyboardKey.tab);
      }
      await key(LogicalKeyboardKey.enter);
      expect(pick('calendar'), findsOneWidget);
      await key(LogicalKeyboardKey.escape);
      await tap(tester, due);
      await tap(tester, pick('calendar'));
      await tap(tester, find.text('Отмена'));
      expect(store.saves, 0);
      for (final stale in [false, true]) {
        await tap(tester, due);
        await tap(tester, pick('calendar'));
        await tap(tester, find.text(stale ? '28' : '29').last);
        if (stale) t['due'] = '2032-03-01';
        await tap(tester, find.text('Выбрать'));
        expect(t['due'], stale ? '2032-03-01' : '2032-02-29');
      }
      expect(store.saves, 1);
      expect(opened, 0);
      await tester.pumpWidget(const SizedBox());
    },
  );
  testWidgets(
    'Due rolls back exactly on disk refusal and checks membership on confirm',
    (tester) async {
      t.remove('due');
      await start(tester);
      store.pending = Completer<void>();
      await tap(tester, due);
      await tap(tester, pick('today'));
      t['note'] = 'Правка';
      store.pending!.completeError(StateError('disk'));
      await tester.pumpAndSettle();
      expect(t.containsKey('due'), isFalse);
      expect(t['note'], 'Правка');
      store.pending = null;
      await tap(tester, due);
      p['members'].remove('me');
      await tap(tester, pick('tomorrow'));
      expect(store.saves, 1);
      expect(t.containsKey('due'), isFalse);
      expect(opened, 0);
      await tester.pumpWidget(const SizedBox());
    },
  );

  test('Civil dates, invalid inputs, stale task and concurrent update during rollback', () {
    expect(taskDay(DateTime(2031, 12, 31, 23, 59), offset: 1), '2032-01-01');
    expect(taskDay(DateTime(2032, 2, 28, 12), offset: 1), '2032-02-29');
    final d = store.document.data;
    final target = TaskActionTarget(d, t);
    for (final invalid in [
      '2031-02-29',
      '2026-03-31T23:00:00Z',
      '2032-04-00',
    ]) {
      expect(() => target.rescheduleDue(d, invalid), throwsArgumentError);
    }
    final undo = target.rescheduleDue(d, '2032-03-31');
    expect(() => target.rescheduleDue(d, ''), throwsStateError);
    t['due'] = '2032-04-01';
    undo();
    expect(t['due'], '2032-04-01');
    p['readOnly'] = true;
    expect(() => TaskActionTarget(d, t).rescheduleDue(d, ''), throwsStateError);
  });

  testWidgets('Due leaves the filter intact and announces a moved row', (
    tester,
  ) async {
    t['due'] = '2000-02-29';
    state.period = TaskWindow.late;
    state.source = 'p';
    await start(tester);
    await tap(tester, due);
    await tap(tester, pick('none'));
    expect(state.period, TaskWindow.late);
    expect(state.source, 'p');
    expect(due, findsNothing);
    expect(find.text('Срок снят. Задача скрыта фильтром.'), findsOneWidget);
    expect(opened, 0);
    await tester.pumpWidget(const SizedBox());
  });
  Future<void> projectViews(WidgetTester tester) async {
    tester.platformDispatcher.accessibilityFeaturesTestValue =
        const FakeAccessibilityFeatures(disableAnimations: true);
    addTearDown(tester.platformDispatcher.clearAccessibilityFeaturesTestValue);
    p.addAll({
      'stagesOn': true,
      'stages': [
        {'id': 'a', 'title': 'Звук'},
        {'id': 'b', 'title': 'Видео'},
      ],
      'groups': [
        {'id': 'ga', 'title': 'Запись', 'stageId': 'a'},
        {'id': 'gb', 'title': 'Запись', 'stageId': 'b'},
      ],
    });
    t.addAll({'subs': [], 'comments': [], 'order': 1700, 'stageId': 'a'});
    var view = ProjectView.list;
    String? stage = 'b';
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: StatefulBuilder(
            builder: (context, update) => ProjectWorkspace(
              store: store,
              project: p,
              selected: null,
              view: view,
              stageId: stage,
              navigate: (next) => update(() {
                view = next;
                stage = null;
              }),
              onStage: (id) => update(() {
                view = ProjectView.list;
                stage = id == 'all' ? null : id;
              }),
              open: (_) => opened++,
              changed: () {},
              openLab: () {},
              menu: (_, _) {},
            ),
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();
  }

  testWidgets(
    'List → board → list keeps stage, selection and Enter destination',
    (tester) async {
      await projectViews(tester);
      final field = find.byType(TextField);
      await tester.enterText(field, 'Сверить запись !2');
      tester.widget<TextField>(field).controller!.selection =
          const TextSelection(baseOffset: 1, extentOffset: 4);
      await tap(tester, find.byTooltip('Доска'));
      expect(find.text('Этап: Видео'), findsOneWidget);
      expect(find.text(t['title']), findsNothing);
      await tap(tester, find.byTooltip('Список'));
      expect(
        tester.widget<TextField>(field).controller!.selection,
        const TextSelection(baseOffset: 1, extentOffset: 4),
      );
      await tester.showKeyboard(field);
      await tester.testTextInput.receiveAction(TextInputAction.done);
      await tester.pumpAndSettle();
      final task = (store.document.data['tasks'] as List).last;
      expect(
        [task['title'], task['stageId'], task['priority']],
        ['Сверить запись', 'b', 'med'],
      );
      expect(store.saves, 1);
      expect(opened, 0);
    },
  );

  testWidgets(
    'Same group title in two stages and General have separate destinations',
    (tester) async {
      await projectViews(tester);
      Future<void> choose(String label) async {
        await tap(tester, find.byTooltip('Фильтр по этапу или группе'));
        await tap(
          tester,
          find.widgetWithText(CheckedPopupMenuItem<String>, label),
        );
      }

      await tap(tester, find.byTooltip('Доска'));
      await choose('Звук / Запись');
      final card = find.byKey(const ValueKey('add-todo'));
      await tester.enterText(card, 'Дубль');
      await choose('Видео / Запись');
      expect(find.text('Дубль'), findsNothing);
      await tap(tester, find.byTooltip('Список'));
      await tester.enterText(find.byType(TextField), 'Сцена');
      await tester.pump();
      await tap(tester, find.byTooltip('Создать задачу'));
      final tasks = store.document.data['tasks'] as List;
      expect([tasks.last['stageId'], tasks.last['groupId']], ['b', 'gb']);
      await tap(tester, find.byTooltip('Доска'));
      await choose('Звук / Запись');
      expect(find.text('Дубль'), findsOneWidget);
      await choose('Общие');
      await tap(tester, find.byTooltip('Список'));
      await tester.enterText(find.byType(TextField), 'Отчёт');
      await tester.pump();
      await tap(tester, find.byTooltip('Создать задачу'));
      expect([tasks.last['stageId'], tasks.last['groupId']], [null, null]);
      await tap(tester, find.byTooltip('Доска'));
      expect(find.text('Этап: Общие'), findsOneWidget);
      expect(find.text('Отчёт'), findsOneWidget);
      expect(find.text('Сцена'), findsNothing);
    },
  );

  testWidgets(
    'Project draft survives access revocation, disk error and retry',
    (tester) async {
      await projectViews(tester);
      final tasks = store.document.data['tasks'] as List;
      await tester.enterText(find.byType(TextField), 'Проверка');
      await tester.pump();
      final save = find.byTooltip('Создать задачу');
      p['readOnly'] = true;
      await tap(tester, save);
      expect(store.saves, 0);
      expect(tasks, hasLength(2));
      p.remove('readOnly');
      store.pending = Completer<void>();
      await tester.tap(save);
      await tester.pump();
      store.pending!.completeError(StateError('disk'));
      await tester.pumpAndSettle();
      expect(tasks, hasLength(2));
      expect(find.text('Проверка'), findsOneWidget);
      store.pending = null;
      await tap(tester, save);
      expect(tasks, hasLength(3));
      expect(tasks.last['stageId'], 'b');
    },
  );
  void similarPeople() {
    final data = store.document.data;
    (data['members'] as List)[1]['name'] = 'Ольга Орлова';
    (data['members'] as List).add({'id': 'ok', 'name': 'Ольга Ким'});
    (data['members'] as List)[2]['name'] = 'Ольга Извне';
    (p['members'] as List).add('ok');
  }

  Future<void> key(WidgetTester tester, LogicalKeyboardKey key) async {
    await tester.sendKeyEvent(key);
    await tester.pumpAndSettle();
  }

  testWidgets(
    'Ambiguity blocks submit. Keyboard picks stage/group and member across views',
    (tester) async {
      similarPeople();
      await projectViews(tester);
      final field = find.byType(TextField);
      await tester.enterText(field, 'Голос !2 #зап');
      await tester.pumpAndSettle();
      expect(find.text('Звук / Запись'), findsOneWidget);
      await key(tester, LogicalKeyboardKey.enter);
      expect(store.saves, 0);
      await key(tester, LogicalKeyboardKey.arrowDown);
      await key(tester, LogicalKeyboardKey.arrowDown);
      await key(tester, LogicalKeyboardKey.enter);
      final controller = tester.widget<TextField>(field).controller!;
      expect(controller.text, contains('Видео / Запись'));
      await tester.enterText(field, '${controller.text}@ОЛ');
      await tester.pumpAndSettle();
      expect(find.text('Ольга Извне'), findsNothing);
      expect(find.text('Ольга Ким'), findsOneWidget);
      await key(tester, LogicalKeyboardKey.escape);
      expect(find.text('Ольга Ким'), findsNothing);
      await tap(tester, find.byTooltip('Создать задачу'));
      expect(store.saves, 0);
      await key(tester, LogicalKeyboardKey.arrowUp);
      await key(tester, LogicalKeyboardKey.arrowUp);
      await key(tester, LogicalKeyboardKey.tab);
      expect(controller.text, contains('Ольга Ким'));
      await tap(tester, find.byTooltip('Доска'));
      await tap(tester, find.byTooltip('Список'));
      await tap(tester, find.byTooltip('Создать задачу'));
      final task = (store.document.data['tasks'] as List).last;
      expect(
        [
          task['title'],
          task['groupId'],
          task['stageId'],
          task['assignee'],
          task['priority'],
        ],
        ['Голос', 'gb', 'b', 'ok', 'med'],
      );
      expect(store.saves, 1);
    },
  );

  testWidgets('Board touch, unknown text and exact name with spaces', (
    tester,
  ) async {
    similarPeople();
    await projectViews(tester);
    await tap(tester, find.byTooltip('Доска'));
    final field = find.byKey(const ValueKey('add-todo'));
    await tester.enterText(field, 'Тест @нет #');
    await tester.pumpAndSettle();
    await tap(tester, find.byKey(const ValueKey('pick-group-gb')));
    final text = tester.widget<TextField>(field).controller!.text;
    await tester.enterText(field, '$text@ОЛЬГА   киМ');
    await tester.pumpAndSettle();
    await tester.testTextInput.receiveAction(TextInputAction.done);
    await tester.pumpAndSettle();
    final task = (store.document.data['tasks'] as List).last;
    expect(
      [task['title'], task['groupId'], task['assignee']],
      ['Тест @нет', 'gb', 'ok'],
    );
    expect(store.saves, 1);
  });

  testWidgets(
    'Access and disk errors keep chosen IDs, no reassignment on revocation',
    (tester) async {
      similarPeople();
      await projectViews(tester);
      final field = find.byType(TextField);
      final submit = find.byTooltip('Создать задачу');
      await tester.enterText(field, 'Уровень @ол');
      await tester.pumpAndSettle();
      await tap(tester, find.byKey(const ValueKey('pick-member-ok')));
      final text = tester.widget<TextField>(field).controller!.text;
      p['readOnly'] = true;
      await tap(tester, submit);
      expect(store.saves, 0);
      p.remove('readOnly');
      (p['members'] as List).remove('ok');
      await tap(tester, submit);
      expect(store.saves, 0);
      expect(tester.widget<TextField>(field).controller!.text, text);
      (p['members'] as List).add('ok');
      store.pending = Completer<void>();
      await tester.tap(submit);
      await tester.pump();
      store.pending!.completeError(StateError('disk'));
      await tester.pumpAndSettle();
      expect(store.document.data['tasks'], hasLength(2));
      expect(tester.widget<TextField>(field).controller!.text, text);
      store.pending = null;
      await tap(tester, submit);
      expect(store.document.data['tasks'], hasLength(3));
      expect(store.document.data['tasks'].last['assignee'], 'ok');
    },
  );

  testWidgets('Explicit literal and no matches do not bind', (tester) async {
    similarPeople();
    await projectViews(tester);
    final field = find.byType(TextField);
    await tester.enterText(field, 'Цитата @ол');
    await tester.pumpAndSettle();
    await tap(tester, find.text('Оставить текстом'));
    final text = tester.widget<TextField>(field).controller!.text;
    await tester.enterText(field, '$text#Ничего');
    await tester.pumpAndSettle();
    expect(find.text('Нет совпадений · оставить текстом'), findsOneWidget);
    await tap(tester, find.byTooltip('Создать задачу'));
    final task = (store.document.data['tasks'] as List).last;
    expect(
      [task['title'], task['groupId'], task['assignee']],
      ['Цитата @ол #Ничего', null, null],
    );
  });
}
