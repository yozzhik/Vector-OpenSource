import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:vector/data/vector_document.dart';
import 'package:vector/features/notes/note_preview.dart';
import 'package:vector/features/notes/project_notes.dart';
import 'package:vector/features/projects/projects.dart';

void main() {
  testWidgets(
    'long reader bounds mounted blocks and restores the same document, offset and backlinks',
    (t) async {
      t.view.devicePixelRatio = 1;
      t.view.physicalSize = const Size(1440, 900);
      addTearDown(t.view.resetPhysicalSize);
      addTearDown(t.view.resetDevicePixelRatio);
      final project = createProject(
        title: 'Репортаж',
        color: '#f2a66c',
        stages: false,
      );
      final source = [
        '## Первая глава',
        'См. [[Маршрут|Перейти к записи]]',
        for (var i = 1; i < 190; i++) 'Фрагмент $i — Не пропускать при чтении.',
        '## Эпилог',
      ].join('\n\n');
      final notes = <JsonObject>[
        {'id': 'n', 'title': 'Черновик', 'body': source, 'labOrder': 0},
        {
          'id': 'way',
          'title': 'Маршрут',
          'body': 'Вернуться в [[Черновик|начало]]',
          'labOrder': 1,
        },
        for (var i = 2; i < 500; i++)
          {
            'id': 'n$i',
            'title': 'Беседа $i',
            'body': 'Интервью',
            'labOrder': i,
          },
      ];
      project['notes'] = notes;
      var current = notes.first;
      await t.pumpWidget(
        MaterialApp(
          theme: ThemeData.dark(),
          home: Scaffold(
            body: StatefulBuilder(
              builder: (context, update) => ProjectNotes(
                project: project,
                current: current,
                projects: [project],
                tasks: const [],
                select: (id) => update(
                  () => current = notes.firstWhere((n) => n['id'] == id),
                ),
                openNote: (_, _) => fail('wrong project'),
                openTarget: (_) => fail('wrong target'),
                commit: (change, rollback) async {
                  change();
                  update(() {});
                  return true;
                },
              ),
            ),
          ),
        ),
      );
      await t.pumpAndSettle();
      final blocks = find.byType(LabBlockView);
      final reader = find.byType(NotePreview);
      final scroll = find
          .descendant(of: reader, matching: find.byType(Scrollable))
          .first;
      ScrollPosition position() => t.state<ScrollableState>(scroll).position;
      // Work in the widget tree scales with the viewport, not with line count.
      void checkWindow() {
        expect(blocks, findsWidgets);
        expect(blocks.evaluate().length, lessThan(64));
      }

      checkWindow();
      expect(t.widget<LabBlockView>(blocks.first).index, 0);
      expect(find.text('Ссылки сюда'), findsNothing);
      await t.tap(find.text('Перейти к записи'));
      await t.pumpAndSettle();
      expect(current['id'], 'way');
      await t.tap(find.text('начало'));
      await t.pumpAndSettle();
      expect(current['id'], 'n');

      position().jumpTo(1550);
      await t.pumpAndSettle();
      checkWindow();
      final offset = position().pixels;
      expect(offset, 1550);
      final visible = t.getCenter(blocks.at(blocks.evaluate().length ~/ 2));
      await t.tapAt(visible);
      await t.pump(const Duration(milliseconds: 40));
      await t.tapAt(visible);
      await t.pumpAndSettle();
      final body = find.byKey(const ValueKey('note-body-input'));
      expect(t.widget<TextField>(body).controller!.text, source);
      final controller = t.widget<TextField>(body).controller!;
      // Undo a real edit, then preserve a selection through a resize.
      await t.pump(const Duration(milliseconds: 600));
      await t.enterText(body, '$source правка');
      await t.pump(const Duration(milliseconds: 700));
      await t.sendKeyDownEvent(LogicalKeyboardKey.controlLeft);
      await t.sendKeyEvent(LogicalKeyboardKey.keyZ);
      await t.sendKeyUpEvent(LogicalKeyboardKey.controlLeft);
      await t.pumpAndSettle();
      expect(controller.text, source);
      controller.selection = const TextSelection(
        baseOffset: 2,
        extentOffset: 7,
      );
      t.view.physicalSize = const Size(1200, 820);
      await t.pumpAndSettle();
      expect(
        controller.selection,
        const TextSelection(baseOffset: 2, extentOffset: 7),
      );
      await t.tap(find.text('Готово'));
      await t.pumpAndSettle();
      expect(position().pixels, closeTo(offset, .01));
      checkWindow();

      t.view.physicalSize = const Size(800, 650);
      await t.pumpAndSettle();
      await t.scrollUntilVisible(
        find.text('Ссылки сюда'),
        360,
        scrollable: scroll,
        maxScrolls: 100,
      );
      await t.pumpAndSettle();
      checkWindow();
      expect(t.widget<LabBlockView>(blocks.last).index, 191);
      expect(
        t.widget<LabBlockView>(blocks.last).block.spans.single.text,
        'Эпилог',
      );
      await t.tap(find.descendant(of: reader, matching: find.text('Маршрут')));
      await t.pumpAndSettle();
      expect(current['id'], 'way');
      await t.tap(find.text('начало'));
      await t.pumpAndSettle();
      expect(find.text('Ссылки сюда'), findsOneWidget);
      expect(notes.first['body'], source);
      await t.sendKeyDownEvent(LogicalKeyboardKey.controlLeft);
      await t.sendKeyEvent(LogicalKeyboardKey.keyF);
      await t.sendKeyUpEvent(LogicalKeyboardKey.controlLeft);
      await t.pumpAndSettle();
      final search = find.byKey(const ValueKey('lab-find'));
      await t.enterText(search, 'Беседа 499');
      await t.pumpAndSettle();
      await t.sendKeyEvent(LogicalKeyboardKey.enter);
      await t.pumpAndSettle();
      expect(current['id'], 'n499');
      await t.pumpWidget(const SizedBox());
    },
  );
}
