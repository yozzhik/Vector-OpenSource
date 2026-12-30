import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:vector/data/vector_document.dart';
import 'package:vector/features/projects/remove_project.dart';

void main() {
  test('remove and restore a project without deleting descendants or calendar events', () {
    final doc = VectorDocument.decode(
      jsonEncode({
        'projects': [
          {
            'id': 'p',
            'title': 'Удаляемый',
            'notes': [
              {'id': 'note'},
            ],
          },
          {'id': 'child', 'parentId': 'p'},
        ],
        'tasks': [
          {'id': 'direct', 'projectId': 'p'},
          {'id': 'keep', 'projectId': 'child'},
        ],
        'events': [
          {'id': 'event', 'projectId': 'p'},
        ],
        'chat': [
          {'room': 'general'},
          {'room': 'p'},
        ],
        'customTabs': [
          {'id': 'tab', 'projectId': 'p'},
        ],
        'focus': [
          {
            'links': [
              {'type': 'project', 'id': 'p'},
              {'type': 'list', 'id': 'home'},
            ],
          },
        ],
      }),
    );
    final before = doc.encode();
    final data = doc.data;
    final undo = removeProject(doc, data['projects'].first);
    expect(data['projects'].single['id'], 'child');
    expect(data['projects'].single['parentId'], isNull);
    expect(data['tasks'].single['id'], 'keep');
    expect(data['events'].single['projectId'], isNull);
    expect(data['chat'].single['room'], 'general');
    expect(data['focus'].single['links'], [
      {'type': 'list', 'id': 'home'},
    ]);
    expect(data['customTabs'].single['projectId'], 'p');
    undo();
    expect(doc.encode(), before);
  });
}
