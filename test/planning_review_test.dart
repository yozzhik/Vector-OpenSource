import 'dart:convert';
import 'dart:io';

import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:vector/app/working_tabs.dart';
import 'package:vector/app/app_page.dart';
import 'package:vector/data/vector_document.dart';
import 'package:vector/data/workspace_store.dart';
import 'package:vector/domain/planning_tree.dart';
import 'package:vector/features/projects/projects.dart' show createProject;
import 'package:vector/features/tasks/task_inspector.dart';
import 'package:vector/main.dart';

class _Store extends Fake implements WorkspaceStore {
  @override
  final document = VectorDocument.decode('{"projects":[],"tasks":[]}');
  @override
  final JsonObject localTabs = {};
  @override
  Stream<void> get changes => const Stream.empty();
  @override
  Future<void> saveTabs() async {}
  bool fail = false;
  @override
  Future<void> save() async {
    if (fail) throw StateError('disk');
  }

  String get space => document.data['activeWs'] as String;
  WorkingTabs get session =>
      WorkingTabs(saved: localTabs[space], index: RouteIndex(document.data));
}

void _seed(JsonObject d) {
  d['projects'] = <JsonObject>[
    for (final id in ['p', 'q'])
      createProject(title: 'Студия', color: '#f2a66c', stages: true)..addAll({
        'id': id,
        'stages': <JsonObject>[
          for (final (name, stage, previous) in [
            ('Подготовка', 'a', null),
            ('Запись', 'b', 'a'),
            ('Монтаж', 'c', 'b'),
            ('Другая ветвь', 'd', null),
          ])
            {
              'id': stage,
              'title': name,
              if (previous != null)
                'predecessors': <JsonObject>[
                  {'projectId': id, 'stageId': previous},
                ],
            },
        ],
      }),
  ];
  d['tasks'] = <JsonObject>[
    for (final id in ['p', 'q'])
      for (final stage in ['a', 'b', 'c', 'd'])
        {
          'id': '$id$stage',
          'title': 'Задача $id$stage',
          'projectId': id,
          'stageId': stage,
          'order': 1,
          'status': stage == 'a' ? 'done' : 'todo',
          'assignee': 'other',
          'subs': [],
          'comments': [],
        },
  ];
  d['planning'] = <JsonObject>[
    {'id': 'goal', 'title': 'Пилот', 'parent': null},
    {
      'id': 'node',
      'title': 'Студия',
      'parent': 'goal',
      'projectId': 'p',
      'taskId': 'pa',
      'result': 'Меньше 0,4 с',
      'actualResult': '0,62 с',
      'done': false,
      'x': 312,
      'custom': 17,
    },
    {
      'id': 'child',
      'title': 'Проверить микрофон',
      'parent': 'node',
      'done': false,
    },
    {
      'id': 'branch',
      'title': 'Студия',
      'parent': 'goal',
      'projectId': 'q',
      'taskId': 'qa',
    },
    {'id': 'alias', 'title': 'Дубль задачи', 'parent': 'node', 'taskId': 'pb'},
  ];
}

