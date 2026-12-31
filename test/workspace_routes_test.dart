import 'dart:io';

import 'package:flutter/gestures.dart';
import 'package:flutter/foundation.dart'
    show TargetPlatform, debugDefaultTargetPlatformOverride;
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:vector/app/app_page.dart';
import 'package:vector/app/working_tabs.dart';
import 'package:vector/data/vector_document.dart';
import 'package:vector/data/workspace_store.dart';
import 'package:vector/domain/personal_knowledge.dart';
import 'package:vector/features/projects/projects.dart' show createProject;
import 'package:vector/features/tasks/task_surface.dart';
import 'package:vector/main.dart';
import 'package:vector/shared/vector_palette.dart';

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
  Future<void> save() async {}
  @override
  Future<void> saveAppearance(JsonObject value) async {
    localTabs[document.data['activeWs']]['appearance'] = value;
  }

  @override
  Future<void> saveTaskAppearance(JsonObject value) async {
    localTabs[document.data['activeWs']]['taskAppearance'] = value;
  }

  JsonObject get project => document.data['projects'].first;
  JsonObject get task => document.data['tasks'].first;
  _Store() {
    document.data['members'] = [
      <String, dynamic>{'id': 'me', 'name': 'Ирина'},
      <String, dynamic>{'id': 'other', 'name': 'Лев'},
    ];
    document.data['projects'].add(
      createProject(title: 'Студия', color: '#abcdef', stages: true)..addAll({
        'id': 'p',
        'members': ['me', 'other'],
        'notes': [
          <String, dynamic>{
            'id': 'n',
            'title': 'Черновик',
            'body': '# Замысел',
          },
        ],
      }),
    );
    document.data['tasks'].add(<String, dynamic>{
      'id': 't',
      'projectId': 'p',
      'title': 'Проверить тираж',
      'status': 'todo',
      'subs': [
        <String, dynamic>{'id': 's', 'title': 'Обложка', 'done': false},
      ],
      'comments': [],
      'tags': [],
      'order': 1,
    });
  }
}

Finder key(String name) => find.byKey(ValueKey(name));
Future<void> tap(WidgetTester t, Finder f) async {
  await t.ensureVisible(f);
  await t.pumpAndSettle();
  await t.tap(f);
  await t.pumpAndSettle();
}

Future<void> mount(
  WidgetTester t,
  WorkspaceStore store,
  AppPage page, {
  Size size = const Size(1680, 968),
  VectorAppearance look = const VectorAppearance(),
  bool lines = false,
}) async {
  t.view.devicePixelRatio = 1;
  t.view.physicalSize = size;
  final id =
      page == AppPage.project ||
          page == AppPage.projectChat ||
          page == AppPage.projectCalendar ||
          page == AppPage.projectBoard
      ? 'p'
      : page == AppPage.note
      ? 'p/n'
      : null;
  store.localTabs[store.document.data['activeWs']] = <String, dynamic>{
    ...(WorkingTabs()..visit((page: page, id: id))).encode(),
    'appearance': look.encode(),
    'taskAppearance': {'lines': lines},
  };
  await t.pumpWidget(
    MyApp(key: UniqueKey(), store: store, enableAutomaticUpdates: false),
  );
  await t.pumpAndSettle();
}

void prepare(WidgetTester t) {
  addTearDown(t.view.resetPhysicalSize);
  addTearDown(t.view.resetDevicePixelRatio);
}

Future<void> addTab(
  WidgetTester t,
  String kind,
  String name, {
  bool project = false,
}) async {
  final mouse = await t.createGesture(kind: PointerDeviceKind.mouse);
  await mouse.addPointer(location: Offset.zero);
  await mouse.moveTo(t.getCenter(find.text('Мои вкладки').first));
  await t.pumpAndSettle();
  await tap(t, find.byTooltip('Новая вкладка').last);
  await mouse.removePointer();
  await t.enterText(find.byType(TextFormField).first, name);
  await tap(t, key('tab-type-$kind'));
  if (project) {
    await tap(t, key('tab-project-$kind'));
    await tap(t, find.text('Студия').last);
  }
  await tap(t, find.text('Создать вкладку'));
}

