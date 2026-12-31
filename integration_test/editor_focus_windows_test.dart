import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:vector/features/projects/projects.dart';

import 'support/workspace_probe.dart';

void main() => windowsFocusTests('Editors', (p) async {
  final t = p.t,
      store = p.store,
      narrow = p.narrow,
      key = p.key,
      field = p.field,
      combo = p.combo,
      shot = p.shot,
      check = p.checkField;
  final body = key('note-body-input'), search = key('lab-find');
  final diary = key('diary-body'), query = key('diary-search');
  const selection = TextSelection(baseOffset: 2, extentOffset: 7);
  final home = t.view.physicalSize;
  Future<void> resize(bool change) async {
    t.view.physicalSize = change
        ? (narrow ? const Size(1920, 1080) : const Size(800, 740))
        : home;
    await t.pumpAndSettle();
  }

  final data = store.document.data;
  final project =
      createProject(title: 'Студия', color: '#f2a66c', stages: false)
        ..['id'] = 'studio'
        ..['notes'] = [
          <String, dynamic>{
            'id': 'n1',
            'title': 'План съёмки',
            'body': 'Вечерний свет',
            'updated': 1,
            'created': 1,
          },
        ];
  data['projects'].add(project);
  final date = DateTime.now().toIso8601String().substring(0, 10);
  store.localTabs[data['activeWs']] = <String, dynamic>{
    'active': 0,
    'tabs': [
      {
        'position': 0,
        'history': [
          {'page': 'note', 'id': 'studio/n1'},
        ],
      },
      {
        'position': 0,
        'history': [
          {'page': 'diary', 'id': date},
        ],
      },
    ],
    'appearance': {'scale': narrow ? 150 : 100},
  };

  await p.start();
  await combo(LogicalKeyboardKey.keyE);
  await shot('note');
  await t.enterText(body, 'Вечерний свет на площади');
  field(body).controller!.selection = selection;
  await combo(LogicalKeyboardKey.digit2);
  await t.enterText(diary, 'Проверить дневник');
  field(diary).controller!.selection = selection;
  await combo(LogicalKeyboardKey.digit1);
  check('noteBack', body, selection: selection);
  await shot('noteBack');
  await combo(LogicalKeyboardKey.keyF);
  check('noteSearch', search);
  await shot('noteSearch');
  await resize(true);
  check('noteResizeSearch', search);
  await shot('noteResizeSearch');
  await t.enterText(search, 'свет');
  const querySelection = TextSelection.collapsed(offset: 2);
  field(search).controller!.selection = querySelection;
  await combo(LogicalKeyboardKey.tab);
  await combo(LogicalKeyboardKey.tab, shift: true);
  check('noteSearchBack', search, selection: querySelection);
  await p.esc();
  expect(field(search).controller!.text, isEmpty);
  await p.esc();
  check('noteEscape', body, selection: selection);
  await resize(false);
  check('noteResizeBack', body, selection: selection);
  await shot('noteResizeBack');
  await combo(LogicalKeyboardKey.digit2);
  check('diaryBack', diary, selection: selection);
  await shot('diaryBack');
  await combo(LogicalKeyboardKey.keyF);
  check('diarySearch', query);
  await shot('diarySearch');
  await combo(LogicalKeyboardKey.tab);
  await combo(LogicalKeyboardKey.tab, shift: true);
  check('diarySearchBack', query);
  await resize(true);
  check('diaryResizeSearch', query);
  await shot('diaryResize');
  if (!narrow) {
    t.view.physicalSize = const Size(660, 740);
    await t.pumpAndSettle();
    expect(query, findsNothing);
    check('diaryHiddenSearch', diary, selection: selection);
  } else {
    await p.esc();
  }
  await resize(false);
  check('diaryEscape', diary, selection: selection);
  await shot('diaryEscape');
  await p.tab();
  expect(p.focused(diary), isFalse);
  await shot('tab');
  await p.tab(back: true);
  check('shiftTab', diary, selection: selection);
  await shot('shiftTab');
});
