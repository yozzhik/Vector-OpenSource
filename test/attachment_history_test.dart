import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:vector/core/save_change.dart';
import 'package:vector/data/attachment_history.dart';
import 'package:vector/data/vector_document.dart';
import 'package:vector/data/workspace_store.dart';
import 'package:vector/domain/attachments.dart';
import 'package:vector/domain/note_links.dart';
import 'package:vector/features/notes/lab_files.dart';

JsonObject make(String text) => makeAttachment(
  id: 'file1',
  name: 'План.txt',
  bytes: utf8.encode(text),
  folder: 'folder',
  order: 10,
)..['starred'] = true;
FileVersion version(String text) => FileVersion.decode(make(text), 'План.txt');
VectorDocument fixture() => VectorDocument.decode(
  jsonEncode({
    'projects': [
      {
        'id': 'p',
        'title': 'Монтаж',
        'attachments': [make('abc')],
        'notes': [
          {
            'id': 'n',
            'title': 'Замысел',
            'body': '[[file:file1|План]] [[План.txt]]',
            'localTextHistory': [
              {'body': 'Раньше', 'at': 1},
            ],
          },
        ],
      },
    ],
    'tasks': [],
  }),
);

class _Store extends Fake implements WorkspaceStore {
  @override
  final document = fixture();
  @override
  Stream<void> get changes => const Stream.empty();
  @override
  final Directory directory = Directory.systemTemp;
}

