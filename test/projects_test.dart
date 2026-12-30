import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:vector/main.dart';
import 'package:vector/data/workspace_store.dart';
import 'package:vector/features/projects/projects.dart';
import 'package:vector/features/projects/projects_page.dart';

void main() {
  test('descendant metrics isolate archived branches and stop on cycles', () {
    final sums = projectCounts(
      [
        {'id': 'root'},
        {'id': 'child', 'parentId': 'root'},
        {'id': 'arch', 'parentId': 'root', 'archived': true},
        {'id': 'cycle', 'parentId': 'cycle'},
      ],
      [
        {'projectId': 'root', 'status': 'done', 'due': '2026-01-01'},
        {'projectId': 'child', 'status': 'todo', 'due': '2026-05-01'},
        {'projectId': 'arch', 'status': 'todo'},
        {'projectId': 'cycle', 'status': 'todo'},
      ],
    );
    expect(sums['root'], (total: 2, done: 1, due: '2026-05-01'));
    expect(sums['cycle']?.total, 1);
  });

  testWidgets('create project, add a task and return by history', (
    tester,
  ) async {
    final dir = (await tester.runAsync(
      () => Directory.systemTemp.createTemp('vector-projects-'),
    ))!;
    final store = (await tester.runAsync(() => WorkspaceStore.open(dir)))!;
    final p = createProject(
      title: 'Макет',
      color: projectColors.first,
      stages: true,
    );
    store.document.data['projects'].add(p);
    await tester.runAsync(store.save);
    await tester.pumpWidget(MyApp(store: store, enableAutomaticUpdates: false));
    await tester.tap(find.text('Проекты').first);
    await tester.pumpAndSettle();
    await tester.tap(find.text('Макет').last);
    await tester.pumpAndSettle();
    expect(store.document.data['projects'].length, 1);
    await tester.enterText(find.byType(TextField), 'Сверить !сегодня @я');
    await tester.runAsync(() async {
      await tester.testTextInput.receiveAction(TextInputAction.done);
      await store.save();
    });
    await tester.pumpAndSettle();
    await tester.tap(find.byTooltip('Назад'));
    await tester.pumpAndSettle();
    expect(find.byType(ProjectsPage), findsOneWidget);
    expect(find.text('Макет').hitTestable(), findsOneWidget);
    // At 800 px the second instance is in the expandable navigation tree.
    await tester.tap(find.byTooltip('Свернуть или развернуть панель'));
    await tester.pumpAndSettle();
    expect(find.text('Макет'), findsNWidgets(2));
    await tester.pumpWidget(const SizedBox());
    await tester.runAsync(() async {
      await store.close();
      final restarted = await WorkspaceStore.open(dir);
      final task = restarted.document.data['tasks'].single;
      expect(
        task['projectId'],
        restarted.document.data['projects'].single['id'],
      );
      expect(task['assignee'], 'me');
      expect(task['list'], isNull);
      await restarted.close();
      await dir.delete(recursive: true);
    });
  });
}