void main() {
  late _Store store;
  late JsonObject d, node;
  setUp(() {
    store = _Store();
    d = store.document.data;
    _seed(d);
    node = planningNodes(d)[1];
  });
  PlanReview review() => PlanReview(d, node);
  ReviewState status() => reviewState(node, review().basis);
  PlanningChange decide(bool adjust) => setPlanningReview(
    d,
    spaceId: store.space,
    nodeId: 'node',
    basis: review().basis,
    adjust: adjust,
  );
  Iterable<String> titles() => review().steps.map((s) => s.title);

  test('A → B → C follows actual edges once, skips sibling projects and independent branches', () {
    expect(titles(), [
      'Запись',
      'Задача pb',
      'Монтаж',
      'Задача pc',
      'Проверить микрофон',
    ]);
    expect(review().steps[2].reason, contains('Запись'));
    d['projects'][0]['stages'][2]['predecessors'].add(<String, dynamic>{
      'projectId': 'p',
      'stageId': 'a',
    });
    expect(titles().where((s) => s == 'Монтаж'), hasLength(1));
    expect(titles().where((s) => s == 'Задача pc'), hasLength(1));
    d['projects'][1]['stages'][3]['predecessors'] = [
      <String, dynamic>{'projectId': 'p', 'stageId': 'c'},
    ];
    expect(titles(), contains('Задача qd'));
    expect(titles(), isNot(contains('Задача pd')));
    expect(titles(), isNot(contains('Задача qb')));
    expect(
      review().steps.map((s) => s.target).toSet().length,
      review().steps.length,
    );
  });
  test('completion, reopening, deleted edge and dangling stage resolve against current data', () {
    decide(true);
    d['tasks'][1]['status'] = 'done';
    expect(titles(), isNot(contains('Задача pb')));
    expect(review().steps.first.reason, contains('Выполнен'));
    d['tasks'][1]['status'] = 'todo';
    expect(titles(), contains('Задача pb'));
    d['projects'][0]['stages'][1].remove('predecessors');
    expect(titles(), ['Проверить микрофон']);
    d['projects'][0]['stages'].removeAt(0);
    expect(review().note, 'Связанный этап недоступен');
    expect(titles(), ['Проверить микрофон']);
    d['tasks'].removeAt(0);
    expect(review().note, 'Связанная задача недоступна');
    expect(status(), ReviewState.linkChanged);
    expect(node['taskId'], 'pa');
    expect(node['planReview']['adjust'], true);
  });
  test('project review includes its own work, missing and ambiguous IDs never match by name', () {
    node.remove('taskId');
    expect(titles(), contains('Другая ветвь'));
    expect(titles(), contains('Задача pd'));
    expect(titles(), isNot(contains('Задача qd')));
    d['projects'][0]['archived'] = true;
    expect(titles(), ['Проверить микрофон']);
    node['taskId'] = 'qa';
    d['tasks'].add(JsonObject.of(d['tasks'][4]));
    expect(review().note, 'Связанная задача недоступна');
  });
  test('manual decision snapshots exact text, guards stale edits, and rolls back only its own write', () {
    final before = jsonEncode(d);
    expect(status(), ReviewState.unset);
    final original = review().basis;
    final change = decide(true);
    expect(status(), ReviewState.adjust);
    expect(undoPlanningChange(d, change), true);
    expect(jsonEncode(d), before);
    final earlier = decide(true);
    node['actualResult'] = 'Успешно';
    expect(status(), ReviewState.actualChanged);
    expect(
      () => setPlanningReview(
        d,
        spaceId: store.space,
        nodeId: 'node',
        basis: original,
        adjust: false,
      ),
      throwsStateError,
    );
    expect(node['planReview']['actual'], '0,62 с');
    decide(false);
    expect(undoPlanningChange(d, earlier), false);
    expect(status(), ReviewState.keep);
    node['result'] = 'Новый критерий';
    expect(status(), ReviewState.criterionChanged);
    expect(node['done'], false);
    node.remove('planReview');
    node['result'] = original.criterion;
    node['actualResult'] = original.actual;
    expect(jsonEncode(d), before);
  });
  test('schema 1 without a decision, restart, other space and double import retain only the chosen node', () async {
    final folder = await Directory.systemTemp.createTemp('vector-review-');
    final out = await Directory.systemTemp.createTemp('vector-import-');
    addTearDown(() => out.delete(recursive: true));
    final file = File.fromUri(out.uri.resolve('review.json'));
    var disk = await WorkspaceStore.open(folder);
    try {
      _seed(disk.document.data);
      final space = disk.document.data['activeWs'] as String;
      await disk.exportFile(file);
      await disk.importFile(file);
      d = disk.document.data;
      node = planningNodes(d)[1];
      expect(status(), ReviewState.unset);
      setPlanningReview(
        d,
        spaceId: space,
        nodeId: 'node',
        basis: review().basis,
        adjust: true,
      );
      await disk.save();
      await disk.selectSpace('second', createName: 'Второе');
      expect(planningNodes(disk.document.data), isEmpty);
      expect(
        () => setPlanningReview(
          disk.document.data,
          spaceId: space,
          nodeId: 'node',
          basis: review().basis,
          adjust: false,
        ),
        throwsStateError,
      );
      await disk.selectSpace(space);
      await disk.exportFile(file);
      await disk.close();
      disk = await WorkspaceStore.open(folder);
      void check() {
        d = disk.document.data;
        node = planningNodes(d)[1];
        expect(status(), ReviewState.adjust);
        expect(titles(), contains('Задача pc'));
        expect(
          planningNodes(d).where((n) => n.containsKey('planReview')),
          hasLength(1),
        );
        expect(node['custom'], 17);
        expect(node['x'], 312);
      }

      check();
      await disk.importFile(file);
      await disk.importFile(file);
      check();
    } finally {
      await disk.close();
      await folder.delete(recursive: true);
    }
  });

  final button = find.byKey(const ValueKey('plan-review'));
  final adjust = find.text('Нужны правки');
  final save = find.text('Сохранить');
  final back = find.byTooltip('Назад');
  const stage = (projectId: 'p', stageId: 'b');
  Finder row({String? task, String? child}) => find.byKey(
    ValueKey<ReviewTarget>((
      nodeId: child,
      taskId: task,
      stage: child == null ? stage : null,
    )),
  );
  Future<void> tap(WidgetTester t, Finder f) async {
    await t.ensureVisible(f);
    await t.pumpAndSettle();
    await t.tap(f);
    await t.pumpAndSettle();
  }

  Future<void> mount(WidgetTester t, {bool narrow = false}) async {
    t.view.devicePixelRatio = 1;
    t.view.physicalSize = narrow ? const Size(800, 650) : const Size(1440, 900);
    addTearDown(t.view.resetPhysicalSize);
    addTearDown(t.view.resetDevicePixelRatio);
    t.platformDispatcher.accessibilityFeaturesTestValue =
        const FakeAccessibilityFeatures(disableAnimations: true);
    addTearDown(t.platformDispatcher.clearAccessibilityFeaturesTestValue);
    store.localTabs[store.space] =
        (WorkingTabs()..visit((page: AppPage.planning, id: 'node'))).encode();
    await t.pumpWidget(MyApp(store: store, enableAutomaticUpdates: false));
    await t.pumpAndSettle();
  }

  testWidgets(
    'compare, cancel, save, open stage and task and return to the same review',
    (t) async {
      await mount(t);
      await tap(t, button);
      expect(find.text('Что делать с планом?'), findsOneWidget);
      await tap(t, adjust);
      await tap(t, find.text('Отмена'));
      expect(status(), ReviewState.unset);
      await tap(t, adjust);
      await tap(t, save);
      expect(status(), ReviewState.adjust);
      await tap(t, row());
      expect(store.session.active.route, stageRoute('p', 'b'));
      await tap(t, back);
      expect(find.text('Нужна корректировка'), findsOneWidget);
      await tap(t, row(task: 'pb'));
      expect(store.session.active.route, stageRoute('p', 'b'));
      expect(find.byType(TaskInspector), findsOneWidget);
      expect(d['tasks'][1]['status'], 'todo');
    },
  );
  testWidgets('stage completion and reopening refresh the review on return', (
    t,
  ) async {
    await mount(t);
    await tap(t, button);
    await tap(t, row());
    await tap(t, find.byTooltip('Завершить задачу'));
    await tap(t, back);
    expect(row(task: 'pb'), findsNothing);
    expect(find.text('После «Подготовка» · Выполнен'), findsOneWidget);
    await tap(t, row());
    await tap(t, find.text('Выполнено  1'));
    await tap(t, find.byTooltip('Вернуть в работу'));
    await tap(t, back);
    expect(row(task: 'pb'), findsOneWidget);
    expect(row(task: 'qb'), findsNothing);
    expect(status(), ReviewState.unset);
  });
  testWidgets(
    'narrow: return from action, revise result and explicitly keep plan',
    (t) async {
      await mount(t, narrow: true);
      await tap(t, button);
      final list = find
          .ancestor(of: adjust, matching: find.byType(Scrollable))
          .first;
      await t.scrollUntilVisible(
        row(child: 'child'),
        100,
        scrollable: list,
        maxScrolls: 12,
      );
      await tap(t, row(child: 'child'));
      await tap(t, find.text('К пересмотру плана'));
      await tap(t, adjust);
      await tap(t, save);
      await tap(t, find.byTooltip('К параметрам узла'));
      await t.enterText(find.byKey(const ValueKey('plan-actual')), '0,38 с');
      await tap(t, button);
      expect(find.text('Результат изменён'), findsOneWidget);
      expect(find.text('Было · 0,62 с'), findsOneWidget);
      await tap(t, find.text('Оставить'));
      await tap(t, save);
      expect(status(), ReviewState.keep);
      expect(node['planReview']['actual'], '0,38 с');
      expect(node['done'], false);
    },
  );
  testWidgets(
    'keyboard opens review, Escape cancels a decision, failed save can retry',
    (t) async {
      await mount(t);
      t.widget<InkWell>(button).focusNode!.requestFocus();
      await t.pumpAndSettle();
      await t.sendKeyEvent(LogicalKeyboardKey.enter);
      await t.pumpAndSettle();
      expect(adjust, findsOneWidget);
      await t.sendKeyEvent(LogicalKeyboardKey.enter);
      await t.pumpAndSettle();
      expect(save, findsOneWidget);
      await t.sendKeyEvent(LogicalKeyboardKey.escape);
      await t.pumpAndSettle();
      expect(save, findsNothing);
      expect(status(), ReviewState.unset);
      store.fail = true;
      for (final key in [
        LogicalKeyboardKey.enter,
        LogicalKeyboardKey.tab,
        LogicalKeyboardKey.enter,
      ]) {
        await t.sendKeyEvent(key);
        await t.pumpAndSettle();
      }
      expect(find.textContaining('Не удалось сохранить план'), findsOneWidget);
      expect(status(), ReviewState.unset);
      store.fail = false;
      await tap(t, save);
      expect(status(), ReviewState.adjust);
      await t.sendKeyEvent(LogicalKeyboardKey.escape);
      await t.pumpAndSettle();
      expect(t.widget<InkWell>(button).focusNode!.hasFocus, isTrue);
    },
  );
}
