import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:vector/data/workspace_store.dart';
import 'package:vector/main.dart';

const _channel = MethodChannel('vector/caption');

void main() {
  Future<void> shell(
    WidgetTester t,
    Future<void> Function(
      WorkspaceStore store,
      List<Int32List> bounds,
      List<int> commands,
    )
    body, {
    bool fallback = false,
  }) async {
    debugDefaultTargetPlatformOverride = TargetPlatform.windows;
    final bounds = <Int32List>[], commands = <int>[];
    final messenger = t.binding.defaultBinaryMessenger;
    messenger.setMockMethodCallHandler(_channel, (call) async {
      switch (call.method) {
        case 'enable':
          return fallback ? 0 : 138;
        case 'gap':
          bounds.add(call.arguments as Int32List);
        case 'command':
          commands.add(call.arguments as int);
        default:
          fail('Unexpected method $call');
      }
      return null;
    });
    final store = (await t.runAsync(
      () async => WorkspaceStore.open(
        await Directory.systemTemp.createTemp('vector-panel-'),
      ),
    ))!;
    final id = store.document.data['activeWs'];
    store.localTabs[id] = <String, dynamic>{
      'active': 0,
      'tabs': [
        for (final name in [
          'home',
          'mine',
          'events',
          'overview',
          'planning',
          'settings',
          'projects',
          'personal',
        ])
          {
            'position': 0,
            'history': [
              {'page': name},
            ],
          },
      ],
    };
    t.view.devicePixelRatio = 1;
    t.view.physicalSize = const Size(800, 650);
    try {
      await t.pumpWidget(MyApp(store: store, enableAutomaticUpdates: false));
      await t.pumpAndSettle();
      await body(store, bounds, commands);
    } finally {
      await t.pumpWidget(const SizedBox());
      await t.pumpAndSettle();
      messenger.setMockMethodCallHandler(_channel, null);
      debugDefaultTargetPlatformOverride = null;
      t.view.resetPhysicalSize();
      t.view.resetDevicePixelRatio();
      t.platformDispatcher.clearTextScaleFactorTestValue();
      await t.runAsync(() async {
        await store.close();
        await store.directory.delete(recursive: true);
      });
    }
  }

  Future<void> press(
    WidgetTester t,
    LogicalKeyboardKey key, {
    LogicalKeyboardKey? withKey,
  }) async {
    if (withKey != null) await t.sendKeyDownEvent(withKey);
    await t.sendKeyEvent(key);
    if (withKey != null) await t.sendKeyUpEvent(withKey);
    await t.pumpAndSettle();
  }

  final first = find.byTooltip('Вкладка · Дом');
  final last = find.byTooltip('Вкладка · Личные задачи');
  final next = find.byTooltip('Прокрутить вкладки вправо');
  final previous = find.byTooltip('Прокрутить вкладки влево');
  final search = find.byTooltip('Поиск и переход (Ctrl+K)');

  for (final ratio in [1.0, 1.25, 1.5]) {
    testWidgets(
      'Real shell gap excludes tabs, search and controls at $ratio',
      (t) => shell(t, (store, bounds, commands) async {
        await press(
          t,
          LogicalKeyboardKey.digit9,
          withKey: LogicalKeyboardKey.controlLeft,
        );
        for (final size in [
          const Size(1919, 1021),
          const Size(1440, 900),
          const Size(800, 650),
          const Size(480, 600),
        ]) {
          t.view.devicePixelRatio = ratio;
          t.view.physicalSize = size * ratio;
          await t.pumpAndSettle();
          final gap = bounds.last;
          final plus = t.getRect(
            find.byTooltip('Новая рабочая вкладка (Ctrl+T)'),
          );
          expect(gap[0], (size.width * ratio).round());
          expect(gap[1], (96 * ratio).round());
          expect(gap[2], greaterThanOrEqualTo((plus.right * ratio).floor()));
          expect(gap[4] - gap[2], greaterThanOrEqualTo(44 * ratio - 2));
          expect(
            gap[4],
            lessThanOrEqualTo((t.getRect(search).left * ratio).ceil()),
          );
          expect(
            t.getRect(find.byTooltip('Закрыть окно')).right,
            closeTo(size.width, .01),
          );
          expect(
            t.getRect(find.byTooltip('Свернуть')).left,
            closeTo(size.width - 138, .01),
          );
          expect(last.hitTestable(), findsOneWidget);
          if (size.width == 800) expect(previous, findsOneWidget);
          if (size.width == 1919) expect(previous, findsNothing);
          expect(t.takeException(), isNull);
        }
        t.view.physicalSize = const Size(800, 650) * ratio;
        t.platformDispatcher.textScaleFactorTestValue = 1.35;
        await t.pumpAndSettle();
        final gap = bounds.last;
        await t.tap(search);
        await t.pumpAndSettle();
        expect(
          find.text('Мысль, заметка, задача, проект или раздел'),
          findsOneWidget,
        );
        expect(bounds.last, Int32List(6));
        await press(t, LogicalKeyboardKey.escape);
        expect(bounds.last, gap);
        expect(commands, isEmpty);
      }),
    );
  }

  testWidgets(
    'Overflow arrows scroll without switching, keyboard follows focus',
    (t) => shell(t, (store, bounds, commands) async {
      final id = store.document.data['activeWs'];
      expect(first.hitTestable(), findsOneWidget);
      expect(last.hitTestable(), findsNothing);
      final gap = bounds.last;
      await t.tap(next);
      await t.pumpAndSettle();
      expect(first.hitTestable(), findsNothing);
      expect(store.localTabs[id]['active'], 0);
      expect(bounds.last, gap);
      await t.tap(previous);
      await t.pumpAndSettle();
      expect(first.hitTestable(), findsOneWidget);
      for (
        var i = 0;
        i < 8 && !Focus.of(t.element(first)).hasPrimaryFocus;
        i++
      ) {
        await press(t, LogicalKeyboardKey.tab);
      }
      expect(Focus.of(t.element(first)).hasPrimaryFocus, isTrue);
      await press(t, LogicalKeyboardKey.arrowLeft);
      expect(Focus.of(t.element(last)).hasPrimaryFocus, isTrue);
      expect(last.hitTestable(), findsOneWidget);
      expect(store.localTabs[id]['active'], 0);
      await press(t, LogicalKeyboardKey.home);
      expect(first.hitTestable(), findsOneWidget);
      await press(t, LogicalKeyboardKey.end);
      expect(last.hitTestable(), findsOneWidget);
      await press(
        t,
        LogicalKeyboardKey.f10,
        withKey: LogicalKeyboardKey.shiftLeft,
      );
      expect(find.text('Закрепить вкладку'), findsOneWidget);
      expect(bounds.last, Int32List(6));
      await press(t, LogicalKeyboardKey.escape);
      await press(t, LogicalKeyboardKey.enter);
      expect(store.localTabs[id]['active'], 7);
      await press(t, LogicalKeyboardKey.arrowRight);
      expect(Focus.of(t.element(first)).hasPrimaryFocus, isTrue);
      await press(t, LogicalKeyboardKey.contextMenu);
      expect(find.text('Дублировать'), findsOneWidget);
      await press(t, LogicalKeyboardKey.escape);
      await press(
        t,
        LogicalKeyboardKey.keyK,
        withKey: LogicalKeyboardKey.controlLeft,
      );
      expect(find.byType(Dialog), findsOneWidget);
      await press(t, LogicalKeyboardKey.escape);
      await t.tap(find.byTooltip('Рабочие вкладки'));
      await t.pumpAndSettle();
      await t.tap(find.text('Новая вкладка'));
      await t.pumpAndSettle();
      expect(find.text('Открыть в новой вкладке'), findsOneWidget);
      await press(t, LogicalKeyboardKey.escape);
      expect(commands, isEmpty);
      expect(store.localTabs[id]['tabs'], hasLength(8));
    }),
  );

  testWidgets(
    'Adding a task reveals the folded section and survives a save',
    (t) => shell(t, (store, bounds, commands) async {
      Future<void> add(String title) async {
        await t.enterText(find.byType(TextField), title);
        await t.runAsync(() async {
          await t.testTextInput.receiveAction(TextInputAction.done);
          await store.save();
        });
        await t.pumpAndSettle();
      }

      await add('Проверить макет');
      await t.tap(find.byKey(const ValueKey('list-group-Без срока')));
      await t.pumpAndSettle();
      expect(find.text('Проверить макет'), findsNothing);
      await add('Сверить тираж');
      expect(find.text('Проверить макет'), findsOneWidget);
      expect(find.text('Сверить тираж'), findsOneWidget);
      expect(store.document.data['tasks'], hasLength(2));
      expect(commands, isEmpty);
    }),
  );

  testWidgets(
    'Window actions expose names and accept keyboard activation',
    (t) => shell(t, (store, bounds, commands) async {
      final action = find.bySemanticsLabel('Развернуть');
      expect(action, findsOneWidget);
      expect(t.getSemantics(action).flagsCollection.isButton, isTrue);
      final tip = find.byTooltip('Развернуть');
      for (var i = 0; i < 16 && commands.isEmpty; i++) {
        await press(t, LogicalKeyboardKey.tab);
        final focus = FocusManager.instance.primaryFocus?.context;
        if (focus != null &&
            find
                .ancestor(
                  of: find.byElementPredicate((e) => e == focus),
                  matching: tip,
                )
                .evaluate()
                .isNotEmpty) {
          await press(t, LogicalKeyboardKey.enter);
        }
      }
      expect(commands, [9]);
      await t.binding.defaultBinaryMessenger.handlePlatformMessage(
        _channel.name,
        _channel.codec.encodeMethodCall(const MethodCall('state', 256)),
        (_) {},
      );
      await t.pumpAndSettle();
      expect(find.bySemanticsLabel('Восстановить'), findsOneWidget);
      expect(find.byTooltip('Развернуть'), findsNothing);
      await press(t, LogicalKeyboardKey.space);
      expect(commands, [9, 9]);
      await press(
        t,
        LogicalKeyboardKey.tab,
        withKey: LogicalKeyboardKey.shiftLeft,
      );
      await press(t, LogicalKeyboardKey.enter);
      expect(commands, [9, 9, 8]);
    }),
  );

  testWidgets(
    'System frame fallback keeps search without a second set of controls',
    (t) => shell(t, (store, bounds, commands) async {
      expect(find.byTooltip('Закрыть окно'), findsNothing);
      expect(bounds, isEmpty);
      await t.tap(search);
      await t.pumpAndSettle();
      expect(find.byType(Dialog), findsOneWidget);
      await press(t, LogicalKeyboardKey.escape);
      expect(commands, isEmpty);
    }, fallback: true),
  );
}
