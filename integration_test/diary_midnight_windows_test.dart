import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:vector/core/updates/updates.dart' show vectorSaveBeforeUpdate;
import 'package:vector/features/diary/diary_page.dart';

import 'support/workspace_probe.dart';

void main() => windowsFocusTests('Diary at midnight', (p) async {
  final t = p.t, mode = p.mode, store = p.store, data = store.document.data;
  t.view.physicalSize = const Size(800, 740);
  var time = DateTime(2031, 12, 31, 23, 59);
  DateTime now() => time;
  String iso(DateTime d) => d.toIso8601String().substring(0, 10);
  final yesterday = iso(time);
  const today = '2032-01-01';
  const evening = 'Вечером зажгли фонарь у причала';
  const morning = 'Утро у реки';
  const second = 'Проверить карту и маршрут';
  const selection = TextSelection(baseOffset: 2, extentOffset: 7);
  const count = 3000;
  data['diaryNotes'] = [
    for (int i = 1; i <= count; i++)
      <String, dynamic>{
        'id': 'old-$i',
        'ownerId': 'me',
        'date': iso(DateTime.utc(2031, 12, 31 - i)),
        'body': 'Полевая запись $i. Утром был тихий ветер.',
        'extraNotes': [
          <String, dynamic>{
            'id': 'extra-$i',
            'ownerId': 'me',
            'title': 'Погода $i',
            'body': 'Ветер с запада. Дождь у озера.',
          },
        ],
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
  final body = p.key('diary-body'), search = p.key('diary-search');
  DiaryDraft draft() => t.widget<DiaryPage>(find.byType(DiaryPage)).draft;
  TextEditingController ctrl(Finder f) => p.field(f).controller!;
  void report(String label) {
    final d = draft();
    final field = body.evaluate().isNotEmpty ? body : search;
    final val = ctrl(field).value;
    debugPrint(
      'STATE $mode $label day=${d.day} focused=${p.focused(field)} sel=${val.selection.start}-${val.selection.end} len=${val.text.length} empty=${d.empty}',
    );
  }

  Future<void> goToday() async {
    final btn = find.text('Сегодня').hitTestable();
    await p.tap(
      btn.evaluate().isNotEmpty ? btn.first : find.text('Открыть сегодня'),
    );
  }

  await p.start(diaryClock: now);
  await p.tap(find.byTooltip('Дневник').first);
  expect(draft().day, yesterday);
  await t.enterText(body, evening);
  ctrl(body).selection = selection;
  await t.pumpAndSettle();
  await p.shot('evening');
  t.binding.handleAppLifecycleStateChanged(AppLifecycleState.inactive);
  time = DateTime(2032, 1, 1, 0, 2);
  t.binding.handleAppLifecycleStateChanged(AppLifecycleState.resumed);
  await t.pumpAndSettle();
  report('midnight');
  expect(find.text('Добавить за 31 дек'), findsOneWidget);
  p.checkField('resume', body, selection: selection);
  await p.shot('midnight');
  expect(draft().day, yesterday);
  expect(ctrl(body).text, evening);
  await goToday();
  report('today');
  expect(draft().day, today);
  expect(draft().empty, isTrue);
  await t.enterText(body, morning);
  await t.pumpAndSettle();
  await p.tap(find.text('Добавить заметку'));
  report('add');
  expect(t.testTextInput.hasAnyClients, isTrue);
  await p.shot('add');
  await p.esc();
  report('cancel');
  expect(ctrl(body).text, morning);
  expect((data['diaryNotes'] as List).last['extraNotes'], isNull);
  await p.shot('cancel');
  await p.tap(find.text('Добавить заметку'));
  t.testTextInput.enterText('П');
  await t.pump();
  expect(ctrl(body).text, 'П');
  t.testTextInput.enterText(second);
  await t.pump();
  ctrl(body).selection = selection;
  await t.pumpAndSettle();
  report('second');
  await p.shot('second');
  await vectorSaveBeforeUpdate!();
  await t.pumpAndSettle();
  const repeats = int.fromEnvironment('VECTOR_DIARY_REPEATS', defaultValue: 16);
  for (int i = 0; i < repeats; i++) {
    final watch = Stopwatch()..start();
    await p.chord(LogicalKeyboardKey.keyF, shift: true);
    await t.pumpAndSettle(const Duration(milliseconds: 8));
    final opened = watch.elapsedMicroseconds;
    expect(p.focused(search), isTrue);
    expect(t.testTextInput.hasAnyClients, isTrue);
    watch.reset();
    if (i == 0) {
      debugPrint('CLIENT $mode ${t.testTextInput.hasAnyClients}');
    }
    await t.enterText(search, 'фонарь');
    await t.pump();
    final hit = p.key('diary-item-$yesterday-main');
    expect(ctrl(search).text, 'фонарь');
    expect(hit, findsOneWidget);
    final found = watch.elapsedMicroseconds;
    debugPrint('TIME $mode $i $opened $found');
    await t.pumpAndSettle();
    if (i + 1 < repeats) {
      await p.esc();
      await p.esc();
      expect(body, findsOneWidget);
    }
  }
  await p.shot('found');
  await p.tap(find.text('Сначала новые'));
  report('sort');
  expect(ctrl(search).text, 'фонарь');
  await p.shot('sort');
  await p.tap(p.key('diary-item-$yesterday-main'));
  await p.shot('yesterday');
  report('yesterday');
  expect(ctrl(body).text, evening);
  await p.tap(find.text('Все записи').first);
  report('rootBack');
  expect(ctrl(search).text, 'фонарь');
  expect(find.text('Сначала старые'), findsOneWidget);
  await p.shot('rootBack');
  await p.tap(p.key('diary-root-today'));
  report('return');
  p.checkField('returned', body, selection: selection);
  await p.shot('return');
  expect(ctrl(body).text, second);
  await vectorSaveBeforeUpdate!();
  await p.restart(diaryClock: now);
  report('restart');
  await p.shot('restart');
  debugPrint('RESTART $mode ${ctrl(body).text == second}');
  expect(ctrl(body).text, second);
  p.checkField('restored', body, selection: selection);
  final rows = p.store.document.data['diaryNotes'] as List;
  expect(rows.last['extraNotes'], hasLength(1));
  expect(rows.last['body'], morning);
  expect(rows[count]['body'], evening);
  expect(p.store.document.data['diaryNotes'], hasLength(count + 2));
  if (!p.narrow) {
    await p.tap(find.byTooltip('Скрыть заметки дня'));
    expect(find.text('Заметки дня'), findsNothing);
    p.checkField('collapsed', body, selection: selection);
    await p.shot('collapsed');
  }
  await p.tap(find.byTooltip('Показать заметки дня'));
  expect(find.text('Заметки дня'), findsOneWidget);
  await p.shot('dayNotes');
  if (p.narrow) await p.esc();
  p.checkField('expanded', body, selection: selection);
  // Measure first usable input separately. tester.enterText would explicitly
  // attach a new client and mask the broken rail-to-history handoff.
  for (int i = 0; i < repeats; i++) {
    final watch = Stopwatch()..start();
    await p.chord(LogicalKeyboardKey.keyF, shift: true);
    for (int frame = 0; frame < 20; frame++) {
      await t.pump();
      if (body.evaluate().isEmpty &&
          search.evaluate().isNotEmpty &&
          p.focused(search) &&
          t.testTextInput.hasAnyClients) {
        break;
      }
    }
    final ready = watch.elapsedMicroseconds;
    expect(t.testTextInput.hasAnyClients, isTrue);
    expect(p.focused(search), isTrue);
    t.testTextInput.enterText('ф');
    await t.pump();
    expect(ctrl(search).text, 'ф');
    debugPrint('READY $mode $i $ready');
    t.testTextInput.enterText('фонарь');
    await t.pumpAndSettle();
    expect(ctrl(search).text, 'фонарь');
    expect(p.key('diary-item-$yesterday-main'), findsOneWidget);
    await p.esc();
    await p.esc();
    expect(p.focused(body), isTrue);
    expect(ctrl(body).selection, selection);
    expect(ctrl(body).text, second);
  }
});
