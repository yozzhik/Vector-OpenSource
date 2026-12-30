import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:vector/data/vector_document.dart';
import 'package:vector/data/workspace_store.dart';
import 'package:vector/domain/ideas.dart';
import 'package:vector/features/overview/idea_writer.dart';
import 'package:vector/features/overview/overview_data.dart';
import 'package:vector/features/projects/projects.dart';

void main() {
  test('Note picker resolves folders by object identity, rechecks ACL and rolls back only its own move', () {
    final data = VectorDocument.decode(
      '{"projects":[{"id":"p","title":"План"}],"tasks":[]}',
    ).data;
    final p = data['projects'].single as JsonObject;
    data['ideas'] = ['Один текст', 'Один текст'];
    final folders = p['labFolders'] as List;
    final folder = <String, dynamic>{
      'id': 'n',
      'name': 'Записи',
      'parentId': 'f',
    };
    folders.addAll([
      <String, dynamic>{'id': 'f', 'name': 'Письма'},
      folder,
      <String, dynamic>{'id': 'lost', 'name': 'Нет', 'parentId': 'broken'},
      <String, dynamic>{'id': 'loop', 'name': 'Цикл', 'parentId': 'loop'},
      <String, dynamic>{'id': 'locked', 'name': 'Закрыто', 'readonly': true},
    ]);
    p['attachments'].add(<String, dynamic>{
      'id': 'pic',
      'folderId': 'n',
      'labOrder': 2600,
    });
    final options = IdeaDestination.choices(data, p);
    expect(options.map((e) => e.path), [
      'План',
      'План / Письма',
      'План / Письма / Записи',
    ]);
    final choice = options.last;
    final inbox = IdeaInbox(data);
    IdeaChange move() => inbox.apply(
      data,
      index: 1,
      project: p,
      noteId: 'next',
      noteTitle: 'Встреча',
      destination: choice,
    );
    folders[1] = JsonObject.of(folder);
    expect(move, throwsStateError);
    folders[1] = folder;
    for (final item in [p, folders.first as JsonObject, data]) {
      item['readOnly'] = true;
      expect(move, throwsStateError);
      item.remove('readOnly');
    }
    p['members'] = ['not-me'];
    expect(move, throwsStateError);
    p['members'] = ['me'];
    folders.first['name'] = 'Переименовано';
    expect(move, throwsStateError);
    folders.first['name'] = 'Письма';
    expect(data['ideas'], hasLength(2));
    expect(p['notes'], isEmpty);
    final change = move();
    expect(data['ideas'], ['Один текст']);
    expect(change.note!['body'], 'Один текст');
    expect(change.note!['title'], 'Встреча');
    expect(change.note!['folderId'], 'n');
    expect(change.note!['labOrder'], 3600);
    expect(move, throwsStateError);
    change.rollback();
    expect(data['ideas'], ['Один текст', 'Один текст']);
    expect(p['notes'], isEmpty);
    expect(p['attachments'].single['id'], 'pic');
  });

  test(
    'legacy snapshots supply missing ideas but never resurrect removed ideas',
    () {
      const body = '''"projects":[],"tasks":[],"activeWs":"a",
      "workspaces":[{"id":"a","data":{"ideas":["из снимка"]}}]''';
      final doc = VectorDocument.decode('{$body}');
      expect(doc.data['ideas'], ['из снимка']);
      expect(
        VectorDocument.decode('{$body,"ideas":[]}').data['ideas'],
        isEmpty,
      );
      final raw = VectorDocument.decode('{$body,"ideas":{"unknown":"keep"}}')
          .data;
      expect(() => IdeaInbox(raw).apply(raw, text: 'test'), throwsStateError);
      expect(raw['ideas'], {'unknown': 'keep'});
    },
  );

  test('equal entries, stale menus, direct capture, unicode and addressed rollback', () {
    final data = VectorDocument.decode('{"projects":[{"id":"p"}],"tasks":[]}')
        .data;
    final p = data['projects'].first as JsonObject;
    final text = '${'я' * 71}🪐   ${'🌍' * 512}\n  [[заметка]]\n';
    data['ideas'] = [
      text,
      text,
      {'future': true},
    ];
    p['labFolders'].add({'id': 'folder', 'labOrder': 1300});
    p['attachments'].add({'id': 'file', 'labOrder': 2100});
    final inbox = IdeaInbox(data);
    final change = inbox.apply(data, index: 1, project: p, noteId: 'n1');
    expect(change.note!['body'], text);
    expect(change.note!['title'], '${'я' * 71}🪐');
    expect(change.note!['labOrder'], 3100);
    expect(data['ideas'], [
      text,
      {'future': true},
    ]);
    expect(
      () => inbox.apply(data, index: 0, project: p, noteId: 'n2'),
      throwsStateError,
    );
    expect(p['notes'], hasLength(1));
    p['notes'].add({'id': 'other'});
    change.rollback();
    expect(data['ideas'], [
      text,
      text,
      {'future': true},
    ]);
    expect(p['notes'].single['id'], 'other');
    expect(() => inbox.apply(data, index: 2), throwsStateError);
    expect(() => inbox.apply(data, text: '   '), throwsArgumentError);
    expect(
      () => inbox.apply(data, text: 'note', project: p, noteId: 'other'),
      throwsStateError,
    );
    p['archived'] = true;
    expect(
      () => inbox.apply(data, index: 0, project: p, noteId: 'n'),
      throwsStateError,
    );
    p['archived'] = false;
    final note = inbox
        .apply(
          data,
          text: '  Первый абзац\n\nТекст  ',
          project: p,
          noteId: 'new',
        )
        .note!;
    expect(note['title'], 'Первый абзац');
    expect(note['body'], '  Первый абзац\n\nТекст  ');
    expect(data['ideas'], hasLength(3));
  });

  test('move is atomic across write failures, other spaces, export, reimport and recovery', () async {
    final root = await Directory.systemTemp.createTemp('vector-ideas-');
    final dir = Directory.fromUri(root.uri.resolve('data/'));
    var store = await WorkspaceStore.open(dir);
    addTearDown(() async {
      await store.close();
      await root.delete(recursive: true);
    });
    final a = store.document.data['activeWs'] as String;
    final project = createProject(
      title: 'Архив звука',
      color: '#f2a66c',
      stages: false,
    );
    store.document.data['projects'].add(project);
    IdeaInbox inbox() => IdeaInbox(store.document.data);
    var writer = IdeaWriter(store);
    await writer.commit(inbox(), text: 'Первая');
    await writer.commit(inbox(), text: 'Вторая');
    final old = inbox();
    await store.selectSpace('b', createName: 'Второе');
    expect(inbox().entries, isEmpty);
    await writer.commit(inbox(), text: 'Другая');
    await store.selectSpace(a);
    expect(inbox().entries, ['Вторая', 'Первая']);
    await expectLater(
      writer.commit(old, index: 0, project: project),
      throwsStateError,
    );
    await writer.commit(inbox(), index: 0, text: '## План\n\n**текст**');
    final p = store.document.data['projects'].single as JsonObject;
    final blocked = Directory.fromUri(dir.uri.resolve('workspace.json.tmp/'));
    await blocked.create();
    try {
      await expectLater(
        writer.commit(inbox(), index: 0, project: p),
        throwsA(isA<FileSystemException>()),
      );
    } finally {
      await blocked.delete();
    }
    expect(p['notes'], isEmpty);
    expect(inbox().entries, ['## План\n\n**текст**', 'Первая']);
    final same = inbox();
    final pending = writer.commit(same, index: 0, project: p);
    await expectLater(
      writer.commit(same, index: 0, project: p),
      throwsStateError,
    );
    await writer.flush();
    final note = await pending;
    final out = File.fromUri(root.uri.resolve('export.json'));
    await store.exportFile(out);
    final data = jsonDecode(await out.readAsString());
    expect(data['workspaces'][0]['data']['ideas'], ['Первая']);
    expect(data['workspaces'][1]['data']['ideas'], ['Другая']);
    await store.selectSpace('b');
    await store.importFile(out);
    await store.importFile(out);
    await store.close();
    store = await WorkspaceStore.open(dir);
    expect(inbox().entries, ['Первая']);
    expect(store.document.data['projects'].single['notes'].single, note);
    expect(note!['body'], '## План\n\n**текст**');
    writer = IdeaWriter(store);
    await writer.commit(inbox(), index: 0);
    await store.close();
    await File.fromUri(dir.uri.resolve('workspace.json'))
        .writeAsString('invalid');
    store = await WorkspaceStore.open(dir);
    expect(inbox().entries, ['Первая']);
    expect(store.document.data['projects'].single['notes'].single, note);
    await store.selectSpace('b');
    expect(inbox().entries, ['Другая']);
  });

  test('overview uses project-qualified recents and excludes hidden materials and finished goals', () {
    final doc = VectorDocument.decode(
      '''{"tasks":[],"projects":[
      {"id":"p","notes":[{"id":"n","updated":1}]},
      {"id":"q","notes":[{"id":"n","updated":99}]},
      {"id":"r","hidden":true,"notes":[{"id":"n","updated":100}]}
    ],"planning":[{"id":"a","done":true},{"id":"b"},{"id":"c","parent":"b"}]}''',
    );
    final view = OverviewData(doc, DateTime(2026), ['r/n', 'p/n']);
    expect(view.recent.map((r) => r.project['id']), ['p', 'q']);
    expect(view.goals.single['id'], 'b');
  });
}
