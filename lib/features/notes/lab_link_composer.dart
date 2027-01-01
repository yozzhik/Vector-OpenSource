part of 'project_notes.dart';

class _LinkReturn {
  const _LinkReturn({
    required this.project,
    required this.source,
    required this.space,
    required this.document,
    required this.revision,
    required this.target,
    required this.line,
    required this.caret,
  });
  final String project, source, target;
  final Object? space;
  final int document, revision, line, caret;
}

typedef _AtLink = ({int start, int end, String address, String label});

/// Only native note references in prose are actionable. Never reinterpret
/// imported Markdown, a code example, an embed, a file or a URL.
_AtLink? _noteAtCaret(String text, int cursor) {
  if (cursor > text.length) return null;
  final start = cursor >= 2 ? text.lastIndexOf('[[', cursor - 2) : -1;
  if (start < 0 || cursor - start > 1040) return null;
  final match = importedToken.matchAsPrefix(text, start);
  final address = match?[2]?.trim();
  if (match == null ||
      cursor > match.end ||
      address == null ||
      !address.startsWith('note:') ||
      !_prose(text, start)) {
    return null;
  }
  return (
    start: start,
    end: match.end,
    address: address,
    label: match[3] ?? '',
  );
}

bool _prose(String text, int start) {
  if (start > 0 && (text[start - 1] == '!' || text[start - 1] == '\\')) {
    return false;
  }
  final before = text.substring(0, start);
  if (!before.contains('`') && !before.contains('~~~')) return true;
  final lines = before.split('\n');
  final fence = MarkdownFence();
  var literal = false;
  for (final line in lines) {
    literal = fence.literal(line);
  }
  return !literal && '`'.allMatches(lines.last).length.isEven;
}

extension _LinkComposer on _ProjectNotesState {
  void _scheduleSuggestions() {
    suggestTimer?.cancel();
    if (!editing || live || editingNote?['mdImport'] != null) return;
    // Selection callbacks can arrive during layout. Only invalidate the
    // small strip below the editor when its contents actually change.
    suggestTimer = Timer(Duration.zero, _updateSuggestions);
  }

  void _updateSuggestions({bool completeClosed = false}) {
    if (!mounted || !editing || live || !_visible) return;
    final value = bodyCtrl.value;
    final text = value.text;
    final selection = value.selection;
    final end = selection.extentOffset;
    final enabled =
        (bodyFocus.hasFocus || _linkFocus.hasFocus) &&
        selection.isValid &&
        selection.isCollapsed &&
        value.composing.isCollapsed &&
        editingNote?['mdImport'] == null;
    final start = enabled && end >= 2 ? text.lastIndexOf('[[', end - 2) : -1;
    var next = const <LabTarget>[];
    var validStart = -1;
    _AtLink? link;
    if (start >= 0 && end - start <= 1040) {
      link = _noteAtCaret(text, end);
      final q = text.substring(start + 2, end);
      final closing = text.startsWith(']]', end);
      if (link == null &&
          !q.contains(RegExp(r'[\[\]\n\r|]')) &&
          (!closing || completeClosed) &&
          _prose(text, start)) {
        final matches = _links!.suggest(widget.project, q);
        // Only explicit Tab before closing brackets can convert a saved
        // label. Never arm Enter or complete an ambiguous reference.
        if (!closing ||
            matches.length == 1 &&
                labNorm(matches.single.title) == labNorm(q)) {
          validStart = start;
          next = matches;
        }
      }
    }
    if (validStart < 0 &&
        suggestStart < 0 &&
        suggestions.isEmpty &&
        link == _atLink) {
      return;
    }
    _linksAtQuery = next.isEmpty ? null : _links;
    _choice = 0;
    _atLink = link;
    suggestStart = validStart;
    suggestEnd = end;
    suggestions = next;
    _linkRevision.value++;
  }

  void _dismissLinks() {
    suggestTimer?.cancel();
    _linksAtQuery = null;
    suggestions = const [];
    _atLink = null;
    suggestStart = -1;
    _linkRevision.value++;
  }

  LabTarget? _linkedNote(NoteLinks links, _AtLink link) {
    final t = links.resolveTarget(widget.project, link.address);
    if (t == null || t.type != LabTargetType.note) return null;
    // A deleted local legacy ID can also occur in another project.
    if (!identical(t.project, widget.project) &&
        link.address != qualifiedLabId(t)) {
      return null;
    }
    return t;
  }

