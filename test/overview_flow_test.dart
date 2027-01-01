import 'package:flutter/gestures.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:vector/core/updates/updates.dart' show vectorSaveBeforeUpdate;
import 'package:vector/data/workspace_store.dart';
import 'package:vector/data/vector_document.dart';
import 'package:vector/features/notes/project_notes.dart';
import 'package:vector/features/planning/planning_page.dart';
import 'package:vector/features/projects/projects.dart';
import 'package:vector/features/tasks/list_tasks.dart';
import 'package:vector/features/tasks/task_inspector.dart';
import 'package:vector/main.dart';

// The file-backed writer is exercised separately in ideas_test.dart.
class _Store extends Fake implements WorkspaceStore {
  @override
  VectorDocument document = VectorDocument.decode('{"projects":[],"tasks":[]}');
  @override
  final JsonObject localTabs = {};
  @override
  Stream<void> get changes => const Stream.empty();
  @override
  Future<void> saveTabs() async {}
  @override
  Future<void> save() async {}
}

void main() {
  final studioInMenu = find
      .ancestor(
        of: find.text('Студия'),
        matching: find.byWidgetPredicate((w) => w is PopupMenuItem),
      )
      .hitTestable();

  Future<void> shell(
    WidgetTester t,
    Future<void> Function(WorkspaceStore store) body, {
    bool twoHomes = false,
  }) async {
    t.view.devicePixelRatio = 1;
    t.view.physicalSize = const Size(1440, 900);
    final store = _Store();
    vectorSaveBeforeUpdate = store.save;
    final data = store.document.data;
    if (twoHomes) {
      store.localTabs[data['activeWs']] = <String, dynamic>{
        'active': 1,
        'tabs': [
          for (int i = 0; i < 2; i++)
            {
              'position': 0,
              'history': [
                {'page': 'home'},
              ],
            },
        ],
      };
    }
    data['projects'].add(
      createProject(title: 'Студия', color: '#f2a66c', stages: false),
    );
    data['planning'].add({
      'id': 'goal',
      'title': 'Первый эфир',
      'parent': null,
      'done': false,
      'x': 30,
      'y': 70,
    });
    try {
      await t.pumpWidget(MyApp(store: store, enableAutomaticUpdates: false));
      await t.pumpAndSettle();
      await body(store);
    } finally {
      await t.pumpWidget(const SizedBox());
      vectorSaveBeforeUpdate = null;
      t.view.resetPhysicalSize();
      t.view.resetDevicePixelRatio();
    }
  }

  Future<void> settleWrites(WidgetTester t) async {
    await t.pumpAndSettle();
    await vectorSaveBeforeUpdate!();
    await t.pumpAndSettle();
  }

  testWidgets(
    'capture by Enter, edit, move from popup and open the saved note',
    (t) => shell(t, (store) async {
      final field = find.byKey(const ValueKey('idea-input'));
      final data = store.document.data;
      await t.enterText(field, 'Черновик');
      await t.testTextInput.receiveAction(TextInputAction.done);
      await settleWrites(t);
      expect(data['ideas'], ['Черновик']);
      expect(t.widget<TextField>(field).controller!.text, isEmpty);
      await t.tap(find.text('Черновик'));
      await t.pumpAndSettle();
      const text = 'Сценарий\n\n- [[План]]\n- Проверить **звук**';
      await t.enterText(find.byType(TextFormField), text);
      await t.tap(find.text('Сохранить'));
      await settleWrites(t);
      expect(data['ideas'], [text]);
      await t.tap(find.byTooltip('Перенести в проект'));
      await t.pumpAndSettle();
      await t.tap(studioInMenu);
      await settleWrites(t);
      expect(data['ideas'], isEmpty);
      final note = data['projects'].single['notes'].single;
      expect(note['title'], 'Сценарий');
      expect(note['body'], text);
      await t.tap(find.text('Открыть'));
      await t.pumpAndSettle();
      expect(
        t.widget<ProjectNotes>(find.byType(ProjectNotes)).current,
        same(note),
      );
      await t.tap(find.byTooltip('Обзор'));
      await t.pumpAndSettle();
      expect(find.text('Сценарий'), findsOneWidget);
      expect(
        store.localTabs[data['activeWs']]['recentNotes'].single,
        endsWith('/${note['id']}'),
      );
    }),
  );

  testWidgets(
    'direct note, dismissal, delete confirmation and goal navigation',
    (t) => shell(t, (store) async {
      final data = store.document.data;
      const field = ValueKey('idea-input');
      await t.enterText(find.byKey(field), 'Оставить мысль');
      await t.tap(find.byTooltip('Добавить · Enter'));
      await settleWrites(t);
      await t.tap(find.byTooltip('Удалить мысль'));
      await t.pumpAndSettle();
      await t.tap(find.text('Отмена'));
      await t.pumpAndSettle();
      expect(data['ideas'], ['Оставить мысль']);
      await t.tap(find.byTooltip('Куда записать'));
      await t.pumpAndSettle();
      await t.tap(studioInMenu);
      await t.pumpAndSettle();
      await t.enterText(find.byKey(field), 'Сразу в проект');
      await t.tap(find.byTooltip('Добавить · Enter'));
      await settleWrites(t);
      expect(data['projects'].single['notes'].single['body'], 'Сразу в проект');
      expect(data['ideas'], ['Оставить мысль']);
      await t.tap(find.byTooltip('Удалить мысль'));
      await t.pumpAndSettle();
      await t.tap(find.text('Удалить'));
      await settleWrites(t);
      expect(data['ideas'], isEmpty);
      await t.tap(find.text('Первый эфир'));
      await t.pumpAndSettle();
      expect(
        find.byWidgetPredicate(
          (w) => w is TextField && w.controller?.text == 'Первый эфир',
        ),
        findsOneWidget,
      );
    }),
  );

  testWidgets(
    'task center keeps keyboard entry, completed filter, inspector and narrow layout',
    (t) => shell(t, (store) async {
      await t.tap(find.byTooltip('Задачи'));
      await t.pumpAndSettle();
      await t.enterText(
        find.byKey(const ValueKey('task-quick-add')),
        'Сверить !сегодня !1',
      );
      await t.testTextInput.receiveAction(TextInputAction.done);
      await settleWrites(t);
      expect(find.text('Сверить'), findsOneWidget);
      await t.tap(find.byKey(const ValueKey('task-filters')));
      await t.pumpAndSettle();
      await t.tap(find.byTooltip('Фильтр по важности'));
      await t.pumpAndSettle();
      await t.tap(find.text('Низкая'));
      await t.pumpAndSettle();
      expect(find.text('Сверить'), findsNothing);
      await t.tap(find.byTooltip('Фильтр по важности'));
      await t.pumpAndSettle();
      await t.tap(find.text('Высокая'));
      await t.pumpAndSettle();
      await t.tap(find.byType(Checkbox));
      await settleWrites(t);
      expect(find.text('Сверить'), findsNothing);
      await t.tap(find.text('Готово'));
      await t.pumpAndSettle();
      expect(find.text('Сверить'), findsOneWidget);
      await t.tap(find.byType(Checkbox));
      await settleWrites(t);
      expect(store.document.data['tasks'].single['status'], 'todo');
      await t.tap(find.text('Активные'));
      await t.pumpAndSettle();
      await t.tap(find.text('Сверить'));
      await t.pumpAndSettle();
      expect(find.text('Сверить'), findsAtLeastNWidgets(2));
      await t.sendKeyEvent(LogicalKeyboardKey.escape);
      await t.pumpAndSettle();
      t.view.devicePixelRatio = 1.5;
      t.view.physicalSize = const Size(780, 800);
      await t.pumpAndSettle();
      expect(t.takeException(), isNull);
      await t.tap(find.byTooltip('Обзор'));
      await t.pumpAndSettle();
      expect(t.takeException(), isNull);
    }),
  );
  testWidgets(
    'overview rail, focus, reduced motion, narrow and high DPI',
    (t) => shell(t, (store) async {
      t.platformDispatcher.accessibilityFeaturesTestValue =
          const FakeAccessibilityFeatures(disableAnimations: true);
      addTearDown(t.platformDispatcher.clearAccessibilityFeaturesTestValue);
      final field = find.byKey(const ValueKey('idea-input'));
      await t.enterText(field, 'Черновик остаётся здесь');
      for (final scale in [1.0, 1.25, 1.5]) {
        t.view.devicePixelRatio = scale;
        t.view.physicalSize = const Size(800, 650) * scale;
        await t.pumpAndSettle();
        expect(find.text('Органайзер'), findsNothing);
        expect(find.text('Черновик остаётся здесь'), findsOneWidget);
        expect(t.widget<TextField>(field).focusNode!.hasFocus, isTrue);
        expect(
          t
              .widget<AnimatedContainer>(
                find
                    .ancestor(
                      of: field,
                      matching: find.byType(AnimatedContainer),
                    )
                    .first,
              )
              .duration,
          Duration.zero,
        );
        expect(t.takeException(), isNull);
      }
      await t.sendKeyEvent(LogicalKeyboardKey.tab);
      await t.pumpAndSettle();
      expect(t.widget<TextField>(field).focusNode!.hasFocus, isFalse);
      await t.sendKeyDownEvent(LogicalKeyboardKey.controlLeft);
      await t.sendKeyEvent(LogicalKeyboardKey.keyB);
      await t.sendKeyUpEvent(LogicalKeyboardKey.controlLeft);
      await t.pumpAndSettle();
      expect(find.text('Органайзер'), findsOneWidget);
      await t.sendKeyEvent(LogicalKeyboardKey.escape);
      await t.pumpAndSettle();
      expect(find.text('Органайзер'), findsNothing);
      await t.tap(find.byTooltip('Задачи'));
      await t.pumpAndSettle();
      await t.tap(find.byTooltip('Обзор'));
      await t.pumpAndSettle();
      expect(find.text('Черновик остаётся здесь'), findsOneWidget);
      await t.tap(find.byTooltip('Добавить · Enter'));
      await settleWrites(t);
      await t.tap(find.byTooltip('Задачи'));
      await t.pumpAndSettle();
      await t.tap(find.byTooltip('Обзор'));
      await t.pumpAndSettle();
      expect(t.widget<TextField>(field).controller!.text, isEmpty);
      expect(store.document.data['ideas'], ['Черновик остаётся здесь']);
      expect(t.takeException(), isNull);
    }),
  );

  testWidgets(
    'next action opens the existing task inspector and linked goal',
    (t) => shell(t, (store) async {
      final doc = store.document.data;
      final id = doc['projects'][0]['id'];
      doc['tasks'].add({
        'id': 'mine',
        'title': 'Запись',
        'projectId': id,
        'status': 'todo',
        'assignee': 'me',
        'subs': [],
        'comments': [],
      });
      doc['planning'].add({
        'id': 'branch',
        'projectId': id,
        'title': 'Проект',
        'parent': 'goal',
        'x': 220,
        'y': 70,
      });
      await t.tap(find.byTooltip('Задачи'));
      await t.pumpAndSettle();
      await t.tap(find.byTooltip('Обзор'));
      await t.pumpAndSettle();
      final next = find.byKey(const ValueKey('overview-next'));
      expect(find.text('Запись'), findsOneWidget);
      final focus = Focus.of(t.element(find.text('Запись')));
      focus.requestFocus();
      await t.pumpAndSettle();
      await t.sendKeyEvent(LogicalKeyboardKey.enter);
      await t.pumpAndSettle();
      expect(find.text('Запись'), findsAtLeastNWidgets(2));
      await t.sendKeyEvent(LogicalKeyboardKey.escape);
      await t.pumpAndSettle();
      expect(next.hitTestable(), findsOneWidget);
      await t.tap(find.byTooltip('Первый эфир'));
      await t.pumpAndSettle();
      expect(
        t.widget<PlanningPage>(find.byType(PlanningPage)).initialNodeId,
        'goal',
      );
      expect(t.takeException(), isNull);
    }),
  );

  testWidgets(
    'task search, scroll and selection survive inspector and navigation history',
    (t) => shell(t, (store) async {
      final data = store.document.data;
      final id = data['projects'].single['id'];
      for (var i = 0; i < 120; i++) {
        data['tasks'].add({
          'id': 'rec$i',
          'title': 'Монтаж выпуска $i',
          'projectId': id,
          'assignee': 'me',
          'order': i,
          'status': 'todo',
          'subs': [],
          'comments': [],
        });
      }
      await t.tap(find.byTooltip('Задачи'));
      await t.pumpAndSettle();
      final list = find.byKey(const PageStorageKey('task-list'));
      final query = find.byKey(const ValueKey('task-search'));
      final add = find.byKey(const ValueKey('task-quick-add'));
      await t.enterText(add, 'Черновик');
      await t.sendKeyDownEvent(LogicalKeyboardKey.controlLeft);
      await t.sendKeyEvent(LogicalKeyboardKey.keyF);
      await t.sendKeyUpEvent(LogicalKeyboardKey.controlLeft);
      await t.pumpAndSettle();
      expect(t.widget<TextField>(query).focusNode!.hasFocus, isTrue);
      final inputTop = t.getTopLeft(add).dy;
      await t.enterText(query, 'не найдено');
      await t.pumpAndSettle();
      expect(find.text('По этим условиям задач нет'), findsOneWidget);
      expect(find.text('Задач пока нет'), findsNothing);
      expect(t.getTopLeft(add).dy, inputTop);
      await t.sendKeyEvent(LogicalKeyboardKey.escape);
      await t.pumpAndSettle();
      expect(t.widget<TextField>(query).controller!.text, isEmpty);
      await t.enterText(query, 'монтаж');
      await t.pumpAndSettle();
      await t.drag(list, const Offset(0, -760));
      await t.pumpAndSettle();
      double offset() => t.widget<CustomScrollView>(list).controller!.offset;
      final previous = offset();
      expect(previous, greaterThan(120));
      final row = find
          .descendant(
            of: list,
            matching: find.byWidgetPredicate(
              (w) =>
                  w is Text && (w.data?.startsWith('Монтаж выпуска') ?? false),
            ),
          )
          .hitTestable()
          .at(2);
      final title = t.widget<Text>(row).data!;
      await t.tap(row);
      await t.pumpAndSettle();
      expect(find.text(title), findsAtLeastNWidgets(2));
      await t.sendKeyEvent(LogicalKeyboardKey.escape);
      await t.pumpAndSettle();
      expect(find.byTooltip('Закрыть (Esc)'), findsNothing);
      expect(t.widget<TextField>(query).controller!.text, 'монтаж');
      expect(offset(), closeTo(previous, 1));
      expect(find.text(title), findsOneWidget);
      await t.tap(
        find
            .descendant(of: list, matching: find.text('Студия'))
            .hitTestable()
            .at(2),
      );
      await t.pumpAndSettle();
      expect(query, findsNothing);
      await t.sendKeyDownEvent(LogicalKeyboardKey.altLeft);
      await t.sendKeyEvent(LogicalKeyboardKey.arrowLeft);
      await t.sendKeyUpEvent(LogicalKeyboardKey.altLeft);
      await t.pumpAndSettle();
      expect(t.widget<TextField>(query).controller!.text, 'монтаж');
      expect(t.widget<TextField>(add).controller!.text, 'Черновик');
      expect(offset(), closeTo(previous, 1));
      expect(t.takeException(), isNull);
    }),
  );

  testWidgets(
    'task list distinguishes first use from empty filters, handles long Russian rows at scale',
    (t) => shell(t, (store) async {
      t.platformDispatcher.accessibilityFeaturesTestValue =
          const FakeAccessibilityFeatures(disableAnimations: true);
      addTearDown(t.platformDispatcher.clearAccessibilityFeaturesTestValue);
      await t.tap(find.byTooltip('Задачи'));
      await t.pumpAndSettle();
      expect(find.text('Задач пока нет'), findsOneWidget);
      await t.tap(find.text('Добавить первую задачу'));
      await t.pumpAndSettle();
      final input = find.byKey(const ValueKey('task-quick-add'));
      expect(t.widget<TextField>(input).focusNode!.hasFocus, isTrue);
      final title =
          'Расшифровать интервью для архивного проекта и передать монтажёру ' *
          4;
      await t.enterText(input, '$title !сегодня !2');
      await t.testTextInput.receiveAction(TextInputAction.done);
      await settleWrites(t);
      expect(find.text(title.trim()), findsOneWidget);
      await t.tap(find.byKey(const ValueKey('task-filters')));
      await t.pumpAndSettle();
      for (final size in [
        const Size(1440, 900),
        const Size(1280, 800),
        const Size(800, 650),
        const Size(520, 510),
      ]) {
        for (final scale in [1.0, 1.25, 1.5]) {
          t.view.physicalSize = size * scale;
          t.view.devicePixelRatio = scale;
          await t.pumpAndSettle();
          expect(find.text(title.trim()), findsOneWidget);
          final search = find.byKey(const ValueKey('task-search'));
          expect(t.getSize(search).width, greaterThan(48));
          expect(t.takeException(), isNull);
          expect(
            t
                .widget<AnimatedContainer>(
                  find
                      .ancestor(
                        of: input,
                        matching: find.byType(AnimatedContainer),
                      )
                      .first,
                )
                .duration,
            Duration.zero,
          );
        }
      }
      await t.tap(find.byTooltip('Фильтр по важности'));
      await t.pumpAndSettle();
      await t.tap(find.text('Высокая'));
      await t.pumpAndSettle();
      expect(find.text('По этим условиям задач нет'), findsOneWidget);
      final reset = find.text('Сбросить фильтры');
      await t.ensureVisible(reset);
      await t.pumpAndSettle();
      expect(reset.hitTestable(), findsOneWidget);
      await t.tap(reset);
      await t.pumpAndSettle();
      expect(find.text(title.trim()), findsOneWidget);
      expect(t.takeException(), isNull);
    }),
  );
  Future<void> chord(
    WidgetTester t,
    LogicalKeyboardKey key, {
    bool shift = false,
  }) async {
    await t.sendKeyDownEvent(LogicalKeyboardKey.controlLeft);
    if (shift) await t.sendKeyDownEvent(LogicalKeyboardKey.shiftLeft);
    await t.sendKeyEvent(key);
    if (shift) await t.sendKeyUpEvent(LogicalKeyboardKey.shiftLeft);
    await t.sendKeyUpEvent(LogicalKeyboardKey.controlLeft);
    await t.pumpAndSettle();
  }

  final body = find.byKey(const ValueKey('note-body-input'));
  final capture = find.byKey(const ValueKey('idea-input'));
  final path = find.byKey(const ValueKey('idea-note-path'));
  final writeNote = find.byKey(const ValueKey('write-note'));
  final pane = find.byKey(const ValueKey('lab-tree-pane'));

  testWidgets(
    'Escape restores the focused Home row after the overlay inspector',
    (t) => shell(t, (store) async {
      store.document.data['tasks'].add(
        createListTask(store.document, 'home', 'Тираж', DateTime.now()),
      );
      t.view.physicalSize = const Size(800, 740);
      await t.tap(find.byTooltip('Дом'));
      await t.pumpAndSettle();
      final row = Focus.of(t.element(find.text('Тираж')));
      row.requestFocus();
      await t.pumpAndSettle();
      expect(row.hasPrimaryFocus, isTrue);
      await t.sendKeyEvent(LogicalKeyboardKey.enter);
      await t.pump(kDoubleTapTimeout);
      await t.pumpAndSettle();
      final inspector = find.byType(TaskInspector);
      expect(inspector, findsOneWidget);
      expect(row.canRequestFocus, isFalse);
      bool inPanel() =>
          FocusManager.instance.primaryFocus?.context
              ?.findAncestorWidgetOfExactType<TaskInspector>() !=
          null;
      expect(inPanel(), isTrue, reason: 'Opening the panel');
      await t.sendKeyEvent(LogicalKeyboardKey.tab);
      await t.pumpAndSettle();
      expect(row.hasFocus, isFalse);
      expect(inPanel(), isTrue, reason: 'Tab inside the panel');
      await t.sendKeyEvent(LogicalKeyboardKey.escape);
      await t.pumpAndSettle();
      expect(inspector, findsNothing);
      expect(row.hasPrimaryFocus, isTrue);
    }),
  );

  testWidgets(
    'Search preserves the Home insertion point and the first key appends',
    (t) => shell(t, (store) async {
      await t.tap(find.byTooltip('Дом'));
      await t.pumpAndSettle();
      final input = find.byType(TextField).first;
      await t.enterText(input, 'Обложка');
      final controller = t.widget<TextField>(input).controller!;
      const caret = TextSelection.collapsed(offset: 7);
      controller.selection = caret;
      await chord(t, LogicalKeyboardKey.keyK);
      await t.sendKeyEvent(LogicalKeyboardKey.escape);
      await t.pumpAndSettle();
      expect(controller.selection, caret);
      t.testTextInput.updateEditingValue(
        controller.value.replaced(controller.selection, '!'),
      );
      await t.pump();
      expect(controller.text, 'Обложка!');
    }),
  );

  Future<JsonObject> captureFromTask(
    WidgetTester t,
    WorkspaceStore store,
  ) async {
    final task = createListTask(
      store.document,
      'home',
      'Пробный тираж',
      DateTime.now(),
    );
    store.document.data['tasks'].add(task);
    await t.tap(find.byTooltip('Дом'));
    await t.pumpAndSettle();
    await t.tap(find.text('Пробный тираж'), kind: PointerDeviceKind.mouse);
    await t.pump(const Duration(milliseconds: 320));
    await t.pumpAndSettle();
    expect(find.byType(TaskInspector), findsOneWidget);
    final description = find.byWidgetPredicate(
      (w) => w is TextField && w.decoration?.hintText == 'Добавить описание',
    );
    expect(description, findsOneWidget);
    await t.enterText(description, 'На бумаге');
    t.widget<TextField>(description).controller!.selection =
        const TextSelection(baseOffset: 3, extentOffset: 7);
    await chord(t, LogicalKeyboardKey.keyM, shift: true);
    expect(t.widget<TextField>(capture).focusNode!.hasFocus, isTrue);
    await t.enterText(capture, 'Подобрать цвет');
    return task;
  }

  testWidgets(
    'Cancel keeps the thought and restores the task selection without creating a note',
    (t) => shell(t, (store) async {
      final task = await captureFromTask(t, store);
      await chord(t, LogicalKeyboardKey.enter);
      await t.sendKeyEvent(LogicalKeyboardKey.escape);
      await t.pumpAndSettle();
      expect(path, findsNothing);
      expect(t.widget<TextField>(capture).focusNode!.hasFocus, isTrue);
      await t.tap(find.text('К задаче'));
      await t.pumpAndSettle();
      expect(
        t.widget<TaskInspector>(find.byType(TaskInspector)).task,
        same(task),
      );
      final editor = t.widget<TextField>(
        find.byWidgetPredicate(
          (w) =>
              w is TextField && w.decoration?.hintText == 'Добавить описание',
        ),
      );
      expect(editor.focusNode!.hasFocus, isTrue);
      expect(
        editor.controller!.selection,
        const TextSelection(baseOffset: 3, extentOffset: 7),
      );
      await chord(t, LogicalKeyboardKey.keyM, shift: true);
      expect(t.widget<TextField>(capture).controller!.text, 'Подобрать цвет');
      expect(store.document.data['projects'].single['notes'], isEmpty);
      expect(store.document.data['ideas'], isEmpty);
    }),
  );

  testWidgets(
    'A repeated submission produces one note, and a replaced task cannot receive the return',
    (t) => shell(t, (store) async {
      final task = await captureFromTask(t, store);
      await chord(t, LogicalKeyboardKey.enter);
      final submit = t.widget<TextField>(path).onSubmitted!;
      submit('');
      submit('');
      await t.pumpAndSettle();
      expect(body, findsOneWidget);
      expect(store.document.data['projects'].single['notes'], hasLength(1));
      expect(store.document.data['ideas'], isEmpty);
      store.document.data['tasks'][0] = <String, dynamic>{
        ...task,
        'title': 'Другое дело',
      };
      await t.tap(find.text('К задаче'));
      await t.pumpAndSettle();
      expect(find.byType(TaskInspector), findsNothing);
      expect(capture, findsOneWidget);
      expect(find.textContaining('Исходная вкладка'), findsOneWidget);
    }),
  );

  testWidgets(
    'Switching tabs mid-thought keeps the exact second Home tab and draft',
    (t) => shell(t, (store) async {
      final firstInput = find.byType(TextField).first;
      await t.enterText(firstInput, 'Второй список');
      await chord(t, LogicalKeyboardKey.keyM, shift: true);
      await t.enterText(capture, 'Не потерять');
      await chord(t, LogicalKeyboardKey.digit1);
      await t.enterText(firstInput, 'Первый список');
      await chord(t, LogicalKeyboardKey.digit3);
      expect(t.widget<TextField>(capture).controller!.text, 'Не потерять');
      await t.tap(writeNote);
      await t.pumpAndSettle();
      await t.tap(find.text('Создать и открыть'));
      await t.pumpAndSettle();
      await t.tap(find.text('К списку'));
      await t.pumpAndSettle();
      final tabs = store.localTabs[store.document.data['activeWs']];
      expect(tabs['active'], 1);
      expect(tabs['tabs'], hasLength(4));
      expect(t.widget<TextField>(firstInput).controller!.text, 'Второй список');
      expect(t.widget<TextField>(firstInput).focusNode!.hasFocus, isTrue);
      await chord(t, LogicalKeyboardKey.digit1);
      expect(t.widget<TextField>(firstInput).controller!.text, 'Первый список');
    }, twoHomes: true),
  );

  testWidgets(
    'A task on Overview leaves the same capture usable under a narrow inspector',
    (t) => shell(t, (store) async {
      final data = store.document.data;
      final task = <String, dynamic>{
        'id': 'mine',
        'title': 'Репетиция',
        'projectId': data['projects'].single['id'],
        'status': 'todo',
        'assignee': 'me',
        'subs': [],
        'comments': [],
      };
      data['tasks'].add(task);
      await t.tap(find.byTooltip('Задачи'));
      await t.pumpAndSettle();
      await t.tap(find.byTooltip('Обзор'));
      await t.pumpAndSettle();
      await t.tap(find.text('Репетиция'));
      await t.pumpAndSettle();
      expect(find.byType(TaskInspector), findsOneWidget);
      t.view.physicalSize = const Size(720, 690);
      await t.pumpAndSettle();
      await chord(t, LogicalKeyboardKey.keyM, shift: true);
      expect(writeNote.hitTestable(), findsOneWidget);
      expect(find.byType(TaskInspector), findsNothing);
      await t.tap(find.text('К задаче'));
      await t.pumpAndSettle();
      expect(
        t.widget<TaskInspector>(find.byType(TaskInspector)).task,
        same(task),
      );
      expect(store.localTabs[data['activeWs']]['tabs'], hasLength(1));
    }),
  );

  testWidgets(
    'The receipt opens the same note and returns after a tab switch',
    (t) => shell(t, (store) async {
      final task = await captureFromTask(t, store);
      await t.tap(find.byTooltip('Куда записать'));
      await t.pumpAndSettle();
      await t.tap(studioInMenu);
      await t.pumpAndSettle();
      await t.tap(capture);
      await t.testTextInput.receiveAction(TextInputAction.done);
      await t.pumpAndSettle();
      expect(find.text('Заметка в проекте «Студия»'), findsOneWidget);
      await t.tap(find.text('Открыть'));
      await t.pumpAndSettle();
      expect(t.widget<TextField>(body).controller!.text, 'Подобрать цвет');
      await chord(t, LogicalKeyboardKey.digit2);
      await chord(t, LogicalKeyboardKey.digit3);
      await t.tap(find.text('К задаче'));
      await t.pumpAndSettle();
      expect(
        t.widget<TaskInspector>(find.byType(TaskInspector)).task,
        same(task),
      );
      expect(store.document.data['projects'].single['notes'], hasLength(1));
      expect(
        store.localTabs[store.document.data['activeWs']]['tabs'],
        hasLength(3),
      );
    }),
  );

  testWidgets(
    'Inbox to named note in a nested folder, save, return and reuse the exact editor',
    (t) => shell(t, (store) async {
      final data = store.document.data;
      final project = data['projects'].single as JsonObject;
      project['labFolders'] = [
        <String, dynamic>{'id': 'work', 'name': 'Работа'},
        <String, dynamic>{'id': 'press', 'name': 'Печать', 'parentId': 'work'},
      ];
      const saved = 'Смета тиража';
      await t.enterText(capture, saved);
      await t.testTextInput.receiveAction(TextInputAction.done);
      await t.pumpAndSettle();
      await t.enterText(capture, 'Другой черновик');
      await t.tap(find.byKey(const ValueKey('idea-note-0')));
      await t.pumpAndSettle();
      await t.enterText(
        find.byKey(const ValueKey('idea-note-title')),
        'Бумага',
      );
      await t.enterText(path, 'Печать');
      await t.pumpAndSettle();
      expect(find.text('Студия / Работа / Печать'), findsOneWidget);
      await t.testTextInput.receiveAction(TextInputAction.search);
      await t.pumpAndSettle();
      expect(data['ideas'], isEmpty);
      final note = project['notes'].single;
      expect(note['title'], 'Бумага');
      expect(note['folderId'], 'press');
      expect(note['body'], saved);
      final editor = t.widget<TextField>(body);
      expect(editor.focusNode!.hasFocus, isTrue);
      expect(editor.controller!.selection.extentOffset, saved.length);
      await t.enterText(body, '$saved\n\n- [[План]]');
      await chord(t, LogicalKeyboardKey.keyS);
      expect(find.text('Сохранено'), findsOneWidget);
      await t.tap(find.text('К мыслям'));
      await t.pumpAndSettle();
      expect(t.widget<TextField>(capture).controller!.text, 'Другой черновик');
      await t.tap(find.text('Бумага').last);
      await t.pumpAndSettle();
      expect(t.widget<TextField>(body).controller, same(editor.controller));
      expect(note['body'], '$saved\n\n- [[План]]');
      expect(project['notes'], hasLength(1));
      expect(store.localTabs[data['activeWs']]['tabs'], hasLength(2));
      expect(t.takeException(), isNull);
    }),
  );

  testWidgets(
    'Quick note shortcut, cancel, keyboard target and project origin',
    (t) => shell(t, (store) async {
      final project = store.document.data['projects'].single;
      project['labFolders'] = [
        <String, dynamic>{'id': 'work', 'name': 'Работа'},
      ];
      await t.enterText(capture, 'Письмо');
      await chord(t, LogicalKeyboardKey.enter);
      expect(path, findsOneWidget);
      await t.sendKeyEvent(LogicalKeyboardKey.escape);
      await t.pumpAndSettle();
      expect(t.widget<TextField>(capture).controller!.text, 'Письмо');
      expect(project['notes'], isEmpty);
      await t.tap(writeNote);
      await t.pumpAndSettle();
      await t.sendKeyEvent(LogicalKeyboardKey.arrowDown);
      await t.pumpAndSettle();
      await t.tap(find.text('Создать и открыть'));
      await t.pumpAndSettle();
      expect(project['notes'].single['folderId'], 'work');
      await chord(t, LogicalKeyboardKey.keyM, shift: true);
      expect(t.widget<TextField>(capture).focusNode!.hasFocus, isTrue);
      await t.enterText(capture, 'Продолжение');
      await chord(t, LogicalKeyboardKey.enter);
      await t.tap(find.text('Создать и открыть'));
      await t.pumpAndSettle();
      expect(project['notes'], hasLength(2));
      expect(project['notes'].last['folderId'], 'work');
      expect(project['notes'].last['id'], isNot(project['notes'].first['id']));
    }),
  );

  testWidgets(
    'Recent and pinned notes, drawer width, focus mode and selection keep a single document',
    (t) => shell(t, (store) async {
      final data = store.document.data;
      await t.enterText(capture, 'Первая');
      await t.tap(writeNote);
      await t.pumpAndSettle();
      await t.tap(find.text('Создать и открыть'));
      await t.pumpAndSettle();
      final note = data['projects'].single['notes'].single;
      final editor = t.widget<TextField>(body);
      await t.enterText(body, 'Текст и фокус');
      editor.controller!.selection = const TextSelection.collapsed(offset: 4);
      await t.sendKeyEvent(LogicalKeyboardKey.f8);
      await t.pumpAndSettle();
      expect(pane, findsNothing);
      expect(t.widget<TextField>(body).controller, same(editor.controller));
      expect(editor.controller!.selection.extentOffset, 4);
      await t.sendKeyEvent(LogicalKeyboardKey.escape);
      await t.pumpAndSettle();
      expect(pane, findsOneWidget);
      await t.tap(find.text('Готово'));
      await t.pumpAndSettle();
      expect(note['body'], 'Текст и фокус');
      await t.tap(find.byTooltip('Закрепить заметку'));
      await t.pumpAndSettle();
      for (final view in ['pins', 'recent']) {
        await t.tap(find.byKey(ValueKey('library-$view')));
        await t.pumpAndSettle();
        expect(find.byKey(ValueKey('browse-${note['id']}')), findsOneWidget);
      }
      await t.tap(find.byKey(const ValueKey('lab-location')));
      await t.pumpAndSettle();
      expect(find.byKey(ValueKey('browse-${note['id']}')), findsNothing);
      await t.drag(
        find.byKey(const ValueKey('lab-resize')),
        const Offset(94, 0),
      );
      await t.pumpAndSettle();
      final width = t.getSize(pane).width;
      expect(width, greaterThan(264));
      await t.tap(find.byTooltip('Скрыть дерево'));
      await t.pumpAndSettle();
      final tab = store.localTabs[data['activeWs']]['tabs'].last;
      expect(tab['lab'], {'width': width.round(), 'hidden': true});
      expect(tab.toString(), isNot(contains('Текст и фокус')));
      await chord(t, LogicalKeyboardKey.keyF);
      expect(t.getSize(pane).width, width);
      expect(t.takeException(), isNull);
    }),
  );

  testWidgets(
    'Note handoff keeps the real body editable at 800 px and 150 percent',
    (t) => shell(t, (store) async {
      t.view.physicalSize = const Size(800, 650);
      await t.pumpAndSettle();
      await t.tap(find.byTooltip('Масштаб интерфейса'));
      await t.pumpAndSettle();
      await t.tap(
        find.byWidgetPredicate(
          (w) => w is CheckedPopupMenuItem<int> && w.value == 150,
        ),
      );
      await t.pumpAndSettle();
      await chord(t, LogicalKeyboardKey.keyM, shift: true);
      await t.enterText(capture, 'Узкое окно');
      await t.tap(writeNote);
      await t.pumpAndSettle();
      await t.tap(find.text('Создать и открыть'));
      await t.pumpAndSettle();
      await t.enterText(body, 'Выбранная строка');
      final controller = t.widget<TextField>(body).controller!;
      controller.selection = const TextSelection(
        baseOffset: 2,
        extentOffset: 7,
      );
      for (final dpi in [1.0, 1.25, 1.5]) {
        t.view.devicePixelRatio = dpi;
        t.view.physicalSize = const Size(800, 650) * dpi;
        await t.pumpAndSettle();
        await chord(t, LogicalKeyboardKey.keyF);
        expect(pane, findsOneWidget);
        await t.tap(find.byTooltip('Скрыть дерево'));
        await t.pumpAndSettle();
        expect(t.widget<TextField>(body).controller, same(controller));
        expect(controller.selection.baseOffset, 2);
        expect(controller.selection.extentOffset, 7);
        expect(find.text('Готово').hitTestable(), findsOneWidget);
        expect(t.takeException(), isNull);
      }
      await t.tap(find.text('Готово'));
      await t.pumpAndSettle();
      expect(
        store.document.data['projects'].single['notes'].single['body'],
        'Выбранная строка',
      );
    }),
  );
  testWidgets(
    'Wide reading outline jumps by source position and restores document top',
    (t) => shell(t, (store) async {
      t.view.physicalSize = const Size(1919, 1021);
      await t.pumpAndSettle();
      await t.enterText(capture, 'Рабочие материалы');
      await t.tap(writeNote);
      await t.pumpAndSettle();
      await t.tap(find.text('Создать и открыть'));
      await t.pumpAndSettle();
      final source =
          '## План\n${'Материалы\n' * 90}## План\nПроверка главы\n${'Конец\n' * 40}';
      await t.enterText(body, source);
      await t.tap(find.text('Готово'));
      await t.pumpAndSettle();
      final last = find.byKey(const ValueKey('reader-section-91'));
      expect(last.hitTestable(), findsOneWidget);
      await t.tap(last);
      await t.pumpAndSettle();
      await t.tap(find.text('Редактировать'));
      await t.pumpAndSettle();
      expect(
        t.widget<TextField>(body).controller!.selection.baseOffset,
        source.lastIndexOf('## План'),
      );
      await t.tap(find.text('Готово'));
      await t.pumpAndSettle();
      await t.tap(find.byTooltip('К началу заметки'));
      await t.pumpAndSettle();
      await t.tap(find.text('Редактировать'));
      await t.pumpAndSettle();
      expect(t.widget<TextField>(body).controller!.selection.baseOffset, 0);
      expect(t.takeException(), isNull);
    }),
  );

  testWidgets(
    'Folder creation beyond the first lazy viewport shows and selects its real destination',
    (t) => shell(t, (store) async {
      final project = store.document.data['projects'].single;
      project['notes'] = [
        for (int i = 0; i < 130; i++)
          <String, dynamic>{
            'id': 'n$i',
            'title': 'Заметка $i',
            'body': 'Текст',
            'updated': i,
          },
      ];
      await t.enterText(capture, 'В начале');
      await t.tap(writeNote);
      await t.pumpAndSettle();
      await t.tap(find.text('Создать и открыть'));
      await t.pumpAndSettle();
      await t.tap(find.byTooltip('Новая папка'));
      await t.pumpAndSettle();
      final inline = find.byKey(const ValueKey('lab-inline-rename'));
      expect(inline.hitTestable(), findsOneWidget);
      await t.enterText(inline, 'Готовые');
      await t.testTextInput.receiveAction(TextInputAction.done);
      await t.pumpAndSettle();
      expect(find.text('В папке · Готовые'), findsOneWidget);
      await chord(t, LogicalKeyboardKey.keyN);
      expect(
        project['notes'].last['folderId'],
        project['labFolders'].single['id'],
      );
      expect(t.takeException(), isNull);
    }),
  );

  testWidgets(
    'File and graph views preserve text selection and return editor focus',
    (t) => shell(t, (store) async {
      await t.enterText(capture, 'Сохранить текст');
      await t.tap(writeNote);
      await t.pumpAndSettle();
      await t.tap(find.text('Создать и открыть'));
      await t.pumpAndSettle();
      await t.enterText(body, 'Текст перед переключением');
      final controller = t.widget<TextField>(body).controller!;
      controller.selection = const TextSelection(
        baseOffset: 2,
        extentOffset: 7,
      );
      for (final section in ['Файлы', 'Карта связей']) {
        expect(find.text(section).hitTestable(), findsOneWidget);
        await t.tap(find.text(section));
        await t.pumpAndSettle();
        await t.tap(find.text('Материалы'));
        await t.pumpAndSettle();
        final field = t.widget<TextField>(body);
        expect(field.controller, same(controller));
        expect(
          controller.selection,
          const TextSelection(baseOffset: 2, extentOffset: 7),
        );
        expect(field.focusNode!.hasFocus, isTrue);
      }
      expect(controller.text, 'Текст перед переключением');
      expect(t.takeException(), isNull);
    }),
  );

  testWidgets(
    'Promoting a linked idea preserves the live source and unsent input',
    (t) => shell(t, (store) async {
      final data = store.document.data;
      await t.enterText(capture, 'Очередь печати');
      await t.testTextInput.receiveAction(TextInputAction.done);
      await t.pumpAndSettle();
      data['ideaTaskIds'] = ['task-7'];
      await t.enterText(capture, 'Отдельное дело');
      await t.tap(find.byKey(const ValueKey('idea-note-0')));
      await t.pumpAndSettle();
      expect(find.textContaining('останется в «Обзоре»'), findsOneWidget);
      await t.tap(find.text('Создать и открыть'));
      await t.pumpAndSettle();
      expect(data['ideaTaskIds'], ['task-7']);
      expect(data['ideas'], ['Очередь печати']);
      expect(data['projects'].single['notes'].single['body'], 'Очередь печати');
      await t.tap(find.text('К мыслям'));
      await t.pumpAndSettle();
      expect(t.widget<TextField>(capture).controller!.text, 'Отдельное дело');
    }),
  );
}
