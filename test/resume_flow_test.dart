import 'dart:io';

import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:vector/main.dart';
import 'package:vector/features/diary/diary_page.dart';
import 'package:vector/app/app_page.dart';
import 'package:vector/data/draft_book.dart';
import 'package:vector/data/workspace_store.dart';
import 'package:vector/features/projects/projects.dart' show createProject;

void main() {
  Future<void> shell(
    WidgetTester t,
    String start,
    Future<void> Function(WorkspaceStore store) body, {
    int scale = 100,
    bool extra = false,
  }) async {
    t.view.devicePixelRatio = 1;
    t.view.physicalSize = Size(
      scale == 150 ? 800 : 1440,
      scale == 150 ? 650 : 900,
    );
    final store = (await t.runAsync(() async {
      final dir = await Directory.systemTemp.createTemp('vector-resume-');
      var s = await WorkspaceStore.open(dir);
      final data = s.document.data;
      for (var i = 1; i <= 38; i++) {
        final p = createProject(
          title: 'Студия $i',
          color: '#87b9a2',
          stages: false,
        );
        p['id'] = 'p$i';
        p['labFolders'] = [
          <String, dynamic>{'id': 'f', 'name': 'Макеты'},
        ];
        p['notes'] = [
          <String, dynamic>{
            'id': 'same',
            'folderId': 'f',
            'title': 'План',
            'body': 'Версия $i',
            'updated': 1,
            'created': 1,
          },
        ];
        data['projects'].add(p);
      }
      final date = DateTime.now().toIso8601String().substring(0, 10);
      if (extra) {
        for (var i = 1; i <= 8; i++) {
          data['tasks'].add(<String, dynamic>{
            'id': 't$i',
            'projectId': 'p1',
            'title': 'Дело $i',
            'due': date,
            'status': 'todo',
            'created': i,
          });
        }
      }
      s.localTabs[data['activeWs']] = <String, dynamic>{
        'active': 0,
        'appearance': {
          'scale': scale,
          'theme': scale == 150 ? 'light' : 'dark',
        },
        'tabs': [
          {
            'position': 0,
            'history': [
              {'page': start, if (start == 'diary') 'id': date},
            ],
          },
          {
            'position': 0,
            'history': [
              {'page': 'projects'},
            ],
          },
          for (var i = 1; i <= 38; i++)
            {
              'position': 0,
              'history': [
                {'page': 'note', 'id': 'p$i/same'},
              ],
            },
        ],
      };
      await s.save();
      final book = s.recovery!;
      book.stage(
        Object(),
        draftTarget(DraftKind.idea),
        'Новая мысль',
        offset: 3,
      );
      book.stage(
        Object(),
        draftTarget(DraftKind.note, project: 'p37', id: 'same'),
        'Правки',
        title: 'План',
        offset: 2,
      );
      if (extra) {
        for (final index in [1, 2]) {
          book.stage(
            Object(),
            draftTarget(DraftKind.diary, id: date, child: 'note:9:$index'),
            'Номер $index',
            title: 'План',
            offset: 3,
          );
        }
      } else {
        book.stage(
          Object(),
          draftTarget(DraftKind.diary, id: date),
          'Запись дня',
        );
      }
      book.stage(
        Object(),
        draftTarget(DraftKind.home),
        'Дело',
        priority: 'high',
        due: '2027-01-03',
      );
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

  Future<void> combo(
    WidgetTester t,
    LogicalKeyboardKey key, {
    bool shift = false,
  }) async {
    await t.sendKeyDownEvent(LogicalKeyboardKey.controlLeft);
    if (shift) await t.sendKeyDownEvent(LogicalKeyboardKey.shiftLeft);
    await t.sendKeyEvent(key);
    if (shift) await t.sendKeyUpEvent(LogicalKeyboardKey.shiftLeft);
    await t.sendKeyUpEvent(LogicalKeyboardKey.controlLeft);
    await t.pumpAndSettle();
  }

  Future<void> recover(WidgetTester t, DraftKind kind) async {
    final bar = find.byKey(ValueKey('recovery-${kind.name}'));
    expect(bar, findsOneWidget);
    final button = find.descendant(
      of: bar,
      matching: find.text('Восстановить'),
    );
    await t.ensureVisible(button);
    await t.pumpAndSettle();
    await t.tap(button);
    await t.pumpAndSettle();
    expect(bar, findsNothing);
  }

  group('Workspace continuity', () {
    for (final scale in [100, 150]) {
      testWidgets(
        'Calendar date to two pending extras, keyboard search and back $scale',
        (t) => shell(
          t,
          'events',
          (s) async {
            final data = s.document.data;
            final today = DateTime.now().toIso8601String().substring(0, 10);
            final body = find.byKey(const ValueKey('diary-body'));
            await t.tap(find.byKey(const ValueKey('calendar-today')));
            await t.pumpAndSettle();
            final journal = find.byKey(ValueKey('calendar-journal:$today'));
            Future<void> jump() async {
              await t.ensureVisible(journal);
              await t.pumpAndSettle();
              await t.tap(journal);
              await t.pumpAndSettle();
            }

            expect(journal.hitTestable(), findsOneWidget);
            await jump();
            expect(data['diaryNotes'] ?? [], isEmpty);
            expect(find.text('Номер 2'), findsNothing);
            for (final i in [2, 1]) {
              await t.tap(find.text('Восстановить'));
              await t.pumpAndSettle();
              final field = t.widget<TextField>(body);
              expect(field.controller!.text, 'Номер $i');
              expect(field.controller!.selection.extentOffset, 3);
              await t.runAsync(
                t.widget<DiaryPage>(find.byType(DiaryPage)).draft.flush,
              );
              await t.pumpAndSettle();
              expect(
                data['diaryNotes'].single['extraNotes'].last['id'],
                'note:9:$i',
              );
            }
            expect(data['diaryNotes'].single['date'], today);
            expect(find.byKey(const ValueKey('recovery-diary')), findsNothing);
            if (scale == 100) {
              final grip = find.byKey(const ValueKey('diary-resize'));
              final x = t.getCenter(grip).dx;
              await t.drag(grip, const Offset(85, 0));
              await t.pumpAndSettle();
              expect(t.getCenter(grip).dx, greaterThan(x));
              expect(
                s.localTabs[data['activeWs']]['diaryView']['width'],
                greaterThan(258),
              );
            }
            await combo(t, LogicalKeyboardKey.keyF, shift: true);
            final search = find.byKey(const ValueKey('diary-search'));
            await t.enterText(search, 'план');
            await t.pumpAndSettle();
            expect(find.text('План'), findsNWidgets(2));
            await t.sendKeyEvent(LogicalKeyboardKey.arrowDown);
            await t.pumpAndSettle();
            await t.testTextInput.receiveAction(TextInputAction.done);
            await t.pumpAndSettle();
            expect(t.widget<TextField>(body).controller!.text, 'Номер 1');
            await t.tap(find.byKey(const ValueKey('diary-calendar')));
            await t.pumpAndSettle();
            expect(journal, findsOneWidget);
            await jump();
            expect(s.localTabs[data['activeWs']]['tabs'], hasLength(41));
            expect(t.widget<TextField>(body).controller!.text, 'Номер 1');
            expect(data['diaryNotes'].single['extraNotes'], hasLength(2));
          },
          scale: scale,
          extra: true,
        ),
      );
    }
    testWidgets(
      'Undo close returns the same overview input and cursor',
      (t) => shell(t, 'overview', (s) async {
        await recover(t, DraftKind.idea);
        await combo(t, LogicalKeyboardKey.keyW);
        await combo(t, LogicalKeyboardKey.keyT, shift: true);
        final field = t.widget<TextField>(
          find.byKey(const ValueKey('idea-input')),
        );
        expect(field.controller!.text, 'Новая мысль');
        expect(field.controller!.selection.extentOffset, 3);
        expect(s.document.data['ideas'], isEmpty);
      }),
    );
    testWidgets(
      'Draft routes locate the existing note tab without restoring its text',
      (t) => shell(t, 'overview', (s) async {
        await combo(t, LogicalKeyboardKey.keyA, shift: true);
        await t.tap(find.byKey(const ValueKey('draft-routes')));
        await t.pumpAndSettle();
        final item = find.descendant(
          of: find.byType(PopupMenuItem<({AppPage page, String? id})>),
          matching: find.text('Студия 37 · План'),
        );
        await t.tap(item);
        await t.pumpAndSettle();
        final prefs = s.localTabs[s.document.data['activeWs']];
        expect(prefs['tabs'].length, 40);
        expect(prefs['active'], 38);
        expect(find.byKey(const ValueKey('recovery-note')), findsOneWidget);
        expect(find.text('Правки'), findsNothing);
        expect(
          s.document.data['projects'][36]['notes'][0]['body'],
          'Версия 37',
        );
      }, scale: 150),
    );
    for (final scale in [100, 150]) {
      testWidgets(
        '40 tabs, same names, path search and explicit draft choice $scale',
        (t) => shell(t, 'overview', (s) async {
          final data = s.document.data;
          final local = s.localTabs[data['activeWs']];
          final idea = find.byKey(const ValueKey('idea-input'));
          expect(t.widget<TextField>(idea).controller!.text, isEmpty);
          await recover(t, DraftKind.idea);
          expect(
            t.widget<TextField>(idea).controller!.selection.extentOffset,
            3,
          );
          expect(data['ideas'], isEmpty);
          await combo(t, LogicalKeyboardKey.keyA, shift: true);
          final findTabs = find.byKey(const ValueKey('tab-search'));
          expect(findTabs, findsOneWidget);
          await t.enterText(findTabs, 'Макеты 37 План');
          await t.pumpAndSettle();
          expect(find.text('Найдено · 1'), findsOneWidget);
          expect(find.text('Студия 37 / Макеты'), findsOneWidget);
          await t.testTextInput.receiveAction(TextInputAction.done);
          await t.pumpAndSettle();
          expect(findTabs, findsNothing);
          expect(data['projects'][36]['notes'][0]['body'], 'Версия 37');
          await recover(t, DraftKind.note);
          final field = find.byKey(const ValueKey('note-body-input'));
          expect(find.text('Правки'), findsOneWidget);
          expect(field, findsOneWidget);
          expect(data['projects'][36]['notes'][0]['body'], 'Версия 37');
          expect(data['projects'][35]['notes'][0]['body'], 'Версия 36');
          expect(local['tabs'].length, 40);
          final prefs = s.localTabs[data['activeWs']];
          expect(prefs['tabs'].length, 40);
          expect(prefs['active'], 38);
          expect(prefs['recentTabs'].first, 38);
          expect(prefs.toString(), isNot(contains('Макеты')));
          expect(prefs.toString(), isNot(contains('Новая мысль')));
        }, scale: scale),
      );
    }

    testWidgets(
      'Ctrl+Tab brings input and cursor back, no search result creates a tab',
      (t) => shell(t, 'overview', (s) async {
        await recover(t, DraftKind.idea);
        final field = find.byKey(const ValueKey('idea-input'));
        await combo(t, LogicalKeyboardKey.tab);
        await combo(t, LogicalKeyboardKey.tab, shift: true);
        expect(
          t.widget<TextField>(field).controller!.selection.extentOffset,
          3,
        );
        expect(t.widget<TextField>(field).focusNode!.hasFocus, isTrue);
        await t.tap(find.byKey(const ValueKey('workspace-tabs')));
        await t.pumpAndSettle();
        final input = find.byKey(const ValueKey('tab-search'));
        await t.enterText(input, 'несуществующая папка');
        await t.pumpAndSettle();
        expect(find.text('Найдено · 0'), findsOneWidget);
        await t.enterText(input, 'Студия 3');
        await t.pumpAndSettle();
        await t.sendKeyEvent(LogicalKeyboardKey.arrowDown);
        await t.pumpAndSettle();
        await t.testTextInput.receiveAction(TextInputAction.done);
        await t.pumpAndSettle();
        final prefs = s.localTabs[s.document.data['activeWs']];
        expect(prefs['active'], 31);
        expect(prefs['tabs'].length, 40);
      }),
    );

    testWidgets(
      'home restores due and priority without creating a task',
      (t) => shell(t, 'home', (s) async {
        await recover(t, DraftKind.home);
        expect(find.text('Дело'), findsOneWidget);
        expect(s.document.data['tasks'], isEmpty);
      }, scale: 150),
    );
    testWidgets(
      'diary waits for approval before changing the day',
      (t) => shell(t, 'diary', (s) async {
        expect(s.document.data['diaryNotes'] ?? [], isEmpty);
        await recover(t, DraftKind.diary);
        expect(s.document.data['diaryNotes'].single['body'], 'Запись дня');
      }, scale: 150),
    );
  }, skip: !Platform.isWindows);
}
