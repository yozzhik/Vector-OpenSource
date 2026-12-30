part of 'project_notes.dart';

extension _LabReader on _ProjectNotesState {
  Widget _relatedNotes(
    JsonObject note,
    NoteLinks links,
    List<NoteRef> back,
    bool side,
  ) {
    final color = _color;
    return Container(
      margin: EdgeInsets.only(top: side ? 12 : 28),
      padding: EdgeInsets.all(side ? 6 : 12),
      decoration: context.workPanel(base: VectorColor.bg1),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Padding(
            padding: const EdgeInsets.fromLTRB(4, 4, 4, 8),
            child: Row(
              children: [
                VectorIcon(
                  Icons.subdirectory_arrow_left,
                  size: 14,
                  color: color(VectorColor.text3),
                ),
                const SizedBox(width: 8),
                Flexible(
                  child: Text(
                    'Ссылки сюда',
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: TextStyle(
                      fontSize: 12,
                      fontWeight: FontWeight.w600,
                      letterSpacing: 0.6,
                      color: color(VectorColor.text3),
                    ),
                  ),
                ),
                const SizedBox(width: 8),
                Text(
                  '${back.length}',
                  style: TextStyle(
                    fontSize: 12,
                    fontWeight: FontWeight.w500,
                    color: color(VectorColor.text4),
                  ),
                ),
              ],
            ),
          ),
          for (final ref in back.take(6))
            _backlinkRow(ref, note, links, side: side),
          if (back.length > 6)
            Align(
              alignment: Alignment.centerLeft,
              child: _labButton(
                'Показать все · ${back.length}',
                onPressed: () => _openBacklinks(note),
              ),
            ),
        ],
      ),
    );
  }

  Widget _readingPage(JsonObject note, NoteLinks links) {
    final body = note['body']?.toString() ?? '';
    final back = links.incoming(widget.project, note);
    return LayoutBuilder(
      builder: (context, bounds) {
        final width = context.appearance.editorWidth;
        final roomy =
            !_focusMode &&
            widget.projectHeader != null &&
            bounds.maxWidth >= (width == 680 ? 916 : 900) &&
            bounds.maxHeight >= 340 &&
            _hasProject;
        if (roomy &&
            (!identical(_outlineNote, note) ||
                !identical(_outlineSource, body))) {
          _readerSections = noteOutline(
            body,
            bindings: importedBindings(widget.project, note),
          );
          _outlineNote = note;
          _outlineSource = body;
        }
        final side = roomy && _readerSections.length >= 2;
        final related = back.isEmpty
            ? null
            : _relatedNotes(note, links, back, side);
        return Align(
          alignment: Alignment.topCenter,
          child: ConstrainedBox(
            constraints: BoxConstraints(maxWidth: width + (side ? 236 : 0)),
            child: Row(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Expanded(
                  child: SizedBox(
                    key: const ValueKey('note-text-column'),
                    child: _noteView(note, links, side ? null : related),
                  ),
                ),
                if (side)
                  SizedBox(
                    width: 236,
                    child: _sectionsPane(note, body, _readerSections, related),
                  ),
              ],
            ),
          ),
        );
      },
    );
  }

  Widget _sectionsPane(
    JsonObject note,
    String source,
    List<NoteHeading> headings,
    Widget? related,
  ) {
    final color = _color;
    final anchor = _readerAnchor(note);
    final firstLevel = headings.map((h) => h.level).reduce(math.min);
    return Padding(
      padding: const EdgeInsets.only(right: 18, bottom: 12),
      child: CustomScrollView(
        key: PageStorageKey(('sections', widget.project['id'], note['id'])),
        primary: false,
        slivers: [
          SliverToBoxAdapter(
            child: Padding(
              padding: const EdgeInsets.fromLTRB(6, 2, 0, 6),
              child: Row(
                children: [
                  VectorIcon(
                    Icons.toc_rounded,
                    size: 18,
                    color: color(VectorColor.accent),
                  ),
                  const SizedBox(width: 8),
                  Expanded(
                    child: Text(
                      'В заметке · ${headings.length}',
                      overflow: TextOverflow.ellipsis,
                      style: TextStyle(
                        fontSize: 13,
                        fontWeight: FontWeight.w600,
                        color: color(VectorColor.text1),
                      ),
                    ),
                  ),
                  _iconButton(
                    tooltip: 'К началу заметки',
                    icon: const VectorIcon(Icons.arrow_upward, size: 15),
                    onPressed: () => _jumpToSection(note, source, null),
                  ),
                ],
              ),
            ),
          ),
          SliverList.builder(
            itemCount: headings.length,
            itemBuilder: (context, index) {
              final h = headings[index];
              final selected = anchor?.line == h.line;
              final indent = math.max(0, h.level - firstLevel) * 10.0;
              return Padding(
                padding: EdgeInsets.only(left: 7 + indent),
                child: Semantics(
                  selected: selected,
                  button: true,
                  child: InkWell(
                    key: ValueKey('reader-section-${h.line}'),
                    onTap: () => _jumpToSection(note, source, h),
                    child: Container(
                      decoration: BoxDecoration(
                        border: Border(
                          left: BorderSide(
                            width: 2,
                            color: color(
                              selected
                                  ? VectorColor.accent
                                  : VectorColor.stroke2,
                            ),
                          ),
                        ),
                        color: selected ? color(VectorColor.accentSoft) : null,
                      ),
                      padding: const EdgeInsets.symmetric(
                        horizontal: 10,
                        vertical: 7,
                      ),
                      child: Tooltip(
                        message: h.parent.isEmpty
                            ? h.title
                            : '${h.parent} / ${h.title}',
                        child: Text(
                          h.title,
                          maxLines: 2,
                          overflow: TextOverflow.ellipsis,
                          style: TextStyle(
                            fontSize: 13,
                            height: 1.28,
                            fontWeight: h.level == firstLevel
                                ? FontWeight.w600
                                : FontWeight.w400,
                            color: color(
                              selected ? VectorColor.accent : VectorColor.text2,
                            ),
                          ),
                        ),
                      ),
                    ),
                  ),
                ),
              );
            },
          ),
          if (related != null) SliverToBoxAdapter(child: related),
        ],
      ),
    );
  }

  void _jumpToSection(JsonObject note, String source, NoteHeading? heading) {
    if (!mounted ||
        !_visible ||
        !identical(widget.current, note) ||
        section != 0 ||
        editing ||
        note['body'] != source ||
        !_hasProject ||
        note['archived'] == true ||
        note['hidden'] == true ||
        !notes.contains(note)) {
      return;
    }
    _refresh(() => _setReadingAnchor(note, heading));
  }
}
