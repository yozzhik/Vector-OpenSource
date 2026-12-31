import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:isolate';

import 'package:flutter_test/flutter_test.dart';
import 'package:vector/main.dart' show openVectorWorkspace;
import 'package:vector/core/updates/updates.dart' show vectorSaveBeforeUpdate;
import 'package:vector/core/save_change.dart' show saveOrRollback;
import 'package:vector/data/vector_document.dart';
import 'package:vector/data/workspace_store.dart';

// ── Экспорт: снимок активного пространства ──

/// Поля пространства, которые хранятся на верхнем уровне документа
/// (`WS_FIELDS` HTML-оригинала). Перечислены здесь, а не взяты из реализации:
/// контракт файла проверяется независимо от неё.
const _spaceFields = [
  'members',
  'projects',
  'tasks',
  'events',
  'focus',
  'chat',
  'customTabs',
  'customTabGroupTitle',
  'planning',
  'ideas',
];
const _spaceB = 'space-b';

/// Синтетические сущности в нормализованном виде schema 1: повторное
/// декодирование их не дополняет, поэтому файлы сравнимы байт в байт.
Map<String, dynamic> _project(String id) => {
  'id': id,
  'title': 'Проект $id',
  'desc': '',
  'members': ['me'],
  'notes': [],
  'attachments': [],
  'labFolders': [],
  'labClosed': [],
  'stages': [
    {'id': 'stage-$id', 'title': 'Этап $id'},
  ],
  'groups': [
    {'id': 'group-$id', 'title': 'Группа $id', 'stageId': 'stage-$id'},
  ],
};

Map<String, dynamic> _task(
  String id,
  String? projectId, {
  String? groupId,
  String? stageId,
  String status = 'todo',
}) => {
  'id': id,
  'title': 'Дело $id',
  'projectId': projectId,
  'stageId': stageId,
  'groupId': groupId,
  'status': status,
  'subs': [],
  'comments': [],
};

/// «привет» в UTF-8 как data-URL вложения.
Map<String, dynamic> _attachment(String id) => {
  'id': id,
  'name': 'файл-$id.txt',
  'size': 12,
  'type': 'text/plain',
  'data': 'data:text/plain;base64,0J/RgNC40LLQtdGC',
  'folderId': null,
  'ownerId': 'me',
  'labOrder': 0,
  'created': 1,
};

/// Узел глобального планирования со всеми полями прототипа и неизвестным
/// полем, которое приложение обязано сохранить.
Map<String, dynamic> _planNode(
  String id, {
  String? parent,
  String title = 'Цель',
  bool done = false,
  String? due,
  String? result,
  num? x,
  num? y,
  String? projectId,
  String? taskId,
  String? extra,
}) => {
  'id': id,
  'parent': parent,
  'title': title,
  'done': done,
  'due': ?due,
  'result': ?result,
  'x': ?x,
  'y': ?y,
  'projectId': ?projectId,
  'taskId': ?taskId,
  'futureField': ?extra,
};

List<String?> _planIds(Map<String, dynamic> data) => [
  for (final node in (data['planning'] as List? ?? const []).cast<Map>())
    node['id'] as String?,
];

Map<String, dynamic> _space(Map<String, dynamic> data, String id) =>
    (data['workspaces'] as List).cast<Map<String, dynamic>>().singleWhere(
      (w) => w['id'] == id,
    );

/// Пространство A (исходное) и пространство B с другими данными; активно A,
/// снимки обоих пространств зафиксированы.
Future<String> _seedSpaces(WorkspaceStore store) async {
  var data = store.document.data;
  final a = data['activeWs'] as String;
  data['workspace'] = 'Пространство A';
  (data['projects'] as List).add(_project('p-a'));
  (data['tasks'] as List).addAll([
    _task('t-a1', 'p-a', groupId: 'group-p-a', stageId: 'stage-p-a'),
    _task('t-a2', 'p-a', groupId: 'group-p-a', stageId: 'stage-p-a'),
  ]);
  (data['focus'] as List).add({
    'id': 'focus-a',
    'title': 'Фокус A',
    'links': [],
  });
  await store.selectSpace(_spaceB, createName: 'Пространство B');
  data = store.document.data;
  (data['projects'] as List).add(_project('p-b'));
  (data['tasks'] as List).add(
    _task(
      't-b',
      'p-b',
      groupId: 'group-p-b',
      stageId: 'stage-p-b',
      status: 'done',
    ),
  );
  (data['events'] as List).add({'id': 'event-b', 'title': 'Событие B'});
  (data['customTabs'] as List).add({
    'id': 'tab-b',
    'title': 'Вкладка B',
    'url': 'https://example.com/b',
  });
  await store.selectSpace(a);
  data = store.document.data;
  // Поля, неизвестные приложению, в сохранённых снимках обоих пространств.
  (_space(data, a)['data'] as Map<String, dynamic>)['aLegacy'] = {'kept': true};
  (_space(data, _spaceB)['data'] as Map<String, dynamic>)['bLegacy'] = {
    'kept': true,
  };
  expect([for (final t in data['tasks']) t['id']], ['t-a1', 't-a2']);
  expect(data['events'], isEmpty);
  return a;
}

/// Изменения в активном пространстве A после последнего переключения.
void _editActiveSpace(WorkspaceStore store) {
  final data = store.document.data;
  final task = (data['tasks'] as List).first as Map<String, dynamic>;
  task['title'] = 'Переименованное дело';
  task['status'] = 'done';
  final project = (data['projects'] as List).single as Map<String, dynamic>;
  (project['notes'] as List).add({
    'id': 'note-a',
    'title': 'Заметка',
    'body': 'Текст заметки',
    'updated': 1,
  });
  (project['attachments'] as List).add(_attachment('att-a'));
  (data['customTabs'] as List).add({
    'id': 'tab-a',
    'title': 'Вкладка A',
    'url': 'https://example.com/a',
  });
  data['customTabGroupTitle'] = 'Вкладки A';
  data['workspace'] = 'Пространство A (новое)';
  (data['settings'] as Map<String, dynamic>)['theme'] = 'dark';
  data['topLegacy'] = {'kept': true};
}

