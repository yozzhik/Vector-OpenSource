import 'dart:async';
import 'dart:io';

import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:vector/data/draft_book.dart';
import 'package:vector/data/workspace_store.dart';
import 'package:vector/features/calendar/event_dialog.dart';
import 'package:vector/features/calendar/events_page.dart';

void main() {
  const day = '2031-12-31';
  const next = '2032-01-01';
  Finder key(String value) => find.byKey(ValueKey(value));
  Finder field(String label) => find.byWidgetPredicate(
    (w) => w is TextField && w.decoration?.labelText == label,
  );
  for (final size in [const Size(533, 454), const Size(1440, 900)]) {
    testWidgets(
      'Esc, resume on a different day and discard a partial event at $size',
      (t) async {
        final run = WorkspaceStore.runIsolated;
        WorkspaceStore.runIsolated = <T>(FutureOr<T> Function() task) async =>
            task();
        t.view.devicePixelRatio = 1;
        t.view.physicalSize = size;
        final store = (await t.runAsync(() async {
          final dir = await Directory.systemTemp.createTemp('vector-event-');
          final store = await WorkspaceStore.open(dir);
          for (final id in ['alpha', 'beta', 'private']) {
            store.document.data['projects'].add(<String, dynamic>{
              'id': id,
              'title': 'Выставка',
              'members': ['me'],
              if (id == 'private') 'readOnly': true,
            });
          }
          await store.save();
          return store;
        }))!;
        final book = store.recovery!;
        Future<void> tap(Finder f) async {
          await t.ensureVisible(f);
          await t.pumpAndSettle();
          await t.tap(f);
          await t.pumpAndSettle();
        }

        try {
          await t.pumpWidget(
            MaterialApp(
              home: Scaffold(
                body: EventsPage(
                  store: store,
                  initialDay: day,
                  revision: 0,
                  openTask: (_) {},
                ),
              ),
            ),
          );
          await t.pumpAndSettle();
          await tap(key('calendar-create-event'));
          await t.enterText(field('Название события'), 'Встреча');
          await tap(key('event-project'));
          expect(find.text('3 · Выставка'), findsNothing);
          await tap(find.text('2 · Выставка').last);
          await tap(find.text('По времени'));
          await t.enterText(key('event-begin'), '23:30');
          await tap(key('event-duration-60'));
          expect(find.textContaining('Выберите часовой пояс'), findsOneWidget);
          await tap(key('event-zone'));
          await tap(find.text('UTC').last);
          await tap(key('event-duration-60'));
          expect(
            t.widget<TextField>(key('event-finish')).controller!.text,
            '00:30',
          );
          await t.enterText(key('event-finish'), '0:');
          await t.enterText(field('Заметка'), 'План зала');
          await t.runAsync(book.flush);
          await t.pumpAndSettle();
          expect(find.text('Черновик на устройстве'), findsOneWidget);
          await t.sendKeyEvent(LogicalKeyboardKey.escape);
          await t.pumpAndSettle();
          expect(find.byType(EventDialog), findsNothing);
          expect(store.document.data['events'], isEmpty);
          final copy = book.pendingEvents.single;
          expect(copy.target.kind, DraftKind.newEvent);
          expect(copy.target.project, 'beta');
          expect(copy.event!.end, next);
          expect(copy.event!.start, day);
          expect(copy.title, 'Встреча');
          expect(copy.text, 'План зала');
          expect(copy.event!.finish, '0:');
          expect(copy.event!.zone, 'UTC');
          expect(find.text('План зала'), findsNothing);
          final page = t.state<EventsPageState>(find.byType(EventsPage));
          page.showDay('2032-02-02');
          await t.pumpAndSettle();
          await tap(key('event-restore'));
          final form = t.widget<EventDialog>(find.byType(EventDialog));
          expect(form.edit.id, copy.target.id);
          expect(find.byTooltip('Начало · 31.12.2031'), findsOneWidget);
          expect(find.byTooltip('Окончание · 01.01.2032'), findsOneWidget);
          expect(
            t.widget<TextField>(key('event-finish')).controller!.text,
            '0:',
          );
          expect(find.text('План зала'), findsOneWidget);
          expect(book.pendingEvents, isEmpty);
          await tap(find.text('Отложить'));
          expect(book.pendingEvents.single.target, copy.target);
          expect(page.selected, '2032-02-02');
          await tap(key('event-discard'));
          await t.sendKeyEvent(LogicalKeyboardKey.escape);
          await t.pumpAndSettle();
          expect(book.pendingEvents.single.target, copy.target);
          await tap(key('event-discard'));
          await tap(find.text('Отбросить копию'));
          await t.runAsync(book.flush);
          await t.pumpAndSettle();
          expect(book.pendingEvents, isEmpty);
          expect(key('event-restore'), findsNothing);
          expect(store.document.data['events'], isEmpty);
          await tap(find.byTooltip('Следующий месяц'));
          await tap(key('calendar-create-event'));
          expect(find.byTooltip('Начало · 01.03.2032'), findsOneWidget);
          await t.enterText(field('Название события'), 'Черновик');
          await t.enterText(field('Название события'), '');
          await t.pumpAndSettle();
          expect(find.text('Отложить'), findsNothing);
          await t.sendKeyEvent(LogicalKeyboardKey.escape);
          await t.pumpAndSettle();
          expect(book.pendingEvents, isEmpty);
          expect(t.takeException(), isNull);
        } finally {
          await t.pumpWidget(const SizedBox());
          await t.pumpAndSettle();
          await t.runAsync(() async {
            await store.close();
            await store.directory.delete(recursive: true);
          });
          WorkspaceStore.runIsolated = run;
          t.view.resetPhysicalSize();
          t.view.resetDevicePixelRatio();
        }
      },
      skip: !Platform.isWindows,
    );
  }
}
