import 'package:flutter_test/flutter_test.dart';
import 'package:vector/domain/project_metrics.dart';

void main() {
  const projects = <ProjectNode>[
    (id: 'p', parentId: null, archived: false),
    (id: 'child', parentId: 'p', archived: false),
    (id: 'archived', parentId: 'p', archived: true),
  ];
  const tasks = <TaskRef>[
    (id: 'a', projectId: 'p', stageId: null, assignee: null, status: 'done'),
    (
      id: 'b',
      projectId: 'child',
      stageId: null,
      assignee: 'me',
      status: 'todo',
    ),
    (
      id: 'c',
      projectId: 'archived',
      stageId: null,
      assignee: 'me',
      status: 'done',
    ),
  ];
  test('project includes descendants but excludes archived branches', () {
    expect(projectTasks(projects, tasks, 'p').map((t) => t.id), ['a', 'b']);
    expect(projectTasks(projects, tasks, 'p', who: 'none').single.id, 'a');
    expect(projectTasks(projects, tasks, 'p', who: 'me').single.id, 'b');
  });
  test('progress matches original and handles empty lists', () {
    expect(progress(projectTasks(projects, tasks, 'p')), (
      total: 2,
      done: 1,
      pct: 50,
    ));
    expect(progress([]), (total: 0, done: 0, pct: 0));
    expect(progress(tasks).pct, 67);
  });
  test('descendant traversal terminates on cycles', () {
    const cyclic = <ProjectNode>[
      (id: 'a', parentId: 'b', archived: false),
      (id: 'b', parentId: 'a', archived: false),
    ];
    expect(descendantIds(cyclic, 'a'), {'a', 'b'});
  });
}