void _expectSpaceA(Map<String, dynamic> data) {
  expect(data['workspace'], 'Пространство A (новое)');
  expect([for (final t in data['tasks']) t['id']], ['t-a1', 't-a2']);
  expect(data['tasks'][0]['title'], 'Переименованное дело');
  expect(data['tasks'][0]['status'], 'done');
  expect(data['tasks'][0]['projectId'], 'p-a');
  expect(data['tasks'][0]['groupId'], 'group-p-a');
  expect(data['tasks'][0]['stageId'], 'stage-p-a');
  expect(data['projects'][0]['id'], 'p-a');
  expect(data['projects'][0]['notes'], [
    {'id': 'note-a', 'title': 'Заметка', 'body': 'Текст заметки', 'updated': 1},
  ]);
  expect(data['projects'][0]['attachments'], [_attachment('att-a')]);
  expect(data['focus'][0]['id'], 'focus-a');
  expect(data['events'], isEmpty);
  expect(data['customTabs'][0]['id'], 'tab-a');
  expect(data['customTabGroupTitle'], 'Вкладки A');
  expect(data['settings']['theme'], 'dark');
  expect(data['topLegacy'], {'kept': true});
}

void _expectSpaceB(Map<String, dynamic> data) {
  expect(data['workspace'], 'Пространство B');
  expect(data['projects'][0]['id'], 'p-b');
  expect(data['projects'][0]['attachments'], isEmpty);
  expect(data['tasks'][0]['id'], 't-b');
  expect(data['tasks'][0]['status'], 'done');
  expect(data['tasks'][0]['projectId'], 'p-b');
  expect(data['tasks'][0]['groupId'], 'group-p-b');
  expect(data['tasks'][0]['stageId'], 'stage-p-b');
  expect(data['events'][0]['id'], 'event-b');
  expect(data['focus'], isEmpty);
  expect(data['customTabs'][0]['id'], 'tab-b');
  expect(data['customTabGroupTitle'], 'Мои вкладки');
}

/// Снимок активного пространства в файле актуален и совпадает с верхним
/// уровнем по всем полям пространства.
void _expectConsistentSnapshot(Map<String, dynamic> file) {
  final snapshot = _space(file, file['activeWs'] as String)['data'];
  expect(
    snapshot,
    isA<Map<String, dynamic>>(),
    reason: 'У активного пространства нет снимка',
  );
  final stale = [
    for (final field in _spaceFields)
      if (jsonEncode(snapshot[field]) != jsonEncode(file[field])) field,
  ];
  expect(
    stale,
    isEmpty,
    reason: 'Снимок активного пространства отстаёт от верхнего уровня: $stale',
  );
}

/// Ни один снимок не содержит вложенный `workspaces`.
void _expectNoNestedSpaces(Map<String, dynamic> file) {
  for (final space in (file['workspaces'] as List).cast<Map>()) {
    final snapshot = space['data'];
    if (snapshot is Map) {
      expect(
        snapshot.containsKey('workspaces'),
        isFalse,
        reason: 'Снимок ${space['id']} содержит вложенный workspaces',
      );
    }
  }
}

Future<void> _expectNoNestedSpacesInWorkingFiles(Directory directory) async {
  for (final name in ['workspace.json', 'previous.json']) {
    final working = File.fromUri(directory.uri.resolve(name));
    if (!await working.exists()) continue;
    _expectNoNestedSpaces(
      jsonDecode(await working.readAsString()) as Map<String, dynamic>,
    );
  }
}

/// Пространство A из внешнего файла: то же содержимое на верхнем уровне и в
/// снимке, плюс неизвестное поле только внутри снимка.
Map<String, dynamic> _importedSpaceA() => {
  'members': [
    {'id': 'me', 'name': 'Я', 'color': '#f2a66c'},
  ],
  'projects': [_project('p-a')],
  'tasks': [_task('t-a', 'p-a', groupId: 'group-p-a', stageId: 'stage-p-a')],
  'events': [],
  'focus': [],
  'chat': [],
  'customTabs': [],
  'customTabGroupTitle': 'Вкладки A',
};

