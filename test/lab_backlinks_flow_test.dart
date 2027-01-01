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
final _button = _key('lab-backlinks');
final _query = _key('backlink-query');
final _paragraph = _key('linked-paragraph');
final _body = _key('note-body-input');
Finder _row(int line, {String id = 'plan', String project = 'press'}) =>
    find.byKey(
      ValueKey<(String, Object?, Object?, int)>((
        'backlink',
        project,
        id,
        line,
      )),
    );

Future<void> _press(
  WidgetTester t,
  LogicalKeyboardKey key, {
  bool ctrl = false,
  bool shift = false,
  bool alt = false,
}) async {
  final modifiers = [
    if (ctrl) LogicalKeyboardKey.controlLeft,
    if (shift) LogicalKeyboardKey.shiftLeft,
    if (alt) LogicalKeyboardKey.altLeft,
  ];
  for (final mod in modifiers) {
    await t.sendKeyDownEvent(mod);
  }
  await t.sendKeyEvent(key);
  for (final mod in modifiers.reversed) {
    await t.sendKeyUpEvent(mod);
  }
  await t.pumpAndSettle();
}

Future<void> _open(WidgetTester t) =>
    _press(t, LogicalKeyboardKey.keyB, ctrl: true, shift: true);
Future<void> _tap(WidgetTester t, Finder f) async {
  await t.tap(f);
  await t.pumpAndSettle();
}

TextEditingController _editor(WidgetTester t) =>
    t.widget<TextField>(_body).controller!;

class _TestStore extends Fake implements WorkspaceStore {
  @override
  final document = VectorDocument.decode('{"projects":[],"tasks":[]}');
  final events = StreamController<void>.broadcast();
  @override
  Stream<void> get changes => events.stream;
}

class _Book {
  final project = createProject(
    title: 'Издательство',
    color: '#87b9a2',
    stages: false,
  );
  final target = <String, dynamic>{
    'id': 'proof',
    'title': 'Цветопроба',
    'body': 'Проверить два образца.',
  };
  final first = <String, dynamic>{
    'id': 'plan',
    'title': 'План выпуска',
    'folderId': 'print',
    'body': [
      ...List.filled(70, 'Иллюстрация'),
      'См. [[Цветопроба]] перед печатью.\n\nЗаказать [[note:press:proof|ещё два оттиска]].',
      ...List.filled(32, 'Макет'),
    ].join('\r\n'),
  };
  final second = <String, dynamic>{
    'id': 'cover',
    'title': 'План выпуска',
    'folderId': 'design',
    'body': 'Финал [[Цветопроба]]',
  };
  late JsonObject current = target;
  bool fail = false;
  int commits = 0;
  Completer<bool>? gate;
  _Book() {
    project['id'] = 'press';
    project['notes'] = <JsonObject>[target, first, second];
    project['labFolders'] = [
      <String, dynamic>{'id': 'print', 'name': 'Типография'},
      <String, dynamic>{'id': 'design', 'name': 'Дизайн', 'parentId': 'print'},
    ];
  }
  Future<void> show(
    WidgetTester t, {
    double width = 1280,
    double scale = 1,
    ValueChanged<LabBacklinkRequest>? onJump,
    WorkspaceStore? store,
  }) async {
    t.view.devicePixelRatio = 1;
    t.view.physicalSize = Size(width, 650);
    addTearDown(t.view.resetPhysicalSize);
    addTearDown(t.view.resetDevicePixelRatio);
    await t.pumpWidget(
      MaterialApp(
        builder: (ctx, child) => MediaQuery(
          data: MediaQuery.of(ctx)
              .copyWith(textScaler: TextScaler.linear(scale)),
          child: child!,
        ),
        home: Scaffold(
          body: StatefulBuilder(
            builder: (ctx, update) => ProjectNotes(
              store: store,
              project: project,
              current: current,
              projects: [project],
              tasks: const [],
              select: (id) => update(
                () =>
                    current = project['notes'].firstWhere((n) => n['id'] == id),
              ),
              openNote: (_, _) => failUnexpected(),
              openTarget: (_) => failUnexpected(),
              openBacklink: onJump,
              commit: (apply, rollback) async {
                commits++;
                apply();
                final ok = gate == null ? !fail : await gate!.future;
                if (!ok) rollback();
                if (ctx.mounted) update(() {});
                return ok;
              },
            ),
          ),
        ),
      ),
    );
    await t.pumpAndSettle();
  }

