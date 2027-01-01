import 'dart:io';

import 'package:flutter/gestures.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:vector/data/vector_document.dart';
import 'package:vector/data/workspace_store.dart';
import 'package:vector/features/calendar/calendar_day_view.dart';
import 'package:vector/features/calendar/events_page.dart';

const last = '2026-12-31', first = '2027-01-01';

class _Store extends Fake implements WorkspaceStore {
  @override
  final document = VectorDocument.decode('{"projects":[],"tasks":[]}');
  @override
  final JsonObject localTabs = {};
  @override
  Stream<void> get changes => const Stream.empty();
  bool fail = false;
  int saves = 0;
  @override
  Future<void> save() async {
    saves++;
    if (fail) throw const FileSystemException('synthetic');
  }

  final row = <String, dynamic>{
    'id': 't1',
    'list': 'home',
    'title': 'Афиша',
    'due': last,
    'status': 'todo',
  };
  _Store() {
    document.data['tasks'] = [row];
    document.data['events'] = [
      <String, dynamic>{
        'id': 'meeting',
        'title': 'Просмотр',
        'start': last,
        'end': last,
        'time': '17:00',
      },
    ];
  }
}

Finder key(String name) => find.byKey(ValueKey(name));
Future<void> tap(WidgetTester t, Finder f) async {
  await t.ensureVisible(f);
  await t.tap(f, kind: PointerDeviceKind.mouse);
  await t.pumpAndSettle();
}

Future<void> _mount(
  WidgetTester t,
  _Store s, {
  DateTime Function()? clock,
  CalendarDayView? view,
}) async {
  await t.binding.setSurfaceSize(const Size(920, 690));
  await t.pumpWidget(
    MaterialApp(
      home: Scaffold(
        body: EventsPage(
          store: s,
          openTask: (_) {},
          revision: 0,
          initialDay: last,
          dayView: view ?? (CalendarDayView()..expanded = true),
          clock: clock ?? () => DateTime(2026, 12, 31, 16),
        ),
      ),
    ),
  );
  await t.pumpAndSettle();
}

void main() {
  testWidgets(
    'Keyboard menu moves only the due date and restores it across New Year',
    (t) async {
      final s = _Store();
      final before = s.document.encode();
      await _mount(t, s);
      final target = key('calendar-due:t1');
      await t.sendKeyEvent(LogicalKeyboardKey.tab);
      await t.pumpAndSettle();
      for (
        var i = 0;
        i < 20 &&
            !Focus.of(
              t.element(
                find
                    .descendant(of: target, matching: find.byType(InkWell))
                    .first,
              ),
            ).hasFocus;
        i++
      ) {
        await t.sendKeyEvent(LogicalKeyboardKey.tab);
        await t.pumpAndSettle();
      }
      await t.sendKeyDownEvent(LogicalKeyboardKey.shiftLeft);
      await t.sendKeyEvent(LogicalKeyboardKey.f10);
      await t.sendKeyUpEvent(LogicalKeyboardKey.shiftLeft);
      await t.pumpAndSettle();
      expect(key('pick-due-tomorrow'), findsOneWidget);
      await tap(t, key('pick-due-tomorrow'));
      expect(s.row['due'], first);
      expect(s.document.data['events'].single['start'], last);
      await tap(t, find.text('Отменить'));
      expect(s.document.encode(), before);
      expect(s.saves, 2);
    },
  );
  testWidgets(
    'A write error on move or undo preserves the last saved date and allows retry',
    (t) async {
      final s = _Store()..fail = true;
      await _mount(t, s);
      await tap(t, key('calendar-due:t1'));
      await tap(t, key('pick-due-tomorrow'));
      expect(s.row['due'], last);
      expect(find.text('Не удалось изменить срок'), findsOneWidget);
      s.fail = false;
      await tap(t, find.text('Повторить'));
      expect(s.row['due'], first);
      s.fail = true;
      await tap(t, find.text('Отменить'));
      expect(s.row['due'], first);
      expect(find.text('Не удалось отменить перенос'), findsOneWidget);
      s.fail = false;
      await tap(t, find.text('Повторить'));
      expect(s.row['due'], last);
      expect(s.saves, 4);
    },
  );
  testWidgets(
    'Changing the task behind the menu or after moving invalidates stale commands',
    (t) async {
      final s = _Store();
      await _mount(t, s);
      await tap(t, key('calendar-due:t1'));
      s.row['due'] = '2027-01-03';
      await tap(t, key('pick-due-tomorrow'));
      expect(s.row['due'], '2027-01-03');
      expect(s.saves, 0);
      s.row['due'] = last;
      await tap(t, key('calendar-due:t1'));
      await tap(t, key('pick-due-tomorrow'));
      s.row['due'] = '2027-01-04';
      await tap(t, find.text('Отменить'));
      expect(s.row['due'], '2027-01-04');
      expect(s.saves, 1);
    },
  );
  testWidgets(
    'Midnight leaves day and search intact. Tomorrow follows the new civil day',
    (t) async {
      final s = _Store();
      DateTime now = DateTime(2026, 12, 31, 23, 59, 54);
      await _mount(t, s, clock: () => now);
      final search = key('agenda-query');
      await t.enterText(search, 'Афиша');
      await t.pumpAndSettle();
      now = DateTime(2027, 1, 1, 0, 0, 1);
      await t.pump(const Duration(seconds: 7));
      await t.pumpAndSettle();
      expect(t.state<EventsPageState>(find.byType(EventsPage)).selected, last);
      expect(t.widget<TextField>(search).focusNode!.hasFocus, isTrue);
      expect(t.widget<TextField>(search).controller!.text, 'Афиша');
      expect(s.saves, 0);
      await tap(t, key('calendar-due:t1'));
      await tap(t, key('pick-due-tomorrow'));
      expect(s.row['due'], '2027-01-02');
      await tap(t, find.text('Отменить'));
      await tap(t, find.byTooltip('Следующий день'));
      expect(t.state<EventsPageState>(find.byType(EventsPage)).selected, first);
      await tap(t, find.byTooltip('Предыдущий день'));
      expect(t.state<EventsPageState>(find.byType(EventsPage)).selected, last);
      expect(s.row['due'], last);
    },
  );
}
