import 'dart:io';

import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:vector/app/working_tabs.dart';
import 'package:vector/app/app_page.dart';
import 'package:vector/data/draft_book.dart';
import 'package:vector/data/workspace_store.dart';
import 'package:vector/domain/quick_task.dart';
import 'package:vector/features/projects/projects.dart' show createProject;
import 'package:vector/features/projects/project_workspace.dart';
import 'package:vector/main.dart';

void main() {
  test('A restored # pick stays bound to its ID even after a rename', () {
    const picked = (
      kind: QuickKind.stage,
      id: 'a',
      label: 'Сцена',
      path: 'Сцена',
      parent: null,
    );
    const text = 'Звук #[Сцена]';
    final source = QuickBindings()..picks['#[Сцена]'] = picked;
    final restored = QuickBindings()..restore(source.snapshot(text));
    expect(quickTokens(text, [picked], restored).single.choice, picked);
    expect(
      quickTokens(text, [
        (
          kind: QuickKind.stage,
          id: 'b',
          label: 'Сцена',
          path: 'Сцена',
          parent: null,
        ),
      ], restored).single.stale,
      isTrue,
    );
  });

  group('Project task recovery with the native book', () {
    final workspace = find.byType(ProjectWorkspace);
    final input = find.descendant(
      of: workspace,
      matching: find.byType(TextField),
    );
    final offer = find.byKey(const ValueKey('recovery-projectTask'));
    TextEditingController editor(WidgetTester t) =>
        t.widget<TextField>(input).controller!;
    Future<void> combo(WidgetTester t, LogicalKeyboardKey key) async {
      await t.sendKeyDownEvent(LogicalKeyboardKey.controlLeft);
      await t.sendKeyEvent(key);
      await t.sendKeyUpEvent(LogicalKeyboardKey.controlLeft);
      await t.pumpAndSettle();
    }

    Future<void> shell(
      WidgetTester t,
      Future<void> Function(WorkspaceStore store) body, {
      bool group = false,
      bool full = false,
    }) async {
      t.view.devicePixelRatio = 1;
      t.view.physicalSize = const Size(1440, 900);
      final store = (await t.runAsync(() async {
        final dir = await Directory.systemTemp.createTemp('vector-proj-draft-');
        var s = await WorkspaceStore.open(dir);
        final data = s.document.data;
        data['projects'].add(
          createProject(title: 'Студия', color: '#f2a66c', stages: true)
            ..addAll({
              'id': 'p',
              'stages': [
                <String, dynamic>{'id': 'a', 'title': 'Монтаж'},
              ],
              'groups': [
                <String, dynamic>{'id': 'g', 'title': 'Партии', 'stageId': 'a'},
              ],
            }),
        );
        final route = stageRoute('p', 'a');
        final session = WorkingTabs();
        if (group) {
          session.visit((page: AppPage.project, id: 'p'));
          s.recovery!.stage(
            Object(),
            draftTarget(
              DraftKind.projectTask,
              project: 'p',
              id: 'a',
              child: 'g',
            ),
            'Дубль',
            taskId: 't44_1',
            offset: 1,
          );
        } else {
          session.visit(route);
          session.visit(route, separate: true);
        }
        if (full) {
          for (int i = 0; i < DraftBook.maxCount; i++) {
            s.recovery!.stage(
              Object(),
              draftTarget(DraftKind.idea),
              'Набросок $i',
            );
          }
        }
        s.localTabs[data['activeWs']] = session.encode();
        await s.save();
        await s.close();
        s = await WorkspaceStore.open(dir);
        return s;
      }))!;
      try {
        await t.pumpWidget(MyApp(store: store, enableAutomaticUpdates: false));
        await t.pumpAndSettle();
        await body(store);
      } finally {
        await t.pumpWidget(const SizedBox());
        await t.pumpAndSettle();
        await t.runAsync(() async {
          await store.close();
          await store.directory.delete(recursive: true);
        });
        t.view.resetPhysicalSize();
        t.view.resetDevicePixelRatio();
      }
    }

    testWidgets(
      'Two live tabs do not consume or overwrite one another',
      (t) => shell(t, (store) async {
        await t.enterText(input, 'Вторая');
        await combo(t, LogicalKeyboardKey.digit1);
        expect(offer, findsNothing);
        expect(editor(t).text, isEmpty);
        await t.enterText(input, 'Первая');
        await combo(t, LogicalKeyboardKey.digit2);
        expect(editor(t).text, 'Вторая');
        await combo(t, LogicalKeyboardKey.keyW);
        expect(editor(t).text, 'Первая');
        expect(offer, findsNothing);
        expect(store.recovery!.pending, hasLength(1));
        await t.tap(find.text('Отбросить'));
        await t.pumpAndSettle();
        expect(offer, findsOneWidget);
        await t.tap(find.text('Продолжить'));
        await t.pumpAndSettle();
        expect(editor(t).text, 'Вторая');
        expect(store.recovery!.pending, isEmpty);
        expect(store.document.data['tasks'], isEmpty);
      }),
    );
    testWidgets(
      'Resume from project root selects the group and keeps text private until the click',
      (t) => shell(t, (store) async {
        expect(offer, findsOneWidget);
        expect(find.textContaining('Монтаж / Партии'), findsOneWidget);
        expect(find.text('Дубль'), findsNothing);
        await t.tap(find.text('Продолжить'));
        await t.pumpAndSettle();
        expect(t.widget<ProjectWorkspace>(workspace).stageId, 'a');
        expect(editor(t).text, 'Дубль');
        expect(editor(t).selection.extentOffset, 1);
        expect(t.widget<TextField>(input).focusNode!.hasFocus, isTrue);
        expect(
          t.widget<TextField>(input).decoration!.hintText,
          contains('Партии'),
        );
        expect(store.document.data['tasks'], isEmpty);
      }, group: true),
    );
    testWidgets(
      'A full private book warns and keeps the editor open until explicit cancellation',
      (t) => shell(t, (store) async {
        await t.enterText(input, 'Нет места');
        await t.pumpAndSettle();
        expect(find.text('Только в памяти'), findsOneWidget);
        await combo(t, LogicalKeyboardKey.keyW);
        expect(editor(t).text, 'Нет места');
        expect(find.textContaining('перед закрытием вкладки'), findsOneWidget);
        await t.tap(find.text('Отбросить'));
        await t.pumpAndSettle();
        await combo(t, LogicalKeyboardKey.keyW);
        expect(editor(t).text, isEmpty);
        expect(store.recovery!.pending, hasLength(DraftBook.maxCount));
      }, full: true),
    );
  }, skip: !Platform.isWindows);
}
