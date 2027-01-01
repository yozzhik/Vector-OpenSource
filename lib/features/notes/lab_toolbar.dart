part of 'project_notes.dart';

extension _LabToolbar on _ProjectNotesState {
  void _toggleFocusMode() {
    _refresh(() {
      _focusMode = !_focusMode;
      _drawer = false;
    });
    if (editing && !live) (lastEditorFocus ?? bodyFocus).requestFocus();
  }

  Widget _focusButton() => TextFieldTapRegion(
    child: _iconButton(
      tooltip: _focusMode ? 'Вернуть панели · F8' : 'Только документ · F8',
      icon: VectorIcon(
        _focusMode ? Icons.fullscreen_exit : Icons.fullscreen,
        size: 19,
      ),
      size: 30,
      onPressed: _toggleFocusMode,
    ),
  );

  Widget _focusToolbar(JsonObject note) {
    final path = [
      widget.project['title'],
      ..._parents(note).map((f) => f['name']),
      note['title'],
    ].join(' / ');
    return Padding(
      padding: EdgeInsets.symmetric(horizontal: _gutter, vertical: 4),
      child: Row(
        children: [
          _focusButton(),
          if (widget.capture?.returnLabel != null &&
              identical(widget.capture?.note, note))
            _captureBack(widget.capture!),
          const SizedBox(width: 8),
          Expanded(
            child: Tooltip(
              message: path,
              child: Text(
                path,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: TextStyle(
                  fontSize: 13,
                  color: _color(VectorColor.text2),
                ),
              ),
            ),
          ),
          if (editing)
            _labButton('Готово', primary: true, onPressed: _saveAndClose)
          else if (_canEditNote(note))
            _labButton(
              'Редактировать',
              pressed: true,
              icon: Icons.edit_outlined,
              onPressed: () => _beginEdit(note, focusBody: true),
            ),
        ],
      ),
    );
  }

  Widget _captureBack(LabCapture capture) {
    final label = capture.returnLabel;
    final button = _labButton(
      label ?? 'К мыслям',
      icon: Icons.arrow_back,
      onPressed: () => _backToIdeas(capture),
    );
    return label == null
        ? button
        : Tooltip(message: '$label · Alt+← вне поля ввода', child: button);
  }

  Future<void> _backToIdeas(LabCapture capture) async {
    if (!mounted || !_visible || !identical(widget.current, capture.note)) {
      return;
    }
    if (editing && (!await _flushDraft() || !mounted || !_draftMatches())) {
      return;
    }
    if (mounted &&
        _visible &&
        identical(widget.capture, capture) &&
        identical(widget.current, capture.note)) {
      capture.back();
    }
  }

