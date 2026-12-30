import 'package:flutter/gestures.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:vector/data/vector_document.dart';
import 'package:vector/features/notes/project_notes.dart';
import 'package:vector/features/projects/projects.dart';

void main() {
  Future<
    ({
      JsonObject project,
      JsonObject? current,
      void Function(JsonObject?) setCurrent,
    })
  >
  pumpLab(WidgetTester tester, {required Map<String, dynamic> extra}) async {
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
        'body': '# Спецификация платы\n![[dot.png]]',
        'updated': 1,
        'created': 1,
        'pinned': false,
        'folderId': null,
        'labOrder': 1000,
      },
      {
        'id': 'n2',
        'title': 'Замеры',
        'body': '',
        'updated': 2,
        'created': 2,
        'pinned': false,
        'folderId': null,
        'labOrder': 3000,
      },
    ];
    project['labFolders'] = <Map<String, dynamic>>[
      {
        'id': 'f1',
        'name': 'Исследования',
        'parentId': null,
        'sort': 'manual',
        'labOrder': 2000,
        'created': 2,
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
        'labOrder': 4000,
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
    return (
      project: project,
      current: current,
      setCurrent: (n) => refresh(() => current = n),
    );
  }

  testWidgets('Tree creates and renames folders, supports drag and undo', (
    tester,
  ) async {
    final lab = await pumpLab(tester, extra: const {});
    final project = lab.project;

    // New folder is created inline from the header action.
    await tester.tap(find.byTooltip('Новая папка'));
    await tester.pumpAndSettle();
    final inline = find.byKey(const ValueKey('lab-inline-rename'));
    expect(inline, findsOneWidget);
    await tester.enterText(inline, 'Отчёты');
    await tester.testTextInput.receiveAction(TextInputAction.done);
    await tester.pumpAndSettle();
    expect(
      (project['labFolders'] as List).map((f) => f['name']),
      containsAll(['Исследования', 'Отчёты']),
    );

    // Double click renames the folder in place.
    await tester.tap(find.text('Отчёты'));
    await tester.pump();
    await tester.tap(find.text('Отчёты'));
    await tester.pumpAndSettle();
    expect(find.byKey(const ValueKey('lab-inline-rename')), findsOneWidget);
    await tester.enterText(
      find.byKey(const ValueKey('lab-inline-rename')),
      'Лаборатория',
    );
    await tester.testTextInput.receiveAction(TextInputAction.done);
    await tester.pumpAndSettle();
    expect(
      (project['labFolders'] as List).map((f) => f['name']),
      contains('Лаборатория'),
    );

    // Drag «Замеры» into the folder.
    final noteRow = find.text('Замеры').first;
    final folderRow = find.text('Лаборатория');
    final drag = await tester.startGesture(
      tester.getCenter(noteRow),
      kind: PointerDeviceKind.mouse,
    );
    await drag.moveBy(const Offset(12, 0));
    await tester.pump();
    await drag.moveTo(tester.getCenter(folderRow));
    await tester.pump();
    await drag.up();
    await tester.pumpAndSettle();
    final notes = (project['notes'] as List).cast<JsonObject>();
    final n2 = notes.firstWhere((n) => n['id'] == 'n2');
    final folderId = (project['labFolders'] as List).firstWhere(
      (f) => f['name'] == 'Лаборатория',
    )['id'];
    expect(n2['folderId'], folderId);

    // Drag it back before «Черновик»: manual order and parent change.
    final drag2 = await tester.startGesture(
      tester.getCenter(find.text('Замеры').first),
      kind: PointerDeviceKind.mouse,
    );
    await drag2.moveBy(const Offset(12, 0));
    await tester.pump();
    await drag2.moveTo(
      tester.getCenter(find.text('Черновик').first) + const Offset(0, -10),
    );
    await tester.pump();
    await drag2.up();
    await tester.pumpAndSettle();
    final n1 = notes.firstWhere((n) => n['id'] == 'n1');
    expect(n2['folderId'], isNull);
    expect((n2['labOrder'] as num) < (n1['labOrder'] as num), isTrue);

    // Sorting by name persists on the folder.
    final folderMenu = await tester.startGesture(
      tester.getCenter(find.text('Лаборатория')),
      kind: PointerDeviceKind.mouse,
      buttons: kSecondaryMouseButton,
    );
    await folderMenu.up();
    await tester.pumpAndSettle();
    await tester.tap(find.text('Сортировка'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('По алфавиту'));
    await tester.pumpAndSettle();
    expect(
      (project['labFolders'] as List).firstWhere(
        (f) => f['name'] == 'Лаборатория',
      )['sort'],
      'name',
    );

    // Delete a folder via context menu and restore it with undo.
    final folderText = find.text('Лаборатория');
    final rightClick = await tester.startGesture(
      tester.getCenter(folderText),
      kind: PointerDeviceKind.mouse,
      buttons: kSecondaryMouseButton,
    );
    await rightClick.up();
    await tester.pumpAndSettle();
    await tester.tap(find.text('Удалить'));
    await tester.pumpAndSettle();
    expect(project['labFolders'], hasLength(1));
    expect(find.text('Отменить'), findsOneWidget);
    await tester.tap(find.text('Отменить'));
    await tester.pumpAndSettle();
    expect(project['labFolders'], hasLength(2));

    // Header menu deletes the current note and undo restores it.
    await tester.tap(find.byTooltip('Ещё'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Удалить заметку'));
    await tester.pumpAndSettle();
    expect(notes, hasLength(1));
    await tester.tap(find.text('Отменить'));
    await tester.pumpAndSettle();
    expect(
      (project['notes'] as List).where((n) => n['id'] == 'n1'),
      hasLength(1),
    );
    await tester.pumpWidget(const SizedBox());
  });

  testWidgets('Files catalog filters, previews images and undoes removal', (
    tester,
  ) async {
    final lab = await pumpLab(tester, extra: const {});
    final project = lab.project;
    await tester.tap(find.text('Файлы'));
    await tester.pumpAndSettle();
    expect(find.text('Файлы проекта · 1'), findsOneWidget);
    expect(find.text('dot.png'), findsOneWidget);

    // The note references the image, so the linked filter keeps it.
    await tester.tap(find.text('Вложения заметок'));
    await tester.pumpAndSettle();
    expect(find.text('dot.png'), findsOneWidget);
    await tester.tap(find.text('Избранное'));
    await tester.pumpAndSettle();
    expect(find.text('Нет файлов в этом представлении'), findsOneWidget);
    await tester.tap(find.text('Все'));
    await tester.pumpAndSettle();

    // Starred filter uses the persisted star flag.
    await tester.tap(find.byTooltip('Избранное'));
    await tester.pumpAndSettle();
    expect(project['attachments'][0]['starred'], true);

    // Image thumbnail opens the preview dialog.
    final image = find.byType(Image);
    expect(image, findsOneWidget);
    await tester.tap(image);
    await tester.pumpAndSettle();
    expect(find.byType(Dialog), findsOneWidget);
    await tester.tap(find.byTooltip('Закрыть'));
    await tester.pumpAndSettle();

    // Tree view shows the folder branch.
    await tester.tap(find.text('Дерево'));
    await tester.pumpAndSettle();
    expect(find.text('Исследования'), findsOneWidget);

    // Delete without a confirmation dialog; undo restores the file.
    await tester.tap(find.text('Миниатюры'));
    await tester.pumpAndSettle();
    await tester.tap(find.byTooltip('Удалить файл'));
    await tester.pumpAndSettle();
    expect(project['attachments'], isEmpty);
    expect(find.text('Файл удалён'), findsOneWidget);
    await tester.tap(find.text('Отменить'));
    await tester.pumpAndSettle();
    expect(project['attachments'], hasLength(1));
    await tester.pumpWidget(const SizedBox());
  });
}
