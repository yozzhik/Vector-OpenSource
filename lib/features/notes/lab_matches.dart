part of 'project_notes.dart';

extension _LabMatches on _ProjectNotesState {
  void _receiveMatch(LabSearchRequest request) {
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted ||
          !_visible ||
          request.delivered ||
          !identical(widget.current, request.note) ||
          !_validHit(request)) {
        return;
      }
      request.delivered = true;
      if (_composing || _reviewing || renamingKey != null || creatingFolder) {
        return;
      }
      final note = request.note;
      if (request._action == _HitAction.tree) {
        _refresh(() => section = 0);
        _revealNote(note, _parents(note));
        return;
      }
      if (editing && !identical(editingNote, note)) return;
      final source = editing ? bodyCtrl.text : note['body']?.toString() ?? '';
      final title = editing ? titleCtrl.text : note['title']?.toString() ?? '';
      final matches = NoteMatches(request.query, title, source);
      if (matches.length == 0) {
        _notify('В тексте заметки больше нет совпадений.');
        return;
      }
      if (searchCtrl.text.trim() != request.query.text) {
        searchCtrl.text = request.query.text;
      }
      if (!editing) _beginEdit(note);
      if (!editing || !identical(editingNote, note)) return;
      _refresh(() {
        section = 0;
        _drawer = false;
        // The live line editor already mirrors every change to bodyCtrl.
        // Markdown offsets are valid only in the full source editor.
        live = false;
        liveLine = null;
        suggestions = const [];
        _matches = matches;
      });
      _selectOccurrence(matches[0]);
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (!mounted ||
            !_visible ||
            !identical(editingNote, note) ||
            searchCtrl.text.trim() != request.query.text) {
          return;
        }
        final row = _hits.indexOf(note);
        if (row >= 0) _focusHit(row);
      });
    });
  }

  bool get _composing => [
    bodyCtrl,
    titleCtrl,
    liveCtrl,
  ].any((c) => !c.value.composing.isCollapsed);

  NoteMatches _currentMatches() {
    final old = _matches!;
    if (old.title == titleCtrl.text && old.body == bodyCtrl.text) return old;
    return _matches = NoteMatches(old.query, titleCtrl.text, bodyCtrl.text);
  }

  void _selectOccurrence(NoteOccurrence hit) {
    final owner = editingNote;
    final matches = _matches;
    if (owner == null || !_canEditNote(owner) || _composing) return;
    _matchTitle = hit.title;
    final focus = hit.title ? titleFocus : bodyFocus;
    final controller = hit.title ? titleCtrl : bodyCtrl;
    final original = controller.text;
    final selection = TextSelection(
      baseOffset: hit.end,
      extentOffset: hit.start,
    );
    controller.selection = selection;
    // The editor may have just replaced the reader. Wait for its own focus
    // node and scroll viewport, then align the real wrapped line.
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted ||
          !_visible ||
          !editing ||
          live ||
          _drawer ||
          section != 0 ||
          matches != _matches ||
          !identical(editingNote, owner) ||
          controller.text != original ||
          controller.selection != selection ||
          !_canEditNote(owner) ||
          _composing) {
        return;
      }
      focus.requestFocus();
      if (hit.title) {
        if (_editScroll.hasClients) _editScroll.jumpTo(0);
        focus.context
            ?.findAncestorStateOfType<EditableTextState>()
            ?.bringIntoView(TextPosition(offset: hit.start));
      } else {
        _scrollToOffset(hit.start);
      }
    });
    WidgetsBinding.instance.scheduleFrame();
  }

  void _advanceMatch(int direction) {
    if (_matches == null ||
        _composing ||
        !editing ||
        live ||
        editingNote == null ||
        !_canEditNote(editingNote!)) {
      return;
    }
    final matches = _currentMatches();
    if (matches.length == 0) return;
    final inTitle = titleFocus.hasFocus || !bodyFocus.hasFocus && _matchTitle;
    final selection = (inTitle ? titleCtrl : bodyCtrl).selection;
    final offset = math.max(0, direction > 0 ? selection.end : selection.start);
    final index = matches.lowerBound(inTitle, offset);
    _selectOccurrence(
      matches[(direction > 0 ? index : index - 1) % matches.length],
    );
  }

  void _closeMatches() {
    _refresh(() => _matches = null);
    (lastEditorFocus ?? bodyFocus).requestFocus();
  }

  Widget _matchStrip() {
    final c = _color;
    return TextFieldTapRegion(
      child: ListenableBuilder(
        listenable: Listenable.merge([
          titleCtrl,
          bodyCtrl,
          titleFocus,
          bodyFocus,
        ]),
        builder: (_, _) {
          final hits = _currentMatches();
          final inTitle =
              titleFocus.hasFocus || !bodyFocus.hasFocus && _matchTitle;
          final selection = (inTitle ? titleCtrl : bodyCtrl).selection;
          final index = hits.lowerBound(inTitle, selection.start);
          final active =
              index < hits.length &&
              hits[index].title == inTitle &&
              hits[index].start == selection.start &&
              hits[index].end == selection.end;
          final label = active
              ? '${index + 1} из ${hits.length}'
              : 'Совпадений · ${hits.length}';
          return Container(
            key: const ValueKey('lab-match-strip'),
            decoration: BoxDecoration(
              color: c(VectorColor.bg2),
              borderRadius: BorderRadius.circular(5),
            ),
            padding: const EdgeInsets.fromLTRB(5, 2, 4, 2),
            child: Row(
              children: [
                Expanded(
                  child: Tooltip(
                    message: 'К результатам · Ctrl+F',
                    child: InkWell(
                      onTap: () {
                        searchCtrl.text = hits.query.text;
                        _find();
                      },
                      borderRadius: BorderRadius.circular(4),
                      child: Padding(
                        padding: const EdgeInsets.symmetric(
                          horizontal: 6,
                          vertical: 5,
                        ),
                        child: Row(
                          children: [
                            VectorIcon(
                              Icons.search,
                              size: 15,
                              color: c(VectorColor.text3),
                            ),
                            const SizedBox(width: 7),
                            Expanded(
                              child: Text(
                                hits.query.text,
                                maxLines: 1,
                                overflow: TextOverflow.ellipsis,
                                style: TextStyle(
                                  fontSize: 13,
                                  color: c(VectorColor.text1),
                                ),
                              ),
                            ),
                          ],
                        ),
                      ),
                    ),
                  ),
                ),
                Semantics(
                  liveRegion: true,
                  child: Text(
                    label,
                    style: TextStyle(fontSize: 12, color: c(VectorColor.text2)),
                  ),
                ),
                const SizedBox(width: 5),
                for (final direction in [-1, 1])
                  _iconButton(
                    tooltip: direction < 0
                        ? 'Предыдущее совпадение · Shift+F3'
                        : 'Следующее совпадение · F3',
                    icon: VectorIcon(
                      direction < 0
                          ? Icons.keyboard_arrow_up
                          : Icons.keyboard_arrow_down,
                      size: 18,
                    ),
                    size: 29,
                    onPressed: hits.length == 0
                        ? null
                        : () => _advanceMatch(direction),
                  ),
                _iconButton(
                  tooltip: 'Закрыть поиск · Esc',
                  icon: const VectorIcon(Icons.close, size: 15),
                  onPressed: _closeMatches,
                  size: 29,
                ),
              ],
            ),
          );
        },
      ),
    );
  }
}
