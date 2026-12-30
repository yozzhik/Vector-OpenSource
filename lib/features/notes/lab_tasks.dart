part of 'project_notes.dart';

typedef ShowNoteTask = Future<JsonObject?> Function(
  JsonObject note,
  String body,
  int start,
  int end,
);

/// This request is delivered once, after the destination tab has mounted.
class RevealQuote {
  const RevealQuote(this.quote, this.back);
  final NoteQuote quote;
  final VoidCallback back;
}

extension _LabTasks on _ProjectNotesState {
  void _revealQuote(RevealQuote request) {
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted || !_visible || widget.reveal != request) return;
      final note = widget.current;
      final quote = request.quote;
      if (note == null ||
          widget.project['id'] != quote.projectId ||
          note['id'] != quote.noteId) {
        return;
      }
      final body = editing ? bodyCtrl.text : note['body']?.toString() ?? '';
      if (!quote.matches(body)) {
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(
            content: Text('Текст редактора отличается. Выделение не изменено.'),
          ),
        );
        return;
      }
      _refresh(() {
        section = 0;
        _drawer = false;
        _returnToTask = request.back;
      });
      if (!editing) _beginEdit(note);
      if (live) {
        final line = liveLine;
        if (line != null) {
          final start = _startOfLine(body, line);
          if (start >= 0 &&
              quote.start >= start &&
              quote.end <= start + liveCtrl.text.length) {
            _highlight(
              liveCtrl,
              liveFocus,
              quote.start - start,
              quote.end - start,
            );
            return;
          }
        }
        _refresh(() {
          live = false;
          liveLine = null;
        });
      }
      _highlight(bodyCtrl, bodyFocus, quote.start, quote.end);
    });
  }

  void _highlight(
    TextEditingController controller,
    FocusNode focus,
    int start,
    int end,
  ) {
    final note = editingNote;
    final original = controller.text;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted ||
          !_visible ||
          !identical(note, editingNote) ||
          controller.text != original ||
          focus.context == null ||
          end > controller.text.length) {
        return;
      }
      focus.requestFocus();
      controller.selection = TextSelection(
        baseOffset: end,
        extentOffset: start,
      );
      focus.context
          ?.findAncestorStateOfType<EditableTextState>()
          ?.bringIntoView(TextPosition(offset: start));
    });
  }

  Widget _selectionButton() {
    final controller = live ? liveCtrl : bodyCtrl;
    final focus = live ? liveFocus : bodyFocus;
    return ListenableBuilder(
      listenable: Listenable.merge([controller, focus]),
      builder: (_, _) {
        final selection = controller.selection;
        if (!focus.hasFocus || !selection.isValid || selection.isCollapsed) {
          return const SizedBox.shrink();
        }
        return TextFieldTapRegion(
          child: ExcludeFocus(
            child: Padding(
              padding: const EdgeInsets.only(right: 8),
              child: Tooltip(
                message: 'Создать из выделения · Ctrl+Shift+J',
                child: _labButton(
                  'В задачу',
                  pressed: true,
                  icon: Icons.add_task,
                  height: 28,
                  onPressed: _fromEditor,
                ),
              ),
            ),
          ),
        );
      },
    );
  }

  void _fromEditor() {
    final line = liveLine;
    if (!editing ||
        live && line == null ||
        !(live ? liveFocus : bodyFocus).hasFocus) {
      return;
    }
    final ctrl = live ? liveCtrl : bodyCtrl;
    final selection = ctrl.selection;
    if (!selection.isValid || selection.isCollapsed) return;
    final body = bodyCtrl.text;
    final offset = live ? _startOfLine(body, line!) : 0;
    if (offset < 0 || live && !body.startsWith(ctrl.text, offset)) return;
    _reviewSelection(body, offset + selection.start, offset + selection.end);
  }

  void _fromReader(int line, String visible, TextSelection selection) {
    final body = widget.current?['body']?.toString() ?? '';
    final offset = _startOfLine(body, line);
    if (offset < 0 || !selection.isValid || selection.isCollapsed) return;
    final next = body.indexOf('\n', offset);
    final raw = body.substring(offset, next < 0 ? body.length : next);
    // A heading/list prefix isn't part of the rendered paragraph. Never
    // use a document-wide search or extrapolate across inline markup.
    final inLine = raw.lastIndexOf(visible);
    if (inLine < 0 || selection.end > visible.length) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(
          content: Text(
            'Выделите фрагмент с разметкой в режиме редактирования.',
          ),
        ),
      );
      return;
    }
    _reviewSelection(
      body,
      offset + inLine + selection.start,
      offset + inLine + selection.end,
    );
  }

  int _startOfLine(String body, int line) {
    var offset = 0;
    for (var i = 0; i < line; i++) {
      final next = body.indexOf('\n', offset);
      if (next < 0) return -1;
      offset = next + 1;
    }
    return offset;
  }

  Future<void> _reviewSelection(String body, int start, int end) async {
    final note = widget.current;
    final show = widget.showNoteTask;
    if (_reviewing ||
        note == null ||
        show == null ||
        ModalRoute.of(context)?.isCurrent != true) {
      return;
    }
    _reviewing = true;
    final ctrl = live ? liveCtrl : bodyCtrl;
    final focus = live ? liveFocus : bodyFocus;
    final previous = ctrl.selection;
    final wasEditing = editing;
    saveTimer?.cancel();
    saveTimer = null;
    try {
      final task = await show(note, body, start, end);
      if (!mounted || !identical(widget.current, note)) return;
      if (wasEditing && editing) {
        if (!_draftMatches()) {
          _holdQuoteDraft = true;
          if (status != 'Ошибка сохранения') {
            _refresh(() => status = 'Черновик');
          }
        }
        focus.requestFocus();
        if (previous.isValid && previous.end <= ctrl.text.length) {
          ctrl.selection = previous;
        }
      }
      if (task != null) widget.openTask?.call(task);
    } finally {
      _reviewing = false;
    }
  }
}
