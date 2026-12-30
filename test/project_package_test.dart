import 'dart:convert';
import 'dart:io';

import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:vector/features/settings/data_settings.dart';
import 'package:vector/data/attachment_history.dart';
import 'package:vector/data/project_package.dart';
import 'package:vector/data/vector_document.dart';
import 'package:vector/data/workspace_store.dart';

const mark = 'PRIVATE_CANARY_2026';
JsonObject fixture() {
  final data = VectorDocument.decode(
    jsonEncode({
      'projects': [
        {
          'id': 'A',
          'title': 'Монтаж',
          'members': ['me', 'alex'],
          'parentId': 'otherProject',
          'desc': mark,
          'secret': mark,
          'stagesOn': true,
          'notes': [
            {'id': 'same', 'title': mark, 'body': mark, 'archived': true},
          ],
          'attachments': [
            {'name': mark, 'data': base64Encode(utf8.encode(mark))},
          ],
          'stages': [
            {
              'id': 's1',
              'title': 'Начало',
              'deadline': '2032-01-02',
              'privateMeta': mark,
            },
            {
              'id': 's2',
              'title': 'Проверка',
              'predecessors': [
                {'projectId': 'A', 'stageId': 's1', 'quote': mark},
                {'projectId': 'otherProject', 'stageId': 's1'},
                {'projectId': 'A', 'stageId': 'closed'},
              ],
            },
            {'id': 'closed', 'title': mark, 'hidden': true},
          ],
          'groups': [
            {'id': 'g', 'stageId': 's1', 'title': 'Звук'},
          ],
        },
        {
          'id': 'B',
          'title': 'Монтаж',
          'members': ['me'],
          'stages': [
            {'id': 's1', 'title': mark},
          ],
          'notes': [
            {'id': 'same', 'body': mark},
          ],
        },
        {
          'id': 'otherProject',
          'title': mark,
          'members': ['alex'],
        },
      ],
      'tasks': [
        {
          'id': 'job',
          'title': 'Выровнять звук',
          'projectId': 'A',
          'stageId': 's1',
          'groupId': 'g',
          'priority': 'med',
          'due': '2032-01-01',
          'status': 'doing',
          'note': mark,
          'description': mark,
          'comments': [mark],
          'subs': [
            {'title': mark},
          ],
          'assignee': 'alex',
          'snippet': mark,
        },
        {
          'id': 't2',
          'title': '[[note:otherProject:same|$mark]]',
          'projectId': 'A',
          'status': 'todo',
        },
        {'id': 'dup', 'title': mark, 'projectId': 'A', 'status': 'todo'},
        {'id': 'dup', 'title': mark, 'projectId': 'B', 'status': 'todo'},
        {
          'id': 'locked',
          'title': mark,
          'projectId': 'A',
          'stageId': 'closed',
          'status': 'todo',
        },
        {'id': 'secret', 'title': mark, 'projectId': 'A', 'private': true},
        {'id': 'home', 'title': mark, 'projectId': 'A', 'list': 'personal'},
        {'id': 'personal', 'title': mark, 'list': 'personal'},
      ],
      'settings': {'token': mark},
      'ideas': [mark],
      'noteTaskLinks': [
        {'quote': mark},
      ],
      'chat': [
        {'room': 'otherProject', 'text': mark},
      ],
      'diaryNotes': [
        {
          'id': 'original',
          'body': mark,
          'ownerId': 'me',
          'date': '2032-01-01',
          'extraNotes': [
            {
              'id': 'two',
              'title': mark,
              'ownerId': 'me',
              'body': mark,
              'diaryFiles': [
                {
                  'id': 'old',
                  'archived': true,
                  'payload': base64Encode(utf8.encode(mark)),
                },
              ],
            },
          ],
        },
      ],
    }),
  ).data;
  return data;
}

