import 'package:vector/domain/note_markdown.dart';
import 'package:vector/data/note_history.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:vector/data/vector_document.dart';
import 'package:vector/features/notes/project_notes.dart';
import 'package:vector/features/notes/note_preview.dart';
import 'package:vector/features/projects/projects.dart';

void main() {
  Future<JsonObject> mount(
    WidgetTester tester,
    Size size,
    String body, {
    VoidCallback? onLink,
    bool fail = false,
  }) async {
    tester.view.physicalSize = size;
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    tester.testTextInput.register();
    tester.platformDispatcher.accessibilityFeaturesTestValue =
        const FakeAccessibilityFeatures(disableAnimations: true);
    addTearDown(tester.platformDispatcher.clearAccessibilityFeaturesTestValue);

    final project = createProject(
      title: 'Архитектура',
      color: '#9dccb8',
      stages: false,
    );
    project['id'] = 'studio';
    project['notes'] = <Map<String, dynamic>>[
      {
        'id': 'n1',
        'title': 'Черновик',
        'body': body,
        'updated': 1,
        'created': 1,
        'pinned': false,
        'folderId': null,
        'labOrder': 1000,
      },
    ];
    final tasks = <JsonObject>[];
    JsonObject? current = (project['notes'] as List).first as JsonObject;

    late StateSetter refresh;
    Future<bool> commit(VoidCallback change, VoidCallback rollback) async {
      change();
      if (fail) {
        rollback();
        return false;
      }
      refresh(() {});
      return true;
    }

    await tester.pumpWidget(
      MaterialApp(
        theme: ThemeData.dark(),
        home: Scaffold(
          backgroundColor: const Color(0xff0d0e0e),
          body: StatefulBuilder(
            builder: (context, setState) {
              refresh = setState;
              return ProjectNotes(
                project: project,
                current: current,
                projects: [project],
                tasks: tasks,
                openNote: (_, _) {},
                select: (id) => setState(() {
                  current = (project['notes'] as List)
                      .cast<JsonObject>()
                      .where((n) => n['id'] == id)
                      .firstOrNull;
                }),
                commit: commit,
                openTarget: (_) {
                  onLink?.call();
                },
              );
            },
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();

    await tester.tap(find.text('Редактировать'));
    await tester.pumpAndSettle();
    return current!;
  }

  final plain = find.byKey(const ValueKey('note-body-input'));
  final live = find.text('Live Preview');
  Finder block(int i) => find.byKey(ValueKey('lab-live-block-$i'));
  Finder source(int i) => find.byKey(ValueKey('lab-live-source-$i'));
  final rows = find.byWidgetPredicate(
    (w) =>
        w is GestureDetector &&
        w.key is ValueKey<String> &&
        (w.key as ValueKey<String>).value.startsWith('lab-live-block-'),
    skipOffstage: false,
  );
  ScrollPosition scroller(WidgetTester t, Finder child) =>
      Scrollable.of(t.element(child)).position;
  Future<void> outline(WidgetTester t, {bool key = false}) async {
    if (key) {
      await t.sendKeyDownEvent(LogicalKeyboardKey.controlLeft);
      await t.sendKeyDownEvent(LogicalKeyboardKey.shiftLeft);
      await t.sendKeyEvent(LogicalKeyboardKey.keyO);
      await t.sendKeyUpEvent(LogicalKeyboardKey.shiftLeft);
      await t.sendKeyUpEvent(LogicalKeyboardKey.controlLeft);
    } else {
      await t.tap(find.byTooltip('Оглавление · Ctrl+Shift+O'));
    }
    await t.pumpAndSettle();
    expect(find.text('Оглавление'), findsOneWidget);
  }

  Future<void> select(
    WidgetTester t,
    String query, {
    bool second = false,
  }) async {
    await t.enterText(find.byKey(const ValueKey('outline-query')), query);
    await t.pump();
    if (second) await t.sendKeyEvent(LogicalKeyboardKey.arrowDown);
    await t.testTextInput.receiveAction(TextInputAction.done);
    await t.pumpAndSettle();
  }

  test('outline uses actual lines, fenced examples, inline labels and UTF16', () {
    const text =
        '🚋\r\n# **Город**\r\n~~~md\r\n## Пример\r\n~~~\r\n  ## [[note:p:n|Берег]]\r\n```\n# не раздел\n```\n# Город\n###### Дубль\n####### нет';
    final rows = noteOutline(text);
    expect(rows.map((h) => h.line), [1, 5, 9, 10]);
    expect(rows.map((h) => h.title), ['Город', 'Берег', 'Город', 'Дубль']);
    expect(rows[1].parent, 'Город');
    expect(rows[1].offset, text.indexOf('  ##'));
    expect(rows.last.level, 6);
    expect(noteOutline('Только текст'), isEmpty);
  });

  testWidgets(
    'short note and failed autosave keep the draft, selection and history',
    (t) async {
      final note = await mount(
        t,
        const Size(800, 650),
        'Короткая запись',
        fail: true,
      );
      await outline(t);
      expect(find.textContaining('нет заголовков'), findsOneWidget);
      await t.sendKeyEvent(LogicalKeyboardKey.escape);
      await t.pumpAndSettle();
      const text = 'Черновик [[note:p:n|Ссылка]]\n## Проверка';
      await t.enterText(plain, text);
      final ctrl = t.widget<TextField>(plain).controller!;
      const range = TextSelection(baseOffset: 2, extentOffset: 7);
      ctrl.selection = range;
      await outline(t, key: true);
      await t.pump(const Duration(seconds: 2));
      await select(t, 'проверка');
      expect(ctrl.selection, range);
      expect(ctrl.text, text);
      expect(note['body'], 'Короткая запись');
      expect(NoteHistory.entries(note), isEmpty);
      expect(find.text('Ошибка сохранения'), findsOneWidget);
      await t.pumpWidget(const SizedBox());
    },
  );

  testWidgets('access revoked while choosing cannot move the caret', (t) async {
    await mount(t, const Size(800, 650), 'Первый\n## Скрытый');
    final ctrl = t.widget<TextField>(plain).controller!;
    final old = ctrl.selection;
    await outline(t);
    t.widget<ProjectNotes>(find.byType(ProjectNotes)).project['members'] = [
      'other',
    ];
    await select(t, 'Скрытый');
    expect(ctrl.selection, old);
    expect(find.textContaining('доступ изменились'), findsOneWidget);
    await t.pumpAndSettle();
  });

  final big = List.generate(
    1200,
    (i) => switch (i) {
      0 => '# Начало',
      1 => '## Дубль',
      898 => '# Финал',
      900 => '## Дубль',
      1199 => '# Титры',
      _ => 'Строка $i. Шум трамвая и пауза перед следующей репликой ведущего.',
    },
  ).join('\n');
  test('outline benchmark does not depend on the document collection', () {
    final sw = Stopwatch()..start();
    final samples = <int>[];
    for (var i = 0; i < 31; i++) {
      sw.reset();
      final rows = noteOutline(big);
      samples.add(sw.elapsedMicroseconds);
      expect(rows[3].line, 900);
    }
    final first = samples.removeAt(0);
    samples.sort();
    debugPrint(
      'Outline us chars=${big.length} first=$first p50=${samples[14]} p95=${samples[28]} max=${samples.last}',
    );
  });

  for (final size in [const Size(800, 650), const Size(1440, 900)]) {
    testWidgets(
      'outline jumps to second duplicate in reader, source and live $size',
      (t) async {
        final note = await mount(t, size, big);
        await t.tap(find.text('Готово'));
        await t.pumpAndSettle();
        await outline(t, key: true);
        await select(t, 'дубль', second: true);
        final destination = find.byWidgetPredicate(
          (w) => w is LabBlockView && w.block.line == 900,
        );
        expect(destination.hitTestable(), findsOneWidget);
        final reader = scroller(t, destination);
        reader.pointerScroll(-120);
        await t.pumpAndSettle();
        expect(reader.pixels, lessThan(0));
        reader.jumpTo(0);
        await t.pumpAndSettle();
        await t.tap(find.text('Редактировать'));
        await t.pumpAndSettle();
        final controller = t.widget<TextField>(plain).controller!;
        expect(controller.selection.extentOffset, big.lastIndexOf('## Дубль'));
        final p = scroller(t, plain);
        expect(p.pixels, greaterThan(p.maxScrollExtent * .55));
        final saved = p.pixels;
        await outline(t);
        await t.enterText(
          find.byKey(const ValueKey('outline-query')),
          'другой раздел',
        );
        await t.pump();
        expect(find.text('Раздел не найден'), findsOneWidget);
        await t.sendKeyEvent(LogicalKeyboardKey.escape);
        await t.pumpAndSettle();
        expect(p.pixels, closeTo(saved, 1));
        await outline(t);
        await select(t, 'Начало');
        expect(p.pixels, lessThan(160));
        await outline(t, key: true);
        await select(t, 'Дубль', second: true);
        expect(p.pixels, closeTo(saved, 2));
        await t.tap(live);
        await t.pumpAndSettle();
        await outline(t);
        await select(t, 'Титры');
        expect(block(1199).hitTestable(), findsOneWidget);
        await outline(t);
        await select(t, 'Дубль', second: true);
        expect(block(900).hitTestable(), findsOneWidget);
        expect(note['body'], big);
        expect(note['id'], 'n1');
        expect(NoteHistory.entries(note), isEmpty);
      },
    );
  }

  final lines = List.generate(1200, (i) => 'Строка $i');
  for (final size in [const Size(800, 650), const Size(1440, 900)]) {
    testWidgets('Live viewport at beginning, middle and end $size', (t) async {
      await mount(t, size, lines.join('\n'));
      for (final part in [0.0, 0.5, 1.0]) {
        final p = scroller(t, plain);
        final target = p.maxScrollExtent * part;
        p.jumpTo(target);
        await t.pumpAndSettle();
        await t.tap(live);
        await t.pumpAndSettle();
        expect(rows.evaluate().length, inInclusiveRange(4, 90));
        if (part == 0) {
          expect(block(0).hitTestable(), findsOneWidget);
        } else if (part == 1) {
          expect(block(lines.length - 1).hitTestable(), findsOneWidget);
          final p = scroller(t, block(lines.length - 1));
          p.pointerScroll(p.axisDirection == AxisDirection.up ? 650 : -650);
          await t.pumpAndSettle();
          expect(block(1165).hitTestable(), findsOneWidget);
          expect(p.pixels.abs(), closeTo(650, 1));
        } else {
          expect(block(600), findsOneWidget);
          expect(block(0), findsNothing);
          final mid = scroller(t, block(600));
          mid.pointerScroll(-650);
          await t.pumpAndSettle();
          await t.tap(block(570));
          await t.pumpAndSettle();
          expect(source(570).hitTestable(), findsOneWidget);
          await t.sendKeyEvent(LogicalKeyboardKey.escape);
          await t.pumpAndSettle();
          mid.jumpTo(0);
          await t.pumpAndSettle();
        }
        await t.tap(live);
        await t.pumpAndSettle();
        expect(t.widget<TextField>(plain).controller!.text, lines.join('\n'));
        if (part == 1) {
          expect(scroller(t, plain).extentAfter, closeTo(650, 8));
        } else {
          expect(scroller(t, plain).pixels, closeTo(target, 1));
        }
      }
      expect(t.takeException(), isNull);
    });
  }

  testWidgets(
    'Keep focused draft beyond cache, undo, paste, Esc, save full text',
    (t) async {
      final initial = lines.join('\n');
      final n = await mount(t, const Size(800, 650), initial);
      scroller(t, plain).jumpTo(0);
      await t.pumpAndSettle();
      await t.tap(live);
      await t.pumpAndSettle();
      await t.tap(block(1));
      await t.pumpAndSettle();
      final field = source(1);
      final editor = t.widget<TextField>(field);
      expect(editor.focusNode!.hasFocus, isTrue);
      await t.pump(const Duration(milliseconds: 600));
      await t.enterText(field, 'Новый текст');
      await t.pump(const Duration(milliseconds: 650));
      await t.sendKeyDownEvent(LogicalKeyboardKey.controlLeft);
      await t.sendKeyEvent(LogicalKeyboardKey.keyZ);
      await t.sendKeyUpEvent(LogicalKeyboardKey.controlLeft);
      await t.pumpAndSettle();
      expect(editor.controller!.text, lines[1]);
      const text = '**Первый**\n- Вторая\n[[Маршрут]]';
      await t.enterText(field, text);
      await t.pumpAndSettle();
      editor.controller!.selection = const TextSelection(
        baseOffset: 2,
        extentOffset: 8,
      );
      await t.pumpAndSettle();
      final p = scroller(t, field);
      p.pointerScroll(2600);
      await t.pumpAndSettle();
      expect(editor.focusNode!.hasFocus, isTrue);
      p.jumpTo(0);
      await t.pumpAndSettle();
      expect(
        editor.controller!.selection.textInside(editor.controller!.text),
        'Первый',
      );
      await t.sendKeyEvent(LogicalKeyboardKey.escape);
      await t.pumpAndSettle();
      expect(field, findsNothing);
      expect(block(3), findsOneWidget);
      expect(find.text(lines[2], findRichText: true), findsOneWidget);
      await t.tap(find.text('Готово'));
      await t.pumpAndSettle();
      expect(n['body'], initial.replaceFirst(lines[1], text));
      expect(t.takeException(), isNull);
    },
  );

  testWidgets('Links and selection survive preview around long Russian lines', (
    t,
  ) async {
    var opened = 0;
    final text =
        'Запись [[project:studio|Открыть студию]]\n## Глава\n${'Очень длинная строка. ' * 3250}\nКонец';
    final n = await mount(
      t,
      const Size(800, 650),
      text,
      onLink: () => opened++,
    );
    final editor = t.widget<TextField>(plain).controller!;
    editor.selection = const TextSelection(baseOffset: 0, extentOffset: 6);
    await t.pumpAndSettle();
    scroller(t, plain).jumpTo(0);
    await t.pumpAndSettle();
    await t.tap(live);
    await t.pumpAndSettle();
    await t.tap(find.text('Открыть студию'));
    await t.pumpAndSettle();
    expect(opened, 1);
    expect(source(0), findsNothing);
    await t.tap(live);
    await t.pumpAndSettle();
    expect(editor.selection.textInside(editor.text), 'Запись');
    final p = scroller(t, plain);
    p.jumpTo(p.maxScrollExtent);
    await t.pumpAndSettle();
    await t.tap(live);
    await t.pumpAndSettle();
    expect(block(3).hitTestable(), findsOneWidget);
    expect(n['body'], text);
    expect(t.takeException(), isNull);
  });

  testWidgets(
    'Editing upward from the end preserves the multiline tail and title',
    (t) async {
      final initial = lines.join('\n');
      final n = await mount(t, const Size(1440, 900), initial);
      final p = scroller(t, plain);
      p.jumpTo(p.maxScrollExtent);
      await t.pumpAndSettle();
      await t.tap(live);
      await t.pumpAndSettle();
      await t.tap(block(1198));
      await t.pumpAndSettle();
      final nearEnd = source(1198);
      expect(nearEnd.hitTestable(), findsOneWidget);
      await t.enterText(nearEnd, 'План\nПроба');
      await t.pumpAndSettle();
      await t.enterText(nearEnd, 'План\n## Запись\nКонец');
      await t.pumpAndSettle();
      await t.sendKeyEvent(LogicalKeyboardKey.escape);
      await t.pumpAndSettle();
      expect(block(1201).hitTestable(), findsOneWidget);
      expect(find.text('Строка 1199', findRichText: true), findsOneWidget);
      await t.tap(find.text('Готово'));
      await t.pumpAndSettle();
      expect(
        n['body'],
        initial.replaceFirst('Строка 1198', 'План\n## Запись\nКонец'),
      );
      expect(n['title'], 'Черновик');
    },
  );
  final split = find.text('Два окна');
  final previews = find.byType(LabBlockView, skipOffstage: false);
  Future<void> toggle(WidgetTester t) async {
    await t.tap(split);
    await t.pumpAndSettle();
    await t.pump(const Duration(milliseconds: 240));
    await t.pumpAndSettle();
  }

  for (final size in [const Size(800, 650), const Size(1440, 900)]) {
    testWidgets(
      'Split constructs neighbours, follows the source and keeps the editor $size',
      (t) async {
        final initial = lines.join('\n');
        final note = await mount(t, size, initial);
        final scroll = scroller(t, plain);
        final input = t.widget<TextField>(plain);
        final state = t.state<EditableTextState>(
          find.descendant(of: plain, matching: find.byType(EditableText)),
        );
        final controller = input.controller!;
        for (final part in [0.0, 0.5, 1.0]) {
          scroll.jumpTo(scroll.maxScrollExtent * part);
          await t.pumpAndSettle();
          final before = scroll.pixels;
          final selection = controller.selection;
          await toggle(t);
          expect(previews.evaluate().length, inInclusiveRange(3, 105));
          final visible = t
              .widgetList<LabBlockView>(previews)
              .map((w) => w.block.line);
          expect(
            visible,
            contains(
              part == 0
                  ? 0
                  : part == 1
                  ? 1199
                  : 600,
            ),
          );
          expect(t.widget<TextField>(plain).controller, same(controller));
          expect(state.mounted, isTrue);
          expect(controller.selection, selection);
          expect(input.focusNode!.hasFocus, isTrue);
          // A stacked preview changes the viewport height. At the end,
          // the preserved anchor is the last line, not the old pixel offset.
          expect(
            scroll.pixels,
            closeTo(part == 1 ? scroll.maxScrollExtent : before, 2),
          );
          if (part == 0) {
            scroll.jumpTo(scroll.maxScrollExtent);
            await t.pumpAndSettle();
            await t.pump(const Duration(milliseconds: 100));
            await t.pumpAndSettle();
            expect(
              t.widgetList<LabBlockView>(previews).map((w) => w.block.line),
              contains(1199),
            );
            scroll.jumpTo(0);
            await t.pumpAndSettle();
          }
          await toggle(t);
          expect(state.mounted, isTrue);
          expect(scroll.pixels, closeTo(before, 2));
          expect(previews, findsNothing);
        }
        expect(note['body'], initial);
      },
    );
  }

  testWidgets(
    'Split respects composition, paste, undo/redo and autosave on one wrapped line',
    (t) async {
      final initial =
          'Начало ${'Русская строка и код var x = 1; ' * 350} конец';
      final note = await mount(t, const Size(800, 650), initial);
      final input = t.widget<TextField>(plain);
      final controller = input.controller!;
      const range = TextRange(start: 7, end: 9);
      final composing = TextEditingValue(
        text: initial.replaceRange(7, 7, 'ёя'),
        selection: const TextSelection.collapsed(offset: 9),
        composing: range,
      );
      t.testTextInput.updateEditingValue(composing);
      await t.pump();
      await toggle(t);
      expect(controller.value, composing);
      expect(input.focusNode!.hasFocus, isTrue);
      t.testTextInput.updateEditingValue(
        composing.copyWith(composing: TextRange.empty),
      );
      await t.pump(const Duration(milliseconds: 650));
      final next = composing.text.replaceRange(9, 9, ' вставлено ');
      t.testTextInput.updateEditingValue(
        TextEditingValue(
          text: next,
          selection: const TextSelection.collapsed(offset: 20),
        ),
      );
      await t.pump(const Duration(milliseconds: 650));
      await t.pumpAndSettle();
      expect(t.widget<LabBlockView>(previews).block.spans.first.text, next);
      await toggle(t);
      Future<void> undo({bool redo = false}) async {
        await t.sendKeyDownEvent(LogicalKeyboardKey.controlLeft);
        if (redo) await t.sendKeyDownEvent(LogicalKeyboardKey.shiftLeft);
        await t.sendKeyEvent(LogicalKeyboardKey.keyZ);
        if (redo) await t.sendKeyUpEvent(LogicalKeyboardKey.shiftLeft);
        await t.sendKeyUpEvent(LogicalKeyboardKey.controlLeft);
        await t.pumpAndSettle();
      }

      await undo();
      expect(controller.text == composing.text, isTrue);
      await toggle(t);
      await undo(redo: true);
      expect(controller.text == next, isTrue);
      await t.pump(const Duration(milliseconds: 1150));
      await t.pumpAndSettle();
      expect(note['body'] == next, isTrue);
      expect(
        t.widget<LabBlockView>(previews).block.spans.first.text == next,
        isTrue,
      );
    },
  );
  testWidgets(
    'Split retains selection and follows a link from the latest draft',
    (t) async {
      int opened = 0;
      final n = await mount(
        t,
        const Size(1440, 900),
        lines.join('\n'),
        onLink: () => opened++,
      );
      final input = t.widget<TextField>(plain);
      final ctrl = input.controller!;
      const link = 'Новая [[project:studio|Открыть студию]]';
      await toggle(t);
      await t.enterText(plain, link);
      await t.pump(const Duration(milliseconds: 200));
      await t.pumpAndSettle();
      expect(find.text('Открыть студию').hitTestable(), findsOneWidget);
      expect(scroller(t, previews).axisDirection, AxisDirection.down);
      ctrl.selection = const TextSelection(baseOffset: 0, extentOffset: 5);
      await toggle(t);
      expect(ctrl.selection.textInside(ctrl.text), 'Новая');
      await toggle(t);
      expect(ctrl.selection.textInside(ctrl.text), 'Новая');
      await t.tap(find.text('Открыть студию'));
      await t.pumpAndSettle();
      expect(opened, 1);
      expect(n['body'], link);
    },
  );

  testWidgets('Split preserves the wrapped text under the viewport centre', (
    t,
  ) async {
    final initial = List.generate(
      1200,
      (i) => 'Длинный фрагмент №$i для проверки переноса слов.',
    ).join(' ');
    await mount(t, const Size(1440, 900), initial);
    final p = scroller(t, plain);
    p.jumpTo(p.maxScrollExtent * 0.52);
    await t.pumpAndSettle();
    final state = t.state<EditableTextState>(
      find.descendant(of: plain, matching: find.byType(EditableText)),
    );
    int middle() {
      final box =
          p.context.notificationContext!.findRenderObject()! as RenderBox;
      return state.renderEditable
          .getPositionForPoint(box.localToGlobal(box.size.center(Offset.zero)))
          .offset;
    }

    final before = middle();
    await toggle(t);
    expect(middle(), closeTo(before, 90));
    await toggle(t);
    expect(middle(), closeTo(before, 90));
    expect(state.widget.controller.text == initial, isTrue);
  });
}
