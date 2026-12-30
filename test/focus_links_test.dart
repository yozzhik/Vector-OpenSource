import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:vector/data/vector_document.dart';
import 'package:vector/features/focus/focus_links.dart';

void main() {
  test(
    'project descendants, lists and task subtasks follow the HTML totals',
    () {
      final doc = VectorDocument.decode(
        jsonEncode({
          'projects': [
            {'id': 'p', 'title': 'Проект'},
            {'id': 'child', 'parentId': 'p', 'title': 'Подпроект'},
          ],
          'tasks': [
            {
              'id': 't1',
              'title': 'Этап',
              'projectId': 'child',
              'status': 'done',
            },
            {
              'id': 't2',
              'title': 'Дело',
              'list': 'personal',
              'subs': [
                {'done': true},
                {'done': false},
              ],
            },
          ],
        }),
      );
      final targets = focusTargets(doc);
      final items = focusLinks({
        'links': [
          {'type': 'project', 'id': 'p'},
          {'type': 'list', 'id': 'personal'},
          {'type': 'task', 'id': 't2'},
          {'type': 'task', 'id': 'missing'},
        ],
      });
      expect(focusProgress(items, targets), (done: 2, total: 4));
      expect(targets[(type: 'task', id: 't2')]!.selectable, isTrue);
      expect(targets[(type: 'task', id: 't1')]!.selectable, isFalse);
    },
  );
}
