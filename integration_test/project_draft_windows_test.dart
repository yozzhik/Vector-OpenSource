import 'dart:convert';
import 'dart:io';

import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:vector/core/updates/updates.dart' show vectorSaveBeforeUpdate;
import 'package:vector/data/workspace_store.dart';
import 'package:vector/features/projects/projects.dart' show createProject;
import 'package:vector/features/projects/project_workspace.dart';

import 'support/workspace_probe.dart';

void main() => windowsFocusTests('Private project task drafts', (p) async {
  final t = p.t, mode = p.mode, store = p.store, data = store.document.data;
  const title = 'Студия';
  const stage = 'Сведение';
  const text = 'Сверить громкость всех дорожек перед репетицией в пятницу';
  const selection = TextSelection(baseOffset: 8, extentOffset: 17);
  const number = 4000;
  data['projects'] = [
    createProject(title: title, color: '#f2a66c', stages: true)..addAll({
      'id': 'studio',
      'stages': [
        for (var i = 0; i < 100; i++)
          <String, dynamic>{
            'id': 's$i',
            'title': i == 0
                ? stage
                : i == 1
                ? 'Репетиция'
                : 'Концерт $i',
          },
      ],
    }),
  ];
  data['tasks'] = [
    for (var i = 0; i < number; i++)
      <String, dynamic>{
        'id': 't$i',
        'projectId': 'studio',
        'stageId': 's${i ~/ 40}',
        'title': 'Дорожка ${i + 1}',
        'assignee': 'me',
        'order': i + 1,
        'status': 'todo',
        'comments': [],
        'subs': [],
        'desc': '',
      },
  ];
  store.localTabs[data['activeWs']] = <String, dynamic>{
    'active': 1,
    'tabs': [
      {
        'position': 0,
        'history': [
          {'page': 'home'},
        ],
      },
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
  final offer = p.key('recovery-projectTask');
  Finder node(String s) =>
      find.descendant(of: workspace, matching: find.text(s)).first;
  Future<void> open() async {
    if (p.narrow) {
      await p.tap(find.byTooltip('Свернуть или развернуть панель'));
      if (find.text(title).hitTestable().evaluate().isEmpty) {
        await Scrollable.ensureVisible(
          t.element(find.text(title).last),
          alignment: .5,
        );
        await t.pumpAndSettle();
      }
    }
    await p.tap(find.text(title).hitTestable().first);
    if (t.widget<ProjectWorkspace>(workspace).stageId != 's0') {
      await p.tap(node(stage));
    }
    expect(t.widget<ProjectWorkspace>(workspace).stageId, 's0');
    expect(input.hitTestable(), findsOneWidget);
  }

  Future<void> report(String label) async {
    await p.shot(label);
    debugPrint(
      'DRAFT $mode $label input=${p.field(input).controller!.text.length} offer=${offer.evaluate().length} pending=${p.store.recovery!.pending.length} tasks=${(p.store.document.data["tasks"] as List).length}',
    );
  }

  await p.start();
  await open();
  await p.tap(input);
  final watch = store.directory.watch(events: FileSystemEvent.create);
  int drafts = 0, workspaces = 0;
  final subscription = watch.listen((event) {
    if (event.path.endsWith('drafts.dat.tmp')) drafts++;
    if (event.path.endsWith('workspace.json.tmp')) workspaces++;
  });
  final elapsed = <int>[];
  try {
    await Future<void>.delayed(const Duration(milliseconds: 90));
    for (int i = 1; i <= text.length; i++) {
      final value = TextEditingValue(
        text: text.substring(0, i),
        selection: TextSelection.collapsed(offset: i),
      );
      final timer = Stopwatch()..start();
      t.testTextInput.updateEditingValue(value);
      await t.pump();
      elapsed.add(timer.elapsedMicroseconds);
      await Future<void>.delayed(const Duration(milliseconds: 16));
    }
    p.field(input).controller!.selection = selection;
    await t.pumpAndSettle();
    await store.recovery!.flush();
    await Future<void>.delayed(const Duration(milliseconds: 180));
  } finally {
    await subscription.cancel();
  }
  expect(p.field(input).controller!.text, text);
  debugPrint(
    'INPUT $mode drafts=$drafts workspace=$workspaces samples=${elapsed.join(",")}',
  );
  await report('typing');
  expect(workspaces, 0);
  expect(drafts, inInclusiveRange(1, text.length - 1));
  await p.combo(LogicalKeyboardKey.digit1);
  await p.shot('home');
  await p.combo(LogicalKeyboardKey.digit2);
  expect(p.field(input).controller!.text, text);
  await p.combo(LogicalKeyboardKey.keyW);
  await p.combo(LogicalKeyboardKey.keyA, shift: true);
  await p.tap(p.key('draft-routes'));
  await p.shot('routes');
  await p.tap(find.text('Студия · Сведение').last);
  await report('closed');
  Future<void> resume() async {
    expect(offer, findsOneWidget);
    expect(p.field(input).controller!.text, isEmpty);
    expect(find.text(text), findsNothing);
    expect(p.store.document.data['tasks'], hasLength(number));
    await p.tap(find.text('Продолжить'));
    expect(p.field(input).controller!.text, text);
    p.checkField('resume', input, selection: selection);
    expect(t.widget<ProjectWorkspace>(workspace).stageId, 's0');
  }

  await resume();
  await p.combo(LogicalKeyboardKey.digit1);
  await vectorSaveBeforeUpdate!();
  await for (final file in store.directory.list()) {
    if (file is File && !file.path.endsWith('.lock')) {
      final bytes = await file.readAsBytes();
      expect(utf8.decode(bytes, allowMalformed: true).contains(text), isFalse);
    }
  }
  await p.restart(diaryClock: DateTime.now);
  await p.shot('restartHome');
  await p.combo(LogicalKeyboardKey.digit2);
  await report('restarted');
  await resume();
  await report('restored');
  // Two submissions before pumping the next frame.
  await t.testTextInput.receiveAction(TextInputAction.done);
  await t.testTextInput.receiveAction(TextInputAction.done);
  await t.pumpAndSettle();
  await vectorSaveBeforeUpdate!();
  await p.restart(diaryClock: DateTime.now);
  final tasks = p.store.document.data['tasks'] as List;
  expect(tasks, hasLength(number + 1));
  final saved = tasks.where((r) => r['title'] == text).single;
  expect(saved['stageId'], 's0');
  expect(saved['projectId'], 'studio');
  expect(offer, findsNothing);
  await report('submitted');
  await t.enterText(input, 'Убрать лишнюю дорожку');
  await t.pumpAndSettle();
  await vectorSaveBeforeUpdate!();
  await p.restart(diaryClock: DateTime.now);
  expect(offer, findsOneWidget);
  await p.tap(find.text('Отбросить'));
  await vectorSaveBeforeUpdate!();
  await p.restart(diaryClock: DateTime.now);
  expect(offer, findsNothing);
  expect(p.store.document.data['tasks'], hasLength(number + 1));
  await report('discarded');
  final blocked = Directory.fromUri(
    p.store.directory.uri.resolve('drafts.dat.tmp'),
  );
  await blocked.create();
  await t.enterText(input, 'Проверить уровни');
  await p.store.recovery!.flush();
  await t.pumpAndSettle();
  expect(find.text('Черновик не записан'), findsOneWidget);
  await report('error');
  await expectLater(
    vectorSaveBeforeUpdate!(),
    throwsA(isA<FileSystemException>()),
  );
  await blocked.delete();
  await p.tap(find.text('Повторить'));
  await p.store.recovery!.flushForExit();
  await t.pumpAndSettle();
  expect(find.text('Черновик на устройстве'), findsOneWidget);
  final failedSave = Directory.fromUri(
    p.store.directory.uri.resolve('workspace.json.tmp'),
  );
  await failedSave.create();
  await p.tap(find.byTooltip('Создать задачу'));
  for (
    int i = 0;
    i < 60 &&
        find.textContaining('Не удалось сохранить проект').evaluate().isEmpty;
    i++
  ) {
    await t.pump(const Duration(milliseconds: 50));
  }
  expect(find.textContaining('Не удалось сохранить проект'), findsOneWidget);
  await failedSave.delete();
  expect(p.field(input).controller!.text, 'Проверить уровни');
  expect(p.store.document.data['tasks'], hasLength(number + 1));
  await vectorSaveBeforeUpdate!();
  await p.restart(diaryClock: DateTime.now);
  await p.tap(find.text('Продолжить'));
  expect(p.field(input).controller!.text, 'Проверить уровни');
  await p.tap(find.text('Отбросить'));
  await vectorSaveBeforeUpdate!();
  await p.restart(diaryClock: DateTime.now);
  expect(offer, findsNothing);
  expect(p.store.document.data['tasks'], hasLength(number + 1));
  await report('cleared');
});
