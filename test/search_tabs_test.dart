import 'dart:async';
import 'dart:io';

import 'package:vector/core/updates/updates.dart' show vectorSaveBeforeUpdate;
import 'package:vector/domain/note_links.dart';
import 'package:vector/app/search/search_entries.dart';

import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:vector/app/app_page.dart';
import 'package:vector/app/working_tabs.dart';
import 'package:vector/data/vector_document.dart';
import 'package:vector/data/workspace_store.dart';
import 'package:vector/features/projects/projects.dart' show createProject;
import 'package:vector/main.dart';

const first = (page: AppPage.note, id: 'p/n');
const second = (page: AppPage.note, id: 'q/n');
const project = (page: AppPage.project, id: 'p');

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
  String get space => document.data['activeWs'] as String;
  WorkingTabs get session =>
      WorkingTabs(saved: localTabs[space], index: RouteIndex(document.data));

  _Store(WorkingTabs tabs) {
    for (final id in ['p', 'q']) {
      document.data['projects'].add(
        createProject(
          title: id == 'p' ? 'Студия звука' : 'Полевые записи',
          color: '#f2a66c',
          stages: true,
        )..addAll({
          'id': id,
          'stages': [
            <String, dynamic>{'id': 's', 'title': 'Проверка записи'},
            <String, dynamic>{'id': 's2', 'title': 'Сведение'},
          ],
          'notes': [
            <String, dynamic>{
              'id': 'n',
              'title': 'Проверка микрофона',
              'body':
                  '[[stage:s|К записи]]\n\n${id == 'p' ? 'В студии' : 'На площадке'}',
              'updated': 1,
              'created': 1,
              'pinned': false,
              'labOrder': 1000,
            },
          ],
        }),
      );
      document.data['tasks'].add(<String, dynamic>{
        'id': 't-$id',
        'projectId': id,
        'stageId': 's',
        'title': id == 'p' ? 'Снять размеры комнаты' : 'Записать шум улицы',
        'status': 'todo',
        'order': 1,
      });
    }
    localTabs[space] = tabs.encode();
  }
}

Future<_Store> _mount(WidgetTester t, WorkingTabs tabs) async {
  t.view.devicePixelRatio = 1;
  t.view.physicalSize = const Size(1440, 900);
  addTearDown(t.view.resetPhysicalSize);
  addTearDown(t.view.resetDevicePixelRatio);
  final store = _Store(tabs);
  await t.pumpWidget(MyApp(store: store, enableAutomaticUpdates: false));
  await t.pumpAndSettle();
  return store;
}

