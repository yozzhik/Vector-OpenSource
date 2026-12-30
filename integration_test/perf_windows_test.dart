import 'dart:convert';
import 'dart:io';
import 'dart:math';

import 'package:flutter/foundation.dart';
import 'package:flutter/scheduler.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:integration_test/integration_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:vector/data/workspace_store.dart';
import 'package:vector/domain/attachments.dart';
import 'package:vector/domain/note_links.dart';
import 'package:vector/features/projects/projects.dart';
import 'package:vector/features/tasks/list_tasks.dart';
import 'package:vector/features/tasks/task_inspector.dart';
import 'package:vector/main.dart';

/// Performance stand on a synthetic workspace. The same scenario runs in
/// debug (`flutter test -d windows`, rebuild counts) and in profile
/// (`flutter drive --profile`, timings).
void main() {
  IntegrationTestWidgetsFlutterBinding.ensureInitialized();
  const reps = int.fromEnvironment('VECTOR_PERF_REPS', defaultValue: 30);
  const warm = int.fromEnvironment('VECTOR_PERF_WARM', defaultValue: 5);
  const out = String.fromEnvironment('VECTOR_PERF_OUT');
  const label = String.fromEnvironment('VECTOR_PERF_LABEL', defaultValue: '');

  testWidgets('synthetic workspace: notes, inspector, board', (tester) async {
    final directory = await Directory.systemTemp.createTemp('vector-perf-');
    final store = await WorkspaceStore.open(directory);
    final data = store.document.data;
    final project = createProject(
      title: 'Стенд',
      color: '#9dccb8',
      stages: false,
    )..['id'] = 'p';
    project['notes'] = <Map<String, dynamic>>[
      for (var i = 0; i < 100; i++)
        {
          'id': 'n$i',
          'title': 'Заметка $i',
          'body':
              '# Заметка $i\n${'Текст заметки с [[Заметка ${(i + 1) % 100}]] и описанием. ' * 12}',
          'updated': i,
          'created': i,
          'pinned': false,
          'folderId': null,
          'labOrder': (i + 1) * 1000,
        },
    ];
    final random = Random(7);
    final attachments = <Map<String, dynamic>>[];
    for (var i = 0; i < 4; i++) {
      attachments.add(
        makeAttachment(
          id: 'a$i',
          name: 'Файл $i.bin',
          bytes: Uint8List.fromList(
            List<int>.generate(300 * 1024, (_) => random.nextInt(256)),
          ),
          folder: null,
          order: (i + 1) * 1000,
        ),
      );
    }
    project['attachments'] = attachments;
    data['projects'].add(project);
    for (var i = 0; i < 1000; i++) {
      data['tasks'].add(
        createListTask(
          store.document,
          'project',
          'Дело $i',
          DateTime.now(),
          project: project,
        )..addAll({
          'id': 't$i',
          'order': (i + 1) * 1000,
          'status': i % 10 == 9 ? 'done' : (i % 5 == 4 ? 'doing' : 'todo'),
          'note': i % 3 == 0 ? 'Пояснение к делу $i' : '',
        }),
      );
    }
    final documentBytes = utf8.encode(store.document.encode()).length;
    tester.view.devicePixelRatio = 1;
    tester.view.physicalSize = const Size(1440, 900);
    tester.testTextInput.register();

    Future<void> settle() async {
      await tester.pumpAndSettle();
      await store.save();
      await tester.pumpAndSettle();
    }

    Future<void> tap(Finder f) async {
      await tester.tap(f);
      await settle();
    }

    Future<void> wait(int milliseconds) async {
      await Future<void>.delayed(Duration(milliseconds: milliseconds));
      await tester.pumpAndSettle();
    }

    Future<void> search(String q) async {
      // Key simulation is unavailable outside debug mode: use the button.
      final button = find.byTooltip('Поиск и переход (Ctrl+K)');
      if (button.evaluate().isEmpty) {
        Focus.of(tester.element(find.byType(Scaffold).first)).requestFocus();
        await tester.pump();
      }
      for (var attempt = 0; attempt < 3; attempt++) {
        if (button.evaluate().isNotEmpty) {
          await tester.tap(button);
        } else {
          await tester.sendKeyDownEvent(LogicalKeyboardKey.controlLeft);
          await tester.sendKeyEvent(LogicalKeyboardKey.keyK);
          await tester.sendKeyUpEvent(LogicalKeyboardKey.controlLeft);
        }
        await tester.pumpAndSettle();
        if (find.byType(Dialog).evaluate().isNotEmpty) break;
        await wait(250);
      }
      await tester.enterText(
        find
            .descendant(
              of: find.byType(Dialog),
              matching: find.byType(TextField),
            )
            .first,
        q,
      );
      await tester.pumpAndSettle();
      await tester.testTextInput.receiveAction(TextInputAction.done);
      await tester.pumpAndSettle();
    }

    // Shell rebuilds: the MyApp element and the sidebar stream builder.
    var dirty = 0;
    var shell = 0;
    var sidebar = 0;
    var counting = false;
    final rebuilt = <String, List<int>>{};
    if (kDebugMode) {
      debugOnRebuildDirtyWidget = (element, _) {
        if (!counting) return;
        dirty++;
        if (element.widget is MyApp) shell++;
        if (element.widget is StreamBuilder<void>) sidebar++;
      };
      addTearDown(() => debugOnRebuildDirtyWidget = null);
    }

    final frames = <FrameTiming>[];
    void onTimings(List<FrameTiming> timings) {
      if (counting) frames.addAll(timings);
    }

    final samples = <String, List<double>>{};
    Future<void> measure(
      String name,
      Future<void> Function(int i) action, {
      bool frame = true,
      Future<void> Function(int i)? after,
    }) async {
      final wall = samples['$name.wall'] = [];
      final span = samples['$name.frame'] = [];
      final counts = rebuilt[name] = [0, 0, 0];
      for (var i = 0; i < reps + warm; i++) {
        dirty = shell = sidebar = 0;
        frames.clear();
        final stopwatch = Stopwatch()..start();
        counting = true;
        await action(i);
        if (frame) await tester.pump();
        counting = false;
        stopwatch.stop();
        if (after != null) {
          // The autosave frame and the frames of the wait count as well.
          final framesBefore = frames.length;
          final more = <FrameTiming>[];
          void late(List<FrameTiming> timings) => more.addAll(timings);
          tester.binding.addTimingsCallback(late);
          await after(i);
          tester.binding.removeTimingsCallback(late);
          frames.addAll(more);
          if (i >= warm && frames.length > framesBefore) {
            (samples['$name.autosave'] ??= []).add(
              more.fold(0.0, (sum, f) => sum + f.totalSpan.inMicroseconds) /
                  1000,
            );
          }
        }
        if (i >= warm) {
          wall.add(stopwatch.elapsedMicroseconds / 1000);
          span.add(
            frames.fold(0.0, (sum, f) => sum + f.totalSpan.inMicroseconds) /
                1000,
          );
          counts[0] += dirty;
          counts[1] += shell;
          counts[2] += sidebar;
        }
      }
    }

    final report = <String, Object?>{
      'label': label,
      'mode': kReleaseMode ? 'release' : (kProfileMode ? 'profile' : 'debug'),
      'reps': reps,
      'tasks': 1000,
      'notes': 100,
      'attachments': attachments.length,
      'documentBytes': documentBytes,
      'platform': Platform.operatingSystemVersion,
    };
    try {
      final rssBefore = ProcessInfo.currentRss;
      tester.binding.addTimingsCallback(onTimings);
      await tester.pumpWidget(
        MyApp(store: store, enableAutomaticUpdates: false),
      );
      await settle();
      await wait(300);

      // 1. Switching notes in the list of the opened note.
      await search('Заметка 0');
      final listHasTitles = find.text('Заметка 1').evaluate().isNotEmpty;
      await measure('note', (i) async {
        final next = 'Заметка ${(i % 8) + 1}';
        if (listHasTitles) {
          await tap(find.text(next).first);
        } else {
          await search(next);
        }
      }, frame: false);
      await search('Заметка 0');

      // 2. Typing in the inspector of a task.
      await search('Дело 0');
      final inspector = find.byType(TaskInspector);
      expect(inspector, findsOneWidget);
      final title = find
          .descendant(of: inspector, matching: find.byType(TextFormField))
          .first;
      await measure(
        'inspector',
        (i) => tester.enterText(title, 'Дело 0 правка $i'),
        // Let the autosave of the draft run as it does for a user.
        after: (_) => Future<void>.delayed(const Duration(milliseconds: 320)),
      );
      await settle();

      // 3. Status of the top card on the board: todo → doing → todo.
      await tap(find.byTooltip('Доска'));
      Finder cardsOf(String status) => find.descendant(
        of: find.byKey(ValueKey('column-$status')),
        matching: find.byWidgetPredicate(
          (w) =>
              w.key is ValueKey<String> &&
              (w.key as ValueKey<String>).value.startsWith('card-'),
        ),
      );
      var forward = true;
      await measure('board', (i) async {
        final card = cardsOf(forward ? 'todo' : 'doing').first;
        final to =
            tester.getTopLeft(
              find.byKey(ValueKey(forward ? 'column-doing' : 'column-todo')),
            ) +
            const Offset(20, 14);
        await tester.drag(card, to - tester.getCenter(card));
        forward = !forward;
      });
      await settle();

      // 4. The write itself, the same path as every autosave: the synchronous
      // part runs on the UI thread, the rest in the isolate.
      final writes = samples['write.wall'] = [];
      final syncs = samples['write.ui'] = [];
      for (var i = 0; i < reps + warm; i++) {
        data['tasks'][0]['title'] = 'Дело 0 замер $i';
        final sync = Stopwatch()..start();
        final saving = store.save();
        sync.stop();
        final stopwatch = Stopwatch()..start();
        await saving;
        stopwatch.stop();
        if (i >= warm) {
          writes.add(stopwatch.elapsedMicroseconds / 1000);
          syncs.add(sync.elapsedMicroseconds / 1000);
        }
      }

      // 5. Pure work behind a page and behind a save: the link index of a
      // project with all tasks, and the full document encode.
      for (final entry in {
        'index.wall': () =>
            NoteLinks([project], tasks: (data['tasks'] as List).cast()),
        'encode.wall': store.document.encode,
      }.entries) {
        final list = samples[entry.key] = [];
        for (var i = 0; i < reps + warm; i++) {
          final stopwatch = Stopwatch()..start();
          entry.value();
          stopwatch.stop();
          if (i >= warm) list.add(stopwatch.elapsedMicroseconds / 1000);
        }
      }

      report['rssBefore'] = rssBefore;
      report['rssAfter'] = ProcessInfo.currentRss;
      report['rssPeak'] = ProcessInfo.maxRss;
    } finally {
      counting = false;
      tester.binding.removeTimingsCallback(onTimings);
      await tester.pumpWidget(const SizedBox());
      await store.close();
      await directory.delete(recursive: true);
    }

    Map<String, Object?> stats(List<double> values) {
      final sorted = [...values]..sort();
      double at(double q) =>
          sorted[min(sorted.length - 1, (sorted.length * q).floor())];
      return {
        'n': sorted.length,
        'median': sorted[sorted.length ~/ 2],
        'p95': at(0.95),
        'min': sorted.first,
        'max': sorted.last,
      };
    }

    final summary = <String, Object?>{
      for (final e in samples.entries) e.key: stats(e.value),
      if (kDebugMode) 'rebuiltPerAction': rebuilt,
    };
    final json = jsonEncode({...report, 'samples': summary});
    // ignore: avoid_print
    print('PERF $json');
    if (out.isNotEmpty) await File(out).writeAsString(json);
  });
}
