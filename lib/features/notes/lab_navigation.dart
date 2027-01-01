part of 'project_notes.dart';

extension _LabNavigation on _ProjectNotesState {
  bool _labKey(KeyEvent event) {
    if (event is! KeyDownEvent ||
        !mounted ||
        !TickerMode.valuesOf(context).enabled ||
        ModalRoute.of(context)?.isCurrent != true ||
        renamingKey != null ||
        creatingFolder) {
      return false;
    }
    if (_tasksOpen &&
        !_focusMode &&
        section == 0 &&
        event.logicalKey == LogicalKeyboardKey.escape &&
        suggestions.isEmpty) {
      _dismissTasks();
      return true;
    }
    final kb = HardwareKeyboard.instance;
    if (kb.isControlPressed &&
        kb.isShiftPressed &&
        !kb.isAltPressed &&
        !kb.isMetaPressed &&
        event.logicalKey == LogicalKeyboardKey.keyU &&
        section == 0 &&
        editing &&
        !live &&
        editingNote?['mdImport'] == null &&
        widget.store != null) {
      _attachFiles();
      return true;
    }
    if (kb.isControlPressed &&
        kb.isShiftPressed &&
        !kb.isAltPressed &&
        !kb.isMetaPressed &&
        event.logicalKey == LogicalKeyboardKey.keyB &&
        section == 0 &&
        widget.current != null) {
      _openBacklinks(widget.current!);
      return true;
    }
    if (_matches != null &&
        editing &&
        !live &&
        section == 0 &&
        !searchFocus.hasFocus &&
        !_drawer &&
        !kb.isControlPressed &&
        !kb.isMetaPressed &&
        !kb.isAltPressed) {
      if (event.logicalKey == LogicalKeyboardKey.f3) {
        _advanceMatch(kb.isShiftPressed ? -1 : 1);
        return true;
      }
      if (event.logicalKey == LogicalKeyboardKey.escape &&
          suggestions.isEmpty) {
        _closeMatches();
        return true;
      }
    }
    if (kb.isControlPressed &&
        kb.isShiftPressed &&
        !kb.isAltPressed &&
        !kb.isMetaPressed &&
        event.logicalKey == LogicalKeyboardKey.keyO &&
        section == 0 &&
        widget.current != null) {
      _openOutline(widget.current!);
      return true;
    }
    if (kb.isControlPressed &&
        kb.isShiftPressed &&
        !kb.isAltPressed &&
        !kb.isMetaPressed &&
        event.logicalKey == LogicalKeyboardKey.keyI &&
        section == 0 &&
        !editing &&
        widget.store != null) {
      _importMarkdown();
      return true;
    }
    if (kb.isControlPressed &&
        kb.isShiftPressed &&
        !kb.isAltPressed &&
        !kb.isMetaPressed &&
        event.logicalKey == LogicalKeyboardKey.keyH &&
        section == 0 &&
        widget.current != null &&
        widget.store != null) {
      _openHistory(widget.current!);
      return true;
    }
    if (kb.isAltPressed || kb.isMetaPressed || kb.isShiftPressed) return false;
    if (!kb.isControlPressed) {
      if (event.logicalKey == LogicalKeyboardKey.f8 &&
          section == 0 &&
          widget.current != null) {
        _toggleFocusMode();
        return true;
      }
      if (event.logicalKey == LogicalKeyboardKey.escape &&
          _focusMode &&
          suggestions.isEmpty &&
          _matches == null &&
          !searchFocus.hasFocus) {
        _toggleFocusMode();
        return true;
      }
      if (event.logicalKey == LogicalKeyboardKey.escape &&
          _drawer &&
          _narrow &&
          !searchFocus.hasFocus) {
        _leaveTree();
        return true;
      }
      return false;
    }
    switch (event.logicalKey) {
      case LogicalKeyboardKey.keyS:
        if (!editing || section != 0 || searchFocus.hasFocus) return false;
        _flushDraft();
        return true;
      case LogicalKeyboardKey.keyF:
        _find();
        return true;
      case LogicalKeyboardKey.keyN:
        _createNote();
        return true;
      case LogicalKeyboardKey.keyE:
        if (section != 0 || widget.current == null) return false;
        if (_drawer) _refresh(() => _drawer = false);
        if (editing) {
          _closeEditor();
        } else {
          _beginEdit(widget.current!, focusBody: true);
        }
        return true;
      default:
        return false;
    }
  }