Future<void> shortcut(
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

Future<void> search(WidgetTester t, String query) async {
  await shortcut(t, LogicalKeyboardKey.keyK);
  final input = find.descendant(
    of: find.byType(Dialog),
    matching: find.byType(TextField),
  );
  expect(t.widget<TextField>(input).autofocus, isTrue);
  await t.enterText(input, query);
  await t.pumpAndSettle();
}

Future<void> enter(WidgetTester t) async {
  await t.testTextInput.receiveAction(TextInputAction.done);
  await t.pumpAndSettle();
}

void main() {
  test(
    'only searchable local sources and stable qualified links are exposed',
    () {
      final store = _Store(WorkingTabs());
      final data = store.document.data;
      final JsonObject p = data['projects'][0], q = data['projects'][1];
      data['ideas'] = [
        'Первая строка\nЕщё один дубль',
        'Первая строка\nЕщё один дубль',
      ];
      data['ideaTaskIds'] = [
        't-p',
        {
          'items': [
            {'taskId': 't-q'},
          ],
        },
      ];
      data['workspaces'].add(<String, dynamic>{
        'id': 'outside',
        'data': {
          'ideas': ['Невидимка'],
        },
      });
      q['notes'][0]['title'] = 'Песчаный берег';
      p['notes'][0]['body'] = '[[note:q:n|Место]]';
      data['noteTaskLinks'] = [
        {
          'projectId': 'p',
          'noteId': 'n',
          'title': 'Было',
          'quote': 'Старое',
          'start': 0,
          'revision': 'x',
          'review': 'from-note',
        },
      ];
      data['tasks'].add(<String, dynamic>{
        'id': 'from-note',
        'projectId': 'p',
        'title': 'Привезти усилитель',
        'status': 'done',
      });
      List<SearchEntry> results(String term) => filterSearchEntries(
        searchEntries(data, openTabs: [first, first, second]),
        term,
      ).where((e) => e.kind != SearchKind.newTask).toList();
      expect(results('невидимка'), isEmpty);
      expect(results('ЕЩЕ ОДИН').map((e) => e.idea?.index), [0, 1]);
      expect(results('усилитель').single.openRoute, first);
      expect(
        results('усилитель').single.detail('усилитель'),
        contains('Привезти'),
      );
      expect(
        results('Песчаный').map((e) => e.openRoute),
        containsAll([first, second]),
      );
      expect(results('шум улицы').first.idea?.index, 1);
      expect(results('размеры комнаты').first.idea?.index, 0);
      for (final key in ['hidden', 'archived', 'members']) {
        final old = q[key];
        q[key] = key == 'members' ? ['other'] : true;
        expect(results('Песчаный'), isEmpty);
        expect(results('шум улицы'), isEmpty);
        expect(results('Полевые записи'), isEmpty);
        q[key] = old;
      }
      final members = q.remove('members');
      expect(results('Песчаный'), isEmpty);
      q['members'] = members;
      final original = results('один дубль').last.idea!;
      data['ideas'] = List.of(data['ideas']);
      expect(() => original.check(data), throwsStateError);
      data['projects'].add({...p});
      expect(results('усилитель'), isEmpty);
      expect(results('размеры комнаты'), isEmpty);
    },
  );

  testWidgets(
    'debounced idea edit preserves the live note, order, and navigation',
    (t) async {
      final store = await _mount(t, WorkingTabs()..visit(first));
      t.view.physicalSize = const Size(800, 650);
      t.platformDispatcher.accessibilityFeaturesTestValue =
          const FakeAccessibilityFeatures(disableAnimations: true);
      addTearDown(t.platformDispatcher.clearAccessibilityFeaturesTestValue);
      final data = store.document.data;
      data['ideas'] = ['Записать вокал', 'Записать вокал'];
      data['ideaTaskIds'] = ['t-p', 't-q'];
      await t.pumpAndSettle();
      await t.tap(find.text('Редактировать'));
      await t.pumpAndSettle();
      final field = find.byKey(const ValueKey('note-body-input'));
      await t.enterText(field, 'Рабочий черновик');
      final ctrl = t.widget<TextField>(field).controller!;
      const range = TextSelection(baseOffset: 2, extentOffset: 6);
      ctrl.selection = range;
      await shortcut(t, LogicalKeyboardKey.keyK);
      final input = find.descendant(
        of: find.byType(Dialog),
        matching: find.byType(TextField),
      );
      await t.enterText(input, 'неттакогослова');
      await t.pump(const Duration(milliseconds: 35));
      expect(find.text('Ничего не найдено'), findsNothing);
      await t.pump(const Duration(milliseconds: 65));
      expect(find.text('Ничего не найдено'), findsOneWidget);
      await t.enterText(input, 'вокал');
      await t.sendKeyEvent(LogicalKeyboardKey.arrowDown);
      await t.pumpAndSettle();
      await enter(t);
      expect(find.text('Изменить мысль'), findsOneWidget);
      await t.enterText(find.byType(TextFormField).last, 'Другой вокал');
      await t.tap(find.text('Сохранить').last);
      await t.pumpAndSettle();
      expect(data['ideas'], ['Записать вокал', 'Другой вокал']);
      expect(data['ideaTaskIds'], ['t-p', 't-q']);
      expect(store.session.tabs.length, 1);
      expect(store.session.active.route, first);
      expect(t.widget<TextField>(field).controller, same(ctrl));
      expect(ctrl.text, 'Рабочий черновик');
      expect(ctrl.selection, range);
      await search(t, 'Другой вокал');
      await enter(t);
      await t.sendKeyEvent(LogicalKeyboardKey.escape);
      await t.pumpAndSettle();
      expect(data['ideas'][1], 'Другой вокал');
    },
  );

  testWidgets('permissions revoked before Enter cannot activate a stale note', (
    t,
  ) async {
    final store = await _mount(
      t,
      WorkingTabs()
        ..visit(overview)
        ..visit(first, background: true),
    );
    await search(t, 'В студии');
    store.document.data['projects'][0]['members'] = ['other'];
    await enter(t);
    expect(store.session.active.route, overview);
    expect(find.text('Объект удалён или больше недоступен'), findsOneWidget);
  });

  test('500 ideas, 500 notes and one 78k body keep every match', () {
    final data = _Store(WorkingTabs()).document.data;
    data['ideas'] = [
      for (var i = 0; i < 500; i++) 'Сцена $i\nДубль для записи $i',
    ];
    final JsonObject p = data['projects'][0];
    p['notes'] = [
      for (var i = 0; i < 500; i++)
        <String, dynamic>{
          'id': 'n$i',
          'title': 'Глава $i',
          'body':
              '${'Запись у моста. ' * (i == 499 ? 4879 : 100)} [[note:p:n0|начало]] финал $i',
        },
    ];
    data['projects'] = [p];
    final watch = Stopwatch()..start();
    final entries = searchEntries(data);
    final build = watch.elapsedMicroseconds;
    watch.reset();
    expect(filterSearchEntries(entries, 'финал 499').first.noteId, 'n499');
    final firstRead = watch.elapsedMicroseconds;
    final samples = <int>[];
    for (var i = 0; i < 30; i++) {
      watch.reset();
      final rows = filterSearchEntries(
        entries,
        i.isEven ? 'записи 4' : 'финал 499',
      );
      samples.add(watch.elapsedMicroseconds);
      expect(rows.length, i.isEven ? 112 : 2);
    }
    samples.sort();
    debugPrint(
      'Search us index=$build first=$firstRead p50=${samples[14]} p95=${samples[28]} max=${samples.last}',
    );
  });

  testWidgets(
    'Ctrl+K activates the original editor without replacing the source tab',
    (t) async {
      final store = await _mount(
        t,
        WorkingTabs()
          ..visit(first)
          ..visit(overview, background: true),
      );
      await t.tap(find.text('Редактировать'));
      await t.pumpAndSettle();
      final field = find.byKey(const ValueKey('note-body-input'));
      final draft = List.filled(90, 'Новый черновик').join('\n');
      await t.enterText(field, draft);
      final ctrl = t.widget<TextField>(field).controller!;
      const selection = TextSelection(baseOffset: 308, extentOffset: 311);
      ctrl.selection = selection;
      await t.pumpAndSettle();
      final scroll = Scrollable.of(
        t.element(field),
        axis: Axis.vertical,
      ).position;
      scroll.jumpTo(300);
      await t.pumpAndSettle();
      final offset = scroll.pixels;
      expect(offset, greaterThan(0));
      await shortcut(t, LogicalKeyboardKey.digit2);
      await search(t, 'Проверка микрофона');
      await enter(t);
      expect(store.session.tabs.map((e) => e.route), [first, overview]);
      expect(store.session.active.route, first);
      expect(t.widget<TextField>(field).controller, same(ctrl));
      expect(ctrl.text, draft);
      expect(ctrl.selection, selection);
      expect(
        Scrollable.of(t.element(field), axis: Axis.vertical).position.pixels,
        closeTo(offset, 1),
      );
      await search(t, 'Проверка микрофона');
      await enter(t);
      expect(t.widget<TextField>(field).controller, same(ctrl));
      expect(ctrl.selection, selection);
      expect(t.widget<TextField>(field).focusNode!.hasFocus, isTrue);
    },
  );

  testWidgets(
    'stage links and Ctrl+K reuse live tabs and preserve both histories',
    (t) async {
      t.platformDispatcher.accessibilityFeaturesTestValue =
          const FakeAccessibilityFeatures(disableAnimations: true);
      addTearDown(t.platformDispatcher.clearAccessibilityFeaturesTestValue);
      final stage = stageRoute('p', 's');
      final other = stageRoute('q', 's');
      final store = await _mount(
        t,
        WorkingTabs()
          ..visit(first)
          ..visit(stage, background: true)
          ..visit(other, background: true)
          ..visit(project, background: true),
      );
      t.view.physicalSize = const Size(800, 650);
      await t.pumpAndSettle();
      void check(List<dynamic> expected, int active) {
        final session = store.session;
        expect(session.tabs.map((e) => e.route), expected);
        expect(session.tabs.indexOf(session.active), active);
      }

      for (var i = 0; i < 2; i++) {
        await t.tap(find.text('К записи', findRichText: true));
        await t.pumpAndSettle();
        check([first, stage, other, project], 1);
        expect(find.text('Снять размеры комнаты'), findsOneWidget);
        expect(find.text('Записать шум улицы'), findsNothing);
        await t.tap(find.byTooltip('Назад'));
        await t.pumpAndSettle();
        check([first, stage, other, project], 0);
      }
      await t.tap(find.byTooltip('Вперёд'));
      await t.pumpAndSettle();
      check([first, stage, other, project], 1);
      await search(t, 'Проверка записи');
      expect(find.text('Открытые вкладки'), findsOneWidget);
      await enter(t);
      check([first, stage, other, project], 2);
      expect(find.text('Записать шум улицы'), findsOneWidget);
      await search(t, 'Студия звука');
      await enter(t);
      check([first, stage, other, project], 3);
      await shortcut(t, LogicalKeyboardKey.keyW);
      await shortcut(t, LogicalKeyboardKey.keyT, shift: true);
      check([first, stage, other, project], 3);
      await search(t, 'Проверка микрофона');
      await t.sendKeyEvent(LogicalKeyboardKey.arrowDown);
      await t.pumpAndSettle();
      await enter(t);
      check([first, stage, other, second], 3);
      expect(find.text('На площадке', findRichText: true), findsOneWidget);
      await t.tap(find.byTooltip('Назад'));
      await t.pumpAndSettle();
      check([first, stage, other, project], 3);
      await t.tap(find.byTooltip('Вперёд'));
      await t.pumpAndSettle();
      check([first, stage, other, second], 3);
      expect(t.takeException(), isNull);
    },
  );

  testWidgets(
    'a deleted stage cannot be opened from stale search, bookmark or link',
    (t) async {
      final target = stageRoute('p', 's');
      final store = await _mount(
        t,
        WorkingTabs()
          ..visit(target)
          ..bookmark()
          ..visit(first),
      );
      await search(t, 'Проверка записи');
      store.document.data['projects'].first['stages'].removeAt(0);
      await enter(t);
      expect(store.session.active.route, first);
      expect(find.text('Объект удалён или больше недоступен'), findsOneWidget);
      await t.tap(find.text('К записи', findRichText: true));
      await t.pumpAndSettle();
      expect(store.session.active.route, first);
      expect(
        find.textContaining('Совпадение в другом проекте'),
        findsOneWidget,
      );
      await t.sendKeyDownEvent(LogicalKeyboardKey.altLeft);
      await t.sendKeyEvent(LogicalKeyboardKey.digit1);
      await t.sendKeyUpEvent(LogicalKeyboardKey.altLeft);
      await t.pumpAndSettle();
      expect(store.session.active.route, first);
      await t.tap(find.byTooltip('Назад'));
      await t.pumpAndSettle();
      expect(store.session.active.route, overview);
      expect(t.takeException(), isNull);
    },
  );

  testWidgets(
    'Ctrl+Enter explicitly opens another view while normal Enter reuses',
    (t) async {
      final store = await _mount(
        t,
        WorkingTabs()
          ..visit(project)
          ..visit(overview),
      );
      await search(t, 'Студия звука');
      await shortcut(t, LogicalKeyboardKey.enter);
      expect(store.session.tabs.length, 2);
      expect(store.session.active.route, project);
      await search(t, 'Студия звука');
      await enter(t);
      expect(store.session.tabs.length, 2);
      expect(store.session.active.route, project);
    },
  );

  test('workspace session reuses only the exact current route, independently of names', () {
    final board = (page: AppPage.projectBoard, id: 'p');
    final s = WorkingTabs()
      ..visit(board)
      ..visit(first, background: true)
      ..visit(second, background: true);
    final store = _Store(s);
    final index = RouteIndex(store.document.data);
    final saved = s.encode();
    final restored = WorkingTabs(saved: saved, index: index);
    final other = WorkingTabs();
    other.visit(first, reuse: true);
    expect(other.tabs.length, 1);
    restored.visit(second, reuse: true);
    expect(restored.active, restored.tabs[2]);
    restored.traverse(index, forward: false);
    expect(restored.active.route, board);
    restored.visit(project, reuse: true);
    expect(restored.active.route, project);
    expect(restored.active.history.routes.last, project);
    expect(other.active.route, first);
    expect(restored.tabs[1].route, first);
  });

  test('scoped stage references survive a rename and never resolve to a different project', () {
    final store = _Store(WorkingTabs());
    final projects = (store.document.data['projects'] as List)
        .cast<JsonObject>();
    final p = projects.first, q = projects.last;
    q['id'] = 'q:/#';
    final links = NoteLinks(projects);
    final stage = links
        .targetsFrom(p)
        .firstWhere(
          (e) =>
              e.type == LabTargetType.stage &&
              e.id == 's' &&
              identical(e.project, q),
        );
    final address = qualifiedLabId(stage);
    expect(links.resolveTarget(p, address)?.project, same(q));
    expect(links.resolveTarget(p, 'stage:s')?.project, same(p));
    q['stages'].first['title'] = 'Новое имя';
    expect(NoteLinks(projects).resolveTarget(p, address)?.title, 'Новое имя');
    q['stages'].removeAt(0);
    expect(NoteLinks(projects).resolveTarget(p, address), isNull);
    final otherNote = noteRoute('q:/#', 'n');
    final opened = searchEntries(
      store.document.data,
      openTabs: [first, first, otherNote, stageRoute('q:/#', 's')],
    );
    final results = filterSearchEntries(opened, 'Проверка микрофона');
    expect(results.where((e) => e.openRoute != null).map((e) => e.openRoute), [
      first,
      otherNote,
    ]);
    expect(results.where((e) => e.kind == SearchKind.note), isEmpty);
    expect(filterSearchEntries(opened, 'В студии').first.openRoute, first);
    expect(
      filterSearchEntries(opened, 'Студия звука').first.destination,
      project,
    );
    expect(
      filterSearchEntries(
        opened,
        'Полевые записи Проверка микрофона',
      ).first.openRoute,
      otherNote,
    );
  });

  test(
    'Back and Forward traverse mixed history without replacing an open editor',
    () {
      final s = WorkingTabs()
        ..visit(first)
        ..visit(project)
        ..visit(first, background: true);
      final index = RouteIndex(_Store(s).document.data);
      s.traverse(index, forward: false);
      expect(s.active, s.tabs.last);
      expect(s.canForward, isTrue);
      s.traverse(index, forward: true);
      expect(s.active.route, project);
      s.visit(first, reuse: true);
      s.visit(second);
      s.traverse(index, forward: false);
      expect(s.active.route, first);
      s.traverse(index, forward: false);
      expect(s.active.route, project);
      s.traverse(index, forward: true);
      expect(s.active.route, first);
      s.traverse(index, forward: true);
      expect(s.active.route, second);
      expect(s.tabs.first.history.routes, [overview, first, project]);
    },
  );

  testWidgets(
    'same routes in different workspaces keep separate drafts across restart',
    (t) async {
      t.view.devicePixelRatio = 1;
      t.view.physicalSize = const Size(1440, 900);
      addTearDown(t.view.resetPhysicalSize);
      addTearDown(t.view.resetDevicePixelRatio);
      final dir = (await t.runAsync(
        () => Directory.systemTemp.createTemp('vector-search-'),
      ))!;
      var store = (await t.runAsync(() => openVectorWorkspace(dir)))!;
      final original = store.document.data['activeWs'] as String;
      void seed(String title) {
        final data = store.document.data;
        final template = _Store(WorkingTabs());
        final p = template.document.data['projects'].first as JsonObject;
        p['title'] = title;
        data['projects'] = [p];
        store.localTabs[data['activeWs']] =
            (WorkingTabs()..visit(first, background: true)).encode();
      }

      Future<void> switchTo(String id) async {
        final picker = t.widget<PopupMenuButton<String>>(
          find.byWidgetPredicate(
            (w) => w is PopupMenuButton<String> && w.tooltip == 'Пространства',
          ),
        );
        await t.runAsync(() async {
          final changed = store.changes.firstWhere(
            (_) => store.document.data['activeWs'] == id,
          );
          picker.onSelected!(id);
          await changed.timeout(const Duration(seconds: 5));
        });
        await t.pumpAndSettle();
      }

      try {
        await t.runAsync(() async {
          seed('Первая студия');
          await store.save();
          await store.selectSpace('other', createName: 'Второе');
          seed('Вторая студия');
          await store.save();
          await store.saveTabs();
          await store.selectSpace(original);
        });
        await t.pumpWidget(MyApp(store: store, enableAutomaticUpdates: false));
        await t.pumpAndSettle();
        await search(t, 'Проверка микрофона');
        await enter(t);
        await t.tap(find.text('Редактировать'));
        await t.pumpAndSettle();
        await t.enterText(
          find.byKey(const ValueKey('note-body-input')),
          'До смены пространства',
        );
        await switchTo('other');
        await search(t, 'Проверка микрофона');
        await enter(t);
        expect(
          find.byTooltip('Вкладка · Вторая студия · Проверка микрофона'),
          findsOneWidget,
        );
        expect(
          find.text('До смены пространства', findRichText: true),
          findsNothing,
        );
        await switchTo(original);
        expect(
          find.text('До смены пространства', findRichText: true),
          findsOneWidget,
        );
        await t.runAsync(() => vectorSaveBeforeUpdate!());
        await t.pumpWidget(const SizedBox());
        await t.runAsync(() async {
          await store.close();
          store = await openVectorWorkspace(dir);
        });
        await t.pumpWidget(MyApp(store: store, enableAutomaticUpdates: false));
        await t.pumpAndSettle();
        expect(
          find.text('До смены пространства', findRichText: true),
          findsOneWidget,
        );
        for (final id in [original, 'other']) {
          expect(store.localTabs[id]['tabs'].length, 2);
          expect(store.localTabs[id]['active'], 1);
        }
      } finally {
        await t.pumpWidget(const SizedBox());
        vectorSaveBeforeUpdate = null;
        await t.runAsync(() async {
          await store.close();
          await dir.delete(recursive: true);
        });
      }
    },
  );
}
