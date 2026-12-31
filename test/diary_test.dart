import 'dart:io';

import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:vector/app/app_page.dart';
import 'package:vector/app/working_tabs.dart';
import 'package:vector/core/updates/updates.dart' show vectorSaveBeforeUpdate;
import 'package:vector/data/workspace_store.dart';
import 'package:vector/features/diary/diary_page.dart';
import 'package:vector/main.dart';

void main() {
  const day = '2031-12-31';
  const route = (page: AppPage.diary, id: day);
  test('Diary opens in its own tab and preserves dated history', () {
    final tabs = WorkingTabs()
      ..visit(route)
      ..visit(route, separate: true);
    expect(tabs.tabs.length, 2);
    expect(tabs.tabs.first.route, overview);
    final index = RouteIndex({'projects': [], 'customTabs': []});
    expect(index.decode({'page': 'diary', 'id': '2031-02-29'}), isNull);
    final restored = WorkingTabs(saved: tabs.encode(), index: index);
    expect(restored.active.route, route);
    restored.close(restored.active);
    restored.visit(route);
    restored.reopen(index: index);
    expect(restored.tabs.length, 2);
    restored.visit(diaryRoute(DateTime(2032, 1, 1)));
    expect(restored.active.route.id, '2032-01-01');
    expect(restored.tabs.length, 3);
  });

  test(
    'Draft and existing notes are isolated by workspace, owner and date',
    () async {
      final dir = await Directory.systemTemp.createTemp('vector-day-');
      final store = await WorkspaceStore.open(dir);
      final original = store.document.data['activeWs'];
      final data = store.document.data;
      final draft = DiaryDraft(store, day);
      draft.edit('  ');
      await draft.flush();
      expect(data.containsKey('diaryNotes'), isFalse);
      draft.edit('День 1');
      await draft.flush();
      await store.selectSpace('second', createName: 'Вторая');
      expect(draft.available, isFalse);
      draft.edit('Устарело');
      draft.dispose();
      store.document.data['diaryNotes'] = [
        <String, dynamic>{'ownerId': 'other', 'date': day, 'body': 'Другой'},
      ];
      final second = DiaryDraft(store, day);
      expect(second.controller.text, isEmpty);
      second.edit('Новый');
      await second.flush();
      second.dispose();
      await store.selectSpace(original);
      final back = DiaryDraft(store, day);
      expect(back.controller.text, 'День 1');
      back.dispose();
      await store.close();
      await dir.delete(recursive: true);
    },
  );

  test(
    'Storage failure keeps the draft for retry without duplicating the day',
    () async {
      final dir = await Directory.systemTemp.createTemp('vector-diary-save-');
      final store = await WorkspaceStore.open(dir);
      final draft = DiaryDraft(store, day);
      final block = await Directory.fromUri(
        dir.uri.resolve('workspace.json.tmp'),
      ).create();
      draft.controller.text = 'Черновик';
      draft.edit(draft.controller.text);
      await expectLater(draft.flush(), throwsA(isA<FileSystemException>()));
      expect(draft.failed && draft.dirty, isTrue);
      expect(draft.controller.text, 'Черновик');
      await block.delete();
      draft.edit('Второй вариант');
      await Future.wait([draft.flush(), draft.flush()]);
      expect(draft.dirty || draft.failed, isFalse);
      draft.dispose();
      await store.close();
      final restarted = await WorkspaceStore.open(dir);
      expect(
        restarted.document.data['diaryNotes'].single['body'],
        'Второй вариант',
      );
      await restarted.close();
      await dir.delete(recursive: true);
    },
  );

  const field = ValueKey('diary-body');
  Future<WorkspaceStore> setup(WidgetTester t, Size size) async {
    t.view.physicalSize = size;
    t.view.devicePixelRatio = 1;
    final dir = (await t.runAsync(
      () => Directory.systemTemp.createTemp('vector-day-widget-'),
    ))!;
    final store = (await t.runAsync(() => openVectorWorkspace(dir)))!;
    addTearDown(() async {
      vectorSaveBeforeUpdate = null;
      t.view.resetPhysicalSize();
      t.view.resetDevicePixelRatio();
      await store.close();
      await dir.delete(recursive: true);
    });
    return store;
  }

  testWidgets(
    'Local midnight does not retarget an open document or selection',
    (t) async {
      final store = await setup(t, const Size(800, 650));
      var now = DateTime(2031, 12, 31, 23, 59, 59);
      var opened = false;
      final draft = DiaryDraft(store, day);
      await t.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: DiaryPage(
              draft: draft,
              onToday: () {
                opened = true;
              },
              clock: () => now,
            ),
          ),
        ),
      );
      expect(find.textContaining('Сегодня'), findsOneWidget);
      expect(find.text('31 декабря 2031'), findsOneWidget);
      now = DateTime(2032, 1, 1);
      await t.pump(const Duration(milliseconds: 950));
      await t.enterText(find.byKey(field), 'Несохранённое');
      draft.controller.selection = const TextSelection(
        baseOffset: 2,
        extentOffset: 5,
      );
      await t.pump(const Duration(milliseconds: 60));
      expect(find.text('Открыть сегодня'), findsOneWidget);
      expect(draft.controller.selection.baseOffset, 2);
      await t.tap(find.text('Открыть сегодня'));
      expect(opened, isTrue);
      await t.runAsync(draft.flush);
      expect(store.document.data['diaryNotes'].single['date'], day);
      await t.pumpWidget(const SizedBox());
      draft.dispose();
    },
  );

  testWidgets('Sidebar, tab switch, Ctrl+S and updater preserve one entry', (
    t,
  ) async {
    final store = await setup(t, const Size(1440, 900));
    await t.pumpWidget(MyApp(store: store, enableAutomaticUpdates: false));
    await t.pump();
    await t.tap(find.text('Дневник').first);
    await t.pumpAndSettle();
    expect(find.byKey(field), findsOneWidget);
    expect(store.document.data['diaryNotes'], isNull);
    await t.enterText(find.byKey(field), 'Съёмка · 20 минут');
    await t.tap(find.byTooltip('Вкладка · Обзор').first);
    await t.pump();
    await t.tap(find.text('Дневник').first);
    await t.pump();
    await t.pump();
    expect(
      t.widget<TextField>(find.byKey(field)).controller!.text,
      'Съёмка · 20 минут',
    );
    expect(t.widget<TextField>(find.byKey(field)).focusNode!.hasFocus, isTrue);
    await t.runAsync(() => vectorSaveBeforeUpdate!());
    await t.pumpAndSettle();
    await t.enterText(find.byKey(field), 'Съёмка · 20 минут!');
    await t.runAsync(() async {
      await t.sendKeyDownEvent(LogicalKeyboardKey.controlLeft);
      await t.sendKeyEvent(LogicalKeyboardKey.keyS);
      await t.sendKeyUpEvent(LogicalKeyboardKey.controlLeft);
    });
    for (
      var i = 0;
      i < 100 && find.text('Сохранено в этом пространстве').evaluate().isEmpty;
      i++
    ) {
      await t.runAsync(
        () => Future<void>.delayed(const Duration(milliseconds: 10)),
      );
      await t.pump();
    }
    expect(find.text('Сохранено в этом пространстве'), findsOneWidget);

    expect(
      store.document.data['diaryNotes'].single['body'],
      'Съёмка · 20 минут!',
    );
    expect(store.localTabs.values.single['tabs'].length, 2);
    await t.pumpWidget(const SizedBox());
  });
  Map<String, dynamic> entry(String date, String body) => {
    'id': 'original-$date',
    'ownerId': 'me',
    'date': date,
    'body': body,
  };

  test('Browse in place, Back/Forward, reuse, pin and restart', () {
    final index = RouteIndex({'projects': [], 'customTabs': []});
    final tomorrow = diaryRoute(DateTime(2032, 1, 1));
    final tabs = WorkingTabs()
      ..visit(tomorrow)
      ..visit(route, withinDiary: true);
    expect(tabs.tabs, hasLength(2));
    expect(tabs.active.route, route);
    tabs.traverse(index, forward: false);
    expect(tabs.active.route, tomorrow);
    tabs.traverse(index, forward: true);
    final back = WorkingTabs(saved: tabs.encode(), index: index);
    expect(back.active.route, route);
    back.pin(back.active);
    back.visit(tomorrow, withinDiary: true);
    expect(back.tabs, hasLength(3));
    back.visit(route, withinDiary: true);
    expect(back.active.pinned, isTrue);
    expect(back.tabs, hasLength(3));
  });

  test('Only accessible unique local dates, no side effects and read-only protection', () async {
    final dir = await Directory.systemTemp.createTemp('vector-days-');
    final store = await WorkspaceStore.open(dir);
    final data = store.document.data;
    final leap = entry('2028-02-29', 'День')..['readOnly'] = true;
    data['diaryNotes'] = [
      entry('2031-12-30', 'Другой')..['ownerId'] = 'other',
      entry('2031-01-03', 'А')..['hidden'] = true,
      entry('2031-01-02', 'Б')..['archived'] = true,
      entry('2031-01-01', 'В'),
      entry('2031-01-01', 'Г'),
      entry('2030-02-29', 'Дата'),
      entry('2032-01-01', 'Завтра'),
      leap,
      entry('2031-03-01', 'Весна'),
    ];
    final before = store.document.encode();
    final draft = DiaryDraft(store, day);
    expect(draft.entries(day).map((e) => e['date']), [
      '2031-03-01',
      '2028-02-29',
    ]);
    final prior = DiaryDraft(store, '2028-02-29');
    expect(prior.controller.text, 'День');
    expect(prior.readOnly, isTrue);
    prior.edit('Нельзя');
    expect(prior.dirty, isFalse);
    expect(store.document.encode(), before);
    data['readonly'] = true;
    draft.edit('Не создавать');
    expect(draft.empty, isTrue);
    data.remove('readonly');
    final space = (data['workspaces'] as List).first;
    space['readOnly'] = true;
    expect(draft.readOnly, isTrue);
    space.remove('readOnly');
    leap['hidden'] = true;
    expect(prior.available, isFalse);
    draft.dispose();
    prior.dispose();
    await store.close();
    await dir.delete(recursive: true);
  });

  test(
    'Edit past day in place then export, reimport twice and reopen',
    () async {
      final root = await Directory.systemTemp.createTemp('diary-copy-');
      final source = await WorkspaceStore.open(
        Directory.fromUri(root.uri.resolve('source/')),
      );
      final rows = [
        entry(day, 'Итоги')..['keep'] = 42,
        entry('2032-01-01', 'Планы'),
      ];
      source.document.data['diaryNotes'] = rows;
      final draft = DiaryDraft(source, day);
      draft.edit('Итоги · вечер');
      await draft.flush();
      draft.dispose();
      final file = File.fromUri(root.uri.resolve('days.json'));
      await source.exportFile(file);
      await source.close();
      final dest = Directory.fromUri(root.uri.resolve('dest/'));
      final copy = await WorkspaceStore.open(dest);
      await copy.importFile(file);
      await copy.importFile(file);
      await copy.close();
      final reopened = await WorkspaceStore.open(dest);
      expect(reopened.document.data['diaryNotes'], rows);
      expect(rows.first['id'], 'original-$day');
      expect(rows.first['body'], 'Итоги · вечер');
      expect(rows.first['keep'], 42);
      await reopened.close();
      await root.delete(recursive: true);
    },
  );
  testWidgets(
    'History keyboard, missing dates, previous and today in one shell tab',
    (t) async {
      final store = await setup(t, const Size(800, 650));
      t.platformDispatcher.accessibilityFeaturesTestValue =
          const FakeAccessibilityFeatures(disableAnimations: true);
      addTearDown(t.platformDispatcher.clearAccessibilityFeaturesTestValue);
      final rows = [
        entry('2000-12-31', 'Итоги'),
        entry('2001-01-03', 'Прогулка'),
      ];
      store.document.data['diaryNotes'] = rows;
      await t.pumpWidget(MyApp(store: store, enableAutomaticUpdates: false));
      await t.pump();
      await t.tap(find.byTooltip('Дневник').first);
      await t.pumpAndSettle();
      expect(find.byKey(field), findsOneWidget);
      await t.sendKeyDownEvent(LogicalKeyboardKey.controlLeft);
      await t.sendKeyEvent(LogicalKeyboardKey.keyJ);
      await t.sendKeyUpEvent(LogicalKeyboardKey.controlLeft);
      await t.pumpAndSettle();
      expect(find.text('Записи дневника'), findsOneWidget);
      await t.sendKeyEvent(LogicalKeyboardKey.escape);
      await t.pumpAndSettle();
      expect(find.text('Записи дневника'), findsNothing);
      await t.tap(find.byKey(const ValueKey('diary-history')));
      await t.pumpAndSettle();
      await t.sendKeyEvent(LogicalKeyboardKey.arrowDown);
      await t.pump();
      await t.sendKeyEvent(LogicalKeyboardKey.enter);
      await t.pumpAndSettle();
      expect(find.text('31 декабря 2000'), findsOneWidget);
      expect(find.text('Итоги'), findsOneWidget);
      await t.tap(find.byTooltip('Следующая запись'));
      await t.pumpAndSettle();
      expect(find.text('Прогулка'), findsOneWidget);
      await t.tap(find.byTooltip('Предыдущая запись'));
      await t.pumpAndSettle();
      expect(find.text('Итоги'), findsOneWidget);
      await t.tap(find.text('Сегодня'));
      await t.pumpAndSettle();
      expect(find.textContaining('Сегодня'), findsOneWidget);
      expect(store.localTabs.values.single['tabs'].length, 2);
      expect(rows, hasLength(2));
      expect(rows.first['body'], 'Итоги');
      await t.pumpWidget(const SizedBox());
    },
  );

  testWidgets(
    'Failed draft survives midnight, switch to today, history and retry',
    (t) async {
      final store = await setup(t, const Size(1440, 900));
      var now = DateTime(2031, 12, 31, 23, 59, 59);
      final previous = DiaryDraft(store, day);
      final current = DiaryDraft(store, '2032-01-01');
      final drafts = {day: previous, current.day: current};
      final blocker = await t.runAsync(
        () =>
            Directory.fromUri(store.directory.uri.resolve('workspace.json.tmp'))
                .create(),
      );
      var opened = previous;
      await t.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: StatefulBuilder(
              builder: (_, update) => DiaryPage(
                key: ValueKey(opened.day),
                draft: opened,
                clock: () => now,
                draftFor: (day) => drafts[day],
                onToday: () => update(() => opened = current),
                onDay: (id) => update(() => opened = drafts[id]!),
              ),
            ),
          ),
        ),
      );
      await t.pump();
      await t.enterText(find.byKey(field), 'Декабрь');
      await t.runAsync(previous.save);
      expect(previous.failed, isTrue);
      now = DateTime(2032, 1, 1);
      await t.pump(const Duration(seconds: 1));
      expect(find.textContaining('Вчера'), findsOneWidget);
      await t.tap(find.text('Открыть сегодня'));
      await t.pumpAndSettle();
      expect(find.text('1 января 2032'), findsOneWidget);
      expect(current.empty, isTrue);
      await t.tap(find.byKey(const ValueKey('diary-history')));
      await t.pumpAndSettle();
      expect(find.text('Не сохранено'), findsOneWidget);
      await t.tap(find.byKey(const ValueKey('diary-day-2031-12-31')));
      await t.pumpAndSettle();
      expect(find.text('Декабрь'), findsOneWidget);
      expect(find.text('Повторить'), findsOneWidget);
      await t.runAsync(() => blocker!.delete());
      await t.runAsync(() => t.tap(find.text('Повторить')));
      for (var i = 0; i < 100 && previous.dirty; i++) {
        await t.runAsync(
          () => Future<void>.delayed(const Duration(milliseconds: 10)),
        );
        await t.pump();
      }
      await t.pumpAndSettle();
      expect(previous.failed || previous.dirty, isFalse);
      expect(store.document.data['diaryNotes'].single['date'], day);
      await t.pumpWidget(const SizedBox());
      previous.dispose();
      current.dispose();
    },
  );
  testWidgets('Empty chronology and read-only entry do not write', (t) async {
    final store = await setup(t, const Size(800, 650));
    final data = store.document.data;
    final empty = DiaryDraft(store, day);
    await t.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: DiaryPage(
            draft: empty,
            clock: () => DateTime(2031, 12, 31),
            onToday: () {},
          ),
        ),
      ),
    );
    await t.tap(find.byKey(const ValueKey('diary-history')));
    await t.pumpAndSettle();
    expect(find.textContaining('Здесь появятся дни'), findsOneWidget);
    expect(data['diaryNotes'], isNull);
    await t.pumpWidget(const SizedBox());
    empty.dispose();
    data['diaryNotes'] = [entry(day, 'Снимок')..['readonly'] = true];
    final locked = DiaryDraft(store, day);
    await t.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: DiaryPage(
            draft: locked,
            clock: () => DateTime(2032),
            onToday: () {},
          ),
        ),
      ),
    );
    expect(t.widget<TextField>(find.byKey(field)).readOnly, isTrue);
    expect(find.text('Только чтение'), findsOneWidget);
    expect(find.text('Снимок'), findsOneWidget);
    await t.pumpWidget(const SizedBox());
    locked.dispose();
  });

  test('Six existing days retain IDs, extras, archive and content through two imports', () async {
    final dir = await Directory.systemTemp.createTemp('multi-day-');
    final store = await WorkspaceStore.open(
      Directory.fromUri(dir.uri.resolve('original/')),
    );
    final rows = [
      for (var i = 26; i <= 31; i++)
        entry('2031-12-$i', 'День $i')..['keep'] = i,
    ];
    store.document.data['diaryNotes'] = rows;
    final draft = DiaryDraft(store, day);
    for (final name in ['Планы', 'Планы', 'Парк']) {
      draft.addNote();
      draft.rename(name);
      draft.edit('Один текст');
    }
    final children = rows.last['extraNotes'] as List;
    expect(children.map((n) => n['id']).toSet(), hasLength(3));
    draft.setArchived(children[1], true);
    await draft.flush();
    draft.dispose();
    final out = File.fromUri(dir.uri.resolve('copy.json'));
    await store.exportFile(out);
    await store.close();
    final dest = Directory.fromUri(dir.uri.resolve('second/'));
    final copy = await WorkspaceStore.open(dest);
    await copy.importFile(out);
    await copy.importFile(out);
    await copy.close();
    final again = await WorkspaceStore.open(dest);
    final loaded = again.document.data['diaryNotes'] as List;
    expect(loaded, rows);
    expect(loaded, hasLength(6));
    expect(loaded.last['id'], 'original-$day');
    final open = DiaryDraft(again, day);
    final old = loaded.last['extraNotes'][1];
    open.selectNote(old);
    expect(open.controller.text, 'День 31');
    open.setArchived(old, false);
    expect(open.controller.text, 'Один текст');
    expect(open.title.text, 'Планы');
    open.edit('Другая запись');
    await open.flush();
    expect(loaded.last['extraNotes'][0]['body'], 'Один текст');
    expect(loaded.last['body'], 'День 31');
    open.dispose();
    await again.close();
    await dir.delete(recursive: true);
  });

  test(
    'Pending note is unique and never writes on open or whitespace',
    () async {
      final dir = await Directory.systemTemp.createTemp('pending-day-');
      final store = await WorkspaceStore.open(dir);
      final draft = DiaryDraft(store, day);
      draft.addNote();
      final pending = draft.controller;
      draft.rename('  ');
      draft.edit('  ');
      draft.selectNote(null);
      draft.addNote();
      expect(draft.controller, same(pending));
      await draft.flush();
      expect(store.document.data['diaryNotes'], isNull);
      draft.edit('Планы');
      draft.selectNote(null);
      expect(draft.controller.text, isEmpty);
      draft.edit('Основа');
      await draft.flush();
      final row = store.document.data['diaryNotes'].single;
      expect(row['body'], 'Основа');
      expect(row['extraNotes'].single['body'], 'Планы');
      draft.dispose();
      await store.close();
      await dir.delete(recursive: true);
    },
  );

  test(
    'Changed permissions and ambiguous IDs cannot redirect a write',
    () async {
      final dir = await Directory.systemTemp.createTemp('locked-day-');
      final store = await WorkspaceStore.open(dir);
      final row = entry(day, 'Оригинал');
      store.document.data['diaryNotes'] = [row];
      final draft = DiaryDraft(store, day);
      draft.addNote();
      draft.edit('Текст');
      final note = row['extraNotes'].single;
      note['readonly'] = true;
      draft.edit('Изменение');
      draft.setArchived(note, true);
      draft.selectNote(null);
      await expectLater(draft.flush(), throwsStateError);
      expect(draft.failed, isTrue);
      expect(note['archived'], isNull);
      expect(note['body'], 'Текст');
      note.remove('readonly');
      await draft.flush();
      row['readOnly'] = true;
      draft.addNote();
      expect(draft.controller.text, 'Оригинал');
      row.remove('readOnly');
      row['extraNotes'].add({...note as Map<String, dynamic>});
      expect(draft.canAdd, isFalse);
      draft.selectNote(note);
      expect(draft.controller.text, 'Оригинал');
      draft.dispose();
      await store.close();
      await dir.delete(recursive: true);
    },
  );
  testWidgets(
    'Keyboard, midnight, switching drafts and retry on disk failure',
    (t) async {
      final store = await setup(t, const Size(800, 650));
      t.platformDispatcher.accessibilityFeaturesTestValue =
          const FakeAccessibilityFeatures(disableAnimations: true);
      addTearDown(t.platformDispatcher.clearAccessibilityFeaturesTestValue);
      final row = entry(day, 'Основное');
      store.document.data['diaryNotes'] = [row];
      final draft = DiaryDraft(store, day);
      var now = DateTime(2031, 12, 31, 23, 59, 59);
      await t.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: DiaryPage(draft: draft, onToday: () {}, clock: () => now),
          ),
        ),
      );
      await t.pump();
      await t.sendKeyDownEvent(LogicalKeyboardKey.controlLeft);
      await t.sendKeyDownEvent(LogicalKeyboardKey.shiftLeft);
      await t.sendKeyEvent(LogicalKeyboardKey.keyN);
      await t.sendKeyUpEvent(LogicalKeyboardKey.shiftLeft);
      await t.sendKeyUpEvent(LogicalKeyboardKey.controlLeft);
      await t.pump();
      expect(find.text('Название заметки'), findsOneWidget);
      await t.enterText(find.byKey(ObjectKey(draft.title)), 'Замысел');
      await t.enterText(find.byKey(field), 'Первый текст');
      await t.pump();
      await t.tap(find.text('Добавить заметку'));
      await t.pump();
      await t.enterText(find.byKey(field), 'Второй текст');
      await t.pump();
      final blocker = await t.runAsync(
        () =>
            Directory.fromUri(store.directory.uri.resolve('workspace.json.tmp'))
                .create(),
      );
      await t.runAsync(draft.save);
      now = DateTime(2032);
      await t.pump(const Duration(seconds: 1));
      expect(find.textContaining('Вчера'), findsOneWidget);
      await t.tap(find.text('Замысел'));
      await t.pump();
      expect(draft.controller.text, 'Первый текст');
      expect(find.text('Повторить'), findsOneWidget);
      await t.runAsync(() => blocker!.delete());
      await t.runAsync(draft.flush);
      await t.pump();
      await t.tap(find.byTooltip('В архив дня'));
      await t.pump();
      await t.pump(const Duration(milliseconds: 100));
      await t.runAsync(draft.flush);
      expect(draft.controller.text, 'Основное');
      await t.tap(find.byTooltip('Вернуть из архива'));
      await t.pump();
      await t.pump(const Duration(milliseconds: 100));
      await t.tap(find.text('Вернуть · Замысел'));
      await t.pump();
      await t.pump(const Duration(milliseconds: 100));
      expect(draft.controller.text, 'Первый текст');
      await t.runAsync(draft.flush);
      expect(row['extraNotes'][1]['body'], 'Второй текст');
      expect(row['date'], day);
      expect(row['body'], 'Основное');
      await t.pumpWidget(const SizedBox());
      draft.dispose();
    },
  );

  testWidgets('Overflow selects by ID, skips hidden and empty drafts', (
    t,
  ) async {
    final store = await setup(t, const Size(800, 650));
    final row = entry(day, 'Основное');
    row['extraNotes'] = [
      for (var i = 1; i <= 5; i++)
        <String, dynamic>{
          'id': 'id$i',
          'ownerId': i == 4 ? 'other' : 'me',
          'hidden': i == 5,
          'body': 'Текст $i',
          'title': 'Заметка $i',
        },
    ];
    store.document.data['diaryNotes'] = [row];
    final draft = DiaryDraft(store, day);
    await t.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: DiaryPage(
            draft: draft,
            onToday: () {},
            clock: () => DateTime(2032),
          ),
        ),
      ),
    );
    await t.tap(find.text('Добавить за 31 дек'));
    await t.pumpAndSettle();
    await t.tap(find.text('Запись дня'));
    await t.pumpAndSettle();
    await t.tap(find.byTooltip('Скрыть заметки дня'));
    await t.pumpAndSettle();
    await t.tap(find.byTooltip('Все заметки дня'));
    await t.pumpAndSettle();
    for (final label in ['Новая заметка', 'Заметка 4', 'Заметка 5']) {
      expect(find.text(label), findsNothing);
    }
    await t.tap(find.text('Заметка 3'));
    await t.pumpAndSettle();
    expect(draft.controller.text, 'Текст 3');
    expect(draft.dirty, isFalse);
    await t.pumpWidget(const SizedBox());
    draft.dispose();
  });

  Map<String, dynamic> extra(String id, String title, String body) => {
    'id': id,
    'ownerId': 'me',
    'title': title,
    'body': body,
  };

  const search = ValueKey('diary-search');
  testWidgets(
    'Sort keeps the exact dated hit and reopening history restores its position',
    (t) async {
      final store = await setup(t, const Size(800, 650));
      String date(int offset) => DateTime.utc(
        2031,
        12,
        31 - offset,
      ).toIso8601String().substring(0, 10);
      final data = store.document.data;
      data['diaryNotes'] = [
        for (int i = 0; i < 60; i++) entry(date(i), 'Маршрут $i'),
      ];
      store.localTabs[data['activeWs']] = <String, dynamic>{
        'active': 0,
        'tabs': [
          {
            'position': 0,
            'history': [
              {'page': 'diary', 'id': day},
            ],
          },
        ],
      };
      await t.pumpWidget(
        MyApp(
          store: store,
          enableAutomaticUpdates: false,
          diaryClock: () => DateTime(2031, 12, 31),
        ),
      );
      await t.pumpAndSettle();
      await t.tap(find.text('Все записи'));
      await t.pumpAndSettle();
      expect(t.testTextInput.hasAnyClients, isTrue);
      t.testTextInput.enterText('маршрут');
      await t.pumpAndSettle();
      final hit = find.byKey(ValueKey('diary-item-${date(1)}-main'));
      await t.sendKeyEvent(LogicalKeyboardKey.arrowDown);
      await t.pumpAndSettle();
      await t.tap(find.text('Сначала новые'));
      await t.pumpAndSettle();
      expect(hit.hitTestable(), findsOneWidget);
      final y = t.getTopLeft(hit).dy;
      await t.testTextInput.receiveAction(TextInputAction.done);
      await t.pumpAndSettle();
      expect(
        t.widget<TextField>(find.byKey(field)).controller!.text,
        'Маршрут 1',
      );
      await t.tap(find.text('Все записи'));
      await t.pumpAndSettle();
      expect(
        t.widget<TextField>(find.byKey(search)).controller!.text,
        'маршрут',
      );
      expect(hit.hitTestable(), findsOneWidget);
      expect(t.getTopLeft(hit).dy, closeTo(y, 1));
      expect(store.localTabs.toString(), isNot(contains('маршрут')));
      await t.pumpWidget(const SizedBox());
    },
  );

  testWidgets(
    'Second note can be cancelled repeatedly without writing a blank or crossing the undo history',
    (t) async {
      final store = await setup(t, const Size(800, 650));
      final row = entry(day, 'Основа')
        ..['extraNotes'] = [extra('original', 'Книга', 'На полке')];
      store.document.data['diaryNotes'] = [row];
      final draft = DiaryDraft(store, day);
      await t.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: DiaryPage(
              draft: draft,
              onToday: () {},
              clock: () => DateTime(2031, 12, 31),
            ),
          ),
        ),
      );
      await t.pumpAndSettle();
      await t.tap(find.text('Книга'));
      await t.pumpAndSettle();
      const position = TextSelection.collapsed(offset: 3);
      draft.controller.selection = position;
      Future<void> chord(LogicalKeyboardKey key, {bool shift = false}) async {
        await t.sendKeyDownEvent(LogicalKeyboardKey.controlLeft);
        if (shift) await t.sendKeyDownEvent(LogicalKeyboardKey.shiftLeft);
        await t.sendKeyEvent(key);
        if (shift) await t.sendKeyUpEvent(LogicalKeyboardKey.shiftLeft);
        await t.sendKeyUpEvent(LogicalKeyboardKey.controlLeft);
        await t.pumpAndSettle();
      }

      for (final keyboard in [true, false]) {
        await chord(LogicalKeyboardKey.keyN, shift: true);
        await chord(LogicalKeyboardKey.keyN, shift: true);
        expect(find.text('Новая заметка'), findsOneWidget);
        await t.enterText(find.byKey(field), '   ');
        if (keyboard) {
          await t.sendKeyEvent(LogicalKeyboardKey.escape);
        } else {
          await t.tap(find.byKey(const ValueKey('diary-cancel')));
        }
        await t.pumpAndSettle();
        expect(draft.controller.text, 'На полке');
        expect(draft.controller.selection, position);
        expect(row['extraNotes'], hasLength(1));
        expect(draft.dirty, isFalse);
      }
      await chord(LogicalKeyboardKey.keyN, shift: true);
      t.testTextInput.enterText('Новая');
      await t.pump(const Duration(milliseconds: 600));
      t.testTextInput.enterText('Новая версия');
      await t.pump(const Duration(milliseconds: 600));
      await chord(LogicalKeyboardKey.keyZ);
      expect(draft.controller.text, 'Новая');
      expect(row['extraNotes'].first['body'], 'На полке');
      expect(row['extraNotes'].last['body'], 'Новая');
      await t.runAsync(draft.flush);
      await t.pumpWidget(const SizedBox());
      draft.dispose();
    },
  );
  test(
    'Calendar view belongs to its tab and rejects invalid persisted dates',
    () {
      final tabs = WorkingTabs();
      tabs.visit((page: AppPage.events, id: null));
      tabs.active.calendarDay = '2028-02-29';
      tabs.visit(route, separate: true);
      final index = RouteIndex({'projects': [], 'customTabs': []});
      final restored = WorkingTabs(saved: tabs.encode(), index: index);
      expect(restored.tabs.first.calendarDay, '2028-02-29');
      expect(restored.active.calendarDay, isNull);
      final bad = restored.tabs.first.encode()..['calendarDay'] = '2027-02-29';
      expect(WorkingTab.read(bad, index)!.calendarDay, isNull);
    },
  );
  testWidgets(
    'Narrow Ctrl+F keeps the day, promotion searches all dates and calendar shortcut uses the row date',
    (t) async {
      final store = await setup(t, const Size(485, 410));
      const other = '2031-12-30';
      store.document.data['diaryNotes'] = [
        entry(day, 'Общее сегодня'),
        entry(other, 'Общее вчера'),
      ];
      String? opened;
      final draft = DiaryDraft(store, day);
      await t.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: DiaryPage(
              draft: draft,
              onToday: () {},
              onCalendar: (date) => opened = date,
              clock: () => DateTime(2032),
            ),
          ),
        ),
      );
      await t.pumpAndSettle();
      await t.sendKeyDownEvent(LogicalKeyboardKey.controlLeft);
      await t.sendKeyEvent(LogicalKeyboardKey.keyF);
      await t.sendKeyUpEvent(LogicalKeyboardKey.controlLeft);
      await t.pumpAndSettle();
      await t.enterText(find.byKey(search), 'общее');
      await t.pumpAndSettle();
      expect(find.text('Запись дня'), findsOneWidget);
      await t.tap(find.byKey(const ValueKey('diary-scope')));
      await t.pumpAndSettle();
      expect(t.widget<TextField>(find.byKey(search)).controller!.text, 'общее');
      expect(find.text('Запись дня'), findsNWidgets(2));
      await t.tap(find.byKey(const ValueKey('diary-calendar:2031-12-30')));
      await t.pumpAndSettle();
      expect(opened, other);
      expect(draft.day, day);
      await t.pumpWidget(const SizedBox());
      draft.dispose();
    },
  );

  testWidgets(
    'Day rail searches with Ctrl+F and opens by ID without discarding changes',
    (t) async {
      final store = await setup(t, const Size(800, 650));
      t.platformDispatcher.accessibilityFeaturesTestValue =
          const FakeAccessibilityFeatures(disableAnimations: true);
      addTearDown(t.platformDispatcher.clearAccessibilityFeaturesTestValue);
      final row = entry(day, 'Оригинал')
        ..['extraNotes'] = [
          extra('one', 'Одинаково', 'Текст А'),
          extra('two', 'Одинаково', 'Поездка'),
        ];
      store.document.data['diaryNotes'] = [row];
      final draft = DiaryDraft(store, day);
      await t.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: DiaryPage(
              draft: draft,
              onToday: () {},
              clock: () => DateTime(2032),
            ),
          ),
        ),
      );
      await t.pump();
      await t.enterText(find.byKey(field), 'Несохранённый ввод');
      draft.controller.selection = const TextSelection.collapsed(offset: 4);
      await t.sendKeyDownEvent(LogicalKeyboardKey.controlLeft);
      await t.sendKeyEvent(LogicalKeyboardKey.keyF);
      await t.sendKeyUpEvent(LogicalKeyboardKey.controlLeft);
      await t.pump();
      expect(
        t.widget<TextField>(find.byKey(search)).focusNode!.hasFocus,
        isTrue,
      );
      await t.enterText(find.byKey(search), 'пОеЗД');
      await t.pump();
      expect(find.text('Одинаково'), findsOneWidget);
      await t.testTextInput.receiveAction(TextInputAction.done);
      await t.pump();
      expect(draft.controller.text, 'Поездка');
      await t.tap(find.byTooltip('Очистить поиск'));
      await t.pump();
      await t.tap(find.text('Запись дня'));
      await t.pump();
      expect(draft.controller.text, 'Несохранённый ввод');
      expect(draft.controller.selection.baseOffset, 4);
      await t.tap(find.text('Все записи'));
      await t.pump();
      await t.sendKeyEvent(LogicalKeyboardKey.escape);
      await t.pump();
      expect(draft.controller.text, 'Несохранённый ввод');
      expect(row['extraNotes'], hasLength(2));
      await t.runAsync(draft.flush);
      await t.pumpWidget(const SizedBox());
      draft.dispose();
    },
  );

  testWidgets(
    'All entries sorts dates, rejects hidden or revoked targets and opens exact readonly child',
    (t) async {
      final store = await setup(t, const Size(1440, 900));
      const prior = '2030-12-30';
      final a = extra('a', 'Тетрадь', 'Лес')..['readOnly'] = true;
      final b = extra('b', 'Тетрадь', 'Поле');
      final past = entry(prior, '')
        ..['extraNotes'] = [
          a,
          b,
          extra('f', 'Закрыто', 'А')..['ownerId'] = 'other',
          extra('h', 'Скрыто', 'Б')..['hidden'] = true,
          extra('r', 'Архив', 'В')..['archived'] = true,
        ];
      final row = entry(day, 'Дневник');
      store.document.data['diaryNotes'] = [
        row,
        past,
        entry('2032-01-03', 'Будущее'),
        entry('2030-01-02', 'Повтор'),
        entry('2030-01-02', 'Повтор'),
      ];
      final draft = DiaryDraft(store, day);
      final older = DiaryDraft(store, prior);
      String? opened;
      await t.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: DiaryPage(
              draft: draft,
              onToday: () {},
              onDay: (d) => opened = d,
              draftFor: (d) => d == prior ? older : null,
              clock: () => DateTime(2032),
            ),
          ),
        ),
      );
      await t.tap(find.text('Все записи'));
      await t.pumpAndSettle();
      for (final s in ['Закрыто', 'Скрыто', 'Архив', 'Будущее', 'Повтор']) {
        expect(find.text(s), findsNothing);
      }
      expect(find.text('Запись дня'), findsOneWidget);
      expect(find.text('Тетрадь'), findsNWidgets(2));
      await t.tap(find.text('Сначала новые'));
      await t.pump();
      expect(
        t.getTopLeft(find.text('Тетрадь').first).dy,
        lessThan(t.getTopLeft(find.text('Запись дня')).dy),
      );
      b['hidden'] = true;
      await t.tap(find.text('Тетрадь').last);
      await t.pump();
      expect(opened, isNull);
      expect(find.text('Запись больше недоступна'), findsOneWidget);
      await t.enterText(find.byKey(search), 'поле');
      await t.pump();
      expect(find.text('Ничего не найдено'), findsOneWidget);
      await t.enterText(find.byKey(search), 'ЛЕС');
      await t.pump();
      await t.tap(find.text('Тетрадь'));
      await t.pump();
      expect(opened, prior);
      expect(older.readOnly, isTrue);
      expect(older.controller.text, 'Лес');
      expect(older.dirty, isFalse);
      expect(draft.dirty, isFalse);
      await t.pumpWidget(const SizedBox());
      draft.dispose();
      older.dispose();
    },
  );

  testWidgets(
    'Local rail preferences survive session snapshots without writing search or body',
    (t) async {
      final store = await setup(t, const Size(800, 650));
      final row = entry(day, 'Документ')
        ..['extraNotes'] = [extra('ref', 'Схема', 'Секрет')];
      store.document.data['diaryNotes'] = [row];
      final draft = DiaryDraft(store, day);
      await t.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: DiaryPage(
              draft: draft,
              onToday: () {},
              clock: () => DateTime(2032),
            ),
          ),
        ),
      );
      await t.tap(find.text('Схема'));
      await t.pump();
      await t.tap(find.byTooltip('Скрыть заметки дня'));
      await t.pump();
      await t.tap(find.text('Все записи'));
      await t.pump();
      await t.enterText(find.byKey(search), 'проверка');
      await t.pump();
      final space = store.document.data['activeWs'] as String;
      store.rememberTabs(space, {'active': 0});
      await t.runAsync(store.saveTabs);
      final prefs = store.localTabs[space]['diaryView'];
      expect(prefs['rail'], isFalse);
      expect(prefs['root'], isTrue);
      expect(prefs['child'], 'ref');
      expect(store.document.data.containsKey('diaryView'), isFalse);
      final raw = await t.runAsync(
        () =>
            File.fromUri(store.directory.uri.resolve('local-tabs.json'))
                .readAsString(),
      );
      expect(raw, contains('diaryView'));
      for (final s in ['проверка', 'Секрет', 'Схема']) {
        expect(raw, isNot(contains(s)));
      }
      await t.pumpWidget(const SizedBox());
      draft.dispose();
      final next = DiaryDraft(store, day);
      expect(next.controller.text, 'Секрет');
      next.dispose();
      row['extraNotes'][0]['hidden'] = true;
      final hidden = DiaryDraft(store, day);
      expect(hidden.controller.text, 'Документ');
      hidden.dispose();
    },
  );

  testWidgets(
    '150% model keeps the editor accessible and restores the rail on resize',
    (t) async {
      final store = await setup(t, const Size(800, 650));
      t.view.devicePixelRatio = 1.5;
      final row = entry(day, 'А')
        ..['extraNotes'] = [
          extra(
            'one',
            'Название заметки на несколько очень длинных строк',
            'Один',
          ),
        ];
      store.document.data['diaryNotes'] = [row];
      final draft = DiaryDraft(store, day);
      await t.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: DiaryPage(
              draft: draft,
              onToday: () {},
              clock: () => DateTime(2032),
            ),
          ),
        ),
      );
      await t.pump();
      expect(find.text('Заметки дня'), findsNothing);
      expect(find.byKey(field), findsOneWidget);
      await t.tap(find.text('Все записи'));
      await t.pumpAndSettle();
      await t.tap(find.byKey(const ValueKey('diary-item-2031-12-31-one')));
      await t.pumpAndSettle();
      expect(draft.controller.text, 'Один');
      t.view.devicePixelRatio = 1;
      await t.pumpAndSettle();
      expect(find.text('Заметки дня'), findsOneWidget);
      expect(t.getSize(find.byKey(field)).width, greaterThan(490));
      expect(draft.dirty, isFalse);
      await t.pumpWidget(const SizedBox());
      draft.dispose();
    },
  );
}