  void _find() {
    _refresh(() {
      _focusMode = false;
      section = 0;
      if (_narrow) {
        _drawer = true;
      } else {
        _folded = false;
        _rememberLayout();
      }
    });
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted || !TickerMode.valuesOf(context).enabled) return;
      searchFocus.requestFocus();
      searchCtrl.selection = TextSelection(
        baseOffset: 0,
        extentOffset: searchCtrl.text.length,
      );
    });
  }

  void _showTree() {
    _refresh(() {
      _focusMode = false;
      if (_narrow) {
        _drawer = true;
      } else {
        _folded = false;
        _rememberLayout();
      }
    });
  }

  void _leaveTree({bool hide = false}) {
    searchFocus.unfocus();
    if (_drawer || hide) {
      _refresh(() {
        _drawer = false;
        if (hide && !_narrow) {
          _folded = true;
          _rememberLayout();
        }
      });
    }
    final note = editingNote;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted ||
          !_visible ||
          !editing ||
          editingNote != note ||
          _drawer ||
          section != 0 ||
          live) {
        return;
      }
      (lastEditorFocus ?? bodyFocus).requestFocus();
    });
  }

  Widget _workspace(NoteLinks links) {
    final color = _color;
    final note = widget.current;
    return Material(
      color: color(VectorColor.bg1),
      child: LayoutBuilder(
        builder: (_, bounds) {
          final narrow = bounds.maxWidth < 800;
          if (narrow != _narrow) {
            // A search in progress follows the tree across its dock threshold.
            if (!narrow && _drawer) _folded = false;
            _drawer = narrow && searchFocus.hasFocus;
            _narrow = narrow;
          }
          final maxPanel = math.max(
            212.0,
            math.min(440.0, bounds.maxWidth - 540),
          );
          final focused = _focusMode && section == 0 && note != null;
          final visible =
              !focused &&
              (widget.projectHeader != null || section == 0) &&
              (_narrow ? _drawer && section == 0 : !_folded);
          final inset = _gutter;
          final doc = switch (section) {
            1 => LabFiles(
              store: widget.store,
              project: widget.project,
              folder: _validFolder(folder),
              nextOrder: () => _nextOrder(_validFolder(folder)),
              commit: widget.commit,
            ),
            2 => LabGraph(
              project: widget.project,
              links: links,
              open: (target) {
                _refresh(() => section = 0);
                _activateTarget(target);
              },
            ),
            _ =>
              note == null
                  ? _emptyDocument()
                  : editing && identical(editingNote, note)
                  ? _editorView(note, links)
                  : _readingPage(note, links),
          };
          final hideHeader =
              focused ||
              bounds.maxHeight < 380 ||
              (section == 0 && editing && bounds.maxHeight < 500);
          final main = Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              if (widget.projectHeader != null && !hideHeader)
                Container(
                  decoration: BoxDecoration(
                    border: Border(
                      bottom: BorderSide(color: color(VectorColor.stroke1)),
                    ),
                  ),
                  padding: EdgeInsets.fromLTRB(
                    inset,
                    bounds.maxHeight > 720 ? 22 : 4,
                    inset,
                    0,
                  ),
                  child: widget.projectHeader,
                ),
              DecoratedBox(
                decoration: BoxDecoration(
                  color: color(VectorColor.bg1),
                  border: Border(
                    bottom: BorderSide(color: color(VectorColor.stroke2)),
                  ),
                ),
                child: focused
                    ? _focusToolbar(note)
                    : _labToolbar(visible, note),
              ),
              if (!focused && section == 0 && note != null) _locationBar(note),
              if (section == 0 &&
                  note != null &&
                  note['id'] is String &&
                  widget.project['id'] is String)
                Padding(
                  padding: EdgeInsets.symmetric(horizontal: inset),
                  child: _resumeNote(note),
                ),
              Expanded(
                child: section == 0
                    ? note != null && !editing
                          ? doc
                          : Align(
                              alignment: Alignment.topCenter,
                              child: SizedBox(
                                key: const ValueKey('note-text-column'),
                                height: double.infinity,
                                // A split view needs the entire available width for its two panes.
                                width: editing && split
                                    ? double.infinity
                                    : context.appearance.editorWidth,
                                child: doc,
                              ),
                            )
                    : Padding(
                        padding: EdgeInsets.fromLTRB(inset, 12, inset, 0),
                        child: doc,
                      ),
              ),
            ],
          );
          // A single editor stays mounted during resizing and during the slide.
          // No cross-fade between controllers that could both accept an edit.
          final tree = Material(
            color: color(VectorColor.bg1),
            child: DecoratedBox(
              decoration: BoxDecoration(
                border: Border(
                  right: BorderSide(color: color(VectorColor.stroke2)),
                ),
              ),
              child: _notesPanel(context),
            ),
          );
          Positioned panel(double progress, double panelWidth, bool obscured) =>
              Positioned(
                key: const ValueKey('lab-tree-pane'),
                left: (progress - 1) * panelWidth,
                top: 0,
                bottom: 0,
                width: panelWidth,
                child: ExcludeFocus(
                  excluding: !visible || obscured,
                  child: IgnorePointer(
                    ignoring: !visible,
                    child: RepaintBoundary(child: tree),
                  ),
                ),
              );
          return TweenAnimationBuilder<double>(
            tween: Tween(end: visible ? 1.0 : 0.0),
            curve: Curves.easeOutCubic,
            duration: _narrow ? _motion : Duration.zero,
            child: main,
            builder: (_, progress, content) => ValueListenableBuilder<double>(
              valueListenable: _panelWidth,
              builder: (_, value, _) {
                final panelWidth = _narrow
                    ? math.min(310.0, bounds.maxWidth * .86)
                    : value.clamp(212.0, maxPanel);
                final left = _narrow || !visible ? 0.0 : panelWidth;
                final tasks =
                    _tasksOpen &&
                    !focused &&
                    section == 0 &&
                    _panelAvailable &&
                    !(_narrow && visible);
                final floating = tasks && bounds.maxWidth - left < 840;
                final side = math.min(286.0, bounds.maxWidth);
                return Stack(
                  fit: StackFit.expand,
                  children: [
                    if (!_narrow && (visible || progress > 0))
                      panel(progress, panelWidth, floating),
                    Positioned.fill(
                      key: const ValueKey('lab-document'),
                      // Only slide the drawer. Reflow long documents once for a dock change.
                      left: left,
                      right: tasks && !floating ? side : 0,
                      child: ExcludeFocus(
                        excluding: floating || _narrow && visible,
                        child: RepaintBoundary(child: content!),
                      ),
                    ),
                    if (floating)
                      Positioned.fill(
                        child: ModalBarrier(
                          color: Colors.black.withValues(alpha: .28),
                          onDismiss: _dismissTasks,
                          semanticsLabel: 'Закрыть список задач',
                        ),
                      ),
                    if (tasks)
                      Positioned(
                        top: 0,
                        bottom: 0,
                        right: 0,
                        width: side,
                        child: _projectTaskPane(floating),
                      ),
                    if (_narrow && visible)
                      Positioned.fill(
                        child: GestureDetector(
                          onTap: _leaveTree,
                          child: ColoredBox(
                            color: Colors.black.withValues(
                              alpha: .38 * progress,
                            ),
                          ),
                        ),
                      ),
                    if (_narrow && (visible || progress > 0))
                      panel(progress, panelWidth, false),
                    if (!floating && !_narrow && visible && progress == 1)
                      Positioned(
                        left: panelWidth - 3,
                        top: 0,
                        bottom: 0,
                        width: 6,
                        child: _LabHover(
                          builder: (hover) => MouseRegion(
                            cursor: SystemMouseCursors.resizeColumn,
                            child: GestureDetector(
                              key: const ValueKey('lab-resize'),
                              behavior: HitTestBehavior.opaque,
                              onDoubleTap: () => _setPanelWidth(_labPaneWidth),
                              onHorizontalDragEnd: (_) => _rememberLayout(),
                              onHorizontalDragCancel: _rememberLayout,
                              onHorizontalDragUpdate: (d) =>
                                  _panelWidth.value = (panelWidth + d.delta.dx)
                                      .clamp(212.0, maxPanel),
                              child: Center(
                                child: AnimatedContainer(
                                  width: 2,
                                  duration: _motion,
                                  color: hover
                                      ? color(VectorColor.accentLine)
                                      : Colors.transparent,
                                ),
                              ),
                            ),
                          ),
                        ),
                      ),
                  ],
                );
              },
            ),
          );
        },
      ),
    );
  }

  KeyEventResult _searchKey(FocusNode _, KeyEvent event) {
    if (event is KeyUpEvent || !searchCtrl.value.composing.isCollapsed) {
      return KeyEventResult.ignored;
    }
    final key = event.logicalKey;
    if (key == LogicalKeyboardKey.escape) {
      if (searchCtrl.text.isNotEmpty) {
        searchCtrl.clear();
      } else {
        _leaveTree();
      }
      return KeyEventResult.handled;
    }
    if (searchCtrl.text.trim().isEmpty) return KeyEventResult.ignored;
    final kb = HardwareKeyboard.instance;
    if (_hits.isEmpty) {
      if (kb.isControlPressed && key == LogicalKeyboardKey.enter) {
        if (event is KeyDownEvent) _createFromSearch();
        return KeyEventResult.handled;
      }
      return KeyEventResult.ignored;
    }
    final hit = _hits[_hitIndex.value.clamp(0, _hits.length - 1)];
    if (key == LogicalKeyboardKey.contextMenu ||
        key == LogicalKeyboardKey.f10 && kb.isShiftPressed) {
      if (event is KeyDownEvent) {
        final box = searchFocus.context?.findRenderObject();
        if (box is RenderBox) {
          _searchMenu(hit, box.localToGlobal(Offset(0, box.size.height)));
        }
      }
      return KeyEventResult.handled;
    }
    if (key == LogicalKeyboardKey.enter ||
        key == LogicalKeyboardKey.numpadEnter) {
      if (event is KeyDownEvent) {
        _chooseHit(hit, edit: kb.isControlPressed);
      }
      return KeyEventResult.handled;
    }
    if (key != LogicalKeyboardKey.arrowDown &&
        key != LogicalKeyboardKey.arrowUp) {
      return KeyEventResult.ignored;
    }
    final next =
        (_hitIndex.value + (key == LogicalKeyboardKey.arrowDown ? 1 : -1))
            .clamp(0, _hits.length - 1);
    _focusHit(next);
    return KeyEventResult.handled;
  }

  void _focusHit(int next) {
    _hitIndex.value = next;
    if (_hitScroll.hasClients) {
      final pos = _hitScroll.position;
      final y = 5 + next * _hitHeight;
      final target = y < pos.pixels
          ? y
          : math.max(pos.pixels, y + _hitHeight - pos.viewportDimension);
      _hitScroll.jumpTo(target.clamp(0.0, pos.maxScrollExtent));
    }
  }

  void _searchChanged() {
    if (_lastQuery == searchCtrl.text) return;
    _lastQuery = searchCtrl.text;
    _hits = const [];
    _emptyQuery = null;
    if (_hitIndex.value != 0) _hitIndex.value = 0;
    if (_hitScroll.hasClients && _hitScroll.offset != 0) _hitScroll.jumpTo(0);
  }

  Widget _findField() {
    final color = _color;
    return ListenableBuilder(
      listenable: Listenable.merge([searchFocus, searchCtrl]),
      builder: (_, child) => AnimatedContainer(
        duration: _motion,
        curve: Curves.easeOutCubic,
        height: 32,
        padding: const EdgeInsets.only(left: 9, right: 3),
        decoration: BoxDecoration(
          borderRadius: BorderRadius.circular(4),
          border: Border.all(
            color: color(
              searchFocus.hasFocus
                  ? VectorColor.accentLine
                  : VectorColor.stroke2,
            ),
          ),
          color: color(VectorColor.bg1),
        ),
        child: Row(
          children: [
            VectorIcon(
              Icons.search,
              size: 15,
              color: color(
                searchFocus.hasFocus ? VectorColor.accent : VectorColor.text3,
              ),
            ),
            const SizedBox(width: 8),
            Expanded(child: child!),
            if (searchCtrl.text.isNotEmpty)
              _iconButton(
                tooltip: 'Очистить поиск',
                icon: const VectorIcon(Icons.close, size: 14),
                onPressed: () {
                  searchCtrl.clear();
                  searchFocus.requestFocus();
                },
              )
            else if (!searchFocus.hasFocus)
              Padding(
                padding: const EdgeInsets.only(right: 6),
                child: Text(
                  'Ctrl+F',
                  style: TextStyle(
                    fontSize: 11,
                    color: color(VectorColor.text4),
                  ),
                ),
              ),
          ],
        ),
      ),
      child: TextField(
        key: const ValueKey('lab-find'),
        controller: searchCtrl,
        selectAllOnFocus: false,
        focusNode: searchFocus,
        style: TextStyle(fontSize: 13, color: color(VectorColor.text1)),
        decoration: InputDecoration.collapsed(
          hintText: 'Поиск в заметках',
          hintStyle: TextStyle(fontSize: 13, color: color(VectorColor.text3)),
        ),
      ),
    );
  }
}
