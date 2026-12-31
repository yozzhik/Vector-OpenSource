import 'dart:io';
import 'dart:ui' as ui;

import 'package:flutter/gestures.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:integration_test/integration_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:vector/data/workspace_store.dart';
import 'package:vector/data/draft_book.dart';
import 'package:vector/features/projects/projects.dart';
import 'package:vector/features/tasks/list_tasks.dart';
import 'package:vector/features/tasks/task_inspector.dart';
import 'package:vector/features/tasks/task_list_page.dart';
import 'package:vector/main.dart';

void main() {
  IntegrationTestWidgetsFlutterBinding.ensureInitialized();
  for (final narrow in [false, true]) {
    final mode = narrow ? 'mouse' : 'keys';
    testWidgets('Return from a thought to Home with $mode', (t) async {
      final dir = await Directory.systemTemp.createTemp('vector-thought-');
      final store = await openVectorWorkspace(dir);
      final frame = GlobalKey();
      t.view.devicePixelRatio = 1;
      t.view.physicalSize = narrow
          ? const Size(800, 740)
          : const Size(1440, 900);
      t.testTextInput.register();
      const output = String.fromEnvironment('VECTOR_CAPTURE_DIR');
      Future<void> shot(String name) async {
        if (output.isEmpty) return;
        final boundary =
            frame.currentContext!.findRenderObject()! as RenderRepaintBoundary;
        final image = await boundary.toImage();
        try {
          final bytes = await image.toByteData(format: ui.ImageByteFormat.png);
          await Directory(output).create(recursive: true);
          await File('$output/$mode-$name.png')
              .writeAsBytes(bytes!.buffer.asUint8List());
        } finally {
          image.dispose();
        }
      }

      Finder key(String name) => find.byKey(ValueKey(name));
      Future<void> tap(Finder f) async {
        await t.tap(f, kind: PointerDeviceKind.mouse);
        await t.pumpAndSettle();
      }

      Future<void> chord(
        LogicalKeyboardKey key, {
        bool shift = false,
        bool alt = false,
      }) async {
        final mod = alt
            ? LogicalKeyboardKey.altLeft
            : LogicalKeyboardKey.controlLeft;
        final physical = alt
            ? PhysicalKeyboardKey.altLeft
            : PhysicalKeyboardKey.controlLeft;
        await t.sendKeyDownEvent(mod, physicalKey: physical);
        if (shift) {
          await t.sendKeyDownEvent(
            LogicalKeyboardKey.shiftLeft,
            physicalKey: PhysicalKeyboardKey.shiftLeft,
          );
        }
        await t.sendKeyEvent(
          key,
          physicalKey: {
            LogicalKeyboardKey.keyM: PhysicalKeyboardKey.keyM,
            LogicalKeyboardKey.enter: PhysicalKeyboardKey.enter,
            LogicalKeyboardKey.arrowLeft: PhysicalKeyboardKey.arrowLeft,
          }[key]!,
        );
        if (shift) {
          await t.sendKeyUpEvent(
            LogicalKeyboardKey.shiftLeft,
            physicalKey: PhysicalKeyboardKey.shiftLeft,
          );
        }
        await t.sendKeyUpEvent(mod, physicalKey: physical);
      }

      final sub = find.byWidgetPredicate(
        (w) => w is TextField && w.decoration?.hintText == 'Добавить подзадачу',
      );
      final input = key('idea-input');
      final body = key('note-body-input');
      TextField field(Finder f) => t.widget<TextField>(f);
      bool focused(Finder f) => t
          .widget<EditableText>(
            find.descendant(of: f, matching: find.byType(EditableText)),
          )
          .focusNode
          .hasFocus;
      double scroll() =>
          t.widget<TaskListPage>(find.byType(TaskListPage)).view!.scroll;
      try {
        final doc = store.document;
        final project =
            createProject(title: 'Студия', color: '#f2a66c', stages: false)
              ..['labFolders'] = [
                <String, dynamic>{'id': 'press', 'name': 'Печать'},
              ]
              ..['notes'] = [
                for (int i = 0; i < 800; i++)
                  <String, dynamic>{
                    'id': 'n$i',
                    'title': 'Черновик $i',
                    'body': 'Текст $i',
                    'updated': i,
                  },
              ];
        doc.data['projects'].add(project);
        final sample = createListTask(doc, 'home', 'Образец', DateTime.now());
        doc.data['tasks'].addAll([
          for (int i = 0; i < 4000; i++)
            <String, dynamic>{
              ...sample,
              'title': 'Монтаж $i',
              'id': 'sample-$i',
              'priority': i.isEven ? 'high' : 'low',
              'order': i * 1000,
              'subs': [],
              'comments': [],
            },
        ]);
        store.localTabs[doc.data['activeWs']] = <String, dynamic>{
          'active': 0,
          'tabs': [
            {
              'position': 0,
              'history': [
                {'page': 'home'},
              ],
            },
          ],
          'appearance': {'scale': narrow ? 150 : 100},
        };
        await store.save();
        await t.pumpWidget(
          RepaintBoundary(
            key: frame,
            child: MyApp(store: store, enableAutomaticUpdates: false),
          ),
        );
        await t.pumpAndSettle();
        await shot('initial');
        await tap(key('daily-filter-important'));
        await t.enterText(find.byType(TextField).first, 'Заказать тираж');
        await t.pumpAndSettle();
        final list = find.descendant(
          of: key('daily-main'),
          matching: find.byType(CustomScrollView),
        );
        t.widget<CustomScrollView>(list).controller!.jumpTo(910);
        await t.pumpAndSettle();
        await shot('list');
        await tap(find.textContaining('Монтаж ').hitTestable().first);
        // The title also supports double-click to rename.
        await t.pump(kDoubleTapTimeout);
        await t.pumpAndSettle();
        await shot('task');
        final task = t.widget<TaskInspector>(find.byType(TaskInspector)).task;
        await t.ensureVisible(sub);
        await t.enterText(sub, 'Уточнить цвет');
        field(sub).controller!.selection = const TextSelection.collapsed(
          offset: 8,
        );
        await t.pumpAndSettle();
        final offset = scroll();
        await shot('home');
        t.binding.handlePointerEvent(
          const PointerHoverEvent(device: 1, position: Offset(2, 2)),
        );
        await t.pumpAndSettle();
        final watch = Stopwatch()..start();
        if (narrow) {
          await t.tap(
            find.byTooltip('Записать мысль (Ctrl+Shift+M)'),
            kind: PointerDeviceKind.mouse,
          );
        } else {
          await chord(LogicalKeyboardKey.keyM, shift: true);
        }
        for (int i = 0; i < 12; i++) {
          await t.pump();
          if (input.evaluate().isNotEmpty && focused(input)) break;
        }
        watch.stop();
        debugPrint(
          'CAPTURE $mode focus=${focused(input)} us=${watch.elapsedMicroseconds} offset=$offset',
        );
        await t.pumpAndSettle();
        await shot('capture');
        await t.enterText(input, 'Проверить оттиск');
        Future<void> picker() async {
          if (narrow) {
            await tap(key('write-note'));
          } else {
            await chord(LogicalKeyboardKey.enter);
            await t.pumpAndSettle();
          }
        }

        await picker();
        await shot('picker');
        expect(focused(key('idea-note-path')), isTrue);
        if (narrow) {
          await tap(find.text('Отмена'));
        } else {
          await t.sendKeyEvent(
            LogicalKeyboardKey.escape,
            physicalKey: PhysicalKeyboardKey.escape,
          );
          await t.pumpAndSettle();
        }
        for (
          int i = 0;
          i < 20 && key('idea-note-path').evaluate().isNotEmpty;
          i++
        ) {
          await t.pump(const Duration(milliseconds: 16));
        }
        await shot('cancel');
        expect(key('idea-note-path'), findsNothing);
        expect(focused(input), isTrue);
        debugPrint('CANCEL $mode focus=${focused(input)}');
        expect(field(input).controller!.text, 'Проверить оттиск');
        await picker();
        if (narrow) {
          await tap(find.text('Студия / Печать'));
        } else {
          await t.enterText(key('idea-note-path'), 'Печать');
          await t.pumpAndSettle();
        }
        final noteWatch = Stopwatch()..start();
        if (narrow) {
          await t.tap(
            find.text('Создать и открыть'),
            kind: PointerDeviceKind.mouse,
          );
        } else {
          await t.testTextInput.receiveAction(TextInputAction.search);
        }
        for (int i = 0; i < 180; i++) {
          await t.pump(const Duration(milliseconds: 5));
          if (body.evaluate().isNotEmpty && focused(body)) break;
        }
        noteWatch.stop();
        debugPrint(
          'NOTE $mode focus=${focused(body)} us=${noteWatch.elapsedMicroseconds}',
        );
        expect(focused(body), isTrue);
        await t.pumpAndSettle();
        await shot('lab');
        expect(project['notes'], hasLength(801));
        await t.enterText(body, 'Проверить оттиск бумаги');
        await t.pumpAndSettle();
        if (narrow) {
          await tap(find.text('К задаче'));
        } else {
          await chord(LogicalKeyboardKey.arrowLeft, alt: true);
          await t.pumpAndSettle();
          expect(focused(body), isTrue);
          await t.sendKeyEvent(
            LogicalKeyboardKey.tab,
            physicalKey: PhysicalKeyboardKey.tab,
          );
          await t.pumpAndSettle();
          expect(focused(body), isFalse);
          await chord(LogicalKeyboardKey.arrowLeft, alt: true);
          await t.pumpAndSettle();
        }
        await shot('return');
        debugPrint(
          'RETURN $mode task=${task['title']} scroll=${scroll()} sub=${field(sub).controller!.text.length} focus=${focused(sub)}',
        );
        expect(
          t.widget<TaskInspector>(find.byType(TaskInspector)).task,
          same(task),
        );
        expect(scroll(), offset);
        final view = t.widget<TaskListPage>(find.byType(TaskListPage)).view!;
        expect(view.filter.name, 'important');
        expect(view.draft, 'Заказать тираж');
        expect(field(sub).controller!.text, 'Уточнить цвет');
        expect(focused(sub), isTrue);
        expect(field(sub).controller!.selection.extentOffset, 8);
        await t.pumpWidget(const SizedBox());
        await store.close();
        final reopened = await openVectorWorkspace(dir);
        try {
          final notes =
              reopened.document.data['projects'].single['notes'] as List;
          expect(notes, hasLength(801));
          expect(notes.last['folderId'], 'press');
          expect(notes.last['body'], 'Проверить оттиск бумаги');
          final book = reopened.recovery!;
          expect(book.offer(draftTarget(DraftKind.idea)), isNull);
          expect(
            book.offer(draftTarget(DraftKind.home))?.text,
            'Заказать тираж',
          );
          final target = draftTarget(
            DraftKind.subtask,
            id: task['id'],
            origin: 'home',
          );
          expect(book.offer(target)?.text, 'Уточнить цвет');
          expect(reopened.document.data['ideas'], isEmpty);
          await t.pumpWidget(
            RepaintBoundary(
              key: frame,
              child: MyApp(store: reopened, enableAutomaticUpdates: false),
            ),
          );
          await t.pumpAndSettle();
          await tap(key('workspace-tabs'));
          await tap(key('draft-routes'));
          await tap(find.text('Подзадача · ${task['title']}'));
          final tabs = reopened.localTabs[reopened.document.data['activeWs']];
          expect(tabs['tabs'], hasLength(3));
          expect(
            t.widget<TaskListPage>(find.byType(TaskListPage)).view!.filter.name,
            'important',
          );
          final recovery = key('recovery-subtask');
          await t.ensureVisible(recovery);
          await t.pumpAndSettle();
          expect(field(sub).controller!.text, isEmpty);
          await tap(
            find.descendant(of: recovery, matching: find.text('Восстановить')),
          );
          expect(field(sub).controller!.text, 'Уточнить цвет');
          expect(book.offer(target), isNull);
          expect(
            field(sub).controller!.selection,
            const TextSelection.collapsed(offset: 8),
          );
          expect(
            t.widget<TaskInspector>(find.byType(TaskInspector)).task['subs'],
            isEmpty,
          );
          await shot('restart');
        } finally {
          await t.pumpWidget(const SizedBox());
          await reopened.close();
        }
      } finally {
        await t.pumpWidget(const SizedBox());
        await store.close();
        await dir.delete(recursive: true);
      }
    });
  }
}
