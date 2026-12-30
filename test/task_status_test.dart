import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:vector/domain/task_status.dart';
import 'package:vector/data/vector_document.dart';
import 'package:vector/data/workspace_store.dart';

const _raw =
    '{"schema":1,"workspace":"A","activeWs":"a","demoData":false,'
    '"settings":{},'
    '"workspaces":[{"id":"a","name":"A","data":null},'
    '{"id":"b","name":"B","data":{"projects":[],"tasks":[],"members":[],'
    '"events":[],"focus":[],"chat":[],"customTabs":[]}}],'
    '"members":[{"id":"me","name":"Я","color":"#f2a66c"}],'
    '"projects":[{"id":"p","notes":[],"attachments":[]}],'
    '"tasks":[{"id":"t1","title":"Первое","status":"todo","completed":null,'
    '"projectId":"p","subs":[],"comments":[],"extra":{"kept":true}},'
    '{"id":"t2","title":"Второе","status":"doing","projectId":"p"}]}';

void main() {
  late VectorDocument document;
  late File file;
  late Directory directory;

  setUp(() async {
    directory = await Directory.systemTemp.createTemp('vector-status-');
    file = File.fromUri(directory.uri.resolve('workspace.json'));
    await file.writeAsString(_raw);
    document = VectorDocument.decode(_raw);
  });
  tearDown(() => directory.delete(recursive: true));

  JsonObject task(String id, [JsonObject? data]) =>
      ((data ?? document.data)['tasks'] as List).cast<JsonObject>().firstWhere(
        (t) => t['id'] == id,
      );

  test('follows the HTML checkbox rule in both directions', () {
    final done = toggleTaskStatus(
      document.data,
      spaceId: 'a',
      taskId: 't1',
      now: 5000,
    );
    expect(done.previousStatus, 'todo');
    expect(done.status, 'done');
    expect(done.completed, 5000);
    expect(task('t1')['status'], 'done');
    expect(task('t1')['completed'], 5000);
    expect(task('t2')['status'], 'doing');

    final reopened = toggleTaskStatus(
      document.data,
      spaceId: 'a',
      taskId: 't1',
      now: 6000,
    );
    expect(reopened.status, 'todo');
    expect(reopened.previousCompleted, 5000);
    expect(task('t1')['status'], 'todo');
    expect(task('t1')['completed'], isNull);
    // Repeated action: a second completion gets a new time.
    toggleTaskStatus(document.data, spaceId: 'a', taskId: 't1', now: 7000);
    expect(task('t1')['completed'], 7000);
  });

  test('sets an intermediate status and keeps the time of a done task', () {
    setTaskStatus(
      document.data,
      spaceId: 'a',
      taskId: 't1',
      status: 'doing',
      now: 1,
    );
    expect(task('t1')['status'], 'doing');
    expect(task('t1')['completed'], isNull);
    setTaskStatus(
      document.data,
      spaceId: 'a',
      taskId: 't1',
      status: 'done',
      now: 42,
    );
    expect(task('t1')['completed'], 42);
    // done → done does not move the completion time.
    setTaskStatus(
      document.data,
      spaceId: 'a',
      taskId: 't1',
      status: 'done',
      now: 99,
    );
    expect(task('t1')['completed'], 42);
    // A task without a status field is a task to do.
    task('t2').remove('status');
    toggleTaskStatus(document.data, spaceId: 'a', taskId: 't2');
    expect(task('t2')['status'], 'done');
  });

  test('rejects an unknown status, space or task without changes', () {
    final before = document.encode();
    expect(
      () => setTaskStatus(
        document.data,
        spaceId: 'a',
        taskId: 't1',
        status: 'archived',
      ),
      throwsArgumentError,
    );
    expect(
      () => toggleTaskStatus(document.data, spaceId: 'b', taskId: 't1'),
      throwsStateError,
    );
    expect(
      () => toggleTaskStatus(document.data, spaceId: 'a', taskId: 'missing'),
      throwsStateError,
    );
    expect(document.encode(), before);
  });

  test('an addressed undo restores only its own transition', () {
    final before = document.encode();
    final rollback = runTaskStatus(
      document.data,
      (data) => toggleTaskStatus(data, spaceId: 'a', taskId: 't1', now: 5000),
    );
    expect(task('t1')['status'], 'done');
    expect(rollback(), isTrue);
    expect(document.encode(), before);
    // Nothing left to undo: a second call does nothing.
    expect(rollback(), isFalse);
    expect(document.encode(), before);
  });

  test('an undo keeps a newer edit', () {
    final first = runTaskStatus(
      document.data,
      (data) => toggleTaskStatus(data, spaceId: 'a', taskId: 't1', now: 5000),
    );
    final second = runTaskStatus(
      document.data,
      (data) => setTaskStatus(
        data,
        spaceId: 'a',
        taskId: 't1',
        status: 'doing',
        now: 6000,
      ),
    );
    expect(first(), isFalse, reason: 'Откат затёр более новую правку');
    expect(task('t1')['status'], 'doing');
    expect(second(), isTrue);
    expect(task('t1')['status'], 'done');
    expect(task('t1')['completed'], 5000);
  });

  test('a failed save rolls back its command after a newer edit', () async {
    final store = await WorkspaceStore.open(directory);
    addTearDown(store.close);
    final data = store.document.data;
    final first = runTaskStatus(
      data,
      (d) => toggleTaskStatus(d, spaceId: 'a', taskId: 't1', now: 5000),
    );
    final obstruction = Directory('${file.path}.tmp');
    await obstruction.create();
    await expectLater(store.save(), throwsA(isA<FileSystemException>()));
    // A newer edit lands before the failed command is rolled back.
    final second = runTaskStatus(
      data,
      (d) => setTaskStatus(d, spaceId: 'a', taskId: 't1', status: 'doing'),
    );
    task('t1', data)['title'] = 'Новое название';
    expect(first(), isFalse);
    expect(task('t1', data)['status'], 'doing');
    expect(task('t1', data)['title'], 'Новое название');

    // A failed command without a newer edit is rolled back exactly.
    final third = runTaskStatus(
      data,
      (d) => setTaskStatus(d, spaceId: 'a', taskId: 't2', status: 'done'),
    );
    await expectLater(store.save(), throwsA(isA<FileSystemException>()));
    expect(third(), isTrue);
    expect(task('t2', data)['status'], 'doing');
    expect(task('t2', data).containsKey('completed'), isFalse);

    await obstruction.delete();
    expect(second(), isTrue);
    await store.save();
    await store.close();

    final restarted = await WorkspaceStore.open(directory);
    addTearDown(restarted.close);
    final saved = (restarted.document.data['tasks'] as List)
        .cast<JsonObject>()
        .firstWhere((t) => t['id'] == 't1');
    expect(saved['status'], 'done');
    expect(saved['completed'], 5000);
    expect(saved['title'], 'Новое название');
    expect(saved['extra'], {'kept': true});
  });

  test('status stays in its own space across a switch', () async {
    final store = await WorkspaceStore.open(directory);
    addTearDown(store.close);
    runTaskStatus(
      store.document.data,
      (d) => toggleTaskStatus(d, spaceId: 'a', taskId: 't1', now: 5000),
    );
    await store.save();
    await store.selectSpace('b');
    expect(store.document.data['tasks'], isEmpty);
    expect(
      () => toggleTaskStatus(store.document.data, spaceId: 'a', taskId: 't1'),
      throwsStateError,
    );
    await store.selectSpace('a');
    expect(
      (store.document.data['tasks'] as List).cast<JsonObject>().first['status'],
      'done',
    );
  });

  test('a document with only known fields encodes as before the change', () {
    final clean = VectorDocument.decode(_raw);
    final rollback = runTaskStatus(
      clean.data,
      (d) => toggleTaskStatus(d, spaceId: 'a', taskId: 't1', now: 5),
    );
    rollback();
    // The synthetic document itself is not rewritten by an undo.
    expect(jsonDecode(clean.encode())['tasks'][0]['completed'], isNull);
  });
}
