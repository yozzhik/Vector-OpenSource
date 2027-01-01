import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';
import 'package:vector/data/note_history.dart';
import 'package:vector/data/vector_document.dart';
import 'package:vector/domain/attachments.dart';
import 'package:vector/domain/note_links.dart';
import 'package:vector/domain/note_comparison.dart';
import 'package:vector/features/notes/lab_files.dart';

void main() {
  test('Same basename in separate folders, case collision and an occupied export never overwrite bytes', () async {
    final root = await Directory.systemTemp.createTemp('vector-file-pair-');
    addTearDown(() => root.delete(recursive: true));
    final paths = <String>[];
    for (final i in [1, 2]) {
      final f = File.fromUri(root.uri.resolve('input$i/part.txt'));
      await f.parent.create(recursive: true);
      await f.writeAsBytes([i, 66]);
      paths.add(f.path);
    }
    final result = await readLabFiles(
      paths,
      folder: null,
      order: 1,
      existing: ['PART.txt', 'part (2).txt'],
    );
    expect(result.added.map((f) => f['name']), [
      'part (3).txt',
      'part (4).txt',
    ]);
    expect(result.added.map((f) => f['id']).toSet(), hasLength(2));
    final copy = File.fromUri(root.uri.resolve('part.txt'));
    await saveAttachmentToDisk(
      result.added.first,
      pickPath: (_) async => copy.path,
    );
    await expectLater(
      saveAttachmentToDisk(result.added.last, pickPath: (_) async => copy.path),
      throwsFormatException,
    );
    expect(await copy.readAsBytes(), [1, 66]);
    final forbidden = File.fromUri(root.uri.resolve('other.txt'));
    await expectLater(
      saveAttachmentToDisk(
        result.added.last,
        directory: root.path,
        pickPath: (_) async => forbidden.path,
      ),
      throwsFormatException,
    );
    expect(await forbidden.exists(), isFalse);
    for (final (i, path) in paths.indexed) {
      expect(await File(path).readAsBytes(), [i + 1, 66]);
    }
  });
  test('Restoring and undoing at capacity preserves the earlier history even on failed undo', () {
    final n = <String, dynamic>{'id': 'n', 'body': '0'};
    final p = <String, dynamic>{
      'id': 'p',
      'members': ['me'],
      'notes': [n],
    };
    final data = <String, dynamic>{
      'activeWs': 'a',
      'projects': [p],
    };
    for (int i = 1; i <= 12; i++) {
      NoteHistory().write(n, '$i', now: i);
    }
    final original = jsonEncode(n);
    final command = NoteRestore(NoteHistoryReview(data, p, n), '0');
    final applied = jsonEncode(n);
    expect(NoteHistory.entries(n).first.body, '12');
    final rollback = command.undo(data);
    expect(jsonEncode(n), original);
    rollback();
    expect(jsonEncode(n), applied);
    data['activeWs'] = 'b';
    expect(() => command.undo(data), throwsStateError);
    data['activeWs'] = 'a';
    command.undo(data);
    expect(jsonEncode(n), original);
    expect(NoteHistory.entries(n).last.body, '0');
    expect(() => command.undo(data), throwsStateError);
  });
  test('Review separates removed, new and retained links. Missing bytes and duplicate names remain explicit', () {
    JsonObject file(String id) => makeAttachment(
      id: id,
      name: 'part.txt',
      bytes: Uint8List.fromList([65]),
      folder: null,
      order: 1,
    );
    final a = file('x:1'), b = file('y'), c = file('z');
    final note = <String, dynamic>{'id': 'n', 'title': 'Черновик'};
    final p = <String, dynamic>{
      'id': 'a:1',
      'members': ['me'],
      'notes': [note],
      'attachments': [a, b, c],
    };
    final q = <String, dynamic>{
      'id': 'q',
      'members': ['me'],
      'attachments': [file('x:1')],
    };
    final links = NoteLinks([p, q], workspace: true);
    final target = links.targetsFrom(p).firstWhere((t) => identical(t.item, a));
    final link = labReference(target);
    expect(link, '[[file:a%3A1:x%3A1|part.txt]]');
    expect(
      linkedFile(a, [
        {'body': link},
      ], projectId: 'a:1'),
      isTrue,
    );
    final diff = NoteComparison(
      'Заголовок\n[[file:y]] [[file:z]]',
      'Заголовок\n$link [[file:z]] $link\n`[[file:y]]`\n~~~\n[[file:y]]\n~~~',
      p,
      note,
      links,
    );
    expect(diff.line, 2);
    expect(diff.files.map((v) => v.change), [
      ReferenceChange.added,
      ReferenceChange.removed,
      ReferenceChange.kept,
    ]);
    expect(diff.files.first.ref.file, same(a));
    expect(hasAttachmentData(a), isTrue);
    a['data'] = 'data:text/plain;base64,?';
    expect(hasAttachmentData(a), isFalse);
    expect(
      NoteComparison(
        '',
        '![[part.txt]]',
        p,
        note,
        links,
      ).files.single.ref.problem,
      contains('Несколько'),
    );
    p['attachments'].remove(a);
    final next = NoteLinks([p, q], workspace: true);
    expect(next.resolveTarget(p, 'file:a%3A1:x%3A1'), isNull);
    expect(
      NoteComparison('', link, p, note, next).files.single.ref.problem,
      contains('недоступен'),
    );
    note['mdImport'] = {};
    expect(NoteComparison('', link, p, note, next).files, isEmpty);
  });
  test('Text checkpoints do not copy file payloads while typing', () {
    final data = makeAttachment(
      id: 'x',
      name: 'part.txt',
      bytes: Uint8List(attachmentLimit),
      folder: null,
      order: 1,
    );
    final n = <String, dynamic>{'id': 'n', 'body': '[[file:p:x|part.txt]]'};
    final note = NoteHistory();
    for (var i = 0; i < 100; i++) {
      note.write(n, '[[file:p:x|part.txt]] $i', now: i + 1);
    }
    expect(NoteHistory.entries(n), hasLength(1));
    expect(utf8.encode(jsonEncode(n)).length, lessThan(300));
    expect(attachmentBytes(data), hasLength(attachmentLimit));
  });
}
