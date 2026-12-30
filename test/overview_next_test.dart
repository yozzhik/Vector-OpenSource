import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:vector/data/vector_document.dart';
import 'package:vector/features/overview/overview_data.dart';

void main() {
  final now = DateTime(2026, 12, 28);
  VectorDocument fixture() => VectorDocument.decode(
    jsonEncode({
      'projects': [
        for (final id in ['p', 'q', 'hidden', 'archived'])
          {
            'id': id,
            'title': 'Студия',
            'members': ['me'],
            'hidden': id == 'hidden',
            'archived': id == 'archived',
            'notes': [],
            'stagesOn': true,
            'stages': [
              {'id': 'a'},
              {
                'id': 'b',
                'predecessors': [
                  {'projectId': id, 'stageId': 'a'},
                ],
              },
              {
                'id': 'c',
                'predecessors': [
                  {'projectId': id, 'stageId': 'b'},
                ],
              },
            ],
          },
      ],
      'tasks': [
        {
          'id': 'old',
          'projectId': 'hidden',
          'title': 'Скрыта',
          'due': '2020-01-01',
        },
        {
          'id': 'past',
          'projectId': 'archived',
          'title': 'Архив',
          'due': '2020-01-01',
        },
        {
          'id': 'x',
          'projectId': 'q',
          'stageId': 'a',
          'assignee': 'other',
          'title': 'Чужая',
          'due': '2020-01-02',
        },
        {
          'id': 'a',
          'projectId': 'p',
          'stageId': 'a',
          'title': 'Готово',
          'status': 'done',
          'due': '2020-01-03',
        },
        {
          'id': 'qc',
          'projectId': 'q',
          'stageId': 'c',
          'title': 'Заблокирована',
          'due': '2020-01-04',
        },
        {
          'id': 'pc',
          'projectId': 'p',
          'stageId': 'c',
          'title': 'Монтаж',
          'due': '2026-12-27',
        },
        {
          'id': 'me',
          'list': 'personal',
          'title': 'Личная',
          'priority': 'low',
          'due': '2026-12-28',
        },
        {
          'id': 'pb',
          'projectId': 'p',
          'stageId': 'b',
          'title': 'Запись',
          'priority': 'high',
          'due': '2026-12-28',
        },
      ],
      'planning': [
        {'id': 'goal', 'title': 'Пилот', 'parent': null},
        {'id': 'branch', 'title': 'Студия', 'projectId': 'p', 'parent': 'goal'},
        {'id': 'other', 'title': 'Архив', 'parent': null},
      ],
    }),
  );
  OverviewData read(VectorDocument doc) => OverviewData(doc, now, []);
  test('one actionable task, scoped readiness and project purpose, without mutations', () {
    final doc = fixture();
    final before = jsonEncode(doc.data);
    final overview = read(doc);
    expect(overview.next?['id'], 'pb');
    expect(overview.nextProject?['id'], 'p');
    expect(overview.nextGoal?['id'], 'goal');
    expect(jsonEncode(doc.data), before);
    final tasks = doc.data['tasks'] as List;
    tasks.last['status'] = 'done';
    expect(read(doc).next?['id'], 'pc');
    tasks[3]['status'] = 'todo';
    tasks[3]['assignee'] = 'other';
    expect(read(doc).next?['id'], 'me');
    tasks[6]['status'] = 'done';
    expect(read(doc).next, isNull);
  });
  test(
    'broken predecessors and multiple goals never manufacture a recommendation',
    () {
      final doc = fixture();
      doc.data['planning'].add({
        'id': 'branch2',
        'projectId': 'p',
        'parent': 'other',
      });
      expect(read(doc).nextGoal, isNull);
      doc.data['planning'].add({
        'id': 'direct',
        'taskId': 'pb',
        'parent': 'other',
      });
      expect(read(doc).nextGoal?['id'], 'other');
      doc.data['projects'][0]['stages'][1]['predecessors'][0]['stageId'] =
          'deleted';
      expect(read(doc).next?['id'], 'me');
      expect(read(doc).nextGoal, isNull);
    },
  );
}
