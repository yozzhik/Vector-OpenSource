import 'package:flutter_test/flutter_test.dart';
import 'package:vector/app/app_page.dart';
import 'package:vector/app/working_tabs.dart';
import 'package:vector/data/vector_document.dart';
import 'package:vector/domain/daily_tasks.dart';
import 'package:vector/features/tasks/daily_view_state.dart';

void main() {
  final now = DateTime(2028, 2, 29, 19, 45);
  final start = DateTime(2028, 2, 29).millisecondsSinceEpoch;
  final end = DateTime(2028, 3, 1).millisecondsSinceEpoch;
  JsonObject row(
    String id,
    String? due, {
    String? rank,
    int? completed,
    String member = 'me',
  }) => {
    'id': id,
    'due': due,
    'priority': rank,
    'status': completed == null ? 'todo' : 'done',
    'assignee': member,
    'completed': completed,
  };
  final records = [
    row('a', '2028-02-25', rank: 'high'),
    row('b', '2028-02-29', rank: 'low'),
    row('c', '2028-02-29', rank: 'high'),
    row('d', '2028-03-07'),
    row('e', '2028-03-08'),
    row('f', null, rank: 'high'),
    row('g', '2028-02-27', completed: start),
    row('h', null, completed: end - 1),
    row('i', '2028-02-20', completed: end),
    row('j', '2028-02-19', completed: start - 1),
    row('k', '2028-02-28', member: 'other'),
  ];
  DailyTasks tasks(
    DailyFilter filter, {
    bool hide = false,
    bool rank = false,
  }) => DailyTasks(
    records,
    now: now,
    hideDone: hide,
    byPriority: rank,
    filter: filter,
    member: 'me',
  );
  List<String> ids(DailyTasks items) => [
    for (final group in items.groups.values)
      for (final row in group) row['id'] as String,
  ];

  test('Local midnight inclusive, next midnight exclusive, leap day and week boundary', () {
    final all = tasks(DailyFilter.all);
    expect(all.counts, {
      DailyFilter.all: 10,
      DailyFilter.late: 1,
      DailyFilter.today: 2,
      DailyFilter.important: 3,
      DailyFilter.finished: 2,
    });
    expect(all.groups.keys, [
      DailyGroup.late,
      DailyGroup.today,
      DailyGroup.week,
      DailyGroup.later,
      DailyGroup.undated,
      DailyGroup.archive,
    ]);
    expect(ids(all), ['a', 'c', 'b', 'h', 'g', 'd', 'e', 'f', 'i', 'j']);
    expect(all.groups[DailyGroup.today]!.first, same(records[2]));
    expect(records[6]['due'], '2028-02-27');
    expect(records[6]['completed'], start);
    expect(all.completionTime(records[6]), '00:00');
    expect(all.completionTime(records[7]), '23:59');
    expect(all.completionTime(records[8]), isNull);
    expect(all.completionTime(records[9]), isNull);
    expect(ids(tasks(DailyFilter.late)), ['a']);
    expect(ids(tasks(DailyFilter.important)), ['a', 'c', 'f']);
    expect(ids(tasks(DailyFilter.today)), ['c', 'b']);
    expect(ids(tasks(DailyFilter.finished, hide: true)), ['h', 'g']);
    expect(
      tasks(DailyFilter.all, hide: true).groups[DailyGroup.archive],
      hasLength(4),
    );
    for (final filter in DailyFilter.values) {
      expect(tasks(filter, rank: true).counts, all.counts);
    }
    final tomorrow = DailyTasks(
      records,
      now: DateTime(2028, 3, 1),
      hideDone: false,
      byPriority: false,
      filter: DailyFilter.finished,
    );
    expect(ids(tomorrow), ['i']);
  });

  test('Restore each list independently and keep draft values out of the session file', () {
    final tab = WorkingTab((page: AppPage.home, id: null));
    final home = tab.daily('home');
    home
      ..member = 'm1'
      ..filter = DailyFilter.important
      ..byPriority = true
      ..draft = 'Локальный черновик'
      ..due = '2028-03-01'
      ..priority = 'low';
    home.folded.add((DailyFilter.important, DailyGroup.high));
    tab.daily('personal').filter = DailyFilter.today;
    final snapshot = tab.encode();
    expect(snapshot.toString(), isNot(contains('черновик')));
    expect(snapshot.toString(), isNot(contains('2028-03-01')));
    final index = RouteIndex({'projects': [], 'customTabs': []});
    final restored = WorkingTab.read(snapshot, index)!;
    final state = restored.daily('home');
    expect(state.member, 'm1');
    expect(state.filter, DailyFilter.important);
    expect(state.byPriority, isTrue);
    expect(state.isFolded(DailyGroup.high), isTrue);
    expect(state.draft, isEmpty);
    expect(restored.daily('personal').filter, DailyFilter.today);
    expect(restored.daily('personal').member, isNull);
    expect(restored.encode(), snapshot);
    final old = WorkingTab((page: AppPage.personal, id: null));
    final raw = old.encode();
    expect(
      WorkingTab.read(raw, index)!.daily('personal').filter,
      DailyFilter.all,
    );
    expect(
      DailyViewState.read({
        'member': 'm1',
        'filter': null,
        'folded': [42],
      }, home: false).member,
      isNull,
    );
  });

  test(
    'Priority groups sort by day and preserve non-numeric legacy order on disk',
    () {
      final first = row('first', null, rank: 'high')..['order'] = 'imported';
      final last = row('last', null, rank: 'high')..['order'] = 1;
      final result = DailyTasks(
        [last, first, ...records],
        now: now,
        hideDone: true,
        byPriority: true,
        filter: DailyFilter.important,
        member: 'me',
      );
      expect(ids(result), ['a', 'c', 'f', 'first', 'last']);
      expect(first['order'], 'imported');
      expect(last['order'], 1);
    },
  );

  test('Replacing a document discards both active and closed drafts, retaining preferences', () {
    final tabs = WorkingTabs();
    final closed = WorkingTab((page: AppPage.personal, id: null));
    tabs.closed.add(closed);
    for (final tab in [closed, tabs.active]) {
      tab.daily('personal')
        ..filter = DailyFilter.important
        ..draft = 'Только в памяти'
        ..scroll = 350
        ..priority = 'low';
    }
    tabs.discardDailyDrafts();
    for (final tab in [closed, tabs.active]) {
      final state = tab.daily('personal');
      expect(state.draft, isEmpty);
      expect(state.scroll, 0);
      expect(state.priority, isNull);
      expect(state.filter, DailyFilter.important);
    }
  });
}
