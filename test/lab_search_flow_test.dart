import 'dart:async';
import 'dart:io';

import 'package:flutter/gestures.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:vector/data/vector_document.dart';
import 'package:vector/data/workspace_store.dart';
import 'package:vector/domain/attachments.dart';
import 'package:vector/features/notes/project_notes.dart';
import 'package:vector/features/projects/projects.dart' show createProject;
import 'package:vector/main.dart';

Finder _key(String key) => find.byKey(ValueKey(key));
final _search = _key('lab-find');
final _body = _key('note-body-input');
final _title = _key('note-title-input');

Future<void> _ctrl(
  WidgetTester t,
  LogicalKeyboardKey key, [
  LogicalKeyboardKey modifier = LogicalKeyboardKey.controlLeft,
]) async {
  await t.sendKeyDownEvent(modifier);
  await t.sendKeyEvent(key);
  await t.sendKeyUpEvent(modifier);
  await t.pumpAndSettle();
}

Future<void> _find(WidgetTester t, String text) async {
  await _ctrl(t, LogicalKeyboardKey.keyF);
  await t.enterText(_search, text);
  await t.pumpAndSettle();
}

Future<void> _tap(WidgetTester t, Finder finder) async {
  await t.tap(finder);
  await t.pumpAndSettle();
}

TextEditingController _controller(WidgetTester t, Finder field) =>
    t.widget<TextField>(field).controller!;

class _LockedStore extends Fake implements WorkspaceStore {
  @override
  final document = VectorDocument.decode('{"projects":[],"tasks":[]}');
}

class _Fixture {
  final project = createProject(
    title: 'Студия',
    color: '#87b9a2',
    stages: false,
  );
  final first = <String, dynamic>{
    'id': 'one',
    'title': 'План',
    'body': 'См. [[Смета]]',
    'folderId': 'a',
  };
  final second = <String, dynamic>{
    'id': 'two',
    'title': 'Смета',
    'body': '🐾 **Ёлка** и елка\n\nВ конце ЁЛКА.',
    'folderId': 'b',
  };
  final third = <String, dynamic>{
    'id': 'three',
    'title': 'Смета',
    'body': 'Только елка',
    'folderId': 'c',
  };
  late JsonObject current = first;
  bool fail = false;
  int commits = 0;
  Completer<bool>? gate;

  _Fixture() {
    project['id'] = 'studio';
    project['labFolders'] = [
      <String, dynamic>{'id': 'a', 'name': 'Книга'},
      <String, dynamic>{'id': 'b', 'name': 'Печать', 'parentId': 'a'},
      <String, dynamic>{'id': 'c', 'name': 'Дизайн'},
    ];
    project['notes'] = <JsonObject>[first, second, third];
  }

  Future<void> show(
    WidgetTester t, {
    WorkspaceStore? store,
    double width = 1280,
    double scale = 1,
  }) async {
    t.view.devicePixelRatio = 1;
    t.view.physicalSize = Size(width, 690);
    addTearDown(t.view.resetPhysicalSize);
    addTearDown(t.view.resetDevicePixelRatio);
    await t.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: StatefulBuilder(
            builder: (context, update) => MediaQuery(
              data: MediaQuery.of(context)
                  .copyWith(textScaler: TextScaler.linear(scale)),
              child: ProjectNotes(
                store: store,
                project: project,
                projects: [project],
                tasks: const [],
                current: current,
                openNote: (_, _) =>
                    throw StateError('unexpected cross-project navigation'),
                openTarget: (_) => throw StateError('unexpected target'),
                select: (id) => update(
                  () => current = project['notes'].firstWhere(
                    (n) => n['id'] == id,
                  ),
                ),
                commit: (change, rollback) async {
                  commits++;
                  change();
                  final ok = gate == null ? !fail : await gate!.future;
                  if (!ok) rollback();
                  if (context.mounted) update(() {});
                  return ok;
                },
              ),
            ),
          ),
        ),
      ),
    );
    await t.pumpAndSettle();
  }
}

