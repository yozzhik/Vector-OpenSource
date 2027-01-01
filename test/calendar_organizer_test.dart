import 'dart:io';
import 'dart:ui' as ui;

import 'package:flutter/rendering.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:vector/data/vector_document.dart';
import 'package:vector/data/workspace_store.dart';
import 'package:vector/features/calendar/events_page.dart';
import 'package:vector/features/overview/overview_tasks.dart';
import 'package:vector/main.dart';
import 'package:vector/shared/vector_dialog.dart';
import 'package:vector/core/updates/updates.dart' show vectorSaveBeforeUpdate;

class _Store extends Fake implements WorkspaceStore {
  @override
  final document = VectorDocument.decode('{"projects":[],"tasks":[]}');
  @override
  final JsonObject localTabs = {};
  @override
  Stream<void> get changes => const Stream.empty();
  @override
  Future<void> saveTabs() async {}
  @override
  Future<void> save() async {}
}

_Store _fixture() {
  final store = _Store();
  final d = DateTime.now();
  String day(int delta) => isoDay(DateTime(d.year, d.month, d.day + delta));
  store.document.data['projects'] = [
    {
      'id': 'visible',
      'title': 'Design studio',
      'members': ['me'],
      'color': '#8caee9',
    },
    {
      'id': 'private',
      'title': 'Restricted project',
      'members': ['other'],
    },
    {
      'id': 'archived',
      'title': 'Archived project',
      'members': ['me'],
      'archived': true,
    },
  ];
  store.document.data['events'] = [
    {
      'id': 'event-1',
      'title': 'Planning review',
      'projectId': 'visible',
      'start': day(0),
      'end': day(0),
      'time': '10:00',
    },
    {
      'id': 'event-2',
      'title': 'Design workshop',
      'start': day(-1),
      'end': day(1),
      'time': '13:00',
    },
    {
      'id': 'event-secret',
      'title': 'Restricted event',
      'projectId': 'private',
      'start': day(0),
      'end': day(0),
    },
  ];
  store.document.data['tasks'] = [
    {
      'id': 'later',
      'title': 'Later task',
      'list': 'personal',
      'status': 'todo',
      'due': day(5),
      'priority': 'low',
    },
    for (var i = 1; i <= 5; i++)
      {
        'id': 'task-$i',
        'title': 'Task $i',
        'list': 'home',
        'status': 'todo',
        'due': day(0),
        'priority': i == 5 ? 'high' : 'low',
        'order': i,
      },
    {
      'id': 'done',
      'title': 'Completed task',
      'list': 'personal',
      'status': 'done',
      'due': day(0),
    },
    {
      'id': 'hidden',
      'title': 'Restricted task',
      'projectId': 'private',
      'status': 'todo',
      'due': day(0),
    },
    {
      'id': 'archived-task',
      'title': 'Archived task',
      'projectId': 'archived',
      'status': 'todo',
      'due': day(0),
    },
  ];
  return store;
}

Widget _screen(
  _Store store,
  ValueChanged<JsonObject> open, {
  GlobalKey? boundary,
}) {
  final app = MaterialApp(
    debugShowCheckedModeBanner: false,
    theme: ThemeData(fontFamily: 'Segoe UI', brightness: Brightness.dark),
    home: Scaffold(
      body: EventsPage(store: store, openTask: open, revision: 0),
    ),
  );
  return boundary == null ? app : RepaintBoundary(key: boundary, child: app);
}

