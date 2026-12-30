import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:vector/app/window_caption.dart';

void main() {
  const channel = MethodChannel('vector/caption');
  for (final size in [const Size(800, 650), const Size(1440, 900)]) {
    testWidgets('Only blank space is caption at $size and 100/125/150%', (
      t,
    ) async {
      debugDefaultTargetPlatformOverride = TargetPlatform.windows;
      final commands = <int>[];
      final messages = <Int32List>[];
      final messenger = t.binding.defaultBinaryMessenger;
      messenger.setMockMethodCallHandler(channel, (call) async {
        if (call.method == 'enable') return 138;
        if (call.method == 'command') {
          commands.add(call.arguments as int);
          return null;
        }
        expect(call.method, 'gap');
        messages.add(call.arguments as Int32List);
        return null;
      });
      addTearDown(() {
        messenger.setMockMethodCallHandler(channel, null);
        t.view.resetDevicePixelRatio();
        t.view.resetPhysicalSize();
        t.binding.platformDispatcher.clearAccessibilityFeaturesTestValue();
        debugDefaultTargetPlatformOverride = null;
      });
      t.binding.platformDispatcher.accessibilityFeaturesTestValue =
          const FakeAccessibilityFeatures(disableAnimations: true);
      t.view.devicePixelRatio = 1;
      t.view.physicalSize = size;
      final navigator = GlobalKey<NavigatorState>();
      Widget app(bool enabled) => MaterialApp(
        key: ValueKey(enabled),
        theme: size.width == 800 ? ThemeData.light() : ThemeData.dark(),
        navigatorKey: navigator,
        home: Scaffold(
          body: WindowCaption(
            enabled: enabled,
            builder: (ctx, box, inset, add, end) => SizedBox(
              height: 42,
              child: Row(
                children: [
                  const SizedBox(width: 180),
                  SizedBox(key: add, width: 30),
                  const Spacer(),
                  SizedBox(key: end, width: 50, height: 42),
                  IconButton(
                    onPressed: () => showDialog<void>(
                      context: ctx,
                      builder: (_) => const AlertDialog(title: Text('Поиск')),
                    ),
                    icon: const Icon(Icons.search),
                  ),
                  SizedBox(width: inset),
                ],
              ),
            ),
          ),
        ),
      );
      await t.pumpWidget(app(true));
      await t.pumpAndSettle();
      for (final ratio in [1.0, 1.25, 1.5]) {
        t.view.devicePixelRatio = ratio;
        t.view.physicalSize = size * ratio;
        await t.pumpAndSettle();
        final gap = messages.last;
        final search = t.getRect(find.byType(IconButton));
        expect(gap, [
          (size.width * ratio).round(),
          (96 * ratio).round(),
          (210 * ratio).ceil(),
          0,
          (search.left * ratio).floor(),
          (42 * ratio).floor(),
        ]);
        expect(search.right, size.width - 138);
        final close = find.byTooltip('Закрыть окно');
        expect(t.getRect(close), Rect.fromLTWH(size.width - 46, 0, 46, 42));
        commands.clear();
        for (final name in ['Свернуть', 'Развернуть', 'Закрыть окно']) {
          await t.tap(find.byTooltip(name));
        }
        await t.pump();
        expect(commands, [8, 9, 20]);
        await t.tap(find.byIcon(Icons.search));
        await t.pumpAndSettle();
        expect(find.text('Поиск'), findsOneWidget);
        expect(messages.last, Int32List(6));
        await t.sendKeyEvent(LogicalKeyboardKey.escape);
        await t.pumpAndSettle();
        expect(messages.last, gap);
      }
      await t.pumpWidget(const SizedBox.shrink());
      await t.pumpAndSettle();
      expect(messages.last, Int32List(6));
      messages.clear();
      await t.pumpWidget(app(false));
      await t.pumpAndSettle();
      expect(t.getRect(find.byType(IconButton)).right, size.width);
      expect(messages, isEmpty);
      expect(find.byTooltip('Закрыть окно'), findsNothing);
      debugDefaultTargetPlatformOverride = null;
    });
  }
}
