import 'package:flutter_test/flutter_test.dart';
import 'package:vector/data/vector_document.dart';
import 'package:vector/domain/note_links.dart';

void main() {
  test('Links prefer the local project and deduplicate inbound aliases', () {
    final a = {'id': 'a', 'title': 'Ёж'};
    final b = {'id': 'b', 'title': 'Еж'};
    final c = {
      'id': 'c',
      'title': 'Текст',
      'body': '[[ёж]] [[note:b|ещё]] [[note:a]]',
    };
    final first = {
          'notes': [a],
        },
        second = {
          'notes': [b, c],
        };
    final links = NoteLinks([first, second]);
    expect(links.resolve(second, 'ЁЖ')?.note, same(b));
    expect(links.resolve(first, 'еж')?.note, same(a));
    expect(links.resolve(second, 'note:a')?.note, same(a));
    expect(links.resolve(first, 'нет'), isNull);
    expect(links.incoming(second, b).single.note, same(c));
    expect(links.incoming(first, a).single.project, same(second));
  });

  test('Targets include projects, notes, stages, tasks and files', () {
    final project = {
      'id': 'p1',
      'title': 'Архитектура',
      'notes': [
        {'id': 'n1', 'title': 'Плата', 'body': ''},
      ],
      'stages': [
        {'id': 's1', 'title': 'Запуск'},
      ],
      'attachments': [
        {'id': 'a1', 'name': 'схема.png'},
      ],
    };
    final other = {
      'id': 'p2',
      'title': 'Другое',
      'notes': [
        {'id': 'n2', 'title': 'Плата', 'body': ''},
      ],
      'stages': [],
      'attachments': [],
    };
    final tasks = [
      {'id': 't1', 'title': 'Проверить', 'projectId': 'p1'},
      {'id': 't2', 'title': 'Чужая', 'projectId': 'p2'},
    ];
    final links = NoteLinks([project, other], tasks: tasks);
    expect(links.resolveTarget(project, 'Плата')?.id, 'n1');
    expect(links.resolveTarget(other, 'Плата')?.id, 'n2');
    expect(links.resolveTarget(project, 'note:n2')?.project, same(other));
    expect(links.resolveTarget(project, 'task:t1')?.type, LabTargetType.task);
    expect(links.resolveTarget(project, 'stage:s1')?.title, 'Запуск');
    expect(links.resolveTarget(project, 'file:a1')?.title, 'схема.png');
    expect(links.resolveTarget(project, 'схема.png')?.type, LabTargetType.file);
    expect(links.resolveTarget(project, 'task:t2')?.project, same(other));
  });

  test('Graph uses resolved links to any target and skips self links', () {
    final project = {
      'id': 'p1',
      'title': 'Архитектура',
      'notes': [
        {
          'id': 'n1',
          'title': 'Плата',
          'body': '[[Плата]] [[Запуск]] [[task:t1|Задача]] [[file:a1]] [[Нет]]',
        },
        {'id': 'n2', 'title': 'Питание', 'body': '[[note:n1]]'},
      ],
      'stages': [
        {'id': 's1', 'title': 'Запуск'},
      ],
      'attachments': [
        {'id': 'a1', 'name': 'схема.png'},
      ],
    };
    final links = NoteLinks(
      [project],
      tasks: [
        {'id': 't1', 'title': 'Собрать', 'projectId': 'p1'},
      ],
    );
    final graph = links.graph(project);
    expect(graph.nodes.map((n) => n.key).toSet(), {
      'note:p1:n1',
      'note:p1:n2',
      'stage:p1:s1',
      'task:p1:t1',
      'file:p1:a1',
    });
    expect(graph.edges.toSet(), {
      ('note:p1:n1', 'stage:p1:s1'),
      ('note:p1:n1', 'task:p1:t1'),
      ('note:p1:n1', 'file:p1:a1'),
      ('note:p1:n2', 'note:p1:n1'),
    });
  });

  test('file name changes invalidate the index even with a metadata title', () {
    final file = <String, dynamic>{'id': 'f', 'name': 'old', 'title': 'meta'};
    final project = <String, dynamic>{
      'id': 'p',
      'attachments': [file],
    };
    final before = labSourcesFingerprint([project], []);
    file['name'] = 'new';
    expect(
      sameLabSources(before, labSourcesFingerprint([project], [])),
      isFalse,
    );
    expect(NoteLinks([project]).resolveTarget(project, 'new')?.id, 'f');
  });

  test('The sources fingerprint follows every field the index reads', () {
    final notes = <JsonObject>[
      {'id': 'n1', 'title': 'Плата', 'body': '[[Блок]]'},
      {'id': 'n2', 'title': 'Блок', 'body': ''},
    ];
    final project = <String, dynamic>{
      'id': 'p1',
      'title': 'Архитектура',
      'notes': notes,
      'stages': <JsonObject>[],
      'attachments': <JsonObject>[],
    };
    final tasks = <JsonObject>[
      {'id': 't1', 'title': 'Схема', 'projectId': 'p1'},
    ];
    List<Object?> sources() => labSourcesFingerprint([project], tasks);
    // Nothing changed: the index can be kept.
    expect(sameLabSources(sources(), sources()), isTrue);

    // Each change alone replaces the fingerprint.
    final changes = <void Function()>[
      () => notes[1]['body'] = '[[Плата]]',
      () => notes[1]['title'] = 'Блок питания',
      () => notes[1]['id'] = 'n9',
      () => notes.add({'id': 'n3', 'title': 'Новое', 'body': ''}),
      () => project['stages'] = <JsonObject>[
        {'id': 's1', 'title': 'Этап'},
      ],
      () => tasks[0]['title'] = 'Схема v2',
      () => tasks[0]['projectId'] = 'p2',
      () => tasks.add({'id': 't2', 'title': 'Ещё', 'projectId': 'p1'}),
    ];
    for (final change in changes) {
      final previous = sources();
      change();
      expect(
        sameLabSources(previous, sources()),
        isFalse,
        reason: 'Изменение не замечено: $change',
      );
    }
    // Unrelated fields do not rebuild the index.
    final unrelated = sources();
    tasks[0]['status'] = 'done';
    project['archived'] = true;
    final now = sources();
    final differing = [
      for (var i = 0; i < unrelated.length; i++)
        if (!identical(unrelated[i], now[i])) i,
    ];
    expect(differing, isEmpty);
    expect(
      unrelated.length,
      now.length,
      reason: 'lengths ${unrelated.length} vs ${now.length}',
    );
    expect(sameLabSources(unrelated, now), isTrue);
    // Fresh views of the same items, as a parent widget passes them.
    final view = labSourcesFingerprint([
      project,
    ], (tasks as List).cast<JsonObject>());
    project['notes'] = List.of(notes);
    expect(sameLabSources(view, sources()), isTrue);
  });
}
