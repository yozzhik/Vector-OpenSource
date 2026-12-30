import 'dart:async';
import 'dart:io';

import 'package:flutter/gestures.dart' show kSecondaryMouseButton;
import 'package:vector/app/app_page.dart';
import 'package:vector/app/search/search_entries.dart';
import 'package:vector/app/working_tabs.dart';
import 'package:vector/domain/task_source.dart';

import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:vector/data/vector_document.dart';
import 'package:vector/data/workspace_store.dart';
import 'package:vector/features/settings/data_settings.dart';
import 'package:vector/features/tasks/task_appearance.dart';
import 'package:vector/features/tasks/mine_page.dart';
import 'package:vector/shared/vector_palette.dart';
import 'package:vector/features/calendar/events_page.dart';
import 'package:vector/features/tasks/task_list_page.dart';
import 'package:vector/main.dart';
import 'package:vector/shared/calendar_date.dart';
import 'package:vector/shared/vector_dialog.dart';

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
  Future<void> saveTaskColumnRatio(double value) async {
    localTabs[document.data['activeWs']]['taskColumnRatio'] = value;
  }

  @override
  Future<void> saveTaskAppearance(JsonObject value) async {
    await pending?.future;
    (localTabs[document.data['activeWs']] ??=
            <String, dynamic>{})['taskAppearance'] =
        value;
  }

  @override
  Future<void> changeSidebar(void Function(Set<String>) edit) async {
    saves++;
    final hidden = hiddenSidebar;
    edit(hidden);
    await pending?.future;
    localTabs[document.data["activeWs"]] = {"sidebarHidden": hidden.toList()};
  }
}

