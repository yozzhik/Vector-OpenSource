import 'package:flutter_test/flutter_test.dart';
import 'package:vector/data/vector_document.dart';
import 'package:vector/domain/task_center.dart';
import 'package:vector/features/focus/focus_links.dart';
import 'package:vector/features/overview/overview_data.dart';

void main() {
  final data = VectorDocument.decode('''{
    "projects":[{"id":"team","members":["me","other"]},{"id":"solo"},{"id":"old","archived":true}],
    "tasks":[
      {"id":"1","list":"personal","due":"2026-12-27"},
      {"id":"2","projectId":"team","assignee":"other","due":"2026-12-28","priority":"high"},
      {"id":"3","projectId":"solo","due":"2027-01-04"},
      {"id":"4","projectId":"team","priority":"low"},
      {"id":"5","list":"home","assignee":"me","status":"done","due":"2026-12-27"},
      {"id":"6","projectId":"old","assignee":"me"},
      {"id":"7","projectId":"team","assignee":"me","due":"2027-01-05"},
      {"id":"8","projectId":"missing","assignee":"me"}
    ]
  }''').data;
  TaskCenter view({
    TaskOwner who = TaskOwner.all,
    TaskWindow when = TaskWindow.active,
    TaskGrouping by = TaskGrouping.date,
    String? source,
    String? priority,
    String? person,
  }) => TaskCenter(
    data,
    now: DateTime(2026, 12, 28),
    owner: who,
    period: when,
    grouping: by,
    source: source,
    priority: priority,
    person: person,
  );
  test('recent notes, visible priorities and totals share one workspace', () {
    final doc = VectorDocument.decode('''{
      "projects":[{"id":"p","notes":[{"id":"older","updated":1},{"id":"new","updated":2}]},
        {"id":"h","hidden":true,"notes":[{"id":"hidden","updated":3}]}],
      "tasks":[{"id":"one","projectId":"p","status":"done"},{"id":"two","projectId":"p"}],
      "focus":[{"links":[{"type":"task","id":"one"},{"type":"project","id":"p"}]}]
    }''');
    final overview = OverviewData(doc, DateTime(2026, 12, 28), [
      '%FF/broken',
      'h/hidden',
      'p/older',
    ]);
    expect(overview.recent.map((r) => r.note['id']), ['older', 'new']);
    expect(
      focusProgress(focusLinks(overview.priorities.single), overview.targets),
      (done: 2, total: 3),
    );
    expect(overview.targets.containsKey((type: 'task', id: 'two')), isFalse);
    expect(focusTargets(doc).containsKey((type: 'task', id: 'two')), isTrue);
  });

  test(
    'owner counts respect implicit assignments, archives and completed state',
    () {
      expect(view().owners, {
        TaskOwner.mine: 3,
        TaskOwner.others: 1,
        TaskOwner.free: 1,
        TaskOwner.all: 5,
      });
      expect(view(who: TaskOwner.mine).periods[TaskWindow.done], 1);
      expect(
        view(when: TaskWindow.done).groups.values.single.single['id'],
        '5',
      );
      expect(
        view(when: TaskWindow.week).groups.values.single.single['id'],
        '3',
      );
      expect(
        view(when: TaskWindow.late).groups.values.single.single['id'],
        '1',
      );
      expect(
        view(when: TaskWindow.today).groups.values.single.single['id'],
        '2',
      );
      expect(
        view(when: TaskWindow.undated).groups.values.single.single['id'],
        '4',
      );
    },
  );
  test(
    'source, member, urgency and grouping combine without changing the source',
    () {
      final center = view(
        source: 'team',
        priority: 'high',
        person: 'other',
        by: TaskGrouping.source,
      );
      expect(center.groups['team']!.single['id'], '2');
      expect(center.periods[TaskWindow.today], 1);
      expect(view(by: TaskGrouping.person).groups['me']!.map((t) => t['id']), [
        '1',
        '3',
        '7',
      ]);
      expect(data['tasks'], hasLength(8));
    },
  );

  test('search matches Russian titles and project names before counters, excludes archives and keeps old priorities', () {
    final doc = VectorDocument.decode('''{
      "projects":[{"id":"p","title":"Студия звука"},{"id":"a","archived":true}],
      "tasks":[
       {"id":"1","title":"Проверить звуковую карту","projectId":"p","assignee":"me","priority":"normal"},
       {"id":"2","title":"Репетиция","projectId":"p","assignee":"me","priority":"high","status":"done"},
       {"id":"3","title":"Студия","projectId":"a"},
       {"id":"4","title":"Звук","list":"personal","priority":"low"}
      ]}''');
    TaskCenter find(String query, {String? rank}) => TaskCenter(
      doc.data,
      now: DateTime(2026, 12, 28),
      owner: TaskOwner.mine,
      period: TaskWindow.active,
      grouping: TaskGrouping.date,
      query: query,
      priority: rank,
    );
    final project = find('  СТУДИЯ ');
    expect(project.total, 3);
    expect(project.periods[TaskWindow.active], 1);
    expect(project.periods[TaskWindow.done], 1);
    expect(find('карту', rank: '').groups.values.single.single['id'], '1');
    expect(find('Звук').owners[TaskOwner.all], 2);
    expect(find('Соль').groups, isEmpty);
    expect(doc.data['tasks'][0]['priority'], 'normal');
  });
}
