part of 'project_notes.dart';

/// Stored in this tab's PageStorage only. Each jump has a fresh pixel
/// origin, even when two headings have the same title.
class _ReadingAnchor {
  _ReadingAnchor(this.line, this.offset, this.revision, {this.mention = false});
  final int line, offset;
  final bool mention;
  final int revision;
  final storage = PageStorageBucket();
  bool atStart = true;
}

extension _Outline on _ProjectNotesState {
  Object _readerKey(JsonObject note) =>
      ('outline', widget.project['id'], note['id']);
  _ReadingAnchor? _readerAnchor(JsonObject note) {
    final anchor = PageStorage.maybeOf(context)
        ?.readState(context, identifier: _readerKey(note));
    return anchor is _ReadingAnchor &&
            anchor.revision == identityHashCode(note['body'])
        ? anchor
        : null;
  }

  void _setReadingAnchor(JsonObject note, NoteHeading? heading) {
    PageStorage.of(context).writeState(
      context,
      _ReadingAnchor(
        heading?.line ?? -1,
        heading?.offset ?? 0,
        identityHashCode(note['body']),
      ),
      identifier: _readerKey(note),
    );
  }

  Future<void> _openOutline(JsonObject note) async {
    if (_outlineOpen || _reviewing || section != 0) return;
    final store = widget.store;
    final project = widget.project;
    final data =
        store?.document.data ?? <String, dynamic>{'projects': widget.projects};
    final space = data['activeWs'];
    final edit = editing;
    bool available() =>
        mounted &&
        _visible &&
        identical(widget.current, note) &&
        identical(widget.project, project) &&
        identical(widget.store, store) &&
        (store == null || identical(store.document.data, data)) &&
        data['activeWs'] == space &&
        section == 0 &&
        edit == editing &&
        (!edit || identical(note, editingNote)) &&
        note['hidden'] != true &&
        note['archived'] != true &&
        NoteHistoryReview(data, project, note).current(data);
    const stale = 'Заметка или доступ изменились. Откройте оглавление заново.';
    if (!available()) {
      _notify(stale);
      return;
    }
    String source() => edit ? bodyCtrl.text : note['body']?.toString() ?? '';
    final text = source();
    final headings = noteOutline(
      text,
      bindings: importedBindings(project, note),
    );
    bool valid() => available() && source() == text;
    _outlineOpen = true;
    try {
      final heading = await showVectorDialog<NoteHeading>(
        context: context,
        builder: (ctx) => StreamBuilder<void>(
          stream: store?.changes,
          builder: (_, _) => valid()
              ? _HeadingPicker(headings)
              : VectorDialog(
                  title: const Text('Оглавление'),
                  content: const Text(stale),
                  confirmLabel: 'Закрыть',
                  onConfirm: () => Navigator.pop(ctx),
                ),
        ),
      );
      if (heading == null || !mounted) return;
      if (!valid()) {
        _notify(stale);
        return;
      }
      _refresh(() {
        _drawer = false;
        if (!edit) {
          _setReadingAnchor(note, heading);
        } else if (live) {
          // Every onChanged has already mirrored even a multiline paste.
          liveLine = null;
          _liveOrigin = heading.line;
          _liveJump++;
        } else {
          suggestions = const [];
          _locateOffset(heading.offset);
        }
      });
    } finally {
      _outlineOpen = false;
    }
  }

  void _locateOffset(int offset) {
    final source = bodyCtrl.text;
    if (offset > source.length) return;
    bodyFocus.requestFocus();
    if (bodyCtrl.selection.isCollapsed &&
        bodyCtrl.value.composing.isCollapsed) {
      bodyCtrl.selection = TextSelection.collapsed(offset: offset);
    }
    _scrollToOffset(offset);
  }

