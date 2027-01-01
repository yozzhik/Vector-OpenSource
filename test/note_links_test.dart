import 'package:flutter_test/flutter_test.dart';
import 'package:vector/data/vector_document.dart';
import 'package:vector/domain/note_links.dart';

void main() {
  test('Picker preserves project order and filters revoked results from a warm index', () {
    final local = <String, dynamic>{
      'id': 'a',
      'title': 'Каталог',
      'members': ['me'],
      'notes': [
        for (int i = 0; i < 10; i++)
          <String, dynamic>{'id': 'n$i', 'title': 'Ёжик $i'},
      ],
    };
    final other = <String, dynamic>{
      'id': 'b',
      'title': 'Вторая',
      'members': ['me'],
      'notes': [
        <String, dynamic>{'id': 'n1', 'title': 'Ежик 11'},
      ],
    };
    final links = NoteLinks([other, local], workspace: true);
    expect(links.suggest(local, 'ЕЖ').map((t) => t.id), [
      for (int i = 0; i < 8; i++) 'n$i',
    ]);
    expect(links.suggest(local, 'ИК 1').map(qualifiedLabId), [
      'note:a:n1',
      'note:b:n1',
    ]);
    local['notes'][1]['hidden'] = true;
    expect(links.suggest(local, 'ик 1').single.project, same(other));
    other['members'] = [];
    expect(links.suggest(local, 'ик 1'), isEmpty);
    expect(links.suggest(local, 'жик 292'), isEmpty);
  });

  test(
    'Qualified references follow a rename and never fall through on deletion',
    () {
      final target = <String, dynamic>{'id': 'd:1', 'title': 'Введение'};
      final source = <String, dynamic>{'id': 'doc', 'title': 'Оглавление'};
      final notes = <JsonObject>[source, target];
      final local = <String, dynamic>{
        'id': 'a:1',
        'notes': notes,
        'members': ['me'],
      };
      final other = <String, dynamic>{
        'id': 'b',
        'members': ['me'],
        'notes': [
          <String, dynamic>{...target},
        ],
      };
      NoteLinks build() => NoteLinks([local, other], workspace: true);
      final address = qualifiedLabId(build().suggest(local, 'Введение').first);
      expect(address, 'note:a%3A1:d%3A1');
      final text = '[[$address|подпись]] и [[Введение]]';
      source['body'] = text;
      target['title'] = 'Пролог';
      expect(build().resolveTarget(local, address)?.title, 'Пролог');
      notes.remove(target);
      expect(build().resolveTarget(local, address), isNull);
      notes.add(target);
      expect(build().mentions(local, target).single.label, 'подпись');
      expect(source['body'], text);
    },
  );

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
