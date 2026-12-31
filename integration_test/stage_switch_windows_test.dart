import 'dart:ui' show FrameTiming;

import 'package:flutter/gestures.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:vector/core/updates/updates.dart' show vectorSaveBeforeUpdate;
import 'package:vector/features/projects/projects.dart' show createProject;
import 'package:vector/features/projects/project_workspace.dart';

import 'support/workspace_probe.dart';

void main() => windowsFocusTests('Project stages', (p) async {
  final t = p.t, mode = p.mode, store = p.store, data = store.document.data;
  const first = 'Подготовка';
  const second = 'Запись инструментов и вокала для первого концерта';
  const draft = 'Согласовать время записи';
  const selection = TextSelection(baseOffset: 3, extentOffset: 10);
  const names = [
    first,
    second,
    'Сведение',
    'Обложка',
    'Репетиция',
    'Публикация',
  ];
  data['projects'] = [
    createProject(title: 'Студия', color: '#f2a66c', stages: true)..addAll({
      'id': 'studio',
      'stages': [
        for (int i = 0; i < 100; i++)
          <String, dynamic>{
            'id': 's$i',
            'title': i < names.length ? names[i] : 'Концерт $i',
            if (i == 1) 'deadline': '2032-05-10',
            if (i == 2)
              'predecessors': [
                <String, dynamic>{'projectId': 'studio', 'stageId': 's1'},
              ],
          },
      ],
    }),
    createProject(title: 'Афиша', color: '#8fc3ee', stages: true)
      ..addAll({'id': 'poster', 'stages': []}),
  ];
  data['tasks'] = [
    for (int i = 0; i < 4000; i++)
      <String, dynamic>{
        'id': 't$i',
        'projectId': 'studio',
        'stageId': 's${i ~/ 40}',
        'title': 'Дорожка ${i + 1}',
        'assignee': 'me',
        'order': i + 1,
        'status': i % 40 >= 34 || i ~/ 40 == 3 ? 'done' : 'todo',
        'comments': [],
        'subs': [],
        'desc': '',
      },
  ];
  store.localTabs[data['activeWs']] = <String, dynamic>{
    'active': 0,
    'tabs': [
      {
        'position': 0,
        'history': [
          {'page': 'overview'},
        ],
      },
    ],
    'appearance': {'scale': p.narrow ? 150 : 100},
  };
  final workspace = find.byType(ProjectWorkspace);
  final input = find.descendant(
    of: workspace,
    matching: find.byType(TextField),
  );
  final rail = p.key('stage-rail');
  final layout = p.key('stage-layout');
  String? active() => t.widget<ProjectWorkspace>(workspace).stageId;
  Finder label(String name) =>
      find.descendant(of: workspace, matching: find.text(name)).first;
  Future<void> revealProject(String name) async {
    if (find.text(name).evaluate().isEmpty) {
      await t.dragFrom(const Offset(150, 330), const Offset(0, -195));
      await t.pumpAndSettle();
    }
    await Scrollable.ensureVisible(
      t.element(find.text(name).last),
      alignment: .5,
    );
    await t.pumpAndSettle();
  }

  Future<void> project(String name) async {
    if (p.narrow) {
      await p.tap(find.byTooltip('Свернуть или развернуть панель'));
      if (find.text(name).hitTestable().evaluate().isEmpty) {
        await p.shot('drawer');
        await revealProject(name);
      }
    }
    await p.tap(find.text(name).hitTestable().first);
    expect(t.widget<ProjectWorkspace>(workspace).project['title'], name);
  }

  Future<void> reveal(Finder f) async {
    if (f.hitTestable().evaluate().isEmpty) {
      await Scrollable.ensureVisible(t.element(f), alignment: .5);
      await t.pumpAndSettle();
    }
  }

  Future<void> stage(String name) async {
    final f = label(name);
    await reveal(f);
    await p.tap(f);
  }

  await p.start();
  await p.shot('home');
  await project('Студия');
  await p.shot('project');
  await stage(second);
  expect(active(), 's1');
  await p.shot('selected');
  expect(find.byTooltip('Действия с этапом').evaluate().length, lessThan(30));
  expect(rail, p.narrow ? findsNothing : findsOneWidget);
  expect(input.hitTestable(), findsOneWidget);
  debugPrint(
    'STATE $mode mounted=${find.byTooltip("Действия с этапом").evaluate().length} input=${t.getRect(input)}',
  );
  final elapsed = <int>[], frames = <FrameTiming>[];
  void timings(List<FrameTiming> batch) => frames.addAll(batch);
  const repeats = int.fromEnvironment('VECTOR_STAGE_REPEATS', defaultValue: 24);
  for (int i = 0; i < 4; i++) {
    await stage(i.isEven ? first : second);
  }
  await Future<void>.delayed(const Duration(milliseconds: 1100));
  t.binding.addTimingsCallback(timings);
  try {
    for (int i = 0; i < repeats; i++) {
      final node = label(i.isEven ? first : second);
      await reveal(node);
      final point = t.getCenter(node);
      final watch = Stopwatch()..start();
      await t.tapAt(point, kind: PointerDeviceKind.mouse);
      await t.pump();
      elapsed.add(watch.elapsedMicroseconds);
      expect(active(), i.isEven ? 's0' : 's1');
      await t.pumpAndSettle(const Duration(milliseconds: 12));
    }
    await Future<void>.delayed(const Duration(milliseconds: 1100));
  } finally {
    t.binding.removeTimingsCallback(timings);
  }
  debugPrint('STAGE $mode tap=${elapsed.join(",")}');
  debugPrint(
    'STAGE $mode build=${frames.map((f) => f.buildDuration.inMicroseconds).join(",")}',
  );
  debugPrint(
    'STAGE $mode raster=${frames.map((f) => f.rasterDuration.inMicroseconds).join(",")}',
  );
  await reveal(input);
  await t.enterText(input, draft);
  p.field(input).controller!.selection = selection;
  await t.pumpAndSettle();
  final list = find.descendant(
    of: workspace,
    matching: find.byType(CustomScrollView),
  );
  ScrollPosition tasks() => t
      .state<ScrollableState>(
        find.descendant(of: list, matching: find.byType(Scrollable)).first,
      )
      .position;
  tasks().jumpTo(tasks().maxScrollExtent);
  await t.pumpAndSettle();
  expect(find.text('Дорожка 74').hitTestable(), findsOneWidget);
  expect(input.hitTestable(), findsOneWidget);
  await p.shot('bottom');
  tasks().jumpTo(315);
  await t.pumpAndSettle();
  String state() {
    final value = p.field(input).controller!.value;
    return 'id=${active()} len=${value.text.length} selection=${value.selection.start}-${value.selection.end} offset=${tasks().pixels}';
  }

  debugPrint('STATE $mode leave ${state()}');
  await p.shot('draft');
  await stage(first);
  await stage(second);
  debugPrint('STATE $mode stage ${state()}');
  void checkDraft() {
    expect(active(), 's1');
    expect(p.field(input).controller!.text, draft);
    expect(p.field(input).controller!.selection, selection);
    expect(tasks().pixels, closeTo(315, 1));
  }

  checkDraft();
  await t.sendKeyEvent(
    p.narrow ? LogicalKeyboardKey.arrowLeft : LogicalKeyboardKey.arrowUp,
    physicalKey: p.narrow
        ? PhysicalKeyboardKey.arrowLeft
        : PhysicalKeyboardKey.arrowUp,
  );
  await t.pumpAndSettle();
  expect(active(), 's0');
  await t.sendKeyEvent(
    p.narrow ? LogicalKeyboardKey.arrowRight : LogicalKeyboardKey.arrowDown,
    physicalKey: p.narrow
        ? PhysicalKeyboardKey.arrowRight
        : PhysicalKeyboardKey.arrowDown,
  );
  await t.pumpAndSettle();
  checkDraft();
  await t.tap(
    label(second),
    kind: PointerDeviceKind.mouse,
    buttons: kSecondaryMouseButton,
  );
  await t.pumpAndSettle();
  expect(find.text('Переименовать'), findsOneWidget);
  await p.shot('menu');
  await p.esc();
  checkDraft();
  if (!p.narrow) {
    t.view.physicalSize = const Size(660, 740);
    await t.pumpAndSettle();
    expect(rail, findsNothing);
    checkDraft();
    t.view.physicalSize = const Size(1440, 900);
    await t.pumpAndSettle();
    expect(rail, findsOneWidget);
    checkDraft();
    await p.tap(layout);
    expect(rail, findsNothing);
  }
  await project('Афиша');
  debugPrint('STATE $mode posterRail=${rail.evaluate().length}');
  await p.shot('other');
  expect(rail, p.narrow ? findsNothing : findsOneWidget);
  await project('Студия');
  debugPrint('STATE $mode return ${state()}');
  await p.shot('return');
  checkDraft();
  expect(rail, findsNothing);
  await reveal(input);
  await p.tap(input);
  await t.testTextInput.receiveAction(TextInputAction.done);
  await t.pumpAndSettle();
  await vectorSaveBeforeUpdate!();
  await p.restart(diaryClock: DateTime.now);
  debugPrint(
    'STATE $mode restart=${active()} saved=${(p.store.document.data['tasks'] as List).where((e) => e['title'] == draft).length}',
  );
  await p.shot('restart');
  expect(active(), 's1');
  expect(rail, findsNothing);
  final task = (p.store.document.data['tasks'] as List)
      .where((e) => e['title'] == draft)
      .single;
  expect(task['stageId'], 's1');
  expect(task['projectId'], 'studio');
  if (p.narrow) {
    // At 150% this fits a rail, but is below the automatic rail threshold.
    const wide = Size(1650, 1100);
    t.view.physicalSize = wide;
    await t.pumpAndSettle();
    expect(rail, findsNothing);
    await p.tap(layout);
    expect(rail, findsOneWidget);
    await p.shot('wide');
    t.view.physicalSize = const Size(800, 740);
    await t.pumpAndSettle();
    expect(rail, findsNothing);
    expect(active(), 's1');
    expect(input.hitTestable(), findsOneWidget);
    await p.shot('fallback');
    t.view.physicalSize = wide;
    await t.pumpAndSettle();
    expect(rail, findsOneWidget);
    expect(p.key('rail-s1').hitTestable(), findsOneWidget);
    await p.restart(diaryClock: DateTime.now);
    expect(rail, findsOneWidget);
    expect(active(), 's1');
    await p.shot('restored');
  }
});
