part of 'note_links.dart';

/// One jump per rendered source paragraph. Offsets refer to untrimmed
/// Markdown, including both code units of CRLF.
class NoteMention {
  NoteMention._(
    this.source,
    this.line,
    this.offset,
    this.before,
    this.label,
    this.after,
  ) : body = source.note['body'],
      projectId = source.project['id'],
      id = source.note['id'];

  final NoteRef source;
  final int line, offset;
  final Object? projectId, id, body;
  final String before, label, after;

  bool sameLocation(NoteMention other) =>
      source == other.source &&
      id == other.id &&
      projectId == other.projectId &&
      body == other.body &&
      line == other.line &&
      label == other.label;
}

bool _available(JsonObject row) =>
    row['hidden'] != true && row['archived'] != true;

Set<JsonObject> _uniqueVisible(Iterable<JsonObject> rows) {
  final unique = <String, JsonObject?>{};
  for (final row in rows) {
    final id = row['id'];
    if (id is String && id.isNotEmpty) {
      unique[id] = unique.containsKey(id) ? null : row;
    }
  }
  return unique.values.whereType<JsonObject>().where(_available).toSet();
}

extension _IncomingNotes on NoteLinks {
  void _collect(NoteRef source) {
    final text = source.note['body']?.toString() ?? '';
    if (!text.contains('[[') && !text.contains('](')) return;
    final bindings = importedBindings(source.project, source.note);
    final fence = MarkdownFence();
    var offset = 0;
    for (final (line, raw) in text.split('\n').indexed) {
      final start = offset;
      offset += raw.length + 1;
      if (fence.literal(raw) || !raw.contains('[')) continue;
      // Use the reader's spans. Quoted examples, attachments and imported
      // Markdown without a binding must never resolve by their label.
      final spans = parseNote(raw, bindings: bindings).firstOrNull?.spans;
      if (spans == null) continue;
      final seen = <NoteRef>{};
      final visible = <String>[];
      final targets = <(int, NoteRef)>[];
      for (final span in spans) {
        final ref = span.kind == SpanKind.wikiLink
            ? resolve(source.project, span.target!)
            : null;
        if (ref != null && ref != source && seen.add(ref)) {
          targets.add((visible.length, ref));
        }
        final title = ref?.note['title']?.toString();
        visible.add(
          span.kind == SpanKind.wikiLink &&
                  span.target == span.text &&
                  typedLabId.hasMatch(span.text)
              ? title ?? 'Ссылка'
              : span.text,
        );
      }
      if (targets.isEmpty) continue;
      final paragraph = visible.join();
      var pos = 0, index = 0;
      for (final (i, ref) in targets) {
        while (index < i) {
          pos += visible[index++].length;
        }
        final end = pos + visible[i].length;
        int from = math.max(0, pos - 35),
            to = math.min(paragraph.length, end + 100);
        if (from > 0 && (paragraph.codeUnitAt(from) & 0xfc00) == 0xdc00) from--;
        if (to < paragraph.length &&
            (paragraph.codeUnitAt(to) & 0xfc00) == 0xdc00) {
          to++;
        }
        final row = NoteMention._(
          source,
          line,
          start,
          (from == 0 ? '' : '…') + paragraph.substring(from, pos),
          visible[i],
          paragraph.substring(end, to) + (to == paragraph.length ? '' : '…'),
        );
        (_incoming[ref] ??= {}).putIfAbsent(source, () => []).add(row);
      }
    }
  }
}
