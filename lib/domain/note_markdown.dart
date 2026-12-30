import 'markdown_tokens.dart';

enum BlockKind { paragraph, heading, quote, rule, bullet, ordered, checklist }

enum SpanKind { text, code, wikiLink, attachment }

typedef NoteSpan = ({SpanKind kind, String text, String? target, bool bold});
typedef NoteBlock = ({
  BlockKind kind,
  int line,
  int headingLevel,
  bool checked,
  String marker,
  List<NoteSpan> spans,
});

final _heading = RegExp(r'^(#{1,6})\s+(.*)$');
final _check = RegExp(r'^[-*+]\s+\[([ xX])\]\s+(.*)$');
final _rule = RegExp(r'^(?:-{3,}|\*{3,})$');
final _bullet = RegExp(r'^[-*]\s+(.*)$');
final _ordered = RegExp(r'^(\d+[.)])\s+(.*)$');
final _inline = RegExp(
  r'!\[\[([^\]]+)\]\]|\[\[([^\]|]+)(?:\|([^\]]+))?\]\]|'
  r'`([^`]+)`',
);
final _strong = RegExp(r'\*\*([^*]+)\*\*');

Iterable<NoteSpan> _spans(
  String text,
  bool bold,
  Map<String, String>? bindings,
) sync* {
  var offset = 0;
  NoteSpan plain(String value) =>
      (kind: SpanKind.text, text: value, target: null, bold: bold);
  for (final m in (bindings == null ? _inline : importedToken).allMatches(
    text,
  )) {
    if (m.start > offset) yield plain(text.substring(offset, m.start));
    if (bindings != null) {
      final target = bindings[m[0]];
      if (m[1] != null) {
        yield (kind: SpanKind.code, text: m[1]!, target: null, bold: bold);
      } else if (target != null) {
        yield (
          kind: SpanKind.wikiLink,
          text: (m[3] ?? m[2] ?? m[4]!).trim(),
          target: target,
          bold: bold,
        );
      } else {
        yield plain(m[0]!);
      }
    } else if (m[1] case final name?) {
      yield (kind: SpanKind.attachment, text: name, target: name, bold: bold);
    } else if (m[2] case final target?) {
      yield (
        kind: SpanKind.wikiLink,
        text: (m[3] ?? target).trim(),
        target: target.trim(),
        bold: bold,
      );
    } else {
      yield (kind: SpanKind.code, text: m[4]!, target: null, bold: bold);
    }
    offset = m.end;
  }
  if (offset < text.length) yield plain(text.substring(offset));
}

Iterable<NoteSpan> _parseInline(
  String text,
  Map<String, String>? bindings,
) sync* {
  var offset = 0;
  for (final match in _strong.allMatches(text)) {
    yield* _spans(text.substring(offset, match.start), false, bindings);
    yield* _spans(match[1]!, true, bindings);
    offset = match.end;
  }
  yield* _spans(text.substring(offset), false, bindings);
}

/// Parses semantic blocks for the native lab preview. Source line numbers
/// refer to the untrimmed document so checkboxes can update their own lines.
Iterable<NoteBlock> parseNote(
  String source, {
  Map<String, String>? bindings,
  bool literal = false,
}) sync* {
  final fence = bindings == null ? null : MarkdownFence();
  final lines = source.split('\n');
  for (var index = 0; index < lines.length; index++) {
    var text = lines[index].trim();
    if (text.isEmpty) continue;
    var kind = BlockKind.paragraph;
    var level = 0;
    var checked = false;
    var marker = '';
    final code = literal || fence?.literal(text) == true;
    if (code) {
      text = lines[index];
    } else if (_heading.firstMatch(text) case final match?) {
      kind = BlockKind.heading;
      level = match[1]!.length;
      text = match[2]!;
    } else if (_check.firstMatch(text) case final match?) {
      kind = BlockKind.checklist;
      checked = match[1] != ' ';
      text = match[2]!;
    } else if (_rule.hasMatch(text)) {
      kind = BlockKind.rule;
      text = '';
    } else if (text.startsWith('> ')) {
      kind = BlockKind.quote;
      text = text.substring(2);
    } else if (_bullet.firstMatch(text) case final match?) {
      kind = BlockKind.bullet;
      text = match[1]!;
    } else if (_ordered.firstMatch(text) case final match?) {
      kind = BlockKind.ordered;
      marker = match[1]!;
      text = match[2]!;
    }
    yield (
      kind: kind,
      line: index,
      headingLevel: level,
      checked: checked,
      marker: marker,
      spans: code
          ? [(kind: SpanKind.code, text: text, target: null, bold: false)]
          : _parseInline(text, bindings).toList(),
    );
  }
}

typedef NoteHeading = ({
  int line,
  int offset,
  int level,
  String title,
  String parent,
});

/// Built on demand for the current text only. Source offsets use the same
/// UTF-16 coordinates as TextEditingController, including CRLF and emoji.
List<NoteHeading> noteOutline(String body, {Map<String, String>? bindings}) {
  final fence = MarkdownFence();
  final result = <NoteHeading>[], parents = <NoteHeading>[];
  var offset = 0, line = 0;
  for (final raw in body.split('\n')) {
    final text = raw.trim();
    if (!fence.literal(text) && text.startsWith('#')) {
      final match = _heading.firstMatch(text);
      if (match != null) {
        final level = match[1]!.length;
        while (parents.isNotEmpty && parents.last.level >= level) {
          parents.removeLast();
        }
        final title = _parseInline(
          match[2]!,
          bindings,
        ).map((s) => s.text).join().trim();
        final row = (
          line: line,
          offset: offset,
          level: level,
          title: title.isEmpty ? match[2]! : title,
          parent: parents.lastOrNull?.title ?? '',
        );
        result.add(row);
        parents.add(row);
      }
    }
    offset += raw.length + 1;
    line++;
  }
  return result;
}
