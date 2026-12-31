import 'package:flutter_test/flutter_test.dart';
import 'package:vector/app/app_page.dart';
import 'package:vector/app/navigation_history.dart';
import 'package:vector/app/search/search_entries.dart';
import 'package:vector/app/sidebar/sidebar_counts.dart';
import 'package:vector/data/vector_document.dart';
import 'package:vector/domain/project_order.dart';

void main() {
  group('NavigationHistory', () {
    test('moves forward, drops the forward branch and starts over', () {
      final history = NavigationHistory();
      expect(history.current.page, AppPage.overview);
      expect(history.canBack, isFalse);
      expect(history.back(), isFalse);
      expect(history.forward(), isFalse);

      expect(history.go((page: AppPage.projects, id: null)), isTrue);
      expect(history.go((page: AppPage.project, id: 'p')), isTrue);
      // The same destination is not visited twice.
      expect(history.go((page: AppPage.project, id: 'p')), isFalse);
      expect(history.position, 2);

      expect(history.back(), isTrue);
      expect(history.current.page, AppPage.projects);
      expect(history.forward(), isTrue);
      expect(history.current.id, 'p');
      expect(history.back(), isTrue);
      // A new destination after going back drops the forward branch.
      history.go((page: AppPage.events, id: null));
      expect(history.forward(), isFalse);
      expect(history.current.page, AppPage.events);

      history.reset();
      expect(history.current.page, AppPage.overview);
      expect(history.position, 0);
      expect(history.canBack, isFalse);
    });
  });

  group('Search', () {
    final data = VectorDocument.decode(
      '{"workspace":"",'
      '"projects":[{"id":"p1","title":"Плата","notes":[{"id":"n1","title":"Схема","body":"см. [[Блок]]"}]},{"id":"a","title":"Старый","archived":true}],'
      '"tasks":[{"id":"t1","title":"Схема","status":"todo"},{"id":"t2","title":"Купить блок","projectId":"p1"},{"id":"t3","title":"Готово","status":"done"}]}',
    ).data;

    test(
      'offers pages, projects and notes without a query, and hides tasks',
      () {
        final entries = searchEntries(data);
        expect(
          entries.where((e) => e.kind == SearchKind.page).map((e) => e.page),
          AppPage.values.where((p) => !AppPage.nested.contains(p)),
        );
        final found = filterSearchEntries(entries, '');
        expect(
          found.where((e) => e.kind == SearchKind.project).single.title,
          'Плата',
        );
        expect(
          found.where((e) => e.kind == SearchKind.note).single.source,
          'Плата',
        );
        expect(found.any((e) => e.kind == SearchKind.task), isFalse);
        expect(found.any((e) => e.kind == SearchKind.newTask), isFalse);
        expect(found.last.group, 'Заметки');
      },
    );

    test('ranks exact starts first, matches note bodies and offers a task', () {
      final found = filterSearchEntries(searchEntries(data), 'СХЕМА');
      expect(found.first.title, 'Схема');
      // Only tasks that are not done. Paging is handled by the palette.
      expect(
        found.where((e) => e.kind == SearchKind.task).single.title,
        'Схема',
      );
      final body = filterSearchEntries(searchEntries(data), 'блок');
      expect(body.first.kind, SearchKind.note);
      expect(body.first.title, 'Схема');
      expect(body.last.kind, SearchKind.newTask);
      expect(body.last.query, 'блок');
    });

    test('Task pages leave prefix ranking, other groups and create intact', () {
      final entries = [
        SearchEntry(
          kind: SearchKind.task,
          group: 'Дела',
          title: 'Проект · Бумага',
        ),
        SearchEntry(
          kind: SearchKind.project,
          group: 'Проекты',
          title: 'Бумага',
        ),
        for (var i = 1; i <= 24; i++)
          SearchEntry(kind: SearchKind.task, group: 'Дела', title: 'Бумага $i'),
      ];
      final matches = filterSearchEntries(entries, 'бумага');
      final view = SearchPage(matches);
      expect(view.total, 25);
      expect(view.rows.first, same(entries[1]));
      expect(view.rows[12].title, 'Бумага 12');
      expect(view.rows.last.kind, SearchKind.newTask);
      expect(view.next, 12);
      view.expand();
      expect(view.rows[13].title, 'Бумага 13');
      expect(view.next, 1);
      expect(view.rows.length, 26);
      view.expand();
      expect(view.rows[25], same(entries.first));
      expect(view.moreAfter, -1);
      expect(view.rows, orderedEquals(matches));
      expect(matches.length, 27);
    });

    test('keeps the group order and the heading rule', () {
      final found = filterSearchEntries(searchEntries(data), 'схема');
      final groups = [
        for (var i = 0; i < found.length; i++)
          if (searchHeading(found, i)) found[i].group,
      ];
      expect(groups, ['Заметки', 'Дела', 'Действие']);
      expect(searchRowOffset(found, 0), 0);
      // A row after a heading of 21.
      expect(searchRowOffset(found, 1), 57);
    });
  });

  group('Sidebar counts', () {
    test('counts open tasks per list, overdue ones and own tasks', () {
      final data = VectorDocument.decode(
        '{"tasks":['
        '{"id":"1","list":"personal","status":"todo","due":"2020-01-01"},'
        '{"id":"2","list":"personal","status":"done"},'
        '{"id":"3","projectId":"p","status":"doing"},'
        '{"id":"4","projectId":"p","status":"todo","assignee":"other"},'
        '{"id":"5","projectId":"g","status":"todo"}],'
        '"projects":[{"id":"p","title":"P","members":["me","x"]},{"id":"g","title":"G"}]}',
      ).data;
      final counts = computeSidebarCounts(data, now: DateTime(2026, 12, 27));
      // Own tasks: the personal one and the one of a single-member project.
      expect(counts.counts, {'personal': 1, 'mine': 2, 'p': 2, 'g': 1});
      expect(counts.overdue, {'personal'});
    });
  });

  group('Project order', () {
    final projects = <dynamic>[
      {'id': 'a', 'parentId': null},
      {'id': 'b', 'parentId': null},
      {'id': 'c', 'parentId': null},
    ];
    test('moves inside the common parent and returns the old order', () {
      final old = reorderProject(
        projects,
        source: 'c',
        target: 'a',
        before: true,
      );
      expect([for (final p in projects) p['id']], ['c', 'a', 'b']);
      expect([for (final p in old!) p['id']], ['a', 'b', 'c']);
      reorderProject(projects, source: 'a', target: 'c', before: false);
      expect([for (final p in projects) p['id']], ['c', 'a', 'b']);
    });
    test('refuses unknown, same or foreign-parent targets', () {
      expect(
        reorderProject(projects, source: 'a', target: 'zz', before: true),
        isNull,
      );
      expect(
        reorderProject(projects, source: 'a', target: 'a', before: true),
        isNull,
      );
      (projects[0] as JsonObject)['parentId'] = 'x';
      expect(
        reorderProject(projects, source: 'a', target: 'c', before: true),
        isNull,
      );
      expect([for (final p in projects) p['id']], ['c', 'a', 'b']);
    });
  });
}
