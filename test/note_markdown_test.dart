import 'package:flutter_test/flutter_test.dart';
import 'package:vector/domain/note_markdown.dart';

void main() {
  test('preserves line positions, link targets and inline formatting', () {
    final blocks = parseNote(
      '## План\r\n\n- [X] **[[note:a|Заметка]]** и `код`\n> ![[рис.png]]\n---\n1) <текст>',
    ).toList();
    expect(blocks.map((b) => b.kind), [
      BlockKind.heading,
      BlockKind.checklist,
      BlockKind.quote,
      BlockKind.rule,
      BlockKind.ordered,
    ]);
    expect(blocks.first.headingLevel, 2);
    expect(blocks[1].line, 2);
    expect(blocks[1].checked, isTrue);
    expect(blocks[1].spans.first, (
      kind: SpanKind.wikiLink,
      text: 'Заметка',
      target: 'note:a',
      bold: true,
    ));
    expect(blocks[1].spans.last.kind, SpanKind.code);
    expect(blocks[2].spans.single.target, 'рис.png');
    expect(blocks.last.spans.single.text, '<текст>');
  });
}