void main() {
  testWidgets(
    'day overflow reveals all selected entries, reset today and no ACL titles',
    (t) async {
      await t.binding.setSurfaceSize(const Size(1440, 900));
      final store = _fixture(), before = store.document.encode();
      JsonObject? opened;
      await t.pumpWidget(_screen(store, (row) => opened = row));
      await t.pumpAndSettle();
      expect(find.text('Restricted task'), findsNothing);
      expect(find.text('Restricted event'), findsNothing);
      expect(find.text('Archived task'), findsNothing);
      final today = isoDay(DateTime.now());
      await t.tap(find.byKey(ValueKey('calendar-overflow:$today')));
      await t.pumpAndSettle();
      expect(find.byKey(const ValueKey('agenda-query')), findsOneWidget);
      expect(find.text('Task 5'), findsOneWidget);
      expect(find.text('Completed task'), findsOneWidget);
      expect(find.text('Restricted task'), findsNothing);
      expect(find.text('Restricted event'), findsNothing);
      await t.tap(find.byKey(const ValueKey('agenda-back')));
      await t.pumpAndSettle();
      final panel = find.byKey(const ValueKey('calendar-selected-day'));
      expect(panel, findsOneWidget);
      expect(
        find.descendant(of: panel, matching: find.text('Task 5')),
        findsOneWidget,
      );
      await t.tap(find.descendant(of: panel, matching: find.text('Task 5')));
      expect(opened?['id'], 'task-5');
      await t.drag(
        find.descendant(of: panel, matching: find.byType(ListView)),
        const Offset(0, -450),
      );
      await t.pumpAndSettle();
      expect(
        find
            .descendant(of: panel, matching: find.text('Completed task'))
            .hitTestable(),
        findsOneWidget,
      );
      await t.tap(find.byKey(const ValueKey('calendar-clear-day')));
      await t.pumpAndSettle();
      expect(panel, findsNothing);
      await t.tap(find.byKey(const ValueKey('calendar-today')));
      await t.pumpAndSettle();
      expect(panel, findsOneWidget);
      expect(store.document.encode(), before);
      expect(t.takeException(), isNull);
    },
  );
  testWidgets(
    'narrow selected day panel before calendar, agenda grouped and week sorted',
    (t) async {
      await t.binding.setSurfaceSize(const Size(800, 650));
      final store = _fixture(), before = store.document.encode();
      await t.pumpWidget(_screen(store, (_) {}));
      await t.pumpAndSettle();
      await t.tap(find.byKey(const ValueKey('calendar-today')));
      await t.pumpAndSettle();
      final selected = find.byKey(const ValueKey('calendar-selected-day'));
      expect(selected, findsOneWidget);
      expect(
        t.getTopLeft(selected).dy,
        lessThan(
          t
              .getTopLeft(
                find.byKey(ValueKey('calendar-day:${isoDay(DateTime.now())}')),
              )
              .dy,
        ),
      );
      expect(
        find.byKey(const ValueKey('calendar-add-selected')),
        findsOneWidget,
      );
      await t.tap(find.byKey(const ValueKey('calendar-clear-day')));
      await t.pumpAndSettle();
      final list = find.byKey(const ValueKey('calendar-week-tasks'));
      expect(list, findsOneWidget);
      expect(
        t
            .getTopLeft(
              find.descendant(of: list, matching: find.text('Task 5')),
            )
            .dy,
        lessThan(
          t
              .getTopLeft(
                find.descendant(of: list, matching: find.text('Task 1')),
              )
              .dy,
        ),
      );
      await t.tap(find.text('\u0421\u043f\u0438\u0441\u043e\u043a'));
      await t.pumpAndSettle();
      expect(
        find.byKey(ValueKey('calendar-agenda-day:${isoDay(DateTime.now())}')),
        findsOneWidget,
      );
      expect(store.document.encode(), before);
      expect(t.takeException(), isNull);
    },
  );
  testWidgets(
    'real shell route opens selected-date event dialog and Esc preserves data',
    (t) async {
      await t.binding.setSurfaceSize(const Size(800, 650));
      final store = _Store();
      final before = store.document.encode();
      store.localTabs[store.document.data['activeWs']] = {
        'active': 0,
        'tabs': [
          {
            'position': 0,
            'history': [
              {'page': 'events'},
            ],
          },
        ],
      };
      vectorSaveBeforeUpdate = store.save;
      addTearDown(() => vectorSaveBeforeUpdate = null);
      await t.pumpWidget(MyApp(store: store, enableAutomaticUpdates: false));
      await t.pumpAndSettle();
      expect(find.byType(EventsPage), findsOneWidget);
      await t.tap(find.byKey(const ValueKey('calendar-today')));
      await t.pumpAndSettle();
      await t.tap(find.byKey(const ValueKey('calendar-add-selected')));
      await t.pumpAndSettle();
      final dialog = find.byType(VectorDialog);
      expect(dialog, findsOneWidget);
      final d = DateTime.now();
      String pad(int v) => v.toString().padLeft(2, '0');
      expect(
        find.descendant(
          of: dialog,
          matching: find.byTooltip(
            'Начало · ${pad(d.day)}.${pad(d.month)}.${d.year}',
          ),
        ),
        findsWidgets,
      );
      await t.sendKeyEvent(LogicalKeyboardKey.escape);
      await t.pumpAndSettle();
      expect(dialog, findsNothing);
      expect(store.document.encode(), before);
      await t.pumpWidget(const SizedBox());
    },
  );
  testWidgets('synthetic screenshot fixture', (t) async {
    final path = Platform.environment['VECTOR_STAGE79_SCREENSHOT_DIR'];
    if (path == null) return;
    final n =
        Platform.environment['VECTOR_STAGE79_SCREENSHOT_PHASE'] ?? 'candidate';
    final font = FontLoader('Segoe UI');
    font.addFont(
      Future.value(
        ByteData.sublistView(
          File(r'C:\Windows\Fonts\segoeui.ttf').readAsBytesSync(),
        ),
      ),
    );
    await font.load();
    await t.binding.setSurfaceSize(null);
    t.view.devicePixelRatio = 1;
    addTearDown(t.view.resetDevicePixelRatio);
    addTearDown(t.view.resetPhysicalSize);
    for (final size in [
      const Size(1440, 900),
      const Size(800, 650),
      const Size(1919, 1021),
    ]) {
      t.view.physicalSize = size;
      final key = GlobalKey();
      await t.pumpWidget(_screen(_fixture(), (_) {}, boundary: key));
      await t.pumpAndSettle();
      await t.ensureVisible(
        find.byKey(ValueKey('calendar-day:${isoDay(DateTime.now())}')),
      );
      await t.tap(
        find.byKey(ValueKey('calendar-day:${isoDay(DateTime.now())}')),
      );
      await t.pumpAndSettle();
      await t.runAsync(() async {
        final boundary =
            key.currentContext!.findRenderObject()! as RenderRepaintBoundary;
        final image = await boundary.toImage();
        final data = (await image.toByteData(format: ui.ImageByteFormat.png))!;
        await File('$path/stage79-$n-${size.width.toInt()}.png')
            .writeAsBytes(data.buffer.asUint8List());
        image.dispose();
      });
      await t.pumpWidget(const SizedBox());
    }
  });
}
