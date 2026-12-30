import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:vector/data/vector_document.dart';
import 'package:vector/features/notes/project_notes.dart';
import 'package:vector/features/projects/projects.dart';

/// The link index of the laboratory follows in-place edits across parent
/// rebuilds, although a parent passes fresh views of the lists each time.
void main() {
  for (final failWrite in [false, true]) {
    testWidgets(
      failWrite
          ? 'closing the editor after a failed write retains the draft'
          : 'backlinks follow an in-place edit after a parent rebuild',
      (tester) async {
        tester.view.physicalSize = const Size(1280, 800);
        tester.view.devicePixelRatio = 1;
        addTearDown(tester.view.resetPhysicalSize);
        addTearDown(tester.testTextInput.reset);

        final project = createProject(
          title: 'Архитектура',
          color: '#9dccb8',
          stages: false,
        );
        final notes = <Map<String, dynamic>>[
          for (final (id, title) in [('n1', 'Цель'), ('n2', 'Черновик')])
            {
              'id': id,
              'title': title,
              'body': '',
              'updated': 1,
              'created': 1,
              'pinned': false,
              'folderId': null,
              'labOrder': 1000,
            },
        ];
        project['notes'] = notes;
        final tasks = <JsonObject>[
          {'id': 't1', 'title': 'Дело', 'projectId': project['id']},
        ];
        late StateSetter refresh;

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
                    current: notes.first,
                    projects: [project],
                    tasks: tasks,
                    openNote: (_, _) {},
                    select: (_) {},
                    commit: (change, rollback) async {
                      change();
                      if (failWrite) {
                        rollback();
                        return false;
                      }
                      setState(() {});
                      return true;
                    },
                    openTarget: (_) {},
                  );
                },
              ),
            ),
          ),
        );
        await tester.pumpAndSettle();
        if (failWrite) {
          await tester.tap(find.text('Редактировать'));
          await tester.pumpAndSettle();
          final body = find.byKey(const ValueKey('note-body-input'));
          await tester.enterText(body, 'Черновик после ошибки');
          await tester.tap(find.text('Закрыть'));
          await tester.pumpAndSettle();
          expect(find.text('Ошибка сохранения'), findsOneWidget);
          expect(find.text('Черновик после ошибки'), findsOneWidget);
          expect(notes.first['body'], '');
          return;
        }
        expect(find.text('Ссылки сюда'), findsNothing);

        // An edit in another note, in place, then a rebuild by the parent.
        notes[1]['body'] = 'см. [[Цель]]';
        refresh(() {});
        await tester.pumpAndSettle();
        expect(find.text('Ссылки сюда'), findsOneWidget);
        expect(find.text('1'), findsWidgets);
        expect(find.text('Черновик'), findsWidgets);

        // Removing the link in place hides the section again.
        notes[1]['body'] = '';
        refresh(() {});
        await tester.pumpAndSettle();
        expect(find.text('Ссылки сюда'), findsNothing);
      },
    );
  }
}
