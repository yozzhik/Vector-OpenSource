import 'dart:collection';

import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:vector/core/updates/updates.dart' show vectorSaveBeforeUpdate;
import 'package:vector/features/notes/project_notes.dart';
import 'package:vector/features/projects/projects.dart' show createProject;

import 'support/workspace_probe.dart';

class _Counted extends MapView<String, dynamic> {
  _Counted(super.map);
  static int reads = 0;
  @override
  dynamic operator [](Object? key) {
    if (key == 'body') reads++;
    return super[key];
  }
}

void main() => windowsFocusTests('Lab links from a captured thought', (
  p,
) async {
  final t = p.t, mode = p.mode, store = p.store, data = store.document.data;
  const name = 'Партитура';
  const renamed = 'Партитура концерта';
  const idea = 'Проверить переход ко второй части';
  final project =
      createProject(title: 'Студия', color: '#f2a66c', stages: false)
        ..['id'] = 'studio'
        ..['labFolders'] = [
          <String, dynamic>{'id': 'old', 'name': 'Эскизы'},
          <String, dynamic>{'id': 'new', 'name': 'Репетиции'},
        ]
        ..['notes'] = [
          for (final id in ['old', 'new'])
            <String, dynamic>{
              'id': id,
              'title': name,
              'body': id == 'new' ? 'Партия скрипки' : 'Эскиз для обсуждения',
              'folderId': id,
              'updated': 4000,
            },
          for (int i = 0; i < 2998; i++)
            _Counted({
              'id': 'n$i',
              'title': 'Черновик $i',
              'body': i % 12 == 0
                  ? 'К репетиции [[note:n2|запись]]'
                  : 'Текст $i',
              'updated': i,
            }),
        ];
  data['projects'] = [project];
  store.localTabs[data['activeWs']] = <String, dynamic>{
    'active': 0,
    'tabs': [
      {
        'position': 0,
        'history': [
          {'page': 'home'},
        ],
      },
    ],
    'appearance': {'scale': p.narrow ? 150 : 100},
  };
  final body = p.key('note-body-input'), title = p.key('note-title-input');
  Future<void> wait(bool Function() check, String label) async {
    for (int i = 0; i < 180 && !check(); i++) {
      await t.pump(const Duration(milliseconds: 8));
    }
    await t.pumpAndSettle();
    expect(check(), isTrue, reason: label);
  }

  Future<void> key(LogicalKeyboardKey k, PhysicalKeyboardKey physical) async {
    await t.sendKeyEvent(k, physicalKey: physical);
    await t.pumpAndSettle();
  }

  await p.start();
  await p.combo(LogicalKeyboardKey.keyM, shift: true);
  await t.enterText(p.key('idea-input'), idea);
  await p.combo(LogicalKeyboardKey.enter);
  await t.enterText(p.key('idea-note-path'), 'Репетиции');
  await t.pumpAndSettle();
  await t.testTextInput.receiveAction(TextInputAction.search);
  await wait(() => body.evaluate().isNotEmpty && p.focused(body), 'thought');
  expect(project['notes'], hasLength(3001));
  final notes = project['notes'] as List;
  final source = notes.firstWhere(
    (r) => r['title'] == idea || r['body'] == idea,
  );
  final id = source['id'];
  final lab = find.byType(ProjectNotes);
  String? active() => t.widget<ProjectNotes>(lab).current?['id'];
  expect(active(), id);
  await p.shot('thought');
  const lead = 'Уточнить обозначения в ';
  final prefix = [
    for (int i = 1; i <= 38; i++) 'Часть $i. Проверить темп и штрихи.',
    lead,
  ].join('\n');
  await t.enterText(body, prefix);
  await t.pumpAndSettle();
  const typed = '[[Партитура';
  final ctrl = p.field(body).controller!;
  final options = find.text('Заметка · Партитура');
  for (int i = 2; i <= typed.length; i++) {
    final s = prefix + typed.substring(0, i);
    _Counted.reads = 0;
    final timer = Stopwatch()..start();
    t.testTextInput.updateEditingValue(
      TextEditingValue(
        text: s,
        selection: TextSelection.collapsed(offset: s.length),
      ),
    );
    await t.pump();
    final first = timer.elapsedMicroseconds;
    final state = t.state(lab) as dynamic;
    for (int j = 0; j < 90 && state.suggestEnd != s.length; j++) {
      await t.pump(const Duration(milliseconds: 5));
    }
    final ready = timer.elapsedMicroseconds;
    final reads = _Counted.reads;
    debugPrint(
      'SUGGEST $mode i=$i first=$first ready=$ready reads=$reads end=${state.suggestEnd == s.length} count=${state.suggestions.length}',
    );
    expect(state.suggestEnd, s.length);
    if (i > 2) {
      expect(reads, 0, reason: 'Picker must not reread unrelated note bodies');
    }
  }
  await t.pumpAndSettle();
  await p.shot('choices');
  expect(options, findsNWidgets(2));
  expect(find.text('Студия / Эскизы'), findsOneWidget);
  expect(find.text('Студия / Репетиции'), findsWidgets);
  if (p.narrow) {
    await t.ensureVisible(options.last);
    await t.pumpAndSettle();
    await p.tap(options.last);
  } else {
    await key(LogicalKeyboardKey.arrowDown, PhysicalKeyboardKey.arrowDown);
    await key(LogicalKeyboardKey.enter, PhysicalKeyboardKey.enter);
  }
  debugPrint('INSERT $mode ${ctrl.text.substring(prefix.length)}');
  expect(ctrl.text, contains('new|$name]]'));
  final expected = ctrl.text;
  await p.shot('insert');
  expect(ctrl.text, endsWith('[[note:studio:new|$name]]'));
  final caret = ctrl.selection.extentOffset;
  final nav = Stopwatch()..start();
  if (p.narrow) {
    await p.tap(p.key('lab-link-open'));
  } else {
    await key(LogicalKeyboardKey.f12, PhysicalKeyboardKey.f12);
  }
  const swipes = 0;
  await wait(() => active() == 'new', 'linked note');
  debugPrint('FOLLOW $mode us=${nav.elapsedMicroseconds} swipes=$swipes');
  await p.shot('target');
  await p.combo(LogicalKeyboardKey.keyE);
  await wait(() => title.evaluate().isNotEmpty, 'title');
  await t.enterText(title, renamed);
  await p.combo(LogicalKeyboardKey.keyE);
  await wait(() => body.evaluate().isEmpty, 'saved title');
  expect(notes.firstWhere((r) => r['id'] == 'new')['title'], renamed);
  await p.shot('renamed');
  final rev = Stopwatch()..start();
  await p.combo(LogicalKeyboardKey.keyB, shift: true);
  await wait(() => p.key('backlink-query').evaluate().isNotEmpty, 'backlinks');
  rev.stop();
  await p.shot('backlinks');
  rev.start();
  await key(LogicalKeyboardKey.enter, PhysicalKeyboardKey.enter);
  await wait(() => active() == id, 'return');
  debugPrint('BACK $mode us=${rev.elapsedMicroseconds}');
  await p.shot('return');
  expect(source['body'], expected);
  debugPrint(
    'RETURN $mode oldLabel=${find.text(name).evaluate().length} editing=${body.evaluate().length}',
  );
  expect(body, findsOneWidget);
  await wait(() => body.evaluate().isNotEmpty, 'edit source');
  debugPrint(
    'CARET $mode sel=${p.field(body).controller!.selection.extentOffset} line=${prefix.length - lead.length} focus=${p.focused(body)}',
  );
  expect(p.field(body).controller!.selection.extentOffset, caret);
  expect(p.field(body).controller!.text, expected);
  expect(p.focused(body), isTrue);
  expect(find.textContaining(renamed), findsWidgets);
  await p.shot('resume');
  // Measure input readiness independently of pumpAndSettle. The previous
  // path stops in the reader, while this one resumes a focused text field.
  for (int i = 0; i < 5; i++) {
    await key(LogicalKeyboardKey.f12, PhysicalKeyboardKey.f12);
    await wait(() => active() == 'new', 'repeat target');
    final timer = Stopwatch()..start();
    await p.chord(LogicalKeyboardKey.keyB, shift: true);
    final query = p.key('backlink-query');
    for (
      int j = 0;
      j < 180 && (query.evaluate().isEmpty || !p.focused(query));
      j++
    ) {
      await t.pump(const Duration(milliseconds: 8));
    }
    expect(p.focused(query), isTrue);
    final picker = timer.elapsedMicroseconds;
    await t.sendKeyEvent(
      LogicalKeyboardKey.enter,
      physicalKey: PhysicalKeyboardKey.enter,
    );
    bool ready() =>
        body.evaluate().isNotEmpty &&
        p.focused(body) &&
        p.field(body).controller!.selection.extentOffset == caret &&
        query.evaluate().isEmpty;
    for (int j = 0; j < 180 && !ready(); j++) {
      await t.pump(const Duration(milliseconds: 8));
    }
    expect(ready(), isTrue);
    final resumed = timer.elapsedMicroseconds;
    await t.pumpAndSettle();
    debugPrint(
      'RESUME $mode i=$i picker=$picker ready=$resumed settled=${timer.elapsedMicroseconds}',
    );
    expect(active(), id);
    expect(p.field(body).controller!.text, expected);
  }
  await vectorSaveBeforeUpdate!();
  await p.restart(diaryClock: DateTime.now);
  final saved = p.store.document.data['projects'].first['notes'] as List;
  expect(saved.firstWhere((r) => r['id'] == id)['body'], expected);
  expect(saved.firstWhere((r) => r['id'] == 'new')['title'], renamed);
  await p.shot('restart');
  expect(active(), id);
  Future<void> lastLink() async {
    await p.combo(LogicalKeyboardKey.keyE);
    await wait(
      () => body.evaluate().isNotEmpty && p.focused(body),
      'edit after reopen',
    );
    await t.sendKeyDownEvent(
      LogicalKeyboardKey.controlLeft,
      physicalKey: PhysicalKeyboardKey.controlLeft,
    );
    await t.sendKeyEvent(
      LogicalKeyboardKey.end,
      physicalKey: PhysicalKeyboardKey.end,
    );
    await t.sendKeyUpEvent(
      LogicalKeyboardKey.controlLeft,
      physicalKey: PhysicalKeyboardKey.controlLeft,
    );
    await t.pumpAndSettle();
    expect(p.field(body).controller!.text, expected);
    expect(p.field(body).controller!.selection.extentOffset, caret);
    expect(p.key('lab-link-open'), findsOneWidget);
  }

  await lastLink();
  await key(LogicalKeyboardKey.f12, PhysicalKeyboardKey.f12);
  await wait(() => active() == 'new', 'same target after restart');
  final menu = find.descendant(of: lab, matching: find.byTooltip('Ещё'));
  await p.tap(menu);
  await p.tap(find.text('Удалить заметку'));
  await wait(() => active() != 'new', 'removed');
  expect(saved.where((r) => r['id'] == 'new'), isEmpty);
  debugPrint('DELETE $mode sourceActive=${active() == id}');
  await wait(
    () => active() == id && body.evaluate().isNotEmpty && p.focused(body),
    'return to broken reference',
  );
  expect(p.field(body).controller!.selection.extentOffset, caret);
  expect(find.text('Заметка недоступна · Ссылка сохранена'), findsOneWidget);
  await p.shot('removed');
  await key(LogicalKeyboardKey.f12, PhysicalKeyboardKey.f12);
  expect(active(), id);
  await p.tap(find.text('Отменить'));
  await wait(
    () => saved.where((r) => r['id'] == 'new').length == 1,
    'undo deletion',
  );
  expect(saved.firstWhere((r) => r['id'] == id)['body'], expected);
  expect(saved.firstWhere((r) => r['id'] == 'new')['title'], renamed);
  expect(active(), id);
  await t.showKeyboard(body);
  await t.pumpAndSettle();
  await p.shot('restored');
  await key(LogicalKeyboardKey.f12, PhysicalKeyboardKey.f12);
  await wait(() => active() == 'new', 'restored reference');
  await vectorSaveBeforeUpdate!();
  await p.restart(diaryClock: DateTime.now);
  final reopened = p.store.document.data['projects'].first['notes'] as List;
  expect(reopened.where((r) => r['id'] == 'new').single['title'], renamed);
  expect(reopened.where((r) => r['id'] == id).single['body'], expected);
});
