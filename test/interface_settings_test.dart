import 'dart:io';
import 'dart:math' as math;

import 'package:flutter/gestures.dart' show PointerDeviceKind;
import 'package:flutter/services.dart';
import 'package:vector/shared/vector_tab.dart';
import 'package:vector/features/projects/project_quick_field.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:vector/app/app_page.dart';
import 'package:vector/app/working_tabs.dart';
import 'package:vector/data/vector_document.dart';
import 'package:vector/data/workspace_store.dart';
import 'package:vector/features/projects/projects.dart' show createProject;
import 'package:vector/main.dart';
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
  @override
  Future<void> save() async {}
  bool fail = false;
  @override
  Future<void> saveAppearance(JsonObject value) async {
    if (fail) throw const FileSystemException('PRIVATE');
    (localTabs[document.data['activeWs']] ??=
            <String, dynamic>{})['appearance'] =
        value;
  }
}

Finder control(String name) => find.byKey(ValueKey('appearance-$name'));

Future<void> choose(WidgetTester t, String id) async {
  final target = control(id);
  await t.ensureVisible(target);
  await t.pumpAndSettle();
  await t.tap(target);
  await t.pumpAndSettle();
}

void main() {
  test(
    'Tab text remains legible across all themes and temperature presets',
    () {
      var minimum = double.infinity;
      for (final theme in VectorTheme.values) {
        for (final warm in [true, false]) {
          for (final contrast in [false, true]) {
            final c = VectorAppearance(
              theme: theme,
              warm: warm,
              contrast: contrast,
            ).color;
            for (final (ink, paper) in [
              (c(VectorColor.accent), c(VectorColor.bg1)),
              (c(VectorColor.text2), c(VectorColor.bg2)),
              (c(VectorColor.text2), c(VectorColor.bg1)),
            ]) {
              final a = ink.computeLuminance(), b = paper.computeLuminance();
              final ratio = (math.max(a, b) + .05) / (math.min(a, b) + .05);
              minimum = math.min(minimum, ratio);
              expect(
                ratio,
                greaterThanOrEqualTo(4.5),
                reason: '$theme warm=$warm contrast=$contrast',
              );
            }
          }
        }
      }
      debugPrint('Tab label minimum contrast ${minimum.toStringAsFixed(2)}:1');
    },
  );
  for (final (width, scale) in [(800, 150), (1440, 100), (1919, 100)]) {
    testWidgets(
      'Stage tabs join the sheet without a toolbar gap $width at $scale%',
      (t) async {
        t.view.devicePixelRatio = 1;
        t.view.physicalSize = Size(width.toDouble(), 840);
        addTearDown(t.view.resetPhysicalSize);
        addTearDown(t.view.resetDevicePixelRatio);
        final s = _Store(), data = s.document.data;
        final p = createProject(
          title: 'Студия',
          color: '#9dccb8',
          stages: true,
        );
        final id = p['stages'].first['id'];
        p['stages'].first['title'] = 'Дизайн';
        p['groups'] = [
          for (final entry in ['Direction', 'Interface'])
            <String, dynamic>{'id': entry, 'title': entry, 'stageId': id},
        ];
        data['projects'].add(p);
        s.localTabs[data['activeWs']] = <String, dynamic>{
          ...(WorkingTabs()..visit(stageRoute(p['id'], id))).encode(),
          'appearance': {'scale': scale},
        };
        await t.pumpWidget(MyApp(store: s, enableAutomaticUpdates: false));
        await t.pumpAndSettle();
        final first = find.byKey(const ValueKey('project-group-null'));
        final next = find.byKey(const ValueKey('project-group-Direction'));
        final input = find.byType(ProjectQuickField);
        final rect = t.getRect(next);
        expect(t.getBottomLeft(first).dy, closeTo(t.getTopLeft(input).dy, .01));
        expect(
          t.getTopLeft(first).dx,
          closeTo(
            t.getTopLeft(find.byKey(const ValueKey('project-groups-bar'))).dx,
            .01,
          ),
        );
        expect(
          rect.left - t.getRect(first).right,
          closeTo(VectorTab.gap * scale / 100, .01),
        );
        final mouse = await t.createGesture(kind: PointerDeviceKind.mouse);
        await mouse.addPointer(location: Offset.zero);
        await mouse.moveTo(rect.center);
        await t.pumpAndSettle();
        expect(t.getRect(next), rect);
        await mouse.down(rect.center);
        await t.pump(const Duration(milliseconds: 110));
        expect(t.getRect(next), rect);
        await mouse.up();
        await t.pump(const Duration(milliseconds: 400));
        await t.pumpAndSettle();
        expect(t.widget<VectorTab>(next).selected, isTrue);
        expect(t.getBottomLeft(next).dy, closeTo(t.getTopLeft(input).dy, .01));
        expect(find.text('Добавить задачу в «Direction»'), findsOneWidget);
        await mouse.removePointer();
        await t.enterText(
          find.descendant(of: input, matching: find.byType(TextField)).first,
          'Правка',
        );
        await t.testTextInput.receiveAction(TextInputAction.done);
        await t.pumpAndSettle();
        expect(data['tasks'].single['groupId'], 'Direction');
        expect(data['tasks'].single['stageId'], id);
        expect(t.takeException(), isNull);
      },
    );
  }
  testWidgets(
    'Group picker reveals a selected group outside the current viewport',
    (t) async {
      t.view.devicePixelRatio = 1;
      t.view.physicalSize = const Size(800, 820);
      addTearDown(t.view.resetPhysicalSize);
      addTearDown(t.view.resetDevicePixelRatio);
      final s = _Store(), data = s.document.data;
      final p = createProject(title: 'Студия', color: '#9dccb8', stages: true);
      final id = p['stages'].first['id'];
      p['groups'] = [
        for (var i = 0; i < 22; i++)
          <String, dynamic>{'id': 'g$i', 'title': 'Монтаж $i', 'stageId': id},
      ];
      data['projects'].add(p);
      s.localTabs[data['activeWs']] = <String, dynamic>{
        ...(WorkingTabs()..visit(stageRoute(p['id'], id))).encode(),
        'appearance': {'scale': 150},
      };
      await t.pumpWidget(MyApp(store: s, enableAutomaticUpdates: false));
      await t.pumpAndSettle();
      final tab = find.byKey(const ValueKey('project-group-g9'));
      expect(tab.hitTestable(), findsNothing);
      await t.tap(find.byKey(const ValueKey('all-project-groups')));
      await t.pumpAndSettle();
      final choice = find.widgetWithText(
        CheckedPopupMenuItem<int>,
        'Монтаж 9   0',
      );
      await Scrollable.ensureVisible(t.element(choice), alignment: .5);
      await t.pumpAndSettle();
      await t.tap(choice);
      await t.pumpAndSettle();
      expect(t.widget<VectorTab>(tab).selected, isTrue);
      expect(tab.hitTestable(), findsOneWidget);
      expect(find.text('Добавить задачу в «Монтаж 9»'), findsOneWidget);
    },
  );

  test(
    'Only known settings are decoded. Defaults keep the original widths',
    () {
      for (final raw in [
        null,
        1,
        {},
        {
          'theme': [],
          'contrast': 'true',
          'groups': 'unknown',
          'noteWidth': false,
          'width': 22,
        },
      ]) {
        expect(VectorAppearance.decode(raw), const VectorAppearance());
      }
      expect(const VectorAppearance().listWidth(1192), 1192);
      expect(const VectorAppearance().editorWidth, double.infinity);
    },
  );

  test('Readable text and badges on all four themes, with both temperatures and contrasts', () {
    double ratio(Color a, Color b) {
      final l = a.computeLuminance(), r = b.computeLuminance();
      return (math.max(l, r) + .05) / (math.min(l, r) + .05);
    }

    final misses = <String>[];
    for (final theme in VectorTheme.values) {
      for (final warm in [false, true]) {
        for (final high in [false, true]) {
          final look = VectorAppearance(
            theme: theme,
            warm: warm,
            contrast: high,
          );
          final c = look.color;
          void check(VectorColor role, Color surface) {
            final value = ratio(c(role), surface);
            if (value < 4.5) {
              misses.add(
                '$theme warm=$warm high=$high $role ${value.toStringAsFixed(2)} on $surface',
              );
            }
          }

          for (final surface in [
            c(VectorColor.bg0),
            c(VectorColor.bg1),
            c(VectorColor.bg2),
            look.sidebar,
            Color.alphaBlend(c(VectorColor.cardBg), c(VectorColor.bg1)),
          ]) {
            for (final text in [
              VectorColor.text1,
              VectorColor.text2,
              VectorColor.text3,
              VectorColor.text4,
            ]) {
              check(text, surface);
            }
            check(
              VectorColor.accent,
              Color.alphaBlend(c(VectorColor.accentSoft), surface),
            );
            check(
              VectorColor.danger,
              Color.alphaBlend(c(VectorColor.dangerSoft), surface),
            );
          }
          check(VectorColor.onAccent, c(VectorColor.accent));
          check(VectorColor.onAccent, c(VectorColor.danger));
        }
      }
    }
    expect(misses, isEmpty);
  });

  test(
    'Disk round trip, workspace isolation, reset and navigation during save',
    () async {
      final dir = await Directory.systemTemp.createTemp('vector-appearance-');
      addTearDown(() => dir.delete(recursive: true));
      var store = await WorkspaceStore.open(dir);
      final id = store.document.data['activeWs'] as String;
      const look = VectorAppearance(
        theme: VectorTheme.light,
        contrast: true,
        compact: true,
        warm: false,
        tintedGroups: true,
        width: ContentWidth.full,
        noteWidth: ContentWidth.compact,
      );
      try {
        store.document.data['tasks'].add(<String, dynamic>{
          'id': 'keep',
          'title': 'Черновик',
          'list': 'personal',
          'status': 'todo',
        });
        await store.save();
        final before = store.document.encode();
        await store.saveTaskAppearance({'detailed': true, 'lines': false});
        await store.saveTaskColumnRatio(.61);
        final pending = store.saveAppearance(look.encode());
        store.rememberTabs(id, {'active': 1});
        await Future.wait([pending, store.saveTabs()]);
        expect(store.document.encode(), before);
        await store.selectSpace('second', createName: 'Второе');
        expect(store.appearanceData, isNull);
        await store.saveAppearance({'theme': 'mid'});
        await store.selectSpace(id);
        await store.close();
        store = await WorkspaceStore.open(dir);
        expect(VectorAppearance.decode(store.appearanceData), look);
        expect(store.localTabs[id]['active'], 1);
        expect(store.localTabs[id]['taskAppearance'], {
          'detailed': true,
          'lines': false,
        });
        expect(store.localTabs[id]['taskColumnRatio'], .61);
        expect(store.document.data['tasks'].single['id'], 'keep');
        await store.saveAppearance({});
        await store.selectSpace('second');
        expect(store.appearanceData, {'theme': 'mid'});
      } finally {
        await store.close();
      }
    },
  );

  for (final dpi in [1.0, 1.25, 1.5]) {
    testWidgets(
      'Real settings entry, keyboard theme, failure and reset at 800 / $dpi',
      (t) async {
        t.view.devicePixelRatio = dpi;
        t.view.physicalSize = const Size(800, 650);
        addTearDown(t.view.resetPhysicalSize);
        addTearDown(t.view.resetDevicePixelRatio);
        final store = _Store();
        final data = store.document.data;
        final before = store.document.encode();
        store.localTabs[data['activeWs']] = <String, dynamic>{
          'taskAppearance': {'lines': true},
        };
        await t.pumpWidget(MyApp(store: store, enableAutomaticUpdates: false));
        await t.pumpAndSettle();
        await t.tap(find.byTooltip('Настройки'));
        await t.pumpAndSettle();
        await t.ensureVisible(control('mid'));
        Focus.of(t.element(find.text('Графит'))).requestFocus();
        await t.pumpAndSettle();
        await t.sendKeyEvent(LogicalKeyboardKey.tab);
        await t.pumpAndSettle();
        await t.sendKeyEvent(LogicalKeyboardKey.enter);
        await t.pumpAndSettle();
        expect(t.element(control('light')).appearance.theme, VectorTheme.light);
        expect(
          Theme.of(t.element(control('light'))).brightness,
          Brightness.light,
        );
        await choose(t, 'neutral');
        await choose(t, 'high');
        await choose(t, 'compact');
        await choose(t, 'tinted');
        await choose(t, 'width-full');
        await choose(t, 'note-compact');
        final saved = store.appearanceData;
        expect(
          VectorAppearance.decode(saved),
          const VectorAppearance(
            theme: VectorTheme.light,
            warm: false,
            contrast: true,
            compact: true,
            tintedGroups: true,
            width: ContentWidth.full,
            noteWidth: ContentWidth.compact,
          ),
        );
        store.fail = true;
        await choose(t, 'aura');
        expect(store.appearanceData, saved);
        expect(
          find.textContaining('Не удалось сохранить оформление'),
          findsOneWidget,
        );
        expect(find.textContaining('PRIVATE'), findsNothing);
        store.fail = false;
        await choose(t, 'reset');
        expect(store.appearanceData, isEmpty);
        expect(store.localTabs[data['activeWs']]['taskAppearance'], {
          'lines': true,
        });
        expect(store.document.encode(), before);
        expect(t.takeException(), isNull);
        await t.pumpWidget(const SizedBox());
      },
    );
  }

  testWidgets(
    'Live tabs keep the draft, group interaction and layout after a settings change',
    (t) async {
      t.view.devicePixelRatio = 1;
      t.view.physicalSize = const Size(1440, 900);
      addTearDown(t.view.resetPhysicalSize);
      addTearDown(t.view.resetDevicePixelRatio);
      final store = _Store(), data = store.document.data;
      for (var i = 1; i <= 2; i++) {
        data['tasks'].add(<String, dynamic>{
          'id': 't$i',
          'title': 'Задача $i',
          'list': 'personal',
          'assignee': 'me',
          'status': 'todo',
        });
      }
      final session = WorkingTabs()
        ..visit((page: AppPage.mine, id: null))
        ..visit((page: AppPage.settings, id: null), background: true);
      store.localTabs[data['activeWs']] = session.encode();
      await t.pumpWidget(MyApp(store: store, enableAutomaticUpdates: false));
      await t.pumpAndSettle();
      final row = find.text('Задача 1');
      double distance() =>
          (t.getTopLeft(row).dy - t.getTopLeft(find.text('Задача 2')).dy).abs();
      expect(distance(), 46);
      await t.enterText(
        find.byWidgetPredicate(
          (w) => w is TextField && w.decoration?.hintText == 'Добавить задачу',
        ),
        'Не отправлять',
      );
      await t.tap(find.text('Настройки').first);
      await t.pumpAndSettle();
      for (final id in ['aura', 'tinted', 'compact', 'width-compact']) {
        await choose(t, id);
      }
      await t.tap(find.text('Задачи').first);
      await t.pumpAndSettle();
      expect(t.element(row).appearance.theme, VectorTheme.aura);
      expect(find.text('Не отправлять'), findsOneWidget);
      expect(distance(), 40);
      final group = find.byKey(const ValueKey('tinted-group-Без срока'));
      expect(t.getSize(group).width, lessThan(820));
      await t.tap(find.byTooltip('Свернуть или развернуть').first);
      await t.pumpAndSettle();
      expect(row, findsNothing);
      expect(data['tasks'].length, 2);
      await t.pumpWidget(const SizedBox());
    },
  );

  testWidgets('Compact note column is applied in the reader and editor', (
    t,
  ) async {
    t.view.devicePixelRatio = 1;
    t.view.physicalSize = const Size(1919, 1021);
    addTearDown(t.view.resetPhysicalSize);
    addTearDown(t.view.resetDevicePixelRatio);
    final store = _Store(), data = store.document.data;
    final p = createProject(title: 'Проверка', color: '#9dccb8', stages: false);
    p['notes'] = [
      <String, dynamic>{
        'id': 'n',
        'title': 'Тест',
        'body': 'Текст заметки',
        'updated': 1,
        'created': 1,
        'pinned': false,
        'folderId': null,
        'labOrder': 1000,
      },
    ];
    data['projects'].add(p);
    store.localTabs[data['activeWs']] = <String, dynamic>{
      ...(WorkingTabs()..visit(noteRoute(p['id'], 'n'))).encode(),
      'appearance': {'noteWidth': 'compact', 'theme': 'mid'},
    };
    await t.pumpWidget(MyApp(store: store, enableAutomaticUpdates: false));
    await t.pumpAndSettle();
    final col = find.byKey(const ValueKey('note-text-column'));
    expect(t.getSize(col).width, 680);
    await t.tap(find.text('Редактировать'));
    await t.pumpAndSettle();
    expect(t.getSize(col).width, 680);
    expect(find.byKey(const ValueKey('note-body-input')), findsOneWidget);
    await t.pumpWidget(const SizedBox());
  });

  testWidgets(
    'Stage group controls retain selection and filter the actual project list',
    (t) async {
      t.view.devicePixelRatio = 1;
      t.view.physicalSize = const Size(1440, 900);
      addTearDown(t.view.resetPhysicalSize);
      addTearDown(t.view.resetDevicePixelRatio);
      final store = _Store(), data = store.document.data;
      final p = createProject(title: 'Проект', color: '#9dccb8', stages: true);
      final stage = p['stages'].first['id'];
      p['groups'] = [
        <String, dynamic>{'id': 'g', 'title': 'Монтаж', 'stageId': stage},
      ];
      data['projects'].add(p);
      for (final i in [1, 2]) {
        data['tasks'].add(<String, dynamic>{
          'id': 't$i',
          'title': 'Строка $i',
          'projectId': p['id'],
          'stageId': stage,
          if (i == 2) 'groupId': 'g',
          'status': 'todo',
          'assignee': 'me',
        });
      }
      store.localTabs[data['activeWs']] = <String, dynamic>{
        ...(WorkingTabs()..visit(stageRoute(p['id'], stage))).encode(),
        'appearance': {'theme': 'light', 'compact': true, 'groups': 'tinted'},
      };
      final before = store.document.encode();
      await t.pumpWidget(MyApp(store: store, enableAutomaticUpdates: false));
      await t.pumpAndSettle();
      final group = find.byKey(const ValueKey('project-group-g'));
      expect(t.getSize(group).height, 30);
      await t.tap(group);
      await t.pump(const Duration(milliseconds: 400));
      await t.pumpAndSettle();
      expect(find.text('Строка 1'), findsNothing);
      expect(find.text('Строка 2'), findsWidgets);
      expect(store.document.encode(), before);
      await t.pumpWidget(const SizedBox());
    },
  );

  testWidgets(
    'System contrast takes precedence and enlarged settings stay reachable',
    (t) async {
      t.view.devicePixelRatio = 1.5;
      t.view.physicalSize = const Size(800, 650);
      t.platformDispatcher.textScaleFactorTestValue = 1.5;
      t.platformDispatcher.accessibilityFeaturesTestValue =
          const FakeAccessibilityFeatures(
            highContrast: true,
            disableAnimations: true,
          );
      addTearDown(t.view.resetPhysicalSize);
      addTearDown(t.view.resetDevicePixelRatio);
      addTearDown(t.platformDispatcher.clearTextScaleFactorTestValue);
      addTearDown(t.platformDispatcher.clearAccessibilityFeaturesTestValue);
      final store = _Store();
      store.localTabs[store.document.data['activeWs']] =
          (WorkingTabs()..visit((page: AppPage.settings, id: null))).encode();
      await t.pumpWidget(MyApp(store: store, enableAutomaticUpdates: false));
      await t.pumpAndSettle();
      expect(control('high'), findsNothing);
      expect(t.element(control('light')).appearance.contrast, isTrue);
      await choose(t, 'light');
      await choose(t, 'width-full');
      expect(store.appearanceData, {'theme': 'light', 'width': 'full'});

      await t.pumpWidget(const SizedBox());
    },
  );
}
