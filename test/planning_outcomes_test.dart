import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:vector/data/vector_document.dart';
import 'package:vector/data/workspace_store.dart';
import 'package:vector/domain/planning_tree.dart';
import 'package:vector/features/planning/planning_page.dart';

class _PlanStore extends Fake implements WorkspaceStore {
  @override
  final document = VectorDocument.decode('{"projects":[],"tasks":[]}');
  bool fail = false;
  @override
  Future<void> save() async {
    if (fail) throw StateError('disk');
  }
}

void seed(JsonObject data) {
  data['projects'] = <JsonObject>[
    for (final (id, name) in [('p', 'Студия'), ('q', 'Выезд')])
      {
        'id': id,
        'title': name,
        'desc': 'Описание $name',
        'stagesOn': true,
        'stages': <JsonObject>[
          {'id': 's', 'title': 'Этап $name'},
        ],
      },
  ];
  data['tasks'] = <JsonObject>[
    for (final id in ['p', 'q'])
      {'id': 't$id', 'title': 'Замер $id', 'projectId': id, 'stageId': 's'},
  ];
  data['planning'] = <JsonObject>[
    {
      'id': 'g',
      'title': 'Пилот',
      'parent': null,
      'result': 'Старый критерий',
      'legacy': 17,
    },
  ];
}

