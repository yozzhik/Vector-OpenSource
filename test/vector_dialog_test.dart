import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:vector/core/updates/updates.dart' show vectorSaveBeforeUpdate;
import 'package:vector/data/vector_document.dart';
import 'package:vector/data/workspace_store.dart';
import 'package:vector/main.dart';
import 'package:vector/shared/vector_dialog.dart';
import 'package:vector/shared/vector_palette.dart';

class _Store extends Fake implements WorkspaceStore {
  @override
  final document = VectorDocument.decode('{"projects":[],"tasks":[]}');
  @override
  final JsonObject localTabs = {};
  @override
  Stream<void> get changes => const Stream.empty();
  @override
  Future<void> saveTabs() async {}
  bool failSave = false;
  @override
  Future<void> save() async {
    if (failSave) throw StateError('Ошибка диска');
  }
}

void main() {
  final dialog = find.byType(VectorDialog);
  final title = find.descendant(
    of: find.byType(DialogTitleField),
    matching: find.byType(EditableText),
  );
  Future<_Store> mount(WidgetTester t, {String page = 'overview'}) async {
    final store = _Store();
    if (page == 'focus') {
      store.document.data['focus'] = [
        <String, dynamic>{
          'id': 'priority',
          'title': 'Проверить выпуск',
          'links': [],
        },
      ];
    }
    store.localTabs[store.document.data['activeWs']] = {
      'active': 0,
      'tabs': [
        {
          'position': 0,
          'history': [
            {'page': page},
          ],
        },
      ],
    };
    t.view.devicePixelRatio = 1;
    t.view.physicalSize = const Size(800, 650);
    t.platformDispatcher.accessibilityFeaturesTestValue =
        const FakeAccessibilityFeatures(disableAnimations: true);
    vectorSaveBeforeUpdate = store.save;
    addTearDown(() {
      vectorSaveBeforeUpdate = null;
      t.view.resetDevicePixelRatio();
      t.view.resetPhysicalSize();
      t.platformDispatcher.clearAccessibilityFeaturesTestValue();
    });
    await t.pumpWidget(MyApp(store: store, enableAutomaticUpdates: false));
    await t.pumpAndSettle();
    return store;
  }

  testWidgets(
    'task dialog respects reduced motion, draft, resize, Esc and submit once',
    (t) async {
      final store = await mount(t);
      final tasks = store.document.data['tasks'] as List;
      Future<void> open() async {
        await t.sendKeyEvent(LogicalKeyboardKey.keyN, character: 'т');
        await t.pump();
        expect(
          ModalRoute.of(t.element(dialog))!.transitionDuration,
          Duration.zero,
        );
        await t.pumpAndSettle();
        expect(t.widget<EditableText>(title).focusNode.hasFocus, isTrue);
      }

      await open();
      final create = find.widgetWithText(TextButton, 'Создать задачу');
      expect(t.widget<TextButton>(create).onPressed, isNull);
      final long = 'Проверить длинное название задачи ' * 4;
      await t.enterText(title, long);
      await t.pumpAndSettle();
      t.view.physicalSize = const Size(1440, 900);
      await t.pumpAndSettle();
      expect(t.widget<EditableText>(title).controller.text, long);
      expect(t.widget<TextButton>(create).onPressed, isNotNull);
      await t.sendKeyEvent(LogicalKeyboardKey.escape);
      await t.pumpAndSettle();
      expect(dialog, findsNothing);
      expect(tasks, isEmpty);
      await open();
      await t.enterText(title, 'Проверить звук');
      await t.pumpAndSettle();
      await t.testTextInput.receiveAction(TextInputAction.done);
      await t.pumpAndSettle();
      expect(dialog, findsNothing);
      expect(tasks.single['title'], 'Проверить звук');
      await t.pumpWidget(const SizedBox());
    },
  );

  testWidgets(
    'Russian date picker returns to the same event draft without committing',
    (t) async {
      final store = await mount(t, page: 'events');
      await t.tap(find.text('Событие').first);
      await t.pumpAndSettle();
      await t.enterText(title, 'Вечерняя запись');
      await t.pumpAndSettle();
      final dateText = find.descendant(
        of: dialog,
        matching: find.byKey(const ValueKey('event-start')),
      );
      expect(dateText, findsOneWidget);
      await t.tap(dateText);
      await t.pumpAndSettle();
      expect(find.text('Выберите дату'), findsOneWidget);
      await t.sendKeyEvent(LogicalKeyboardKey.escape);
      await t.pumpAndSettle();
      expect(t.widget<EditableText>(title).controller.text, 'Вечерняя запись');
      await t.tap(
        find.descendant(of: dialog, matching: find.byTooltip('Закрыть')),
      );
      await t.pumpAndSettle();
      expect(store.document.data['events'], isEmpty);
      expect(dialog, findsNothing);
      await t.pumpWidget(const SizedBox());
    },
  );

  testWidgets(
    'destructive confirmation starts on Cancel and a keyboard action is safe',
    (t) async {
      await t.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: Builder(
              builder: (context) => TextButton(
                onPressed: () => showVectorDialog<bool>(
                  context: context,
                  builder: (_) => VectorDialog(
                    title: const Text('Удалить проект?'),
                    content: const Text('Проект и его содержимое'),
                    confirmLabel: 'Удалить',
                    destructive: true,
                    onConfirm: () => fail('unexpected delete'),
                  ),
                ),
                child: const Text('Открыть'),
              ),
            ),
          ),
        ),
      );
      await t.tap(find.text('Открыть'));
      await t.pumpAndSettle();
      expect(Focus.of(t.element(find.text('Отмена'))).hasFocus, isTrue);
      await t.sendKeyEvent(LogicalKeyboardKey.enter);
      await t.pumpAndSettle();
      expect(dialog, findsNothing);
    },
  );
  testWidgets('priority notification allows undo at narrow width', (t) async {
    final store = await mount(t, page: 'focus');
    final items = store.document.data['focus'] as List;
    final original = items.single;
    await t.tap(find.byTooltip('Удалить приоритет'));
    await t.pumpAndSettle();
    expect(items, isEmpty);
    expect(find.text('Приоритет удалён'), findsOneWidget);
    await t.tap(find.text('Отменить'));
    await t.pumpAndSettle();
    expect(items.single, same(original));
    expect(find.byType(SnackBar), findsNothing);
    await t.pumpWidget(const SizedBox());
  });

  testWidgets('save error rolls back a project and remains dismissible', (
    t,
  ) async {
    final store = await mount(t, page: 'projects');
    store.failSave = true;
    await t.tap(find.text('Новый проект').first);
    await t.pumpAndSettle();
    await t.enterText(title, 'Обложка');
    await t.pumpAndSettle();
    await t.testTextInput.receiveAction(TextInputAction.done);
    await t.pumpAndSettle();
    expect(store.document.data['projects'], isEmpty);
    expect(find.textContaining('Не удалось сохранить проект'), findsOneWidget);
    await t.tap(
      find.descendant(
        of: find.byType(SnackBar),
        matching: find.byType(IconButton),
      ),
    );
    await t.pumpAndSettle();
    expect(find.byType(SnackBar), findsNothing);
    await t.pumpWidget(const SizedBox());
  });

  test(
    'primary and destructive actions have distinct focus and readable text',
    () {
      for (final danger in [false, true]) {
        final style = vectorActionStyle(primary: true, destructive: danger);
        final bg = style.backgroundColor!.resolve({})!;
        final fg = style.foregroundColor!.resolve({})!;
        expect(
          bg,
          VectorTheme.dark.color(
            danger ? VectorColor.danger : VectorColor.accent,
          ),
        );
        expect(
          (bg.computeLuminance() + .05) / (fg.computeLuminance() + .05),
          greaterThan(4.5),
        );
        expect(
          style.side!.resolve({WidgetState.focused})!.width,
          greaterThan(0),
        );
        expect(style.overlayColor!.resolve({WidgetState.hovered}), isNotNull);
      }
    },
  );
}