  void _openAtCaret() {
    if (_composing ||
        live ||
        !editing ||
        !_visible ||
        editingNote?['mdImport'] != null) {
      return;
    }
    final selection = bodyCtrl.selection;
    if (!selection.isValid || !selection.isCollapsed) return;
    final link = _noteAtCaret(bodyCtrl.text, selection.extentOffset);
    if (link == null || link != _atLink) return;
    final target = _linkedNote(_workspaceLinks(), link);
    if (target == null) {
      // The strip already explains the problem. Keep the deletion undo action.
      _linkRevision.value++;
      return;
    }
    if (identical(target.item, editingNote)) {
      _notify('Ссылка ведёт на текущую заметку.');
      return;
    }
    _activateTarget(target, fromEditor: link);
  }

  // PageStorage belongs to this working tab. Store no text or controller,
  // and consume the position only for the exact saved paragraph.
  static const _returnKey = 'lab-link-return';
  void _rememberSource(_AtLink link, LabTarget target) {
    final source = editingNote;
    final value = bodyCtrl.value;
    if (source == null ||
        !_draftMatches() ||
        !value.selection.isCollapsed ||
        _noteAtCaret(value.text, value.selection.extentOffset) != link) {
      return;
    }
    PageStorage.maybeOf(context)?.writeState(
      context,
      _LinkReturn(
        project: widget.project['id'],
        source: source['id'],
        space: widget.store?.document.data['activeWs'],
        document: identityHashCode(widget.store?.document),
        revision: identityHashCode(source['body']),
        target: qualifiedLabId(target),
        line: '\n'.allMatches(value.text.substring(0, link.start)).length,
        caret: value.selection.extentOffset,
      ),
      identifier: _returnKey,
    );
  }

  int? _sourcePosition(LabBacklinkRequest request) {
    final location = PageStorage.maybeOf(context)
        ?.readState(context, identifier: _returnKey);
    final row = request.row;
    if (location is! _LinkReturn ||
        row.body is! String ||
        location.document != identityHashCode(widget.store?.document) ||
        location.space != request.space ||
        location.source != row.id ||
        location.project != row.projectId ||
        location.line != row.line ||
        location.revision != identityHashCode(row.body)) {
      return null;
    }
    final link = _noteAtCaret(row.body as String, location.caret);
    if (link == null) return null;
    final target = _links!.resolveTarget(row.source.project, link.address);
    if (target == null ||
        qualifiedLabId(target) != location.target ||
        !identical(target.item, request.target.note) ||
        !identical(target.project, request.target.project)) {
      return null;
    }
    return location.caret;
  }

  // Resolve before deletion, while the incoming link can still be checked.
  // Never pick a replacement by name, or switch projects as a side effect.
  ({NoteMention row, int caret})? _deletionOrigin(JsonObject target) {
    if (!identical(widget.current, target)) return null;
    for (final row in _workspaceLinks().mentions(widget.project, target)) {
      if (!identical(row.source.project, widget.project)) continue;
      final caret = _sourcePosition(LabBacklinkRequest._(widget, row, false));
      if (caret != null) return (row: row, caret: caret);
    }
    return null;
  }