void main() {
  testWidgets(
    'Project menu opens assistant for this project and returns to tasks',
    (t) async {
      prepare(t);
      final s = _Store();
      await mount(t, s, AppPage.project);
      await tap(t, find.byTooltip('Свойства проекта').last);
      await tap(t, find.text('Обсудить с ИИ'));
      expect(find.text('ИИ · Студия'), findsWidgets);
      await tap(t, find.text('Собрать план проекта'));
      expect(find.text('В запросе · 1'), findsOneWidget);
      expect(find.textContaining('Составь короткий план'), findsOneWidget);
      await tap(t, find.text('Студия').first);
      expect(find.text('Проверить тираж'), findsWidgets);
    },
  );
  testWidgets(
    'Undo after deleting an active Lab draft keeps the same identity and current text',
    (t) async {
      prepare(t);
      final s = _Store();
      await mount(t, s, AppPage.note);
      final note = s.project['notes'].first;
      await tap(t, find.text('Редактировать'));
      await t.enterText(key('note-body-input'), 'Последняя строка до паузы');
      await t.pump();
      await t.tap(
        find.descendant(
          of: find.byKey(const PageStorageKey('lab-tree-p')),
          matching: find.text('Черновик'),
        ),
        buttons: kSecondaryMouseButton,
        kind: PointerDeviceKind.mouse,
      );
      await t.pumpAndSettle();
      await tap(t, find.text('Удалить').last);
      expect(s.project['notes'], isNot(contains(note)));
      await tap(t, find.text('Отменить').last);
      expect(s.project['notes'].first, same(note));
      expect(note['body'], 'Последняя строка до паузы');
    },
  );
  testWidgets(
    'Personal Markdown changes preserve identity, selection, search context and preview at 150%',
    (t) async {
      prepare(t);
      final s = _Store();
      s.document.data['personalKnowledge'] = [
        for (final id in ['А', 'Б']) ...[
          <String, dynamic>{
            'id': id,
            'kind': 'folder',
            'title': 'Папка $id',
            'owner': 'me',
          },
          <String, dynamic>{
            'id': 'n$id',
            'folder': id,
            'kind': 'note',
            'title': 'Поле',
            'owner': 'me',
            'body': 'Строка $id',
          },
        ],
      ];
      await mount(
        t,
        s,
        AppPage.knowledge,
        size: const Size(800, 720),
        look: const VectorAppearance(scale: 150),
      );
      Future<void> combo(LogicalKeyboardKey key) async {
        await t.sendKeyDownEvent(LogicalKeyboardKey.controlLeft);
        await t.sendKeyEvent(key);
        await t.sendKeyUpEvent(LogicalKeyboardKey.controlLeft);
        await t.pumpAndSettle();
      }

      final input = key('personal-note-body');
      await t.tap(input);
      await combo(LogicalKeyboardKey.keyF);
      final search = find.byWidgetPredicate(
        (w) => w is TextField && w.focusNode?.hasFocus == true,
      );
      await t.enterText(search, 'Поле');
      await t.pumpAndSettle();
      expect(find.text('Папка А'), findsWidgets);
      expect(find.text('Папка Б'), findsWidgets);
      await t.tap(find.text('Поле').last);
      await t.pumpAndSettle();
      final body = t.widget<TextField>(input).controller!;
      expect(body.text, 'Строка Б');
      body.selection = const TextSelection(baseOffset: 0, extentOffset: 6);
      await t.tap(key('format-bold'));
      await t.pumpAndSettle();
      expect(body.text, '**Строка** Б');
      expect(body.selection.textInside(body.text), 'Строка');
      await combo(LogicalKeyboardKey.keyE);
      expect(input, findsNothing);
      await combo(LogicalKeyboardKey.keyE);
      expect(input, findsOneWidget);
      expect(t.widget<TextField>(input).focusNode!.hasFocus, isTrue);
      await combo(LogicalKeyboardKey.keyS);
      final notes = PersonalKnowledge(s.document).rows;
      expect(notes.singleWhere((n) => n['id'] == 'nА')['body'], 'Строка А');
      expect(notes.singleWhere((n) => n['id'] == 'nБ')['body'], '**Строка** Б');
    },
  );

  testWidgets(
    'A standalone map survives reopening and undo restores incident edges',
    (t) async {
      prepare(t);
      final s = _Store();
      await mount(t, s, AppPage.projects);
      await addTab(t, 'map', 'Глава');
      final tab = s.document.data['customTabs'].single;
      await tap(t, find.text('Редактировать карту'));
      await tap(t, find.text('Добавить узел'));
      await t.enterText(find.byType(TextFormField).last, 'Вёрстка');
      await tap(t, find.text('Готово').last);
      await tap(t, find.byTooltip('Удалить узел'));
      expect(find.text('Вёрстка'), findsNothing);
      await tap(t, find.byTooltip('Вернуть узел'));
      await tap(t, find.text('Сохранить'));
      expect(tab['mindMap']['links'].length, 1);
      expect(s.project['mindMaps'] ?? [], isEmpty);
      await mount(t, s, AppPage.projects);
      await tap(t, find.text('Глава').first);
      expect(find.text('Вёрстка'), findsOneWidget);
      await tap(t, find.byTooltip('Уменьшить карту'));
      expect(find.text('80%'), findsWidgets);
      await tap(t, find.byTooltip('Вся карта'));
      await tap(t, find.text('Редактировать карту'));
      await t.enterText(key('map-title'), 'Потерянная правка');
      await tap(t, find.byTooltip('Закрыть без сохранения'));
      await tap(t, find.text('Отбросить изменения'));
      expect(tab['mindMap']['title'], 'Глава');
    },
  );
  testWidgets(
    'Project map tab has one source, rejects stale writes and cannot save after revocation',
    (t) async {
      prepare(t);
      final s = _Store();
      await mount(t, s, AppPage.projects);
      await addTab(t, 'map', 'Выпуск', project: true);
      final tab = s.document.data['customTabs'].single;
      final map = s.project['mindMaps'].single;
      expect(tab['targetId'], map['id']);
      expect(tab['mindMap'], isNull);
      await tap(t, find.text('Редактировать карту'));
      await t.enterText(key('map-title'), 'Черновик карты');
      map['title'] = 'Изменено в проекте';
      await tap(t, find.text('Сохранить'));
      expect(find.textContaining('Проверьте доступ'), findsOneWidget);
      expect(map['title'], 'Изменено в проекте');
      map['title'] = 'Выпуск';
      s.project['members'] = ['other'];
      await tap(t, find.text('Сохранить'));
      expect(s.project['mindMaps'].single['title'], 'Выпуск');
    },
  );
  testWidgets(
    'Shared shortcut edits the canonical note, avoids copies, and blocks a revoked project',
    (t) async {
      prepare(t);
      final s = _Store();
      await mount(t, s, AppPage.projects);
      await addTab(t, 'shared', 'Единая запись');
      final tab = s.document.data['customTabs'].single;
      final note = s.project['notes'].last;
      expect(tab['targetId'], note['id']);
      await tap(t, find.text('Редактировать'));
      await t.enterText(key('note-body-input'), 'Собрать тираж в четверг');
      await t.pump(const Duration(milliseconds: 1200));
      await t.pumpAndSettle();
      expect(note['body'], 'Собрать тираж в четверг');
      expect(tab.toString(), isNot(contains('в четверг')));
      await tap(t, find.byTooltip('Добавить заметку в «Мои вкладки»'));
      expect(s.document.data['customTabs'].length, 1);
      await mount(t, s, AppPage.projects);
      await tap(t, find.text('Единая запись').first);
      expect(find.textContaining('Собрать тираж'), findsWidgets);
      await mount(t, s, AppPage.projects);
      s.project['members'] = ['other'];
      await tap(t, find.text('Единая запись').first);
      expect(find.textContaining('Собрать тираж'), findsNothing);
      expect(find.text('Редактировать'), findsNothing);
    },
  );
  testWidgets('Link existing note from Lab without copying its body', (
    t,
  ) async {
    prepare(t);
    final s = _Store();
    await mount(t, s, AppPage.note);
    await tap(t, find.byTooltip('Добавить заметку в «Мои вкладки»'));
    expect(s.document.data['customTabs'].single['targetId'], 'n');
    expect(s.document.data['customTabs'].single['body'], isNull);
    expect(s.project['notes'].length, 1);
  });

  testWidgets(
    'Find the right child by path among 80 projects and retain the view',
    (t) async {
      prepare(t);
      final s = _Store();
      for (var i = 1; i <= 80; i++) {
        s.document.data['projects'].add(
          createProject(title: 'Площадка $i', color: '#abcdef', stages: false)
            ..addAll({
              'id': 'p$i',
              'parentId': i.isOdd ? 'p' : null,
              'members': [if (i != 78) 'me'],
            }),
        );
      }
      await mount(t, s, AppPage.projects);
      final q = key('projects-query');
      await t.enterText(q, 'Студия 79');
      await t.pumpAndSettle();
      expect(key('project-list-p79'), findsOneWidget);
      expect(key('project-list-p78'), findsNothing);
      await t.enterText(q, 'Площадка 78');
      await t.pumpAndSettle();
      expect(find.text('Проектов не найдено'), findsOneWidget);
      await tap(t, find.text('Сбросить фильтры'));
      await tap(t, key('projects-layout'));
      expect(
        s.localTabs[s.document.data['activeWs']]['appearance']['projectsList'],
        false,
      );
      await tap(t, key('projects-filter'));
      await tap(t, find.widgetWithText(CheckedPopupMenuItem<int>, 'В работе'));
      expect(find.text('1 / 80'), findsOneWidget);
    },
  );
  testWidgets(
    'A busy day can be searched and filtered at 150% and returns to selected date',
    (t) async {
      prepare(t);
      final s = _Store();
      final today = DateTime.now().toIso8601String().substring(0, 10);
      for (var i = 0; i < 60; i++) {
        s.document.data['tasks'].add(
          JsonObject.of(s.task)..addAll({
            'id': 'task$i',
            'title': 'Поручение $i',
            'due': today,
            'status': i.isEven ? 'done' : 'todo',
          }),
        );
      }
      await mount(
        t,
        s,
        AppPage.events,
        size: const Size(800, 650),
        look: const VectorAppearance(scale: 150),
      );
      await tap(t, key('calendar-today'));
      await tap(t, key('calendar-day-expand'));
      await t.enterText(key('agenda-query'), 'Поручение 58');
      await t.pumpAndSettle();
      expect(
        find.byWidgetPredicate((w) => w is Text && w.data == 'Поручение 58'),
        findsOneWidget,
      );
      await tap(t, key('agenda-filter-2'));
      expect(
        find.byWidgetPredicate((w) => w is Text && w.data == 'Поручение 58'),
        findsNothing,
      );
      await tap(t, key('agenda-filter-3'));
      expect(
        find.byWidgetPredicate((w) => w is Text && w.data == 'Поручение 58'),
        findsOneWidget,
      );
      await tap(t, key('agenda-back'));
      expect(key('calendar-selected-day'), findsOneWidget);
    },
  );

  testWidgets('Parent project never displays tasks from a child', (t) async {
    prepare(t);
    final s = _Store();
    s.document.data['projects'].add(
      createProject(title: 'Ещё одна студия', color: '#abcdef', stages: false)
        ..addAll({
          'id': 'child',
          'parentId': 'p',
          'members': ['me'],
        }),
    );
    s.document.data['tasks'].add(
      JsonObject.of(s.task)..addAll({
        'projectId': 'child',
        'id': 'child-task',
        'title': 'Только в подпроекте',
      }),
    );
    for (final page in [AppPage.project, AppPage.projectBoard]) {
      await mount(t, s, page);
      expect(find.text('Только в подпроекте'), findsNothing);
      expect(find.text('Проверить тираж'), findsWidgets);
    }
    expect(s.document.data['tasks'], hasLength(2));
  });
  testWidgets(
    'Project chat opens room sidebar and preserves drafts and recipient',
    (t) async {
      prepare(t);
      final s = _Store();
      await mount(t, s, AppPage.projectChat);
      expect(key('chat-room-p'), findsOneWidget);
      await t.enterText(find.byType(TextField), 'Ответ по тиражу');
      await tap(t, key('chat-room-dm:other'));
      expect(find.text('Ответ по тиражу'), findsNothing);
      await t.enterText(find.byType(TextField), 'Личное');
      await tap(t, find.byTooltip('Отправить'));
      await tap(t, key('chat-room-p'));
      expect(find.text('Ответ по тиражу'), findsOneWidget);
      expect(s.document.data['chat'].single['recipient'], 'other');
      await tap(t, find.byTooltip('Отправить'));
      expect(s.document.data['chat'].last['room'], 'p');
    },
  );

  testWidgets(
    'Lab graph has a keyboard list and opens the exact note on Enter',
    (t) async {
      prepare(t);
      final s = _Store();
      s.project['notes'].add(<String, dynamic>{
        'id': 'n2',
        'title': 'Черновик',
        'body': 'Вторая версия',
      });
      await mount(t, s, AppPage.note);
      await tap(t, find.text('Карта связей'));
      await tap(t, find.byTooltip('Список связей'));
      final target = key('graph-note:p:n2');
      expect(target, findsOneWidget);
      Focus.of(
        t.element(find.descendant(of: target, matching: find.text('Черновик'))),
      ).requestFocus();
      await t.pumpAndSettle();
      await t.sendKeyEvent(LogicalKeyboardKey.enter);
      await t.pumpAndSettle();
      expect(find.textContaining('Вторая версия'), findsWidgets);
    },
  );

  testWidgets('Settings jumps to backup and retains access to appearance', (
    t,
  ) async {
    prepare(t);
    await mount(
      t,
      _Store(),
      AppPage.settings,
      size: const Size(800, 712),
      look: const VectorAppearance(scale: 150),
    );
    await tap(t, key('settings-jump'));
    await tap(t, find.text('Резервная копия для себя').last);
    expect(find.text('Экспорт в файл').hitTestable(), findsOneWidget);
    expect(find.text('Внешний вид'), findsOneWidget);
  });
  testWidgets('Small board reaches last column with one click per column', (
    t,
  ) async {
    prepare(t);
    await mount(
      t,
      _Store(),
      AppPage.projectBoard,
      size: const Size(800, 712),
      look: const VectorAppearance(scale: 150),
    );
    await tap(t, key('board-slide-1'));
    await tap(t, key('board-slide-1'));
    expect(t.getRect(key('column-done')).right, lessThanOrEqualTo(800));
    await tap(t, key('board-slide--1'));
    await tap(t, key('board-slide--1'));
    expect(t.getRect(key('column-todo')).left, greaterThanOrEqualTo(0));
  });
  for (final route in [AppPage.events, AppPage.projectCalendar]) {
    testWidgets(
      'Narrow calendar can isolate a week without losing the month $route',
      (t) async {
        prepare(t);
        await mount(
          t,
          _Store(),
          route,
          size: const Size(800, 712),
          look: const VectorAppearance(scale: 150),
        );
        final cells = find.byWidgetPredicate(
          (w) =>
              w.key is ValueKey<String> &&
              (w.key as ValueKey<String>).value.startsWith('calendar-day:'),
        );
        final before = cells.evaluate().length;
        expect(before, greaterThanOrEqualTo(28));
        await tap(t, key('calendar-week-grid'));
        expect(cells, findsNWidgets(7));
        await tap(t, key('calendar-week-grid'));
        expect(cells, findsNWidgets(before));
      },
    );
  }

  testWidgets(
    'Workspace changes between compact rows and cards without changing data',
    (t) async {
      prepare(t);
      final s = _Store();
      await mount(t, s, AppPage.projects);
      final row = key('project-list-p');
      expect(row, findsOneWidget);
      await tap(t, key('projects-layout'));
      expect(row, findsNothing);
      await tap(t, key('projects-layout'));
      expect(row, findsOneWidget);
      await tap(t, row);
      expect(find.text('Проверить тираж'), findsWidgets);
    },
  );

  for (final narrow in [false, true]) {
    testWidgets(
      'Lab task pane keeps document, filters, checks access. Narrow $narrow',
      (t) async {
        prepare(t);
        final s = _Store();
        await mount(
          t,
          s,
          AppPage.note,
          size: narrow ? const Size(800, 712) : const Size(1680, 968),
          look: VectorAppearance(scale: narrow ? 150 : 100),
        );
        await t.sendKeyDownEvent(LogicalKeyboardKey.controlLeft);
        await t.sendKeyEvent(LogicalKeyboardKey.keyE);
        await t.sendKeyUpEvent(LogicalKeyboardKey.controlLeft);
        await t.pumpAndSettle();
        final body = key('note-body-input');
        await t.enterText(body, '# Идея с полями');
        await tap(t, key('lab-tasks-toggle'));
        await tap(t, key('lab-check-t'));
        expect(s.task['status'], 'done');
        expect(key('lab-row-t'), findsNothing);
        await tap(t, key('lab-filter-2'));
        expect(key('lab-row-t'), findsOneWidget);
        await tap(t, key('lab-task-add'));
        await t.enterText(key('lab-task-title'), 'Новое дело');
        await tap(t, find.text('Добавить').last);
        expect(find.text('Новое дело'), findsOneWidget);
        expect(s.document.data['tasks'].last['projectId'], 'p');
        await t.sendKeyEvent(LogicalKeyboardKey.escape);
        await t.pumpAndSettle();
        expect(key('lab-task-add'), findsNothing);
        expect(find.text('# Идея с полями'), findsOneWidget);
        await tap(t, key('lab-tasks-toggle'));
        await tap(t, key('lab-task-add'));
        await t.enterText(key('lab-task-title'), 'Уже нельзя');
        s.project['members'] = ['other'];
        await tap(t, find.text('Добавить').last);
        expect(s.document.data['tasks'], hasLength(2));
      },
    );
  }
  testWidgets(
    'Project chat keeps input and send inside the visible area at 150%',
    (t) async {
      prepare(t);
      final s = _Store();
      await mount(
        t,
        s,
        AppPage.projectChat,
        size: const Size(800, 650),
        look: const VectorAppearance(scale: 150),
      );
      final input = find.byType(TextField);
      expect(input.hitTestable(), findsOneWidget);
      final send = find.byTooltip('Отправить');
      expect(send.hitTestable(), findsOneWidget);
      await t.enterText(input, 'Проверить тираж');
      await t.pumpAndSettle();
      await t.tap(send);
      await t.pumpAndSettle();
      expect(s.document.data['chat'].single['room'], 'p');
      expect(s.document.data['chat'].single['text'], 'Проверить тираж');
    },
  );
  testWidgets('Project header distinguishes overdue dates and keeps the year', (
    t,
  ) async {
    prepare(t);
    final s = _Store();
    s.task['due'] = '2000-12-31';
    await mount(t, s, AppPage.project);
    expect(find.textContaining('Просрочено · 31 дек 2000'), findsOneWidget);
  });

  testWidgets(
    'List width is relative to the remaining desktop. Each splitter saves independently',
    (t) async {
      prepare(t);
      final s = _Store();
      await mount(
        t,
        s,
        AppPage.project,
        look: const VectorAppearance(width: ContentWidth.compact),
      );
      expect(t.getSize(key('stage-rail')).width, 240);
      final row = key('task-line');
      expect(t.getSize(row).width, lessThanOrEqualTo(820));
      expect(t.getCenter(row).dx, closeTo((280 + 240 + 1680) / 2, 1));
      for (final name in ['resize-primary', 'resize-context']) {
        await t.drag(key(name), const Offset(64, 0));
        await t.pumpAndSettle();
      }
      final saved = VectorAppearance.decode(s.appearanceData);
      expect(saved.primaryWidth, greaterThan(280));
      expect(saved.secondaryWidth, greaterThan(240));
      await mount(
        t,
        s,
        AppPage.project,
        look: saved.copyWith(width: ContentWidth.full),
      );
      expect(t.getSize(row).width, greaterThan(820));
      expect(t.getSize(key('stage-rail')).width, saved.secondaryWidth);
    },
  );
  testWidgets(
    'Stage navigation leaves the main sidebar mounted and unchanged',
    (t) async {
      prepare(t);
      final s = _Store();
      await mount(t, s, AppPage.project);
      final button = find.text('Рабочая зона').first;
      final nav = t.widget(button);
      final stage = s.project['stages'].first['id'];
      await tap(t, key('rail-$stage'));
      expect(find.text('Проверить тираж'), findsNothing);
      expect(t.widget(button), same(nav));
      await tap(t, key('rail-all'));
      expect(find.text('Проверить тираж'), findsOneWidget);
      expect(t.widget(button), same(nav));
    },
  );
  for (final tiles in [false, true]) {
    testWidgets(
      'Hover reserves positions, keyboard opens the menu, subtask keeps its identity. Cards $tiles',
      (t) async {
        prepare(t);
        debugDefaultTargetPlatformOverride = TargetPlatform.windows;
        addTearDown(() => debugDefaultTargetPlatformOverride = null);
        final s = _Store();
        await mount(
          t,
          s,
          AppPage.project,
          look: VectorAppearance(separateTasks: tiles),
          lines: true,
        );
        expect(key(tiles ? 'task-card' : 'task-line'), findsOneWidget);
        final row = find.byType(TaskRowFrame);
        final title = find.text('Проверить тираж');
        final before = t.getRect(title);
        final mouse = await t.createGesture(kind: PointerDeviceKind.mouse);
        await mouse.addPointer(location: Offset.zero);
        addTearDown(mouse.removePointer);
        Finder opacity() => find
            .ancestor(
              of: key('inline-priority-t'),
              matching: find.byType(Opacity),
            )
            .first;
        expect(t.widget<Opacity>(opacity()).opacity, 0);
        await mouse.moveTo(t.getCenter(row));
        await t.pumpAndSettle();
        expect(t.widget<Opacity>(opacity()).opacity, 1);
        expect(t.getRect(title), before);
        for (final field in ['priority', 'owner', 'status', 'due']) {
          final trigger = key('inline-$field-t');
          await mouse.moveTo(t.getCenter(trigger));
          await tap(t, trigger);
          await mouse.moveTo(const Offset(20, 50));
          await t.pumpAndSettle();
          expect(t.widget<Opacity>(opacity()).opacity, 1, reason: field);
          expect(t.getRect(title), before);
          await t.sendKeyEvent(LogicalKeyboardKey.escape);
          await t.pumpAndSettle();
          await mouse.moveTo(t.getCenter(row));
          await t.pumpAndSettle();
        }
        await tap(t, find.byTooltip('Показать подзадачи'));
        expect(find.text('Обложка'), findsOneWidget);
        await tap(
          t,
          find.descendant(
            of: find.byType(TaskSurface),
            matching: find.byType(Checkbox),
          ),
        );
        expect(s.task['subs'].single, {
          'id': 's',
          'title': 'Обложка',
          'done': true,
        });
        Focus.of(t.element(find.text('Проверить тираж'))).requestFocus();
        await t.pumpAndSettle();
        await t.sendKeyDownEvent(LogicalKeyboardKey.shiftLeft);
        await t.sendKeyEvent(LogicalKeyboardKey.f10);
        await t.sendKeyUpEvent(LogicalKeyboardKey.shiftLeft);
        await t.pumpAndSettle();
        expect(find.text('Статус…'), findsOneWidget);
        await t.sendKeyEvent(LogicalKeyboardKey.escape);
        await t.pumpAndSettle();
        expect(find.text('Статус…'), findsNothing);
        await t.tap(title, buttons: kSecondaryMouseButton);
        await t.pumpAndSettle();
        await tap(t, find.text('Приоритет…'));
        await tap(t, key('pick-priority-high'));
        expect(s.task['priority'], 'high');
        expect(t.takeException(), isNull);
      },
    );
  }
  testWidgets('Change language, visual options and reset from Settings', (
    t,
  ) async {
    prepare(t);
    final s = _Store();
    await mount(t, s, AppPage.settings);
    for (final theme in VectorTheme.values) {
      await tap(t, key('appearance-${theme.name}'));
      expect(VectorAppearance.decode(s.appearanceData).theme, theme);
    }
    for (final scale in [110, 125, 150, 100]) {
      await tap(t, key('appearance-scale-$scale'));
      expect(VectorAppearance.decode(s.appearanceData).scale, scale);
    }
    for (final name in [
      'neutral',
      'high',
      'en',
      'pills',
      'always',
      'tiles',
      'line-true',
      'due-true',
      'width-compact',
      'note-compact',
    ]) {
      await tap(t, key('appearance-$name'));
    }
    final look = VectorAppearance.decode(s.appearanceData);
    expect(
      look.english && look.compactTabs && look.alwaysAdd && look.separateTasks,
      isTrue,
    );
    expect(look.warm, isFalse);
    expect(look.contrast, isTrue);
    expect(look.width, ContentWidth.compact);
    expect(look.noteWidth, ContentWidth.compact);
    expect(find.text('Workspace'), findsWidgets);
    expect(s.localTabs[s.document.data['activeWs']]['taskAppearance'], {
      'lines': true,
      'detailed': true,
    });
    await tap(t, key('task-appearance-reset'));
    expect(VectorAppearance.decode(s.appearanceData).separateTasks, isFalse);
    expect(s.localTabs[s.document.data['activeWs']]['taskAppearance'], isEmpty);
    expect(t.takeException(), isNull);
  });
  testWidgets(
    'Notes create, edit, switch, preview and restore from the workspace file',
    (t) async {
      prepare(t);
      final dir = (await t.runAsync(
        () => Directory.systemTemp.createTemp('vector-notes-'),
      ))!;
      final s = _Store();
      try {
        await mount(t, s, AppPage.knowledge);
        await tap(t, find.byTooltip('Новая папка'));
        await t.enterText(find.byType(TextFormField), 'Исследования');
        await tap(t, find.text('Сохранить'));
        await tap(t, find.byTooltip('Новая заметка').first);
        await t.enterText(key('personal-note-title'), 'Набросок');
        await t.enterText(key('personal-note-body'), '# Тираж');
        await tap(t, find.byTooltip('Новая заметка').first);
        await t.enterText(key('personal-note-title'), 'План');
        final editor = t
            .widget<TextField>(key('personal-note-body'))
            .controller!;
        editor.selection = const TextSelection.collapsed(offset: 0);
        await tap(t, find.text('Дом').first);
        await tap(t, find.text('Заметки').last);
        expect(
          t.widget<TextField>(key('personal-note-title')).controller!.text,
          'План',
        );
        expect(
          t
              .widget<TextField>(key('personal-note-body'))
              .controller!
              .selection
              .baseOffset,
          0,
        );
        expect(find.text('Набросок'), findsNWidgets(2));
        await tap(t, find.text('Набросок').first);
        await tap(t, find.byTooltip('Предпросмотр'));
        expect(find.textContaining('Тираж', findRichText: true), findsWidgets);
        await t.pumpWidget(const SizedBox());
        await t.runAsync(() async {
          var real = await WorkspaceStore.open(dir);
          try {
            real.document = VectorDocument.decode(s.document.encode());
            await real.save();
            await real.close();
            real = await WorkspaceStore.open(dir);
            final rows = PersonalKnowledge(real.document).rows;
            expect(rows.length, 3);
            expect(
              rows
                  .where((n) => n['kind'] == 'note')
                  .every((n) => n['folder'] == rows.first['id']),
              isTrue,
            );
            expect(
              rows.singleWhere((r) => r['title'] == 'Набросок')['body'],
              '# Тираж',
            );
            expect(s.localTabs.toString(), isNot(contains('Тираж')));
            await real.selectSpace('other', createName: 'Второе');
            expect(PersonalKnowledge(real.document).rows, isEmpty);
          } finally {
            await real.close();
          }
        });
      } finally {
        await t.runAsync(() => dir.delete(recursive: true));
      }
    },
  );
  testWidgets(
    'Independent map in project Lab. Add, disconnect, reconnect, drag, reopen, revoke',
    (t) async {
      prepare(t);
      final s = _Store();
      await mount(t, s, AppPage.note);
      await tap(t, find.text('Интеллект-карты'));
      await tap(t, find.text('Новая карта'));
      await t.enterText(key('map-title'), 'Книга');
      await tap(t, find.text('Добавить узел'));
      await t.enterText(find.byType(TextFormField).last, 'Тираж');
      await tap(t, find.text('Готово').last);
      for (var i = 0; i < 2; i++) {
        await tap(t, find.text('Связать / разъединить'));
        await tap(t, find.text(i == 0 ? 'Главная идея' : 'Тираж'));
      }
      await t.drag(find.text('Тираж'), const Offset(95, 65));
      await t.pumpAndSettle();
      await tap(t, find.text('Сохранить'));
      final map = s.project['mindMaps'].single;
      expect(map['nodes'].last['x'], greaterThan(234));
      expect(map['links'].length, 1);
      map['readOnly'] = true;
      await tap(t, find.text('Интеллект-карты'));
      await tap(t, find.text('Книга'));
      expect(find.text('Только чтение'), findsOneWidget);
      expect(find.text('Добавить узел'), findsNothing);
      await tap(t, find.byTooltip('Закрыть').last);
      map.remove('readOnly');
      await tap(t, find.text('Интеллект-карты'));
      await tap(t, find.text('Книга'));
      expect(find.text('Тираж'), findsOneWidget);
      await t.enterText(key('map-title'), 'Новое');
      s.project['members'] = ['other'];
      await tap(t, find.text('Сохранить'));
      expect(map['title'], 'Книга');
      expect(find.textContaining('Проверьте доступ'), findsOneWidget);
    },
  );
  testWidgets(
    'Local conversations keep per-room drafts and block sends after revocation',
    (t) async {
      prepare(t);
      final s = _Store();
      await mount(t, s, AppPage.chat);
      await t.enterText(find.byType(TextField), 'Общее');
      await tap(t, key('chat-room-dm:other'));
      await t.enterText(find.byType(TextField), 'Личное');
      await tap(t, find.byTooltip('Отправить'));
      expect((s.document.data['chat'] as List).single['recipient'], 'other');
      await tap(t, key('chat-room-general'));
      expect(find.text('Общее'), findsOneWidget);
      expect(find.text('Личное'), findsNothing);
      await tap(t, key('chat-room-p'));
      await t.enterText(find.byType(TextField), 'В проект');
      s.project['members'] = ['other'];
      await tap(t, find.byTooltip('Отправить'));
      expect(s.document.data['chat'].length, 1);
    },
  );
  for (final scale in [100, 110, 125, 150]) {
    testWidgets('Resize workspace and lists at $scale percent', (t) async {
      prepare(t);
      for (final page in [
        AppPage.project,
        AppPage.personal,
        AppPage.knowledge,
        AppPage.chat,
        AppPage.settings,
      ]) {
        final s = _Store();
        await mount(
          t,
          s,
          page,
          look: VectorAppearance(
            scale: scale,
            separateTasks: scale == 125,
            width: ContentWidth.compact,
          ),
        );
        for (final size in const [
          Size(1280, 720),
          Size(1366, 768),
          Size(1600, 900),
          Size(1920, 1080),
          Size(2560, 1440),
          Size(800, 681),
        ]) {
          t.view.physicalSize = size;
          await t.pumpAndSettle();
          expect(t.takeException(), isNull, reason: '$page $scale $size');
        }
      }
    });
  }
}