void main() {
  late Directory directory;
  File file(String name) => File.fromUri(directory.uri.resolve(name));
  setUp(
    () async =>
        directory = await Directory.systemTemp.createTemp('vector-store-'),
  );
  tearDown(() => directory.delete(recursive: true));

  test('Personal column width stays out of backup, survives restart and rolls back failed write', () async {
    final store = await WorkspaceStore.open(directory);
    final space = store.document.data['activeWs'] as String;
    final before = store.document.encode();
    await store.saveTaskColumnRatio(.43);
    store.rememberTabs(space, {'active': 0, 'tabs': []});
    await store.saveTabs();
    final dir = Directory(file('local-tabs.json.tmp').path);
    await dir.create();
    await expectLater(
      store.saveTaskColumnRatio(.56),
      throwsA(isA<FileSystemException>()),
    );
    await dir.delete();
    expect(store.localTabs[space]['taskColumnRatio'], .43);
    expect(store.document.encode(), before);
    final external = await Directory.systemTemp.createTemp(
      'vector-column-export-',
    );
    addTearDown(() => external.delete(recursive: true));
    final output = File.fromUri(external.uri.resolve('backup.json'));
    await store.exportFile(output);
    expect(await output.readAsString(), isNot(contains('taskColumnRatio')));
    await store.selectSpace('second', createName: 'Второе');
    await store.saveTaskColumnRatio(.66);
    await store.close();
    final reopened = await WorkspaceStore.open(directory);
    addTearDown(reopened.close);
    expect(reopened.localTabs[space]['taskColumnRatio'], .43);
    expect(reopened.localTabs['second']['taskColumnRatio'], .66);
  });
  test('Rail preferences survive tab saves and restart, scoped to project and workspace', () async {
    final store = await WorkspaceStore.open(directory);
    final first = store.document.data['activeWs'] as String;
    final before = jsonEncode(store.document.data);
    await Future.wait([
      store.saveStageRail('a', true),
      store.saveStageRail('b', true),
      store.saveTaskAppearance({'lines': false}),
    ]);
    store.rememberTabs(first, {'active': 0, 'tabs': []});
    await store.saveTabs();
    expect(store.localTabs[first]['stageRail'], ['a', 'b']);
    await store.saveStageRail('a', false);
    expect(jsonEncode(store.document.data), before);
    await store.selectSpace('second', createName: 'Второе');
    await store.saveStageRail('a', true);
    await store.close();
    final reopened = await WorkspaceStore.open(directory);
    addTearDown(reopened.close);
    expect(reopened.localTabs[first]['stageRail'], ['b']);
    expect(reopened.localTabs[first]['stageStrip'], ['a']);
    expect(reopened.localTabs['second']['stageStrip'], isEmpty);
    expect(reopened.localTabs[first]['taskAppearance'], {'lines': false});
    expect(reopened.localTabs['second']['stageRail'], ['a']);
  });
  test(
    'Failed rail write never publishes a false preference. Retry works',
    () async {
      final store = await WorkspaceStore.open(directory);
      addTearDown(store.close);
      final space = store.document.data['activeWs'];
      await store.saveStageRail('a', true);
      final block = Directory(file('local-tabs.json.tmp').path);
      await block.create();
      await expectLater(
        store.saveStageRail('a', false),
        throwsA(isA<FileSystemException>()),
      );
      expect(store.localTabs[space]['stageRail'], ['a']);
      expect(
        jsonDecode(
          await file('local-tabs.json').readAsString(),
        )[space]['stageRail'],
        ['a'],
      );
      await block.delete();
      await store.saveStageRail('a', false);
      expect(store.localTabs[space]['stageRail'], isEmpty);
      expect(store.localTabs[space]['stageStrip'], ['a']);
    },
  );

  test('switching spaces keeps both data sets after restart', () async {
    final store = await WorkspaceStore.open(directory);
    final first = store.document.data['activeWs'] as String;
    store.document.data['focus'].add({
      'id': 'focus-a',
      'title': 'Первое',
      'links': [],
    });
    await store.selectSpace('second', createName: 'Второе');
    expect(store.document.data['focus'], isEmpty);
    store.document.data['events'].add({'id': 'event-b', 'title': 'Второе'});
    await store.selectSpace(first);
    expect(store.document.data['focus'].single['id'], 'focus-a');
    expect(store.document.data['events'], isEmpty);
    await store.close();
    final reopened = await WorkspaceStore.open(directory);
    addTearDown(reopened.close);
    await reopened.selectSpace('second');
    expect(reopened.document.data['events'].single['id'], 'event-b');
    expect(reopened.document.data['workspace'], 'Второе');
  });
  test(
    'recovers the migration original when the rotating backup is unreadable',
    () async {
      const original = '{"projects":[],"tasks":[{"id":"retained"}]}';
      await file('before-migration.json').writeAsString(original);
      await file('previous.json').writeAsString('{');
      final store = await WorkspaceStore.open(directory);
      expect(store.document.data['tasks'].single['id'], 'retained');
      expect(await file('before-migration.json').readAsString(), original);
      expect(await file('previous.json').readAsString(), '{');
      await store.close();
    },
  );
  test(
    'file exchange commits, reimports and undoes without changing source',
    () async {
      final store = await WorkspaceStore.open(directory);
      final external = await Directory.systemTemp.createTemp(
        'vector-exchange-',
      );
      addTearDown(() => external.delete(recursive: true));
      addTearDown(store.close);
      final input = File.fromUri(external.uri.resolve('source.json'));
      final output = File.fromUri(external.uri.resolve('output.json'));
      const raw =
          '{"schema":1,"workspace":"Пример","projects":[],"tasks":[],'
          '"workspaces":[{"id":"w","name":"Пример","data":null}]}';
      await input.writeAsString(raw);
      final oldId = store.document.data['activeWs'];
      await store.importFile(input);
      await store.exportFile(output);
      await store.importFile(output);
      expect(store.document.data['activeWs'], 'w');
      expect(await input.readAsString(), raw);
      await store.undo();
      expect(store.document.data['activeWs'], oldId);
      await expectLater(
        store.exportFile(file('workspace.json')),
        throwsA(isA<FileSystemException>()),
      );
      await input.writeAsString('invalid');
      await expectLater(store.importFile(input), throwsFormatException);
      expect(store.document.data['activeWs'], oldId);
    },
  );
  test('update hook persists the latest changes after queued writes', () async {
    final store = await openVectorWorkspace(directory);
    addTearDown(() => vectorSaveBeforeUpdate = null);
    store.document.data['workspace'] = 'В очереди';
    final pending = store.save();
    store.document.data['workspace'] = 'Перед установкой';
    await vectorSaveBeforeUpdate!();
    await pending;
    await store.close();
    final restarted = await WorkspaceStore.open(directory);
    expect(restarted.document.data['workspace'], 'Перед установкой');
    await restarted.close();
  });
  test('keeps exact original bytes across migration and restart', () async {
    const legacy =
        '{"projects":[{"id":"p","stages":[{"id":"r"},{"id":"s","parentId":"r","title":"Группа"}]}],"tasks":[{"projectId":"p","stageId":"s"}]}\n';
    await file('workspace.json').writeAsString(legacy);
    var store = await WorkspaceStore.open(directory);
    expect(store.document.data['tasks'][0]['groupId'], 's');
    expect(
      await file('before-migration.json').readAsBytes(),
      utf8.encode(legacy),
    );
    store.document.data['workspace'] = 'Первое';
    final first = store.save();
    store.document.data['workspace'] = 'Второе';
    await Future.wait([first, store.save()]);
    await store.close();
    store = await WorkspaceStore.open(directory);
    expect(store.document.data['workspace'], 'Второе');
    expect(await file('before-migration.json').readAsString(), legacy);
    await store.close();
    await file('workspace.json').writeAsString('{');
    store = await WorkspaceStore.open(directory);
    expect(store.document.data['workspace'], 'Первое');
    final damaged = await directory
        .list()
        .where((entry) => entry.path.contains('damaged-'))
        .single;
    expect(await File(damaged.path).readAsString(), '{');
    await store.close();
  });

  test('failed replacement leaves primary intact and save can retry', () async {
    final store = await WorkspaceStore.open(directory);
    final original = await file('workspace.json').readAsString();
    store.document.data['workspace'] = 'Повтор';
    final obstruction = Directory(file('workspace.json.tmp').path);
    await obstruction.create();
    await expectLater(store.save(), throwsA(isA<FileSystemException>()));
    expect(await file('workspace.json').readAsString(), original);
    await obstruction.delete();
    await store.save();
    await store.close();
    final next = await WorkspaceStore.open(directory);
    expect(next.document.data['workspace'], 'Повтор');
    await next.close();
  });

  test('an unsupported schema survives even with a usable backup', () async {
    const future = '{"schema":2,"projects":[],"tasks":[]}';
    await file('workspace.json').writeAsString(future);
    await file('previous.json').writeAsString('{"projects":[],"tasks":[]}');
    await expectLater(
      WorkspaceStore.open(directory),
      throwsA(isA<UnsupportedVectorSchema>()),
    );
    expect(await file('workspace.json').readAsString(), future);
  });

  // ── Экспорт: снимок активного пространства ──

  test(
    'export persists the active space into workspaces without switching',
    () async {
      final store = await WorkspaceStore.open(directory);
      addTearDown(store.close);
      final a = await _seedSpaces(store);
      _editActiveSpace(store);
      final external = await Directory.systemTemp.createTemp('vector-export-');
      addTearDown(() => external.delete(recursive: true));
      final output = File.fromUri(external.uri.resolve('backup.json'));
      await store.save();
      await store.exportFile(output);

      final file =
          jsonDecode(await output.readAsString()) as Map<String, dynamic>;
      // Верхний уровень актуален.
      expect(file['activeWs'], a);
      _expectSpaceA(file);
      // Снимок активного пространства актуален и согласован с верхним уровнем.
      _expectConsistentSnapshot(file);
      final entry = _space(file, a);
      expect(entry['name'], 'Пространство A (новое)');
      final snapshot = entry['data'] as Map<String, dynamic>;
      expect(snapshot['tasks'][0]['title'], 'Переименованное дело');
      expect(snapshot['tasks'][0]['status'], 'done');
      expect(snapshot['tasks'][0]['projectId'], 'p-a');
      expect(snapshot['tasks'][0]['groupId'], 'group-p-a');
      expect(snapshot['projects'][0]['notes'][0]['id'], 'note-a');
      expect(snapshot['projects'][0]['attachments'], [_attachment('att-a')]);
      expect(snapshot['customTabs'][0]['id'], 'tab-a');
      expect(snapshot['customTabGroupTitle'], 'Вкладки A');
      expect(snapshot['aLegacy'], {'kept': true});
      _expectNoNestedSpaces(file);
      // Неактивное пространство B не изменено.
      final b = _space(file, _spaceB);
      expect(b['name'], 'Пространство B');
      expect(b['data'], _space(store.document.data, _spaceB)['data']);
      expect((b['data'] as Map)['bLegacy'], {'kept': true});
      expect((b['data'] as Map)['tasks'][0]['id'], 't-b');
      // Рабочие файлы остались в рабочем формате.
      await _expectNoNestedSpacesInWorkingFiles(directory);
    },
  );

  test('exported file round-trips through a clean directory', () async {
    final store = await WorkspaceStore.open(directory);
    addTearDown(store.close);
    final a = await _seedSpaces(store);
    _editActiveSpace(store);
    final external = await Directory.systemTemp.createTemp('vector-export-');
    addTearDown(() => external.delete(recursive: true));
    final output = File.fromUri(external.uri.resolve('backup.json'));
    await store.save();
    await store.exportFile(output);
    final raw = await output.readAsString();
    final exported = jsonDecode(raw) as Map<String, dynamic>;

    final clean = await Directory.systemTemp.createTemp('vector-roundtrip-');
    addTearDown(() => clean.delete(recursive: true));
    var restored = await WorkspaceStore.open(clean);
    await restored.importFile(output);
    // Исходный файл импорта не изменён.
    expect(await output.readAsString(), raw);
    expect(restored.document.data['activeWs'], a);
    _expectSpaceA(restored.document.data);
    await restored.selectSpace(_spaceB);
    _expectSpaceB(restored.document.data);
    // B не изменён: его запись совпадает с экспортированной.
    expect(_space(restored.document.data, _spaceB), _space(exported, _spaceB));
    await restored.selectSpace(a);
    _expectSpaceA(restored.document.data);
    await restored.close();

    restored = await WorkspaceStore.open(clean);
    addTearDown(restored.close);
    expect(restored.document.data['activeWs'], a);
    _expectSpaceA(restored.document.data);
    await restored.selectSpace(_spaceB);
    _expectSpaceB(restored.document.data);
    expect(_space(restored.document.data, _spaceB)['name'], 'Пространство B');
    await _expectNoNestedSpacesInWorkingFiles(clean);
  });

  test(
    'export matches the file written after switching and is repeatable',
    () async {
      final store = await WorkspaceStore.open(directory);
      addTearDown(store.close);
      final a = await _seedSpaces(store);
      _editActiveSpace(store);
      await store.save();
      final external = await Directory.systemTemp.createTemp('vector-export-');
      addTearDown(() => external.delete(recursive: true));
      final first = File.fromUri(external.uri.resolve('first.json'));
      final second = File.fromUri(external.uri.resolve('second.json'));
      final third = File.fromUri(external.uri.resolve('third.json'));
      await store.exportFile(first);
      final raw = await first.readAsString();
      // Повторный экспорт даёт тот же файл и не переключает пространство.
      await store.exportFile(second);
      expect(await second.readAsString(), raw);
      expect(store.document.data['activeWs'], a);
      // Переключение записывает тот же массив workspaces, что и экспорт без
      // переключения.
      await store.selectSpace(_spaceB);
      final switched = jsonDecode(
        await file('workspace.json').readAsString(),
      ) as Map<String, dynamic>;
      expect(
        switched['workspaces'],
        (jsonDecode(raw) as Map<String, dynamic>)['workspaces'],
      );
      // Экспорт после переключения совпадает с рабочим файлом целиком.
      await store.exportFile(third);
      expect(jsonDecode(await third.readAsString()), switched);
      await _expectNoNestedSpacesInWorkingFiles(directory);
    },
  );

  test('a space with a null snapshot is exported consistently', () async {
    final store = await WorkspaceStore.open(directory);
    addTearDown(store.close);
    final external = await Directory.systemTemp.createTemp('vector-export-');
    addTearDown(() => external.delete(recursive: true));
    final input = File.fromUri(external.uri.resolve('source.json'));
    final output = File.fromUri(external.uri.resolve('backup.json'));
    final source = jsonEncode({
      'schema': 1,
      'workspace': 'A',
      'activeWs': 'a',
      'settings': {'footerMode': 'compact', 'topbarMode': 'compact'},
      'demoData': false,
      ..._importedSpaceA(),
      'workspaces': [
        {
          'id': 'a',
          'name': 'A',
          'created': 1,
          'data': {
            ..._importedSpaceA(),
            'aLegacy': {'kept': true},
          },
        },
        {'id': 'b', 'name': 'B', 'created': 2, 'data': null},
      ],
    });
    await input.writeAsString(source);
    await store.importFile(input);
    expect(store.document.data['activeWs'], 'a');
    await store.selectSpace('b');
    // B загружено из пустого снимка.
    expect(store.document.data['workspace'], 'B');
    expect(store.document.data['tasks'], isEmpty);
    expect(store.document.data['members'][0]['id'], 'me');
    expect(store.document.data['customTabGroupTitle'], 'Мои вкладки');
    (store.document.data['projects'] as List).add(_project('p-b'));
    (store.document.data['tasks'] as List).add(_task('t-b', 'p-b'));
    store.document.data['workspace'] = '   ';
    await store.save();
    await store.exportFile(output);

    final file =
        jsonDecode(await output.readAsString()) as Map<String, dynamic>;
    expect(file['activeWs'], 'b');
    _expectConsistentSnapshot(file);
    _expectNoNestedSpaces(file);
    final b = _space(file, 'b');
    // Пустое имя не затирает сохранённое.
    expect(b['name'], 'B');
    expect((b['data'] as Map)['tasks'][0]['id'], 't-b');
    expect((b['data'] as Map)['projects'][0]['id'], 'p-b');
    expect((b['data'] as Map)['customTabGroupTitle'], 'Мои вкладки');
    // A не тронуто: снимок совпадает с исходным файлом, кроме пустых списков
    // planning и ideas, которые записываются при уходе из пространства.
    final sourceA =
        ((jsonDecode(source) as Map<String, dynamic>)['workspaces'] as List)[0]
            as Map<String, dynamic>;
    expect(_space(file, 'a'), {
      ...sourceA,
      'data': {
        ...sourceA['data'] as Map<String, dynamic>,
        'planning': [],
        'ideas': [],
      },
    });
    expect(await input.readAsString(), source);
    await _expectNoNestedSpacesInWorkingFiles(directory);
    // Возврат в A сохраняет его данные.
    await store.selectSpace('a');
    expect(store.document.data['workspace'], 'A');
    expect(store.document.data['tasks'][0]['id'], 't-a');
    expect(store.document.data['tasks'][0]['groupId'], 'group-p-a');
    expect(store.document.data['projects'][0]['notes'], isEmpty);
    expect(store.document.data['settings']['footerMode'], 'compact');
  });

  // ── Глобальное планирование: изоляция между пространствами ──

  test(
    'global planning is isolated per workspace and survives restart',
    () async {
      final store = await WorkspaceStore.open(directory);
      final a = store.document.data['activeWs'] as String;
      final goalA = _planNode(
        'goal-a',
        title: 'Цель A',
        due: '2027-01-12',
        result: 'Запуск',
        x: 510,
        y: 150,
        projectId: 'p-a',
        taskId: 't-a',
        extra: 'kept',
      );
      final actionA = _planNode(
        'action-a',
        parent: 'goal-a',
        title: 'Действие A',
        done: true,
        due: '2026-12-29',
        x: 55.5,
        y: 100,
      );
      (store.document.data['planning'] as List).addAll([goalA, actionA]);
      await store.selectSpace(_spaceB, createName: 'Пространство B');
      expect(_planIds(store.document.data), isEmpty);
      (store.document.data['planning'] as List).add(
        _planNode('goal-b', title: 'Цель B'),
      );
      await store.save();
      await store.selectSpace(a);
      expect(_planIds(store.document.data), ['goal-a', 'action-a']);
      expect((store.document.data['planning'] as List)[0], goalA);
      expect((store.document.data['planning'] as List)[1], actionA);
      await store.selectSpace(_spaceB);
      expect(_planIds(store.document.data), ['goal-b']);
      await store.close();

      final reopened = await WorkspaceStore.open(directory);
      addTearDown(reopened.close);
      expect(_planIds(reopened.document.data), ['goal-b']);
      await reopened.selectSpace(a);
      expect(_planIds(reopened.document.data), ['goal-a', 'action-a']);
      expect((reopened.document.data['planning'] as List)[1], actionA);
    },
  );

  test('a new space and a legacy file without planning open empty', () async {
    await file('workspace.json').writeAsString(
      jsonEncode({
        'schema': 1,
        'workspace': 'Старое',
        'activeWs': 'old-a',
        'projects': [],
        'tasks': [],
        'workspaces': [
          {
            'id': 'old-a',
            'name': 'Старое',
            'created': 1,
            'data': {
              'members': [
                {'id': 'me', 'name': 'Я', 'color': '#f2a66c'},
              ],
              'projects': [],
              'tasks': [],
              'events': [],
              'focus': [],
              'chat': [],
              'customTabs': [],
            },
          },
          {'id': 'old-b', 'name': 'Старое B', 'created': 2, 'data': null},
        ],
      }),
    );
    final store = await WorkspaceStore.open(directory);
    addTearDown(store.close);
    expect(store.document.data['planning'], isEmpty);
    await store.selectSpace('old-b');
    expect(store.document.data['planning'], isEmpty);
    await store.selectSpace('old-a');
    expect(store.document.data['planning'], isEmpty);
    await store.selectSpace('fresh', createName: 'Новое');
    expect(store.document.data['planning'], isEmpty);
    (store.document.data['planning'] as List).add(
      _planNode('goal-new', title: 'Новая цель'),
    );
    await store.save();
    await store.close();

    final reopened = await WorkspaceStore.open(directory);
    addTearDown(reopened.close);
    expect(_planIds(reopened.document.data), ['goal-new']);
    await reopened.selectSpace('old-a');
    expect(reopened.document.data['planning'], isEmpty);
  });

  test(
    'export without switching keeps planning on top and in active snapshot',
    () async {
      final store = await WorkspaceStore.open(directory);
      addTearDown(store.close);
      final a = store.document.data['activeWs'] as String;
      (store.document.data['planning'] as List).add(
        _planNode('goal-a', title: 'Цель A', due: '2027-01-12'),
      );
      await store.selectSpace(_spaceB, createName: 'Пространство B');
      final goalB = _planNode(
        'goal-b',
        parent: null,
        title: 'Цель B',
        projectId: 'p-b',
      );
      (store.document.data['planning'] as List).add(goalB);
      await store.selectSpace(a);
      final actionA = _planNode(
        'action-a',
        parent: 'goal-a',
        title: 'Подцель A',
        due: '2026-12-30',
        x: 30,
        y: 90,
      );
      (store.document.data['planning'] as List).add(actionA);
      final external = await Directory.systemTemp.createTemp('vector-export-');
      addTearDown(() => external.delete(recursive: true));
      final output = File.fromUri(external.uri.resolve('backup.json'));
      // Экспорт без предварительного сохранения и без переключения.
      await store.exportFile(output);
      expect(store.document.data['activeWs'], a);
      final exported =
          jsonDecode(await output.readAsString()) as Map<String, dynamic>;
      expect(_planIds(exported), ['goal-a', 'action-a']);
      expect(exported['planning'][1], actionA);
      final snapshotA = _space(exported, a)['data'] as Map<String, dynamic>;
      expect(snapshotA['planning'], exported['planning']);
      final snapshotB =
          _space(exported, _spaceB)['data'] as Map<String, dynamic>;
      expect(snapshotB['planning'], [goalB]);
      _expectConsistentSnapshot(exported);
      _expectNoNestedSpaces(exported);
    },
  );

  test('import, reimport, undo and restart preserve planning', () async {
    final store = await WorkspaceStore.open(directory);
    addTearDown(store.close);
    final a = store.document.data['activeWs'] as String;
    final nodes = [
      _planNode('goal', title: 'Цель', due: '2027-01-12', x: 510, y: 150),
      _planNode(
        'first',
        parent: 'goal',
        title: 'Первое действие',
        done: false,
        due: '2026-12-29',
        x: 55,
        y: 100,
        result: 'Проверено',
        projectId: 'p-a',
        taskId: 't-a',
        extra: 'unknown',
      ),
      _planNode('second', parent: 'goal', title: 'Второе действие'),
    ];
    (store.document.data['planning'] as List).addAll(nodes);
    final external = await Directory.systemTemp.createTemp('vector-planning-');
    addTearDown(() => external.delete(recursive: true));
    final backup = File.fromUri(external.uri.resolve('plan.json'));
    await store.exportFile(backup);
    final raw = await backup.readAsString();
    expect(raw, contains('"futureField":"unknown"'));

    final clean = await Directory.systemTemp.createTemp('vector-planning-');
    addTearDown(() => clean.delete(recursive: true));
    File cleanFile(String name) => File.fromUri(clean.uri.resolve(name));
    var restored = await WorkspaceStore.open(clean);
    final emptyActive = restored.document.data['activeWs'];
    await restored.importFile(backup);
    expect(restored.document.data['activeWs'], a);
    expect(restored.document.data['planning'], nodes);
    expect(await backup.readAsString(), raw);
    // Повторный импорт того же файла.
    await restored.importFile(backup);
    expect(restored.document.data['planning'], nodes);
    expect(await backup.readAsString(), raw);
    // Отмена возвращает состояние до импорта.
    await restored.undo();
    expect(restored.document.data['activeWs'], emptyActive);
    expect(_planIds(restored.document.data), isEmpty);
    await restored.importFile(backup);
    await restored.close();

    restored = await WorkspaceStore.open(clean);
    addTearDown(restored.close);
    expect(restored.document.data['activeWs'], a);
    expect(restored.document.data['planning'], nodes);
    final disk = jsonDecode(
      await cleanFile('workspace.json').readAsString(),
    ) as Map<String, dynamic>;
    expect(disk['planning'], nodes);
    expect(_space(disk, a)['data']['planning'], nodes);
    expect(await backup.readAsString(), raw);
  });

  group('concurrent writes', () {
    /// Задерживает изолированный шаг [index] (считая с единицы) до завершения
    /// `release`; `started` завершается, когда шаг начался. Остальные шаги
    /// выполняются сразу; порядок без таймеров.
    ({Completer<void> started, Completer<void> release}) gateStep(
      int index, {
      bool fail = false,
    }) {
      var calls = 0;
      final started = Completer<void>();
      final release = Completer<void>();
      WorkspaceStore.runIsolated = <T>(FutureOr<T> Function() task) async {
        if (++calls == index) {
          started.complete();
          await release.future;
          if (fail) throw const FileSystemException('Test write failure');
        }
        return Isolate.run(task);
      };
      addTearDown(() => WorkspaceStore.runIsolated = Isolate.run);
      // Завершаем ожидание даже при сбое проверки.
      addTearDown(() {
        if (!release.isCompleted) release.complete();
      });
      return (started: started, release: release);
    }

    Map<String, dynamic> disk() =>
        jsonDecode(file('workspace.json').readAsStringSync())
            as Map<String, dynamic>;

    void addLargeDay(WorkspaceStore store) {
      store.document.data['diaryNotes'] = [
        {
          'id': 'day-71',
          'date': '2031-12-31',
          'ownerId': 'me',
          'body': 'Запись 🌙\n' * 110000,
        },
      ];
    }

    test(
      'large rapid saves keep each snapshot ordered and close drains the queue',
      () async {
        final store = await WorkspaceStore.open(directory);
        addLargeDay(store);
        final data = store.document.data;
        final gate = gateStep(2);
        data['workspace'] = 'Первая';
        final first = store.save();
        await gate.started.future;
        final writes = [first];
        for (var i = 2; i <= 5; i++) {
          data['workspace'] = 'Изменение $i';
          writes.add(store.save());
        }
        final closed = store.close();
        gate.release.complete();
        await Future.wait([...writes, closed]);
        expect(
          jsonDecode(await file('previous.json').readAsString())['workspace'],
          'Изменение 4',
        );
        final again = await WorkspaceStore.open(directory);
        addTearDown(again.close);
        expect(again.document.data['workspace'], 'Изменение 5');
        expect(again.document.data['diaryNotes'], data['diaryNotes']);
        expect(
          await file('workspace.json').readAsString() ==
              store.document.encode(),
          isTrue,
        );
      },
    );

    for (final blocked in ['previous', 'workspace']) {
      test(
        'large save failure at $blocked leaves primary intact and retryable',
        () async {
          final store = await WorkspaceStore.open(directory);
          addLargeDay(store);
          await store.save();
          final before = await file('workspace.json').readAsString();
          final obstruction = await Directory(file('$blocked.json.tmp').path)
              .create();
          store.document.data['workspace'] = 'Правка с отказом';
          await expectLater(store.save(), throwsA(isA<FileSystemException>()));
          expect(await file('workspace.json').readAsString() == before, isTrue);
          expect(store.document.data['workspace'], 'Правка с отказом');
          if (blocked == 'previous') {
            expect(await file('workspace.json.tmp').exists(), isFalse);
          }
          await obstruction.delete();
          await store.save();
          expect(await file('previous.json').readAsString() == before, isTrue);
          await store.close();
          final again = await WorkspaceStore.open(directory);
          addTearDown(again.close);
          expect(again.document.data['workspace'], 'Правка с отказом');
          await again.undo();
          expect(again.document.encode() == before, isTrue);
        },
      );
    }

    test('large export and reimport preserve Unicode, IDs and access without private history', () async {
      final store = await WorkspaceStore.open(directory);
      addTearDown(store.close);
      addLargeDay(store);
      final data = store.document.data;
      data['projects'] = [
        {
          ..._project('abc'),
          'members': ['other'],
          'notes': [
            {
              'id': 'one',
              'title': 'Монтаж',
              'body': 'Текст',
              'localTextHistory': ['EXCLUDED_71'],
            },
          ],
        },
      ];
      await store.save();
      final dir = await directory.createTemp('export-');
      final backup = File.fromUri(dir.uri.resolve('copy.json'));
      await store.exportFile(backup);
      expect((await backup.readAsString()).contains('EXCLUDED_71'), isFalse);
      await store.importFile(backup);
      await store.importFile(backup);
      expect(store.document.data['projects'].single['members'], ['other']);
      expect(store.document.data['projects'].single['id'], 'abc');
      expect(store.document.data['diaryNotes'], data['diaryNotes']);
      expect(
        store
            .document
            .data['projects']
            .single['notes']
            .single['localTextHistory'],
        ['EXCLUDED_71'],
      );
    });

    test('a planning edit during a switch stays in its space', () async {
      final store = await WorkspaceStore.open(directory);
      final a = store.document.data['activeWs'] as String;
      final planning = store.document.data['planning'] as List;
      planning.add(_planNode('goal-a', title: 'До смены'));
      await store.save();
      // Шаги: 1 — снимок A для переключения, 2 — запись на диск.
      final gate = gateStep(2);
      final switching = store.selectSpace(_spaceB, createName: 'B');
      await gate.started.future;
      planning.add(_planNode('late', parent: 'goal-a', title: 'Правка смены'));
      final saving = store.save();
      gate.release.complete();
      await Future.wait([switching, saving]);

      expect(store.document.data['activeWs'], _spaceB);
      expect(_planIds(store.document.data), isEmpty);
      await store.selectSpace(a);
      expect(_planIds(store.document.data), ['goal-a', 'late']);
      await store.close();
      final reopened = await WorkspaceStore.open(directory);
      addTearDown(reopened.close);
      await reopened.selectSpace(a);
      expect(_planIds(reopened.document.data), ['goal-a', 'late']);
    });

    test('a failed planning write does not return a canceled edit', () async {
      final store = await WorkspaceStore.open(directory);
      addTearDown(store.close);
      final planning = store.document.data['planning'] as List;
      planning.add(_planNode('kept', title: 'Подтверждённая'));
      await store.save();
      final before = file('workspace.json').readAsStringSync();
      final obstruction = Directory(file('workspace.json.tmp').path);
      await obstruction.create();
      planning.add(_planNode('canceled', title: 'Отменённая'));
      final error = await saveOrRollback(store, () => planning.removeLast());
      expect(error, isA<FileSystemException>());
      expect(_planIds(store.document.data), ['kept']);
      expect(file('workspace.json').readAsStringSync(), before);
      // Следующая операция после ошибки сохраняет только новую правку.
      planning.add(_planNode('next', parent: 'kept', title: 'Следующая'));
      await obstruction.delete();
      await store.save();
      expect(_planIds(disk()), ['kept', 'next']);
      await store.close();
      final reopened = await WorkspaceStore.open(directory);
      addTearDown(reopened.close);
      expect(_planIds(reopened.document.data), ['kept', 'next']);
    });

    test('a queued save cannot restore a rolled back change', () async {
      final store = await WorkspaceStore.open(directory);
      addTearDown(store.close);
      final data = store.document.data;
      final original = data['workspace'];
      final gate = gateStep(2, fail: true);
      data['workspace'] = 'Отклонённая правка';
      final failed = saveOrRollback(store, () => data['workspace'] = original);
      await gate.started.future;
      data['settings']['footerMode'] = 'expanded';
      final later = store.save();
      gate.release.complete();
      expect(await failed, isA<FileSystemException>());
      await later;
      expect(disk()['workspace'], original);
      expect(disk()['settings']['footerMode'], 'expanded');
    });

    test('a fast series of saves lands the last revision in order', () async {
      final store = await WorkspaceStore.open(directory);
      addTearDown(store.close);
      final writes = <Future<void>>[];
      for (var i = 1; i <= 6; i++) {
        store.document.data['workspace'] = 'Правка $i';
        writes.add(store.save());
      }
      await Future.wait(writes);
      expect(disk()['workspace'], 'Правка 6');
      expect(
        (jsonDecode(file('previous.json').readAsStringSync())
            as Map<String, dynamic>)['workspace'],
        'Правка 5',
      );
      await store.close();
      final reopened = await WorkspaceStore.open(directory);
      addTearDown(reopened.close);
      expect(reopened.document.data['workspace'], 'Правка 6');
    });

    test('an edit made while a switch is writing stays in its space', () async {
      final store = await WorkspaceStore.open(directory);
      final a = store.document.data['activeWs'] as String;
      // Шаги: 1 — снимок A для переключения, 2 — запись на диск.
      final gate = gateStep(2);
      final switching = store.selectSpace('b', createName: 'B');
      await gate.started.future;
      final late = store.document.data['tasks'] as List;
      late.add({
        'id': 'late',
        'title': 'Правка до смены',
        'subs': [],
        'comments': [],
      });
      final saving = store.save();
      gate.release.complete();
      await Future.wait([switching, saving]);

      expect(store.document.data['activeWs'], 'b');
      expect(store.document.data['tasks'], isEmpty);
      await store.selectSpace(a);
      expect((store.document.data['tasks'] as List).map((t) => t['id']), [
        'late',
      ], reason: 'Подтверждённая правка потеряна при смене пространства');
      await store.close();
      final reopened = await WorkspaceStore.open(directory);
      addTearDown(reopened.close);
      await reopened.selectSpace(a);
      expect((reopened.document.data['tasks'] as List).map((t) => t['id']), [
        'late',
      ]);
    });

    test(
      'reimport persists an exported but unsaved edit across restart',
      () async {
        final store = await WorkspaceStore.open(directory);
        addTearDown(store.close);
        final external = await Directory.systemTemp.createTemp(
          'vector-reimport-',
        );
        addTearDown(() => external.delete(recursive: true));
        final output = File.fromUri(external.uri.resolve('export.json'));
        final original = store.document.data['workspace'];
        store.document.data['workspace'] = 'Новая правка';
        await store.exportFile(output);
        await store.importFile(output);
        await store.close();
        final reopened = await WorkspaceStore.open(directory);
        addTearDown(reopened.close);
        expect(reopened.document.data['workspace'], 'Новая правка');
        await reopened.undo();
        expect(reopened.document.data['workspace'], original);
      },
    );

    test('a stale save never overwrites a newer import', () async {
      final store = await WorkspaceStore.open(directory);
      addTearDown(store.close);
      store.document.data['workspace'] = 'До импорта';
      await store.save();
      final external = await Directory.systemTemp.createTemp('vector-import-');
      addTearDown(() => external.delete(recursive: true));
      final input = File.fromUri(external.uri.resolve('new.json'));
      const raw =
          '{"schema":1,"workspace":"Импорт","projects":[],"tasks":[],'
          '"workspaces":[{"id":"n","name":"Импорт","data":null}]}';
      await input.writeAsString(raw);
      // Шаги импорта: 1 — разбор, 2 — экспортная форма, 3 — запись.
      final gate = gateStep(3);
      final importing = store.importFile(input);
      await gate.started.future;
      store.document.data['workspace'] = 'Устаревшая правка';
      final stale = store.save();
      gate.release.complete();
      await Future.wait([importing, stale]);

      expect(store.document.data['workspace'], 'Импорт');
      expect(disk()['workspace'], 'Импорт');
      expect(
        (jsonDecode(file('previous.json').readAsStringSync())
            as Map<String, dynamic>)['workspace'],
        'До импорта',
      );
      await store.undo();
      expect(store.document.data['workspace'], 'До импорта');
    });

    test(
      'a write failure before update reaches the caller and retries',
      () async {
        final store = await openVectorWorkspace(directory);
        addTearDown(() => vectorSaveBeforeUpdate = null);
        final original = file('workspace.json').readAsStringSync();
        store.document.data['workspace'] = 'Перед обновлением';
        final obstruction = Directory(file('workspace.json.tmp').path);
        await obstruction.create();
        await expectLater(
          vectorSaveBeforeUpdate!(),
          throwsA(isA<FileSystemException>()),
        );
        // Правка осталась в памяти, диск не тронут.
        expect(store.document.data['workspace'], 'Перед обновлением');
        expect(file('workspace.json').readAsStringSync(), original);
        await obstruction.delete();
        await vectorSaveBeforeUpdate!();
        expect(disk()['workspace'], 'Перед обновлением');
        await store.close();
      },
    );

    test('close waits for a queued write and does not rewrite files', () async {
      var store = await WorkspaceStore.open(directory);
      store.document.data['workspace'] = 'В очереди';
      final saving = store.save();
      await store.close();
      await saving;
      store = await WorkspaceStore.open(directory);
      expect(store.document.data['workspace'], 'В очереди');
      await store.close();

      // Восстановленный документ закрывается без перезаписи. Повреждённый
      // основной файл восстанавливается из предыдущей ревизии.
      await file('workspace.json').writeAsString('{');
      store = await WorkspaceStore.open(directory);
      expect(store.document.data['workspace'], '');
      final primary = file('workspace.json').readAsBytesSync();
      final backup = file('previous.json').readAsBytesSync();
      await store.close();
      expect(file('workspace.json').readAsBytesSync(), primary);
      expect(file('previous.json').readAsBytesSync(), backup);
      expect(
        directory.listSync().where((e) => e.path.endsWith('.tmp')),
        isEmpty,
      );
    });
  });
}
