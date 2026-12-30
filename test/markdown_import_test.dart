import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:vector/core/save_change.dart';
import 'package:vector/data/vector_document.dart';
import 'package:vector/data/workspace_store.dart';
import 'package:vector/domain/markdown_import.dart';
import 'package:vector/domain/note_links.dart';
import 'package:vector/domain/note_markdown.dart';
import 'package:vector/features/notes/project_notes.dart';
import 'package:vector/features/projects/projects.dart';

class _Store extends Fake implements WorkspaceStore {
  @override
  final document = VectorDocument.decode('{"projects":[],"tasks":[]}');
  final events = StreamController<void>.broadcast();
  @override
  Stream<void> get changes => events.stream;
}

void main() {
  late Directory root;
  late JsonObject project;
  String file(String name, String text) {
    final f = File.fromUri(root.uri.resolve(name));
    f.parent.createSync(recursive: true);
    f.writeAsStringSync(text);
    return f.path;
  }

  List<JsonObject> build(List<MarkdownEntry> rows) =>
      createImportedNotes(rows, null, 1000, () => newEntityId('n'));
  setUp(() {
    root = Directory.systemTemp.createTempSync('vector_import_');
    project = createProject(title: 'Студия', color: '#f2a66c', stages: false);
  });
  tearDown(() => root.deleteSync(recursive: true));

  test('Parent links are rejected before reading file contents', () {
    final real = file('sub/source.md', 'Источник');
    final link = Link.fromUri(root.uri.resolve('alias'));
    link.createSync(File(real).parent.path);
    try {
      final result = readMarkdown([
        File.fromUri(root.uri.resolve('alias/source.md')).path,
      ], []).single;
      expect(result.allowed, false);
      expect(result.bytes, isNull);
      expect(result.body, isEmpty);
    } finally {
      link.deleteSync();
    }
  });

  test('Unicode and CRLF, scoped relative and wiki links, no external or typed fallback', () {
    const body =
        '# Бриф 🦔\r\n[[02 Маршрут|свет]] [путь](./02%20Маршрут.md)\r\n'
        '[[Посторонняя]] [[task:outside]] [сайт](https://example.invalid) ![[файл]]\n'
        '<script>stop()</script> ![x](file:///local.md) `[[Код]]`\n'
        '```md\n- [ ] Пример\n[[Код]]\n```\n- [ ] Запись';
    final rows = readMarkdown([
      file('Бриф.md', body),
      file('02 Маршрут.md', 'Мост'),
      file('Код.md', 'Пример'),
    ], []);
    final main = rows.first;
    expect(main.unresolved, hasLength(5));
    rows[1].selected = false;
    expect(main.unresolved, hasLength(7));
    expect(build(rows).first['mdImport']['links'], isEmpty);
    rows[1].selected = true;
    final notes = build(rows);
    expect(notes.first['body'], body);
    expect(
      jsonEncode(notes),
      isNot(contains(root.path.split(Platform.pathSeparator).last)),
    );
    project['notes'] = notes;
    notes[1]['title'] = 'Переименована';
    final graph = NoteLinks([project]);
    expect(graph.incoming(project, notes[1]), hasLength(1));
    expect(graph.graph(project).edges, hasLength(1));
    final blocks = parseNote(
      body,
      bindings: importedBindings(project, notes.first),
    );
    expect(blocks.where((b) => b.kind == BlockKind.checklist), hasLength(1));
    final spans = blocks.expand((b) => b.spans);
    expect(spans.any((s) => s.kind == SpanKind.attachment), false);
    final targets = spans.where((s) => s.kind == SpanKind.wikiLink).toList();
    expect(targets.map((t) => t.text), ['свет', 'путь']);
    for (final t in targets) {
      expect(graph.resolve(project, t.target!)?.note, same(notes[1]));
    }
    notes.removeAt(1);
    expect(
      NoteLinks([project]).resolve(project, targets.first.target!),
      isNull,
    );
  });
  test('Distinct documents are opt-in, ambiguous title literal, parent paths lexical only', () {
    final a = file('a/Один.md', 'одинаково'),
        b = file('b/Один.md', 'одинаково');
    final rows = readMarkdown([
      file('a/plan.md', '[[Один]] [b](../b/Один.md) [c](../../other.md)'),
      a,
      b,
      b,
      file('Пусто.md', ''),
    ], []);
    expect(rows.where((e) => e.selected), hasLength(1));
    expect(rows[3].allowed, false);
    expect(rows.last.warning, 'Пустой файл');
    rows[1].selected = rows[2].selected = true;
    expect(
      rows.first.unresolved,
      containsAll(['[[Один]]', '[c](../../other.md)']),
    );
    final notes = build(rows);
    expect(notes, hasLength(3));
    expect(
      notes[1]['mdImport']['source'],
      isNot(notes[2]['mdImport']['source']),
    );
    expect(notes[0]['mdImport']['links'], {
      '[b](../b/Один.md)': notes.last['id'],
    });
    expect(readMarkdown([a, b], notes).every((e) => !e.allowed), true);
  });
  test('Rejects binary, malformed UTF-8, remote, missing, oversized and excessive selections', () {
    final bad = File(file('bad.md', ''))..writeAsBytesSync([255, 254, 1]);
    final list = [
      file('binary.md', 'a\x00b'),
      bad.path,
      file('big.md', 'Я' * 524289),
      file('test.txt', 'текст'),
      '${root.path}/missing.md',
      '//invalid/share/test.md',
      'https://invalid/test.md',
      '../fake.md',
    ];
    expect(
      readMarkdown(list, []).every((e) => e.error != null && !e.selected),
      true,
    );
    expect(
      () => readMarkdown(List.filled(101, list.first), []),
      throwsFormatException,
    );
    final sized = readMarkdown([
      for (int i = 0; i < 9; i++) file('$i.md', 'a' * 1048576),
    ], []);
    expect(sized.last.error, contains('8 МиБ'));
  });
  test('Target access, folder and old snapshots are rechecked', () {
    final data = <String, dynamic>{
      'activeWs': 'w',
      'projects': [project],
    };
    project['labFolders'] = [
      {'id': 'f'},
    ];
    final dest = ImportDestination(data, project, 'f');
    final notes = build(readMarkdown([file('new.md', 'План')], []));
    project['members'] = [];
    expect(() => dest.append(data, notes), throwsStateError);
    project['members'] = ['me'];
    data['activeWs'] = 'q';
    expect(dest.available(data), false);
    data['activeWs'] = 'w';
    dest.append(data, notes);
    expect(() => dest.append(data, notes), throwsStateError);
    project['labFolders'] = [];
    expect(dest.available(data), false);
  });
  test('Atomic retry, reopen, exact replay and a separate version after local edits', () async {
    final path = file('a.md', '[[b]]');
    final b = file('b.md', 'Мост');
    final dir = Directory.fromUri(root.uri.resolve('data/'));
    var store = await WorkspaceStore.open(dir);
    try {
      final data = store.document.data;
      data['projects'] = [project];
      await store.save();
      final dest = ImportDestination(data, project, null);
      final entries = await reviewMarkdown([path, b], dest.previous);
      final block = Directory.fromUri(dir.uri.resolve('workspace.json.tmp/'))
        ..createSync();
      expect(
        await saveOrRollback(store, dest.append(data, build(entries))),
        isA<FileSystemException>(),
      );
      expect(project['notes'], isEmpty);
      block.deleteSync();
      expect(
        await saveOrRollback(store, dest.append(data, build(entries))),
        isNull,
      );
      await store.close();
      store = await WorkspaceStore.open(dir);
      final p = store.document.data['projects'][0] as JsonObject;
      final notes = (p['notes'] as List).cast<JsonObject>();
      expect(notes, hasLength(2));
      expect(NoteLinks([p]).incoming(p, notes.last), hasLength(1));
      notes.first['body'] = 'Локальные правки';
      expect(build(readMarkdown([path, b], notes)), isEmpty);
      File(path).writeAsStringSync('Снова [[b]]');
      final retry = readMarkdown([path, b], notes);
      expect(retry.first.previous?['body'], 'Локальные правки');
      expect(build(retry), isEmpty);
      retry.first.selected = true;
      final version = build(retry).single;
      expect(version['mdImport']['links']['[[b]]'], notes.last['id']);
      notes.add(version);
      expect(build(readMarkdown([path, b], notes)), isEmpty);
      expect(notes.first['body'], 'Локальные правки');
    } finally {
      await store.close();
    }
  });
  for (final size in [const Size(800, 650), const Size(1440, 900)]) {
    testWidgets(
      'Review, escape, keyboard save, failure, retry and exact checkbox quote $size',
      (t) async {
        final run = WorkspaceStore.runIsolated;
        WorkspaceStore.runIsolated = <T>(FutureOr<T> Function() task) async =>
            task();
        addTearDown(() {
          WorkspaceStore.runIsolated = run;
        });
        t.view.devicePixelRatio = 1;
        t.view.physicalSize = size;
        addTearDown(t.view.resetPhysicalSize);
        addTearDown(t.view.resetDevicePixelRatio);
        const source = '## План\r\n- [ ] Проверить свет\r\n- [x] Согласовано';
        final paths = [file('План.md', source), file('Пример.md', '[[План]]')];
        final store = _Store();
        store.document.data['projects'] = [project];
        int writes = 0;
        JsonObject? current;
        String? quote;
        await t.pumpWidget(
          MaterialApp(
            home: MediaQuery(
              data: MediaQueryData(size: size, disableAnimations: true),
              child: Scaffold(
                body: StatefulBuilder(
                  builder: (_, update) => ProjectNotes(
                    store: store,
                    project: project,
                    current: current,
                    projects: [project],
                    tasks: const [],
                    pickMarkdown: () async => paths,
                    openNote: (_, _) {},
                    openTarget: (_) {},
                    select: (id) => update(() {
                      current = (project['notes'] as List).firstWhere(
                        (n) => n['id'] == id,
                      );
                    }),
                    showNoteTask: (n, body, a, b) async {
                      quote = body.substring(a, b);
                      return null;
                    },
                    commit: (change, rollback) async {
                      writes++;
                      change();
                      if (writes == 1) {
                        rollback();
                        return false;
                      }
                      return true;
                    },
                  ),
                ),
              ),
            ),
          ),
        );
        await t.pumpAndSettle();
        Future<void> tap(String title) async {
          await t.tap(find.text(title).first);
          await t.pumpAndSettle();
        }

        await tap('Импорт .md');
        expect(find.text('Создать заметки · 2'), findsOneWidget);
        await t.sendKeyEvent(LogicalKeyboardKey.escape);
        await t.pumpAndSettle();
        expect(writes, 0);
        await t.sendKeyDownEvent(LogicalKeyboardKey.controlLeft);
        await t.sendKeyDownEvent(LogicalKeyboardKey.shiftLeft);
        await t.sendKeyEvent(LogicalKeyboardKey.keyI);
        await t.sendKeyUpEvent(LogicalKeyboardKey.shiftLeft);
        await t.sendKeyUpEvent(LogicalKeyboardKey.controlLeft);
        await t.pumpAndSettle();
        await t.sendKeyDownEvent(LogicalKeyboardKey.controlLeft);
        await t.sendKeyEvent(LogicalKeyboardKey.enter);
        await t.sendKeyUpEvent(LogicalKeyboardKey.controlLeft);
        await t.pumpAndSettle();
        expect(writes, 1);
        expect(project['notes'], isEmpty);
        expect(find.textContaining('Пакет отменён'), findsOneWidget);
        await tap('Создать заметки · 2');
        expect(project['notes'], hasLength(2));
        expect(quote, isNull);
        await tap('В задачу');
        expect(quote, 'Проверить свет');
        expect(current?['body'], source);
        await tap('Импорт .md');
        expect(find.text('Создать заметки · 0'), findsOneWidget);
        await t.sendKeyEvent(LogicalKeyboardKey.escape);
        await t.pumpAndSettle();
        File(paths.first).writeAsStringSync('# Изменение');
        await tap('Импорт .md');
        await tap('Сравнить с заметкой');
        expect(find.text(source), findsWidgets);
        await tap('Показать файл');
        expect(find.text('# Изменение'), findsOneWidget);
        expect(find.text('Создать заметки · 0'), findsOneWidget);
        project['hidden'] = true;
        store.events.add(null);
        await t.pumpAndSettle();
        expect(find.textContaining('Нет доступа'), findsOneWidget);
        expect(find.text('План.md'), findsNothing);
        expect(writes, 2);
        await t.pumpWidget(const SizedBox());
        await store.events.close();
      },
    );
  }
}
