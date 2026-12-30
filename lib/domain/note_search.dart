import '../data/vector_document.dart';
import 'note_links.dart';

/// Offsets belong to the unmodified Markdown source and are UTF-16 offsets,
/// as required by TextSelection. Never seek using a rendered excerpt.
typedef NoteOccurrence = ({bool title, int start, int end});
typedef NoteExcerpt = ({String before, String match, String after});

class NoteQuery {
  NoteQuery(String input) : text = input.trim(), _key = labNorm(input.trim());
  final String text, _key;

  List<JsonObject> search(
    Iterable<JsonObject> notes, {
    JsonObject? draft,
    String? draftTitle,
    String? draftBody,
  }) {
    if (_key.isEmpty) return const [];
    final titles = <JsonObject>[], bodies = <JsonObject>[];
    for (final note in notes) {
      if (note['hidden'] == true || note['archived'] == true) continue;
      final current = identical(note, draft);
      final title = current ? draftTitle : note['title'];
      final body = current ? draftBody : note['body'];
      if (labNorm(title?.toString() ?? '').contains(_key)) {
        titles.add(note);
      } else if (labNorm(body?.toString() ?? '').contains(_key)) {
        bodies.add(note);
      }
    }
    return titles..addAll(bodies);
  }

  NoteExcerpt excerpt(String source) {
    final offset = labNorm(source).indexOf(_key);
    // Keep a short prefix so the hit remains visible in a narrow pane.
    int start = offset > 9 ? offset - 9 : 0;
    if (start > 0 && (source.codeUnitAt(start) & 0xfc00) == 0xdc00) start--;
    if (start > 0) {
      final rest = source.substring(start, offset);
      final word = rest.indexOf(RegExp(r'\s'));
      if (word >= 0 && word < rest.length - 1) start += word + 1;
    }
    final end = offset < 0 ? 0 : offset + _key.length;
    String clip(int a, int b) {
      var to = b - a > 110 ? a + 110 : b;
      if (to < source.length &&
          to > a &&
          (source.codeUnitAt(to - 1) & 0xfc00) == 0xd800) {
        to--;
      }
      return source.substring(a, to).replaceAll(RegExp(r'[\r\n\t]+'), ' ');
    }

    return (
      before: (start > 0 ? '…' : '') + (offset < 0 ? '' : clip(start, offset)),
      match: offset < 0 ? '' : clip(offset, end),
      after: clip(end, source.length),
    );
  }
}

/// Only the active editor needs all offsets. In the results list the search
/// can stop after the first match, even for long, repetitive documents.
class NoteMatches {
  NoteMatches(this.query, this.title, this.body) {
    final term = query._key;
    if (term.isEmpty) return;
    for (final (part, offsets) in [(title, _title), (body, _body)]) {
      final source = labNorm(part);
      for (
        var at = source.indexOf(term);
        at >= 0;
        at = source.indexOf(term, at + term.length)
      ) {
        offsets.add(at);
      }
    }
  }
  final NoteQuery query;
  final String title, body;
  final _title = <int>[], _body = <int>[];
  int get length => _title.length + _body.length;

  NoteOccurrence operator [](int index) {
    final inTitle = index < _title.length;
    final start = inTitle ? _title[index] : _body[index - _title.length];
    return (title: inTitle, start: start, end: start + query._key.length);
  }

  /// First match at the cursor or to its right. Returns length at the end.
  int lowerBound(bool inTitle, int cursor) {
    final offsets = inTitle ? _title : _body;
    int lo = 0, hi = offsets.length;
    while (lo < hi) {
      final mid = (lo + hi) ~/ 2;
      if (offsets[mid] < cursor) {
        lo = mid + 1;
      } else {
        hi = mid;
      }
    }
    return lo + (inTitle ? 0 : _title.length);
  }
}