  Widget _labToolbar(bool visible, JsonObject? note) {
    final color = _color;
    final materials = section == 0;
    final edit = editing && note != null && identical(editingNote, note);
    return Padding(
      padding: EdgeInsets.symmetric(horizontal: _gutter, vertical: 5),
      child: LayoutBuilder(
        builder: (context, box) {
          final navigation = <Widget>[
            if (materials && (!visible || _narrow)) ...[
              _iconButton(
                tooltip: 'Показать дерево',
                icon: const VectorIcon(Icons.view_sidebar_outlined, size: 17),
                onPressed: _showTree,
                size: 30,
              ),
              _iconButton(
                tooltip: 'Поиск в заметках',
                icon: const VectorIcon(Icons.search, size: 16),
                onPressed: _find,
                size: 30,
              ),
              _iconButton(
                tooltip: 'Новая заметка',
                icon: VectorIcon(
                  Icons.note_add_outlined,
                  size: 17,
                  color: color(VectorColor.accent),
                ),
                onPressed: _creatingNote || !_canWriteProject
                    ? null
                    : _createNote,
                size: 30,
              ),
              SizedBox(
                height: 18,
                child: VerticalDivider(
                  width: 18,
                  color: color(VectorColor.stroke2),
                ),
              ),
            ],
            Expanded(
              child: SingleChildScrollView(
                scrollDirection: Axis.horizontal,
                child: Row(
                  children: [
                    for (final (i, label) in [
                      'Материалы',
                      'Файлы',
                      'Карта связей',
                    ].indexed)
                      VectorTab(
                        kind: TabKind.compact,
                        selected: section == i,
                        height: 32,
                        padding: EdgeInsets.symmetric(
                          horizontal: _narrow ? 6 : 10,
                        ),
                        onTap: () {
                          if (section == i) return;
                          if (editing && section == 0) _flushDraft();
                          if (editing && i == 0 && !live) {
                            final note = editingNote;
                            WidgetsBinding.instance.addPostFrameCallback((_) {
                              if (mounted &&
                                  _visible &&
                                  editing &&
                                  section == 0 &&
                                  identical(editingNote, note)) {
                                (lastEditorFocus ?? bodyFocus).requestFocus();
                              }
                            });
                          }
                          _refresh(() {
                            section = i;
                            _drawer = false;
                          });
                        },
                        child: Text(
                          context.ui(label),
                          style: TextStyle(
                            fontSize: 13,
                            fontWeight: FontWeight.w600,
                            color: color(
                              section == i
                                  ? VectorColor.accent
                                  : VectorColor.text2,
                            ),
                          ),
                        ),
                      ),
                  ],
                ),
              ),
            ),
          ];
          final actions = <Widget>[
            if (materials &&
                note != null &&
                identical(widget.capture?.note, note))
              _captureBack(widget.capture!),
            if (materials &&
                note != null &&
                widget.pinNote != null &&
                _hasProject)
              _iconButton(
                tooltip: 'Добавить заметку в «Мои вкладки»',
                icon: const VectorIcon(Icons.bookmark_add_outlined, size: 17),
                size: 30,
                onPressed: () => widget.pinNote!(note),
              ),
            if (materials && note != null) _focusButton(),
            if (materials && !edit && widget.store != null)
              Tooltip(
                message: 'Импорт Markdown · Ctrl+Shift+I',
                child: _labButton(
                  'Импорт .md',
                  icon: _narrow ? null : Icons.file_download_outlined,
                  onPressed: _importMarkdown,
                  height: 28,
                ),
              ),
            if (materials && note != null && _returnToTask != null)
              _labButton(
                'К задаче',
                icon: Icons.arrow_back,
                onPressed: () {
                  final back = _returnToTask;
                  _refresh(() => _returnToTask = null);
                  back?.call();
                },
              ),
            if (materials && note != null)
              TextFieldTapRegion(
                child: _iconButton(
                  tooltip: 'Оглавление · Ctrl+Shift+O',
                  icon: const VectorIcon(Icons.toc_rounded, size: 20),
                  onPressed: () => _openOutline(note),
                  size: 30,
                ),
              ),
            if (materials && _panelAvailable)
              TextFieldTapRegion(
                child: KeyedSubtree(
                  key: const ValueKey('lab-tasks-toggle'),
                  child: _iconButton(
                    tooltip: _tasksOpen
                        ? 'Скрыть задачи проекта'
                        : 'Задачи проекта',
                    icon: VectorIcon(
                      Icons.checklist_rounded,
                      size: 20,
                      color: _tasksOpen
                          ? _color(VectorColor.accent)
                          : _color(VectorColor.text2),
                    ),
                    onPressed: () => _refresh(() {
                      _drawer = false;
                      _tasksOpen = !_tasksOpen;
                    }),
                    size: 30,
                  ),
                ),
              ),
            if (materials && edit && widget.showNoteTask != null)
              _selectionButton(),
            if (materials && edit && widget.store != null && !live)
              TextFieldTapRegion(
                child: _iconButton(
                  tooltip: 'Сравнить версии · Ctrl+Shift+H',
                  icon: const VectorIcon(Icons.history, size: 18),
                  onPressed: () => _openHistory(note),
                  size: 30,
                ),
              ),
            if (materials &&
                edit &&
                !live &&
                note['mdImport'] == null &&
                widget.store != null)
              _attachmentButton(),
            if (materials && note != null)
              if (edit)
                Tooltip(
                  message: 'Сохранить и завершить · Ctrl+Enter',
                  child: _labButton(
                    'Готово',
                    primary: true,
                    height: 28,
                    onPressed: _saveAndClose,
                  ),
                )
              else
                _readActions(note),
          ];
          // Reserve a usable section switcher even when long action labels
          // or large text would otherwise squeeze its viewport down to zero.
          final narrow =
              box.maxWidth <
              MediaQuery.textScalerOf(context).scale(13) *
                  (_returnToTask != null || widget.capture != null ? 65 : 54);
          if (narrow && actions.isNotEmpty) {
            return Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Row(children: navigation),
                const SizedBox(height: 3),
                SingleChildScrollView(
                  scrollDirection: Axis.horizontal,
                  reverse: true,
                  child: Row(mainAxisSize: MainAxisSize.min, children: actions),
                ),
              ],
            );
          }
          return Row(children: [...navigation, ...actions]);
        },
      ),
    );
  }

  List<JsonObject> _parents(JsonObject note) {
    final path = <JsonObject>[];
    final byId = {for (final f in folders) f['id']: f};
    final seen = <String>{};
    var parent = note['folderId'];
    while (parent is String && seen.add(parent)) {
      final f = byId[parent];
      if (f == null) break;
      path.add(f);
      parent = f['parentId'];
    }
    return path.reversed.toList();
  }

  Widget _locationBar(JsonObject note) {
    final path = _parents(note);
    final edit = editing && identical(editingNote, note);
    final location = [
      if (path.isEmpty || identical(widget.capture?.note, note))
        widget.project['title']?.toString() ?? 'Корень проекта',
      ...path.map((f) => f['name']),
    ].join('  /  ');
    final crumb = Tooltip(
      message:
          'Показать в дереве · ${[if (location.isNotEmpty) location, note['title']].join(' / ')}',
      child: InkWell(
        key: const ValueKey('lab-location'),
        onTap: () => _revealNote(note, path),
        child: Padding(
          padding: const EdgeInsets.symmetric(vertical: 4),
          child: Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              VectorIcon(
                path.isEmpty
                    ? Icons.description_outlined
                    : Icons.folder_outlined,
                size: 14,
                color: _color(VectorColor.text3),
              ),
              const SizedBox(width: 7),
              Flexible(
                child: Text.rich(
                  TextSpan(
                    text: location,
                    children: [
                      if (edit)
                        TextSpan(
                          text:
                              '${location.isEmpty ? '' : '  /  '}${note['title']}',
                          style: TextStyle(color: _color(VectorColor.text2)),
                        ),
                    ],
                  ),
                  style: TextStyle(
                    fontSize: 12,
                    color: _color(VectorColor.text3),
                  ),
                  overflow: TextOverflow.ellipsis,
                  maxLines: 1,
                ),
              ),
            ],
          ),
        ),
      ),
    );
    final withMode = LayoutBuilder(
      builder: (context, box) {
        if (box.maxWidth < MediaQuery.textScalerOf(context).scale(184)) {
          return crumb;
        }
        return Row(
          children: [
            Tooltip(
              message: 'Переключить чтение и редактор · Ctrl+E',
              child: InkWell(
                onTap: edit
                    ? _closeEditor
                    : _canEditNote(note)
                    ? () => _beginEdit(note, focusBody: true)
                    : null,
                borderRadius: BorderRadius.circular(4),
                child: Padding(
                  padding: const EdgeInsets.symmetric(
                    vertical: 5,
                    horizontal: 3,
                  ),
                  child: Row(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      VectorIcon(
                        edit ? Icons.edit_outlined : Icons.book_outlined,
                        size: 14,
                        color: _color(VectorColor.accent),
                      ),
                      const SizedBox(width: 5),
                      Text(
                        edit ? 'Редактор' : 'Чтение',
                        style: TextStyle(
                          fontSize: 12.5,
                          fontWeight: FontWeight.w600,
                          color: _color(VectorColor.text2),
                        ),
                      ),
                    ],
                  ),
                ),
              ),
            ),
            const SizedBox(width: 7),
            SizedBox(
              height: 14,
              child: VerticalDivider(
                width: 1,
                color: _color(VectorColor.stroke3),
              ),
            ),
            const SizedBox(width: 10),
            Expanded(child: crumb),
          ],
        );
      },
    );
    final tools = edit
        ? SingleChildScrollView(
            scrollDirection: Axis.horizontal,
            child: Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                DecoratedBox(
                  decoration: BoxDecoration(
                    color: _color(VectorColor.bg1),
                    borderRadius: BorderRadius.circular(7),
                    border: Border.all(color: _color(VectorColor.stroke2)),
                  ),
                  child: Padding(
                    padding: const EdgeInsets.all(2),
                    child: Row(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        for (final entry in [
                          ('Live Preview', live, _toggleLive),
                          ('Два окна', split, _toggleSplit),
                        ])
                          VectorTab(
                            kind: TabKind.compact,
                            selected: entry.$2,
                            height: 28,
                            padding: const EdgeInsets.symmetric(horizontal: 8),
                            onTap: entry.$3,
                            child: Text(
                              entry.$1,
                              style: TextStyle(
                                fontSize: 12.5,
                                fontWeight: FontWeight.w600,
                                color: _color(
                                  entry.$2
                                      ? VectorColor.accent
                                      : VectorColor.text2,
                                ),
                              ),
                            ),
                          ),
                      ],
                    ),
                  ),
                ),
                const SizedBox(width: 8),
                TextFieldTapRegion(child: WritingTools(onMark: _format)),
              ],
            ),
          )
        : null;
    return Padding(
      padding: EdgeInsets.fromLTRB(_gutter, 0, _gutter, edit ? 0 : 6),
      child: LayoutBuilder(
        builder: (_, box) {
          final backlinks = _backlinkButton(note);
          final locationRow = Row(
            children: [
              Expanded(child: withMode),
              backlinks,
            ],
          );
          if (tools == null) return locationRow;
          if (box.maxWidth < 795) {
            return Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [locationRow, tools],
            );
          }
          return Row(
            children: [
              Expanded(flex: 2, child: withMode),
              const SizedBox(width: 8),
              backlinks,
              const SizedBox(width: 8),
              Flexible(flex: 2, child: tools),
            ],
          );
        },
      ),
    );
  }

  Future<void> _revealNote(JsonObject note, List<JsonObject> path) async {
    final ids = path.map((f) => f['id']).toSet();
    if (closed.any(ids.contains)) {
      if (!_canWriteProject) {
        closed.removeWhere(ids.contains);
      } else {
        final before = closed.toList();
        final ok = await widget.commit(
          () => closed.removeWhere(ids.contains),
          () {
            closed
              ..clear()
              ..addAll(before);
          },
        );
        if (!ok || !mounted || !notes.contains(note)) return;
      }
    }
    searchCtrl.clear();
    _library = _LibraryView.tree;
    folder = _validFolder(note['folderId']);
    _showTree();
    _scrollToNote(note);
  }

  void _scrollToNote(JsonObject note) {
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted || !_treeScroll.hasClients || !notes.contains(note)) {
        return;
      }
      final index = rows.indexWhere((r) => identical(r.item, note));
      if (index < 0) return;
      final pos = _treeScroll.position;
      final y = index * _labRowHeight + 4;
      if (y < pos.pixels ||
          y + _labRowHeight > pos.pixels + pos.viewportDimension) {
        _treeScroll.jumpTo(
          (y - pos.viewportDimension / 2).clamp(0.0, pos.maxScrollExtent),
        );
      }
    });
  }
}
