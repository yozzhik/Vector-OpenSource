import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:file_selector_platform_interface/file_selector_platform_interface.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:vector/app/search/search_entries.dart';
import 'package:vector/data/note_history.dart';
import 'package:vector/core/save_change.dart';
import 'package:vector/data/vector_document.dart';
import 'package:vector/data/workspace_store.dart';
import 'package:vector/domain/note_links.dart';
import 'package:vector/features/notes/project_notes.dart';

const original = '## Запись\nПрежняя фраза [[Берег]]';
const seed =
    '{"projects":[{"id":"p","title":"Город","notes":[{"id":"n","title":"Маршрут","body":"## Запись\\nПрежняя фраза [[Берег]]"},{"id":"m","title":"Берег","body":"Вода"}]}],"tasks":[]}';

class _Store extends Fake implements WorkspaceStore {
  @override
  final document = VectorDocument.decode(seed);
  @override
  Stream<void> get changes => const Stream.empty();
}

class _PendingChooser extends FileSelectorPlatform {
  bool called = false;
  final picked = Completer<List<XFile>>();
  @override
  Future<List<XFile>> openFiles({
    List<XTypeGroup>? acceptedTypeGroups,
    String? initialDirectory,
    String? confirmButtonText,
  }) {
    called = true;
    return picked.future;
  }
}