  void _scrollToOffset(int offset) {
    final note = editingNote;
    final source = bodyCtrl.text;
    // Align after focus and layout, using the real wrapped source line.
    final selection = bodyCtrl.selection;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted ||
          bodyCtrl.selection != selection ||
          !_visible ||
          !editing ||
          live ||
          !identical(note, editingNote) ||
          source != bodyCtrl.text ||
          !_editScroll.hasClients) {
        return;
      }
      final render = bodyFocus.context
          ?.findAncestorStateOfType<EditableTextState>()
          ?.renderEditable;
      final position = _editScroll.position;
      final viewport = position.context.notificationContext?.findRenderObject();
      if (render == null || viewport is! RenderBox) return;
      final caret = render.getLocalRectForCaret(TextPosition(offset: offset));
      final dy =
          render.localToGlobal(caret.topLeft).dy -
          viewport.localToGlobal(Offset.zero).dy;
      position.jumpTo(
        (position.pixels + dy - 30).clamp(0, position.maxScrollExtent),
      );
    });
  }
}

class _HeadingPicker extends StatefulWidget {
  const _HeadingPicker(this.headings);
  final List<NoteHeading> headings;
  @override
  State<_HeadingPicker> createState() => _HeadingPickerState();
}

class _HeadingPickerState extends State<_HeadingPicker> {
  final scroll = ScrollController();
  late List<NoteHeading> rows = widget.headings;
  int selected = 0;
  bool closing = false;
  @override
  void dispose() {
    scroll.dispose();
    super.dispose();
  }

  void choose(int i) {
    if (closing || rows.isEmpty) return;
    closing = true;
    Navigator.pop(context, rows[i]);
  }

