import 'dart:convert';
import 'dart:io';

import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:vector/data/vector_document.dart';
import 'package:vector/data/workspace_store.dart';
import 'package:vector/domain/attachments.dart';
import 'package:vector/features/diary/diary_page.dart';

void main() {
  const date = '2031-12-31';
  late Directory root;
  late WorkspaceStore store;
  late DiaryDraft day;
  late JsonObject first, second, original;
  late File a, b;
  DiaryFiles files() => DiaryFiles.of(day)!;
  setUp(() async {
    root = await Directory.systemTemp.createTemp('vector-personal-');
    store = await WorkspaceStore.open(
      Directory.fromUri(root.uri.resolve('data/')),
    );
    first = {'id': 'one', 'ownerId': 'me', 'body': 'A', 'title': 'Монтаж'};
    second = {'id': 'two', 'ownerId': 'me', 'body': 'B', 'title': 'Маршрут'};
    original = {
      'id': 'original',
      'body': 'День',
      'date': date,
      'ownerId': 'me',
      'extraNotes': [first, second],
    };
    store.document.data['diaryNotes'] = [
      for (var i = 26; i <= 30; i++)
        <String, dynamic>{
          'id': 'old$i',
          'date': '2031-12-$i',
          'ownerId': 'me',
          'body': '$i',
        },
      original,
    ];
    day = DiaryDraft(store, date)..selectNote(first);
    a = await File.fromUri(root.uri.resolve('a/plan.txt'))
        .create(recursive: true);
    b = await File.fromUri(root.uri.resolve('b/plan.txt'))
        .create(recursive: true);
    await a.writeAsString('Первая');
    await b.writeAsString('Вторая');
    await store.save();
  });
  tearDown(() async {
    day.dispose();
    await store.close();
    await root.delete(recursive: true);
  });

  test(
    'Same name, different notes, archive, restart and two backup imports',
    () async {
      final before = jsonEncode(store.document.data['projects']);
      await files().attach(() async => a.path);
      final one = files().items.single;
      expect(one['type'], 'text/plain');
      await files().archive(one, true);
      day.selectNote(second);
      await files().attach(() async => b.path);
      final two = files().items.single;
      expect(one['id'], isNot(two['id']));
      expect(one['sha256'], isNot(two['sha256']));
      expect(two['name'], one['name']);
      await expectLater(files().inspect(one), throwsFormatException);
      day.selectNote(null);
      expect(files().items, isEmpty);
      expect(original['body'], 'День');
      expect(jsonEncode(store.document.data['projects']), before);
      final snapshot = jsonEncode(store.document.data['diaryNotes']);
      final dir = store.directory;
      day.dispose();
      await store.close();
      store = await WorkspaceStore.open(dir);
      day = DiaryDraft(store, date);
      expect(jsonEncode(store.document.data['diaryNotes']), snapshot);
      final out = File.fromUri(root.uri.resolve('backup.json'));
      await store.exportFile(out);
      expect(
        await out.readAsString(),
        isNot(contains(root.path.split('vector-personal-').last)),
      );
      final copyDir = Directory.fromUri(root.uri.resolve('copy/'));
      final dest = await WorkspaceStore.open(copyDir);
      await dest.importFile(out);
      await dest.importFile(out);
      await dest.close();
      final restored = await WorkspaceStore.open(copyDir);
      final rows = restored.document.data['diaryNotes'];
      expect(jsonEncode(rows), snapshot);
      final draft = DiaryDraft(restored, date)
        ..selectNote(rows.last['extraNotes'][0]);
      final archived = DiaryFiles.of(draft)!.items.single;
      expect(archived['archived'], isTrue);
      await DiaryFiles.of(draft)!.archive(archived, false);
      final active = DiaryFiles.of(draft)!;
      expect(active.items.single['id'], one['id']);
      expect((await active.inspect(active.items.single)).hash, one['sha256']);
      final saved = File.fromUri(root.uri.resolve('result.txt'));
      await active.copy(active.items.single, (_) async => saved.path);
      expect(await saved.readAsBytes(), await a.readAsBytes());
      draft.selectNote(rows.last['extraNotes'][1]);
      final other = DiaryFiles.of(draft)!;
      expect((await other.inspect(other.items.single)).excerpt, 'Вторая');
      draft.dispose();
      await restored.close();
    },
  );

  test(
    'Cancel, readonly and changing the target during selection write nothing',
    () async {
      expect(await files().attach(() async => null), isFalse);
      first['readOnly'] = true;
      await expectLater(
        files().attach(() async => fail('readonly picker')),
        throwsFormatException,
      );
      first.remove('readOnly');
      await expectLater(
        files().attach(() async {
          day.selectNote(second);
          return a.path;
        }),
        throwsFormatException,
      );
      expect(files().items, isEmpty);
      await expectLater(
        files().attach(() async {
          original['readonly'] = true;
          return b.path;
        }),
        throwsFormatException,
      );
      expect(first.containsKey('diaryFiles'), isFalse);
      expect(second.containsKey('diaryFiles'), isFalse);
    },
  );

  test(
    'Size boundary, refused path, unsafe format and copy without overwrite',
    () async {
      day.selectNote(null);
      await a.writeAsBytes(List.filled(attachmentLimit + 1, 65));
      await expectLater(
        files().attach(() async => a.path),
        throwsFormatException,
      );
      await a.writeAsString('MZ invalid');
      await expectLater(
        files().attach(() async => a.path),
        throwsFormatException,
      );
      await expectLater(
        files().attach(() async => 'https://invalid.invalid/p.pdf'),
        throwsFormatException,
      );
      await a.writeAsBytes(List.filled(attachmentLimit, 66));
      await files().attach(() async => a.path);
      final file = files().items.single;
      expect((await files().inspect(file)).size, attachmentLimit);
      expect(await files().copy(file, (_) async => null), isFalse);
      for (final path in [
        b.path,
        '${root.path}/b/../no.txt',
        '${root.path}/a/b.exe',
        '${store.directory.path}/private.txt',
      ]) {
        await expectLater(
          files().copy(file, (_) async => path),
          throwsFormatException,
        );
      }
      expect(await b.readAsString(), 'Вторая');
      expect(original['body'], 'День');
    },
  );

  test('Binding, workspace, owner, hash and name are checked before preview and save', () async {
    await files().attach(() async => a.path);
    final scope = files();
    final file = scope.items.single;
    final path = File.fromUri(root.uri.resolve('no.txt'));
    for (final item in {
      'workspace': 'other',
      'date': '2019-01-02',
      'ownerId': 'other',
      'noteId': 'two',
      'dayId': 'other',
      'name': '../plan.txt',
      'extra': false,
    }.entries) {
      final old = file[item.key];
      file[item.key] = item.value;
      expect(DiaryFiles.of(day), isNull);
      await expectLater(scope.inspect(file), throwsFormatException);
      file[item.key] = old;
    }
    second['diaryFiles'] = [file];
    day.selectNote(second);
    expect(DiaryFiles.of(day), isNull);
    day.selectNote(first);
    final bytes = file['payload'];
    file['payload'] = 'data:text/plain;base64,QUJD';
    await expectLater(scope.inspect(file), throwsFormatException);
    file['payload'] = bytes;
    await expectLater(
      scope.copy(file, (_) async {
        first['hidden'] = true;
        return path.path;
      }),
      throwsFormatException,
    );
    expect(await path.exists(), isFalse);
    first.remove('hidden');
    file['sha256'] = '0' * 64;
    await expectLater(scope.inspect(file), throwsFormatException);
    await store.selectSpace('other', createName: 'Другой');
    expect(scope.current(), isFalse);
    expect(store.document.data['diaryNotes'], isNull);
  });

  test('Failed commits rollback and a double click never duplicates', () async {
    final block = Directory.fromUri(
      store.directory.uri.resolve('workspace.json.tmp'),
    );
    await block.create();
    await expectLater(
      files().attach(() async => a.path),
      throwsA(isA<FileSystemException>()),
    );
    expect(first.containsKey('diaryFiles'), isFalse);
    await block.delete();
    final attaching = files().attach(() async => a.path);
    expect(await files().attach(() async => fail('duplicate picker')), isFalse);
    expect(await attaching, isTrue);
    await expectLater(
      files().attach(() async => a.path),
      throwsFormatException,
    );
    final f = files().items.single;
    await block.create();
    await expectLater(
      files().archive(f, true),
      throwsA(isA<FileSystemException>()),
    );
    await block.delete();
    expect(files().items.single, same(f));
    expect(f['archived'], isNull);
    day.setArchived(first, true);
    await day.flush();
    expect(files().items, isEmpty);
    day.setArchived(first, false);
    await day.flush();
    expect(files().items.single, same(f));
  });

  testWidgets('Tab to the file, Enter for plain preview, Escape to return', (
    t,
  ) async {
    t.view.physicalSize = const Size(800, 650);
    t.view.devicePixelRatio = 1;
    t.platformDispatcher.accessibilityFeaturesTestValue =
        const FakeAccessibilityFeatures(disableAnimations: true);
    addTearDown(() {
      t.view.resetPhysicalSize();
      t.view.resetDevicePixelRatio();
      t.platformDispatcher.clearAccessibilityFeaturesTestValue();
    });
    await t.runAsync(() => files().attach(() async => a.path));
    await t.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: DiaryPage(
            draft: day,
            onToday: () {},
            clock: () => DateTime(2032),
          ),
        ),
      ),
    );
    await t.pumpAndSettle();
    final label = find.textContaining('plan.txt');
    expect(label, findsOneWidget);
    final node = Focus.of(t.element(label));
    for (var i = 0; i < 16 && !node.hasFocus; i++) {
      await t.sendKeyEvent(LogicalKeyboardKey.tab);
      await t.pump();
    }
    expect(node.hasFocus, isTrue);
    await t.runAsync(() => t.sendKeyEvent(LogicalKeyboardKey.enter));
    for (
      var i = 0;
      i < 60 && find.text('Сохранить копию').evaluate().isEmpty;
      i++
    ) {
      await t.runAsync(
        () => Future<void>.delayed(const Duration(milliseconds: 10)),
      );
      await t.pump();
    }
    await t.pumpAndSettle();
    expect(find.text('Первая'), findsOneWidget);
    expect(find.text('Сохранить копию'), findsOneWidget);
    await t.runAsync(() => t.sendKeyEvent(LogicalKeyboardKey.escape));
    for (
      var i = 0;
      i < 50 && find.text('Сохранить копию').evaluate().isNotEmpty;
      i++
    ) {
      await t.runAsync(
        () => Future<void>.delayed(const Duration(milliseconds: 10)),
      );
      await t.pump(const Duration(milliseconds: 20));
    }
    await t.pumpAndSettle();
    expect(find.text('Сохранить копию'), findsNothing);
    expect(files().items, hasLength(1));
    expect(day.controller.text, 'A');
    await t.pumpWidget(const SizedBox());
  });
}