void main() {
  for (final size in [(800.0, 1.0), (1440.0, 1.25), (1919.0, 1.5)]) {
    testWidgets(
      'Keyboard from matching folder to exact Markdown and back ${size.$1} at ${size.$2}',
      (t) async {
        final f = _Fixture();
        await f.show(t, width: size.$1, scale: size.$2);
        await _find(t, 'ЕЛКА');
        expect(find.text('Книга / Печать'), findsOneWidget);
        expect(find.text('Дизайн'), findsOneWidget);
        await _ctrl(t, LogicalKeyboardKey.enter);
        expect(f.current, same(f.second));
        final body = _controller(t, _body);
        expect(body.selection.textInside(body.text), 'Ёлка');
        expect(body.selection.start, body.text.indexOf('Ёлка'));
        expect(find.text('1 из 3'), findsOneWidget);
        await t.sendKeyEvent(LogicalKeyboardKey.f3);
        await t.pumpAndSettle();
        expect(body.selection.textInside(body.text), 'елка');
        await _tap(t, find.byTooltip('Следующее совпадение · F3'));
        expect(body.selection.textInside(body.text), 'ЁЛКА');
        expect(find.text('3 из 3'), findsOneWidget);
        await t.sendKeyEvent(LogicalKeyboardKey.f3);
        await t.pumpAndSettle();
        expect(body.selection.textInside(body.text), 'Ёлка');
        await _ctrl(t, LogicalKeyboardKey.f3, LogicalKeyboardKey.shiftLeft);
        expect(body.selection.textInside(body.text), 'ЁЛКА');
        await t.sendKeyEvent(LogicalKeyboardKey.escape);
        await t.pumpAndSettle();
        expect(_key('lab-match-strip'), findsNothing);
        expect(_body, findsOneWidget);
        expect(f.commits, 0);
        expect(f.second['body'], body.text);
        await t.pumpWidget(const SizedBox());
      },
    );
  }

  testWidgets(
    'Right click opens the chosen duplicate. Shift+F10 reveals its folder without renaming',
    (t) async {
      final f = _Fixture();
      await f.show(t);
      await _find(t, 'Смета');
      await t.tap(
        _key('lab-hit-three'),
        buttons: kSecondaryMouseButton,
        kind: PointerDeviceKind.mouse,
      );
      await t.pumpAndSettle();
      await _tap(t, find.text('К совпадению'));
      expect(f.current, same(f.third));
      expect(
        _controller(t, _title).selection.textInside(f.third['title']),
        'Смета',
      );
      await _ctrl(t, LogicalKeyboardKey.keyF);
      await _ctrl(t, LogicalKeyboardKey.f10, LogicalKeyboardKey.shiftLeft);
      await _tap(t, find.text('Показать в дереве'));
      expect(_controller(t, _search).text, isEmpty);
      expect(f.current, same(f.third));
      expect(f.commits, 0);
      await t.pumpWidget(const SizedBox());
    },
  );

  testWidgets(
    'Title and body cycle in one editor. After typing offsets follow the new content',
    (t) async {
      final f = _Fixture();
      f.second['title'] = 'Ёлка';
      await f.show(t);
      await _find(t, 'елка');
      await _ctrl(t, LogicalKeyboardKey.enter);
      expect(find.text('1 из 4'), findsOneWidget);
      await t.sendKeyEvent(LogicalKeyboardKey.f3);
      await t.pumpAndSettle();
      expect(find.text('2 из 4'), findsOneWidget);
      final body = _controller(t, _body);
      await t.enterText(_body, 'Изменено 🎄 — ёлка');
      await t.pump();
      expect(find.text('Совпадений · 2'), findsOneWidget);
      await _ctrl(t, LogicalKeyboardKey.f3, LogicalKeyboardKey.shiftLeft);
      expect(body.selection.textInside(body.text), 'ёлка');
      expect(body.selection.start, body.text.indexOf('ёлка'));
      await _ctrl(t, LogicalKeyboardKey.enter);
      expect(_body, findsNothing);
      expect(f.second['body'], 'Изменено 🎄 — ёлка');
      await t.pumpWidget(const SizedBox());
    },
  );

  testWidgets(
    'No match creates one named note only on explicit action. Failed write keeps the query',
    (t) async {
      final f = _Fixture();
      await f.show(t, width: 800);
      await _find(t, '  Лист согласования  ');
      expect(_key('lab-create-query'), findsOneWidget);
      await t.sendKeyEvent(LogicalKeyboardKey.enter);
      await t.pumpAndSettle();
      expect(f.project['notes'], hasLength(3));
      f.fail = true;
      await _tap(t, _key('lab-create-query'));
      expect(f.project['notes'], hasLength(3));
      expect(_controller(t, _search).text.trim(), 'Лист согласования');
      f.fail = false;
      await _ctrl(t, LogicalKeyboardKey.keyF);
      await _ctrl(t, LogicalKeyboardKey.enter);
      expect(f.project['notes'], hasLength(4));
      expect(f.current['folderId'], 'a');
      expect(f.current['title'], 'Лист согласования');
      expect(t.widget<TextField>(_body).focusNode!.hasFocus, isTrue);
      await t.enterText(_body, 'Раздел [[Смета]]');
      await _ctrl(t, LogicalKeyboardKey.enter);
      await _find(t, 'лист согласования');
      expect(_key('lab-create-query'), findsNothing);
      await _ctrl(t, LogicalKeyboardKey.enter);
      expect(f.project['notes'], hasLength(4));
      expect(_controller(t, _body).text, 'Раздел [[Смета]]');
      await t.pumpWidget(const SizedBox());
    },
  );

  testWidgets('Locked project allows reading and denies creation and editing', (
    t,
  ) async {
    final f = _Fixture();
    f.project['readOnly'] = true;
    await f.show(t);
    await _find(t, 'ёлка');
    await _ctrl(t, LogicalKeyboardKey.enter);
    expect(_body, findsNothing);
    await t.sendKeyEvent(LogicalKeyboardKey.enter);
    await t.pumpAndSettle();
    expect(f.current, same(f.second));
    await _ctrl(t, LogicalKeyboardKey.keyE);
    expect(_body, findsNothing);
    await _find(t, 'Без результата');
    expect(_key('lab-create-query'), findsNothing);
    await _ctrl(t, LogicalKeyboardKey.enter);
    await _ctrl(t, LogicalKeyboardKey.keyN);
    expect(f.commits, 0);
    await t.pumpWidget(const SizedBox());
  });

  testWidgets('Menu rejects replaced note identity or revoked membership', (
    t,
  ) async {
    for (final replace in [true, false]) {
      final f = _Fixture();
      await f.show(t);
      await _find(t, 'ёлка');
      await _ctrl(t, LogicalKeyboardKey.f10, LogicalKeyboardKey.shiftLeft);
      if (replace) {
        f.project['notes'][1] = <String, dynamic>{...f.second};
      } else {
        f.project['members'] = ['else'];
      }
      await _tap(t, find.text('К совпадению'));
      expect(_body, findsNothing);
      expect(f.current, same(f.first));
      expect(f.commits, 0);
      await t.pumpWidget(const SizedBox());
    }
  });

  testWidgets(
    'Failed draft save blocks a search jump and keeps the editor contents',
    (t) async {
      final f = _Fixture();
      await f.show(t);
      await _ctrl(t, LogicalKeyboardKey.keyE);
      f.fail = true;
      await t.enterText(_body, 'Новая версия');
      await _find(t, 'елка');
      await _ctrl(t, LogicalKeyboardKey.enter);
      expect(f.current, same(f.first));
      expect(_controller(t, _body).text, 'Новая версия');
      expect(f.first['body'], 'См. [[Смета]]');
      expect(find.text('Ошибка сохранения'), findsOneWidget);
      f.fail = false;
      await _ctrl(t, LogicalKeyboardKey.enter);
      expect(f.current, same(f.second));
      expect(f.first['body'], 'Новая версия');
      await t.pumpWidget(const SizedBox());
    },
  );
  testWidgets(
    'A pending save cannot redirect a jump to a replacement with the same ID',
    (t) async {
      final f = _Fixture();
      await f.show(t);
      await _ctrl(t, LogicalKeyboardKey.keyE);
      f.gate = Completer<bool>();
      await t.enterText(_body, 'Сохранить эту строку');
      await _find(t, 'Елка');
      await _ctrl(t, LogicalKeyboardKey.enter);
      f.project['notes'][1] = <String, dynamic>{...f.second};
      f.gate!.complete(true);
      await t.pumpAndSettle();
      expect(f.current, same(f.first));
      expect(f.first['body'], 'Сохранить эту строку');
      expect(_controller(t, _body).text, 'Сохранить эту строку');
      await t.pumpWidget(const SizedBox());
    },
  );

  testWidgets(
    'Clicking a search pencil scrolls the actual wrapped source into view and preserves split mode',
    (t) async {
      final f = _Fixture();
      final prefix = List.filled(
        65,
        List.filled(9, 'Длинная строка. ').join(),
      ).join('\n');
      f.first['body'] = '$prefix\n**маркер** [[Смета]]\n$prefix';
      await f.show(t, width: 744);
      await _ctrl(t, LogicalKeyboardKey.keyE);
      await _tap(t, find.text('Два окна'));
      await _find(t, 'маркер');
      await _tap(
        t,
        find.descendant(
          of: _key('lab-hit-one'),
          matching: find.byType(IconButton),
        ),
      );
      final field = t.widget<TextField>(_body);
      final ctrl = field.controller!;
      expect(ctrl.selection.textInside(ctrl.text), 'маркер');
      expect(ctrl.selection.start, prefix.length + 3);
      final editor = field.focusNode!.context!
          .findAncestorStateOfType<EditableTextState>()!
          .renderEditable;
      final start = editor.getLocalRectForCaret(
        TextPosition(offset: ctrl.selection.start),
      );
      final point = editor.localToGlobal(start.center);
      expect(
        point.dy,
        greaterThan(t.getBottomLeft(_key('lab-match-strip')).dy),
      );
      expect(point.dy, lessThan(520));
      expect(find.text('Два окна'), findsOneWidget);
      expect(f.commits, 0);
      await t.pumpWidget(const SizedBox());
    },
  );

  testWidgets(
    'Real shell reuses the owner tab, creates, saves, finds, restarts and exports links and attachment bytes',
    (t) async {
      t.view.devicePixelRatio = 1;
      t.view.physicalSize = const Size(1440, 900);
      addTearDown(t.view.resetPhysicalSize);
      addTearDown(t.view.resetDevicePixelRatio);
      final root = (await t.runAsync(
        () async => Directory.systemTemp.createTemp('vector-lab-search-'),
      ))!;
      final dir = Directory.fromUri(root.uri.resolve('data/'));
      var store = (await t.runAsync(() => WorkspaceStore.open(dir)))!;
      final f = _Fixture();
      final bytes = Uint8List.fromList([0, 5, 17, 99, 128, 255]);
      final attachment = makeAttachment(
        id: 'file',
        name: 'Макет.pdf',
        bytes: bytes,
        folder: 'b',
        order: 10,
      );
      f.project['attachments'] = <JsonObject>[attachment];
      final data = store.document.data;
      data['projects'].add(f.project);
      final space = data['activeWs'];
      store.localTabs[space] = <String, dynamic>{
        'active': 0,
        'tabs': [
          for (final path in ['studio/one', 'studio/two'])
            {
              'position': 0,
              'history': [
                {'page': 'note', 'id': path},
              ],
            },
        ],
        'appearance': {'theme': 'aura', 'compact': true},
      };
      Future<void> start() async {
        await t.pumpWidget(MyApp(store: store, enableAutomaticUpdates: false));
        await t.pumpAndSettle();
      }

      // Allow the real workspace writer and the test binding to advance
      // together. The UI leaves or enters the editor only after commit.
      Future<void> writes({bool opened = false}) async {
        for (
          var i = 0;
          i < 240 && (_body.evaluate().isNotEmpty != opened);
          i++
        ) {
          await t.runAsync(
            () => Future<void>.delayed(const Duration(milliseconds: 20)),
          );
          await t.pump(const Duration(milliseconds: 16));
        }
        await t.pumpAndSettle();
        expect(_body, opened ? findsOneWidget : findsNothing);
        await t.runAsync(store.saveTabs);
      }

      try {
        await start();
        await _find(t, 'Елка');
        await _ctrl(t, LogicalKeyboardKey.enter);
        expect(
          t.widget<ProjectNotes>(find.byType(ProjectNotes)).current,
          same(f.second),
        );
        final ctrl = _controller(t, _body);
        expect(ctrl.selection.textInside(ctrl.text), 'Ёлка');
        expect(store.localTabs[space]['tabs'], hasLength(2));
        await t.enterText(_body, 'Правка к смете');
        await _ctrl(t, LogicalKeyboardKey.enter);
        await writes();
        await _find(t, 'План семинара');
        await _ctrl(t, LogicalKeyboardKey.enter);
        await writes(opened: true);
        final note = t.widget<ProjectNotes>(find.byType(ProjectNotes)).current!;
        final id = note['id'];
        expect(note['title'], 'План семинара');
        expect(note['folderId'], 'b');
        const body =
            '## Секция\n[[План]] и [[file:file|Макет.pdf]]\nУточнить время';
        await t.enterText(_body, body);
        await _ctrl(t, LogicalKeyboardKey.enter);
        await writes();
        await _find(t, 'время');
        await _ctrl(t, LogicalKeyboardKey.enter);
        expect(_controller(t, _body).selection.textInside(body), 'время');
        await t.enterText(_body, '$body встречи');
        await _ctrl(t, LogicalKeyboardKey.enter);
        await writes();
        await t.pumpWidget(const SizedBox());
        store = (await t.runAsync(() async {
          await store.close();
          return WorkspaceStore.open(dir);
        }))!;
        await start();
        final restored = t
            .widget<ProjectNotes>(find.byType(ProjectNotes))
            .current!;
        expect(restored['id'], id);
        expect(restored['body'], '$body встречи');
        expect(store.localTabs[space]['tabs'], hasLength(2));
        expect(store.localTabs[space].toString(), isNot(contains('время')));
        expect(_controller(t, _search).text, isEmpty);
        await t.pumpWidget(const SizedBox());
        await t.runAsync(() async {
          final file = File.fromUri(root.uri.resolve('roundtrip.json'));
          await store.exportFile(file);
          final copy = await WorkspaceStore.open(
            Directory.fromUri(root.uri.resolve('copy/')),
          );
          try {
            await copy.importFile(file);
            await copy.importFile(file);
            final p = copy.document.data['projects'].single;
            final notes = (p['notes'] as List).cast<JsonObject>();
            expect(notes, hasLength(4));
            expect(
              notes.singleWhere((n) => n['id'] == id)['body'],
              '$body встречи',
            );
            expect(
              notes.singleWhere((n) => n['id'] == 'two')['body'],
              'Правка к смете',
            );
            expect(
              notes.singleWhere((n) => n['id'] == 'three')['body'],
              'Только елка',
            );
            expect(
              notes.singleWhere((n) => n['id'] == 'one')['body'],
              'См. [[Смета]]',
            );
            expect(attachmentBytes(p['attachments'].single), bytes);
          } finally {
            await copy.close();
          }
        });
      } finally {
        await t.pumpWidget(const SizedBox());
        await t.runAsync(() async {
          await store.close();
          await root.delete(recursive: true);
        });
      }
    },
  );

  testWidgets(
    'Workspace and per-note locks prevent editor jumps and quick creation',
    (t) async {
      final f = _Fixture();
      final store = _LockedStore();
      final data = store.document.data;
      data['projects'].add(f.project);
      final spaces = data['workspaces'] as List;
      final active = spaces.firstWhere((w) => w['id'] == data['activeWs']);
      active['readOnly'] = true;
      await f.show(t, store: store);
      await _find(t, 'Елка');
      await _ctrl(t, LogicalKeyboardKey.enter);
      expect(_body, findsNothing);
      await _find(t, 'План семинара');
      expect(_key('lab-create-query'), findsNothing);
      await _ctrl(t, LogicalKeyboardKey.enter);
      expect(f.project['notes'], hasLength(3));
      active['readOnly'] = false;
      f.second['readonly'] = true;
      await _find(t, 'Елка');
      await _ctrl(t, LogicalKeyboardKey.enter);
      expect(_body, findsNothing);
      expect(f.commits, 0);
      await t.pumpWidget(const SizedBox());
    },
  );

  testWidgets(
    'Arrow navigation keeps the chosen result in the viewport at 150% and never creates an extra note',
    (t) async {
      final f = _Fixture();
      final items = f.project['notes'] as List<JsonObject>;
      for (int i = 0; i < 120; i++) {
        items.add({'id': 'r$i', 'title': 'Черновик $i', 'body': 'Глава $i'});
      }
      await f.show(t, width: 800, scale: 1.5);
      await _find(t, 'глава');
      for (int i = 0; i < 22; i++) {
        await t.sendKeyEvent(LogicalKeyboardKey.arrowDown);
        await t.pump();
      }
      expect(_key('lab-hit-r22').hitTestable(), findsOneWidget);
      await _ctrl(t, LogicalKeyboardKey.enter);
      expect(f.current['id'], 'r22');
      expect(_controller(t, _body).selection.textInside('Глава 22'), 'Глава');
      expect(items, hasLength(123));
      await t.pumpWidget(const SizedBox());
    },
  );

  testWidgets(
    'Same-note jump uses the unsaved draft and never replaces an active composition',
    (t) async {
      final f = _Fixture();
      await f.show(t);
      await _ctrl(t, LogicalKeyboardKey.keyE);
      f.fail = true;
      await t.enterText(_body, 'Изменённый черновик с примечанием');
      await _find(t, 'примечание');
      final search = _controller(t, _search);
      search.value = search.value.copyWith(
        composing: const TextRange(start: 0, end: 3),
      );
      await t.sendKeyEvent(LogicalKeyboardKey.arrowDown);
      await t.pump();
      expect(_key('lab-match-strip'), findsNothing);
      search.clearComposing();
      await _ctrl(t, LogicalKeyboardKey.enter);
      final ctrl = _controller(t, _body);
      expect(ctrl.selection.textInside(ctrl.text), 'примечание');
      expect(f.current['body'], 'См. [[Смета]]');
      f.fail = false;
      await _ctrl(t, LogicalKeyboardKey.enter);
      expect(f.current['body'], 'Изменённый черновик с примечанием');
      await t.pumpWidget(const SizedBox());
    },
  );
}
