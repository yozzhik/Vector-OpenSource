import 'package:flutter/gestures.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:vector/app/app_page.dart';
import 'package:vector/app/working_tabs.dart';
import 'package:vector/data/vector_document.dart';
import 'package:vector/data/workspace_store.dart';
import 'package:vector/domain/stage_dependencies.dart';
import 'package:vector/features/projects/projects.dart' show createProject;
import 'package:vector/features/projects/project_workspace.dart';
import 'package:vector/features/tasks/task_inspector.dart';
import 'package:vector/main.dart';
import 'package:vector/shared/vector_icon.dart';

class _Store extends Fake implements WorkspaceStore {
  @override
  final document = VectorDocument.decode('{"projects":[],"tasks":[]}');
  @override
  final JsonObject localTabs = {};
  @override
  Stream<void> get changes => const Stream.empty();
  @override
  Future<void> saveTabs() async {}
  @override
  Future<void> save() async {
    if (rejectTask) throw StateError('disk');
  }

  bool rejectTask = false;

  int columnWrites = 0;
  @override
  Future<void> saveTaskColumnRatio(double value) async {
    columnWrites++;
    if (rejectView) throw StateError('disk');
    localTabs[space]['taskColumnRatio'] = value;
  }

  bool rejectView = false;
  @override
  Future<void> saveStageRail(String id, bool visible) async {
    if (rejectView) throw StateError('disk');
    localTabs[space]['stageRail'] = [if (visible) id];
  }

  String get space => document.data['activeWs'] as String;
  WorkingTabs get session =>
      WorkingTabs(saved: localTabs[space], index: RouteIndex(document.data));
}