void main() {
  void screen(WidgetTester t, double ratio) {
    t.view.devicePixelRatio = ratio;
    t.view.physicalSize = const Size(800, 650);
    t.platformDispatcher.accessibilityFeaturesTestValue =
        const FakeAccessibilityFeatures(disableAnimations: true);
    addTearDown(() {
      t.view.resetDevicePixelRatio();
      t.view.resetPhysicalSize();
      t.platformDispatcher.clearAccessibilityFeaturesTestValue();
    });
  }

  test('Due detail respects civil dates, completion and invalid input', () {
    String? detail(String due, {bool done = false}) =>
        taskDueDetail(due, '2028-03-01', done: done);
    expect(detail('2028-02-28'), 'Просрочено · 2 дн.');
    expect(detail('2028-02-29', done: true), 'Вторник');
    expect(detail('2028-03-01'), 'Среда');
    for (final value in ['', '2028-02-30', '2028-03-01T22:00:00Z']) {
      expect(detail(value), isNull);
    }
    expect(
      taskDueDetail('2026-03-28', '2026-03-30', done: false),
      'Просрочено · 2 дн.',
    );
    expect(
      taskDueDetail('2026-12-31', '2027-01-01', done: false),
      'Просрочено · 1 дн.',
    );
    const normal = TaskAppearance();
    expect(normal.divider(true), BorderSide.none);
    expect(normal.divider(false), isNot(BorderSide.none));
    expect(const TaskAppearance(lines: false).divider(false), BorderSide.none);
    expect(
      const TaskAppearance(lines: true).divider(true),
      isNot(BorderSide.none),
    );
    final c = VectorTheme.dark.color;
    for (final tone in [
      VectorColor.text2,
      VectorColor.text3,
      VectorColor.danger,
      VectorColor.accent,
    ]) {
      final surface = Color.alphaBlend(
        c(
          tone == VectorColor.danger
              ? VectorColor.dangerSoft
              : tone == VectorColor.accent
              ? VectorColor.accentSoft
              : VectorColor.bg4,
        ),
        c(VectorColor.cardBg),
      );
      expect(
        (c(tone).computeLuminance() + .05) / (surface.computeLuminance() + .05),
        greaterThanOrEqualTo(4.5),
      );
    }
  });

  test(
    'Appearance and sidebar saves compose and reset independently',
    () async {
      final dir = await Directory.systemTemp.createTemp('vector-appearance-');
      addTearDown(() => dir.delete(recursive: true));
      final store = await WorkspaceStore.open(dir);
      final id = store.document.data['activeWs'] as String;
      final session = WorkingTabs()..visit((page: AppPage.mine, id: null));
      session.active.taskView
        ..query = 'Монтаж'
        ..tiles = true;
      store.rememberTabs(id, session.encode());
      await Future.wait([
        store.setSidebarVisible('chat', false),
        store.saveTaskAppearance(
          const TaskAppearance(detailed: true, lines: false).encode(),
        ),
      ]);
      store.rememberTabs(id, session.encode());
      await store.close();
      final reopened = await WorkspaceStore.open(dir);
      try {
        final saved = TaskAppearance.read(reopened);
        expect(saved.detailed, isTrue);
        expect(saved.lines, isFalse);
        expect(reopened.hiddenSidebar, {'chat'});
        final tabs = WorkingTabs(
          saved: reopened.localTabs[id],
          index: RouteIndex(reopened.document.data),
        );
        expect(tabs.active.taskView.query, 'Монтаж');
        expect(tabs.active.taskView.tiles, isTrue);
        await reopened.selectSpace('other', createName: 'Второе');
        expect(TaskAppearance.read(reopened).isDefault, isTrue);
        await reopened.selectSpace(id);
        await reopened.changeSidebar((ids) => ids.clear());
        expect(TaskAppearance.read(reopened).detailed, isTrue);
        await reopened.setSidebarVisible('mine', false);
        await reopened.saveTaskAppearance(const TaskAppearance().encode());
        expect(reopened.hiddenSidebar, {'mine'});
        expect(TaskAppearance.read(reopened).isDefault, isTrue);
      } finally {
        await reopened.close();
      }
    },
  );

  for (final ratio in [1.0, 1.5]) {
    testWidgets('Task preview, keyboard, write error and reset at $ratio', (
      t,
    ) async {
      screen(t, ratio);
      final store = _Store();
      store.localTabs[store.document.data['activeWs']] = <String, dynamic>{
        'sidebarHidden': ['projects'],
      };
      final before = store.document.encode();
      await t.pumpWidget(
        MaterialApp(
          home: Scaffold(body: DataSettings(store: store)),
        ),
      );
      await t.pumpAndSettle();
      expect(find.text('Просрочено · 2 дн.'), findsNothing);
      final first = find.text('Одна строка');
      await t.ensureVisible(first);
      await t.tap(first);
      await t.pumpAndSettle();
      Focus.of(t.element(first)).requestFocus();
      await t.pump();
      await t.sendKeyEvent(LogicalKeyboardKey.tab);
      await t.pumpAndSettle();
      await t.sendKeyEvent(LogicalKeyboardKey.enter);
      await t.pumpAndSettle();
      expect(find.text('Просрочено · 2 дн.'), findsOneWidget);
      await t.tap(find.text('Вкл.'));
      await t.pumpAndSettle();
      expect(TaskAppearance.read(store).lines, isTrue);
      store.pending = Completer<void>();
      await t.tap(find.text('Выкл.'));
      await t.pump();
      store.pending!.completeError(StateError('PRIVATE'));
      await t.pumpAndSettle();
      expect(TaskAppearance.read(store).lines, isTrue);
      expect(
        find.textContaining('Не удалось сохранить вид задач'),
        findsOneWidget,
      );
      expect(find.textContaining('PRIVATE'), findsNothing);
      store.pending = null;
      final reset = find.byKey(const ValueKey('task-appearance-reset'));
      await t.ensureVisible(reset);
      await t.tap(reset);
      await t.pumpAndSettle();
      expect(TaskAppearance.read(store).isDefault, isTrue);
      expect(store.hiddenSidebar, {'projects'});
      expect(store.document.encode(), before);
      expect(t.takeException(), isNull);
    });
  }

  testWidgets('Touch preview and reset only the project column width', (
    t,
  ) async {
    screen(t, 1);
    final store = _Store();
    final session = <String, dynamic>{
      'taskAppearance': {'lines': true},
      'stageRail': ['p'],
      'taskColumnRatio': .45,
    };
    store.localTabs[store.document.data['activeWs']] = session;
    await t.pumpWidget(
      MaterialApp(
        home: Scaffold(body: DataSettings(store: store)),
      ),
    );
    await t.pumpAndSettle();
    final slider = find.byType(Slider);
    await t.ensureVisible(slider);
    await t.pumpAndSettle();
    await t.drag(slider, const Offset(85, 0));
    await t.pumpAndSettle();
    expect(session['taskColumnRatio'], greaterThan(.45));
    final reset = find.byTooltip('Сбросить только ширину');
    await t.ensureVisible(reset);
    await t.tap(reset);
    await t.pumpAndSettle();
    expect(session['taskColumnRatio'], .72);
    expect(session['stageRail'], ['p']);
    expect(session['taskAppearance'], {'lines': true});
  });
  testWidgets(
    'List and tiles share detailed dates with 150% text, preserving source and filters',
    (t) async {
      screen(t, 1);
      final store = _Store();
      final data = store.document.data;
      data['tasks'] = [
        <String, dynamic>{
          'id': 'p',
          'title': 'Монтаж черновика',
          'status': 'todo',
          'list': 'personal',
          'assignee': 'me',
          'due': '2001-01-01',
        },
      ];
      final before = store.document.encode();
      final view = TaskViewState()..query = 'Монтаж';
      for (final tiles in [false, true]) {
        view.tiles = tiles;
        store.localTabs[data['activeWs']] = <String, dynamic>{
          'taskAppearance': {'detailed': true, 'lines': tiles},
        };
        await t.pumpWidget(
          MaterialApp(
            home: Scaffold(
              body: MediaQuery(
                data: MediaQueryData(
                  size: const Size(800, 650),
                  textScaler: TextScaler.linear(1.5),
                ),
                child: MinePage(
                  store: store,
                  state: view,
                  onRowChange: () {},
                  openTask: (_) {},
                  openSource: (_) {},
                  revision: 0,
                ),
              ),
            ),
          ),
        );
        await t.pumpAndSettle();
        final date = find.byType(TaskDueLabel);
        expect(date, findsOneWidget);
        expect(t.widget<TaskDueLabel>(date).tiles, tiles);
        expect(find.text('1 янв 2001'), findsOneWidget);
        expect(find.textContaining('дн.'), findsOneWidget);
        expect(view.query, 'Монтаж');
        expect(store.document.encode(), before);
        expect(t.takeException(), isNull);
      }
    },
  );

  test('Sidebar visibility survives a restart and is local to the space and profile', () async {
    final dir = await Directory.systemTemp.createTemp('vector-sidebar-');
    addTearDown(() => dir.delete(recursive: true));
    final store = await WorkspaceStore.open(dir);
    final id = store.document.data['activeWs'] as String;
    final data = store.document.data;
    data['projects'].add(<String, dynamic>{
      'id': 'p',
      'title': 'Монтаж',
      'members': ['me'],
      'notes': [
        <String, dynamic>{
          'id': 'n',
          'title': 'Запись',
          'body': 'Цитата',
          'files': ['clip.wav'],
        },
      ],
    });
    data['customTabs'].addAll([
      for (final key in ['mine', 't2'])
        <String, dynamic>{
          'id': key,
          'type': 'note',
          'title': 'План',
          'body': 'Текст',
        },
    ]);
    await store.save();
    final original = await File.fromUri(dir.uri.resolve('workspace.json'))
        .readAsString();
    final route = (page: AppPage.tab, id: 'mine');
    final tabs = WorkingTabs()..visit(route);
    store.rememberTabs(id, tabs.encode());
    final first = store.setSidebarVisible('tab:mine', false);
    final second = store.setSidebarVisible('projects', false);
    await Future.wait([first, second, store.setSidebarVisible('chat', false)]);
    expect(canReadRoom(data, 'general'), isTrue);
    expect(
      searchEntries(data)
          .any((e) => e.kind == SearchKind.project && e.projectId == 'p'),
      isTrue,
    );
    expect(
      searchEntries(data, openTabs: [route]).any((e) => e.openRoute == route),
      isTrue,
    );
    expect(RouteIndex(data).exists(noteRoute('p', 'n')), isTrue);
    tabs.visit((page: AppPage.settings, id: null));
    store.rememberTabs(id, tabs.encode());
    await store.saveTabs();
    await store.close();
    expect(
      await File.fromUri(dir.uri.resolve('workspace.json')).readAsString(),
      original,
    );
    final reopened = await WorkspaceStore.open(dir);
    try {
      expect(reopened.hiddenSidebar, {'tab:mine', 'projects', 'chat'});
      final loaded = WorkingTabs(
        saved: reopened.localTabs[id],
        index: RouteIndex(reopened.document.data),
      );
      expect(loaded.active.history.back(), isTrue);
      expect(loaded.active.route, route);
      await reopened.selectSpace('other', createName: 'Другой');
      expect(reopened.hiddenSidebar, isEmpty);
      await reopened.setSidebarVisible('mine', false);
      await reopened.selectSpace(id);
      expect(reopened.hiddenSidebar, {'tab:mine', 'projects', 'chat'});
      await reopened.changeSidebar((ids) => ids.clear());
      expect(reopened.hiddenSidebar, isEmpty);
      await reopened.selectSpace('other');
      expect(reopened.hiddenSidebar, {'mine'});
    } finally {
      await reopened.close();
    }
    final other = await WorkspaceStore.open(
      await dir.createTemp('second-profile-'),
    );
    try {
      expect(other.hiddenSidebar, isEmpty);
    } finally {
      await other.close();
    }
  });

  test('Failed local write leaves previous choices and document permissions unchanged', () async {
    final dir = await Directory.systemTemp.createTemp(
      'vector-sidebar-failure-',
    );
    final store = await WorkspaceStore.open(dir);
    try {
      final data = store.document.data;
      data['settings']['hiddenSections'] = [
        'chat',
        'settings',
        'overview',
        'unknown',
      ];
      data['settings']['showProjects'] = false;
      expect(store.hiddenSidebar, {'chat', 'projects'});
      final blocker = await Directory.fromUri(
        dir.uri.resolve('local-tabs.json.tmp'),
      ).create();
      await expectLater(
        store.setSidebarVisible('chat', true),
        throwsA(isA<FileSystemException>()),
      );
      expect(store.hiddenSidebar, {'chat', 'projects'});
      await blocker.delete();
      await store.changeSidebar((ids) => ids.clear());
      expect(store.hiddenSidebar, isEmpty);
      expect(canReadRoom(data, 'general'), isFalse);
      expect(data['settings']['showProjects'], isFalse);
    } finally {
      await store.close();
      await dir.delete(recursive: true);
    }
  });

  for (final wide in [false, true]) {
    testWidgets(
      'Hide active shortcut, preserve draft and restore with keyboard wide=$wide',
      (t) async {
        screen(t, 1);
        if (wide) t.view.physicalSize = const Size(1440, 900);
        final store = _Store();
        final data = store.document.data;
        data['customTabs'] = [
          for (final id in ['mine', 't2'])
            <String, dynamic>{
              'id': id,
              'title': 'Съёмки и монтаж ' * 9,
              'type': 'note',
              'body': 'Цитата',
            },
        ];
        final session = WorkingTabs()
          ..visit((page: AppPage.personal, id: null))
          ..visit((page: AppPage.settings, id: null), background: true);
        store.localTabs[data['activeWs']] = session.encode();
        final before = store.document.encode();
        await t.pumpWidget(MyApp(store: store, enableAutomaticUpdates: false));
        await t.pumpAndSettle();
        await t.enterText(find.byType(TextField).first, 'Записать звук');
        await t.tap(
          find.byTooltip('Личные задачи'),
          buttons: kSecondaryMouseButton,
        );
        await t.pumpAndSettle();
        await t.tap(find.text('Скрыть с панели'));
        await t.pumpAndSettle();
        expect(find.byTooltip('Личные задачи'), findsNothing);
        expect(find.text('Записать звук'), findsOneWidget);
        await t.tap(find.text('Настройки').first);
        await t.pumpAndSettle();
        expect(find.byKey(const ValueKey('sidebar-settings')), findsNothing);
        expect(find.byKey(const ValueKey('sidebar-overview')), findsNothing);
        await t.ensureVisible(find.byKey(const ValueKey('sidebar-tab:mine')));
        await t.pumpAndSettle();
        await t.tap(find.byKey(const ValueKey('sidebar-tab:mine')));
        await t.pumpAndSettle();
        expect(store.hiddenSidebar, {'personal', 'tab:mine'});
        final reset = find.byKey(const ValueKey('sidebar-reset'));
        await t.ensureVisible(reset);
        final focus = find.descendant(of: reset, matching: find.byType(Focus));
        Focus.of(
          t.element(
            find
                .descendant(of: focus, matching: find.text('По умолчанию'))
                .first,
          ),
        ).requestFocus();
        await t.pumpAndSettle();
        await t.sendKeyEvent(LogicalKeyboardKey.enter);
        await t.pumpAndSettle();
        expect(store.hiddenSidebar, isEmpty);
        expect(find.byTooltip('Личные задачи'), findsOneWidget);
        await t.tap(find.text('Личные').first);
        await t.pumpAndSettle();
        expect(find.text('Записать звук'), findsOneWidget);
        expect(store.document.encode(), before);
        expect(t.takeException(), isNull);
      },
    );
  }

  test('Calendar dates stay on their civil day across year, leap day and UTC offsets', () {
    const day = '2027-01-01';
    const old = '2026-12-31';
    expect(shortCalendarDate(day, old), '1 янв 2027');
    expect(shortCalendarDate(day, day), '1 янв');
    expect(shortCalendarDate(old, day), '31 дек 2026');
    expect(shortCalendarDate('2028-02-29', '2028-03-01'), '29 фев');
    for (final raw in [
      '2027-02-29',
      '2026-13-01',
      '',
      'unknown',
      '2027-01-01T00:01:00+14:00',
      '2026-12-31T23:59:00-11:00',
    ]) {
      expect(shortCalendarDate(raw, day), raw);
    }
  });

  testWidgets(
    'Space toggles visibility once, failure restores order and reports a safe error',
    (t) async {
      screen(t, 1.5);
      final store = _Store();
      final hidden = store.document.data['settings']['hiddenSections'] as List;
      hidden.addAll(['chat', 'focus']);
      var changes = 0;
      await t.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: DataSettings(store: store, onChanged: () => changes++),
          ),
        ),
      );
      final mine = find.byKey(const ValueKey('sidebar-mine'));
      // Start on the first sidebar switch, independent of the number of appearance choices.
      await t.ensureVisible(mine);
      Focus.of(
        t.element(find.descendant(of: mine, matching: find.text('Задачи'))),
      ).requestFocus();
      await t.pumpAndSettle();
      expect(
        FocusManager.instance.primaryFocus!.context!
            .findAncestorWidgetOfExactType<InkWell>(),
        isNotNull,
      );
      store.pending = Completer<void>();
      await t.sendKeyEvent(LogicalKeyboardKey.space);
      await t.pump();
      expect(hidden, ['chat', 'focus']);
      await t.tap(mine);
      expect(store.saves, 1);
      store.pending!.completeError(StateError('PRIVATE'));
      await t.pumpAndSettle();
      expect(hidden, ['chat', 'focus']);
      expect(changes, 0);
      expect(
        find.textContaining('Не удалось сохранить видимость'),
        findsOneWidget,
      );
      expect(find.textContaining('PRIVATE'), findsNothing);
      store.pending = null;
      await t.ensureVisible(find.byKey(const ValueKey('sidebar-chat')));
      await t.tap(find.byKey(const ValueKey('sidebar-chat')));
      await t.pumpAndSettle();
      expect(changes, 1);
      expect(store.hiddenSidebar, {'focus'});
      expect(
        VectorDocument.decode(store.document.encode())
            .data['settings']['hiddenSections'],
        ['chat', 'focus'],
      );
      expect(find.textContaining('Не удалось'), findsNothing);
    },
  );

  for (final ratio in [1.25, 1.5]) {
    testWidgets(
      'Long labels, filter reset and draft while grouping at $ratio',
      (t) async {
        screen(t, ratio);
        final store = _Store();
        final data = store.document.data;
        final long = 'Очень длинное русское название без сокращений ' * 6;
        data['members'] = [
          <String, dynamic>{'id': 'owner', 'name': long},
          <String, dynamic>{'id': 'me', 'name': 'Я'},
        ];
        final task = <String, dynamic>{
          'id': 'a',
          'title': long,
          'list': 'home',
          'due': '2027-01-03',
          'assignee': 'owner',
          'priority': 'high',
        };
        data['tasks'] = [task];
        final before = store.document.encode();
        await t.pumpWidget(
          MaterialApp(
            home: Scaffold(
              body: TaskListPage(
                store: store,
                list: 'home',
                revision: 0,
                onOpen: (_) {},
                onRowChange: () {},
              ),
            ),
          ),
        );
        expect(find.textContaining('3 янв'), findsOneWidget);
        await t.enterText(find.byType(TextField), 'Сохранить черновик');
        await t.tap(find.text('По важности'));
        await t.pumpAndSettle();
        expect(find.text('Высокая'), findsOneWidget);
        await t.tap(find.byTooltip('Фильтр по исполнителю'));
        await t.pumpAndSettle();
        await t.tap(find.widgetWithText(CheckedPopupMenuItem<String>, 'Я'));
        await t.pumpAndSettle();
        expect(find.text('Активных дел нет'), findsNothing);
        await t.tap(find.text('Сбросить фильтр'));
        await t.pumpAndSettle();
        expect(find.text('Высокая'), findsOneWidget);
        expect(find.text('Сохранить черновик'), findsOneWidget);
        expect(store.document.encode(), before);
        expect(t.takeException(), isNull);
      },
    );
  }

  for (final list in ['home', 'personal']) {
    testWidgets(
      '$list groups fold by keyboard without losing drafts or changing dates',
      (t) async {
        screen(t, 1.25);
        final store = _Store();
        final data = store.document.data;
        final now = DateTime.now();
        final today = now.toIso8601String().substring(0, 10);
        final yesterday = DateTime(
          now.year,
          now.month,
          now.day - 1,
        ).toIso8601String().substring(0, 10);
        JsonObject task(
          String id,
          String title,
          String? due, {
          int? completed,
        }) => {
          'id': id,
          'title': title,
          'list': list,
          'due': due,
          'priority': 'med',
          'status': completed == null ? 'todo' : 'done',
          'completed': completed,
        };
        data['settings']['hideDone'] = false;
        data['tasks'] = [
          task('a', 'Отправить макет', today),
          task(
            'b',
            'Проверить текст',
            yesterday,
            completed: now.millisecondsSinceEpoch,
          ),
          task('c', 'Созвониться', null),
          task('d', 'Утвердить смету', yesterday, completed: 1),
        ];
        final before = store.document.encode();
        await t.pumpWidget(
          AppearanceScope(
            value: const VectorAppearance(tintedGroups: true),
            child: MaterialApp(
              home: Scaffold(
                body: TaskListPage(
                  store: store,
                  list: list,
                  revision: 0,
                  onOpen: (_) {},
                  onRowChange: () {},
                ),
              ),
            ),
          ),
        );
        Finder group(String name) => find.byKey(ValueKey('list-group-$name'));
        final heading = group('Сегодня');
        expect(
          group('Просрочено'),
          list == 'home' ? findsNothing : findsOneWidget,
        );
        expect(
          find.descendant(
            of: heading,
            matching: find.text(list == 'home' ? '2' : '1'),
          ),
          findsOneWidget,
        );
        expect(find.text('Утвердить смету'), findsNothing);
        await t.enterText(find.byType(TextField), 'Сохранить эту строку');
        await t.tap(heading);
        await t.pumpAndSettle();
        expect(find.text('Отправить макет'), findsNothing);
        expect(
          find.text('Проверить текст'),
          list == 'home' ? findsNothing : findsOneWidget,
        );
        expect(find.text('Созвониться'), findsOneWidget);
        await t.tap(find.text('По важности'));
        await t.pumpAndSettle();
        expect(find.text('Отправить макет'), findsOneWidget);
        await t.tap(find.text('По датам'));
        await t.pumpAndSettle();
        expect(find.text('Отправить макет'), findsNothing);
        final icon = find.descendant(of: heading, matching: find.byType(Icon));
        Focus.of(t.element(icon)).requestFocus();
        await t.pumpAndSettle();
        await t.sendKeyEvent(LogicalKeyboardKey.enter);
        await t.pumpAndSettle();
        expect(find.text('Отправить макет'), findsOneWidget);
        await t.tap(group('Выполнено'));
        await t.pumpAndSettle();
        expect(find.text('Утвердить смету'), findsOneWidget);
        expect(find.text('Сохранить эту строку'), findsOneWidget);
        expect(store.document.encode(), before);
        expect(t.takeException(), isNull);
      },
    );
  }

  testWidgets('Agenda switches to Russian days, leaving event data unchanged', (
    t,
  ) async {
    screen(t, 1.5);
    final store = _Store();
    final today = DateTime.now().toIso8601String().substring(0, 10);
    final event = <String, dynamic>{
      'id': 'e',
      'title': 'Монтаж',
      'start': today,
      'end': today,
    };
    store.document.data['events'] = [event];
    final before = store.document.encode();
    await t.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: EventsPage(store: store, openTask: (_) {}, revision: 0),
        ),
      ),
    );
    await t.tap(find.text('Список'));
    await t.pumpAndSettle();
    expect(find.byKey(ValueKey('calendar-agenda-day:$today')), findsOneWidget);
    expect(find.text(shortCalendarDate(today, today)), findsWidgets);
    expect(find.text('Монтаж'), findsWidgets);
    expect(find.textContaining('Не указано'), findsWidgets);
    expect(find.textContaining(today), findsNothing);
    await t.tap(find.text('Месяц'));
    await t.pumpAndSettle();
    expect(store.document.encode(), before);
  });

  testWidgets(
    'One project creation entry, Esc and unsubmitted input across tabs',
    (t) async {
      screen(t, 1);
      final store = _Store();
      store.localTabs[store.document.data['activeWs']] = {
        'active': 0,
        'tabs': [
          for (final page in ['personal', 'settings', 'projects'])
            {
              'position': 0,
              'history': [
                {'page': page},
              ],
            },
        ],
      };
      await t.pumpWidget(MyApp(store: store, enableAutomaticUpdates: false));
      await t.pumpAndSettle();
      await t.enterText(find.byType(TextField).first, 'Записать первые дубли');
      await t.tap(find.text('Настройки').first);
      await t.pumpAndSettle();
      expect(find.byType(DataSettings), findsOneWidget);
      await t.tap(find.text('Проекты').first);
      await t.pumpAndSettle();
      expect(find.text('Проектов пока нет'), findsOneWidget);
      expect(find.text('Новый проект'), findsOneWidget);
      await t.tap(find.text('Новый проект'));
      await t.pumpAndSettle();
      expect(find.byType(VectorDialog), findsOneWidget);
      await t.sendKeyEvent(LogicalKeyboardKey.escape);
      await t.pumpAndSettle();
      expect(store.document.data['projects'], isEmpty);
      await t.tap(find.text('Личные').first);
      await t.pumpAndSettle();
      expect(find.text('Записать первые дубли'), findsOneWidget);
      expect(store.document.data['tasks'], isEmpty);
    },
  );
}
