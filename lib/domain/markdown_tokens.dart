// The same conservative subset drives the review, graph and native reader.
// A token never becomes a path to open. Embeds and external URLs stay text.
final importedToken = RegExp(
  r'`([^`\n]+)`|!?\[\[([^\[\]\n|]{1,512})(?:\|([^\]\n]{1,512}))?\]\]|'
  r'!?\[([^\[\]\n]{0,512})\]\(([^()\n]{1,1024})\)',
);

/// Fenced examples are literal text, including checklists and wiki links.
class MarkdownFence {
  String? _marker;
  bool literal(String line) {
    final trimmed = line.trim();
    if (_marker case final marker?) {
      if (trimmed.startsWith(marker) &&
          trimmed.split('').every((c) => c == marker[0])) {
        _marker = null;
      }
      return true;
    }
    final start = RegExp(r'^(`{3,}|~{3,})').firstMatch(trimmed);
    _marker = start?[1];
    return start != null;
  }
}

Iterable<RegExpMatch> importedReferences(String text) sync* {
  final fence = MarkdownFence();
  for (final line in text.split('\n')) {
    if (fence.literal(line)) continue;
    for (final match in importedToken.allMatches(line)) {
      if (match[1] == null) yield match;
    }
  }
}
