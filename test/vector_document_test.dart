import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:vector/data/vector_document.dart';

void main() {
  test('legacy hierarchy migrates in active and saved workspaces', () {
    final workspace = {
      'projects': [
        {
          'id': 'p',
          'attachments': [
            {'id': 'file', 'content': 'sample'},
          ],
          'stages': [
            {'id': 'root'},
            {'id': 'child', 'title': 'A', 'parentId': 'root'},
            {'id': 'leaf', 'title': 'B', 'parentId': 'child', 'color': 'red'},
          ],
        },
      ],
      'tasks': [
        {'projectId': 'p', 'stageId': 'leaf'},
        {'projectId': 'p', 'stageId': 'missing'},
        {'projectId': 'p', 'previousStageId': 'root'},
      ],
    };
    final document = VectorDocument.decode(
      jsonEncode({
        ...workspace,
        'extra': {'preserved': true},
        'workspaces': [
          {'id': 'ws', 'data': workspace},
        ],
      }),
    );
    expect(document.data['activeWs'], 'ws');
    expect(document.data['extra'], {'preserved': true});
    for (final data in [
      document.data,
      document.data['workspaces'][0]['data'],
    ]) {
      final project = data['projects'][0];
      expect(project['stages'], [
        {'id': 'root'},
      ]);
      expect(project['groups'][1], {
        'id': 'leaf',
        'title': 'A / B',
        'color': 'red',
        'stageId': 'root',
      });
      expect(project['attachments'], workspace['projects']![0]['attachments']);
      final tasks = data['tasks'];
      expect(tasks[0]['groupId'], 'leaf');
      expect(tasks[0]['stageId'], 'root');
      expect(tasks[1]['stageId'], isNull);
      expect(tasks[1]['previousStageId'], 'missing');
      expect(tasks[2]['stageId'], 'root');
    }
    expect(VectorDocument.decode(document.encode()).data, document.data);
  });

  test('rejects foreign, future and malformed documents', () {
    for (final source in [
      '{}',
      '[]',
      '{"schema":2,"projects":[],"tasks":[]}',
      '{"projects":[null],"tasks":[]}',
    ]) {
      expect(() => VectorDocument.decode(source), throwsFormatException);
    }
  });
}
