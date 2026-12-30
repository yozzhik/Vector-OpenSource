part of 'project_notes.dart';

extension _LabEditor on _ProjectNotesState {
  void _beginEdit(
    JsonObject note, {
    bool focusTitle = false,
    bool focusBody = false,
  }) {
    if (!_canEditNote(note)) {
      _notify('Заметка недоступна для редактирования.');
      return;
    }
    _matches = null;
    final anchor = focusBody ? _readerAnchor(note) : null;
    _refresh(() {
      _holdQuoteDraft = false;
      editing = true;
      _history = NoteHistory();
      editingNote = note;
      titleCtrl.text = note['title']?.toString() ?? '';
      bodyCtrl.text = note['body']?.toString() ?? '';
      if (anchor != null && anchor.atStart) {
        bodyCtrl.selection = TextSelection.collapsed(offset: anchor.offset);
      }
      live = false;
      split = false;
      liveLine = null;
      suggestions = const [];
      status = _labStatusAuto;
    });
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted) return;
      if (focusTitle) {
        titleFocus.requestFocus();
        titleCtrl.selection = TextSelection(
          baseOffset: 0,
          extentOffset: titleCtrl.text.length,
        );
      } else if (focusBody) {
        bodyFocus.requestFocus();
        if (anchor != null && anchor.atStart && identical(editingNote, note)) {
          _locateOffset(anchor.offset);
        }
      }
    });
  }

  Future<void> _createNote({String? initialTitle}) async {
    if (_creatingNote || !_canCreateHere) return;
    _refresh(() => _creatingNote = true);
    try {
      await _createInFolder(initialTitle);
    } finally {
      if (mounted) _refresh(() => _creatingNote = false);
    }
  }

  Future<void> _createInFolder(String? initialTitle) async {
    final project = widget.project;
    final document = widget.store?.document;
    final space = document?.data['activeWs'];
    final parent = _validFolder(folder);
    bool available() =>
        mounted &&
        _visible &&
        _canCreateHere &&
        identical(project, widget.project) &&
        identical(document, widget.store?.document) &&
        space == document?.data['activeWs'] &&
        _validFolder(folder) == parent;
    final request = ++_switchRequest;
    if (editing) {
      if (!await _flushDraft() ||
          !mounted ||
          request != _switchRequest ||
          !_draftMatches()) {
        return;
      }
      _cancelTimers();
    }
    if (!available() ||
        initialTitle != null &&
            (!_canCreateTitle(initialTitle) ||
                initialTitle != searchCtrl.text.trim() ||
                NoteQuery(initialTitle).search(notes).isNotEmpty)) {
      return;
    }
    final siblings = _fallbackEntries(parent);
    final oldOrders = {
      for (final e in siblings)
        e.item: (
          had: e.item.containsKey('labOrder'),
          value: e.item['labOrder'],
        ),
    };
    final wasClosed = parent != null && closed.contains(parent);
    final now = DateTime.now().millisecondsSinceEpoch;
    final note = <String, dynamic>{
      'id': newEntityId('n'),
      'title': initialTitle ?? 'Новая заметка',
      'body': '',
      'updated': now,
      'created': now,
      'pinned': false,
      'folderId': parent,
    };
    final ok = await widget.commit(
      () {
        _ensureManualOrders(siblings);
        note['labOrder'] = _orderAfter(siblings);
        if (wasClosed) closed.remove(parent);
        notes.add(note);
      },
      () {
        notes.remove(note);
        if (wasClosed && !closed.contains(parent)) closed.add(parent);
        for (final e in oldOrders.entries) {
          if (e.value.had) {
            e.key['labOrder'] = e.value.value;
          } else {
            e.key.remove('labOrder');
          }
        }
      },
    );
    if (!ok ||
        !available() ||
        request != _switchRequest ||
        !_canEditNote(note)) {
      return;
    }
    // The old editor stays interactive while the new file is being written.
    // Never replace a draft (or a later navigation) that arrived meanwhile.
    if (editing && !_draftMatches()) {
      if (!await _flushDraft() ||
          !mounted ||
          request != _switchRequest ||
          !_draftMatches()) {
        return;
      }
    }
    searchCtrl.clear();
    _library = _LibraryView.tree;
    section = 0;
    _drawer = false;
    _beginEdit(
      note,
      focusTitle: initialTitle == null,
      focusBody: initialTitle != null,
    );
    widget.select(note['id'] as String);
    _scrollToNote(note);
  }

  Future<void> _togglePin() async {
    final note = widget.current;
    if (note != null) await _pinNote(note);
  }

  Future<void> _pinNote(JsonObject note) async {
    if (!_canEditNote(note)) return;
    final before = note['pinned'];
    await widget.commit(
      () => note['pinned'] = before != true,
      () => note['pinned'] = before,
    );
  }

  void _cancelTimers() {
    saveTimer?.cancel();
    suggestTimer?.cancel();
    saveTimer = null;
    suggestTimer = null;
  }

  void _onTitleFocus() {
    if (titleFocus.hasFocus) lastEditorFocus = titleFocus;
    if (!titleFocus.hasFocus && editing && !_pickingLocation) _flushDraft();
  }

  void _onBodyFocus() {
    if (bodyFocus.hasFocus) lastEditorFocus = bodyFocus;
    if (!bodyFocus.hasFocus &&
        editing &&
        !_pickingLocation &&
        !_reviewing &&
        !_holdQuoteDraft) {
      _flushDraft();
    }
  }

  void _onLiveFocus() {
    if (!liveFocus.hasFocus &&
        liveLine != null &&
        mounted &&
        !_pickingLocation &&
        !_reviewing) {
      _refresh(() {
        final origin = _liveOrigin;
        if (origin != null && liveLine! < origin) {
          _liveOrigin = origin + _liveSpan - 1;
        }
        liveLine = null;
      });
    }
  }

  DraftTarget _target(JsonObject note) => draftTarget(
    DraftKind.note,
    project: widget.project['id'],
    id: note['id'],
  );

  Widget _resumeNote(JsonObject note) => RecoveryStrip(
    book: widget.store?.recovery,
    owner: note,
    target: _target(note),
    available: () =>
        !editing && _canEditNote(note) && identical(note, widget.current),
    restore: (item) {
      _beginEdit(note);
      titleCtrl.text = item.title ?? '';
      bodyCtrl.value = resumedValue(item);
      _refresh(() => status = 'Черновик');
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (!mounted || !identical(editingNote, note)) return;
        bodyFocus.requestFocus();
        _locateOffset(bodyCtrl.selection.extentOffset);
      });
    },
  );

  void _markTyping() {
    final note = editingNote;
    final book = widget.store?.recovery;
    if (book != null && note != null && _canEditNote(note)) {
      if (_draftMatches()) {
        book.finish(note);
      } else {
        book.stage(
          note,
          _target(note),
          bodyCtrl.text,
          title: titleCtrl.text,
          offset: bodyCtrl.selection.extentOffset,
        );
      }
    }
    _holdQuoteDraft = false;
    saveTimer?.cancel();
    if (mounted && status != 'Сохранение…') {
      _refresh(() => status = 'Сохранение…');
    }
    saveTimer = Timer(const Duration(seconds: 1), () {
      if (mounted) _flushDraft();
    });
  }

  void _onBodyInput() {
    _markTyping();
    _scheduleSuggestions();
  }

  void _scheduleSuggestions() {
    suggestTimer?.cancel();
    suggestTimer = Timer(const Duration(milliseconds: 120), _updateSuggestions);
  }

  void _updateSuggestions() {
    if (!mounted) return;
    final text = bodyCtrl.text;
    final selection = bodyCtrl.selection;
    final end = selection.isValid && selection.baseOffset >= 0
        ? selection.baseOffset.clamp(0, text.length)
        : text.length;
    final start = end >= 2 ? text.lastIndexOf('[[', end - 2) : -1;
    var next = const <LabTarget>[];
    var validStart = -1;
    if (start >= 0) {
      final q = text.substring(start + 2, end);
      if (!q.contains(']') && !q.contains('\n')) {
        validStart = start;
        final links = _workspaceLinks();
        next = links
            .targetsFrom(widget.project)
            .where((t) => labNorm(t.title).contains(labNorm(q)))
            .take(8)
            .toList();
      }
    }
    final same =
        end == suggestEnd &&
        validStart == suggestStart &&
        next.length == suggestions.length &&
        next.every((t) => suggestions.any((s) => s.key == t.key));
    if (same || validStart < 0 && suggestStart < 0 && suggestions.isEmpty) {
      return;
    }
    _refresh(() {
      _choice = 0;
      suggestStart = validStart;
      suggestEnd = end;
      suggestions = next;
    });
  }

  KeyEventResult _suggestionKey(FocusNode _, KeyEvent event) {
    final kb = HardwareKeyboard.instance;
    if (event is KeyUpEvent ||
        !editing ||
        suggestions.isEmpty ||
        !bodyCtrl.value.composing.isCollapsed ||
        kb.isControlPressed ||
        kb.isShiftPressed ||
        kb.isAltPressed) {
      return KeyEventResult.ignored;
    }
    final key = event.logicalKey;
    if (key == LogicalKeyboardKey.escape) {
      suggestTimer?.cancel();
      _refresh(() => suggestions = const []);
      return KeyEventResult.handled;
    }
    if (key == LogicalKeyboardKey.enter ||
        key == LogicalKeyboardKey.tab ||
        key == LogicalKeyboardKey.numpadEnter) {
      if (event is KeyDownEvent) {
        _insertSuggestion(suggestions[_choice]);
      }
      return KeyEventResult.handled;
    }
    if (key != LogicalKeyboardKey.arrowDown &&
        key != LogicalKeyboardKey.arrowUp) {
      return KeyEventResult.ignored;
    }
    _refresh(
      () => _choice =
          (_choice + (key == LogicalKeyboardKey.arrowDown ? 1 : -1)) %
          suggestions.length,
    );
    WidgetsBinding.instance.addPostFrameCallback((_) {
      final ctx = _chosenLink.currentContext;
      if (ctx != null && mounted) {
        Scrollable.ensureVisible(
          ctx,
          alignment: .5,
          duration: _motion,
          curve: Curves.easeOutCubic,
        );
      }
    });
    return KeyEventResult.handled;
  }

  String _targetLabel(LabTarget t) {
    final type = switch (t.type) {
      LabTargetType.note => 'Заметка',
      LabTargetType.project => 'Проект',
      LabTargetType.stage => 'Этап',
      LabTargetType.task => 'Задача',
      LabTargetType.file => 'Файл',
    };
    final source = identical(t.project, widget.project)
        ? ''
        : ' · ${t.project['title']}';
    return '$type · ${t.title}$source';
  }

  void _insertSuggestion(LabTarget target) {
    if (!_canWriteProject || !_workspaceLinks().containsTarget(target)) {
      _refresh(() => suggestions = const []);
      _notify('Объект удалён или больше недоступен');
      return;
    }
    final text = bodyCtrl.text;
    final selection = bodyCtrl.selection;
    var end = selection.isValid ? selection.extentOffset : text.length;
    final start = end >= 2 ? text.lastIndexOf('[[', end - 2) : -1;
    if (start < 0 ||
        start != suggestStart ||
        !selection.isCollapsed ||
        text.substring(start + 2, end).contains(RegExp(r'[\]\n]'))) {
      _refresh(() => suggestions = const []);
      return;
    }
    if (text.startsWith(']]', end)) end += 2;
    suggestTimer?.cancel();
    final title = target.title.replaceAll(RegExp(r'[\]|]'), '');
    final qualified =
        target.type == LabTargetType.stage ||
        target.type == LabTargetType.note &&
            (!identical(target.project, widget.project) ||
                widget.projects.any(
                  (p) =>
                      !identical(p, widget.project) &&
                      (p['notes'] as List? ?? const []).any(
                        (n) => n['id'] == target.id,
                      ),
                ));
    final address = qualified
        ? qualifiedLabId(target)
        : '${target.type.name}:${target.id}';
    final insert = '[[$address|$title]]';
    final next = text.replaceRange(start, end, insert);
    bodyCtrl.value = TextEditingValue(
      text: next,
      selection: TextSelection.collapsed(offset: start + insert.length),
    );
    _refresh(() => suggestions = const []);
    _onBodyInput();
    bodyFocus.requestFocus();
  }

  void _liveChanged(int index, String value) {
    final lines = bodyCtrl.text.split('\n');
    while (lines.length <= index) {
      lines.add('');
    }
    // Replace the entire edited range, including any previously pasted lines.
    final replacement = value.split('\n');
    lines.replaceRange(
      index,
      math.min(index + _liveSpan, lines.length),
      replacement,
    );
    final changedHeight = _liveSpan != replacement.length;
    _liveSpan = replacement.length;
    bodyCtrl.value = TextEditingValue(text: lines.join('\n'));
    if (changedHeight) _refresh();
    _markTyping();
  }

  void _editLiveLine(int index) {
    final lines = bodyCtrl.text.split('\n');
    if (index < 0 || index >= lines.length) return;
    liveCtrl.value = TextEditingValue(
      text: lines[index],
      selection: TextSelection.collapsed(offset: lines[index].length),
    );
    _liveSpan = 1;
    _refresh(() => liveLine = index);
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted) liveFocus.requestFocus();
    });
  }

  void _toggleLive() {
    _refresh(() {
      if (!live) {
        _liveOrigin = _firstVisibleLine();
        live = true;
        split = false;
        liveLine = null;
        suggestions = const [];
      } else {
        _restoreTextScroll();
        live = false;
        liveLine = null;
      }
    });
  }

  // With no movement keep the exact saved position in the text editor.
  // After scrolling, transfer progress across different Markdown heights.
  void _restoreTextScroll() {
    if (!_liveScroll.hasClients) return;
    final p = _liveScroll.position;
    if (p.pixels == 0 || p.maxScrollExtent == p.minScrollExtent) return;
    final fromTop = p.axisDirection == AxisDirection.up
        ? p.extentAfter
        : p.extentBefore;
    final fraction = fromTop / (p.extentBefore + p.extentAfter);
    final note = editingNote;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted ||
          !_editScroll.hasClients ||
          !identical(note, editingNote)) {
        return;
      }
      final target = _editScroll.position;
      target.jumpTo(target.maxScrollExtent * fraction);
    });
  }

  void _toggleSplit() {
    // The same pixel offset names a different line when wrapping changes.
    // Preserve the text under the viewport centre, including in a long line.
    final position = _editScroll.hasClients ? _editScroll.position : null;
    // The viewport may already have clamped its offset during reflow.
    final previousPixels = position?.pixels ?? 0;
    // Live Preview detaches the ordinary field. Its old focus context
    // cannot be used to resolve ancestors during that transition.
    final editor = position == null || live
        ? null
        : bodyFocus.context?.findAncestorStateOfType<EditableTextState>();
    final viewport = position?.context.notificationContext?.findRenderObject();
    final atEnd =
        position != null &&
        position.extentBefore > 0 &&
        position.extentAfter <= 28;
    final anchor =
        position != null &&
            position.extentBefore > 0 &&
            !atEnd &&
            editor != null &&
            viewport is RenderBox
        ? editor.renderEditable.getPositionForPoint(
            viewport.localToGlobal(viewport.size.center(Offset.zero)),
          )
        : null;
    final before = anchor == null
        ? null
        : editor!.renderEditable.getLocalRectForCaret(anchor).top;
    final wantTitle = titleFocus.hasFocus;
    _refresh(() {
      if (live) {
        live = false;
        liveLine = null;
      }
      split = !split;
      suggestions = const [];
    });
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted || !editing || live) return;
      if (!wantTitle) bodyFocus.requestFocus();
      if (position == null ||
          !_editScroll.hasClients ||
          _editScroll.position != position) {
        return;
      }
      if (atEnd) {
        position.jumpTo(position.maxScrollExtent);
      } else if (anchor != null &&
          before != null &&
          editor!.mounted &&
          anchor.offset <= bodyCtrl.text.length) {
        final dy =
            editor.renderEditable.getLocalRectForCaret(anchor).top - before;
        if (dy.abs() > 0.5) {
          position.jumpTo(
            (previousPixels + dy).clamp(0, position.maxScrollExtent),
          );
        }
      }
    });
  }

  void _format(String mark) {
    if (live) {
      _refresh(() {
        live = false;
        liveLine = null;
      });
    }
    final text = bodyCtrl.text;
    final selection = bodyCtrl.selection;
    var start = selection.isValid ? selection.start : text.length;
    var end = selection.isValid ? selection.end : start;
    start = start.clamp(0, text.length);
    end = end.clamp(start, text.length);
    final selected = text.substring(start, end);
    final value = switch (mark) {
      'bold' => '**$selected**',
      'heading' => '## $selected',
      _ => '- [ ] $selected',
    };
    final next = text.replaceRange(start, end, value);
    bodyCtrl.value = TextEditingValue(
      text: next,
      selection: TextSelection.collapsed(offset: start + value.length),
    );
    _onBodyInput();
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted && editing) bodyFocus.requestFocus();
    });
  }

  // ───────────── Saving ─────────────

  Future<bool> _enqueue(Future<bool> Function() action) {
    final completer = Completer<bool>();
    _saveQueue = _saveQueue.then((_) async {
      var result = true;
      try {
        result = await action();
      } catch (_) {
        result = false;
      }
      if (!completer.isCompleted) completer.complete(result);
    });
    return completer.future;
  }

  Future<bool> _flushDraft() => _enqueue(_flushDraftNow);

  Future<bool> _flushDraftNow() async {
    _holdQuoteDraft = false;
    saveTimer?.cancel();
    saveTimer = null;
    final note = editingNote;
    if (!editing || note == null || !notes.contains(note)) return true;
    final rawTitle = titleCtrl.text.trim();
    final name = rawTitle.isEmpty ? 'Без названия' : rawTitle;
    final body = bodyCtrl.text;
    if (note['title'] == name && note['body'] == body) {
      if (mounted && status != 'Сохранено') {
        _refresh(() => status = 'Сохранено');
      }
      return true;
    }
    if (!_canEditNote(note)) {
      if (mounted) _refresh(() => status = 'Нет доступа для записи');
      return false;
    }
    late VoidCallback rollback;
    final book = widget.store?.recovery;
    if (book?.maySaveNote(note) == false) {
      if (mounted) _refresh(() => status = 'Версия изменилась');
      return false;
    }
    final ok = await widget.commit(() {
      rollback = _history.write(note, body, title: name);
    }, () => rollback());
    if (mounted && identical(editingNote, note)) {
      final fresh = rawTitle == titleCtrl.text.trim() && body == bodyCtrl.text;
      if (ok) book?.savedNote(note, fresh: fresh);
      _refresh(
        () => status = !ok
            ? 'Ошибка сохранения'
            : fresh
            ? 'Сохранено'
            : 'Сохранение…',
      );
    }
    return ok;
  }

  Future<void> _closeEditor() async {
    if (!await _flushDraft() || !mounted || !_draftMatches()) return;
    _cancelTimers();
    _refresh(() {
      _matches = null;
      editing = false;
      editingNote = null;
      live = false;
      split = false;
      liveLine = null;
      suggestions = const [];
      status = _labStatusAuto;
    });
    bodyFocus.unfocus();
    titleFocus.unfocus();
  }

  bool _draftMatches() {
    final title = titleCtrl.text.trim();
    return editingNote?['body'] == bodyCtrl.text &&
        editingNote?['title'] == (title.isEmpty ? 'Без названия' : title);
  }

  Future<void> _saveAndClose() => _closeEditor();

  bool _persistDraftNow(JsonObject note) {
    if (!editing || !identical(editingNote, note)) return false;
    if (!_canEditNote(note) ||
        widget.store?.recovery?.maySaveNote(note) == false) {
      return false;
    }
    final rawTitle = titleCtrl.text.trim();
    final name = rawTitle.isEmpty ? 'Без названия' : rawTitle;
    final body = bodyCtrl.text;
    if (note['title'] == name && note['body'] == body) return false;
    _history.write(note, body, title: name);
    return true;
  }

  Future<void> _flushForExit() async {
    _cancelTimers();
    // A failed autosave can still roll back the note. Apply the latest
    // controller values only after that write has finished.
    await _saveQueue;
    if (!mounted) return;
    final note = editingNote;
    if (note != null && editing) _persistDraftNow(note);
  }

  void _persistOnDispose() {
    final note = editingNote;
    if (note == null || !editing) return;
    if (!_persistDraftNow(note)) return;
    Future.microtask(() async {
      try {
        await widget.commit(() {}, () {});
      } catch (_) {}
    });
  }

  // ───────────── Editor UI ─────────────

  VectorColor get _saveTint => switch (status) {
    'Ошибка сохранения' ||
    'Нет доступа для записи' ||
    'Версия изменилась' => VectorColor.danger,
    'Сохранение…' || 'Черновик' => VectorColor.accent,
    _ => VectorColor.text2,
  };

  Widget _editorView(JsonObject note, NoteLinks links) {
    final color = _color;
    final title = TextField(
      key: const ValueKey('note-title-input'),
      controller: titleCtrl,
      maxLines: 2,
      minLines: 1,
      focusNode: titleFocus,
      decoration: InputDecoration.collapsed(
        hintText: 'Название',
        hintStyle: TextStyle(
          fontFamily: 'Segoe UI',
          fontSize: _narrow ? 22 : 26,
          height: 1.24,
          fontWeight: FontWeight.w600,
          letterSpacing: -0.3,
          color: color(VectorColor.text4),
        ),
      ),
      style: TextStyle(
        fontFamily: 'Segoe UI',
        fontSize: _narrow ? 22 : 26,
        height: 1.24,
        fontWeight: FontWeight.w600,
        letterSpacing: -0.3,
        color: color(VectorColor.text1),
      ),
      textInputAction: TextInputAction.next,
      onSubmitted: (_) {
        if (!live) {
          bodyFocus.requestFocus();
        } else {
          _editLiveLine(0);
        }
      },
      onChanged: (_) => _markTyping(),
    );
    // Keep the entire EditableText subtree in the same slot. Reparenting
    // it on every toggle discards the platform connection and undo history.
    Widget panes() => LayoutBuilder(
      builder: (_, bounds) {
        final narrow = bounds.maxWidth < 590;
        return Flex(
          direction: narrow ? Axis.vertical : Axis.horizontal,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Expanded(
              child: SingleChildScrollView(
                controller: _editScroll,
                key: PageStorageKey(
                  'edit-${widget.project['id']}-${note['id']}',
                ),
                padding: const EdgeInsets.only(bottom: 28),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    title,
                    const SizedBox(height: 10),
                    _bodyField(color),
                  ],
                ),
              ),
            ),
            if (split) ...[
              if (narrow)
                Divider(height: 18, color: color(VectorColor.stroke2))
              else
                VerticalDivider(width: 40, color: color(VectorColor.stroke2)),
              Expanded(
                child: _SplitPreview(
                  key: ValueKey(note['id']),
                  editor: bodyCtrl,
                  sourceScroll: _editScroll,
                  visibleLine: _firstVisibleLine,
                  project: widget.project,
                  links: links,
                  onOpen: _activateTarget,
                  bindings: importedBindings(widget.project, note),
                  onNewLink: note['mdImport'] == null ? _newLinkMenu : null,
                ),
              ),
            ],
          ],
        );
      },
    );
    return CallbackShortcuts(
      bindings: {
        if (widget.showNoteTask != null)
          const SingleActivator(
            LogicalKeyboardKey.keyJ,
            control: true,
            shift: true,
          ): _fromEditor,
        const SingleActivator(LogicalKeyboardKey.enter, control: true):
            _saveAndClose,
      },
      child: Padding(
        padding: EdgeInsets.symmetric(horizontal: _gutter),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            _matches != null && !live ? _matchStrip() : const SizedBox.shrink(),
            Divider(height: 14, color: color(VectorColor.stroke2)),
            Expanded(child: live ? _livePane(title, color, links) : panes()),
            if (suggestions.isNotEmpty)
              SizedBox(
                height: 36,
                child: SingleChildScrollView(
                  scrollDirection: Axis.horizontal,
                  child: Row(
                    children: [
                      for (final (i, t) in suggestions.indexed)
                        Padding(
                          key: i == _choice ? _chosenLink : null,
                          padding: const EdgeInsets.only(right: 5),
                          child: ConstrainedBox(
                            constraints: const BoxConstraints(maxWidth: 270),
                            child: _labButton(
                              _targetLabel(t),
                              secondary: true,
                              pressed: i == _choice,
                              onPressed: () => _insertSuggestion(t),
                            ),
                          ),
                        ),
                    ],
                  ),
                ),
              ),
            Divider(height: 1, color: color(VectorColor.stroke2)),
            SizedBox(
              height: 32,
              child: Row(
                children: [
                  Flexible(
                    flex: 3,
                    child: Semantics(
                      liveRegion: true,
                      child: Tooltip(
                        message: 'Сохранить сейчас · Ctrl+S',
                        child: TextFieldTapRegion(
                          child: InkWell(
                            key: const ValueKey('lab-save-now'),
                            onTap: _flushDraft,
                            child: Padding(
                              padding: const EdgeInsets.symmetric(vertical: 5),
                              child: Row(
                                mainAxisSize: MainAxisSize.min,
                                children: [
                                  VectorIcon(
                                    switch (status) {
                                      'Сохранено' => Icons.check_circle_outline,
                                      'Ошибка сохранения' ||
                                      'Нет доступа для записи' =>
                                        Icons.error_outline,
                                      'Сохранение…' ||
                                      'Черновик' => Icons.edit_outlined,
                                      _ => Icons.save_outlined,
                                    },
                                    size: 15,
                                    color: color(_saveTint),
                                  ),
                                  const SizedBox(width: 6),
                                  Flexible(
                                    child: Text(
                                      status,
                                      maxLines: 1,
                                      overflow: TextOverflow.ellipsis,
                                      style: TextStyle(
                                        fontSize: 12.5,
                                        color: color(_saveTint),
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
                  ),
                  const SizedBox(width: 10),
                  Expanded(
                    flex: 2,
                    child: Text(
                      switch (status) {
                        'Ошибка сохранения' => 'Повторить · Ctrl+S',
                        'Сохранение…' || 'Черновик' => 'Черновик · Ctrl+S',
                        _ => 'Ctrl+S',
                      },
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: TextStyle(
                        fontSize: 12,
                        color: color(VectorColor.text3),
                      ),
                    ),
                  ),
                  const Spacer(),
                  Tooltip(
                    message: 'Сохранить и перейти к чтению · Ctrl+Enter',
                    child: _labButton('Закрыть', onPressed: _closeEditor),
                  ),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }

  Widget _bodyField(Color Function(VectorColor) color) {
    final minHeight = math.max(240.0, MediaQuery.sizeOf(context).height * 0.46);
    return ConstrainedBox(
      constraints: BoxConstraints(minHeight: minHeight),
      child: TextField(
        key: const ValueKey('note-body-input'),
        scrollController: _bodyScroll,
        contextMenuBuilder: (_, field) =>
            quoteMenu(field, widget.showNoteTask == null ? null : _fromEditor),
        controller: bodyCtrl,
        focusNode: bodyFocus,
        maxLines: null,
        minLines: 16,
        keyboardType: TextInputType.multiline,
        style: TextStyle(
          fontFamily: 'Segoe UI',
          fontSize: 14.5,
          height: 1.65,
          color: color(VectorColor.text1),
        ),
        decoration: InputDecoration.collapsed(
          hintText:
              'Начните печатать. [[Название]] — ссылка на проект или заметку',
          hintStyle: TextStyle(
            fontFamily: 'Segoe UI',
            fontSize: 14.5,
            height: 1.65,
            color: color(VectorColor.text4),
          ),
        ),
        onChanged: (_) => _onBodyInput(),
      ),
    );
  }

  // A normal lazy list seeking to a large saved pixel offset still lays
  // out the entire prefix. Start at the text already in view instead.
  // A null origin follows the end (the editor opens at the caret).
  int? _firstVisibleLine() {
    if (!_editScroll.hasClients) return 0;
    final pos = _editScroll.position;
    if (pos.extentBefore < 1) return 0;
    // The text field can leave part of its bottom inset below the caret.
    if (pos.extentAfter <= 28) return null;
    final editor = bodyFocus.context
        ?.findAncestorStateOfType<EditableTextState>();
    final viewport = pos.context.notificationContext?.findRenderObject();
    if (editor == null || viewport is! RenderBox) return 0;
    final at = editor.renderEditable.getPositionForPoint(
      viewport.localToGlobal(Offset.zero),
    );
    return '\n'.allMatches(bodyCtrl.text.substring(0, at.offset)).length;
  }

  Widget _livePane(
    Widget title,
    Color Function(VectorColor) color,
    NoteLinks links,
  ) {
    final lines = bodyCtrl.text.split('\n');
    final bindings = importedBindings(widget.project, editingNote);
    final fence = MarkdownFence();
    final literal = bindings == null ? null : lines.map(fence.literal).toList();
    // A multiline paste stays in one focused TextField until blur.
    final active = liveLine;
    final hidden = active == null ? 0 : _liveSpan - 1;
    final count = lines.length - hidden;
    final origin = math.min(_liveOrigin ?? count, count);
    Widget row(int i) {
      final index = active != null && i > active ? i + hidden : i;
      return _liveBlock(
        index,
        lines[index],
        color,
        links,
        bindings,
        literal?[index] ?? false,
      );
    }

    final heading = Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [title, const SizedBox(height: 10)],
    );
    const bottom = SliverToBoxAdapter(child: SizedBox(height: 28));
    final previous = SliverList.builder(
      itemCount: origin,
      itemBuilder: (_, i) => row(origin - i - 1),
    );
    // A non-zero viewport anchor also affects EditableText.showOnScreen:
    // focusing a line could push its own caret outside the viewport.
    // From the tail, use the regular zero origin on an upward axis.
    if (_liveOrigin == null) {
      return CustomScrollView(
        controller: _liveScroll,
        reverse: true,
        slivers: [
          bottom,
          previous,
          SliverToBoxAdapter(child: heading),
        ],
      );
    }
    const center = ValueKey('live-origin');
    return CustomScrollView(
      key: ValueKey(_liveJump),
      controller: _liveScroll,
      center: center,
      slivers: [
        if (origin != 0) ...[SliverToBoxAdapter(child: heading), previous],
        SliverToBoxAdapter(
          key: center,
          child: origin == 0 ? heading : const SizedBox.shrink(),
        ),
        SliverList.builder(
          itemCount: count - origin,
          itemBuilder: (_, i) => row(i + origin),
        ),
        bottom,
      ],
    );
  }

  Widget _liveBlock(
    int index,
    String line,
    Color Function(VectorColor) color,
    NoteLinks links,
    Map<String, String>? bindings,
    bool literal,
  ) {
    if (liveLine == index) {
      return Focus(
        canRequestFocus: false,
        onKeyEvent: (_, event) {
          if (event is KeyDownEvent &&
              event.logicalKey == LogicalKeyboardKey.escape) {
            liveFocus.unfocus();
            return KeyEventResult.handled;
          }
          return KeyEventResult.ignored;
        },
        child: TextField(
          key: ValueKey('lab-live-source-$index'),
          contextMenuBuilder: (_, field) => quoteMenu(
            field,
            widget.showNoteTask == null ? null : _fromEditor,
          ),
          controller: liveCtrl,
          focusNode: liveFocus,
          maxLines: null,
          autofocus: true,
          keyboardType: TextInputType.multiline,
          style: TextStyle(
            fontFamily: 'Segoe UI',
            fontSize: 14.5,
            height: 1.65,
            color: color(VectorColor.text1),
          ),
          decoration: const InputDecoration.collapsed(hintText: ''),
          onChanged: (value) => _liveChanged(index, value),
        ),
      );
    }
    return Focus(
      onKeyEvent: (_, event) {
        if (event is KeyDownEvent &&
            event.logicalKey == LogicalKeyboardKey.enter) {
          _editLiveLine(index);
          return KeyEventResult.handled;
        }
        return KeyEventResult.ignored;
      },
      child: MouseRegion(
        cursor: SystemMouseCursors.text,
        child: GestureDetector(
          key: ValueKey('lab-live-block-$index'),
          behavior: HitTestBehavior.translucent,
          onTap: () => _editLiveLine(index),
          child: ConstrainedBox(
            constraints: const BoxConstraints(minHeight: 24),
            child: line.trim().isEmpty
                ? const SizedBox(height: 24)
                : LabMarkdown(
                    line,
                    project: widget.project,
                    links: links,
                    onOpen: _activateTarget,
                    bindings: bindings,
                    literal: literal,
                    onNewLink: bindings == null ? _newLinkMenu : null,
                    live: true,
                  ),
          ),
        ),
      ),
    );
  }
}
