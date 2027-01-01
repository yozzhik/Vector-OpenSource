import '../data/vector_document.dart';
import 'markdown_tokens.dart';
import 'note_links.dart';
import 'note_markdown.dart';

int changeOffset(String before, String after) {
  var at = 0, line = 0;
  while (at < before.length &&
      at < after.length &&
      before.codeUnitAt(at) == after.codeUnitAt(at)) {
    if (after.codeUnitAt(at) == 10) line = at + 1;
    at++;
  }
  return line;
}

/// Compare only the two texts selected for review. The references are live
/// catalog identities, never a copy of the binary contents or a file path.
typedef NoteFileRef = ({String name, JsonObject? file, String? problem});

enum ReferenceChange { added, removed, kept }

typedef FileChange = ({NoteFileRef ref, ReferenceChange change});

Map<String, NoteFileRef> _references(
  String body,
  JsonObject project,
  NoteLinks links,
) {
  final result = <String, NoteFileRef>{};
  final fence = MarkdownFence();
  for (final line in body.split('\n')) {
    if (fence.literal(line) || !line.contains('[[')) continue;
    final spans = parseNote(line).firstOrNull?.spans ?? const <NoteSpan>[];
    for (final span in spans) {
      final address = span.target;
      if (address == null) continue;
      JsonObject? file;
      String? issue;
      String key = address;
      if (span.kind == SpanKind.attachment) {
        final matches = (project['attachments'] as List? ?? const [])
            .whereType<JsonObject>()
            .where((f) => f['name'] == address)
            .take(2)
            .toList();
        if (matches.length > 1) issue = 'Несколько файлов с этим именем';
        final candidate = matches.singleOrNull;
        if (candidate != null &&
            candidate['hidden'] != true &&
            candidate['archived'] != true) {
          file = candidate;
          key = 'file:${project['id']}:${candidate['id']}';
        }
      } else if (span.kind == SpanKind.wikiLink) {
        final t = links.resolveTarget(project, address);
        if (t?.type == LabTargetType.file) {
          file = t!.item;
          key = t.key;
        } else if (!address.startsWith('file:')) {
          continue;
        }
      } else {
        continue;
      }
      final label = span.text == address && typedLabId.hasMatch(address)
          ? 'Вложение'
          : span.text;
      result[key] = (
        name: file?['name']?.toString() ?? label,
        file: file,
        problem: file == null ? issue ?? 'Файл недоступен' : null,
      );
    }
  }
  return result;
}

class NoteComparison {
  NoteComparison(
    String current,
    String previous,
    JsonObject project,
    JsonObject note,
    NoteLinks links,
  ) {
    final a = current.split('\n'), b = previous.split('\n');
    int prefix = 0, suffix = 0;
    while (prefix < a.length && prefix < b.length && a[prefix] == b[prefix]) {
      prefix++;
    }
    while (suffix < a.length - prefix &&
        suffix < b.length - prefix &&
        a[a.length - suffix - 1] == b[b.length - suffix - 1]) {
      suffix++;
    }
    line = prefix + 1;
    offset = b
        .take(prefix)
        .fold<int>(0, (n, s) => n + s.length + 1)
        .clamp(0, previous.length);
    final imported = note['mdImport'] != null;
    String excerpt(List<String> lines) {
      final end = lines.length - suffix;
      final rows = lines.skip(prefix).take(end - prefix).take(4);
      final readable = rows
          .map(
            (line) => imported
                ? line
                : line.replaceAllMapped(labWikiLink, (m) {
                    final token = m[1]!.trim();
                    if (!typedLabId.hasMatch(token)) return m[0]!;
                    final separator = m[0]!.indexOf('|');
                    return separator < 0
                        ? links.resolveTarget(project, token)?.title ?? 'Ссылка'
                        : m[0]!.substring(separator + 1, m[0]!.length - 2);
                  }),
          )
          .join('\n');
      return end - prefix > 4 ? '$readable\n…' : readable;
    }

    before = excerpt(a);
    after = excerpt(b);
    final from = imported
        ? <String, NoteFileRef>{}
        : _references(current, project, links);
    final to = imported
        ? <String, NoteFileRef>{}
        : _references(previous, project, links);
    files = [
      for (final key in to.keys.where((id) => !from.containsKey(id)))
        (ref: to[key]!, change: ReferenceChange.added),
      for (final key in from.keys.where((id) => !to.containsKey(id)))
        (ref: from[key]!, change: ReferenceChange.removed),
      for (final key in to.keys.where(from.containsKey))
        (ref: to[key]!, change: ReferenceChange.kept),
    ];
  }
  late final int line, offset;
  late final String before, after;
  late final List<FileChange> files;
}
