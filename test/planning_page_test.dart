import 'dart:io';

import 'package:flutter/gestures.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:vector/data/vector_document.dart';
import 'package:vector/data/workspace_store.dart';
import 'package:vector/domain/planning_timeline.dart';
import 'package:vector/domain/planning_tree.dart';
import 'package:vector/features/planning/planning_page.dart';
import 'package:vector/core/updates/updates.dart' show vectorSaveBeforeUpdate;
import 'package:vector/main.dart';

// Keep input and focus tests deterministic. The disk path and restarts are
// covered separately in planning_flow_test.dart.
class _Store extends Fake implements WorkspaceStore {
  @override
  VectorDocument document = VectorDocument.decode('{"projects":[],"tasks":[]}');
  bool fail = false;
  int writes = 0;
  String saved = '';

  @override
  Future<void> save() async {
    writes++;
    if (fail) throw StateError('disk');
    saved = document.encode();
  }
}

void main() {
  late _Store store;
  late JsonObject data;
  setUp(() {
    store = _Store();
    data = store.document.data;
  });
  Finder card(String id) => find.byKey(ValueKey('plan-node-$id'));
  Future<void> open(WidgetTester t, {Size size = const Size(1280, 850)}) async {
    t.view.physicalSize = size;
    t.view.devicePixelRatio = 1;
    addTearDown(t.view.resetPhysicalSize);
    addTearDown(t.view.resetDevicePixelRatio);
    await t.pumpWidget(
      MaterialApp(
        home: Scaffold(body: PlanningPage(store: store)),
      ),
    );
    await t.pumpAndSettle();
  }

  Future<void> tap(WidgetTester t, Finder target) async {
    await t.tap(target);
    await t.pumpAndSettle();
  }

  testWidgets('shell saves the active plan before update and reopens it', (
    t,
  ) async {
    t.view.physicalSize = const Size(1440, 900);
    t.view.devicePixelRatio = 1;
    addTearDown(t.view.resetPhysicalSize);
    addTearDown(t.view.resetDevicePixelRatio);
    final directory = (await t.runAsync(
      () => Directory.systemTemp.createTemp('vector-plan-ui-'),
    ))!;
    final disk = (await t.runAsync(() => openVectorWorkspace(directory)))!;
    addTearDown(() async {
      vectorSaveBeforeUpdate = null;
      await disk.close();
      await directory.delete(recursive: true);
    });
    disk.document.data['planning'] = [
      {'id': 'g', 'title': 'Черновик'},
    ];
    await t.pumpWidget(MyApp(store: disk, enableAutomaticUpdates: false));
    await t.pumpAndSettle();
    await tap(t, find.byTooltip('Глобальное планирование'));
    await tap(t, card('g'));
    await t.enterText(find.byKey(const ValueKey('plan-title')), 'План выпуска');
    await t.runAsync(() => vectorSaveBeforeUpdate!());
    await t.pumpWidget(const SizedBox());
    await t.runAsync(() async {
      await disk.close();
      final restored = await WorkspaceStore.open(directory);
      try {
        expect(
          planningNodes(restored.document.data).single['title'],
          'План выпуска',
        );
      } finally {
        await restored.close();
      }
    });
  });

  testWidgets('date picker, clear, wheel zoom and add from a card', (t) async {
    final goal = <String, dynamic>{'id': 'g', 'title': 'План'};
    data['planning'] = <dynamic>[goal];
    await open(t);
    await tap(t, card('g'));
    await tap(t, find.text('Без срока'));
    await tap(t, find.text('Выбрать'));
    expect(goal['due'], planISO(planToday(DateTime.now())));
    await tap(t, find.byTooltip('Снять срок'));
    expect(goal['due'], '');
    await t.sendKeyDownEvent(LogicalKeyboardKey.altLeft);
    await t.sendEventToBinding(
      PointerScrollEvent(
        position: t.getCenter(card('g')),
        scrollDelta: const Offset(0, -80),
      ),
    );
    await t.sendKeyUpEvent(LogicalKeyboardKey.altLeft);
    await t.pumpAndSettle();
    expect(find.text('110%'), findsOneWidget);
    await tap(t, find.byTooltip('Добавить ветвь'));
    expect(planningNodes(data).last['parent'], 'g');
  });

  testWidgets('empty state, editing, scoped shortcuts and branch promotion', (
    t,
  ) async {
    await open(t);
    await tap(t, find.text('Создать цель'));
    final title = find.byKey(const ValueKey('plan-title'));
    final goal = planningNodes(data).single;
    expect(t.widget<TextField>(title).focusNode!.hasFocus, isTrue);
    await t.enterText(title, 'Запуск Вектора');
    await t.sendKeyEvent(LogicalKeyboardKey.delete);
    expect(planningNodes(data), hasLength(1));
    await tap(t, card(goal['id']));
    expect(goal['title'], 'Запуск Вектора');
    await t.sendKeyEvent(LogicalKeyboardKey.tab);
    await t.pumpAndSettle();
    final branch = planningNodes(data).last;
    expect(branch['parent'], goal['id']);
    await tap(t, card(branch['id']));
    await t.sendKeyEvent(LogicalKeyboardKey.enter);
    await t.pumpAndSettle();
    expect(planningNodes(data), hasLength(3));
    expect(planningNodes(data).last['parent'], goal['id']);
    await tap(t, card(goal['id']));
    await t.sendKeyEvent(LogicalKeyboardKey.f2);
    await t.pumpAndSettle();
    expect(t.widget<TextField>(title).focusNode!.hasFocus, isTrue);
    await tap(t, card(goal['id']));
    await t.sendKeyEvent(LogicalKeyboardKey.delete);
    await t.pumpAndSettle();
    await tap(t, find.text('Отмена'));
    expect(planningNodes(data), hasLength(3));
    await tap(t, find.text('Удалить'));
    await tap(
      t,
      find.descendant(
        of: find.byType(AlertDialog),
        matching: find.text('Удалить'),
      ),
    );
    expect(planningNodes(data), hasLength(2));
    expect(planningNodes(data).every((n) => n['parent'] == null), isTrue);
  });

  testWidgets(
    'drag map, reset, change timeline date and keep map coordinates',
    (t) async {
      final today = planToday(DateTime.now());
      final goal = <String, dynamic>{
        'id': 'g',
        'title': 'Запуск',
        'due': planISO(today),
      };
      data['planning'] = [
        goal,
        {'id': 'b', 'title': 'Черновик'},
      ];
      await open(t);
      await t.drag(card('g'), const Offset(100, 50));
      await t.pumpAndSettle();
      expect(goal['x'], closeTo(140, .1));
      expect(goal['y'], closeTo(110, .1));
      expect(store.writes, 1);
      await tap(t, find.text('Хронология'));
      await tap(t, find.text('Месяцы'));
      await tap(t, find.text('Дни'));
      await tap(t, find.text('Недели'));
      await tap(t, find.text('Сегодня').first);
      await t.drag(card('g'), const Offset(38, 0));
      await t.pumpAndSettle();
      expect(goal['due'], planISO(today + 1));
      expect(goal['x'], 140);
      await tap(t, find.text('Без срока').first);
      expect(card('b'), findsOneWidget);
      await tap(t, find.text('Карта'));
      await tap(t, find.byTooltip('Увеличить'));
      expect(find.text('110%'), findsOneWidget);
      await tap(t, find.text('Авторасстановка'));
      expect(goal.containsKey('x'), isFalse);
      expect(goal.containsKey('y'), isFalse);
      expect(goal['due'], planISO(today + 1));
    },
  );

  testWidgets('edit and clear independent links, failed save rolls back', (
    t,
  ) async {
    final goal = <String, dynamic>{
      'id': 'g',
      'title': 'План',
      'taskId': 'lost',
      'done': false,
    };
    data['planning'] = [goal];
    data['projects'] = [
      {'id': 'p', 'title': 'Вектор'},
    ];
    data['tasks'] = [
      {'id': 't', 'title': 'Релиз'},
    ];
    await open(t);
    await tap(t, card('g'));
    await tap(t, find.text('Недоступно · lost'));
    await tap(t, find.text('Релиз'));
    expect(goal['taskId'], 't');
    expect(goal['projectId'], isNull);
    await tap(t, find.text('Нет'));
    await tap(t, find.text('Вектор'));
    expect(goal['projectId'], 'p');
    await tap(t, find.text('Релиз'));
    await tap(
      t,
      find.descendant(
        of: find.byType(Dialog),
        matching: find.text('Снять связь'),
      ),
    );
    expect(goal['taskId'], isNull);
    expect(goal['projectId'], 'p');
    await t.enterText(
      find.byKey(const ValueKey('plan-result')),
      'Готова сборка',
    );
    await t.pump(const Duration(milliseconds: 400));
    expect(store.saved, contains('Готова сборка'));
    store.fail = true;
    await tap(t, find.byType(Checkbox));
    expect(goal['done'], false);
    expect(find.textContaining('Не удалось сохранить план'), findsOneWidget);
  });

  testWidgets(
    'leaving commits the last draft and a narrow view culls distant nodes',
    (t) async {
      data['planning'] = [
        for (int i = 0; i < 1000; i++) {'id': 'item$i', 'title': 'Цель $i'},
      ];
      await open(t, size: const Size(640, 620));
      expect(card('item999'), findsNothing);
      await tap(t, card('item0'));
      await t.enterText(find.byKey(const ValueKey('plan-title')), 'Изменено');
      await t.pumpWidget(const SizedBox());
      await t.pump();
      expect(store.saved, contains('Изменено'));
    },
  );

  test(
    'reset and rollback retain mixed positions, other edits and later drags',
    () {
      final a = <String, dynamic>{'id': 'a', 'x': 50, 'y': 70};
      final b = <String, dynamic>{'id': 'b', 'x': 80};
      data['planning'] = [a, b, null];
      final space = data['activeWs'] as String;
      final undo = resetPlanningPositions(data, spaceId: space);
      expect(a.containsKey('x'), isFalse);
      movePlanningNode(data, spaceId: space, nodeId: 'a', x: 200, y: 90);
      b['title'] = 'Тест';
      undo();
      expect(a['x'], 200);
      expect(b, {'id': 'b', 'x': 80, 'title': 'Тест'});
      expect((data['planning'] as List).last, isNull);
    },
  );
}
