import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:vector/data/vector_document.dart';
import 'package:vector/data/workspace_store.dart';
import 'package:vector/domain/daily_tasks.dart';
import 'package:vector/features/tasks/task_due_picker.dart';
import 'package:vector/features/tasks/task_list_page.dart';
import 'package:vector/shared/vector_palette.dart';
import 'package:vector/shared/workspace_ui.dart';

class _DailyStore extends Fake implements WorkspaceStore {
  @override
  final document = VectorDocument.decode('{"projects":[],"tasks":[]}');
}

void main() {
  test(
    'Seven local dates share the assignee scope, not the current shortcut',
    () {
      final view = DailyTasks(
        [
          for (final (due, status, user) in [
            ('2026-12-30', 'todo', 'me'),
            ('2026-12-31', 'doing', 'me'),
            ('2027-01-01', 'todo', 'me'),
            ('2027-01-01', 'done', 'me'),
            ('2027-01-01', 'todo', 'other'),
            ('2027-01-06', 'todo', 'me'),
            ('2027-01-07', 'todo', 'me'),
          ])
            <String, dynamic>{'due': due, 'status': status, 'assignee': user},
        ],
        now: DateTime(2026, 12, 31, 23, 59),
        hideDone: true,
        byPriority: true,
        filter: DailyFilter.late,
        member: 'me',
      );
      expect(view.groups.keys, [DailyGroup.normal]);
      expect(view.upcoming.keys.first, '2026-12-31');
      expect(view.upcoming.keys.last, '2027-01-06');
      expect(view.upcoming.values, [1, 1, 0, 0, 0, 0, 1]);
    },
  );
  for (final theme in VectorTheme.values) {
    testWidgets('Daily filters reflow with a live draft in ${theme.name}', (
      t,
    ) async {
      t.view.devicePixelRatio = 1;
      addTearDown(t.view.resetPhysicalSize);
      addTearDown(t.view.resetDevicePixelRatio);
      t.platformDispatcher.accessibilityFeaturesTestValue =
          const FakeAccessibilityFeatures(disableAnimations: true);
      addTearDown(t.platformDispatcher.clearAccessibilityFeaturesTestValue);
      final store = _DailyStore();
      store.document.data['tasks'] = [
        <String, dynamic>{
          'id': '1',
          'title': 'Макет',
          'list': 'personal',
          'priority': 'high',
          'due': taskDay(DateTime.now()),
          'status': 'todo',
        },
        <String, dynamic>{
          'id': '2',
          'title': 'Курьер',
          'list': 'personal',
          'status': 'todo',
        },
      ];
      final saved = store.document.encode();
      final page = TaskListPage(
        store: store,
        list: 'personal',
        revision: 0,
        onOpen: (_) {},
        onRowChange: () {},
      );
      Future<void> size(double width, {bool constrained = false}) async {
        t.view.physicalSize = Size(width, 760);
        await t.pumpWidget(
          AppearanceScope(
            value: VectorAppearance(
              theme: theme,
              contrast: true,
              width: constrained ? ContentWidth.compact : ContentWidth.standard,
            ),
            child: MaterialApp(home: Scaffold(body: page)),
          ),
        );
        await t.pumpAndSettle();
        expect(t.takeException(), isNull);
      }

      final summary = find.byKey(const ValueKey('daily-summary'));
      final important = find.byKey(const ValueKey('daily-filter-important'));
      await size(1440);
      expect(summary, findsOneWidget);
      expect(
        t.getTopLeft(summary).dx,
        greaterThan(t.getTopRight(find.byType(TextField)).dx),
      );
      expect(find.text('Сроки на 7 дней'), findsOneWidget);
      expect(t.element(important).feedbackDuration, Duration.zero);
      await t.enterText(find.byType(TextField), 'Проверить шрифт');
      await t.tap(important);
      await t.pumpAndSettle();
      expect(find.text('Курьер'), findsNothing);
      await size(800);
      expect(summary, findsNothing);
      expect(important.hitTestable(), findsOneWidget);
      expect(find.text('Проверить шрифт'), findsOneWidget);
      expect(find.text('Макет'), findsOneWidget);
      await size(1919, constrained: true);
      expect(summary, findsNothing);
      await size(1919);
      expect(summary, findsOneWidget);
      await t.tap(important);
      await t.pumpAndSettle();
      expect(find.text('Курьер'), findsOneWidget);
      expect(find.text('Проверить шрифт'), findsOneWidget);
      expect(store.document.encode(), saved);
      expect(t.takeException(), isNull);
    });
  }
}