  Widget _linkStrip(NoteLinks links) {
    return ValueListenableBuilder<int>(
      valueListenable: _linkRevision,
      builder: (context, _, _) {
        if (!editing || live || editingNote?['mdImport'] != null) {
          return const SizedBox.shrink();
        }
        final color = _color;
        if (suggestions.isNotEmpty && links == _linksAtQuery) {
          final rows = suggestions;
          final paths = {
            for (final t in rows)
              t: t.type == LabTargetType.note
                  ? _sourcePath((project: t.project, note: t.item!))
                  : t.project['title']?.toString() ?? '',
          };
          final height = MediaQuery.sizeOf(context).height < 550 ? 96.0 : 144.0;
          return TextFieldTapRegion(
            child: ConstrainedBox(
              constraints: BoxConstraints(maxHeight: height),
              child: SingleChildScrollView(
                key: ObjectKey(rows),
                primary: false,
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    for (final (i, t) in rows.indexed)
                      _suggestionRow(i, t, paths),
                  ],
                ),
              ),
            ),
          );
        }
        final link = _atLink;
        if (link == null) return const SizedBox.shrink();
        final target = _linkedNote(_links!, link);
        final title = target?.title ?? 'Заметка недоступна';
        final path = target == null
            ? 'Ссылка сохранена'
            : _sourcePath((project: target.project, note: target.item!));
        final ink = color(
          target == null ? VectorColor.warn : VectorColor.accent,
        );
        return TextFieldTapRegion(
          child: Semantics(
            link: true,
            enabled: target != null,
            liveRegion: true,
            child: Material(
              color: Colors.transparent,
              child: InkWell(
                key: const ValueKey('lab-link-open'),
                focusNode: _linkFocus,
                onTap: target == null ? null : _openAtCaret,
                borderRadius: BorderRadius.circular(5),
                child: Padding(
                  padding: const EdgeInsets.symmetric(
                    horizontal: 6,
                    vertical: 7,
                  ),
                  child: Row(
                    children: [
                      VectorIcon(
                        target == null ? Icons.link_off : Icons.link,
                        size: 17,
                        color: ink,
                      ),
                      const SizedBox(width: 8),
                      Expanded(
                        child: Text(
                          '$title · $path',
                          maxLines: 2,
                          overflow: TextOverflow.ellipsis,
                          style: TextStyle(
                            color: color(VectorColor.text2),
                            fontSize: 12.5,
                          ),
                        ),
                      ),
                      if (target != null)
                        Text(
                          'Открыть · F12',
                          style: TextStyle(
                            color: ink,
                            fontSize: 12.5,
                            fontWeight: FontWeight.w600,
                          ),
                        ),
                    ],
                  ),
                ),
              ),
            ),
          ),
        );
      },
    );
  }

  Widget _suggestionRow(int i, LabTarget t, Map<LabTarget, String> paths) {
    final label = _targetLabel(t);
    final folder = paths[t]!;
    final same = suggestions.where(
      (other) =>
          other != t &&
          other.type == t.type &&
          labNorm(other.title) == labNorm(t.title) &&
          paths[other] == folder,
    );
    final suffix = same.any((other) => other.id == t.id) ? t.key : t.id;
    final path = same.isEmpty ? folder : '$folder · $suffix';
    final selected = i == _choice;
    final color = _color;
    return Semantics(
      key: selected ? _chosenLink : null,
      button: true,
      selected: selected,
      liveRegion: selected,
      label: '$label · $path',
      onTap: () => _insertSuggestion(t),
      child: ExcludeSemantics(
        child: Material(
          color: selected ? color(VectorColor.accentSoft) : Colors.transparent,
          borderRadius: BorderRadius.circular(6),
          child: Tooltip(
            message: '$label · $path',
            child: InkWell(
              key: ValueKey((
                'lab-suggest',
                t.type.name,
                t.project['id'],
                t.id,
              )),
              canRequestFocus: false,
              onTap: () => _insertSuggestion(t),
              child: ConstrainedBox(
                constraints: const BoxConstraints(minHeight: 47),
                child: Row(
                  children: [
                    const SizedBox(width: 8),
                    VectorIcon(
                      t.type == LabTargetType.note
                          ? Icons.description_outlined
                          : Icons.link,
                      size: 16,
                      color: color(
                        selected ? VectorColor.accent : VectorColor.text3,
                      ),
                    ),
                    const SizedBox(width: 9),
                    Expanded(
                      child: Column(
                        mainAxisAlignment: MainAxisAlignment.center,
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(
                            label,
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: TextStyle(
                              fontSize: 13,
                              fontWeight: FontWeight.w600,
                              color: color(
                                selected
                                    ? VectorColor.accent
                                    : VectorColor.text1,
                              ),
                            ),
                          ),
                          Text(
                            path,
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: TextStyle(
                              fontSize: 11.5,
                              color: color(VectorColor.text2),
                            ),
                          ),
                        ],
                      ),
                    ),
                    if (selected)
                      Padding(
                        padding: const EdgeInsets.only(right: 8),
                        child: Text(
                          '↑ ↓  Enter',
                          style: TextStyle(
                            fontSize: 11,
                            color: color(VectorColor.text2),
                          ),
                        ),
                      ),
                  ],
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}
