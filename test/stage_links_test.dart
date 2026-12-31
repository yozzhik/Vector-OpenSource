import 'dart:io';

import 'package:flutter/gestures.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:vector/app/app_page.dart';
import 'package:vector/app/search/search_entries.dart';
import 'package:vector/app/working_tabs.dart';
import 'package:vector/core/updates/updates.dart' show vectorSaveBeforeUpdate;
import 'package:vector/data/vector_document.dart';
import 'package:vector/features/projects/projects.dart' show createProject;
import 'package:vector/main.dart';

void main() {
  JsonObject project() =>
      createProject(title: 'Студия', color: '#f2a66c', stages: true)..addAll({
        'id': 'p',
        'stages': [
          for (var i = 0; i < 12; i++)
            <String, dynamic>{
              'id': 's$i',
              'title': i == 9 ? 'Запись голоса' : 'Подготовка $i',
            },
        ],
        'notes': [
          <String, dynamic>{
            'id': 'n1',
            'title': 'Акустика',
            'body': '[[stage:s9|К записи]]',
            'updated': 1,
          },
        ],
      });

  test('stage history and quick links use stable, encoded IDs', () {
    final p = project()..['id'] = 'сборка/А %';
    final stage = p['stages'][9] as JsonObject;
    stage['id'] = 'тест #3/4';
    final target = stageRoute(p['id'], stage['id']);
    final index = RouteIndex({
      'projects': [p],
      'customTabs': [],
    });
    expect(projectOf(target), p['id']);
    expect(stageOf(target)?.stage, stage['id']);
    expect(index.title(target, full: true), 'Студия · Запись голоса');
    final tabs = WorkingTabs()
      ..visit(target)
      ..bookmark();
    final saved = tabs.encode();
    stage['title'] = 'Вокал';
    final restored = WorkingTabs(saved: saved, index: index);
    expect(restored.active.route, target);
    expect(index.title(restored.links.single.route), 'Вокал');
    expect(index.exists(stageRoute(p['id'], 'missing')), isFalse);
    expect(index.decode({'page': 'stage', 'id': 'p/bad/url'}), isNull);
    expect(index.decode({'page': 'stage', 'id': 'p/%FF'}), isNull);
    p['stagesOn'] = false;
    final disabled = WorkingTabs(saved: saved, index: index);
    expect(disabled.links, isEmpty);
    expect(disabled.active.route, overview);
  });

  test('search only shows enabled stages on demand with their project', () {
    final entries = searchEntries({
      'settings': <String, dynamic>{},
      'projects': [
        project(),
        project()
          ..['id'] = 'off'
          ..['stagesOn'] = false,
        project()
          ..['id'] = 'old'
          ..['archived'] = true,
      ],
      'tasks': [],
    });
    final result = filterSearchEntries(
      entries,
      'голоса',
    ).where((e) => e.kind == SearchKind.stage).single;
    expect(result.stageId, 's9');
    expect(result.source, 'Студия');
    expect(
      filterSearchEntries(entries, '').any((e) => e.kind == SearchKind.stage),
      isFalse,
    );
  });

  testWidgets(
    'a link, history and global search reveal the same stage and its tasks',
    (t) async {
      final dir = (await t.runAsync(
        () => Directory.systemTemp.createTemp('vector-stage-'),
      ))!;
      final store = (await t.runAsync(() => openVectorWorkspace(dir)))!;
      t.view.devicePixelRatio = 1;
      t.view.physicalSize = const Size(1440, 900);
      addTearDown(() async {
        vectorSaveBeforeUpdate = null;
        t.view.resetDevicePixelRatio();
        t.view.resetPhysicalSize();
        await store.close();
        await dir.delete(recursive: true);
      });
      final data = store.document.data;
      data['projects'].add(project());
      for (final (id, name) in [
        ('s9', 'Подобрать микрофон'),
        ('s1', 'Передать файлы'),
      ]) {
        data['tasks'].add(<String, dynamic>{
          'id': 'task-$id',
          'title': name,
          'projectId': 'p',
          'stageId': id,
          'status': 'todo',
          'order': 1,
        });
      }
      const source = (page: AppPage.note, id: 'p/n1');
      store.localTabs[data['activeWs']] =
          (WorkingTabs()..visit(source)).encode()
            ..['stageRail'] =
                <String>[]; // Exercise the horizontal strip and wheel.
      await t.pumpWidget(MyApp(store: store, enableAutomaticUpdates: false));
      await t.pumpAndSettle();
      Future<void> tap(Finder f) async {
        await t.tap(f);
        await t.pumpAndSettle();
      }

      void checkSelection() {
        expect(find.text('Добавить задачу в «Запись голоса»'), findsOneWidget);
        expect(find.text('Подобрать микрофон'), findsOneWidget);
        expect(find.text('Передать файлы'), findsNothing);
        final strip = find.byKey(const ValueKey('stage-strip'));
        final title = find.descendant(
          of: strip,
          matching: find.text('Запись голоса'),
        );
        expect(t.getRect(strip).contains(t.getCenter(title)), isTrue);
        expect(t.takeException(), isNull);
      }

      final link = find.text('К записи', findRichText: true);
      await tap(link);
      checkSelection();
      t.view.physicalSize = const Size(710, 630);
      await t.pumpAndSettle();
      checkSelection();
      final strip = find.byKey(const ValueKey('stage-strip'));
      final scroll = t.state<ScrollableState>(
        find.descendant(of: strip, matching: find.byType(Scrollable)),
      );
      final before = scroll.position.pixels;
      await t.sendEventToBinding(
        PointerScrollEvent(
          position: t.getCenter(strip),
          scrollDelta: const Offset(0, -95),
        ),
      );
      await t.pumpAndSettle();
      expect(scroll.position.pixels, lessThan(before));
      await tap(find.text('Все задачи'));
      expect(find.text('Передать файлы'), findsOneWidget);
      await tap(find.byTooltip('Назад'));
      checkSelection();
      await tap(find.byTooltip('Назад'));
      expect(link, findsOneWidget);
      await tap(find.byTooltip('Вперёд'));
      checkSelection();
      await tap(find.byTooltip('Назад'));
      await tap(find.byTooltip('Поиск и переход (Ctrl+K)'));
      await t.enterText(find.byType(TextField).last, 'голоса');
      await t.pumpAndSettle();
      await t.testTextInput.receiveAction(TextInputAction.done);
      await t.pumpAndSettle();
      checkSelection();
      await t.pumpWidget(const SizedBox());
    },
  );
}