void main() {
  late _Store store;
  late JsonObject data;
  setUp(() {
    store = _Store();
    data = store.document.data;
    data['members'] = [
      <String, dynamic>{'id': 'me', 'name': 'Я', 'color': '#f2a66c'},
      <String, dynamic>{'id': 'o', 'name': 'Ольга', 'color': '#8fc3ee'},
    ];
    data['projects'] = <JsonObject>[
      createProject(title: 'Студия', color: '#f2a66c', stages: true)..addAll({
        'id': 'p',
        'members': ['me', 'o'],
        'stages': <JsonObject>[
          {'id': 'a', 'title': 'Звук'},
          {
            'id': 'b',
            'title': 'Сведение',
            'predecessors': <JsonObject>[
              {'projectId': 'p', 'stageId': 'a'},
            ],
          },
        ],
      }),
    ];
    data['tasks'] = <JsonObject>[
      for (final id in ['b', 'a'])
        {
          'id': id,
          'projectId': 'p',
          'stageId': id,
          'title': 'Запись $id',
          'assignee': id == 'a' ? 'me' : 'o',
          'order': id == 'a' ? 2 : 1,
          'status': 'todo',
          'comments': [],
          'subs': [],
          'desc': '',
        },
    ];
    data['planning'] = <JsonObject>[
      {
        'id': 'g',
        'title': 'Альбом',
        'parent': null,
        'x': 400,
        'y': 0,
        'done': false,
      },
      {
        'id': 'n',
        'title': 'Студия',
        'projectId': 'p',
        'purpose': 'Убрать шум',
        'result': 'Тише',
        'actualResult': 'Есть эхо',
        'parent': 'g',
        'done': false,
        'x': 80,
        'y': 0,
      },
    ];
  });
  Future<void> mount(
    WidgetTester t, {
    bool narrow = false,
    int scale = 100,
  }) async {
    t.view.devicePixelRatio = narrow ? 1.5 : 1;
    t.view.physicalSize = narrow
        ? const Size(1200, 975)
        : const Size(1440, 900);
    addTearDown(t.view.resetPhysicalSize);
    addTearDown(t.view.resetDevicePixelRatio);
    t.platformDispatcher.accessibilityFeaturesTestValue =
        const FakeAccessibilityFeatures(disableAnimations: true);
    addTearDown(t.platformDispatcher.clearAccessibilityFeaturesTestValue);
    store.localTabs[store.space] =
        (WorkingTabs()..visit((page: AppPage.project, id: 'p'))).encode()
          ..['appearance'] = {'scale': scale}
          ..['stageRail'] = <String>[]; // Existing horizontal preference
    await t.pumpWidget(MyApp(store: store, enableAutomaticUpdates: false));
    await t.pumpAndSettle();
  }

  Future<void> tap(WidgetTester t, Finder f) async {
    await t.tap(f);
    await t.pumpAndSettle();
  }

  final workspace = find.byType(ProjectWorkspace);
  final input = find.descendant(
    of: workspace,
    matching: find.byType(TextField),
  );
  final next = find.text('Следующий шаг');

  final layout = find.byKey(const ValueKey('stage-layout'));
  final rail = find.byKey(const ValueKey('stage-rail'));
  Finder node(String id) => find.byKey(ValueKey('rail-$id'));

  testWidgets(
    '150%: the last task is reachable without scrolling a second viewport',
    (t) async {
      data['planning'] = [];
      for (var i = 0; i < 50; i++) {
        data['tasks'].add(<String, dynamic>{
          'id': 'track$i',
          'title': 'Дорожка $i',
          'projectId': 'p',
          'stageId': 'a',
          'order': 3 + i,
          'status': 'todo',
        });
      }
      await mount(t, scale: 150);
      t.view.physicalSize = const Size(800, 740);
      await t.pumpAndSettle();
      await tap(t, find.text('Звук').first);
      final list = find.descendant(
        of: workspace,
        matching: find.byType(CustomScrollView),
      );
      final pos = t
          .state<ScrollableState>(
            find.descendant(of: list, matching: find.byType(Scrollable)).first,
          )
          .position;
      pos.jumpTo(pos.maxScrollExtent);
      await t.pumpAndSettle();
      expect(find.text('Дорожка 49').hitTestable(), findsOneWidget);
      expect(input.hitTestable(), findsOneWidget);
      expect(t.getRect(list).bottom, lessThanOrEqualTo(740));
    },
  );

  testWidgets('Stage keys, context menu and draft across both layouts', (
    t,
  ) async {
    await mount(t);
    await tap(t, layout);
    await tap(t, node('a'));
    await t.enterText(input, 'Не отправлять');
    const selection = TextSelection(baseOffset: 3, extentOffset: 7);
    t.widget<TextField>(input).controller!.selection = selection;
    await tap(t, node('b'));
    await t.sendKeyEvent(LogicalKeyboardKey.arrowUp);
    await t.pumpAndSettle();
    expect(t.widget<ProjectWorkspace>(workspace).stageId, 'a');
    expect(t.widget<TextField>(input).controller!.selection, selection);
    await tap(t, layout);
    await tap(t, find.text('Сведение'));
    await t.sendKeyEvent(LogicalKeyboardKey.arrowLeft);
    await t.pumpAndSettle();
    expect(t.widget<ProjectWorkspace>(workspace).stageId, 'a');
    expect(t.widget<TextField>(input).controller!.text, 'Не отправлять');
    await t.sendKeyDownEvent(LogicalKeyboardKey.shiftLeft);
    await t.sendKeyEvent(LogicalKeyboardKey.f10);
    await t.sendKeyUpEvent(LogicalKeyboardKey.shiftLeft);
    await t.pumpAndSettle();
    expect(find.text('Переименовать'), findsOneWidget);
    await t.sendKeyEvent(LogicalKeyboardKey.escape);
    await t.pumpAndSettle();
    await t.sendKeyEvent(LogicalKeyboardKey.arrowRight);
    await t.pumpAndSettle();
    expect(t.widget<ProjectWorkspace>(workspace).stageId, 'b');
    await tap(t, input);
    await t.sendKeyEvent(LogicalKeyboardKey.arrowLeft);
    await t.pumpAndSettle();
    expect(t.widget<ProjectWorkspace>(workspace).stageId, 'b');
  });

  testWidgets('A far stage stays visible in lazy views and after resize', (
    t,
  ) async {
    for (var i = 0; i < 180; i++) {
      data['projects'][0]['stages'].add(<String, dynamic>{
        'id': 's$i',
        'title': 'Монтаж $i',
      });
    }
    await mount(t);
    expect(find.byTooltip('Действия с этапом').evaluate().length, lessThan(30));
    final list = find.byKey(const ValueKey('stage-strip'));
    final scroll = t.state<ScrollableState>(
      find.descendant(of: list, matching: find.byType(Scrollable)).first,
    );
    scroll.position.jumpTo(scroll.position.maxScrollExtent);
    await t.pumpAndSettle();
    await tap(t, find.text('Монтаж 179'));
    await tap(t, layout);
    expect(node('s179').hitTestable(), findsOneWidget);
    expect(find.byTooltip('Действия с этапом').evaluate().length, lessThan(30));
    t.view.physicalSize = const Size(650, 630);
    await t.pumpAndSettle();
    expect(rail, findsNothing);
    expect(
      find
          .descendant(of: list, matching: find.text('Монтаж 179'))
          .hitTestable(),
      findsOneWidget,
    );
    t.view.physicalSize = const Size(1440, 900);
    await t.pumpAndSettle();
    expect(node('s179').hitTestable(), findsOneWidget);
    expect(t.widget<ProjectWorkspace>(workspace).stageId, 's179');
  });

  Finder property(String name) => find.byKey(ValueKey('property-$name'));
  Finder editor(String hint) => find.descendant(
    of: find.byType(TaskInspector),
    matching: find.byWidgetPredicate(
      (w) => w is TextField && w.decoration?.hintText == hint,
    ),
  );
  final comment = editor('Написать комментарий — Enter');
  final description = editor('Добавить описание');
  Future<void> choose(WidgetTester t, String label, String key) async {
    final field = property(label);
    await t.ensureVisible(field);
    await t.pumpAndSettle();
    await t.tapAt(t.getRect(field).centerLeft + const Offset(18, 0));
    await t.pumpAndSettle();
    await tap(t, find.byKey(ValueKey(key)));
  }

  for (final narrow in [true, false]) {
    testWidgets(
      'Inspector label, full-row keyboard, hover and draft narrow=$narrow',
      (t) async {
        await mount(t, narrow: narrow);
        await tap(t, find.text('Запись a'));
        final row = property('Статус');
        final status = t.getRect(row);
        expect(status.height, greaterThanOrEqualTo(32));
        expect(status.width, greaterThan(275));
        final mouse = await t.createGesture(kind: PointerDeviceKind.mouse);
        await mouse.addPointer(location: Offset.zero);
        await mouse.moveTo(status.center);
        await t.pumpAndSettle();
        expect(t.getRect(row), status);
        await mouse.removePointer();
        await t.ensureVisible(comment);
        await t.enterText(comment, 'Отправлю позже');
        await choose(t, 'Статус', 'pick-status-doing');
        final task = data['tasks'][1];
        expect(task['status'], 'doing');
        await choose(t, 'Приоритет', 'pick-priority-high');
        await choose(t, 'Исполнитель', 'pick-owner-o');
        await choose(t, 'Срок', 'pick-due-tomorrow');
        expect(task['due'], isNotEmpty);
        expect(task['priority'], 'high');
        expect(task['assignee'], 'o');
        await t.ensureVisible(property('Срок'));
        await tap(t, property('Срок'));
        await t.sendKeyEvent(LogicalKeyboardKey.escape);
        await t.pumpAndSettle();
        expect(task['due'], isNotEmpty);
        expect(find.byType(TaskInspector), findsOneWidget);
        await choose(t, 'Срок', 'pick-due-none');
        expect(task['due'], isNull);
        expect(task['id'], 'a');
        expect(task['stageId'], 'a');
        expect(task['comments'], isEmpty);
        expect(t.widget<TextField>(comment).controller!.text, 'Отправлю позже');
        await t.ensureVisible(find.byTooltip('Закрыть (Esc)'));
        await tap(t, find.byTooltip('Закрыть (Esc)'));
        await tap(t, find.text('Запись a'));
        expect(t.widget<TextField>(comment).controller!.text, 'Отправлю позже');
        await t.ensureVisible(comment);
        store.rejectTask = true;
        await tap(t, find.byTooltip('Отправить'));
        expect(task['comments'], isEmpty);
        expect(t.widget<TextField>(comment).controller!.text, 'Отправлю позже');
        store.rejectTask = false;
        await t.pump(const Duration(seconds: 5));
        await t.pumpAndSettle();
        await tap(t, find.byTooltip('Отправить'));
        expect(task['comments'].single['text'], 'Отправлю позже');
        expect(t.widget<TextField>(comment).controller!.text, isEmpty);
      },
    );
  }

  testWidgets(
    'Description adapts, Esc reverts only this edit and keyboard opens the property menu',
    (t) async {
      await mount(t);
      await tap(t, find.text('Запись a'));
      final height = t.getSize(description).height;
      expect(height, lessThan(40));
      await tap(t, description);
      await t.enterText(
        description,
        'Длинная строка для проверки переноса. ' * 4,
      );
      await t.pumpAndSettle();
      expect(t.getSize(description).height, greaterThan(height));
      await t.sendKeyEvent(LogicalKeyboardKey.escape);
      await t.pumpAndSettle();
      expect(find.byType(TaskInspector), findsOneWidget);
      expect(t.getSize(description).height, height);
      expect(data['tasks'][1].containsKey('note'), isFalse);
      final title = editor('Название дела');
      await tap(t, title);
      await t.enterText(title, 'Новый заголовок');
      await t.sendKeyDownEvent(LogicalKeyboardKey.controlLeft);
      await t.sendKeyEvent(LogicalKeyboardKey.enter);
      await t.sendKeyUpEvent(LogicalKeyboardKey.controlLeft);
      await t.pumpAndSettle();
      expect(data['tasks'][1]['title'], 'Новый заголовок');
      await tap(t, description);
      await t.sendKeyEvent(LogicalKeyboardKey.tab);
      await t.pumpAndSettle();
      await t.sendKeyEvent(LogicalKeyboardKey.enter);
      await t.pumpAndSettle();
      expect(
        find.byKey(const ValueKey('location-projectId-p:p')),
        findsOneWidget,
      );
    },
  );
  testWidgets(
    'Inspector filters members and locations, rechecks revoked access and rejects stale choices',
    (t) async {
      data['projects'].add(
        createProject(
          title: 'Недоступный проект',
          color: '#f2a66c',
          stages: false,
        )..addAll({
          'id': 'priv',
          'members': ['o'],
        }),
      );
      data['members'].add(<String, dynamic>{
        'id': 'secret',
        'name': 'Чужой участник',
      });
      await mount(t);
      await tap(t, find.text('Запись a'));
      await tap(t, property('Место'));
      expect(
        find.byKey(const ValueKey('location-projectId-p:priv')),
        findsNothing,
      );
      await t.sendKeyEvent(LogicalKeyboardKey.escape);
      await t.pumpAndSettle();
      await tap(t, property('Исполнитель'));
      expect(find.text('Чужой участник'), findsNothing);
      data['projects'][0]['members'] = ['me'];
      await tap(t, find.byKey(const ValueKey('pick-owner-o')));
      expect(data['tasks'][1]['assignee'], 'me');
      await tap(t, property('Приоритет'));
      data['projects'][0]['readOnly'] = true;
      await tap(t, find.byKey(const ValueKey('pick-priority-high')));
      expect(data['tasks'][1]['priority'], isNull);
      await tap(t, find.byTooltip('Закрыть (Esc)'));
      await tap(t, find.text('Запись a'));
      expect(t.widget<TextField>(description).readOnly, isTrue);
      expect(t.widget<TextButton>(property('Статус')).onPressed, isNull);
    },
  );
  testWidgets(
    'Failed property write retains stage, assignment and comment, retry selects only requested field',
    (t) async {
      await mount(t);
      await tap(t, find.text('Запись a'));
      await t.enterText(comment, 'Текст');
      store.rejectTask = true;
      await choose(t, 'Этап', 'location-stageId-b');
      expect(data['tasks'][1]['stageId'], 'a');
      store.rejectTask = false;
      await choose(t, 'Этап', 'location-stageId-b');
      expect(data['tasks'][1]['stageId'], 'b');
      expect(data['tasks'][1]['assignee'], 'me');
      expect(t.widget<TextField>(comment).controller!.text, 'Текст');
    },
  );

  testWidgets(
    'Stage menu separates deletion, preserves tasks and undoes the change',
    (t) async {
      await mount(t);
      await tap(t, layout);
      await t.enterText(input, 'Черновик проекта');
      await t.tap(
        node('b'),
        kind: PointerDeviceKind.mouse,
        buttons: kSecondaryMouseButton,
      );
      await t.pumpAndSettle();
      expect(find.text('Задачи останутся в проекте'), findsOneWidget);
      expect(
        find.byWidgetPredicate(
          (w) => w is VectorIcon && w.icon == Icons.delete_outline,
        ),
        findsWidgets,
      );
      await tap(t, find.text('Удалить этап'));
      expect(data['tasks'], hasLength(2));
      expect(data['tasks'][0]['stageId'], isNull);
      expect(data['projects'][0]['stages'], hasLength(1));
      await tap(t, find.text('Отменить'));
      expect(data['tasks'][0]['stageId'], 'b');
      expect(data['projects'][0]['stages'][1]['id'], 'b');
      expect(find.text('Черновик проекта'), findsOneWidget);
    },
  );

  Finder divider(String id) => find.byKey(ValueKey('task-divider-$id'));
  testWidgets(
    'Drag previews one aligned column, saves once, double click resets, no task moves',
    (t) async {
      await mount(t);
      await tap(t, layout);
      await t.enterText(input, 'Черновик');
      final tasks = store.document.encode();
      final a = divider('a');
      final b = divider('b');
      final start = t.getCenter(a);
      expect(t.getCenter(b).dx, start.dx);
      final field = find.byKey(const ValueKey('inline-priority-a'));
      final original = t.getCenter(field);
      final mouse = await t.createGesture(kind: PointerDeviceKind.mouse);
      await mouse.addPointer(location: start);
      await mouse.moveTo(start);
      await t.pumpAndSettle();
      expect(t.getCenter(field), original);
      await mouse.down(start);
      await mouse.moveBy(const Offset(-62, 0));
      await t.pump();
      expect(store.columnWrites, 0);
      expect(t.getCenter(b).dx, closeTo(start.dx - 62, 1));
      expect(t.getCenter(field).dx, closeTo(original.dx - 62, 1));
      await mouse.up();
      await t.pumpAndSettle();
      expect(store.columnWrites, 1);
      expect(store.localTabs[store.space]['taskColumnRatio'], lessThan(1.0));
      await mouse.removePointer();
      await t.tap(a);
      await t.pump(const Duration(milliseconds: 80));
      await t.tap(a);
      await t.pumpAndSettle();
      expect(t.getCenter(a), start);
      expect(store.columnWrites, 2);
      expect(find.text('Черновик'), findsOneWidget);
      expect(find.byType(TaskInspector), findsNothing);
      expect(store.document.encode(), tasks);
    },
  );

  testWidgets(
    'Divider focus adjusts by keyboard, reset and failed write restore the width',
    (t) async {
      await mount(t);
      final target = divider('a');
      final start = t.getCenter(target);
      await t.tap(target);
      await t.pump(const Duration(milliseconds: 400));
      await t.pumpAndSettle();
      Future<void> press(LogicalKeyboardKey key) async {
        await t.sendKeyEvent(key);
        await t.pumpAndSettle();
      }

      await press(LogicalKeyboardKey.arrowLeft);
      expect(t.getCenter(target).dx, lessThan(start.dx));
      await press(LogicalKeyboardKey.arrowRight);
      expect(t.getCenter(target), start);
      await press(LogicalKeyboardKey.end);
      expect(store.localTabs[store.space]['taskColumnRatio'], 1.0);
      await press(LogicalKeyboardKey.enter);
      expect(t.getCenter(target), start);
      store.rejectView = true;
      await press(LogicalKeyboardKey.home);
      expect(t.getCenter(target), start);
      expect(
        find.textContaining('Не удалось сохранить ширину'),
        findsOneWidget,
      );
      expect(find.byType(TaskInspector), findsNothing);
    },
  );
  testWidgets(
    'Narrow project keeps automatic columns and the saved preference',
    (t) async {
      await mount(t, narrow: true);
      await store.saveTaskColumnRatio(.36);
      await tap(t, layout);
      expect(divider('a'), findsNothing);
      expect(find.text('Запись a'), findsOneWidget);
      expect(store.localTabs[store.space]['taskColumnRatio'], .36);
      expect(t.takeException(), isNull);
    },
  );
  testWidgets(
    'Stage orientation keeps scroll, selection, filter, group and live draft',
    (t) async {
      data['projects'][0]['groups'] = <JsonObject>[
        {'id': 'g', 'title': 'Монтаж', 'stageId': 'a'},
      ];
      for (var i = 0; i < 80; i++) {
        data['tasks'].add(<String, dynamic>{
          'id': 't$i',
          'projectId': 'p',
          'title': 'Кадр $i',
          'status': 'todo',
          'stageId': 'a',
          'groupId': 'g',
          'assignee': 'me',
          'order': 10 + i,
        });
      }
      await mount(t);
      await tap(t, layout);
      expect(t.getSize(rail).width, 240);
      await tap(t, node('a'));
      await tap(t, find.text('Монтаж  80'));
      await tap(t, find.byTooltip('Фильтр по исполнителю'));
      await tap(
        t,
        find.widgetWithText(CheckedPopupMenuItem<String>, 'Только мои'),
      );
      await t.enterText(input, 'Дубль');
      final controller = t.widget<TextField>(input).controller!;
      controller.selection = const TextSelection(
        baseOffset: 1,
        extentOffset: 3,
      );
      final list = find.descendant(
        of: workspace,
        matching: find.byType(CustomScrollView),
      );
      ScrollPosition position() => t
          .state<ScrollableState>(
            find.descendant(of: list, matching: find.byType(Scrollable)).first,
          )
          .position;
      position().jumpTo(510);
      await t.pumpAndSettle();
      final route = store.session.active.route;
      for (final vertical in [false, true]) {
        await tap(t, layout);
        expect(rail, vertical ? findsOneWidget : findsNothing);
        expect(position().pixels, closeTo(510, 1));
        expect(t.widget<TextField>(input).controller, same(controller));
        expect(controller.text, 'Дубль');
        expect(
          controller.selection,
          const TextSelection(baseOffset: 1, extentOffset: 3),
        );
        expect(store.session.active.route, route);
        expect(find.text('Монтаж  80'), findsOneWidget);
        expect(find.text('Все исполнители'), findsNothing);
      }
      await tap(t, node('none'));
      expect(find.text('Нет задач для этого исполнителя'), findsOneWidget);
      await tap(t, node('a'));
      expect(find.text('Дубль'), findsOneWidget);
    },
  );

  testWidgets(
    'Narrow stage rail, keyboard, touch, menu and inspector fallback',
    (t) async {
      data['projects'][0]['stages'][1]['title'] =
          'Очень длинный заголовок ' * 9;
      await mount(t, narrow: true);
      t.widget<TextButton>(layout).focusNode!.requestFocus();
      await t.pumpAndSettle();
      await t.sendKeyEvent(LogicalKeyboardKey.enter);
      await t.pumpAndSettle();
      expect(t.getSize(rail).width, 204);
      expect(t.getRect(rail).right, lessThanOrEqualTo(t.getRect(input).left));
      await tap(t, node('none'));
      expect(find.text('Нет общих задач'), findsOneWidget);
      await tap(t, node('a'));
      expect(find.text('Запись b'), findsNothing);
      await t.longPress(node('a'));
      await t.pumpAndSettle();
      expect(find.text('Переименовать'), findsOneWidget);
      await t.sendKeyEvent(LogicalKeyboardKey.escape);
      await t.pumpAndSettle();
      await tap(t, find.text('Запись a'));
      expect(rail, findsNothing);
      expect(
        t.getRect(input).right,
        lessThanOrEqualTo(t.getRect(find.byType(TaskInspector)).left),
      );
      await t.sendKeyEvent(LogicalKeyboardKey.escape);
      await t.pumpAndSettle();
      expect(rail, findsOneWidget);
      expect(find.text('Запись b'), findsNothing);
    },
  );
  testWidgets(
    'Stage toggle rejection keeps the layout and editable draft, retry succeeds',
    (t) async {
      await mount(t);
      await t.enterText(input, 'Исходник');
      store.rejectView = true;
      await tap(t, layout);
      expect(rail, findsNothing);
      expect(
        find.textContaining('Не удалось сохранить расположение'),
        findsOneWidget,
      );
      store.rejectView = false;
      await tap(t, layout);
      expect(rail, findsOneWidget);
      expect(find.text('Исходник'), findsOneWidget);
    },
  );
  testWidgets(
    'Readonly can choose view but cannot mutate stages, also after access loss',
    (t) async {
      await mount(t);
      await tap(t, layout);
      await t.tap(
        node('a'),
        buttons: kSecondaryMouseButton,
        kind: PointerDeviceKind.mouse,
      );
      await t.pumpAndSettle();
      await tap(t, find.text('Переименовать'));
      await t.enterText(find.byType(TextFormField), 'Заменить');
      data['projects'][0]['readOnly'] = true;
      await tap(t, find.text('Сохранить'));
      expect(data['projects'][0]['stages'][0]['title'], 'Звук');
      await tap(t, layout);
      await tap(t, layout);
      expect(find.byTooltip('Действия с этапом'), findsNothing);
      expect(find.text('Новый этап'), findsNothing);
      await tap(t, node('b'));
      expect(find.text('Запись b'), findsOneWidget);
    },
  );

  testWidgets(
    'Converted nested stages remain groups. Counts follow quick edits and sorting',
    (t) async {
      final source = VectorDocument.decode(
        '''{"projects":[{"id":"p","stagesOn":true,"title":"Студия","members":["me","o"],"stages":[{"id":"a","title":"Звук"},{"id":"sub","title":"Сцена","parentId":"a"},{"id":"take","parentId":"sub","title":"Дубль"}]}],"tasks":[{"projectId":"p","id":"first","order":1,"stageId":"take","title":"Январь","status":"todo"},{"projectId":"p","id":"other","order":2,"stageId":"take","title":"Апрель","status":"todo"}]}''',
      );
      data['projects'] = source.data['projects'];
      data['tasks'] = source.data['tasks'];
      data['planning'] = [];
      await mount(t);
      await tap(t, layout);
      await tap(t, node('a'));
      await tap(t, find.text('Сцена / Дубль  2'));
      expect(find.text('0/2'), findsOneWidget);
      await tap(t, find.byTooltip('Сортировка задач'));
      await tap(
        t,
        find.ancestor(
          of: find.text('По алфавиту'),
          matching: find.byType(CheckedPopupMenuItem<String>),
        ),
      );
      expect(data['projects'].first['taskSort']['mode'], 'alpha');
      expect(
        t.getTopLeft(find.text('Апрель')).dy,
        lessThan(t.getTopLeft(find.text('Январь')).dy),
      );
      await tap(t, find.byTooltip('Завершить задачу').first);
      expect(find.text('1/2'), findsOneWidget);
      await tap(t, layout);
      expect(find.text('1/2'), findsOneWidget);
      expect(data['tasks'][1]['groupId'], 'take');
      expect(data['tasks'][1]['stageId'], 'a');
      expect(data['projects'][0]['taskSort']['mode'], 'alpha');
    },
  );
  testWidgets(
    'Stage actions create, rename and select via the existing routes at 125 percent',
    (t) async {
      data['projects'][0]['stages'] = <JsonObject>[];
      data['tasks'] = <JsonObject>[];
      await mount(t);
      t.view.devicePixelRatio = 1.25;
      t.view.physicalSize = const Size(1000, 812.5);
      await t.pumpAndSettle();
      await tap(t, layout);
      await tap(t, find.text('Новый этап'));
      final confirm = find.widgetWithText(TextButton, 'Сохранить');
      expect(t.widget<TextButton>(confirm).onPressed, isNull);
      await t.enterText(find.byType(TextFormField), '   ');
      await t.testTextInput.receiveAction(TextInputAction.done);
      await t.pumpAndSettle();
      expect(data['projects'][0]['stages'], isEmpty);
      expect(t.widget<TextButton>(confirm).onPressed, isNull);
      await t.enterText(find.byType(TextFormField), 'Заставка');
      await t.pump();
      expect(t.widget<TextButton>(confirm).onPressed, isNotNull);
      await tap(t, find.text('Сохранить'));
      final stage = data['projects'][0]['stages'].single;
      await t.tap(
        node(stage['id']),
        buttons: kSecondaryMouseButton,
        kind: PointerDeviceKind.mouse,
      );
      await t.pumpAndSettle();
      await tap(t, find.text('Переименовать'));
      await t.enterText(find.byType(TextFormField), 'Титры');
      await tap(t, find.text('Сохранить'));
      expect(stage['title'], 'Титры');
      await tap(t, node(stage['id']));
      expect(find.text('В этапе пока нет задач'), findsOneWidget);
      await tap(t, layout);
      expect(
        find.descendant(of: workspace, matching: find.text('Титры')),
        findsOneWidget,
      );
    },
  );

  testWidgets(
    'ordered next step skips blockers, stays filtered and restores the draft after plan navigation',
    (t) async {
      await mount(t);
      expect(find.text('Убрать шум'), findsOneWidget);
      expect(find.text('Есть эхо'), findsOneWidget);
      expect(find.text('Ждёт · Звук'), findsOneWidget);
      expect(
        t.getTopLeft(next).dy,
        greaterThan(t.getTopLeft(find.text('Запись b')).dy),
      );
      await tap(t, find.byTooltip('Фильтр по исполнителю'));
      await tap(t, find.widgetWithText(CheckedPopupMenuItem<String>, 'Ольга'));
      expect(next, findsNothing);
      await t.enterText(input, 'Черновик');
      await tap(t, find.byKey(const ValueKey('project-goal')));
      expect(store.session.active.route, (page: AppPage.planning, id: 'g'));
      await tap(t, find.byTooltip('Назад'));
      expect(find.text('Черновик'), findsOneWidget);
      expect(find.text('Запись a'), findsNothing);
      await tap(t, find.byKey(const ValueKey('project-results')));
      expect(store.session.active.route, (page: AppPage.planning, id: 'n'));
      await tap(t, find.byTooltip('Назад'));
      expect(find.text('Черновик'), findsOneWidget);
      expect(data['planning'][1]['done'], false);
    },
  );

  testWidgets(
    '800 logical pixels: docked inspector, keyboard, reduced motion and long copy',
    (t) async {
      data['projects'][0]['title'] = 'Название проекта ' * 12;
      data['tasks'][0]['title'] = 'Длинное название ' * 10;
      await mount(t, narrow: true);
      await tap(t, find.text('Запись a'));
      expect(
        t.getRect(input).right,
        lessThanOrEqualTo(t.getRect(find.byType(TaskInspector)).left),
      );
      await t.sendKeyEvent(LogicalKeyboardKey.escape);
      await t.pumpAndSettle();
      expect(find.byType(TaskInspector), findsNothing);
      await t.enterText(input, 'Новый дубль');
      await t.testTextInput.receiveAction(TextInputAction.done);
      await t.pumpAndSettle();
      expect(find.text('Новый дубль'), findsOneWidget);
      expect(data['tasks'], hasLength(3));
    },
  );
  testWidgets(
    'empty and unlinked project keeps entry point, no invented result',
    (t) async {
      data['planning'] = [];
      data['tasks'] = <JsonObject>[];
      await mount(t, narrow: true);
      expect(find.text('В проекте пока нет задач'), findsOneWidget);
      expect(find.text('Факт'), findsNothing);
      expect(input, findsOneWidget);
      expect(next, findsNothing);
    },
  );
  testWidgets('scroll and quick entry survive returning from the goal', (
    t,
  ) async {
    for (var i = 0; i < 80; i++) {
      data['tasks'].add(<String, dynamic>{
        'id': 't$i',
        'projectId': 'p',
        'title': 'Черновая запись $i',
        'status': 'todo',
        'order': 10 + i,
      });
    }
    await mount(t);
    await t.enterText(input, 'Записать студию');
    final list = find.descendant(
      of: workspace,
      matching: find.byType(CustomScrollView),
    );
    await t.sendEventToBinding(
      PointerScrollEvent(
        position: t.getCenter(list),
        scrollDelta: const Offset(0, 645),
      ),
    );
    await t.pumpAndSettle();
    double position() => t
        .state<ScrollableState>(
          find.descendant(of: list, matching: find.byType(Scrollable)).first,
        )
        .position
        .pixels;
    final before = position();
    expect(before, greaterThan(0));
    await tap(t, find.byKey(const ValueKey('project-goal')));
    await tap(t, find.byTooltip('Назад'));
    expect(position(), closeTo(before, 1));
    expect(find.text('Записать студию'), findsOneWidget);
  });

  test(
    'strip handles missing predecessors and reopening without task mutation',
    () {
      const b = (projectId: 'p', stageId: 'b');
      String? reason() => StageDependencies(data, b).blocker(b);
      expect(reason(), 'Ждёт · Звук');
      data['tasks'][1]['status'] = 'done';
      expect(reason(), isNull);
      data['tasks'][1]['status'] = 'todo';
      expect(reason(), 'Ждёт · Звук');
      data['projects'][0]['stages'].removeAt(0);
      expect(reason(), 'Проверьте связи');
      expect(data['tasks'][0]['status'], 'todo');
    },
  );
}
