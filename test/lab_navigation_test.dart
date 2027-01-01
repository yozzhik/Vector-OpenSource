import 'dart:async';

import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:vector/data/vector_document.dart';
import 'package:vector/features/notes/project_notes.dart';
import 'package:vector/features/projects/projects.dart';

void main() {
  final search = find.byKey(const ValueKey('lab-find'));
  final title = find.byKey(const ValueKey('note-title-input'));
  final body = find.byKey(const ValueKey('note-body-input'));
  Future<void> chord(WidgetTester t, LogicalKeyboardKey key) async {
    await t.sendKeyDownEvent(LogicalKeyboardKey.controlLeft);
    await t.sendKeyEvent(key);
    await t.sendKeyUpEvent(LogicalKeyboardKey.controlLeft);
    await t.pumpAndSettle();
  }

  Future<void> lab(
    WidgetTester t,
    Future<void> Function(JsonObject p, JsonObject Function() current) check, {
    double width = 1280,
    Future<bool> Function()? save,
    bool reduce = false,
  }) async {
    t.view.devicePixelRatio = 1;
    t.view.physicalSize = Size(width, 760);
    final project = createProject(
      title: 'Студия',
      color: '#f2a66c',
      stages: false,
    );
    project['labFolders'] = [
      <String, dynamic>{'id': 'folder', 'name': 'Записи', 'labOrder': 1000},
    ];
    project['notes'] = [
      <String, dynamic>{
        'id': 'one',
        'title': 'Черновик',
        'body': 'Ёлка и звук\nКонец',
        'folderId': 'folder',
        'labOrder': 1000,
      },
      <String, dynamic>{
        'id': 'two',
        'title': 'Звук',
        'body': 'Эфир',
        'labOrder': 2000,
      },
      <String, dynamic>{
        'id': 'three',
        'title': 'Финал',
        'body': 'Чистый звук',
        'labOrder': 3000,
      },
    ];
    final notes = project['notes'] as List<JsonObject>;
    var current = notes.first;
    try {
      await t.pumpWidget(
        MaterialApp(
          theme: ThemeData.dark(),
          home: Scaffold(
            body: StatefulBuilder(
              builder: (context, update) => MediaQuery(
                data: MediaQuery.of(context)
                    .copyWith(disableAnimations: reduce),
                child: ProjectNotes(
                  project: project,
                  current: current,
                  projects: [project],
                  tasks: const [],
                  select: (id) => update(
                    () => current = notes.firstWhere((n) => n['id'] == id),
                  ),
                  openNote: (_, _) {},
                  openTarget: (_) {},
                  commit: (change, rollback) async {
                    change();
                    final ok = save == null || await save();
                    if (!ok) rollback();
                    update(() {});
                    return ok;
                  },
                ),
              ),
            ),
          ),
        ),
      );
      await t.pumpAndSettle();
      await check(project, () => current);
      expect(t.takeException(), isNull);
    } finally {
      await t.pumpWidget(const SizedBox());
      t.view.resetPhysicalSize();
      t.view.resetDevicePixelRatio();
    }
  }

  testWidgets(
    'search prefers title, supports arrows, Enter, Escape and Russian ё',
    (t) => lab(t, (p, current) async {
      await chord(t, LogicalKeyboardKey.keyF);
      expect(t.widget<TextField>(search).focusNode!.hasFocus, isTrue);
      await t.enterText(search, 'ЕЛКА');
      await t.pumpAndSettle();
      expect(find.text('Ничего не найдено'), findsNothing);
      await t.enterText(search, 'звук');
      await t.pumpAndSettle();
      await t.sendKeyEvent(LogicalKeyboardKey.enter);
      await t.pumpAndSettle();
      expect(current()['id'], 'two');
      await chord(t, LogicalKeyboardKey.keyF);
      await t.sendKeyEvent(LogicalKeyboardKey.arrowDown);
      await t.sendKeyEvent(LogicalKeyboardKey.arrowDown);
      await t.sendKeyEvent(LogicalKeyboardKey.enter);
      await t.pumpAndSettle();
      expect(current()['id'], 'three');
      await chord(t, LogicalKeyboardKey.keyF);
      await t.sendKeyEvent(LogicalKeyboardKey.escape);
      await t.pumpAndSettle();
      expect(t.widget<TextField>(search).controller!.text, isEmpty);
      expect(find.text('Записи'), findsOneWidget);
    }),
  );

  testWidgets('new note in selected folder, title to body and failed switch', (
    t,
  ) async {
    var fail = false;
    await lab(t, (p, current) async {
      await chord(t, LogicalKeyboardKey.keyN);
      expect(current()['folderId'], 'folder');
      expect(p['notes'], hasLength(4));
      expect(t.widget<TextField>(title).focusNode!.hasFocus, isTrue);
      await t.enterText(title, 'План');
      await t.testTextInput.receiveAction(TextInputAction.next);
      await t.pumpAndSettle();
      expect(t.widget<TextField>(body).focusNode!.hasFocus, isTrue);
      await t.enterText(body, 'Критичный черновик');
      fail = true;
      await t.tap(find.text('Финал'));
      await t.pumpAndSettle();
      expect(t.widget<TextField>(body).controller!.text, 'Критичный черновик');
      expect(find.text('Ошибка сохранения'), findsOneWidget);
      fail = false;
      await chord(t, LogicalKeyboardKey.keyE);
      expect(current()['body'], 'Критичный черновик');
      expect(body, findsNothing);
    }, save: () async => !fail);
  });

  testWidgets(
    'live multiline replacement is idempotent and preserves the next block',
    (t) => lab(t, (p, current) async {
      await chord(t, LogicalKeyboardKey.keyE);
      await t.tap(find.text('Live Preview'));
      await t.pumpAndSettle();
      await t.tap(find.byKey(const ValueKey('lab-live-block-0')));
      await t.pumpAndSettle();
      final block = find.byKey(const ValueKey('lab-live-source-0'));
      await t.enterText(block, 'A\nB');
      await t.pump();
      await t.enterText(block, 'A\nBC\nD');
      await t.pump();
      await t.enterText(block, 'A\nBCD');
      await t.tap(find.text('Готово'));
      await t.pumpAndSettle();
      expect(current()['body'], 'A\nBCD\nКонец');
    }),
  );

  testWidgets(
    'narrow tree slides over a single live editor without losing selection',
    (t) => lab(t, (p, current) async {
      await chord(t, LogicalKeyboardKey.keyE);
      await t.enterText(body, 'Черновик');
      final ctrl = t.widget<TextField>(body).controller!;
      ctrl.selection = const TextSelection.collapsed(offset: 3);
      await t.tap(find.byTooltip('Показать дерево'));
      await t.pump();
      await t.pump(const Duration(milliseconds: 45));
      final panel = find.byKey(const ValueKey('lab-tree-pane'));
      expect(t.getTopLeft(panel).dx, lessThan(0));
      await t.pumpAndSettle();
      expect(t.getTopLeft(panel).dx, 0);
      await t.tap(find.byTooltip('Скрыть дерево'));
      await t.pumpAndSettle();
      expect(panel, findsNothing);
      expect(t.widget<TextField>(body).controller, same(ctrl));
      expect(ctrl.text, 'Черновик');
      expect(ctrl.selection.baseOffset, 3);
      await chord(t, LogicalKeyboardKey.keyF);
      expect(t.widget<TextField>(search).focusNode!.hasFocus, isTrue);
    }, width: 540),
  );

  testWidgets('reduced motion and queued creation never create a second note', (
    t,
  ) async {
    final write = Completer<bool>();
    await lab(
      t,
      (p, current) async {
        await t.tap(find.byTooltip('Показать дерево'));
        await t.pump();
        expect(t.getTopLeft(search).dx, greaterThan(0));
        await chord(t, LogicalKeyboardKey.keyN);
        await chord(t, LogicalKeyboardKey.keyN);
        expect(p['notes'], hasLength(4));
        write.complete(true);
        await t.pumpAndSettle();
        expect(current()['title'], 'Новая заметка');
        expect(title, findsOneWidget);
      },
      width: 480,
      reduce: true,
      save: () => write.future,
    );
  });
  testWidgets(
    'resizing and collapsing the pane keeps the editor and its draft',
    (t) => lab(t, (p, current) async {
      await chord(t, LogicalKeyboardKey.keyE);
      await t.enterText(body, 'Текст остаётся в редакторе');
      final controller = t.widget<TextField>(body).controller;
      final pane = find.byKey(const ValueKey('lab-tree-pane'));
      final start = t.getSize(pane).width;
      await t.drag(
        find.byKey(const ValueKey('lab-resize')),
        const Offset(114, 0),
      );
      await t.pumpAndSettle();
      expect(t.getSize(pane).width, greaterThan(start));
      await t.tap(find.byTooltip('Скрыть дерево'));
      await t.pumpAndSettle();
      expect(pane, findsNothing);
      await chord(t, LogicalKeyboardKey.keyF);
      expect(t.widget<TextField>(search).focusNode!.hasFocus, isTrue);
      expect(t.getSize(pane).width, greaterThan(start));
      expect(t.widget<TextField>(body).controller, same(controller));
      expect(controller!.text, 'Текст остаётся в редакторе');
    }),
  );

  testWidgets(
    'link completion follows the current caret and reuses closing brackets',
    (t) => lab(t, (p, current) async {
      await chord(t, LogicalKeyboardKey.keyE);
      await t.enterText(body, 'См. [[Зв');
      await t.pump(const Duration(milliseconds: 170));
      expect(find.text('Заметка · Звук'), findsOneWidget);
      final ctrl = t.widget<TextField>(body).controller!;
      // Type again before the delayed list refresh; a stale range used to
      // leave the last characters after the link.
      await t.enterText(body, 'См. [[Звук]] далее');
      ctrl.selection = const TextSelection.collapsed(offset: 10);
      await t.sendKeyEvent(LogicalKeyboardKey.tab);
      await t.pumpAndSettle();
      expect(ctrl.text, "См. [[note:${p['id']}:two|Звук]] далее");
      await t.enterText(body, '[[');
      await t.pump(const Duration(milliseconds: 160));
      await t.sendKeyEvent(LogicalKeyboardKey.arrowDown);
      await t.pumpAndSettle();
      await t.sendKeyEvent(LogicalKeyboardKey.escape);
      await t.pumpAndSettle();
      expect(ctrl.text, '[[');
      expect(find.text('Заметка · Звук'), findsNothing);
    }),
  );

  testWidgets(
    'a folder menu creates a note there from another branch',
    (t) => lab(t, (p, current) async {
      await t.tap(find.text('Финал'));
      await t.pumpAndSettle();
      expect(current()['folderId'], isNull);
      await t.tap(find.text('Записи'), buttons: 2);
      await t.pumpAndSettle();
      await t.tap(find.text('Новая заметка').last);
      await t.pumpAndSettle();
      expect(current()['folderId'], 'folder');
      expect(p['notes'], hasLength(4));
      expect(t.widget<TextField>(title).focusNode!.hasFocus, isTrue);
    }),
  );

  testWidgets(
    'typing while a new note is being saved preserves the old draft',
    (t) async {
      final write = Completer<bool>();
      await lab(t, (p, current) async {
        final first = current();
        await chord(t, LogicalKeyboardKey.keyE);
        await chord(t, LogicalKeyboardKey.keyN);
        expect(p['notes'], hasLength(4));
        await t.enterText(body, 'Последнее изменение');
        write.complete(true);
        await t.pumpAndSettle();
        expect(first['body'], 'Последнее изменение');
        expect(current()['title'], 'Новая заметка');
        expect(current()['body'], isEmpty);
      }, save: () => write.future);
    },
  );

  testWidgets(
    'a failed creation restores manual order and folder visibility',
    (t) => lab(t, (p, current) async {
      final before = current();
      before.remove('labOrder');
      (p['labClosed'] as List).add('folder');
      await chord(t, LogicalKeyboardKey.keyN);
      expect(p['notes'], hasLength(3));
      expect(before.containsKey('labOrder'), isFalse);
      expect(p['labClosed'], ['folder']);
      expect(current(), same(before));
    }, save: () async => false),
  );

  testWidgets(
    'inactive rows expose actions on keyboard focus and invoke the same menu',
    (t) => lab(t, (p, current) async {
      final row = find.byKey(const ValueKey('note:two'));
      final actions = find.descendant(
        of: row,
        matching: find.byTooltip('Действия'),
      );
      expect(actions, findsNothing);
      Focus.of(t.element(row)).requestFocus();
      await t.pumpAndSettle();
      expect(actions, findsOneWidget);
      await t.sendKeyEvent(LogicalKeyboardKey.tab);
      await t.pumpAndSettle();
      await t.sendKeyEvent(LogicalKeyboardKey.enter);
      await t.pumpAndSettle();
      await t.tap(find.text('Переименовать'));
      await t.pumpAndSettle();
      final field = find.byKey(const ValueKey('lab-inline-rename'));
      expect(t.widget<TextField>(field).controller!.text, 'Звук');
      await t.sendKeyEvent(LogicalKeyboardKey.escape);
      await t.pumpAndSettle();
      expect(current()['id'], 'one');
      expect(field, findsNothing);
    }),
  );

  testWidgets(
    '744px lab opens over the draft, restores the caret and keeps its scroll',
    (t) => lab(
      t,
      (p, current) async {
        final drawer = find.byKey(const ValueKey('lab-tree-pane'));
        expect(drawer, findsNothing);
        await chord(t, LogicalKeyboardKey.keyE);
        expect(t.getSize(body).width, 704);
        final ctrl = t.widget<TextField>(body).controller!;
        final draft = List.filled(90, 'Запись на прогулке').join('\n');
        await t.enterText(body, draft);
        const selection = TextSelection(baseOffset: 322, extentOffset: 331);
        ctrl.selection = selection;
        await t.pumpAndSettle();
        final offset = Scrollable.of(
          t.element(body),
          axis: Axis.vertical,
        ).position;
        offset.jumpTo(310);
        await t.pumpAndSettle();
        final saved = offset.pixels;
        expect(saved, greaterThan(0));
        await chord(t, LogicalKeyboardKey.keyF);
        expect(t.widget<TextField>(search).focusNode!.hasFocus, isTrue);
        expect(t.getSize(body).width, 704);
        await t.enterText(search, 'Финал');
        await t.sendKeyEvent(LogicalKeyboardKey.escape);
        await t.pumpAndSettle();
        expect(drawer, findsOneWidget);
        await t.sendKeyEvent(LogicalKeyboardKey.escape);
        await t.pumpAndSettle();
        expect(drawer, findsNothing);
        expect(t.widget<TextField>(body).focusNode!.hasFocus, isTrue);
        expect(t.widget<TextField>(body).controller, same(ctrl));
        expect(ctrl.text, draft);
        expect(ctrl.selection, selection);
        expect(offset.pixels, closeTo(saved, 1));
        await chord(t, LogicalKeyboardKey.enter);
        expect(body, findsNothing);
        expect(current()['body'], draft);
      },
      width: 744,
      reduce: true,
    ),
  );
  testWidgets(
    'breadcrumb opens the actual nested folder and the selected note',
    (t) => lab(t, (p, current) async {
      final folders = p['labFolders'] as List;
      folders.add(<String, dynamic>{'id': 'outer', 'name': 'Монтаж'});
      folders.first['parentId'] = 'outer';
      (p['labClosed'] as List).addAll(['outer', 'folder']);
      await chord(t, LogicalKeyboardKey.keyE);
      await t.tap(find.byKey(const ValueKey('lab-location')));
      await t.pumpAndSettle();
      expect(p['labClosed'], isEmpty);
      expect(find.text('Монтаж'), findsOneWidget);
      expect(find.byKey(const ValueKey('note:one')), findsOneWidget);
      await t.tap(find.byTooltip('Скрыть дерево'));
      await t.pumpAndSettle();
      expect(t.widget<TextField>(body).focusNode!.hasFocus, isTrue);
      expect(current()['id'], 'one');
    }, width: 744),
  );
  testWidgets(
    'dock width survives compact mode while editing',
    (t) => lab(t, (p, current) async {
      final pane = find.byKey(const ValueKey('lab-tree-pane'));
      await t.drag(
        find.byKey(const ValueKey('lab-resize')),
        const Offset(64, 0),
      );
      await t.pumpAndSettle();
      final width = t.getSize(pane).width;
      expect(width, greaterThan(248));
      await chord(t, LogicalKeyboardKey.keyE);
      final ctrl = t.widget<TextField>(body).controller!;
      await t.enterText(body, 'Текст и [[ссылки]]');
      t.view.physicalSize = const Size(744, 604);
      await t.pumpAndSettle();
      expect(pane, findsNothing);
      expect(t.getSize(body).width, 704);
      t.view.physicalSize = const Size(1280, 760);
      await t.pumpAndSettle();
      expect(t.getSize(pane).width, width);
      expect(t.widget<TextField>(body).controller, same(ctrl));
      expect(ctrl.text, 'Текст и [[ссылки]]');
    }),
  );
}
