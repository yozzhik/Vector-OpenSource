part of 'project_notes.dart';

const _staleBacklink = 'Ссылка или доступ изменились. Откройте список заново.';

/// One jump, bound to the exact source, destination and workspace. Never
/// restore a previous jump when rebuilding a tab or reopening the app.
class LabBacklinkRequest {
  LabBacklinkRequest._(ProjectNotes host, this.row, this.separate)
    : target = (project: host.project, note: host.current!),
      projectId = host.project['id'],
      id = host.current!['id'],
      document = host.store?.document,
      space = host.store?.document.data['activeWs'];
  final NoteMention row;
  final NoteRef target;
  final Object? projectId, id, space;
  final VectorDocument? document;
  final bool separate;
  bool delivered = false;
  int? _caret;
  NoteRef get source => row.source;

  bool _valid(_ProjectNotesState state) =>
      identical(state.widget.store?.document, document) &&
      space == document?.data['activeWs'] &&
      target.project['id'] == projectId &&
      target.note['id'] == id &&
      state
          ._workspaceLinks()
          .mentions(target.project, target.note)
          .any(row.sameLocation);
}

typedef _Choice = ({NoteMention row, bool separate});

extension _Backlinks on _ProjectNotesState {
  Widget _backlinkButton(JsonObject note) {
    final count = _links!.incoming(widget.project, note).length;
    final label = 'Ссылки сюда · $count · Ctrl+Shift+B';
    return TextFieldTapRegion(
      child: Tooltip(
        message: label,
        child: Semantics(
          label: label,
          button: true,
          child: InkWell(
            key: const ValueKey('lab-backlinks'),
            borderRadius: BorderRadius.circular(5),
            onTap: () => _openBacklinks(note),
            child: ExcludeSemantics(
              child: Padding(
                padding: const EdgeInsets.symmetric(horizontal: 7, vertical: 6),
                child: Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    VectorIcon(
                      Icons.subdirectory_arrow_left,
                      size: 16,
                      color: _color(VectorColor.text2),
                    ),
                    const SizedBox(width: 4),
                    Text(
                      'Ссылки сюда · $count',
                      style: TextStyle(
                        fontSize: 12.5,
                        fontWeight: FontWeight.w600,
                        color: _color(
                          count == 0 ? VectorColor.text3 : VectorColor.text2,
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

  Future<void> _openBacklinks(JsonObject note) async {
    if (_pickingLocation ||
        _reviewing ||
        section != 0 ||
        !_visible ||
        _composing) {
      return;
    }
    final host = widget;
    final document = host.store?.document;
    final space = document?.data['activeWs'];
    final projectId = host.project['id'], id = note['id'];
    bool current() =>
        mounted &&
        _visible &&
        section == 0 &&
        identical(widget.current, note) &&
        identical(widget.project, host.project) &&
        identical(widget.store?.document, document) &&
        document?.data['activeWs'] == space &&
        projectId == widget.project['id'] &&
        id == note['id'] &&
        _hasProject &&
        note['archived'] != true &&
        note['hidden'] != true &&
        identical(notes.where((n) => n['id'] == id).singleOrNull, note);
    if (!current()) {
      _notify(_staleBacklink);
      return;
    }
    _backlinksOpen = true;
    try {
      final result = await showVectorDialog<_Choice>(
        context: context,
        builder: (ctx) => StreamBuilder<void>(
          stream: host.store?.changes,
          builder: (_, _) {
            if (!current()) {
              return VectorDialog(
                title: const Text('Ссылки сюда'),
                content: const Text(_staleBacklink),
                confirmLabel: 'Закрыть',
                onConfirm: () => Navigator.pop(ctx),
              );
            }
            final links = _workspaceLinks();
            return _BacklinkPicker(
              title: note['title']?.toString() ?? '',
              mentions: links.mentions(host.project, note),
              menu: _showLabMenu,
            );
          },
        ),
      );
      if (result == null || !mounted) return;
      if (!current()) {
        _notify(_staleBacklink);
        return;
      }
      await _followBacklink(
        LabBacklinkRequest._(host, result.row, result.separate || editing),
      );
    } finally {
      _backlinksOpen = false;
    }
  }

  Future<void> _followBacklink(LabBacklinkRequest request) async {
    final serial = ++_switchRequest;
    bool valid() =>
        mounted &&
        _visible &&
        serial == _switchRequest &&
        section == 0 &&
        identical(widget.current, request.target.note) &&
        identical(widget.project, request.target.project) &&
        request._valid(this);
    if (!valid()) {
      _notify(_staleBacklink);
      return;
    }
    if (editing) {
      if (_composing || !await _flushDraft() || !mounted || !_draftMatches()) {
        return;
      }
      if (!valid()) {
        if (_visible && serial == _switchRequest) _notify(_staleBacklink);
        return;
      }
    }
    request._caret = _sourcePosition(request);
    if (widget.openBacklink case final open?) {
      open(request);
      return;
    }
    final source = request.source;
    if (identical(source.project, widget.project)) {
      widget.select(request.row.id as String);
    } else {
      widget.openNote(source.project, request.row.id as String);
    }
    _receiveBacklink(request);
  }

  void _receiveBacklink(LabBacklinkRequest request) {
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted ||
          !_visible ||
          request.delivered ||
          !identical(widget.current, request.source.note) ||
          !identical(widget.project, request.source.project)) {
        return;
      }
      request.delivered = true;
      final row = request.row;
      if (!request._valid(this) ||
          _composing ||
          _reviewing ||
          (editing &&
              (!identical(editingNote, request.source.note) ||
                  bodyCtrl.text != row.body))) {
        _notify(_staleBacklink);
        return;
      }
      _revealMention(row, request._caret ?? _sourcePosition(request));
    });
  }

  void _revealMention(NoteMention row, int? caret) {
    final source = row.source.note;
    final resume =
        caret != null &&
        _canEditNote(source) &&
        (widget.store?.recovery?.offer(_target(source)) == null);
    if (caret != null) {
      PageStorage.maybeOf(context)
          ?.writeState(context, null, identifier: _LinkComposer._returnKey);
    }
    _refresh(() {
      _drawer = false;
      section = 0;
      if (!editing) {
        PageStorage.of(context).writeState(
          context,
          _ReadingAnchor(
            row.line,
            resume ? caret : row.offset,
            identityHashCode(row.body),
            mention: true,
          ),
          identifier: _readerKey(source),
        );
      } else if (live) {
        liveLine = null;
        _liveOrigin = row.line;
        _liveJump++;
      } else {
        suggestions = const [];
        _locateOffset(resume ? caret : row.offset);
      }
    });
    if (!editing && resume) _beginEdit(source, focusBody: true);
  }
}

class _BacklinkPicker extends StatefulWidget {
  const _BacklinkPicker({
    required this.title,
    required this.mentions,
    required this.menu,
  });
  final String title;
  final List<NoteMention> mentions;
  final Future<String?> Function(Offset, List<_LabMenuItem>) menu;
  @override
  State<_BacklinkPicker> createState() => _BacklinkPickerState();
}

String _sourcePath(NoteRef ref) {
  final names = <String>[];
  final list = ref.project['labFolders'];
  final folders = list is List
      ? {for (final f in list.whereType<JsonObject>()) f['id']: f}
      : const <Object?, JsonObject>{};
  final seen = <Object>{};
  var id = ref.note['folderId'];
  while (id != null && seen.add(id)) {
    final folder = folders[id];
    if (folder == null) break;
    names.add(folder['name']?.toString() ?? '');
    id = folder['parentId'];
  }
  return [ref.project['title'] ?? '', ...names.reversed].join(' / ');
}

class _BacklinkPickerState extends State<_BacklinkPicker> {
  final scroll = ScrollController();
  late final queryFocus = FocusNode(onKeyEvent: _key);
  final query = TextEditingController();
  Map<NoteRef, String> _paths() => {
    for (final ref in widget.mentions.map((m) => m.source).toSet())
      ref: _sourcePath(ref),
  };
  late Map<NoteRef, String> paths = _paths();
  late List<NoteMention> rows = widget.mentions;
  late int count = paths.length;

  // An autosave can refresh the link index while the picker has focus.
  // Keep the query and the actual paragraph selected, never just its index.
  @override
  void didUpdateWidget(_BacklinkPicker oldWidget) {
    super.didUpdateWidget(oldWidget);
    final selected = rows.isEmpty ? null : rows[active];
    paths = _paths();
    _applyFilter(query.text);
    if (selected != null) {
      final next = rows.indexWhere(selected.sameLocation);
      active = math.max(0, next);
      if (next < 0 && scroll.hasClients) {
        WidgetsBinding.instance.addPostFrameCallback((_) {
          if (mounted && scroll.hasClients && active == 0) scroll.jumpTo(0);
        });
      }
    }
  }

  int active = 0;
  bool closing = false;
  double extent = 72;

  @override
  void dispose() {
    query.dispose();
    queryFocus.dispose();
    scroll.dispose();
    super.dispose();
  }

  void _choose(NoteMention row, {bool separate = false}) {
    if (closing || !mounted || ModalRoute.isCurrentOf(context) != true) return;
    closing = true;
    Navigator.pop<_Choice>(context, (row: row, separate: separate));
  }

  Future<void> _menu(NoteMention row, Offset position) async {
    final result = await widget.menu(position, const [
      _LabMenuItem('open', 'К упоминанию'),
      _LabMenuItem('tab', 'Открыть в отдельной вкладке'),
    ]);
    if (result != null && mounted) _choose(row, separate: result == 'tab');
  }

  void _rowMenu(NoteMention row) {
    final box = FocusManager.instance.primaryFocus?.context?.findRenderObject();
    if (box is RenderBox) {
      _menu(row, box.localToGlobal(Offset(0, box.size.height)));
    }
  }

  KeyEventResult _key(FocusNode _, KeyEvent e) {
    if (e is KeyUpEvent || rows.isEmpty || !query.value.composing.isCollapsed) {
      return KeyEventResult.ignored;
    }
    final key = e.logicalKey, kb = HardwareKeyboard.instance;
    if (key == LogicalKeyboardKey.arrowDown ||
        key == LogicalKeyboardKey.arrowUp) {
      final i = (active + (key == LogicalKeyboardKey.arrowDown ? 1 : -1)).clamp(
        0,
        rows.length - 1,
      );
      setState(() => active = i);
      if (scroll.hasClients) {
        final p = scroll.position;
        final y = extent * i;
        final next = y < p.pixels
            ? y
            : math.max(p.pixels, y + extent - p.viewportDimension);
        scroll.jumpTo(next.clamp(0.0, p.maxScrollExtent));
      }
    } else if (key == LogicalKeyboardKey.contextMenu ||
        kb.isShiftPressed && key == LogicalKeyboardKey.f10) {
      if (e is KeyDownEvent) _rowMenu(rows[active]);
    } else if (key == LogicalKeyboardKey.enter ||
        key == LogicalKeyboardKey.numpadEnter) {
      if (e is KeyDownEvent) {
        _choose(rows[active], separate: kb.isControlPressed);
      }
    } else {
      return KeyEventResult.ignored;
    }
    return KeyEventResult.handled;
  }

  void _applyFilter(String value) {
    final q = labNorm(value.trim());
    active = 0;
    rows = q.isEmpty
        ? widget.mentions
        : widget.mentions
              .where(
                (m) => labNorm(
                  [
                    m.source.note['title'],
                    paths[m.source],
                    m.before + m.label + m.after,
                  ].join(' '),
                ).contains(q),
              )
              .toList();
    count = rows.map((r) => r.source).toSet().length;
  }

  void _filter(String value) {
    setState(() => _applyFilter(value));
    if (scroll.hasClients) scroll.jumpTo(0);
  }

  @override
  Widget build(BuildContext context) {
    final c = context.appearance.color;
    final size = MediaQuery.sizeOf(context);
    final empty = widget.mentions.isEmpty;
    final scale = MediaQuery.textScalerOf(context).scale(14);
    extent = math.max(76.0, scale * 4.5 + 16);
    return Dialog(
      alignment: Alignment.topCenter,
      backgroundColor: c(VectorColor.bg1),
      insetPadding: EdgeInsets.fromLTRB(20, size.height * .12, 20, 20),
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(10),
        side: BorderSide(color: c(VectorColor.stroke2)),
      ),
      clipBehavior: Clip.antiAlias,
      child: SizedBox(
        width: 570,
        height: math.min(
          size.height * .79,
          empty ? 195 : 148 + extent * widget.mentions.length.clamp(2, 6),
        ),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Padding(
              padding: const EdgeInsets.fromLTRB(18, 9, 8, 6),
              child: Row(
                children: [
                  VectorIcon(
                    Icons.subdirectory_arrow_left,
                    color: c(VectorColor.accent),
                    size: 18,
                  ),
                  const SizedBox(width: 9),
                  Expanded(
                    child: Text(
                      'Ссылки на «${widget.title}»',
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: TextStyle(
                        fontSize: 16,
                        fontWeight: FontWeight.w600,
                        color: c(VectorColor.text1),
                      ),
                    ),
                  ),
                  IconButton(
                    tooltip: 'Закрыть · Esc',
                    onPressed: () => Navigator.pop(context),
                    icon: const VectorIcon(Icons.close, size: 18),
                  ),
                ],
              ),
            ),
            if (!empty)
              Padding(
                padding: const EdgeInsets.fromLTRB(16, 0, 16, 10),
                child: TextField(
                  key: const ValueKey('backlink-query'),
                  autofocus: true,
                  focusNode: queryFocus,
                  controller: query,
                  style: TextStyle(fontSize: 14, color: c(VectorColor.text1)),
                  decoration: const InputDecoration(
                    isDense: true,
                    hintText: 'Заметка, проект, папка или фрагмент',
                    prefixIcon: VectorIcon(Icons.search, size: 16),
                    prefixIconConstraints: BoxConstraints.tightFor(width: 34),
                    contentPadding: EdgeInsets.symmetric(vertical: 8),
                  ),
                  onChanged: _filter,
                ),
              ),
            Expanded(
              child: rows.isEmpty
                  ? Center(
                      child: Padding(
                        padding: const EdgeInsets.all(18),
                        child: Text(
                          empty
                              ? 'В других заметках пока нет ссылок сюда.\nВведите [[ в тексте другой заметки и выберите эту заметку.'
                              : 'По этому фильтру ничего не найдено',
                          textAlign: TextAlign.center,
                          style: TextStyle(
                            fontSize: 14,
                            color: c(VectorColor.text2),
                          ),
                        ),
                      ),
                    )
                  : ListView.builder(
                      controller: scroll,
                      itemExtent: extent,
                      padding: const EdgeInsets.symmetric(horizontal: 8),
                      itemCount: rows.length,
                      itemBuilder: (_, i) => _row(i),
                    ),
            ),
            if (!empty && size.height >= 420)
              Container(
                padding: const EdgeInsets.symmetric(
                  horizontal: 18,
                  vertical: 10,
                ),
                decoration: BoxDecoration(
                  border: Border(
                    top: BorderSide(color: c(VectorColor.stroke2)),
                  ),
                  color: c(VectorColor.bg2),
                ),
                child: Row(
                  children: [
                    Expanded(
                      child: Semantics(
                        liveRegion: true,
                        child: Text(
                          'Заметок · $count    Абзацев · ${rows.length}',
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: TextStyle(
                            fontSize: 12,
                            color: c(VectorColor.text2),
                          ),
                        ),
                      ),
                    ),
                    if (size.width > 640 && scale <= 18)
                      Text(
                        'Ctrl+Enter  ·  В отдельной вкладке',
                        style: TextStyle(
                          fontSize: 12,
                          color: c(VectorColor.text3),
                        ),
                      ),
                  ],
                ),
              ),
          ],
        ),
      ),
    );
  }

  Widget _row(int i) {
    final row = rows[i], ref = row.source;
    final c = context.appearance.color;
    final title = ref.note['title']?.toString() ?? 'Без названия';
    final selected = active == i;
    return CallbackShortcuts(
      bindings: {
        const SingleActivator(LogicalKeyboardKey.f10, shift: true): () =>
            _rowMenu(row),
        const SingleActivator(LogicalKeyboardKey.contextMenu): () =>
            _rowMenu(row),
        const SingleActivator(LogicalKeyboardKey.enter, control: true): () =>
            _choose(row, separate: true),
      },
      child: Semantics(
        selected: selected,
        button: true,
        child: Material(
          color: selected ? c(VectorColor.accentSoft) : c(VectorColor.bg1),
          borderRadius: BorderRadius.circular(6),
          child: InkWell(
            key: ValueKey(('backlink', row.projectId, row.id, row.line)),
            borderRadius: BorderRadius.circular(6),
            onTap: () => _choose(row),
            onSecondaryTapDown: (e) => _menu(row, e.globalPosition),
            onFocusChange: (v) {
              if (v && mounted && active != i) setState(() => active = i);
            },
            child: Padding(
              padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 4),
              child: Row(
                children: [
                  Expanded(
                    child: Column(
                      mainAxisAlignment: MainAxisAlignment.center,
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Row(
                          children: [
                            Expanded(
                              child: Text(
                                title,
                                maxLines: 1,
                                overflow: TextOverflow.ellipsis,
                                style: TextStyle(
                                  color: c(VectorColor.text1),
                                  fontSize: 14,
                                  fontWeight: FontWeight.w600,
                                ),
                              ),
                            ),
                            Text(
                              'Строка ${row.line + 1}',
                              style: TextStyle(
                                fontSize: 11.5,
                                color: c(VectorColor.text3),
                              ),
                            ),
                          ],
                        ),
                        const SizedBox(height: 3),
                        Text.rich(
                          TextSpan(
                            children: [
                              TextSpan(text: row.before),
                              TextSpan(
                                text: row.label,
                                style: TextStyle(
                                  color: c(VectorColor.accent),
                                  fontWeight: FontWeight.w600,
                                ),
                              ),
                              TextSpan(text: row.after),
                            ],
                          ),
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: TextStyle(
                            fontSize: 13,
                            color: c(VectorColor.text1),
                          ),
                        ),
                        const SizedBox(height: 3),
                        Tooltip(
                          message: paths[ref],
                          child: Text(
                            paths[ref]!,
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: TextStyle(
                              fontSize: 12,
                              color: c(VectorColor.text3),
                            ),
                          ),
                        ),
                      ],
                    ),
                  ),
                  const SizedBox(width: 8),
                  IconButton(
                    tooltip: 'Открыть в отдельной вкладке · Ctrl+Enter',
                    onPressed: () => _choose(row, separate: true),
                    icon: VectorIcon(
                      Icons.open_in_new,
                      size: 16,
                      color: c(
                        selected ? VectorColor.accent : VectorColor.text3,
                      ),
                    ),
                  ),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }
}
