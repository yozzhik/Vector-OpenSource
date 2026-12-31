import 'package:flutter/gestures.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:vector/shared/field_hint.dart';

void main() {
  testWidgets(
    'Windows field description stays accessible when the overlay leaves',
    (t) async {
      const tip = 'Исполнитель · Не назначен';
      const button = ValueKey('owner');
      final active = ValueNotifier(true);
      addTearDown(active.dispose);
      await t.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: ValueListenableBuilder<bool>(
              valueListenable: active,
              builder: (_, visible, child) =>
                  TickerMode(enabled: visible, child: child!),
              child: FieldHint(
                message: tip,
                child: TextButton(
                  key: button,
                  onPressed: () {},
                  child: const Text('Выбрать'),
                ),
              ),
            ),
          ),
        ),
      );
      final control = find.byKey(button);
      final pointer = await t.createGesture(kind: PointerDeviceKind.mouse);
      await pointer.addPointer(location: const Offset(600, 500));
      addTearDown(pointer.removePointer);
      Future<void> hover() async {
        await pointer.moveTo(t.getCenter(control));
        await t.pump(const Duration(milliseconds: 500));
        await t.pump();
        expect(find.text(tip), findsOneWidget);
        expect(t.getSemantics(control).getSemanticsData().tooltip, tip);
      }

      await hover();
      await t.sendKeyEvent(LogicalKeyboardKey.escape);
      await t.pump();
      expect(find.text(tip), findsNothing);
      expect(t.getSemantics(control).getSemanticsData().tooltip, tip);
      await pointer.moveTo(const Offset(600, 500));
      await hover();
      active.value = false;
      await t.pumpAndSettle();
      expect(find.text(tip), findsNothing);
    },
    variant: TargetPlatformVariant.only(TargetPlatform.windows),
  );
}
