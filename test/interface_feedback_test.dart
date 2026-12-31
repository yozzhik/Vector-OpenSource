import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:vector/features/notes/writing_tools.dart';
import 'package:vector/shared/vector_motion.dart';

void main() {
  test(
    'Toggle multiline lists with a backwards selection, keep other lines',
    () {
      const before = TextEditingValue(
        text: 'Вступление\nЛист\n🪶 Текст\nФинал',
        selection: TextSelection(baseOffset: 25, extentOffset: 11),
      );
      final marked = formatDocument(before, DocumentMark.check);
      expect(marked.text, 'Вступление\n- [ ] Лист\n- [ ] 🪶 Текст\nФинал');
      expect(
        marked.selection.baseOffset,
        greaterThan(marked.selection.extentOffset),
      );
      expect(formatDocument(marked, DocumentMark.check).text, before.text);
    },
  );
  test('Formatting toggles and leaves composition alone', () {
    const caret = TextEditingValue(
      text: 'Слово',
      selection: TextSelection.collapsed(offset: 3),
    );
    final bold = formatDocument(caret, DocumentMark.bold);
    expect(bold.text, 'Сло****во');
    expect(bold.selection.extentOffset, 5);
    expect(formatDocument(bold, DocumentMark.bold), caret);
    final composing = caret.copyWith(
      composing: const TextRange(start: 1, end: 3),
    );
    expect(formatDocument(composing, DocumentMark.heading), same(composing));
  });
  for (final reduced in [false, true]) {
    testWidgets(
      'Pointer press paints inside stable bounds, cancel restores, reduced=$reduced',
      (t) async {
        var calls = 0;
        await t.pumpWidget(
          MaterialApp(
            home: MediaQuery(
              data: MediaQueryData(disableAnimations: reduced),
              child: Center(
                child: TextButton(
                  style: const ButtonStyle(
                    foregroundBuilder: VectorMotion.button,
                  ),
                  onPressed: () => calls++,
                  child: const Text('Выбор'),
                ),
              ),
            ),
          ),
        );
        await t.pumpAndSettle();
        final button = find.byType(TextButton);
        final menu = VectorMotion.menu(t.element(button));
        expect(
          menu.duration,
          reduced ? Duration.zero : const Duration(milliseconds: 82),
        );
        final size = t.getRect(button);
        final label = find.text('Выбор');
        final y = t.getCenter(label).dy;
        final gesture = await t.startGesture(size.center);
        await t.pump(const Duration(milliseconds: 105));
        await t.pump(const Duration(milliseconds: 80));
        expect(t.getRect(button), size);
        if (reduced) {
          expect(t.getCenter(label).dy, y);
        } else {
          expect(t.getCenter(label).dy, greaterThan(y));
        }
        await gesture.cancel();
        await t.pumpAndSettle();
        expect(t.getCenter(label).dy, y);
        expect(calls, 0);
        await t.tap(button);
        expect(calls, 1);
        await t.pumpAndSettle();
      },
    );
  }
}
