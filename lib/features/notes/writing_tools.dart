import 'package:material_ui/material_ui.dart';

import '../../shared/vector_icon.dart';
import '../../shared/vector_palette.dart';

enum DocumentMark { bold, heading, bullets, check }

/// Pure text edit, measured in the UTF-16 offsets used by EditableText.
/// Preserve the selection so a second click reverses the mark.
TextEditingValue formatDocument(TextEditingValue input, DocumentMark mark) {
  if (input.isComposingRangeValid && !input.composing.isCollapsed) return input;
  final text = input.text, selection = input.selection;
  final lo = selection.isValid
      ? selection.start.clamp(0, text.length)
      : text.length;
  final hi = selection.isValid ? selection.end.clamp(lo, text.length) : lo;
  TextEditingValue result(String body, int start, int end) => TextEditingValue(
    text: body,
    selection: TextSelection(
      baseOffset:
          selection.isValid && selection.baseOffset > selection.extentOffset
          ? end
          : start,
      extentOffset:
          selection.isValid && selection.baseOffset > selection.extentOffset
          ? start
          : end,
    ),
  );
  if (mark == DocumentMark.bold) {
    final part = text.substring(lo, hi);
    if (lo >= 2 && text.startsWith('**', lo - 2) && text.startsWith('**', hi)) {
      return result(text.replaceRange(lo - 2, hi + 2, part), lo - 2, hi - 2);
    }
    if (part.length >= 4 && part.startsWith('**') && part.endsWith('**')) {
      return result(
        text.replaceRange(lo, hi, part.substring(2, part.length - 2)),
        lo,
        hi - 4,
      );
    }
    return result(text.replaceRange(lo, hi, '**$part**'), lo + 2, hi + 2);
  }
  final prefix = switch (mark) {
    DocumentMark.heading => '## ',
    DocumentMark.bullets => '- ',
    DocumentMark.check => '- [ ] ',
    DocumentMark.bold => throw StateError('Inline mark'),
  };
  final start = lo == 0 ? 0 : text.lastIndexOf('\n', lo - 1) + 1;
  final limit = hi > lo && text[hi - 1] == '\n' ? hi - 1 : hi;
  final next = text.indexOf('\n', limit);
  final end = next < 0 ? text.length : next;
  final lines = text.substring(start, end).split('\n');
  bool marked(String line) =>
      line.startsWith(prefix) &&
      (mark != DocumentMark.bullets ||
          !RegExp(r'^- \[[ xX]\] ').hasMatch(line));
  final remove = lines.every(marked);
  final body = lines
      .map(
        (s) => remove
            ? s.substring(prefix.length)
            : marked(s)
            ? s
            : prefix + s,
      )
      .join('\n');
  final updated = text.replaceRange(start, end, body);
  if (lo != hi) return result(updated, start, start + body.length);
  final caret = (lo + body.length - (end - start)).clamp(
    start,
    start + body.length,
  );
  return result(updated, caret, caret);
}

/// Shared actions for personal Markdown and the project editor.
class WritingTools extends StatelessWidget {
  const WritingTools({super.key, required this.onMark});
  final ValueChanged<DocumentMark> onMark;
  @override
  Widget build(BuildContext context) {
    final c = context.appearance.color;
    final en = context.appearance.english;
    Widget tool(DocumentMark mark, String hint, Widget child) => Tooltip(
      message: hint,
      child: TextButton(
        key: ValueKey('format-${mark.name}'),
        onPressed: () => onMark(mark),
        style: TextButton.styleFrom(
          minimumSize: const Size(29, 28),
          padding: const EdgeInsets.symmetric(horizontal: 5),
          foregroundColor: c(VectorColor.text1),
          shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(5)),
          tapTargetSize: MaterialTapTargetSize.shrinkWrap,
        ),
        child: child,
      ),
    );
    return DecoratedBox(
      decoration: BoxDecoration(
        borderRadius: BorderRadius.circular(7),
        border: Border.all(color: c(VectorColor.stroke2)),
        color: c(VectorColor.bg1),
      ),
      child: Padding(
        padding: const EdgeInsets.all(2),
        child: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            tool(
              DocumentMark.bold,
              en ? 'Bold' : 'Полужирный',
              const Text(
                'B',
                style: TextStyle(fontSize: 14, fontWeight: FontWeight.w800),
              ),
            ),
            tool(
              DocumentMark.heading,
              en ? 'Heading' : 'Заголовок',
              const Text(
                'H2',
                style: TextStyle(fontSize: 12.5, fontWeight: FontWeight.w700),
              ),
            ),
            SizedBox(
              height: 14,
              child: VerticalDivider(width: 6, color: c(VectorColor.stroke3)),
            ),
            tool(
              DocumentMark.bullets,
              en ? 'Bullet list' : 'Маркированный список',
              const VectorIcon(Icons.format_list_bulleted, size: 16),
            ),
            tool(
              DocumentMark.check,
              en ? 'Checklist' : 'Список дел',
              const VectorIcon(Icons.check_box_outlined, size: 16),
            ),
          ],
        ),
      ),
    );
  }
}