void main() {
  testWidgets(
    'A pending picker cannot attach to a different project or a replacement document with the same IDs',
    (t) async {
      final old = FileSelectorPlatform.instance;
      final chooser = _PendingChooser();
      FileSelectorPlatform.instance = chooser;
      addTearDown(() => FileSelectorPlatform.instance = old);
      final store = _Store();
      final data = store.document.data;
      final JsonObject a = data['projects'].first;
      final JsonObject b = jsonDecode(jsonEncode(a))..['id'] = 'other';
      data['projects'].add(b);
      var project = a;
      var writes = 0;
      late StateSetter update;
      await t.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: StatefulBuilder(
              builder: (_, set) {
                update = set;
                return ProjectNotes(
                  store: store,
                  project: project,
                  current: project['notes'][0],
                  projects: [a, b],
                  tasks: const [],
                  select: (_) {},
                  openNote: (_, _) {},
                  openTarget: (_) {},
                  commit: (change, rollback) async {
                    writes++;
                    change();
                    return true;
                  },
                );
              },
            ),
          ),
        ),
      );
      await t.pumpAndSettle();
      await t.tap(find.text('Редактировать'));
      await t.pumpAndSettle();
      await t.tap(find.byTooltip('Прикрепить к заметке · Ctrl+Shift+U'));
      await t.pump();
      expect(chooser.called, isTrue);
      update(() => project = b);
      await t.pumpAndSettle();
      chooser.picked.complete([XFile('never-read.txt')]);
      await t.pumpAndSettle();
      expect(writes, 0);
      for (final p in [a, b]) {
        expect(p['notes'].first['body'], original);
        expect(p['attachments'] ?? [], isEmpty);
      }
      expect(find.text('Редактировать'), findsOneWidget);
      await t.pumpWidget(const SizedBox());
    },
  );

  test(
    'Blocked disk rolls back the restored body and checkpoint together',
    () async {
      final root = await Directory.systemTemp.createTemp(
        'vector-failed-restore-',
      );
      final file = File.fromUri(root.uri.resolve('workspace.json'));
      await file.writeAsString(seed);
      final store = await WorkspaceStore.open(root);
      addTearDown(() async {
        await store.close();
        await root.delete(recursive: true);
      });
      final JsonObject n = store.document.data['projects'][0]['notes'][0];
      NoteHistory().write(n, 'Текущий текст');
      await store.save();
      final saved = await file.readAsString();
      final blocked = Directory.fromUri(root.uri.resolve('workspace.json.tmp'));
      await blocked.create();
      final rollback = NoteHistory().write(n, original, restore: true);
      expect(await saveOrRollback(store, rollback), isA<FileSystemException>());
      expect(n['body'], 'Текущий текст');
      expect(NoteHistory.entries(n).single.body, original);
      expect(await file.readAsString(), saved);
      await blocked.delete();
      NoteHistory().write(n, original, restore: true);
      await store.save();
      expect(NoteHistory.entries(n).first.body, 'Текущий текст');
    },
  );

  testWidgets('Another open editor must finish its draft before restore', (
    t,
  ) async {
    t.view.devicePixelRatio = 1;
    t.view.physicalSize = const Size(1600, 760);
    addTearDown(t.view.resetPhysicalSize);
    addTearDown(t.view.resetDevicePixelRatio);
    t.testTextInput.register();
    final store = _Store();
    final JsonObject p = store.document.data['projects'][0], n = p['notes'][0];
    NoteHistory().write(n, 'Сохранено');
    final editors = <Object>{};
    Widget tab() => Expanded(
      child: ProjectNotes(
        store: store,
        project: p,
        current: n,
        projects: [p],
        tasks: const [],
        select: (_) {},
        openNote: (_, _) {},
        openTarget: (_) {},
        openEditors: editors,
        registerFlush: (owner, flush) =>
            flush == null ? editors.remove(owner) : editors.add(owner),
        commit: (change, rollback) async {
          change();
          rollback();
          return false;
        },
      ),
    );
    await t.pumpWidget(
      MaterialApp(
        home: Scaffold(body: Row(children: [tab(), tab()])),
      ),
    );
    await t.tap(find.text('Редактировать').first);
    await t.pumpAndSettle();
    final body = find.byKey(const ValueKey('note-body-input'));
    await t.enterText(body, 'Оставить черновик');
    await t.tap(find.byTooltip('История версий · Ctrl+Shift+H'));
    await t.pumpAndSettle();
    expect(find.textContaining('Заметка открыта для правки'), findsOneWidget);
    expect(find.text('Восстановить'), findsNothing);
    expect(n['body'], 'Сохранено');
    expect(t.widget<TextField>(body).controller!.text, 'Оставить черновик');
    await t.pumpWidget(const SizedBox());
  });

  test('One session checkpoints the initial text, boundary, no-op, limit and rollback', () {
    final n = <String, dynamic>{'id': 'n', 'body': '0', 'title': 'Заметка'};
    final edit = NoteHistory();
    final initial = {...n};
    edit.write(n, '1', now: 1)();
    expect(n, initial);
    edit.write(n, '1', now: 1);
    edit.write(n, '2', now: 300000);
    expect(NoteHistory.entries(n).single.body, '0');
    edit.write(n, '3', now: 300001);
    edit.write(n, '3', title: 'Другое название', now: 310000);
    expect(NoteHistory.entries(n).map((r) => r.body), ['2', '0']);
    for (int i = 4; i <= 20; i++) {
      NoteHistory().write(n, '$i', now: 310000 + i);
    }
    final entries = NoteHistory.entries(n);
    expect(entries.length, 12);
    expect(entries.first.body, '19');
    expect(entries.last.body, '8');
    final before = jsonEncode(n);
    final rollback = NoteHistory().write(n, '9', restore: true);
    expect(NoteHistory.entries(n).first.beforeRestore, isTrue);
    rollback();
    expect(jsonEncode(n), before);
  });
  test('Restart, restore twice, search, incoming wiki link, local history excluded from export', () async {
    final root = await Directory.systemTemp.createTemp('vector-text-history-');
    final dir = Directory.fromUri(root.uri.resolve('data/'));
    await dir.create();
    await File.fromUri(dir.uri.resolve('workspace.json')).writeAsString(seed);
    var store = await WorkspaceStore.open(dir);
    addTearDown(() async {
      await store.close();
      await root.delete(recursive: true);
    });
    JsonObject project() => store.document.data['projects'][0];
    JsonObject note() => project()['notes'][0];
    bool found(String text) => filterSearchEntries(
      searchEntries(store.document.data),
      text,
    ).any((e) => e.noteId == 'n');
    NoteHistory().write(note(), 'Локальная замена', title: 'Новое имя');
    await store.save();
    await store.close();
    store = await WorkspaceStore.open(dir);
    expect(found('Прежняя фраза'), isFalse);
    expect(found('замена'), isTrue);
    final saved = NoteHistory.entries(note()).single;
    expect(saved.body, original);
    NoteHistory().write(note(), saved.body, restore: true);
    await store.save();
    expect(found('Прежняя фраза'), isTrue);
    expect(found('замена'), isFalse);
    expect(
      NoteLinks([project()])
          .incoming(project(), project()['notes'][1])
          .single
          .note,
      same(note()),
    );
    expect(note()['title'], 'Новое имя');
    final ws = store.document.data['activeWs'];
    await store.selectSpace('other', createName: 'Вторая');
    final file = File.fromUri(root.uri.resolve('copy.json'));
    await store.exportFile(file);
    expect(await file.readAsString(), isNot(contains('Локальная замена')));
    await store.selectSpace(ws);
    await store.exportFile(file);
    expect(await file.readAsString(), isNot(contains(NoteHistory.field)));
    await store.importFile(file);
    final second = NoteHistory.entries(note()).first;
    expect(second.body, 'Локальная замена');
    NoteHistory().write(note(), second.body, restore: true);
    await store.save();
    await store.close();
    store = await WorkspaceStore.open(dir);
    expect(note()['body'], 'Локальная замена');
    expect(NoteHistory.entries(note()).first.body, original);
  });

  test(
    'Review is bound to the exact workspace, project, membership and text',
    () {
      final data = VectorDocument.decode(seed).data;
      final JsonObject p = data['projects'][0], n = p['notes'][0];
      final review = NoteHistoryReview(data, p, n);
      expect(review.current(data), isTrue);
      expect(review.current({...data}), isFalse);
      p['members'] = [];
      expect(review.current(data), isFalse);
      p['members'] = ['me'];
      p['notes'].add({...n});
      expect(review.current(data), isFalse);
      p['notes'].removeLast();
      n['body'] = 'Внешняя правка';
      expect(review.current(data), isFalse);
    },
  );
  for (final size in [const Size(1440, 900), const Size(800, 650)]) {
    testWidgets(
      'Autosave, draft, history, Esc, denied access, rollback and restore $size',
      (t) async {
        t.view.devicePixelRatio = 1;
        t.view.physicalSize = size;
        addTearDown(t.view.resetPhysicalSize);
        addTearDown(t.view.resetDevicePixelRatio);
        t.testTextInput.register();
        final store = _Store();
        final JsonObject p = store.document.data['projects'][0],
            n = p['notes'][0];
        var fail = false;
        int writes = 0;
        final openEditors = <Object>{};
        await t.pumpWidget(
          MaterialApp(
            theme: ThemeData.dark(),
            home: Scaffold(
              body: StatefulBuilder(
                builder: (context, update) => MediaQuery(
                  data: MediaQuery.of(context)
                      .copyWith(disableAnimations: true),
                  child: ProjectNotes(
                    store: store,
                    project: p,
                    current: n,
                    projects: [p],
                    tasks: const [],
                    select: (_) {},
                    openNote: (_, _) {},
                    openTarget: (_) {},
                    openEditors: openEditors,
                    registerFlush: (owner, flush) => flush == null
                        ? openEditors.remove(owner)
                        : openEditors.add(owner),
                    commit: (change, rollback) async {
                      writes++;
                      change();
                      if (fail) rollback();
                      update(() {});
                      return !fail;
                    },
                  ),
                ),
              ),
            ),
          ),
        );
        Future<void> tap(Finder f) async {
          await t.tap(f);
          await t.pumpAndSettle();
        }

        Future<void> history() async {
          await t.sendKeyDownEvent(LogicalKeyboardKey.controlLeft);
          await t.sendKeyDownEvent(LogicalKeyboardKey.shiftLeft);
          await t.sendKeyEvent(LogicalKeyboardKey.keyH);
          await t.sendKeyUpEvent(LogicalKeyboardKey.shiftLeft);
          await t.sendKeyUpEvent(LogicalKeyboardKey.controlLeft);
          await t.pumpAndSettle();
        }

        final button = find.byTooltip('История версий · Ctrl+Shift+H');
        final restore = find.text('Восстановить');
        await tap(button);
        expect(find.textContaining('Прошлых версий пока нет'), findsOneWidget);
        await tap(find.text('Закрыть'));
        await tap(find.text('Редактировать'));
        final body = find.byKey(const ValueKey('note-body-input'));
        await t.enterText(body, 'правка');
        await history();
        expect(restore, findsNothing);
        expect(t.widget<TextField>(body).controller!.text, 'правка');
        expect(writes, 0);
        await t.pump(const Duration(milliseconds: 1100));
        await t.pumpAndSettle();
        await t.enterText(body, 'вторая');
        await t.pump(const Duration(milliseconds: 1100));
        await t.pumpAndSettle();
        await tap(find.text('Готово'));
        expect(writes, 2);
        expect(NoteHistory.entries(n).single.body, original);
        await history();
        expect(
          t
              .widget<SelectableText>(
                find.descendant(
                  of: find.byType(Dialog),
                  matching: find.byType(SelectableText),
                ),
              )
              .data,
          original,
        );
        await t.sendKeyEvent(LogicalKeyboardKey.escape);
        await t.pumpAndSettle();
        expect(writes, 2);
        await tap(button);
        p['members'] = [];
        await tap(restore);
        expect(writes, 2);
        p['members'] = ['me'];
        await tap(button);
        fail = true;
        await tap(restore);
        expect(n['body'], 'вторая');
        expect(NoteHistory.entries(n).length, 1);
        fail = false;
        await tap(button);
        await tap(restore);
        expect(n['body'], original);
        expect(NoteHistory.entries(n).first.body, 'вторая');
        await t.pumpWidget(const SizedBox());
      },
    );
  }
}
