import 'package:flutter_test/flutter_test.dart';
import 'package:vector/data/vector_document.dart';
import 'package:vector/domain/planning_tree.dart';

JsonObject _space({String id = 'ws', Object? planning}) => {
  'activeWs': id,
  'planning': ?planning,
};

Map<String, dynamic> _node(
  String id, {
  String? parent,
  String title = 'Узел',
  bool done = false,
}) => {'id': id, 'parent': parent, 'title': title, 'done': done};

void main() {
  group('create', () {
    test('creates a root goal and a child action at the end', () {
      final data = _space();
      final root = createPlanningNode(data, spaceId: 'ws', id: 'goal');
      final action = createPlanningNode(
        data,
        spaceId: 'ws',
        id: 'step',
        parentId: 'goal',
      );
      expect(root.kind, PlanningChangeKind.create);
      expect(action.kind, PlanningChangeKind.create);
      expect(data['planning'], [
        {'id': 'goal', 'parent': null, 'title': 'Новая цель', 'done': false},
        {
          'id': 'step',
          'parent': 'goal',
          'title': 'Новое действие',
          'done': false,
        },
      ]);
    });

    test('keeps an explicit title, including an empty one', () {
      final data = _space(planning: []);
      createPlanningNode(data, spaceId: 'ws', id: 'g', title: '');
      createPlanningNode(
        data,
        spaceId: 'ws',
        id: 'a',
        parentId: 'g',
        title: 'Шаг',
      );
      expect(data['planning'][0]['title'], '');
      expect(data['planning'][1]['title'], 'Шаг');
    });

    test('generates a unique ID and retries collisions', () {
      final data = _space(planning: [_node('plan1')]);
      final candidates = ['plan1', 'plan2'];
      var index = 0;
      final change = createPlanningNode(
        data,
        spaceId: 'ws',
        idGenerator: () => candidates[index++],
      );
      expect(change.nodeId, 'plan2');
      expect((data['planning'] as List).map((n) => n['id']), [
        'plan1',
        'plan2',
      ]);
      // Без генератора ID соответствует префиксу прототипа.
      final generated = createPlanningNode(data, spaceId: 'ws');
      expect(generated.nodeId, startsWith('plan'));
      expect((data['planning'] as List).map((n) => n['id']).toSet().length, 3);
    });

    test(
      'refuses duplicate ID, empty ID, missing parent and a broken list',
      () {
        final data = _space(planning: [_node('goal')]);
        final before = List<dynamic>.of(data['planning'] as List);
        expect(
          () => createPlanningNode(data, spaceId: 'ws', id: 'goal'),
          throwsStateError,
        );
        expect(
          () => createPlanningNode(data, spaceId: 'ws', id: ''),
          throwsArgumentError,
        );
        expect(
          () =>
              createPlanningNode(data, spaceId: 'ws', id: 'x', parentId: 'no'),
          throwsStateError,
        );
        expect(data['planning'], before);

        final broken = _space(planning: 'not a list');
        expect(
          () => createPlanningNode(broken, spaceId: 'ws', id: 'x'),
          throwsStateError,
        );
        expect(broken['planning'], 'not a list');

        final inactive = _space();
        expect(
          () => createPlanningNode(inactive, spaceId: 'other', id: 'x'),
          throwsStateError,
        );
        expect(inactive.containsKey('planning'), isFalse);
      },
    );
  });

  group('update', () {
    test('changes title, result, due and done and keeps other fields', () {
      final data = _space(
        planning: [
          {
            ..._node('goal', title: 'Цель'),
            'due': '2027-01-12',
            'result': 'Старый критерий',
            'x': 510,
            'y': 150,
            'projectId': 'p-1',
            'taskId': 't-1',
            'futureField': {'kept': true},
          },
        ],
      );
      renamePlanningNode(
        data,
        spaceId: 'ws',
        nodeId: 'goal',
        title: 'Новая цель',
      );
      setPlanningNodeResult(
        data,
        spaceId: 'ws',
        nodeId: 'goal',
        result: 'Проверено',
      );
      setPlanningNodeDue(
        data,
        spaceId: 'ws',
        nodeId: 'goal',
        due: '2027-02-01',
      );
      setPlanningNodeDone(data, spaceId: 'ws', nodeId: 'goal', done: true);
      expect(data['planning'][0], {
        'id': 'goal',
        'parent': null,
        'title': 'Новая цель',
        'done': true,
        'due': '2027-02-01',
        'result': 'Проверено',
        'x': 510,
        'y': 150,
        'projectId': 'p-1',
        'taskId': 't-1',
        'futureField': {'kept': true},
      });
    });

    test('keeps empty values and does not touch coordinates on due change', () {
      final data = _space(
        planning: [
          {
            ..._node('goal', title: 'Цель'),
            'due': '2027-01-12',
            'result': 'Критерий',
            'x': 25,
            'y': 40,
          },
        ],
      );
      setPlanningNodeDue(data, spaceId: 'ws', nodeId: 'goal', due: '');
      setPlanningNodeDue(data, spaceId: 'ws', nodeId: 'goal', due: null);
      renamePlanningNode(data, spaceId: 'ws', nodeId: 'goal', title: '');
      setPlanningNodeResult(data, spaceId: 'ws', nodeId: 'goal', result: '');
      final node = data['planning'][0];
      expect(node['due'], isNull);
      expect(node['title'], '');
      expect(node['result'], '');
      expect(node['x'], 25);
      expect(node['y'], 40);
    });

    test('refuses unknown node and duplicate ID without changes', () {
      final data = _space(
        planning: [_node('dup'), _node('dup'), _node('other')],
      );
      final before = data['planning'].toString();
      expect(
        () =>
            renamePlanningNode(data, spaceId: 'ws', nodeId: 'dup', title: 'X'),
        throwsStateError,
      );
      expect(
        () =>
            setPlanningNodeDone(data, spaceId: 'ws', nodeId: 'no', done: true),
        throwsStateError,
      );
      expect(data['planning'].toString(), before);
    });
  });

  group('links', () {
    JsonObject linkedData() => {
      'activeWs': 'ws',
      'planning': [_node('goal', title: 'Цель')],
      'projects': [
        {'id': 'p-1', 'title': 'Проект 1'},
        {'id': 'p-2', 'title': 'Проект 2'},
      ],
      'tasks': [
        {'id': 't-1', 'title': 'Дело 1', 'projectId': 'p-1'},
        {'id': 't-2', 'title': 'Дело 2', 'projectId': 'p-2'},
      ],
    };

    test('project and task links are set independently', () {
      final data = linkedData();
      final node = data['planning'][0] as Map<String, dynamic>;
      node['futureField'] = {'kept': true};
      setPlanningNodeProject(
        data,
        spaceId: 'ws',
        nodeId: 'goal',
        projectId: 'p-1',
      );
      expect(node['projectId'], 'p-1');
      expect(node.containsKey('taskId'), isFalse);
      setPlanningNodeTask(data, spaceId: 'ws', nodeId: 'goal', taskId: 't-2');
      // Задача из другого проекта не меняет ссылку на проект.
      expect(node['projectId'], 'p-1');
      expect(node['taskId'], 't-2');
      // Повторное назначение идемпотентно.
      setPlanningNodeProject(
        data,
        spaceId: 'ws',
        nodeId: 'goal',
        projectId: 'p-1',
      );
      expect(node['projectId'], 'p-1');
      expect(node['futureField'], {'kept': true});
    });

    test('null or empty removes the link and undo restores it', () {
      final data = linkedData();
      final node = data['planning'][0] as Map<String, dynamic>;
      node['projectId'] = 'p-1';
      node['taskId'] = 't-1';
      final project = setPlanningNodeProject(
        data,
        spaceId: 'ws',
        nodeId: 'goal',
        projectId: null,
      );
      final task = setPlanningNodeTask(
        data,
        spaceId: 'ws',
        nodeId: 'goal',
        taskId: '',
      );
      expect(node.containsKey('projectId'), isFalse);
      expect(node.containsKey('taskId'), isFalse);
      expect(undoPlanningChange(data, task), isTrue);
      expect(node['taskId'], 't-1');
      expect(undoPlanningChange(data, project), isTrue);
      expect(node['projectId'], 'p-1');
      // Снятие устаревшей ссылки не требует существования объекта.
      node['projectId'] = 'gone';
      setPlanningNodeProject(
        data,
        spaceId: 'ws',
        nodeId: 'goal',
        projectId: null,
      );
      expect(node.containsKey('projectId'), isFalse);
    });

    test('missing IDs, inactive space and bad node leave data unchanged', () {
      final data = linkedData();
      final node = data['planning'][0] as Map<String, dynamic>;
      final before = data['planning'].toString();
      expect(
        () => setPlanningNodeProject(
          data,
          spaceId: 'ws',
          nodeId: 'goal',
          projectId: 'missing',
        ),
        throwsStateError,
      );
      expect(
        () => setPlanningNodeTask(
          data,
          spaceId: 'ws',
          nodeId: 'goal',
          taskId: 'missing',
        ),
        throwsStateError,
      );
      expect(
        () => setPlanningNodeProject(
          data,
          spaceId: 'other',
          nodeId: 'goal',
          projectId: 'p-1',
        ),
        throwsStateError,
      );
      expect(
        () => setPlanningNodeTask(
          data,
          spaceId: 'ws',
          nodeId: 'missing',
          taskId: 't-1',
        ),
        throwsStateError,
      );
      expect(data['planning'].toString(), before);
      expect(node.containsKey('projectId'), isFalse);
      expect(data['projects'], hasLength(2));
      expect(data['tasks'], hasLength(2));
    });

    test('undo protects newer link edits and space switches', () {
      final data = linkedData();
      final node = data['planning'][0] as Map<String, dynamic>;
      final first = setPlanningNodeProject(
        data,
        spaceId: 'ws',
        nodeId: 'goal',
        projectId: 'p-1',
      );
      final second = setPlanningNodeProject(
        data,
        spaceId: 'ws',
        nodeId: 'goal',
        projectId: 'p-2',
      );
      expect(undoPlanningChange(data, first), isFalse);
      expect(node['projectId'], 'p-2');
      expect(undoPlanningChange(data, second), isTrue);
      expect(node['projectId'], 'p-1');
      // Более новая правка этой же ссылки не откатывается старой отменой.
      final assignment = setPlanningNodeProject(
        data,
        spaceId: 'ws',
        nodeId: 'goal',
        projectId: 'p-2',
      );
      setPlanningNodeTask(data, spaceId: 'ws', nodeId: 'goal', taskId: 't-1');
      // Другая ссылка не мешает отмене проекта.
      expect(undoPlanningChange(data, assignment), isTrue);
      expect(node['projectId'], 'p-1');
      expect(node['taskId'], 't-1');
      // Смена пространства защищает отмену.
      final taskChange = setPlanningNodeTask(
        data,
        spaceId: 'ws',
        nodeId: 'goal',
        taskId: 't-2',
      );
      data['activeWs'] = 'other';
      expect(undoPlanningChange(data, taskChange), isFalse);
      expect(node['taskId'], 't-2');
      // В другом пространстве цель не может ссылаться на объекты из A.
      data['projects'] = <dynamic>[];
      data['tasks'] = <dynamic>[];
      expect(
        () => setPlanningNodeProject(
          data,
          spaceId: 'other',
          nodeId: 'goal',
          projectId: 'p-1',
        ),
        throwsStateError,
      );
      expect(node['projectId'], 'p-1');
    });
  });

  group('link status', () {
    test('reports available, archived, missing and empty links', () {
      final data = <String, dynamic>{
        'activeWs': 'ws',
        'planning': [_node('goal', title: 'Цель')],
        'projects': [
          {'id': 'p-live', 'title': 'Активный', 'archived': false},
          {'id': 'p-arch', 'title': 'Архивный', 'archived': true},
        ],
        'tasks': [
          {'id': 't-1', 'title': 'Дело'},
        ],
      };
      final node = data['planning'][0] as Map<String, dynamic>;
      expect(planningProjectLink(data, node), isNull);
      expect(planningTaskLink(data, node), isNull);
      node['projectId'] = '';
      node['taskId'] = null;
      expect(planningProjectLink(data, node), isNull);
      expect(planningTaskLink(data, node), isNull);

      node['projectId'] = 'p-live';
      node['taskId'] = 't-1';
      final live = planningProjectLink(data, node)!;
      expect(live.id, 'p-live');
      expect(live.available, isTrue);
      expect(live.archived, isFalse);
      final task = planningTaskLink(data, node)!;
      expect(task.id, 't-1');
      expect(task.available, isTrue);
      expect(task.archived, isFalse);

      // Архивный проект в HTML остаётся в списке выбора.
      node['projectId'] = 'p-arch';
      final archived = planningProjectLink(data, node)!;
      expect(archived.available, isTrue);
      expect(archived.archived, isTrue);

      // Удалённый объект: цель хранит исходный ID, связь недоступна.
      node['projectId'] = 'p-gone';
      node['taskId'] = 't-gone';
      final goneProject = planningProjectLink(data, node)!;
      expect(goneProject.id, 'p-gone');
      expect(goneProject.available, isFalse);
      expect(goneProject.archived, isFalse);
      final goneTask = planningTaskLink(data, node)!;
      expect(goneTask.id, 't-gone');
      expect(goneTask.available, isFalse);

      // Повреждённый список целей не скрывает ссылку.
      data['projects'] = 'broken';
      data['tasks'] = null;
      expect(planningProjectLink(data, node)!.available, isFalse);
      expect(planningTaskLink(data, node)!.available, isFalse);

      // Нестроковое сохранённое значение читается без изменений.
      node['taskId'] = 42;
      final odd = planningTaskLink(data, node)!;
      expect(odd.id, '42');
      expect(odd.available, isFalse);
      expect(node['taskId'], 42);
    });
  });

  group('coordinates', () {
    test('moves a node and clamps to prototype bounds', () {
      final data = _space(planning: [_node('goal')]);
      movePlanningNode(data, spaceId: 'ws', nodeId: 'goal', x: 55.5, y: 100);
      expect(data['planning'][0]['x'], 55.5);
      expect(data['planning'][0]['y'], 100);
      movePlanningNode(data, spaceId: 'ws', nodeId: 'goal', x: 2, y: 1);
      expect(data['planning'][0]['x'], 20);
      expect(data['planning'][0]['y'], 30);
    });

    test('rejects non-finite coordinates without changes', () {
      final data = _space(planning: [_node('goal')]);
      for (final (x, y) in [
        (double.nan, 10),
        (10, double.infinity),
        (double.negativeInfinity, 10),
      ]) {
        expect(
          () =>
              movePlanningNode(data, spaceId: 'ws', nodeId: 'goal', x: x, y: y),
          throwsArgumentError,
        );
      }
      expect(data['planning'][0].containsKey('x'), isFalse);
      expect(data['planning'][0].containsKey('y'), isFalse);
    });
  });

  group('delete', () {
    test('moves direct children to the parent and keeps order and fields', () {
      final data = _space(
        planning: [
          {..._node('root', title: 'Корень'), 'futureField': 'root'},
          _node('first', parent: 'root', title: 'Первый'),
          _node('mid', parent: 'root', title: 'Середина'),
          {
            ..._node('grand', parent: 'mid', title: 'Внук'),
            'x': 90,
            'y': 70,
            'result': 'Сохранить',
          },
          _node('last', parent: 'root', title: 'Последний'),
          _node('middle', parent: 'mid', title: 'Второй внук'),
        ],
      );
      deletePlanningNode(data, spaceId: 'ws', nodeId: 'mid');
      expect(data['planning'], [
        {
          'id': 'root',
          'parent': null,
          'title': 'Корень',
          'done': false,
          'futureField': 'root',
        },
        {'id': 'first', 'parent': 'root', 'title': 'Первый', 'done': false},
        {
          'id': 'grand',
          'parent': 'root',
          'title': 'Внук',
          'done': false,
          'x': 90,
          'y': 70,
          'result': 'Сохранить',
        },
        {'id': 'last', 'parent': 'root', 'title': 'Последний', 'done': false},
        {
          'id': 'middle',
          'parent': 'root',
          'title': 'Второй внук',
          'done': false,
        },
      ]);
      // Неизвестные поля внука сохраняются.
      expect(_find(data, 'grand'), {
        'id': 'grand',
        'parent': 'root',
        'title': 'Внук',
        'done': false,
        'x': 90,
        'y': 70,
        'result': 'Сохранить',
      });
    });

    test('deleting a root goal makes its children root goals', () {
      final data = _space(
        planning: [
          _node('root'),
          _node('a', parent: 'root'),
          _node('b', parent: 'root'),
          _node('a1', parent: 'a'),
        ],
      );
      deletePlanningNode(data, spaceId: 'ws', nodeId: 'root');
      expect(data['planning'].map((n) => [n['id'], n['parent']]), [
        ['a', null],
        ['b', null],
        ['a1', 'a'],
      ]);
    });

    test('does not propagate missing or cyclic parents', () {
      final data = _space(
        planning: [
          _node('orphan', parent: 'missing'),
          _node('child', parent: 'orphan'),
          _node('a', parent: 'b'),
          _node('a-child', parent: 'a'),
          _node('b', parent: 'a'),
          _node('self', parent: 'self'),
          _node('self-child', parent: 'self'),
        ],
      );
      deletePlanningNode(data, spaceId: 'ws', nodeId: 'orphan');
      expect(_find(data, 'child')['parent'], isNull);
      deletePlanningNode(data, spaceId: 'ws', nodeId: 'a');
      expect(_find(data, 'a-child')['parent'], isNull);
      expect(_find(data, 'b')['parent'], isNull);
      deletePlanningNode(data, spaceId: 'ws', nodeId: 'self');
      expect(_find(data, 'self-child')['parent'], isNull);
    });

    test('refuses duplicate ID and preserves unknown fields of others', () {
      final data = _space(
        planning: [
          _node('dup'),
          _node('dup'),
          {
            ..._node('other'),
            'futureField': [1, 2],
          },
        ],
      );
      expect(
        () => deletePlanningNode(data, spaceId: 'ws', nodeId: 'dup'),
        throwsStateError,
      );
      expect(data['planning'].length, 3);
      expect(data['planning'][2]['futureField'], [1, 2]);
    });
  });

  group('undo', () {
    test('update undo restores only its field and removes added keys', () {
      final data = _space(planning: [_node('goal', title: 'До')]);
      final rollback = runPlanningChange(
        data,
        (d) => setPlanningNodeDue(
          d,
          spaceId: 'ws',
          nodeId: 'goal',
          due: '2027-01-02',
        ),
      );
      expect(data['planning'][0]['due'], '2027-01-02');
      expect(rollback(), isTrue);
      expect(data['planning'][0].containsKey('due'), isFalse);
      expect(rollback(), isFalse);

      final rename = renamePlanningNode(
        data,
        spaceId: 'ws',
        nodeId: 'goal',
        title: 'После',
      );
      setPlanningNodeDone(data, spaceId: 'ws', nodeId: 'goal', done: true);
      // Более новая правка другого поля не мешает отменить название.
      expect(undoPlanningChange(data, rename), isTrue);
      expect(data['planning'][0]['title'], 'До');
      expect(data['planning'][0]['done'], isTrue);
      // Повторная отмена уже ничего не меняет.
      expect(undoPlanningChange(data, rename), isFalse);
    });

    test('update undo refuses when a newer edit changed the same field', () {
      final data = _space(planning: [_node('goal', title: 'До')]);
      final change = renamePlanningNode(
        data,
        spaceId: 'ws',
        nodeId: 'goal',
        title: 'Первая',
      );
      renamePlanningNode(data, spaceId: 'ws', nodeId: 'goal', title: 'Вторая');
      expect(undoPlanningChange(data, change), isFalse);
      expect(data['planning'][0]['title'], 'Вторая');
    });

    test('create undo removes the node unless it was edited later', () {
      final data = _space(planning: []);
      final change = createPlanningNode(data, spaceId: 'ws', id: 'goal');
      expect(undoPlanningChange(data, change), isTrue);
      expect(data['planning'], isEmpty);

      final edited = createPlanningNode(data, spaceId: 'ws', id: 'goal');
      renamePlanningNode(data, spaceId: 'ws', nodeId: 'goal', title: 'Моя');
      // Более новая правка защищена: создание не отменяется.
      expect(undoPlanningChange(data, edited), isFalse);
      expect(data['planning'].length, 1);
      expect(data['planning'][0]['title'], 'Моя');
    });

    test('move undo restores previous or absent coordinates', () {
      final data = _space(planning: [_node('goal')]);
      final change = movePlanningNode(
        data,
        spaceId: 'ws',
        nodeId: 'goal',
        x: 100,
        y: 200,
      );
      expect(data['planning'][0]['x'], 100);
      expect(undoPlanningChange(data, change), isTrue);
      expect(data['planning'][0].containsKey('x'), isFalse);
      expect(data['planning'][0].containsKey('y'), isFalse);
    });

    test('delete undo restores order, node and child parents', () {
      final data = _space(
        planning: [
          _node('root'),
          {
            ..._node('mid', parent: 'root', title: 'Узел'),
            'x': 12,
            'futureField': 7,
          },
          _node('a', parent: 'mid'),
          _node('b', parent: 'root'),
          _node('c', parent: 'mid'),
        ],
      );
      final change = deletePlanningNode(data, spaceId: 'ws', nodeId: 'mid');
      expect(data['planning'].map((n) => n['id']), ['root', 'a', 'b', 'c']);
      expect(undoPlanningChange(data, change), isTrue);
      expect(data['planning'].map((n) => n['id']), [
        'root',
        'mid',
        'a',
        'b',
        'c',
      ]);
      expect(_find(data, 'mid'), {
        'id': 'mid',
        'parent': 'root',
        'title': 'Узел',
        'done': false,
        'x': 12,
        'futureField': 7,
      });
      expect(_find(data, 'a')['parent'], 'mid');
      expect(_find(data, 'c')['parent'], 'mid');
      expect(_find(data, 'b')['parent'], 'root');
    });

    test('delete undo refuses when a child or the ID was edited later', () {
      final data = _space(
        planning: [
          _node('root'),
          _node('other'),
          _node('mid', parent: 'root'),
          _node('a', parent: 'mid'),
        ],
      );
      final change = deletePlanningNode(data, spaceId: 'ws', nodeId: 'mid');
      expect(_find(data, 'a')['parent'], 'root');
      // Потомок переподчинен позже.
      _find(data, 'a')['parent'] = 'other';
      expect(undoPlanningChange(data, change), isFalse);
      expect(data['planning'].map((n) => n['id']), ['root', 'other', 'a']);
      expect(data['planning'].length, 3);

      // Узел с тем же ID создан заново.
      final second = _space(planning: [_node('mid')]);
      final created = deletePlanningNode(second, spaceId: 'ws', nodeId: 'mid');
      createPlanningNode(second, spaceId: 'ws', id: 'mid', title: 'Новый');
      expect(undoPlanningChange(second, created), isFalse);
      expect(second['planning'].length, 1);
      expect(second['planning'][0]['title'], 'Новый');
    });

    test('undo is refused in another active space', () {
      final data = _space(planning: [_node('goal', title: 'До')]);
      final change = renamePlanningNode(
        data,
        spaceId: 'ws',
        nodeId: 'goal',
        title: 'После',
      );
      data['activeWs'] = 'other';
      expect(change.isCurrent(data), isFalse);
      expect(undoPlanningChange(data, change), isFalse);
      expect(data['planning'][0]['title'], 'После');
    });
  });

  group('corrupted input', () {
    test(
      'reads damaged and missing lists as empty without deleting raw data',
      () {
        expect(planningNodes({'activeWs': 'ws'}), isEmpty);
        expect(planningNodes(_space(planning: 'broken')), isEmpty);
        final data = _space(
          planning: [_node('goal'), 'garbage', null, _node('next')],
        );
        expect(planningNodes(data).map((n) => n['id']), ['goal', 'next']);
        // Сырой список не очищается от повреждённых записей.
        expect(
          renamePlanningNode(
            data,
            spaceId: 'ws',
            nodeId: 'goal',
            title: 'X',
          ).kind,
          PlanningChangeKind.update,
        );
        expect((data['planning'] as List).length, 4);
        expect(data['planning'][1], 'garbage');
        expect(data['planning'][2], isNull);
      },
    );

    test('deep tree operations do not recurse or lose nodes', () {
      const depth = 10000;
      final list = <dynamic>[];
      for (var i = 0; i < depth; i++) {
        list.add(_node('n$i', parent: i == 0 ? null : 'n${i - 1}'));
      }
      final data = _space(planning: list);
      renamePlanningNode(
        data,
        spaceId: 'ws',
        nodeId: 'n${depth - 1}',
        title: 'Глубокий',
      );
      expect(data['planning'][depth - 1]['title'], 'Глубокий');
      // Удаление середины цепи переносит единственного потомка к родителю.
      final change = deletePlanningNode(data, spaceId: 'ws', nodeId: 'n5000');
      expect((data['planning'] as List).length, depth - 1);
      expect(_find(data, 'n5001')['parent'], 'n4999');
      expect(_find(data, 'n4999')['parent'], 'n4998');
      expect(undoPlanningChange(data, change), isTrue);
      expect((data['planning'] as List).length, depth);
      expect(_find(data, 'n5001')['parent'], 'n5000');
      // Удаление корня делает второго узла корнем.
      deletePlanningNode(data, spaceId: 'ws', nodeId: 'n0');
      expect(_find(data, 'n1')['parent'], isNull);
      expect((data['planning'] as List).length, depth - 1);
    });

    test('unlinked goals keep their link fields as they are', () {
      final data = _space(
        planning: [
          {..._node('goal'), 'projectId': 'p-1', 'taskId': 't-1'},
        ],
      );
      renamePlanningNode(data, spaceId: 'ws', nodeId: 'goal', title: 'Новое');
      setPlanningNodeDone(data, spaceId: 'ws', nodeId: 'goal', done: true);
      expect(data['planning'][0]['projectId'], 'p-1');
      expect(data['planning'][0]['taskId'], 't-1');
      expect(data['projects'], isNull);
      expect(data['tasks'], isNull);
    });
  });
}

Map<String, dynamic> _find(JsonObject data, String id) =>
    (data['planning'] as List).cast<Map<String, dynamic>>().singleWhere(
      (n) => n['id'] == id,
    );