  Never failUnexpected() => throw StateError('Unexpected destination');
}

void main() {
  testWidgets(
    'Deleting a link target keeps the reference and the Undo action',
    (t) async {
      final book = _Book();
      const text = 'Заказать [[note:press:proof|оттиски]]';
      book.first['body'] = text;
      await book.show(t);
      await _tap(t, find.byTooltip('Ещё'));
      await _tap(t, find.text('Удалить заметку'));
      expect(book.current, same(book.first));
      expect(find.text('оттиски'), findsOneWidget);
      expect(
        find.ancestor(
          of: find.text('оттиски'),
          matching: find.byWidgetPredicate(
            (w) =>
                w is Semantics &&
                w.properties.hint == 'Заметка недоступна · Ссылка сохранена',
          ),
        ),
        findsOneWidget,
      );
      await _tap(t, find.text('оттиски'));
      expect(book.current, same(book.first));
      await _press(t, LogicalKeyboardKey.keyE, ctrl: true);
      await t.showKeyboard(_body);
      _editor(t).selection = const TextSelection.collapsed(offset: 23);
      await t.pumpAndSettle();
      expect(
        find.text('Заметка недоступна · Ссылка сохранена'),
        findsOneWidget,
      );
      await _press(t, LogicalKeyboardKey.f12);
      expect(book.current, same(book.first));
      await _tap(t, find.text('Отменить'));
      expect(book.project['notes'], contains(same(book.target)));
      expect(book.first['body'], text);
      await t.showKeyboard(_body);
      await _press(t, LogicalKeyboardKey.f12);
      expect(book.current, same(book.target));
      await t.pumpWidget(const SizedBox());
    },
  );

  for (final change in ['permission', 'reused id']) {
    testWidgets('Undo cannot reinsert a deleted note after $change changes', (
      t,
    ) async {
      final book = _Book();
      await book.show(t);
      await _tap(t, find.byTooltip('Ещё'));
      await _tap(t, find.text('Удалить заметку'));
      if (change == 'permission') {
        book.project['readOnly'] = true;
      } else {
        book.project['notes'].add(<String, dynamic>{
          ...book.target,
          'title': 'Другой оттиск',
        });
      }
      await _tap(t, find.text('Отменить'));
      expect(book.project['notes'], isNot(contains(same(book.target))));
      expect(book.commits, 1);
      await t.pumpWidget(const SizedBox());
    });
  }

  testWidgets(
    'Composer shows same-folder alternatives, Esc and Tab, skips examples and external links',
    (t) async {
      final book = _Book();
      book.second['folderId'] = 'print';
      await book.show(t, width: 800, scale: 1.5);
      await _press(t, LogicalKeyboardKey.keyE, ctrl: true);
      final option = find.text('Заметка · План выпуска');
      for (final s in [
        '`[[План',
        '~~~\n[[План',
        '![[План',
        r'\[[План',
        '[[План выпуска]]',
        '[[https://example.invalid]]',
      ]) {
        await t.enterText(_body, s);
        await t.pumpAndSettle();
        expect(option, findsNothing, reason: s);
        expect(_key('lab-link-open'), findsNothing);
        expect(_editor(t).text, s);
      }
      await t.enterText(_body, '[[План');
      await t.pumpAndSettle();
      expect(option, findsNWidgets(2));
      expect(
        find.bySemanticsLabel(
          RegExp('План выпуска · Издательство / Типография · plan'),
        ),
        findsOneWidget,
      );
      expect(
        find.bySemanticsLabel(
          RegExp('План выпуска · Издательство / Типография · cover'),
        ),
        findsOneWidget,
      );
      await _press(t, LogicalKeyboardKey.escape);
      expect(option, findsNothing);
      expect(_editor(t).text, '[[План');
      await t.enterText(_body, '[[План в');
      await t.pumpAndSettle();
      const ambiguous = '[[План выпуска]]';
      await t.enterText(_body, ambiguous);
      _editor(t).selection = TextSelection.collapsed(
        offset: ambiguous.length - 2,
      );
      await _press(t, LogicalKeyboardKey.tab);
      expect(_editor(t).text, ambiguous);
      expect(option, findsNothing);
      await t.enterText(_body, 'Здесь [[План в');
      await _press(t, LogicalKeyboardKey.arrowUp);
      await _press(t, LogicalKeyboardKey.tab);
      expect(_editor(t).text, 'Здесь [[note:press:cover|План выпуска]]');
      expect(option, findsNothing);
      final open = _key('lab-link-open');
      await _press(t, LogicalKeyboardKey.tab);
      expect(t.widget<InkWell>(open).focusNode!.hasFocus, isTrue);
      await _press(t, LogicalKeyboardKey.enter);
      expect(book.current, same(book.second));
      await t.pumpWidget(const SizedBox());
    },
  );

  testWidgets(
    'Failed save leaves the source intact. A different paragraph does not inherit the caret',
    (t) async {
      final book = _Book();
      book.current = book.first;
      await book.show(t);
      await _press(t, LogicalKeyboardKey.keyE, ctrl: true);
      const draft =
          'Сначала [[note:proof|цвета]]\nПотом [[note:press:proof|пробный оттиск]]';
      book.fail = true;
      await t.enterText(_body, draft);
      await _press(t, LogicalKeyboardKey.f12);
      expect(book.current, same(book.first));
      expect(_editor(t).text, draft);
      expect(_editor(t).selection.extentOffset, draft.length);
      expect(book.first['body'], isNot(draft));
      book.fail = false;
      await _press(t, LogicalKeyboardKey.f12);
      expect(book.current, same(book.target));
      expect(book.first['body'], draft);
      await _open(t);
      await _tap(t, _row(0));
      expect(book.current, same(book.first));
      expect(_body, findsNothing);
      expect(_paragraph, findsOneWidget);
      await t.pumpWidget(const SizedBox());
    },
  );

  testWidgets(
    'Autosave preserves the active filter. Revocation hides source context while the picker is open',
    (t) async {
      final book = _Book();
      final store = _TestStore();
      addTearDown(store.events.close);
      store.document.data['projects'].add(book.project);
      await book.show(t, store: store);
      await _open(t);
      await t.enterText(_query, 'оттиска');
      await t.pumpAndSettle();
      book.target['body'] = 'Новая версия';
      store.events.add(null);
      await t.pumpAndSettle();
      expect(t.widget<TextField>(_query).controller!.text, 'оттиска');
      expect(_row(72), findsOneWidget);
      book.first['archived'] = true;
      store.events.add(null);
      await t.pumpAndSettle();
      expect(_row(72), findsNothing);
      expect(find.textContaining('ничего не найдено'), findsOneWidget);
      await _press(t, LogicalKeyboardKey.escape);
      expect(book.current, same(book.target));
      await t.pumpWidget(const SizedBox());
    },
  );

  testWidgets('A composing query does not navigate on Enter', (t) async {
    final book = _Book();
    await book.show(t);
    await _open(t);
    final ctrl = t.widget<TextField>(_query).controller!;
    ctrl.value = const TextEditingValue(
      text: 'за',
      selection: TextSelection.collapsed(offset: 2),
      composing: TextRange(start: 0, end: 2),
    );
    await _press(t, LogicalKeyboardKey.enter);
    expect(book.current, same(book.target));
    expect(_query, findsOneWidget);
    await t.pumpWidget(const SizedBox());
  });

  for (final size in [(800.0, 1.0), (1440.0, 1.25), (1919.0, 1.5)]) {
    testWidgets(
      'Keyboard selects the second paragraph and Ctrl+E opens the correct raw line $size',
      (t) async {
        final book = _Book();
        await book.show(t, width: size.$1, scale: size.$2);
        expect(find.bySemanticsLabel(RegExp('Ссылки сюда · 2')), findsWidgets);
        await _open(t);
        expect(_query, findsOneWidget);
        expect(find.textContaining('Заметок · 2'), findsOneWidget);
        expect(find.text('Строка 73'), findsOneWidget);
        await _press(t, LogicalKeyboardKey.arrowDown);
        await _press(t, LogicalKeyboardKey.enter);
        expect(book.current, same(book.first));
        expect(_paragraph.hitTestable(), findsOneWidget);
        expect(t.getTopLeft(_paragraph).dy, lessThan(215));
        expect(
          find.descendant(
            of: _paragraph,
            matching: find.text('ещё два оттиска'),
          ),
          findsOneWidget,
        );
        await _press(t, LogicalKeyboardKey.keyE, ctrl: true);
        expect(
          _editor(t).selection.start,
          book.first['body'].indexOf('Заказать'),
        );
        expect(book.commits, 0);
        await t.pumpWidget(const SizedBox());
      },
    );
  }

  testWidgets(
    'Alias and nested folder filters disambiguate equal titles, clearing and escaping do not navigate',
    (t) async {
      final book = _Book();
      await book.show(t);
      await _tap(t, _button);
      for (final (q, line, id) in [
        ('ЕЩЕ', 72, 'plan'),
        ('Дизайн', 0, 'cover'),
        ('выпуска', 70, 'plan'),
      ]) {
        await t.enterText(_query, q);
        await t.pumpAndSettle();
        expect(_row(line, id: id), findsOneWidget);
        if (q != 'выпуска') {
          expect(find.textContaining('Абзацев · 1'), findsOneWidget);
        }
      }
      await t.enterText(_query, 'не совпадает');
      await t.pumpAndSettle();
      expect(find.textContaining('ничего не найдено'), findsOneWidget);
      await _press(t, LogicalKeyboardKey.enter);
      expect(_query, findsOneWidget);
      await _press(t, LogicalKeyboardKey.escape);
      expect(book.current, same(book.target));
      await t.pumpWidget(const SizedBox());
    },
  );

  testWidgets(
    'Mouse and Shift+F10 menus act on their row. Ctrl+Enter requests separate tab',
    (t) async {
      final book = _Book();
      final actions = <LabBacklinkRequest>[];
      await book.show(t, onJump: actions.add);
      await _tap(t, _button);
      await t.tap(
        _row(0, id: 'cover'),
        buttons: kSecondaryMouseButton,
        kind: PointerDeviceKind.mouse,
      );
      await t.pumpAndSettle();
      await _tap(t, find.text('Открыть в отдельной вкладке'));
      expect(actions.single.source.note, same(book.second));
      expect(actions.single.separate, isTrue);
      await _open(t);
      await _press(t, LogicalKeyboardKey.arrowDown);
      await _press(t, LogicalKeyboardKey.f10, shift: true);
      await _tap(t, find.text('К упоминанию'));
      expect(actions.last.row.line, 72);
      expect(actions.last.separate, isFalse);
      await _open(t);
      await _press(t, LogicalKeyboardKey.enter, ctrl: true);
      expect(actions, hasLength(3));
      expect(actions.last.row.line, 70);
      expect(actions.last.separate, isTrue);
      await t.pumpWidget(const SizedBox());
    },
  );

  testWidgets(
    'Read-only source can be read from the footer and cannot be edited',
    (t) async {
      final book = _Book();
      book.first['readOnly'] = true;
      await book.show(t, width: 800);
      await _tap(t, find.text('План выпуска').at(2));
      expect(book.current, same(book.first));
      expect(_paragraph.hitTestable(), findsOneWidget);
      await _press(t, LogicalKeyboardKey.keyE, ctrl: true);
      expect(_body, findsNothing);
      expect(book.commits, 0);
      await t.pumpWidget(const SizedBox());
    },
  );

  testWidgets(
    'Empty panel explains how to link, inaccessible titles and content stay private',
    (t) async {
      final book = _Book();
      book.first['hidden'] = true;
      book.second['archived'] = true;
      await book.show(t);
      expect(find.text('Ссылки сюда'), findsNothing);
      await _tap(t, _button);
      expect(find.textContaining('В других заметках пока нет'), findsOneWidget);
      expect(find.text('Строка 71'), findsNothing);
      expect(_query, findsNothing);
      await _press(t, LogicalKeyboardKey.escape);
      expect(book.commits, 0);
      await t.pumpWidget(const SizedBox());
    },
  );

  for (final action in ['membership', 'identity', 'rewrite', 'hidden']) {
    testWidgets('An open backlink cannot follow a stale $action', (t) async {
      final book = _Book();
      await book.show(t);
      await _open(t);
      switch (action) {
        case 'membership':
          (book.project['members'] as List).clear();
        case 'identity':
          book.project['notes'][1] = <String, dynamic>{...book.first};
        case 'rewrite':
          book.first['body'] = 'Новая строка\n${book.first['body']}';
        case 'hidden':
          book.first['hidden'] = true;
      }
      await _press(t, LogicalKeyboardKey.enter);
      expect(book.current, same(book.target));
      expect(
        find.textContaining('Ссылка или доступ изменились'),
        findsOneWidget,
      );
      expect(book.commits, 0);
      await t.pumpWidget(const SizedBox());
    });
  }

  testWidgets(
    'Opening, filtering, Escape and a failed save keep the editor and draft intact',
    (t) async {
      final book = _Book()..fail = true;
      await book.show(t);
      await _press(t, LogicalKeyboardKey.keyE, ctrl: true);
      await t.enterText(_body, 'Черновик 🖨');
      final editor = _editor(t);
      editor.selection = const TextSelection(baseOffset: 1, extentOffset: 4);
      await _open(t);
      await t.enterText(_query, 'типография');
      await _press(t, LogicalKeyboardKey.escape);
      expect(_editor(t), same(editor));
      expect(editor.selection.textInside(editor.text), 'ерн');
      await _open(t);
      await _press(t, LogicalKeyboardKey.enter);
      expect(book.current, same(book.target));
      expect(_editor(t).text, 'Черновик 🖨');
      expect(book.target['body'], 'Проверить два образца.');
      expect(find.text('Ошибка сохранения'), findsOneWidget);
      await t.pumpWidget(const SizedBox());
    },
  );

  testWidgets('Deletion during pending draft commit cancels the jump', (
    t,
  ) async {
    final book = _Book()..gate = Completer<bool>();
    await book.show(t);
    await _press(t, LogicalKeyboardKey.keyE, ctrl: true);
    await t.enterText(_body, 'Сохранить это');
    await _open(t);
    await _press(t, LogicalKeyboardKey.enter);
    expect(book.commits, 1);
    book.project['notes'].remove(book.first);
    book.gate!.complete(true);
    await t.pumpAndSettle();
    expect(book.current, same(book.target));
    expect(book.target['body'], 'Сохранить это');
    expect(_editor(t).text, 'Сохранить это');
    await t.pumpWidget(const SizedBox());
  });

  testWidgets(
    'Arrow navigation scrolls through a lazy list at 150 percent text size',
    (t) async {
      final book = _Book();
      book.first['body'] = List.generate(
        200,
        (i) => 'Глава $i [[Цветопроба]]',
      ).join('\n');
      await book.show(t, width: 800, scale: 1.5);
      await _open(t);
      expect(_row(128), findsNothing);
      for (int i = 0; i < 27; i++) {
        await t.sendKeyEvent(LogicalKeyboardKey.arrowDown);
        await t.pump();
      }
      expect(_row(27).hitTestable(), findsOneWidget);
      await _press(t, LogicalKeyboardKey.enter);
      expect(_paragraph.hitTestable(), findsOneWidget);
      expect(
        find.descendant(of: _paragraph, matching: find.text('Цветопроба')),
        findsOneWidget,
      );
      await t.pumpWidget(const SizedBox());
    },
  );

  testWidgets(
    'Real workspace reuses a cross-project tab, returns to draft, survives reopen and double import',
    (t) async {
      t.view.devicePixelRatio = 1;
      t.view.physicalSize = const Size(1440, 900);
      addTearDown(t.view.resetPhysicalSize);
      addTearDown(t.view.resetDevicePixelRatio);
      final root = (await t.runAsync(
        () => Directory.systemTemp.createTemp('vector-links-'),
      ))!;
      final dir = Directory.fromUri(root.uri.resolve('data/'));
      var store = (await t.runAsync(() => WorkspaceStore.open(dir)))!;
      final book = _Book();
      final other = createProject(
        title: 'Каталог',
        color: '#87b9a2',
        stages: false,
      );
      other['id'] = 'other';
      final foreign = <String, dynamic>{
        'id': 'plan',
        'title': 'План выпуска',
        'body': 'Глава\n\nСравнить [[note:press:proof|образцы]] с макетом.',
      };
      other['notes'] = <JsonObject>[foreign];
      final bytes = Uint8List.fromList([0, 5, 17, 99, 128, 255]);
      book.project['attachments'] = <JsonObject>[
        makeAttachment(
          id: 'file',
          name: 'Макет.pdf',
          bytes: bytes,
          folder: 'print',
          order: 10,
        ),
      ];
      final data = store.document.data;
      data['projects'].addAll([book.project, other]);
      final space = data['activeWs'];
      store.localTabs[space] = <String, dynamic>{
        'active': 0,
        'tabs': [
          for (final path in ['press/proof', 'other/plan'])
            {
              'position': 0,
              'history': [
                {'page': 'note', 'id': path},
              ],
            },
        ],
        'appearance': {'theme': 'aura', 'compact': true},
      };
      ProjectNotes lab() => t.widget<ProjectNotes>(find.byType(ProjectNotes));
      Future<void> start() async {
        await t.pumpWidget(MyApp(store: store, enableAutomaticUpdates: false));
        await t.pumpAndSettle();
      }

      const draft = 'Проверить [[file:file|Макет.pdf]] и образцы.';
      try {
        await start();
        await _press(t, LogicalKeyboardKey.keyE, ctrl: true);
        await t.enterText(_body, draft);
        final ctrl = _editor(t);
        await _open(t);
        await t.enterText(_query, 'каталог');
        await t.pumpAndSettle();
        expect(_row(2, id: 'plan', project: 'other'), findsOneWidget);
        await _press(t, LogicalKeyboardKey.enter, ctrl: true);
        for (int i = 0; i < 240 && lab().current != foreign; i++) {
          await t.runAsync(
            () => Future<void>.delayed(const Duration(milliseconds: 20)),
          );
          await t.pump(const Duration(milliseconds: 16));
        }
        await t.pumpAndSettle();
        expect(lab().current, same(foreign));
        expect(lab().project, same(other));
        expect(_paragraph.hitTestable(), findsOneWidget);
        expect(store.localTabs[space]['tabs'], hasLength(2));
        await _press(t, LogicalKeyboardKey.arrowLeft, alt: true);
        expect(lab().current, same(book.target));
        expect(_editor(t), same(ctrl));
        expect(ctrl.text, draft);
        await _open(t);
        await _press(t, LogicalKeyboardKey.enter, ctrl: true);
        expect(lab().current, same(book.first));
        expect(store.localTabs[space]['tabs'], hasLength(3));
        await t.runAsync(store.saveTabs);
        await t.pumpWidget(const SizedBox());
        store = (await t.runAsync(() async {
          await store.close();
          return WorkspaceStore.open(dir);
        }))!;
        await start();
        expect(lab().current!['id'], 'plan');
        expect(lab().project['id'], 'press');
        expect(_paragraph, findsNothing);
        expect(store.localTabs[space]['tabs'], hasLength(3));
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
            final projects = copy.document.data['projects'] as List;
            expect(projects, hasLength(2));
            final p = projects.singleWhere((p) => p['id'] == 'press');
            expect(p['notes'], hasLength(3));
            expect(p['notes'][0]['body'], draft);
            expect(p['notes'][1]['body'], book.first['body']);
            expect(attachmentBytes(p['attachments'].single), bytes);
            final source = projects
                .singleWhere((p) => p['id'] == 'other')['notes']
                .single;
            expect(source['body'], foreign['body']);
            expect(source['id'], foreign['id']);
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
}
