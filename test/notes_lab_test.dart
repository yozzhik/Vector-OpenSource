import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:vector/data/vector_document.dart';
import 'package:vector/features/notes/project_notes.dart';
import 'package:vector/features/projects/projects.dart';

void main() {
  testWidgets('autosave, save failure and Ctrl+Enter keep the draft', (
    tester,
  ) async {
    tester.view.physicalSize = const Size(1280, 800);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    tester.testTextInput.register();

    final project = createProject(
      title: 'Архитектура',
      color: '#9dccb8',
      stages: false,
    );
    project['notes'] = <Map<String, dynamic>>[
      {
        'id': 'n1',
        'title': 'Черновик',
        'body': '# Спецификация платы',
        'updated': 1,
        'created': 1,
        'pinned': false,
        'folderId': null,
        'labOrder': 1000,
      },
    ];
    final tasks = <JsonObject>[];
    var failSave = false;
    var flushes = 0;
    JsonObject? current = (project['notes'] as List).first as JsonObject;

    late StateSetter refresh;
    Future<bool> commit(VoidCallback change, VoidCallback rollback) async {
      change();
      if (failSave) {
        rollback();
        refresh(() {});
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
                openTarget: (_) {},
                registerFlush: (_, fn) {
                  if (fn != null) flushes++;
                },
              );
            },
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();

    // Autosave: title and body are saved after the one second debounce.
    await tester.tap(find.text('Редактировать'));
    await tester.pumpAndSettle();
    expect(find.byKey(const ValueKey('note-body-input')), findsOneWidget);
    await tester.enterText(
      find.byKey(const ValueKey('note-body-input')),
      '# Автосохранение',
    );
    await tester.pump();
    expect(find.text('Сохранение…'), findsOneWidget);
    await tester.pump(const Duration(milliseconds: 1100));
    await tester.pumpAndSettle();
    expect(find.text('Сохранено'), findsOneWidget);
    expect(current!['body'], '# Автосохранение');

    // Empty title becomes «Без названия» in the document, not in the field.
    final titleField = find.byKey(const ValueKey('note-title-input'));
    await tester.enterText(titleField, '   ');
    await tester.pump(const Duration(milliseconds: 1100));
    await tester.pumpAndSettle();
    expect(current!['title'], 'Без названия');
    expect(tester.widget<TextField>(titleField).controller!.text, '   ');

    // Save failure keeps the editor open with the draft and reports an error.
    failSave = true;
    await tester.enterText(
      find.byKey(const ValueKey('note-body-input')),
      'Черновик при ошибке',
    );
    await tester.tap(find.text('Готово'));
    await tester.pumpAndSettle();
    expect(find.text('Ошибка сохранения'), findsOneWidget);
    expect(find.byKey(const ValueKey('note-body-input')), findsOneWidget);
    expect(
      tester
          .widget<TextField>(find.byKey(const ValueKey('note-body-input')))
          .controller!
          .text,
      'Черновик при ошибке',
    );
    expect(current!['body'], '# Автосохранение');

    // Retry with Ctrl+Enter after storage recovers.
    failSave = false;
    await tester.tap(find.byKey(const ValueKey('note-body-input')));
    await tester.sendKeyDownEvent(LogicalKeyboardKey.controlLeft);
    await tester.sendKeyEvent(LogicalKeyboardKey.enter);
    await tester.sendKeyUpEvent(LogicalKeyboardKey.controlLeft);
    await tester.pumpAndSettle();
    expect(find.byKey(const ValueKey('note-body-input')), findsNothing);
    expect(current!['body'], 'Черновик при ошибке');
    expect(current!['title'], 'Без названия');
    expect(flushes, greaterThan(0));

    await tester.pumpWidget(const SizedBox());
  });

  testWidgets('Live Preview edits blocks, suggestions insert links', (
    tester,
  ) async {
    tester.view.physicalSize = const Size(1280, 800);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    tester.testTextInput.register();

    final project = createProject(
      title: 'Архитектура',
      color: '#9dccb8',
      stages: false,
    );
    project['notes'] = <Map<String, dynamic>>[
      {
        'id': 'n1',
        'title': 'Черновик',
        'body': '## План\n- пункт',
        'updated': 1,
        'created': 1,
        'pinned': false,
        'folderId': null,
        'labOrder': 1000,
      },
    ];
    JsonObject? current = (project['notes'] as List).first as JsonObject;
    late StateSetter refresh;
    Future<bool> commit(VoidCallback change, VoidCallback rollback) async {
      change();
      refresh(() {});
      return true;
    }

    await tester.pumpWidget(
      MaterialApp(
        theme: ThemeData.dark(),
        home: Scaffold(
          body: StatefulBuilder(
            builder: (context, setState) {
              refresh = setState;
              return ProjectNotes(
                project: project,
                current: current,
                projects: [project],
                tasks: const [],
                openNote: (_, _) {},
                select: (id) => setState(() {
                  current = (project['notes'] as List)
                      .cast<JsonObject>()
                      .where((n) => n['id'] == id)
                      .firstOrNull;
                }),
                commit: commit,
                openTarget: (_) {},
              );
            },
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();
    await tester.tap(find.text('Редактировать'));
    await tester.pumpAndSettle();

    // Live Preview: only the clicked block exposes Markdown source.
    await tester.tap(find.text('Live Preview'));
    await tester.pumpAndSettle();
    expect(find.byKey(const ValueKey('note-body-input')), findsNothing);
    expect(find.text('План'), findsOneWidget);
    expect(find.text('пункт'), findsOneWidget);
    await tester.tap(find.byKey(const ValueKey('lab-live-block-0')));
    await tester.pumpAndSettle();
    final source = find.byKey(const ValueKey('lab-live-source-0'));
    expect(source, findsOneWidget);
    await tester.enterText(source, '## Новый план');
    await tester.pump();
    await tester.tap(find.byKey(const ValueKey('note-title-input')));
    await tester.pump(const Duration(milliseconds: 1100));
    await tester.pumpAndSettle();
    expect(current!['body'], '## Новый план\n- пункт');

    // Two panes preview follows edits.
    await tester.tap(find.text('Два окна'));
    await tester.pumpAndSettle();
    expect(find.text('Новый план'), findsWidgets);
    final bodyField = find.byKey(const ValueKey('note-body-input'));
    expect(bodyField, findsOneWidget);

    // Link suggestions after [[.
    await tester.enterText(bodyField, 'См. [[');
    await tester.pump(const Duration(milliseconds: 160));
    await tester.pumpAndSettle();
    expect(find.text('Заметка · Черновик'), findsOneWidget);
    await tester.tap(find.text('Заметка · Черновик'));
    await tester.pumpAndSettle();
    expect(
      tester.widget<TextField>(bodyField).controller!.text,
      'См. [[note:${project['id']}:n1|Черновик]]',
    );

    // Formatting buttons wrap the selected text.
    await tester.enterText(bodyField, 'важно');
    await tester.pump();
    final controller = tester.widget<TextField>(bodyField).controller!;
    controller.selection = const TextSelection(baseOffset: 0, extentOffset: 5);
    await tester.tap(find.text('B'));
    await tester.pumpAndSettle();
    expect(controller.text, '**важно**');

    // Close flushes the draft and returns to the note view.
    await tester.tap(find.text('Закрыть'));
    await tester.pumpAndSettle();
    expect(current!['body'], '**важно**');
    expect(find.byKey(const ValueKey('note-body-input')), findsNothing);
    await tester.pumpWidget(const SizedBox());
  });

  testWidgets('Unresolved links create notes and embedded images render', (
    tester,
  ) async {
    tester.view.physicalSize = const Size(1280, 800);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);

    final project = createProject(
      title: 'Архитектура',
      color: '#9dccb8',
      stages: false,
    );
    project['notes'] = <Map<String, dynamic>>[
      {
        'id': 'n1',
        'title': 'Черновик',
        'body': '[[Будущее]]\n![[dot.png]]',
        'updated': 1,
        'created': 1,
        'pinned': false,
        'folderId': null,
        'labOrder': 1000,
      },
    ];
    project['attachments'] = <Map<String, dynamic>>[
      {
        'id': 'a1',
        'name': 'dot.png',
        'type': 'image/png',
        'size': 68,
        'data': 'data:image/png;base64,iVBORw0KGgoAAAANSUhEUgAAAAEAAAABCAQAAAC1HAwCAAAAC0lEQVR42mNkYAAAAAYAAjCB0C8AAAAASUVORK5CYII=',
        'ownerId': 'me',
      },
    ];
    JsonObject? current = (project['notes'] as List).first as JsonObject;
    late StateSetter refresh;
    Future<bool> commit(VoidCallback change, VoidCallback rollback) async {
      change();
      refresh(() {});
      return true;
    }

    await tester.pumpWidget(
      MaterialApp(
        theme: ThemeData.dark(),
        home: Scaffold(
          body: StatefulBuilder(
            builder: (context, setState) {
              refresh = setState;
              return ProjectNotes(
                project: project,
                current: current,
                projects: [project],
                tasks: const [],
                openNote: (_, _) {},
                select: (id) => setState(() {
                  current = (project['notes'] as List)
                      .cast<JsonObject>()
                      .where((n) => n['id'] == id)
                      .firstOrNull;
                }),
                commit: commit,
                openTarget: (_) {},
              );
            },
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();
    expect(find.byType(Image), findsOneWidget);
    await tester.tap(find.text('Будущее'));
    await tester.pumpAndSettle();
    expect(find.text('«Будущее» ещё не существует'), findsOneWidget);
    await tester.tap(find.text('Создать заметку в проекте'));
    await tester.pumpAndSettle();
    expect(project['notes'], hasLength(2));
    expect((project['notes'] as List).last['title'], 'Будущее');
    // The link resolves now and opens the created note.
    await tester.tap(find.text('Будущее').first);
    await tester.pumpAndSettle();
    expect(current!['title'], 'Будущее');
    await tester.pumpWidget(const SizedBox());
  });
}