void main() {
  if (!Platform.isWindows) return;
  late JsonObject data, p, file;
  AttachmentReview review() => AttachmentReview(data, p, file);
  FileVersions inspect() => FileVersions.inspect(file);
  void bind(VectorDocument doc) {
    data = doc.data;
    p = data['projects'].first;
    file = p['attachments'].first;
  }

  setUp(() => bind(fixture()));

  test(
    'Binary PNG round trip without file execution, no transfer across formats',
    () {
      final png = base64Decode(
        'iVBORw0KGgoAAAANSUhEUgAAAAEAAAABCAQAAAC1HAwCAAAAC0lEQVR42mNk+A8AAQUBAScY42YAAAAASUVORK5CYII=',
      );
      final image = makeAttachment(
        id: 'png',
        name: 'Схема.png',
        bytes: png,
        folder: null,
        order: 1,
      );
      final original = FileVersion.decode(image, 'Схема.png');
      expect(original.excerpt, isNull);
      expect(attachmentBytes(original.archived), png);
      expect(() => review().apply(data, inspect(), original), throwsStateError);
    },
  );

  test('Replace and restore keep ID, name links and folder. No duplicate or stale writes', () {
    final first = inspect().current;
    expect(
      first.hash,
      'ba7816bf8f01cfea414140de5dae2223b00361a396177a9cb410ff61f20015ad',
    );
    final before = jsonEncode(file);
    expect(
      () => review().apply(data, inspect(), version('abc')),
      throwsStateError,
    );
    expect(jsonEncode(file), before);
    final old = review(), snapshot = inspect(), next = version('Второй');
    old.apply(data, snapshot, next);
    expect(() => old.apply(data, snapshot, next), throwsStateError);
    expect(() => review().apply(data, snapshot, first), throwsStateError);
    expect(inspect().past.single.hash, first.hash);
    final links = NoteLinks([p]);
    for (final ref in ['file:file1', 'План.txt']) {
      expect(links.resolveTarget(p, ref)?.item, same(file));
    }
    expect(linkedFile(file, (p['notes'] as List).cast<JsonObject>()), isTrue);
    review().apply(data, inspect(), inspect().past.single);
    expect(inspect().current.hash, first.hash);
    expect(inspect().past.single.hash, next.hash);
    expect(file['folderId'], 'folder');
    expect(file['starred'], true);
    expect(file['labOrder'], 10);
    expect(file['ownerId'], 'me');
    expect(p['attachments'], hasLength(1));
    expect(p['notes'].first['localTextHistory'], hasLength(1));
    file[AttachmentReview.field].first['sha256'] = 'bad';
    expect(inspect, throwsFormatException);
  });

  test('Rolling size and count caps keep latest unique payloads first', () {
    for (var i = 1; i <= 6; i++) {
      review().apply(data, inspect(), version('$i'));
    }
    expect(inspect().past.map((v) => v.excerpt), ['5', '4', '3', '2']);
    review().apply(data, inspect(), version('4'));
    expect(inspect().past.map((v) => v.excerpt), ['6', '5', '3', '2']);
    final a = version('a' * attachmentLimit),
        b = version('b' * attachmentLimit);
    review().apply(data, inspect(), a);
    review().apply(data, inspect(), b);
    review().apply(data, inspect(), version('c'));
    expect(inspect().past.map((v) => v.hash), [b.hash, a.hash]);
    expect(
      inspect().past.fold<int>(0, (n, v) => n + v.size),
      AttachmentReview.maxBytes,
    );
  });
  test('Access, ambiguous IDs and scope are checked again on commit', () {
    final target = review(), versions = inspect(), next = version('B');
    void denied() =>
        expect(() => target.apply(data, versions, next), throwsStateError);
    p['members'] = [];
    denied();
    p['members'] = ['me'];
    p['hidden'] = true;
    denied();
    p['hidden'] = false;
    p['archived'] = true;
    denied();
    p['archived'] = false;
    file['ownerId'] = 'other';
    denied();
    file['ownerId'] = 'me';
    p['attachments'].add({...file});
    denied();
    p['attachments'].removeLast();
    expect(target.current({...data}), false);
    data['activeWs'] = 'new';
    denied();
    expect(file[AttachmentReview.field], isNull);
  });
  test(
    'Local reader enforces extension, paths, formats, size and free space',
    () async {
      final dir = await Directory.systemTemp.createTemp('vector-file-');
      addTearDown(() => dir.delete(recursive: true));
      final src = File.fromUri(dir.uri.resolve('новый.txt'));
      await src.writeAsString('Новый');
      FileVersion read(String path) => FileVersion.read(path, 'План.txt');
      expect(read(src.path).excerpt, 'Новый');
      expect(await src.readAsString(), 'Новый');
      for (final path in [
        '../test.txt',
        r'\\host\share\file.txt',
        'https://invalid/test.txt',
        '${src.path}:other.txt',
        '${dir.path}/../новый.txt',
        '${src.path}.exe',
      ]) {
        expect(() => read(path), throwsFormatException);
      }
      await src.writeAsBytes([77, 90, 0, 0]);
      expect(() => read(src.path), throwsFormatException);
      expect(
        () => FileVersion.decode(make('abc'), 'test.exe'),
        throwsFormatException,
      );
      expect(
        () => FileVersion.decode(make('abc'), 'test.png'),
        throwsFormatException,
      );
      await src.writeAsBytes(Uint8List(attachmentLimit + 1));
      expect(() => read(src.path), throwsFormatException);
      expect(
        () => checkAttachmentSpace(dir.path, 100, available: 0),
        throwsFormatException,
      );
    },
  );
  test(
    'Atomic save, restart, backup and export for inactive and active spaces',
    () async {
      final root = await Directory.systemTemp.createTemp('vector-history-');
      final dir = await root.createTemp('profile');
      final disk = File.fromUri(dir.uri.resolve('workspace.json'));
      await disk.writeAsString(jsonEncode(data));
      var store = await WorkspaceStore.open(dir);
      addTearDown(() async {
        await store.close();
        await root.delete(recursive: true);
      });
      bind(store.document);
      final before = await disk.readAsString();
      final block = await Directory.fromUri(
        dir.uri.resolve('workspace.json.tmp'),
      ).create();
      final rollback = review().apply(data, inspect(), version('Новый'));
      file['starred'] = false;
      expect(await saveOrRollback(store, rollback), isA<FileSystemException>());
      expect(await disk.readAsString(), before);
      expect(inspect().past, isEmpty);
      expect(file['starred'], false);
      await block.delete();
      review().apply(data, inspect(), version('Новый'));
      await store.save();
      await store.close();
      store = await WorkspaceStore.open(dir);
      bind(store.document);
      expect(inspect().past.single.excerpt, 'abc');
      final exported = File.fromUri(root.uri.resolve('export.json'));
      await store.exportFile(exported);
      expect(
        await exported.readAsString(),
        isNot(contains(AttachmentReview.field)),
      );
      expect(await exported.readAsString(), contains(file['data']));
      final current = data['activeWs'];
      await store.selectSpace('other', createName: 'Вторая');
      await store.exportFile(exported);
      expect(
        await exported.readAsString(),
        isNot(contains(AttachmentReview.field)),
      );
      await store.selectSpace(current);
      bind(store.document);
      review().apply(data, inspect(), inspect().past.single);
      await store.save();
      expect(
        await File.fromUri(dir.uri.resolve('previous.json')).readAsString(),
        contains(AttachmentReview.field),
      );
      expect(inspect().past.single.excerpt, 'Новый');
    },
  );

  for (final size in [const Size(1440, 900), const Size(800, 650)]) {
    testWidgets(
      'File review, Escape, Tab, confirm, denied restore and retry $size',
      (t) async {
        t.view.devicePixelRatio = 1;
        t.view.physicalSize = size;
        addTearDown(t.view.resetPhysicalSize);
        addTearDown(t.view.resetDevicePixelRatio);
        t.platformDispatcher.accessibilityFeaturesTestValue =
            const FakeAccessibilityFeatures(disableAnimations: true);
        addTearDown(t.platformDispatcher.clearAccessibilityFeaturesTestValue);
        final store = _Store();
        bind(store.document);
        final dir = Directory.systemTemp.createTempSync('vector-ui-');
        final src = File.fromUri(dir.uri.resolve('новый.txt'))
          ..writeAsStringSync('Следующая версия');
        addTearDown(() => dir.deleteSync(recursive: true));
        final run = WorkspaceStore.runIsolated;
        WorkspaceStore.runIsolated = <T>(FutureOr<T> Function() task) async =>
            task();
        addTearDown(() => WorkspaceStore.runIsolated = run);
        int writes = 0;
        await t.pumpWidget(
          MaterialApp(
            theme: ThemeData.dark(),
            home: Scaffold(
              body: LabFiles(
                project: p,
                store: store,
                folder: null,
                nextOrder: () => 0,
                pickReplacement: () async => src.path,
                commit: (change, rollback) async {
                  change();
                  writes++;
                  return true;
                },
              ),
            ),
          ),
        );
        await t.pumpAndSettle();
        Future<void> tap(Finder f) async {
          await t.tap(f);
          await t.pumpAndSettle();
        }

        Future<void> key(LogicalKeyboardKey k) async {
          await t.sendKeyEvent(k);
          await t.pumpAndSettle();
        }

        final open = find.byTooltip('Версии и замена файла');
        await tap(open);
        await key(LogicalKeyboardKey.escape);
        expect(writes, 0);
        await tap(open);
        await tap(find.text('Выбрать замену'));
        expect(find.text('Следующая версия'), findsOneWidget);
        for (
          int i = 0;
          i < 8 && !Focus.of(t.element(find.text('Заменить'))).hasFocus;
          i++
        ) {
          await key(LogicalKeyboardKey.tab);
        }
        await key(LogicalKeyboardKey.enter);
        expect(writes, 1);
        expect(inspect().current.excerpt, 'Следующая версия');
        await tap(open);
        await tap(find.text('Посмотреть'));
        p['members'] = [];
        await tap(find.text('Восстановить'));
        expect(writes, 1);
        p['members'] = ['me'];
        await tap(open);
        await tap(find.text('Посмотреть'));
        await tap(find.text('Восстановить'));
        expect(writes, 2);
        expect(inspect().current.excerpt, 'abc');
        expect(src.readAsStringSync(), 'Следующая версия');
        await t.pumpWidget(const SizedBox());
      },
    );
  }
}
