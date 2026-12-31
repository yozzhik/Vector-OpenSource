import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:vector/data/draft_book.dart';
import 'package:vector/data/event_draft.dart';
import 'package:vector/domain/event_time.dart';
import 'package:vector/data/workspace_store.dart';
import 'package:vector/data/windows_draft_protection.dart';
import 'package:vector/features/diary/diary_page.dart';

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
    final stage = draftTarget(DraftKind.projectTask, project: 'p', id: 'a');
    final group = draftTarget(
      DraftKind.projectTask,
      project: 'p',
      id: 'a',
      child: 'g',
    );
    Map<String, dynamic> project() {
      final p = <String, dynamic>{
        'id': 'p',
        'title': 'Альбом',
        'created': 19,
        'members': ['me'],
        'stagesOn': true,
        'stages': [
          <String, dynamic>{'id': 'a', 'title': 'Запись', 'created': 42},
        ],
        'groups': [
          <String, dynamic>{'id': 'g', 'title': 'Вокал', 'stageId': 'a'},
        ],
      };
      store.document.data['projects'].add(p);
      return p;
    }

    test('Same stage, independent tabs and rejected second writer', () async {
      project();
      await store.save();
      final first = Object(), second = Object();
      book.stage(first, stage, sample, taskId: 't1_1', offset: 3, anchor: 8);
      book.stage(second, stage, 'Второе окно', taskId: 't2_1');
      expect(book.pending, isEmpty);
      book.parkProjectTask(first);
      expect(book.offer(stage)!.text, sample);
      final resumed = Object();
      expect(book.resume(resumed, book.offer(stage)!), isTrue);
      expect(book.offer(stage), isNull);
      await book.flushForExit();
      await expectLater(
        WorkspaceStore.open(dir),
        throwsA(isA<FileSystemException>()),
      );
      await restart();
      expect(book.pending, hasLength(2));
      final row = book.offer(stage)!;
      expect(row.text, 'Второе окно');
      expect(await book.discard(row), isTrue);
      expect(book.offer(stage)!.anchor, 8);
      expect(book.offer(stage)!.offset, 3);
      await restart();
      expect(book.offer(stage)!.text, sample);
    });
    test('Identical IDs across spaces stay private and only valid members may resume', () async {
      final original = store.document.data['activeWs'];
      project();
      await store.save();
      book.stage(Object(), stage, sample, taskId: 't1_1');
      await book.flushForExit();
      await store.selectSpace('second', createName: 'Вторая');
      project();
      await store.save();
      expect(book.pending, isEmpty);
      book.stage(Object(), stage, 'Вторая задача', taskId: 't1_1');
      await restart();
      expect(book.offer(stage)!.text, 'Вторая задача');
      await store.selectSpace(original);
      expect(book.offer(stage)!.text, sample);
      store.document.data['projects'].single['members'] = [];
      expect(book.pending, isEmpty);
      await store.save();
      await store.selectSpace('second');
      expect(book.offer(stage)!.text, 'Вторая задача');
    });
    test('A renamed stage and group keep their IDs. Deletion or moving a group does not retarget text', () async {
      final p = project();
      book.stage(Object(), stage, sample, taskId: 't1_1');
      book.stage(Object(), group, 'Дубль', taskId: 't1_2');
      p['stages'].single['title'] = 'Монтаж';
      p['groups'].single['title'] = 'Партия';
      await store.save();
      await restart();
      expect(book.offer(stage)!.text, sample);
      expect(book.offer(group)!.text, 'Дубль');
      final current = store.document.data['projects'].single;
      current['groups'].single['stageId'] = null;
      expect(book.offer(group), isNull);
      current['stages'].clear();
      expect(book.pending, isEmpty);
      await store.save();
      await restart();
      expect(book.pending, isEmpty);
    });
    test('A disk error keeps the latest local copy in memory, blocks exit, allows retry and safe discard', () async {
      project();
      await store.save();
      final owner = Object();
      book.stage(owner, stage, 'Первая', taskId: 't1_1');
      await book.flush();
      final tmp = Directory('${file.path}.tmp');
      await tmp.create();
      book.stage(owner, stage, sample, taskId: 't1_1');
      await expectLater(
        book.flushForExit(),
        throwsA(isA<FileSystemException>()),
      );
      expect(book.status(owner), DraftStatus.failed);
      book.parkProjectTask(owner);
      expect(book.offer(stage)!.text, sample);
      await tmp.delete();
      await book.flushForExit();
      await restart();
      expect(book.offer(stage)!.text, sample);
      book.stage(Object(), stage, 'Ещё одна', taskId: 't2_1');
      await book.flush();
      await tmp.create();
      expect(await book.discard(book.offer(stage)!), isFalse);
      expect(book.offer(stage)!.text, sample);
      await tmp.delete();
      expect(await book.discard(book.offer(stage)!), isTrue);
      await restart();
      expect(book.offer(stage)!.text, 'Ещё одна');
    });
    test('Document saved before removal of its encrypted copy does not offer a duplicate', () async {
      project();
      await store.save();
      book.stage(Object(), stage, sample, taskId: 't1_1');
      await book.flushForExit();
      store.document.data['tasks'].add(<String, dynamic>{
        'id': 't1_1',
        'projectId': 'p',
        'stageId': 'a',
        'title': sample,
        'status': 'todo',
      });
      await store.save();
      await restart();
      expect(book.pending, isEmpty);
      expect(store.document.data['tasks'], hasLength(1));
    });
    test('Two extras and primary entry survive the same uncommitted day independently', () async {
      final draft = DiaryDraft(store, day.id!);
      draft.addNote();
      draft.rename('Встреча');
      draft.edit('Юг');
      draft.addNote();
      draft.rename('Встреча');
      draft.edit('Север');
      draft.selectNote(null);
      draft.edit('Главная');
      final ids = [
        for (final n in store.document.data['diaryNotes'].single['extraNotes'])
          n['id'],
      ];
      draft.dispose();
      await restart();
      expect(store.document.data['diaryNotes'] ?? [], isEmpty);
      final extras = book.pending.where((e) => e.child != null);
      expect(extras.map((e) => e.child), unorderedEquals(ids));
      expect(
        extras.map((e) => book.offer(e)!.text),
        unorderedEquals(['Юг', 'Север']),
      );
      expect(book.offer(day)!.text, 'Главная');
      expect(await book.discard(book.offer(extras.first)!), isTrue);
      await restart();
      expect(book.pending, hasLength(2));
      expect(
        book.offer(book.pending.firstWhere((e) => e.child != null))!.title,
        'Встреча',
      );
    });

    test(
      'Edits made during another save use the snapshot that reached disk',
      () async {
        final draft = DiaryDraft(store, day.id!);
        draft.addNote();
        draft.rename('План');
        draft.edit('Первая');
        final saving = store.save();
        draft.edit('Вторая');
        draft.dispose();
        await saving;
        await restart();
        expect(
          store.document.data['diaryNotes'].single['extraNotes'].single['body'],
          'Первая',
        );
        expect(book.offer(book.pending.single)!.text, 'Вторая');
      },
    );

    test('Archived, missing, duplicate, foreign or changed entries cannot claim an extra checkpoint', () async {
      final draft = DiaryDraft(store, day.id!);
      draft.addNote();
      draft.rename('Архив');
      draft.edit('Версия 1');
      await draft.flush();
      draft.edit('Правки');
      draft.dispose();
      await restart();
      final t = book.pending.single;
      final item = book.offer(t)!;
      final parent = store.document.data['diaryNotes'].single;
      final notes = parent['extraNotes'] as List;
      final row = notes.single;
      for (final key in ['hidden', 'archived', 'readonly', 'readOnly']) {
        row[key] = true;
        expect(book.offer(t), isNull);
        row.remove(key);
        parent[key] = true;
        expect(book.offer(t), isNull);
        parent.remove(key);
      }
      notes.add(Map<String, dynamic>.from(row));
      expect(book.offer(t), isNull);
      notes.removeLast();
      notes.clear();
      expect(book.offer(t), isNull);
      notes.add(row);
      row['ownerId'] = 'other';
      expect(book.offer(t), isNull);
      row['ownerId'] = 'me';
      expect(book.offer(t), same(item));
      row['body'] = 'Версия 2';
      expect(book.resume(Object(), item), isFalse);
      await store.save();
      await restart();
      expect(book.pending, isEmpty);
    });

    test(
      'Malformed dates or arbitrary missing child identifiers are rejected',
      () async {
        for (final t in [
          draftTarget(DraftKind.diary, id: '2027-02-29', child: 'note:1:2'),
          draftTarget(DraftKind.diary, id: day.id, child: 'external'),
          draftTarget(DraftKind.diary, id: day.id, child: ''),
        ]) {
          final owner = Object();
          book.stage(owner, t, 'Текст');
          expect(book.status(owner), isNull);
        }
      },
    );
    test('Interrupting the first restore does not strand a second uncommitted sibling', () async {
      for (final n in [1, 2]) {
        book.stage(
          Object(),
          draftTarget(DraftKind.diary, id: day.id, child: 'note:8:$n'),
          'Текст $n',
          title: 'План',
        );
      }
      await restart();
      final draft = DiaryDraft(store, day.id!);
      draft.edit('Несохранённое начало дня');
      draft.dispose();
      await restart();
      expect(book.pending.where((e) => e.child != null), hasLength(2));
      expect(book.offer(day)!.text, 'Несохранённое начало дня');
      expect(store.document.data['diaryNotes'] ?? [], isEmpty);
    });

    test(
      'Give up extra after a workspace import even when the day and ID match',
      () async {
        final draft = DiaryDraft(store, day.id!);
        draft.addNote();
        draft.edit('Записано');
        await draft.flush();
        final data = jsonDecode(store.document.encode());
        draft.rename('Правки заголовка');
        draft.dispose();
        await restart();
        expect(book.offer(book.pending.single)!.title, 'Правки заголовка');
        final imported = File.fromUri(dir.uri.resolve('copy.json'));
        data['diaryNotes'].single['body'] = 'Новая версия';
        await imported.writeAsString(jsonEncode(data));
        await store.importFile(imported);
        await restart();
        expect(book.pending, isEmpty);
        expect(
          store.document.data['diaryNotes'].single['body'],
          'Новая версия',
        );
      },
    );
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

    const form = EventDraft(
      start: '2031-12-31',
      end: '2032-01-01',
      allDay: false,
      begin: '23:30',
      finish: '0:',
      zone: 'UTC',
      availability: 'TRANSPARENT',
      editingTime: true,
    );
    test('Two same-name events remain private across shutdown, re-park and discard', () async {
      await seedNote();
      for (final n in [1, 2]) {
        final owner = Object();
        book.stage(
          owner,
          draftTarget(
            DraftKind.newEvent,
            project: 'p',
            origin: 'p',
            id: 'ev700_$n',
          ),
          '$sample $n',
          title: 'План',
          offset: 2,
          event: form,
        );
        expect(book.pendingEvents, isEmpty);
      }
      await restart();
      expect(store.document.data['events'], isEmpty);
      expect(jsonEncode(store.document.data), isNot(contains(sample)));
      expect(
        utf8.decode(await file.readAsBytes(), allowMalformed: true),
        isNot(contains(sample)),
      );
      expect(book.pendingEvents, hasLength(2));
      final row = book.pendingEvents.firstWhere(
        (x) => x.target.id == 'ev700_1',
      );
      expect(row.event!.encode(), form.encode());
      expect(row.text, '$sample 1');
      final editor = Object();
      expect(book.resume(editor, row), isTrue);
      expect(book.resume(Object(), row), isFalse);
      book.parkEvent(editor);
      expect(book.pendingEvents, hasLength(2));
      expect(await book.discard(row), isTrue);
      await restart();
      expect(book.pendingEvents.single.target.id, 'ev700_2');
      store.document.data['events'].add(<String, dynamic>{
        'id': 'ev700_2',
        'title': 'План',
      });
      expect(book.pendingEvents, isEmpty);
    });

    test('Event transfers require source, origin, destination and a fresh revision', () async {
      await seedNote();
      for (final id in ['q', 'r']) {
        store.document.data['projects'].add(<String, dynamic>{
          'id': id,
          'title': 'Проект',
          'members': ['me'],
        });
      }
      store.document.data['events'].add(<String, dynamic>{
        'id': 'a',
        'projectId': 'p',
        'title': 'План',
        'start': '2031-12-30',
        'end': '2031-12-30',
        'note': 'Оригинал',
      });
      await store.save();
      final t = draftTarget(
        DraftKind.eventEdit,
        id: 'a',
        origin: 'q',
        project: 'r',
      );
      book.stage(Object(), t, sample, title: 'План', event: form);
      await restart();
      final row = book.pendingEvents.single;
      final data = store.document.data;
      for (final p in data['projects']) {
        p['members'].clear();
        expect(book.resume(Object(), row), isFalse);
        p['members'].add('me');
        p['archived'] = true;
        expect(book.pendingEvents, isEmpty);
        p.remove('archived');
      }
      expect(book.pendingEvents.single, row);
      data['events'].single['note'] = 'Новее';
      expect(book.resume(Object(), row), isFalse);
      await store.save();
      await restart();
      expect(book.pendingEvents, isEmpty);
      expect(store.document.data['events'].single['note'], 'Новее');
    });

    test(
      'A task block or a missing original cannot become a pending event edit',
      () async {
        final owner = Object();
        final t = draftTarget(DraftKind.eventEdit, id: 'block');
        book.stage(owner, t, sample, title: 'План', event: form);
        store.document.data['events'].add(<String, dynamic>{
          'id': 'block',
          'taskPlan': {'taskId': 't'},
        });
        book.stage(owner, t, sample, title: 'План', event: form);
        book.parkEvent(owner);
        expect(book.pendingEvents, isEmpty);
        expect(
          EventDraft.read({...form.encode(), 'start': '2031-02-31'}),
          isNull,
        );
      },
    );

    test('A confirmed event uses the draft ID, including a stale checkpoint after a crash', () async {
      final target = draftTarget(DraftKind.newEvent, id: 'ev801_2');
      book.stage(Object(), target, sample, title: 'Встреча', event: form);
      await restart();
      final item = book.pendingEvents.single;
      final checkpoint = await file.readAsBytes();
      final op = EventEdit(store.document.data, null, item.target.id!);
      expect(book.resume(op, item), isTrue);
      final event = await op.commit(
        store,
        title: item.title!,
        note: item.text,
        hours: (
          start: form.start,
          end: form.end,
          allDay: false,
          begin: form.begin,
          finish: '00:00',
          zone: form.zone,
        ),
        projectId: null,
      );
      expect(event!['id'], target.id);
      expect(event['end'], form.start);
      expect(event['localInterval']['endDay'], form.end);
      await store.close();
      // A force stop between committing the document and clearing drafts.dat.
      await file.writeAsBytes(checkpoint, flush: true);
      await start();
      expect(book.pendingEvents, isEmpty);
      expect(store.document.data['events'].single['id'], target.id);
      expect(store.document.data['events'].single['note'], sample);
    });

    test(
      'Event checkpoint budget includes the title and structured interval',
      () async {
        final owner = Object();
        final target = draftTarget(DraftKind.newEvent, id: 'ev400_9');
        book.stage(
          owner,
          target,
          '',
          title: 'ю' * (DraftBook.maxBytes ~/ 2),
          event: form,
        );
        expect(book.status(owner), DraftStatus.memoryOnly);
        book.parkEvent(owner);
        await restart();
        expect(book.pendingEvents, isEmpty);
        expect(store.document.data['events'], isEmpty);
      },
    );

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

    test('A subtask draft survives restart privately and requires the same writable task', () async {
      final target = draftTarget(DraftKind.subtask, id: 'job', origin: 'home');
      store.document.data['tasks'].add(<String, dynamic>{
        'id': 'job',
        'list': 'home',
        'created': 1,
        'title': 'Тираж',
        'status': 'todo',
        'subs': [],
        'comments': [],
      });
      await store.save();
      book.stage(Object(), target, sample, offset: 4);
      await restart();
      expect(
        await file.readAsBytes(),
        isNot(containsAllInOrder(utf8.encode(sample))),
      );
      final task = store.document.data['tasks'].single;
      expect(task['subs'], isEmpty);
      expect(book.offer(target)?.text, sample);
      expect(book.offer(target)?.offset, 4);
      task['readOnly'] = true;
      expect(book.offer(target), isNull);
      task.remove('readOnly');
      task['created'] = 2;
      expect(book.offer(target), isNull);
      task['created'] = 1;
      task['subs'].add({'id': 'submitted', 'title': sample});
      expect(book.offer(target), isNull);
    });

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
