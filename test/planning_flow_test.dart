import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:vector/core/save_change.dart';
import 'package:vector/data/workspace_store.dart';
import 'package:vector/domain/planning_timeline.dart';
import 'package:vector/features/projects/remove_project.dart';
import 'package:vector/domain/planning_tree.dart';

void main() {
  late Directory directory;
  setUp(
    () async =>
        directory = await Directory.systemTemp.createTemp('vector-planning-'),
  );
  tearDown(() => directory.delete(recursive: true));

  test(
    'planning scenario end to end through store, save and rollback',
    () async {
      var store = await WorkspaceStore.open(directory);
      final a = store.document.data['activeWs'] as String;
      var data = store.document.data;
      File workspaceFile() =>
          File.fromUri(directory.uri.resolve('workspace.json'));
      Map<String, dynamic> disk() =>
          jsonDecode(workspaceFile().readAsStringSync())
              as Map<String, dynamic>;

      // Создание цели и действия через доменные операции и сохранение.
      createPlanningNode(data, spaceId: a, id: 'goal', title: 'Запуск Вектора');
      createPlanningNode(
        data,
        spaceId: a,
        id: 'step',
        parentId: 'goal',
        title: 'Проверить редактор',
      );
      await store.save();
      expect(planningNodes(data).map((n) => n['id']), ['goal', 'step']);

      // Изменение полей, координат и срока через drag хронологии.
      renamePlanningNode(data, spaceId: a, nodeId: 'goal', title: 'Запуск 1.0');
      setPlanningNodeResult(
        data,
        spaceId: a,
        nodeId: 'goal',
        result: 'Собрана Windows-версия',
      );
      final goal = planningNodes(data).firstWhere((n) => n['id'] == 'goal');
      goal['projectId'] = 'p-1';
      goal['taskId'] = 't-1';
      goal['futureField'] = {'kept': true};
      movePlanningNode(data, spaceId: a, nodeId: 'step', x: 55, y: 100);
      final today = planDay('2026-12-27')!;
      final layout = planTimelineLayout(
        planningNodes(data),
        unit: 'week',
        today: today,
      );
      final undatedX = layout.positions['step']!.x;
      final targetX = layout.todayX + 2 * layout.px;
      final drag = planTimelineDragTarget(
        layout: layout,
        startLeft: undatedX,
        deltaX: targetX - undatedX,
        undated: true,
      );
      expect(drag.day, today + 2);
      expect(drag.x, targetX);
      setPlanningNodeDue(
        data,
        spaceId: a,
        nodeId: 'step',
        due: planISO(drag.day!),
      );
      setPlanningNodeDone(data, spaceId: a, nodeId: 'step', done: true);
      await store.save();
      final step = planningNodes(data).firstWhere((n) => n['id'] == 'step');
      expect(step['x'], 55);
      expect(step['y'], 100);
      expect(step['due'], '2026-12-29');
      expect(step['done'], isTrue);

      // Ошибка записи откатывает только отменённое действие.
      final savedBeforeFailure = workspaceFile().readAsStringSync();
      final obstruction = Directory(
        File.fromUri(directory.uri.resolve('workspace.json.tmp')).path,
      );
      await obstruction.create();
      final failedCreate = runPlanningChange(
        data,
        (d) => createPlanningNode(
          d,
          spaceId: a,
          id: 'canceled',
          parentId: 'goal',
          title: 'Отменённое действие',
        ),
      );
      final error = await saveOrRollback(store, () => failedCreate());
      expect(error, isA<FileSystemException>());
      expect(planningNodes(data).map((n) => n['id']), ['goal', 'step']);
      expect(workspaceFile().readAsStringSync(), savedBeforeFailure);

      // Ошибка записи при переименовании откатывает переименование.
      final failedRename = runPlanningChange(
        data,
        (d) => renamePlanningNode(
          d,
          spaceId: a,
          nodeId: 'goal',
          title: 'Запуск 2.0',
        ),
      );
      expect(
        await saveOrRollback(store, () => failedRename()),
        isA<FileSystemException>(),
      );
      expect(goal['title'], 'Запуск 1.0');
      expect(workspaceFile().readAsStringSync(), savedBeforeFailure);

      // Повторная попытка после устранения ошибки сохраняет новую правку и не
      // возвращает отменённые.
      await obstruction.delete();
      final retry = runPlanningChange(
        data,
        (d) => renamePlanningNode(
          d,
          spaceId: a,
          nodeId: 'goal',
          title: 'Запуск 2.0 — готово',
        ),
      );
      expect(await saveOrRollback(store, () => retry()), isNull);
      final afterRetry = disk();
      expect((afterRetry['planning'] as List).map((n) => n['id']), [
        'goal',
        'step',
      ]);
      expect(afterRetry['planning'][0]['title'], 'Запуск 2.0 — готово');

      // Смена пространства: в B свой пустой план, затем своя цель.
      await store.selectSpace('space-b', createName: 'Пространство B');
      data = store.document.data;
      expect(planningNodes(data), isEmpty);
      final goalB = _planNode('goal-b', title: 'Цель B');
      (data['planning'] as List).add(goalB);
      await store.save();
      await store.selectSpace(a);
      data = store.document.data;
      expect(planningNodes(data).map((n) => n['id']), ['goal', 'step']);
      expect(planningNodes(data)[0]['title'], 'Запуск 2.0 — готово');
      expect(planningNodes(data)[0]['result'], 'Собрана Windows-версия');
      expect(planningNodes(data)[0]['projectId'], 'p-1');
      expect(planningNodes(data)[0]['taskId'], 't-1');
      expect(planningNodes(data)[0]['futureField'], {'kept': true});

      // Экспорт, импорт в чистый каталог, отмена, повторный импорт, перезапуск.
      final external = await Directory.systemTemp.createTemp('vector-flow-');
      addTearDown(() => external.delete(recursive: true));
      final backup = File.fromUri(external.uri.resolve('backup.json'));
      await store.exportFile(backup);
      final raw = await backup.readAsString();
      await store.close();

      final clean = await Directory.systemTemp.createTemp('vector-flow-clean-');
      addTearDown(() => clean.delete(recursive: true));
      var restored = await WorkspaceStore.open(clean);
      final emptyActive = restored.document.data['activeWs'];
      await restored.importFile(backup);
      expect(restored.document.data['activeWs'], a);
      expect(planningNodes(restored.document.data).map((n) => n['id']), [
        'goal',
        'step',
      ]);
      await restored.importFile(backup);
      expect(await backup.readAsString(), raw);
      await restored.undo();
      expect(restored.document.data['activeWs'], emptyActive);
      expect(planningNodes(restored.document.data), isEmpty);
      await restored.importFile(backup);
      await restored.close();

      restored = await WorkspaceStore.open(clean);
      addTearDown(restored.close);
      expect(planningNodes(restored.document.data).map((n) => n['id']), [
        'goal',
        'step',
      ]);
      expect(planningNodes(restored.document.data)[0]['futureField'], {
        'kept': true,
      });
      await restored.selectSpace('space-b');
      expect(planningNodes(restored.document.data), [goalB]);
      await restored.selectSpace(a);
      final diskAfterImport = jsonDecode(
        await File.fromUri(clean.uri.resolve('workspace.json')).readAsString(),
      ) as Map<String, dynamic>;
      expect(diskAfterImport['planning'], restored.document.data['planning']);
    },
  );

  test(
    'project and task links persist, stay independent and survive restart',
    () async {
      var store = await WorkspaceStore.open(directory);
      final a = store.document.data['activeWs'] as String;
      var data = store.document.data;
      File workspaceFile() =>
          File.fromUri(directory.uri.resolve('workspace.json'));
      (data['projects'] as List).addAll([
        {'id': 'p-a1', 'title': 'Проект A1'},
        {'id': 'p-a2', 'title': 'Проект A2'},
      ]);
      (data['tasks'] as List).add({
        'id': 't-a',
        'title': 'Задача A',
        'projectId': 'p-a2',
      });
      createPlanningNode(data, spaceId: a, id: 'goal', title: 'Цель');
      setPlanningNodeProject(
        data,
        spaceId: a,
        nodeId: 'goal',
        projectId: 'p-a1',
      );
      final node = planningNodes(data).single;
      expect(node.containsKey('taskId'), isFalse);
      // Выбор задачи не меняет проект, даже если задача из другого проекта.
      setPlanningNodeTask(data, spaceId: a, nodeId: 'goal', taskId: 't-a');
      expect(node['projectId'], 'p-a1');
      expect(node['taskId'], 't-a');
      // Повторное назначение.
      setPlanningNodeProject(
        data,
        spaceId: a,
        nodeId: 'goal',
        projectId: 'p-a1',
      );
      expect(node['projectId'], 'p-a1');
      // Отсутствующие ID отклоняются без изменений.
      expect(
        () => setPlanningNodeProject(
          data,
          spaceId: a,
          nodeId: 'goal',
          projectId: 'missing',
        ),
        throwsStateError,
      );
      expect(
        () => setPlanningNodeTask(
          data,
          spaceId: a,
          nodeId: 'goal',
          taskId: 'missing',
        ),
        throwsStateError,
      );
      expect(node['projectId'], 'p-a1');
      expect(node['taskId'], 't-a');
      await store.save();

      // Ошибка записи откатывает только смену проекта, затем повтор удаётся.
      final saved = workspaceFile().readAsStringSync();
      final obstruction = Directory(
        File.fromUri(directory.uri.resolve('workspace.json.tmp')).path,
      );
      await obstruction.create();
      final failed = runPlanningChange(
        data,
        (d) => setPlanningNodeProject(
          d,
          spaceId: a,
          nodeId: 'goal',
          projectId: 'p-a2',
        ),
      );
      expect(
        await saveOrRollback(store, () => failed()),
        isA<FileSystemException>(),
      );
      expect(node['projectId'], 'p-a1');
      expect(node['taskId'], 't-a');
      expect(workspaceFile().readAsStringSync(), saved);
      await obstruction.delete();
      final retry = runPlanningChange(
        data,
        (d) => setPlanningNodeProject(
          d,
          spaceId: a,
          nodeId: 'goal',
          projectId: 'p-a2',
        ),
      );
      expect(await saveOrRollback(store, () => retry()), isNull);
      expect(node['projectId'], 'p-a2');

      // Смена пространства: в B свои связи, ссылки A недоступны.
      await store.selectSpace('space-b', createName: 'Пространство B');
      data = store.document.data;
      (data['projects'] as List).add({'id': 'p-b', 'title': 'Проект B'});
      (data['tasks'] as List).add({'id': 't-b', 'title': 'Задача B'});
      createPlanningNode(
        data,
        spaceId: 'space-b',
        id: 'goal-b',
        title: 'Цель B',
      );
      expect(
        () => setPlanningNodeProject(
          data,
          spaceId: 'space-b',
          nodeId: 'goal-b',
          projectId: 'p-a1',
        ),
        throwsStateError,
      );
      setPlanningNodeProject(
        data,
        spaceId: 'space-b',
        nodeId: 'goal-b',
        projectId: 'p-b',
      );
      setPlanningNodeTask(
        data,
        spaceId: 'space-b',
        nodeId: 'goal-b',
        taskId: 't-b',
      );
      await store.save();
      await store.selectSpace(a);
      data = store.document.data;
      expect(planningNodes(data).single['projectId'], 'p-a2');
      expect(planningNodes(data).single['taskId'], 't-a');
      await store.save();
      await store.close();

      // Перезапуск.
      store = await WorkspaceStore.open(directory);
      expect(planningNodes(store.document.data).single['projectId'], 'p-a2');
      expect(planningNodes(store.document.data).single['taskId'], 't-a');
      await store.selectSpace('space-b');
      expect(planningNodes(store.document.data).single['projectId'], 'p-b');
      expect(planningNodes(store.document.data).single['taskId'], 't-b');

      // Снятие связи и экспорт/импорт.
      final b = store.document.data['activeWs'] as String;
      setPlanningNodeTask(
        store.document.data,
        spaceId: b,
        nodeId: 'goal-b',
        taskId: null,
      );
      expect(
        planningNodes(store.document.data).single.containsKey('taskId'),
        isFalse,
      );
      expect(planningNodes(store.document.data).single['projectId'], 'p-b');
      await store.save();
      final external = await Directory.systemTemp.createTemp('vector-links-');
      addTearDown(() => external.delete(recursive: true));
      final backup = File.fromUri(external.uri.resolve('links.json'));
      await store.exportFile(backup);
      final raw = await backup.readAsString();
      await store.close();

      final clean = await Directory.systemTemp.createTemp(
        'vector-links-clean-',
      );
      addTearDown(() => clean.delete(recursive: true));
      final restored = await WorkspaceStore.open(clean);
      addTearDown(restored.close);
      await restored.importFile(backup);
      expect(await backup.readAsString(), raw);
      final restoredNode = planningNodes(restored.document.data).single;
      expect(restoredNode['projectId'], 'p-b');
      expect(restoredNode.containsKey('taskId'), isFalse);
      await restored.selectSpace(a);
      final restoredA = planningNodes(restored.document.data).single;
      expect(restoredA['projectId'], 'p-a2');
      expect(restoredA['taskId'], 't-a');
    },
  );

  test(
    'deleting and archiving linked objects keeps the goal and link ID',
    () async {
      var store = await WorkspaceStore.open(directory);
      addTearDown(() => store.close());
      var data = store.document.data;
      final ws = data['activeWs'] as String;
      (data['projects'] as List).addAll(<Map<String, dynamic>>[
        {'id': 'p-del', 'title': 'Удаляемый проект'},
        {'id': 'p-arch', 'title': 'Архивируемый проект'},
        {'id': 'p-keep', 'title': 'Проект для личной задачи'},
      ]);
      (data['tasks'] as List).addAll(<Map<String, dynamic>>[
        {'id': 't-in-project', 'title': 'Задача проекта', 'projectId': 'p-del'},
        {'id': 't-only', 'title': 'Личная задача'},
      ]);
      createPlanningNode(
        data,
        spaceId: ws,
        id: 'goal-del',
        title: 'Цель удаляемого проекта',
      );
      setPlanningNodeProject(
        data,
        spaceId: ws,
        nodeId: 'goal-del',
        projectId: 'p-del',
      );
      setPlanningNodeTask(
        data,
        spaceId: ws,
        nodeId: 'goal-del',
        taskId: 't-in-project',
      );
      createPlanningNode(
        data,
        spaceId: ws,
        id: 'goal-task',
        title: 'Цель личной задачи',
      );
      setPlanningNodeProject(
        data,
        spaceId: ws,
        nodeId: 'goal-task',
        projectId: 'p-keep',
      );
      setPlanningNodeTask(
        data,
        spaceId: ws,
        nodeId: 'goal-task',
        taskId: 't-only',
      );
      createPlanningNode(
        data,
        spaceId: ws,
        id: 'goal-arch',
        title: 'Цель архива',
      );
      setPlanningNodeProject(
        data,
        spaceId: ws,
        nodeId: 'goal-arch',
        projectId: 'p-arch',
      );
      await store.save();

      Map<String, dynamic> node(String id) =>
          planningNodes(data).firstWhere((n) => n['id'] == id);
      final goalDelBefore = Map<String, dynamic>.of(node('goal-del'));
      final goalTaskBefore = Map<String, dynamic>.of(node('goal-task'));
      final goalArchBefore = Map<String, dynamic>.of(node('goal-arch'));

      // Удаление проекта (removeProject): проект, его задачи и чат удалены,
      // цель и исходные ID связей сохранены, как в HTML.
      final firstProject = (data['projects'] as List).firstWhere(
        (p) => p['id'] == 'p-del',
      ) as Map<String, dynamic>;
      final undoDelete = removeProject(store.document, firstProject);
      await store.save();
      expect(node('goal-del'), goalDelBefore);
      expect(planningProjectLink(data, node('goal-del'))!.available, isFalse);
      expect(planningTaskLink(data, node('goal-del'))!.available, isFalse);
      expect(planningProjectLink(data, node('goal-del'))!.id, 'p-del');
      expect(planningTaskLink(data, node('goal-del'))!.id, 't-in-project');
      // Остальные связи не затронуты.
      expect(node('goal-task'), goalTaskBefore);
      expect(planningTaskLink(data, node('goal-task'))!.available, isTrue);

      // Отмена удаления возвращает объекты с теми же ID: связи снова доступны.
      undoDelete();
      await store.save();
      expect(node('goal-del'), goalDelBefore);
      expect(planningProjectLink(data, node('goal-del'))!.available, isTrue);
      expect(planningTaskLink(data, node('goal-del'))!.available, isTrue);

      // Архивирование и восстановление проекта не меняют цель и связь.
      final archProject = (data['projects'] as List).firstWhere(
        (p) => p['id'] == 'p-arch',
      ) as Map<String, dynamic>;
      archProject['archived'] = true;
      await store.save();
      expect(node('goal-arch'), goalArchBefore);
      final archived = planningProjectLink(data, node('goal-arch'))!;
      expect(archived.available, isTrue);
      expect(archived.archived, isTrue);
      archProject['archived'] = false;
      await store.save();
      expect(node('goal-arch'), goalArchBefore);
      expect(planningProjectLink(data, node('goal-arch'))!.archived, isFalse);

      // Удаление задачи (tasks.remove, как в списке/доске) и отмена.
      final tasks = data['tasks'] as List;
      final task =
          tasks.firstWhere((t) => t['id'] == 't-only') as Map<String, dynamic>;
      final taskIndex = tasks.indexOf(task);
      tasks.remove(task);
      await store.save();
      expect(node('goal-task'), goalTaskBefore);
      expect(planningTaskLink(data, node('goal-task'))!.available, isFalse);
      expect(planningProjectLink(data, node('goal-task'))!.available, isTrue);
      tasks.insert(taskIndex, task);
      await store.save();
      expect(node('goal-task'), goalTaskBefore);
      expect(planningTaskLink(data, node('goal-task'))!.available, isTrue);

      // Цели можно править при недоступной связи; удаление сохраняется после
      // перезапуска вместе с исходными ID.
      final secondProject = (data['projects'] as List).firstWhere(
        (p) => p['id'] == 'p-del',
      ) as Map<String, dynamic>;
      removeProject(store.document, secondProject);
      await store.save();
      await store.close();
      store = await WorkspaceStore.open(directory);
      data = store.document.data;
      expect(node('goal-del'), goalDelBefore);
      expect(planningProjectLink(data, node('goal-del'))!.available, isFalse);
      expect(planningTaskLink(data, node('goal-del'))!.available, isFalse);
      renamePlanningNode(
        data,
        spaceId: ws,
        nodeId: 'goal-del',
        title: 'Цель после удаления',
      );
      await store.save();
      expect(node('goal-del')['title'], 'Цель после удаления');
      expect(node('goal-del')['projectId'], 'p-del');
      expect(node('goal-del')['taskId'], 't-in-project');
      // Снятие устаревшей связи работает и не трогает вторую.
      setPlanningNodeTask(data, spaceId: ws, nodeId: 'goal-del', taskId: null);
      await store.save();
      expect(node('goal-del').containsKey('taskId'), isFalse);
      expect(node('goal-del')['projectId'], 'p-del');
    },
  );
}

Map<String, dynamic> _planNode(String id, {required String title}) => {
  'id': id,
  'parent': null,
  'title': title,
  'done': false,
};
