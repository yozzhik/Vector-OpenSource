import 'package:flutter/gestures.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:vector/features/projects/projects.dart';
import 'package:vector/features/tasks/list_tasks.dart';
import 'package:vector/features/tasks/task_inspector.dart';
import 'package:vector/features/tasks/task_list_page.dart';

import 'support/workspace_probe.dart';

void main() => windowsFocusTests('Workspace focus', (p) async {
  final t = p.t,
      store = p.store,
      narrow = p.narrow,
      mode = p.mode,
      key = p.key,
      field = p.field,
      shot = p.shot,
      check = p.checkField;
  final chord = p.chord, focused = p.focused, tap = p.tap;
  final sub = find.byWidgetPredicate(
    (w) => w is TextField && w.decoration?.hintText == 'Добавить подзадачу',
  );
  final input = key('idea-input');

  double scroll() =>
      t.widget<TaskListPage>(find.byType(TaskListPage)).view!.scroll;

  final doc = store.document;
  final project =
      createProject(title: 'Студия', color: '#f2a66c', stages: false)
        ..['labFolders'] = [
          <String, dynamic>{'id': 'press', 'name': 'Печать'},
        ]
        ..['notes'] = [
          for (int i = 0; i < 800; i++)
            <String, dynamic>{
              'id': 'n$i',
              'title': 'Черновик $i',
              'body': 'Текст $i',
              'updated': i,
            },
        ];
  doc.data['projects'].add(project);
  final sample = createListTask(doc, 'home', 'Образец', DateTime.now());
  doc.data['tasks'].addAll([
    for (int i = 0; i < 4000; i++)
      <String, dynamic>{
        ...sample,
        'title': 'Монтаж $i',
        'id': 'sample-$i',
        'priority': i.isEven ? 'high' : 'low',
        'order': i * 1000,
        'subs': [],
        'comments': [],
      },
  ]);
  store.localTabs[doc.data['activeWs']] = <String, dynamic>{
    'active': 0,
    'tabs': [
      {
        'position': 0,
        'history': [
          {'page': 'home'},
        ],
      },
    ],
    'appearance': {'scale': narrow ? 150 : 100},
  };

  await p.start();
  await shot('initial');
  await tap(key('daily-filter-important'));
  await t.enterText(find.byType(TextField).first, 'Заказать тираж');
  await t.pumpAndSettle();
  final list = find.descendant(
    of: key('daily-main'),
    matching: find.byType(CustomScrollView),
  );
  t.widget<CustomScrollView>(list).controller!.jumpTo(910);
  await t.pumpAndSettle();

  await shot('list');

  await tap(find.textContaining('Монтаж ').hitTestable().first);
  // The title also supports double-click to rename.
  await t.pump(kDoubleTapTimeout);
  await t.pumpAndSettle();

  await shot('task');
  final task = t.widget<TaskInspector>(find.byType(TaskInspector)).task;
  await t.ensureVisible(sub);
  await t.enterText(sub, 'Уточнить цвет');
  field(sub).controller!.selection = const TextSelection.collapsed(offset: 8);
  await t.pumpAndSettle();
  final offset = scroll();

  await shot('home');
  t.binding.handlePointerEvent(
    const PointerHoverEvent(device: 1, position: Offset(2, 2)),
  );
  await t.pumpAndSettle();
  debugPrint('START $mode ${task['title']} $offset');
  // Endpoints are observed in the test binding, before PNG capture.
  const count = int.fromEnvironment('VECTOR_FOCUS_REPEATS', defaultValue: 24);
  const caret = TextSelection.collapsed(offset: 8);
  for (int i = 0; i < count; i++) {
    final watch = Stopwatch()..start();
    await chord(LogicalKeyboardKey.keyM, shift: true);
    int? shown, ready;
    for (int j = 0; j < 20; j++) {
      await t.pump();
      if (input.evaluate().isEmpty) continue;
      shown ??= watch.elapsedMicroseconds;
      if (focused(input) && t.testTextInput.hasAnyClients) {
        ready = watch.elapsedMicroseconds;
        break;
      }
    }
    watch.stop();
    debugPrint('TIME $mode $i $shown $ready');
    expect(ready, isNotNull);
    t.testTextInput.enterText('Я');
    await t.pump();
    expect(field(input).controller!.text, 'Я');
    t.testTextInput.enterText('');
    await t.pumpAndSettle();
    if (i == 0) {
      await shot('input');
    }
    await chord(LogicalKeyboardKey.keyW);
    await t.pumpAndSettle();
    await t.pump(const Duration(milliseconds: 16));
    expect(find.byType(TaskInspector), findsOneWidget);
    expect(field(sub).controller!.text, 'Уточнить цвет');
    expect(focused(sub), isTrue);
    expect(field(sub).controller!.selection, caret);
  }

  check('preResize', sub, selection: caret);
  final orig = t.view.physicalSize;
  final owner = field(sub).controller!;
  const range = TextSelection(baseOffset: 2, extentOffset: 7);
  owner.selection = range;
  t.view.physicalSize = narrow ? const Size(1920, 1080) : const Size(800, 740);
  await t.pumpAndSettle();
  check('resize', sub, selection: range);
  await shot('resize');
  t.view.physicalSize = orig;
  await t.pumpAndSettle();
  check('resizeBack', sub, selection: range);
  await shot('resizeBack');
  owner.selection = caret;
  if (narrow) {
    await p.combo(LogicalKeyboardKey.keyB);
    expect(focused(sub), isFalse);
    await p.esc();
    check('sidebar', sub, selection: caret);
  }
  await p.combo(LogicalKeyboardKey.keyK);
  await shot('search');
  await p.esc();
  check('afterSearch', sub, selection: caret);
  await shot('afterSearch');
  t.testTextInput.updateEditingValue(
    owner.value.replaced(owner.selection, '!'),
  );
  await t.pump();
  expect(owner.text, 'Уточнить! цвет');
  await p.combo(LogicalKeyboardKey.keyM, shift: true);
  await t.enterText(input, 'Проверка');
  field(input).controller!.selection = const TextSelection.collapsed(offset: 3);
  await chord(LogicalKeyboardKey.arrowLeft, alt: true);
  await t.pumpAndSettle();
  check('altLeft', input);
  expect(field(input).controller!.text, 'Проверка');
  await shot('altLeft');
});