void main() {
  final store = _PlanStore();
  final data = store.document.data;
  final space = data['activeWs'] as String;
  setUp(() {
    seed(data);
    store.fail = false;
  });
  Finder field(String name) => find.byKey(ValueKey('plan-$name'));
  Finder card(String id) => field('node-$id');
  final goal = find.byTooltip('Перейти к цели · Пилот');
  final destinations = <PlanningDestination>[];
  Future<void> mount(
    WidgetTester t, {
    String initial = 'g',
    bool narrow = false,
  }) async {
    destinations.clear();
    t.view.devicePixelRatio = 1;
    t.view.physicalSize = narrow ? const Size(800, 650) : const Size(1440, 900);
    addTearDown(t.view.resetPhysicalSize);
    addTearDown(t.view.resetDevicePixelRatio);
    t.platformDispatcher.accessibilityFeaturesTestValue =
        const FakeAccessibilityFeatures(disableAnimations: true);
    addTearDown(t.platformDispatcher.clearAccessibilityFeaturesTestValue);
    await t.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: PlanningPage(
            store: store,
            initialNodeId: initial,
            openLinked: (_, target) => destinations.add(target),
          ),
        ),
      ),
    );
    await t.pumpAndSettle();
  }

  Future<void> tap(WidgetTester t, Finder f) async {
    await t.ensureVisible(f);
    await t.pumpAndSettle();
    await t.tap(f);
    await t.pumpAndSettle();
  }

  Future<void> assign(WidgetTester t, String name, {int count = 0}) async {
    await tap(t, find.text('+ Проект'));
    final dialog = find.byType(Dialog);
    expect(
      find.descendant(of: dialog, matching: find.text('Уже в цели')),
      findsNWidgets(count),
    );
    await tap(t, find.descendant(of: dialog, matching: find.text(name)));
  }

  testWidgets(
    'assign two branches, reuse one, and keep the purpose, target and actual independent',
    (t) async {
      await mount(t, narrow: true);
      final old = planningNodes(data).single;
      expect(
        t.widget<TextField>(field('result')).controller!.text,
        'Старый критерий',
      );
      await assign(t, 'Студия');
      final branch = planningNodes(data).last;
      expect(branch['parent'], 'g');
      expect(branch['projectId'], 'p');
      expect(t.widget<TextField>(field('purpose')).focusNode!.hasFocus, isTrue);
      expect(
        t.widget<TextField>(field('purpose')).decoration!.hintText,
        'Описание Студия',
      );
      await t.enterText(field('purpose'), 'Убрать эхо');
      await t.enterText(field('result'), 'Меньше 0,4 с');
      await t.enterText(field('actual'), '0,32 с');
      await t.tap(goal);
      await t.pumpAndSettle();
      expect(branch['purpose'], 'Убрать эхо');
      expect(branch['result'], 'Меньше 0,4 с');
      expect(branch['actualResult'], '0,32 с');
      expect(branch['done'], false);
      expect(data['projects'].first['desc'], 'Описание Студия');
      expect(old.containsKey('purpose'), false);
      expect(old.containsKey('actualResult'), false);
      await assign(t, 'Выезд', count: 1);
      expect(planningNodes(data).last['projectId'], 'q');
      expect(t.widget<TextField>(field('actual')).controller!.text, isEmpty);
      await tap(t, goal);
      await assign(t, 'Студия', count: 2);
      expect(planningNodes(data), hasLength(3));
      expect(t.widget<TextField>(field('actual')).controller!.text, '0,32 с');
      await tap(t, find.text('Хронология'));
      await t.enterText(field('actual'), '0,29 с');
      await t.pump(const Duration(milliseconds: 400));
      await tap(t, find.byType(Checkbox));
      expect(branch['done'], true);
      expect(branch['actualResult'], '0,29 с');
      expect(branch['result'], 'Меньше 0,4 с');
      expect(t.takeException(), isNull);
    },
  );

  testWidgets('a task link cannot absorb a project branch, even across goals', (
    t,
  ) async {
    createPlanningNode(data, spaceId: space, id: 'other');
    createPlanningNode(
      data,
      spaceId: space,
      id: 'foreign',
      parentId: 'other',
      projectId: 'p',
    );
    createPlanningNode(data, spaceId: space, id: 'action', parentId: 'g');
    setPlanningNodeTask(data, spaceId: space, nodeId: 'action', taskId: 'tp');
    setPlanningNodeProject(
      data,
      spaceId: space,
      nodeId: 'action',
      projectId: 'p',
    );
    await mount(t);
    await assign(t, 'Студия');
    final branch = planningNodes(data).last;
    expect(branch['parent'], 'g');
    expect(branch['id'], isNot('action'));
    setPlanningNodeTask(
      data,
      spaceId: space,
      nodeId: branch['id'],
      taskId: 'tp',
    );
    await tap(t, goal);
    await assign(t, 'Студия', count: 1);
    expect(planningNodes(data), hasLength(5));
    expect(isPlanningProjectBranch(branch), isTrue);
    expect(isPlanningProjectBranch(planningNodes(data)[3]), isFalse);
  });

  testWidgets(
    'actions show the correct reason and open same-ID stages in their own projects',
    (t) async {
      for (final id in ['p', 'q']) {
        createPlanningNode(
          data,
          spaceId: space,
          id: id,
          parentId: 'g',
          projectId: id,
        );
        setPlanningNodePurpose(
          data,
          spaceId: space,
          nodeId: id,
          purpose: 'Причина $id',
        );
        createPlanningNode(data, spaceId: space, id: 'a$id', parentId: id);
        setPlanningNodeTask(
          data,
          spaceId: space,
          nodeId: 'a$id',
          taskId: 't$id',
        );
      }
      await mount(t, initial: 'ap');
      for (final (id, title) in [('p', 'Студия'), ('q', 'Выезд')]) {
        await tap(t, card('a$id'));
        expect(find.text('Причина $id'), findsOneWidget);
        await tap(t, find.text('Этап $title'));
        expect(destinations.last.projectId, id);
        expect(destinations.last.stageId, 's');
        await tap(t, find.byTooltip('К ветви проекта · $title'));
        expect(
          t.widget<TextField>(field('purpose')).controller!.text,
          'Причина $id',
        );
        await tap(t, find.byTooltip('Открыть проект'));
        expect(destinations.last.projectId, id);
        expect(destinations.last.stageId, isNull);
        expect(
          planningNodes(data)
              .singleWhere((n) => n['id'] == 'a$id')['projectId'],
          isNull,
        );
      }
    },
  );

  testWidgets(
    'missing project leaves the reason editable and a failed outcome stays available for retry',
    (t) async {
      createPlanningNode(
        data,
        spaceId: space,
        id: 'b',
        parentId: 'g',
        projectId: 'p',
      );
      final node = planningNodes(data).last;
      node['purpose'] = 'Исходная причина';
      data['projects'].removeAt(0);
      data['projects'].first['title'] = 'Студия';
      await mount(t, initial: 'b');
      expect(find.text('Недоступно · p'), findsOneWidget);
      expect(find.byTooltip('Открыть проект'), findsNothing);
      expect(
        t.widget<TextField>(field('purpose')).controller!.text,
        'Исходная причина',
      );
      store.fail = true;
      await t.enterText(field('actual'), 'Повтор');
      await t.pump(const Duration(milliseconds: 400));
      await t.pumpAndSettle();
      expect(node.containsKey('actualResult'), false);
      expect(t.widget<TextField>(field('actual')).controller!.text, 'Повтор');
      store.fail = false;
      await t.tap(goal);
      await t.pumpAndSettle();
      expect(node['actualResult'], 'Повтор');
      expect(node['projectId'], 'p');
    },
  );

  testWidgets(
    'cancelling or losing the project while choosing creates no partial branch',
    (t) async {
      await mount(t);
      await tap(t, find.text('+ Проект'));
      await tap(t, find.byTooltip('Закрыть поиск'));
      expect(planningNodes(data), hasLength(1));
      await tap(t, find.text('+ Проект'));
      data['projects'].removeAt(0);
      await tap(t, find.text('Студия'));
      expect(planningNodes(data), hasLength(1));
      expect(find.textContaining('Не удалось сохранить план'), findsOneWidget);
    },
  );

  test('optional outcome fields round-trip without changing old nodes or another workspace', () async {
    final folder = await Directory.systemTemp.createTemp('vector-purpose-');
    final external = await Directory.systemTemp.createTemp('vector-export-');
    addTearDown(() => external.delete(recursive: true));
    final backup = File.fromUri(external.uri.resolve('outcomes.json'));
    var disk = await WorkspaceStore.open(folder);
    try {
      final d = disk.document.data;
      seed(d);
      final ws = d['activeWs'] as String;
      createPlanningNode(
        d,
        spaceId: ws,
        id: 'b',
        parentId: 'g',
        projectId: 'p',
      );
      final branch = planningNodes(d).last;
      final undo = setPlanningNodePurpose(
        d,
        spaceId: ws,
        nodeId: 'b',
        purpose: 'Черновик',
      );
      expect(undoPlanningChange(d, undo), true);
      expect(branch.containsKey('purpose'), false);
      setPlanningNodePurpose(d, spaceId: ws, nodeId: 'b', purpose: 'Для речи');
      setPlanningNodeResult(d, spaceId: ws, nodeId: 'b', result: 'Порог');
      final before = setPlanningNodeActualResult(
        d,
        spaceId: ws,
        nodeId: 'b',
        actualResult: 'Первый',
      );
      setPlanningNodeActualResult(
        d,
        spaceId: ws,
        nodeId: 'b',
        actualResult: 'Второй',
      );
      expect(undoPlanningChange(d, before), false);
      await disk.save();
      await disk.selectSpace('other', createName: 'Второе');
      expect(planningNodes(disk.document.data), isEmpty);
      expect(
        () => setPlanningNodeActualResult(
          disk.document.data,
          spaceId: ws,
          nodeId: 'b',
          actualResult: 'Чужой',
        ),
        throwsStateError,
      );
      await disk.selectSpace(ws);
      await disk.exportFile(backup);
      await disk.close();
      disk = await WorkspaceStore.open(folder);
      void check() {
        final nodes = planningNodes(disk.document.data);
        expect(nodes, hasLength(2));
        expect(nodes.first['legacy'], 17);
        expect(nodes.first['result'], 'Старый критерий');
        expect(nodes.first.containsKey('actualResult'), false);
        expect(nodes.last['purpose'], 'Для речи');
        expect(nodes.last['actualResult'], 'Второй');
        expect(nodes.last['result'], 'Порог');
        expect(nodes.last['projectId'], 'p');
        expect(nodes.last['parent'], 'g');
      }

      check();
      await disk.importFile(backup);
      await disk.importFile(backup);
      check();
    } finally {
      await disk.close();
      await folder.delete(recursive: true);
    }
  });
}