  @override
  Widget build(BuildContext context) {
    final c = context.appearance.color;
    final height = math.max(
      42.0,
      MediaQuery.textScalerOf(context).scale(14) * 2.65,
    );
    void move(int delta) {
      if (rows.isEmpty) return;
      setState(() => selected = (selected + delta).clamp(0, rows.length - 1));
      if (!scroll.hasClients) return;
      final p = scroll.position;
      final top = selected * height;
      if (top < p.pixels) {
        p.jumpTo(top);
      } else if (top + height > p.pixels + p.viewportDimension) {
        p.jumpTo(
          (top + height - p.viewportDimension).clamp(0, p.maxScrollExtent),
        );
      }
    }

    return CallbackShortcuts(
      bindings: {
        const SingleActivator(LogicalKeyboardKey.arrowDown): () => move(1),
        const SingleActivator(LogicalKeyboardKey.arrowUp): () => move(-1),
      },
      child: Dialog(
        backgroundColor: c(VectorColor.bg2),
        alignment: Alignment.topCenter,
        insetPadding: EdgeInsets.fromLTRB(
          24,
          MediaQuery.sizeOf(context).height * .14,
          24,
          24,
        ),
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(10)),
        clipBehavior: Clip.antiAlias,
        child: SizedBox(
          width: 520,
          height: math.min(
            MediaQuery.sizeOf(context).height * .72,
            (widget.headings.isEmpty ? 64 : 107) +
                math.max(2, math.min(8, rows.length)) * height,
          ),
          child: Column(
            children: [
              Padding(
                padding: const EdgeInsets.fromLTRB(18, 9, 8, 4),
                child: Row(
                  children: [
                    Text(
                      'Оглавление',
                      style: TextStyle(
                        fontSize: 16,
                        fontWeight: FontWeight.w600,
                        color: c(VectorColor.text1),
                      ),
                    ),
                    const SizedBox(width: 10),
                    Text(
                      '${rows.length}',
                      style: TextStyle(
                        color: c(VectorColor.accent),
                        fontSize: 13,
                      ),
                    ),
                    const Spacer(),
                    IconButton(
                      tooltip: 'Закрыть · Esc',
                      onPressed: () => Navigator.pop(context),
                      icon: const VectorIcon(Icons.close, size: 17),
                    ),
                  ],
                ),
              ),
              if (widget.headings.isNotEmpty)
                Padding(
                  padding: const EdgeInsets.fromLTRB(16, 0, 16, 10),
                  child: TextField(
                    key: const ValueKey('outline-query'),
                    autofocus: true,
                    style: TextStyle(fontSize: 14, color: c(VectorColor.text1)),
                    decoration: const InputDecoration(
                      isDense: true,
                      hintText: 'Найти раздел',
                      contentPadding: EdgeInsets.symmetric(vertical: 8),
                      prefixIcon: VectorIcon(Icons.search, size: 16),
                      prefixIconConstraints: BoxConstraints.tightFor(width: 34),
                    ),
                    onChanged: (value) {
                      final q = labNorm(value.trim());
                      setState(() {
                        selected = 0;
                        rows = widget.headings
                            .where(
                              (h) =>
                                  labNorm(h.title).contains(q) ||
                                  labNorm(h.parent).contains(q),
                            )
                            .toList();
                      });
                      if (scroll.hasClients) scroll.jumpTo(0);
                    },
                    onSubmitted: (_) => choose(selected),
                  ),
                ),
              Expanded(
                child: rows.isEmpty
                    ? Center(
                        child: Padding(
                          padding: const EdgeInsets.all(16),
                          child: Text(
                            widget.headings.isEmpty
                                ? 'В заметке нет заголовков. Начните строку с # и пробела.'
                                : 'Раздел не найден',
                            textAlign: TextAlign.center,
                            style: TextStyle(color: c(VectorColor.text2)),
                          ),
                        ),
                      )
                    : ListView.builder(
                        controller: scroll,
                        padding: EdgeInsets.zero,
                        itemExtent: height,
                        itemCount: rows.length,
                        itemBuilder: (_, i) {
                          final h = rows[i];
                          final active = selected == i;
                          return Semantics(
                            selected: active,
                            button: true,
                            child: Material(
                              color: c(
                                active
                                    ? VectorColor.accentSoft
                                    : VectorColor.bg2,
                              ),
                              child: InkWell(
                                key: ValueKey('outline-row-${h.line}'),
                                onTap: () => choose(i),
                                child: Padding(
                                  padding: const EdgeInsets.symmetric(
                                    horizontal: 18,
                                  ),
                                  child: Row(
                                    children: [
                                      Text(
                                        'H${h.level}',
                                        style: TextStyle(
                                          fontSize: 12,
                                          color: c(
                                            active
                                                ? VectorColor.accent
                                                : VectorColor.text3,
                                          ),
                                        ),
                                      ),
                                      SizedBox(
                                        width:
                                            12 + math.min(h.level - 1, 4) * 9.0,
                                      ),
                                      Expanded(
                                        flex: 3,
                                        child: Text(
                                          h.title,
                                          maxLines: 1,
                                          overflow: TextOverflow.ellipsis,
                                          style: TextStyle(
                                            fontSize: 14,
                                            fontWeight: h.parent.isEmpty
                                                ? FontWeight.w600
                                                : FontWeight.w400,
                                            color: c(VectorColor.text1),
                                          ),
                                        ),
                                      ),
                                      if (h.parent.isNotEmpty) ...[
                                        const SizedBox(width: 10),
                                        Flexible(
                                          flex: 2,
                                          child: Text(
                                            h.parent,
                                            maxLines: 1,
                                            overflow: TextOverflow.ellipsis,
                                            style: TextStyle(
                                              fontSize: 12,
                                              color: c(VectorColor.text2),
                                            ),
                                          ),
                                        ),
                                      ],
                                      const SizedBox(width: 14),
                                      Text(
                                        '${h.line + 1}',
                                        style: TextStyle(
                                          fontSize: 12,
                                          color: c(VectorColor.text3),
                                        ),
                                      ),
                                    ],
                                  ),
                                ),
                              ),
                            ),
                          );
                        },
                      ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}
