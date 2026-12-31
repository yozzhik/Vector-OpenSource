import 'dart:io';
import 'dart:ui' as ui;

import 'package:flutter/gestures.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:integration_test/integration_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:vector/data/workspace_store.dart';
import 'package:vector/features/tasks/list_tasks.dart';
import 'package:vector/features/tasks/task_due_picker.dart';
import 'package:vector/features/tasks/task_inspector.dart';
import 'package:vector/main.dart';

void main() {
  IntegrationTestWidgetsFlutterBinding.ensureInitialized();
  testWidgets('Home menu can bring a task back into the Important filter', (
    tester,
  ) async {
    final dir = await Directory.systemTemp.createTemp('vector-home-');
    final store = await openVectorWorkspace(dir);
    final frame = GlobalKey();
    tester.view.devicePixelRatio = 1;
    tester.view.physicalSize = const Size(1440, 900);
    const output = String.fromEnvironment('VECTOR_HOME_SHOTS');
    Future<void> shot(String name) async {
      if (output.isEmpty) return;
      final boundary =
          frame.currentContext!.findRenderObject()! as RenderRepaintBoundary;
      final image = await boundary.toImage();
      try {
        final bytes = await image.toByteData(format: ui.ImageByteFormat.png);
        await Directory(output).create(recursive: true);
        await File('$output/$name.png')
            .writeAsBytes(bytes!.buffer.asUint8List());
      } finally {
        image.dispose();
      }
    }

    Future<void> tap(Finder item, {bool secondary = false}) async {
      await tester.tap(
        item,
        kind: PointerDeviceKind.mouse,
        buttons: secondary ? kSecondaryMouseButton : kPrimaryMouseButton,
      );
      await tester.pumpAndSettle();
    }

    try {
      final doc = store.document;
      doc.data['members'].add({
        'id': 'art',
        'name': 'Дизайнер',
        'color': '#8fc7f1',
      });
      final now = DateTime.now();
      const title = 'Подготовить макет афиши';
      for (final (label, priority, owner, offset) in [
        (title, 'high', 'me', 0),
        ('Выбрать бумагу для открыток', 'med', 'art', 0),
        ('Забрать пробные оттиски', null, 'me', 1),
        ('Развесить иллюстрации', 'high', 'art', 2),
        ('Собрать стойку для каталога', 'low', null, 4),
        ('Разобрать коробки', null, null, null),
      ]) {
        final task = createListTask(doc, 'home', label, now)
          ..['priority'] = priority
          ..['assignee'] = owner
          ..['due'] = offset == null ? null : taskDay(now, offset: offset);
        doc.data['tasks'].add(task);
      }
      await store.save();
      await tester.pumpWidget(
        RepaintBoundary(
          key: frame,
          child: MyApp(store: store, enableAutomaticUpdates: false),
        ),
      );
      await tester.pumpAndSettle();
      await tap(find.byTooltip('Дом'));
      await shot('home');
      await tap(find.byKey(const ValueKey('daily-filter-important')));
      await tap(find.text(title), secondary: true);
      await shot('menu');
      await tap(find.text('Приоритет…'));
      await shot('choices');
      await tap(find.byKey(const ValueKey('pick-priority-med')));
      await shot('changed');
      expect(find.text(title), findsNothing);
      expect(find.byType(TaskInspector), findsNothing);
      expect(doc.data['tasks'].first['priority'], 'med');
      await tap(find.text('Отменить'));
      expect(find.text(title), findsOneWidget);
      expect(doc.data['tasks'].first['priority'], 'high');
      await shot('restored');
      await tap(find.byKey(const ValueKey('daily-filter-all')));
      final id = doc.data['tasks'].first['id'];
      await tap(find.byKey(ValueKey('inline-due-$id')));
      await tap(find.byKey(const ValueKey('pick-due-tomorrow')));
      await tap(find.text(title), secondary: true);
      await tap(find.text('Исполнитель…'));
      await tap(find.byKey(const ValueKey('pick-owner-art')));
      expect(find.byType(TaskInspector), findsNothing);
      await tester.pumpWidget(const SizedBox());
      await store.close();
      final reopened = await WorkspaceStore.open(dir);
      try {
        final saved = reopened.document.data['tasks'].firstWhere(
          (task) => task['id'] == id,
        );
        expect(saved['priority'], 'high');
        expect(saved['assignee'], 'art');
        expect(saved['due'], taskDay(now, offset: 1));
      } finally {
        await reopened.close();
      }
    } finally {
      await tester.pumpWidget(const SizedBox());
      await store.close();
      await dir.delete(recursive: true);
    }
  });
}
