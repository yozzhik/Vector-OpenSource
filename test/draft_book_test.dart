import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:vector/data/draft_book.dart';
import 'package:vector/data/workspace_store.dart';
import 'package:vector/data/windows_draft_protection.dart';

void main() {
  group('Local recovery in a locked Windows profile', () {
    late Directory dir;
    late WorkspaceStore store;
    late DraftBook book;
    late File file;
    const sample = 'Только черновик';
    final idea = draftTarget(DraftKind.idea);
    final note = draftTarget(DraftKind.note, project: 'p', id: 'n');
    final day = draftTarget(DraftKind.diary, id: '2027-01-03');
    Future<void> start() async {
      store = await WorkspaceStore.open(dir);
      book = store.recovery!;
    }

    Future<void> restart() async {
      await store.close();
      await start();
    }

    setUp(() async {
      dir = await Directory.systemTemp.createTemp('vector-recovery-');
      file = File.fromUri(dir.uri.resolve('drafts.dat'));
      await start();
    });
    tearDown(() async {
      await store.close();
      await dir.delete(recursive: true);
    });
    Future<void> seedNote() async {
      store.document.data['projects'].add(<String, dynamic>{
        'id': 'p',
        'title': 'Проект',
        'members': ['me'],
        'notes': [
          <String, dynamic>{
            'id': 'n',
            'title': 'План',
            'body': 'Версия 1',
            'updated': 15,
          },
        ],
      });
      await store.save();
    }

    test(
      'latest encrypted snapshot is opt in, never exported or indexed',
      () async {
        final owner = Object();
        book.stage(owner, idea, 'a');
        final pending = book.flush();
        book.stage(owner, idea, sample, offset: 4);
        await pending;
        await book.flush();
        expect(book.status(owner), DraftStatus.saved);
        expect(book.offer(idea), isNull);
        final export = File('${dir.path}-export.json');
        addTearDown(() async {
          if (await export.exists()) await export.delete();
        });
        await store.exportFile(export);
        expect(await export.readAsString(), isNot(contains(sample)));
        await restart();
        expect(await file.exists(), isTrue);
        for (final f in dir.listSync().whereType<File>()) {
          if (f.path.endsWith('.lock')) continue;
          expect(
            utf8.decode(await f.readAsBytes(), allowMalformed: true),
            isNot(contains(sample)),
          );
        }
        final copy = book.offer(idea)!;
        expect(copy.offset, 4);
        expect(copy.text, sample);
        expect(store.document.data['ideas'], isEmpty);
        expect(book.resume(Object(), copy), isTrue);
        expect(book.resume(Object(), copy), isFalse);
        expect(store.document.data['ideas'], isEmpty);
      },
    );

    test(
      'two unsent tasks retain separate slots, list and frozen fields',
      () async {
        final home = draftTarget(DraftKind.home);
        book.stage(Object(), home, 'one');
        book.stage(Object(), home, 'two', priority: 'high', due: '2027-01-04');
        await restart();
        expect(book.offer(draftTarget(DraftKind.personal)), isNull);
        final last = book.offer(home)!;
        expect(
          [last.text, last.priority, last.due],
          ['two', 'high', '2027-01-04'],
        );
        expect(await book.discard(last), isTrue);
        await restart();
        expect(book.offer(home)?.text, 'one');
        expect(await book.discard(book.offer(home)!), isTrue);
        expect(await file.exists(), isFalse);
      },
    );

    test('a failed replacement keeps the last local draft', () async {
      book.stage(Object(), idea, sample);
      await restart();
      await expectLater(
        book.reset(() async {
          throw const FileSystemException();
        }),
        throwsA(isA<FileSystemException>()),
      );
      await restart();
      expect(book.offer(idea)?.text, sample);
    });

    test('a failed checkpoint reports failure and retries without a cleartext fallback', () async {
      final blocked = Directory('${file.path}.tmp');
      await blocked.create();
      final owner = Object();
      book.stage(owner, idea, sample);
      await book.flush();
      expect(book.status(owner), DraftStatus.failed);
      expect(file.existsSync(), isFalse);
      await blocked.delete();
      await book.flush();
      expect(book.status(owner), DraftStatus.saved);
      await restart();
      expect(book.offer(idea)?.text, sample);
    });

    test(
      'an old submit cannot clear new typing or resurrect a sent draft',
      () async {
        final owner = Object();
        book.stage(owner, idea, sample);
        book.stage(owner, idea, 'second');
        book.finish(owner, matching: sample);
        await restart();
        expect(book.offer(idea)?.text, 'second');
        final other = Object();
        expect(book.resume(other, book.offer(idea)!), isTrue);
        book.finish(other, matching: 'second');
        await restart();
        expect(book.offer(idea), isNull);
      },
    );

    test(
      'rechecks version after restore and before writing the note',
      () async {
        await seedNote();
        book.stage(Object(), note, sample, title: 'Заметка');
        await restart();
        final row = store.document.data['projects'][0]['notes'][0];
        expect(book.resume(row, book.offer(note)!), isTrue);
        expect(book.maySaveNote(row), isTrue);
        row['body'] = 'Версия 2';
        expect(book.maySaveNote(row), isFalse);
      },
    );

    test('scope includes selected project and folder access', () async {
      await seedNote();
      final p = store.document.data['projects'][0];
      p['labFolders'] = [
        <String, dynamic>{'id': 'f', 'name': 'Книга'},
      ];
      final t = draftTarget(DraftKind.idea, project: 'p', id: 'f');
      book.stage(Object(), t, sample);
      await store.save();
      await restart();
      final item = book.offer(idea)!;
      expect(item.target, t);
      store.document.data['projects'][0]['labFolders'][0]['hidden'] = true;
      expect(book.resume(Object(), item), isFalse);
      expect(book.pending, isEmpty);
    });

    test(
      'bounded number of open drafts never displaces a live input',
      () async {
        for (var i = 0; i < DraftBook.maxCount; i++) {
          book.stage(Object(), idea, 'Строка $i');
        }
        final last = Object();
        book.stage(last, idea, sample);
        expect(book.status(last), DraftStatus.memoryOnly);
        book.finish(last);
        expect(book.status(last), isNull);
        await restart();
        expect(book.pending.length, DraftBook.maxCount);
      },
    );

    test(
      'older text with same updated stamp and reused IDs cannot overwrite',
      () async {
        await seedNote();
        book.stage(Object(), note, sample, title: 'Новое имя');
        await restart();
        final item = book.offer(note)!;
        final n = store.document.data['projects'][0]['notes'][0];
        n['body'] = 'Версия 2';
        expect(book.resume(Object(), item), isFalse);
        expect(book.offer(note), isNull);
        await store.save();
        await restart();
        expect(book.offer(note), isNull);
        expect(
          store.document.data['projects'][0]['notes'][0]['body'],
          'Версия 2',
        );
      },
    );

    test(
      'permissions and duplicate IDs checked both at display and on click',
      () async {
        await seedNote();
        book.stage(Object(), note, sample);
        book.stage(Object(), draftTarget(DraftKind.idea, project: 'p'), sample);
        await restart();
        final item = book.offer(note)!;
        final data = store.document.data;
        final p = data['projects'][0];
        p['notes'].add(<String, dynamic>{'id': 'n'});
        expect(book.offer(note), isNull);
        p['notes'].removeLast();
        data['readOnly'] = true;
        expect(book.resume(Object(), item), isFalse);
        data.remove('readOnly');
        p['members'].clear();
        expect(book.resume(Object(), item), isFalse);
        expect(book.offer(idea), isNull);
        await store.save();
        p['members'].add('me');
        await store.save();
        await restart();
        expect(book.offer(note), isNull);
        expect(book.offer(idea), isNull);
      },
    );

    test(
      'separate workspaces, import and undo cannot replay private input',
      () async {
        final id = store.document.data['activeWs'];
        book.stage(Object(), idea, sample);
        await store.selectSpace('other', createName: 'Второе');
        expect(book.offer(idea), isNull);
        await store.selectSpace(id);
        expect(book.offer(idea)?.text, sample);
        final imported = File.fromUri(dir.uri.resolve('import.json'));
        await imported.writeAsString(
          jsonEncode({
            ...store.document.data,
            'ideas': ['Другая запись'],
          }),
        );
        await store.importFile(imported);
        expect(book.offer(idea), isNull);
        book.stage(Object(), idea, 'other draft');
        await store.undo();
        await restart();
        expect(book.offer(idea), isNull);
      },
    );

    test(
      'new diary page with same date supersedes a draft for an empty day',
      () async {
        book.stage(Object(), day, sample);
        await restart();
        final old = book.offer(day)!;
        (store.document.data['diaryNotes'] ??= []).add(<String, dynamic>{
          'ownerId': 'me',
          'id': 'changed',
          'date': day.id,
          'body': 'Свежий текст',
        });
        expect(book.resume(Object(), old), isFalse);
        expect(book.offer(day), isNull);
      },
    );

    test(
      'bounded size, age, malformed ciphertext, and wrong profile fail closed',
      () async {
        final owner = Object();
        book.stage(owner, idea, 'Я' * DraftBook.maxBytes);
        expect(book.status(owner), DraftStatus.memoryOnly);
        book.stage(owner, idea, sample);
        await book.flush();
        final raw = await file.readAsBytes();
        final data = jsonDecode(utf8.decode(protectDrafts(raw, seal: false)));
        data['items'][0]['time'] = DateTime.now()
            .subtract(const Duration(days: 8))
            .millisecondsSinceEpoch;
        await file.writeAsBytes(
          protectDrafts(utf8.encode(jsonEncode(data)), seal: true),
        );
        await restart();
        expect(book.offer(idea), isNull);
        await book.flush();
        await file.writeAsBytes(raw);
        final other = DraftBook(
          File.fromUri(dir.uri.resolve('other.dat')),
          () => store.document,
        );
        await file.copy(otherPath(dir));
        await other.load();
        expect(other.offer(idea), isNull);
        await other.close();
        await file.writeAsBytes([1, 2, 3]);
        await restart();
        expect(book.offer(idea), isNull);
      },
    );
  }, skip: !Platform.isWindows);
}

String otherPath(Directory dir) =>
    File.fromUri(dir.uri.resolve('other.dat')).path;