void main() {
  final denied = throwsA(isA<TransferError>());
  const edits = <PackageKey>{
    (ProjectPart.project, 'A'),
    (ProjectPart.stage, 's1'),
    (ProjectPart.group, 'g'),
    (ProjectPart.task, 'job'),
  };

  test(
    'Review substitutes only exact titles. Manifest and internal links survive',
    () {
      final data = fixture();
      final p = data['projects'][0];
      const label = 'Личный маяк';
      for (final row in [p, p['stages'][0], p['groups'][0], data['tasks'][0]]) {
        row['title'] = label;
        row['labels'] = [mark];
        row['metadata'] = {'canary': mark};
      }
      final original = jsonEncode(data);
      final src = ProjectPackage.prepare(data, 'A');
      expect(
        src.titles.where((e) => e.title == label).map((e) => e.key),
        unorderedEquals(edits),
      );
      expect(src.hideTitles({}).encoded, src.encoded);
      final out = src.hideTitles(edits);
      final expected = src.contents;
      final project = expected['project'];
      for (final row in [
        project,
        project['stages'][0],
        project['groups'][0],
        expected['tasks'][0],
      ]) {
        row['title'] = ProjectPackage.hiddenTitle;
      }
      final digest = localSha256(utf8.encode(jsonEncode(expected)));
      expect(out.hash, isNot(src.hash));
      expect(
        out.encoded,
        jsonEncode({'vectorProject': expected, 'sha256': digest}),
      );
      expect(ProjectPackage.decode(out.encoded).contents, expected);
      expect(out.admission(data), ProjectAdmission.conflict);
      for (final text in [
        label,
        mark,
        base64Encode(utf8.encode(mark)),
        src.hash,
        'diaryFiles',
        'labels',
        'metadata',
      ]) {
        expect(out.encoded, isNot(contains(text)));
      }
      expect(jsonEncode(data), original);
      expect(() => src.hideTitles({(ProjectPart.stage, 'closed')}), denied);
    },
  );

  test('Identical names and project/child ID collisions stay independent', () {
    final data = fixture();
    data['projects'][0]['title'] = 'Выпуск';
    final row = data['tasks'][0];
    row['title'] = 'Выпуск';
    row['id'] = 'A';
    final src = ProjectPackage.prepare(data, 'A');
    final out = src.hideTitles({(ProjectPart.task, 'A')});
    expect(out.contents['project']['title'], 'Выпуск');
    expect(out.contents['tasks'][0]['title'], ProjectPackage.hiddenTitle);
    expect(out.titles.length, src.titles.length);
    expect(src.contents['tasks'][0]['title'], 'Выпуск');
  });

  test('Write checks original before masking, revocation, conflict and repeat import', () async {
    final dir = await Directory.systemTemp.createTemp('review-package-');
    final storage = Directory.fromUri(dir.uri.resolve('data/'));
    final store = await WorkspaceStore.open(storage);
    final file = File.fromUri(dir.uri.resolve('review.vproject'));
    final data = fixture();
    final src = ProjectPackage.prepare(data, 'A');
    final project = data['projects'][0];
    final old = project['title'];
    project['title'] = 'Изменение во время проверки';
    expect(
      () => src.write(file.path, storage.path, data, hidden: edits),
      denied,
    );
    project['title'] = old;
    project['readOnly'] = true;
    expect(
      () => src.write(file.path, storage.path, data, hidden: edits),
      denied,
    );
    expect(await file.exists(), isFalse);
    project.remove('readOnly');
    final before = jsonEncode(data);
    final hash = await src.write(file.path, storage.path, data, hidden: edits);
    final pkg = await ProjectPackage.read(file.path);
    expect(pkg.hash, hash);
    expect(pkg.encoded, src.hideTitles(edits).encoded);
    await expectLater(
      src.write(file.path, storage.path, data, hidden: edits),
      throwsFormatException,
    );
    expect(await file.readAsString(), pkg.encoded);
    expect(jsonEncode(data), before);
    final doc = store.document;
    final ws = doc.data['activeWs'] as String;
    await store.addProjectPackage(pkg, doc, ws);
    final snapshot = doc.encode();
    await store.addProjectPackage(pkg, doc, ws);
    expect(doc.encode(), snapshot);
    await expectLater(store.addProjectPackage(src, doc, ws), denied);
    expect(doc.encode(), snapshot);
    await store.close();
    final again = await WorkspaceStore.open(storage);
    expect(pkg.admission(again.document.data), ProjectAdmission.identical);
    await again.close();
    await dir.delete(recursive: true);
  });

  test('Single project manifest contains only reviewed fields and closed local edges', () {
    final data = fixture();
    final before = jsonEncode(data);
    final out = ProjectPackage.prepare(data, 'A');
    final body = out.contents;
    expect(body['counts'], {
      'projects': 1,
      'stages': 2,
      'groups': 1,
      'tasks': 2,
      'dependencies': 1,
    });
    expect(body['project']['stages'][1]['predecessors'], [
      {'projectId': 'A', 'stageId': 's1'},
    ]);
    expect(body['tasks'][0], {
      'id': 'job',
      'title': 'Выровнять звук',
      'projectId': 'A',
      'stageId': 's1',
      'groupId': 'g',
      'status': 'doing',
      'priority': 'med',
      'due': '2032-01-01',
    });
    expect(body['tasks'][1]['title'], 'Название скрыто');
    for (final needle in [
      mark,
      base64Encode(utf8.encode(mark)),
      'otherProject',
      'alex',
      'snippet',
      'notes',
      'diaryFiles',
      'members',
      'secret',
      'token',
    ]) {
      expect(out.encoded, isNot(contains(needle)), reason: needle);
    }
    expect(out.hash, localSha256(utf8.encode(jsonEncode(body))));
    expect(ProjectPackage.decode(out.encoded).encoded, out.encoded);
    expect(ProjectPackage.prepare(data, 'A').encoded, out.encoded);
    expect(jsonEncode(data), before);
    expect(() => VectorDocument.decode(out.encoded), throwsFormatException);
  });
  test('Duplicate project IDs, revoked access, inactive workspace and stale picker', () async {
    final data = fixture();
    final rows = data['projects'];
    expect(ProjectPackage.choices(data).map((p) => p['id']), ['A', 'B']);
    expect(() => ProjectPackage.prepare(data, 'otherProject'), denied);
    final plan = ProjectPackage.prepare(data, 'A');
    rows[1]['id'] = 'A';
    expect(ProjectPackage.choices(data), isEmpty);
    expect(() => ProjectPackage.prepare(data, 'A'), denied);
    rows[1]['id'] = 'B';
    rows[0]['members'] = ['alex'];
    expect(() => plan.write('unused', 'unused', data), denied);
    data['workspaces'][0]['closed'] = true;
    expect(ProjectPackage.choices(data), isEmpty);
  });
  test('Even rehashed packages cannot smuggle fields, links, private text or cycles', () {
    final source = ProjectPackage.prepare(fixture(), 'A');
    for (final change in <void Function(JsonObject)>[
      (b) => b['project']['notes'] = [mark],
      (b) => b['tasks'][0]['projectId'] = 'B',
      (b) => b['tasks'][0]['title'] = 'token=$mark',
      (b) => b['tasks'][0]['groupId'] = 'missing',
      (b) => b['counts']['tasks'] = 0,
      (b) => b['project']['stages'][0]['predecessors'] = [
        {'projectId': 'A', 'stageId': 's2'},
      ],
    ]) {
      final b = source.contents;
      change(b);
      final raw = jsonEncode({
        'vectorProject': b,
        'sha256': localSha256(utf8.encode(jsonEncode(b))),
      });
      expect(() => ProjectPackage.decode(raw), denied);
    }
    expect(
      () => ProjectPackage.decode(
        source.encoded.replaceFirst('Монтаж', 'Замена'),
      ),
      denied,
    );
  });

  test(
    'Additive import, duplicate, rollback, restart and full schema 1 backup',
    () async {
      final root = await Directory.systemTemp.createTemp('vector-share-');
      final folder = Directory.fromUri(root.uri.resolve('data/'));
      final store = await WorkspaceStore.open(folder);
      final initial = fixture();
      initial['projects'].removeAt(0);
      initial['tasks'] = [];
      store.document.data.addAll(initial);
      final target = store.document;
      final data = target.data;
      final space = data['activeWs'] as String;
      final source = fixture();
      final pkg = ProjectPackage.prepare(source, 'A');
      final file = File.fromUri(root.uri.resolve('snapshot.vproject'));
      await pkg.write(file.path, folder.path, source);
      final loaded = await ProjectPackage.read(file.path);
      expect(loaded.encoded, pkg.encoded);
      await expectLater(
        pkg.write(file.path, folder.path, source),
        throwsFormatException,
      );
      await expectLater(store.importFile(file), denied);
      final backup = File.fromUri(root.uri.resolve('full.json'));
      await store.exportFile(backup);
      final prior = jsonEncode(data);
      await store.save();
      final block = await Directory.fromUri(
        folder.uri.resolve('workspace.json.tmp'),
      ).create();
      await expectLater(
        store.addProjectPackage(loaded, target, space),
        throwsA(isA<FileSystemException>()),
      );
      await block.delete();
      expect(jsonEncode(data), prior);
      expect(loaded.admission(data), ProjectAdmission.add);
      await Future.wait([
        store.addProjectPackage(loaded, target, space),
        store.addProjectPackage(loaded, target, space),
      ]);
      expect(identical(target, store.document), isTrue);
      expect(data['projects'], hasLength(3));
      expect(data['projects'].last['members'], ['me']);
      expect(data['tasks'], hasLength(2));
      expect(data['tasks'].first['assignee'], isNull);
      await store.close();
      final again = await WorkspaceStore.open(folder);
      final fresh = again.document.data;
      expect(loaded.admission(fresh), ProjectAdmission.identical);
      await again.addProjectPackage(loaded, again.document, space);
      expect(fresh['tasks'], hasLength(2));
      final before = jsonDecode(prior);
      for (final name in [
        'diaryNotes',
        'settings',
        'ideas',
        'chat',
        'noteTaskLinks',
      ]) {
        expect(fresh[name], before[name]);
      }
      expect(fresh['projects'].first, before['projects'].first);
      fresh['tasks'].first['title'] = 'Локальная правка';
      expect(loaded.admission(fresh), ProjectAdmission.conflict);
      await expectLater(
        again.addProjectPackage(loaded, again.document, space),
        denied,
      );
      expect(fresh['tasks'].first['title'], 'Локальная правка');
      final reexport = File.fromUri(root.uri.resolve('full-2.json'));
      await again.importFile(backup);
      await again.importFile(backup);
      await again.exportFile(reexport);
      expect(
        jsonDecode(await reexport.readAsString()),
        jsonDecode(await backup.readAsString()),
      );
      expect(again.document.data['diaryNotes'], before['diaryNotes']);
      await again.close();
      await root.delete(recursive: true);
    },
  );

  test('No aliasing with existing foreign task, deleted source or read-only workspace', () {
    final pkg = ProjectPackage.prepare(fixture(), 'A');
    final other = fixture();
    other['projects'].removeAt(0);
    expect(pkg.admission(other), ProjectAdmission.conflict);
    other['tasks'] = [];
    other['ideaTaskIds'] = ['job'];
    expect(pkg.admission(other), ProjectAdmission.conflict);
    other['ideaTaskIds'] = [];
    other['workspaces'][0]['readOnly'] = true;
    expect(pkg.admission(other), ProjectAdmission.unavailable);
  });

  test('Bounded synthetic projection smoke and item cap', () {
    final data = fixture();
    data['diaryNotes'][0]['extraNotes'][0]['diaryFiles'][0]['payload'] =
        'z' * 2097152;
    data['projects'][1]['notes'] = [
      for (var i = 0; i < 500; i++) {'title': mark, 'body': mark * 200},
    ];
    for (final n in [1, 100, 500, 5001]) {
      data['tasks'] = [
        for (var i = 0; i < n; i++)
          <String, dynamic>{
            'id': 'job$i',
            'title': 'Монтаж $i',
            'projectId': 'A',
            'status': 'todo',
            'note': mark,
          },
      ];
      if (n > 5000) {
        expect(() => ProjectPackage.prepare(data, 'A'), denied);
        continue;
      }
      final pkg = ProjectPackage.prepare(data, 'A');
      expect(pkg.encoded, isNot(contains(mark)));
      final samples = <int>[];
      for (var repeat = 0; repeat < 7; repeat++) {
        final watch = Stopwatch()..start();
        final run = ProjectPackage.prepare(data, 'A');
        watch.stop();
        samples.add(watch.elapsedMicroseconds);
        expect(run.hash, pkg.hash);
      }
      samples.sort();
      // ignore: avoid_print
      print(
        'project packet $n tasks, ${utf8.encode(pkg.encoded).length} bytes, prepare us $samples',
      );
    }
  });

  test('Source titles stay private even if the associated task is visible', () {
    for (final field in ['ideaTaskIds', 'chatTaskLinks', 'noteTaskLinks']) {
      final data = fixture();
      data['tasks'][0]['title'] = mark;
      data[field] = field == 'ideaTaskIds'
          ? ['job']
          : [
              {
                'review': {
                  'items': [
                    {'taskId': 'job'},
                  ],
                },
              },
            ];
      final packet = ProjectPackage.prepare(data, 'A');
      expect(packet.encoded, isNot(contains(mark)));
      expect(packet.contents['tasks'][0]['title'], 'Название скрыто');
    }
  });
  testWidgets(
    'Picker shows two allowed names with distinct IDs, Enter previews, Esc writes nothing',
    (t) async {
      t.view.physicalSize = const Size(800, 650);
      t.view.devicePixelRatio = 1;
      t.platformDispatcher.accessibilityFeaturesTestValue =
          const FakeAccessibilityFeatures(disableAnimations: true);
      final dir = (await t.runAsync(
        () => Directory.systemTemp.createTemp('vector-picker-'),
      ))!;
      final store = (await t.runAsync(() => WorkspaceStore.open(dir)))!;
      addTearDown(() async {
        t.view.resetPhysicalSize();
        t.view.resetDevicePixelRatio();
        t.platformDispatcher.clearAccessibilityFeaturesTestValue();
        await store.close();
        await dir.delete(recursive: true);
      });
      store.document.data.addAll(fixture());
      final before = store.document.encode();
      await t.pumpWidget(
        MaterialApp(
          home: Scaffold(body: DataSettings(store: store)),
        ),
      );
      final button = find.text('Экспорт выбранного проекта');
      await t.ensureVisible(button);
      await t.tap(button);
      await t.pumpAndSettle();
      expect(find.text('Монтаж'), findsNWidgets(2));
      expect(find.text('A'), findsOneWidget);
      expect(find.text('B'), findsOneWidget);
      expect(find.textContaining(mark), findsNothing);
      await t.sendKeyEvent(LogicalKeyboardKey.enter);
      await t.pumpAndSettle();
      expect(find.text('Сохранить проект'), findsOneWidget);
      expect(find.textContaining('Задачи · 2'), findsOneWidget);
      expect(find.text('Уже скрыто'), findsOneWidget);
      expect(find.textContaining('Скрыто 1 из 6'), findsOneWidget);
      await t.sendKeyEvent(LogicalKeyboardKey.space);
      await t.pumpAndSettle();
      expect(find.textContaining('Скрыто 2 из 6'), findsOneWidget);
      expect(find.text('Вернуть'), findsOneWidget);
      await t.sendKeyEvent(LogicalKeyboardKey.enter);
      await t.pumpAndSettle();
      expect(find.text('Монтаж'), findsOneWidget);
      await t.sendKeyEvent(LogicalKeyboardKey.tab);
      await t.pumpAndSettle();
      await t.sendKeyEvent(LogicalKeyboardKey.space);
      await t.pumpAndSettle();
      expect(find.text('Начало'), findsNothing);
      expect(find.text('Монтаж'), findsOneWidget);
      expect(find.textContaining(mark), findsNothing);
      await t.sendKeyEvent(LogicalKeyboardKey.escape);
      await t.pumpAndSettle();
      expect(find.text('Сохранить проект'), findsNothing);
      expect(store.document.encode(), before);
      await t.pumpWidget(const SizedBox());
    },
  );
}
