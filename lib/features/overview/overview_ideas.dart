part of 'overview_page.dart';

extension _IdeaControls on OverviewPageState {
  Future<void> _proposals({ProposalKey? initial}) async {
    if (writing ||
        widget.ideas.busy ||
        ModalRoute.of(context)?.isCurrent != true) {
      return;
    }
    final doc = widget.store.document;
    final queue = IdeaProposals(doc.data);
    final choice = await showVectorDialog<_ProposalAction>(
      context: context,
      builder: (_) =>
          _ProposalList(widget.ideas, _proposalsIndex, queue, initial),
    );
    if (!mounted || !queue.readable(widget.store.document.data)) return;
    _edit(refresh);
    if (choice == null) return;
    try {
      final source = choice.row.source(doc.data);
      if (choice.reveal) {
        if (source is ChatSource) {
          _returnTo = choice.row.key;
          widget.openMessage(source.quote);
        } else if (source is IdeaSource) {
          await _review(source.inbox, source.index, origin: source);
        }
        return;
      }
      final result = await showTaskDraft(
        context,
        widget.ideas,
        IdeaTaskDraft.from(source),
      );
      if (!mounted ||
          !identical(widget.store.document, doc) ||
          !TickerMode.valuesOf(context).enabled) {
        return;
      }
      _edit(refresh);
      if (result != null) widget.openTask(result);
    } on StateError catch (error) {
      if (mounted) {
        ScaffoldMessenger.of(context)
            .showSnackBar(SnackBar(content: Text(error.message)));
      }
    }
  }

  Widget _captureRow(IdeaInbox inbox) => LayoutBuilder(
    builder: (_, box) {
      final back = widget.returnAction;
      final split = back != null && box.maxWidth < 740;
      final row = Row(
        children: [
          Expanded(child: _capture(inbox)),
          if (!split && writableProjects.isNotEmpty)
            _noteAction(inbox, wide: box.maxWidth >= 630),
          if (!split && back != null) _backAction(back),
          const SizedBox(width: 8),
          StreamBuilder<void>(
            stream: widget.store.changes,
            builder: (_, _) {
              final count = _proposalsIndex
                  .read(widget.store.document.data)
                  .length;
              final tint = _c(
                count > 0 ? VectorColor.accent : VectorColor.text2,
              );
              return Tooltip(
                message: 'Предложения из мыслей и чатов · $count',
                child: TextButton.icon(
                  key: const ValueKey('idea-proposals'),
                  style: vectorActionStyle(appearance: context.appearance)
                      .copyWith(
                        foregroundColor: WidgetStatePropertyAll(tint),
                        minimumSize: const WidgetStatePropertyAll(Size(0, 40)),
                        padding: const WidgetStatePropertyAll(
                          EdgeInsets.symmetric(horizontal: 8),
                        ),
                      ),
                  icon: VectorIcon(Icons.inbox_outlined, size: 18, color: tint),
                  label: Text(
                    box.maxWidth >= 660 ? 'Предложения · $count' : '$count',
                    semanticsLabel: 'Предложения задач, $count',
                  ),
                  onPressed: writing ? null : _proposals,
                ),
              );
            },
          ),
        ],
      );
      if (!split) return row;
      return Column(
        children: [
          row,
          Align(
            alignment: Alignment.centerLeft,
            child: Wrap(
              children: [
                if (writableProjects.isNotEmpty) _noteAction(inbox, wide: true),
                _backAction(back),
              ],
            ),
          ),
        ],
      );
    },
  );

  Widget _backAction(({String label, VoidCallback back}) action) => Tooltip(
    message: '${action.label} · Alt+← вне поля ввода',
    child: TextButton.icon(
      onPressed: writing ? null : action.back,
      style: vectorActionStyle(appearance: context.appearance),
      icon: const VectorIcon(Icons.arrow_back, size: 15),
      label: Text(action.label),
    ),
  );

  Future<void> _commit(
    IdeaInbox inbox, {
    int? index,
    String? text,
    JsonObject? project,
    _NoteChoice? choice,
    bool keepInput = false,
  }) async {
    if (writing || text != null && text.trim().isEmpty) return;
    final draft = widget.draft;
    final book = widget.store.recovery;
    _edit(() => writing = true);
    try {
      final note = await widget.ideas.commit(
        inbox,
        index: index,
        text: text,
        project: project,
        destination: choice?.place,
        noteTitle: choice?.title,
      );
      if (index == null && !keepInput) {
        draft._committed(text);
        book?.finish(draft, matching: text);
        if (book != null) unawaited(book.flush());
      }
      if (!mounted) return;
      if (choice != null &&
          note != null &&
          project != null &&
          TickerMode.valuesOf(context).enabled &&
          widget.editCapture != null &&
          choice.place.current(widget.store.document.data) &&
          (project['notes'] as List).contains(note)) {
        ScaffoldMessenger.of(context).hideCurrentSnackBar();
        widget.editCapture!(
          project,
          note,
          fromInput: index == null && !keepInput,
        );
        return;
      }
      if (index == null) {
        if (TickerMode.valuesOf(context).enabled) focus.requestFocus();
      }
      // Keep the task shortcut available on dense overview screens.
      if (index == null &&
          project == null &&
          data.projects.length >= 4 &&
          widget.store.document.data['settings']['showProjects'] != false &&
          TickerMode.valuesOf(context).enabled) {
        final saved = IdeaInbox(widget.store.document.data);
        ScaffoldMessenger.of(context)
          ..hideCurrentSnackBar()
          ..showSnackBar(
            SnackBar(
              content: const Text('Мысль сохранена'),
              action: SnackBarAction(
                label: 'В задачу',
                onPressed: () {
                  if (mounted && TickerMode.valuesOf(context).enabled) {
                    _taskFrom(saved, 0);
                  }
                },
              ),
            ),
          );
      }
      if (note != null &&
          project != null &&
          TickerMode.valuesOf(context).enabled) {
        ScaffoldMessenger.of(context)
          ..hideCurrentSnackBar()
          ..showSnackBar(
            SnackBar(
              content: Text('Заметка в проекте «${project['title']}»'),
              action: SnackBarAction(
                label: 'Открыть',
                onPressed: () {
                  if (mounted &&
                      TickerMode.valuesOf(context).enabled &&
                      data.projects.contains(project) &&
                      (project['notes'] as List).contains(note)) {
                    if (index == null &&
                        widget.returnAction != null &&
                        widget.editCapture != null) {
                      widget.editCapture!(project, note, fromInput: true);
                    } else {
                      widget.openLab(project, note['id']);
                    }
                  }
                },
              ),
            ),
          );
      }
    } catch (error) {
      if (mounted) showSaveError(context, error, 'Изменения не сохранены');
    } finally {
      if (mounted) {
        _edit(() {
          writing = false;
          if (project != null) refresh();
        });
      }
    }
  }

  Future<void> _taskFrom(
    IdeaInbox inbox,
    int index, {
    bool asList = false,
    JsonObject? proposal,
  }) async {
    if (writing ||
        widget.ideas.busy ||
        ModalRoute.of(context)?.isCurrent != true) {
      return;
    }
    final doc = widget.store.document;
    try {
      inbox.checkCurrent(doc.data, index);
      final existing = inbox.taskAt(index);
      if (existing != null && !asList) {
        widget.openTask(existing);
        return;
      }
      final source = IdeaSource(inbox, index, proposal: proposal);
      source.check(doc.data);
      final draft = IdeaTaskDraft.from(source);
      final result = await showTaskDraft(
        context,
        widget.ideas,
        draft,
        asList: asList,
      );
      if (!mounted ||
          result == null ||
          !identical(widget.store.document, doc) ||
          !TickerMode.valuesOf(context).enabled) {
        return;
      }
      _edit(refresh);
      widget.openTask(result);
    } on StateError catch (error) {
      if (mounted) {
        ScaffoldMessenger.of(context)
            .showSnackBar(SnackBar(content: Text(error.message)));
      }
    }
  }

  Future<void> _review(
    IdeaInbox inbox,
    int index, {
    bool remove = false,
    IdeaSource? origin,
  }) async {
    final before = inbox.entries[index] as String;
    final value = await reviewIdeaText(
      context,
      widget.store,
      before,
      origin: origin,
      remove: remove,
    );
    if (mounted && value != null && (remove || before != value)) {
      origin?.check(widget.store.document.data);
      await _commit(inbox, index: index, text: remove ? null : value);
    }
  }

  Widget _destination(IdeaInbox inbox, {int? index}) {
    final transfer = index != null;
    final projects = writableProjects;
    if (projects.isEmpty) {
      return transfer
          ? _plus('Создать проект для заметок', widget.createProject)
          : Text('В мысли', style: _muted);
    }
    return PopupMenuButton<int>(
      popUpAnimationStyle: VectorMotion.menu(context),
      clipBehavior: Clip.antiAlias,
      enabled: !writing,
      tooltip: transfer ? 'Перенести в проект' : 'Куда записать',
      onSelected: (i) {
        if (transfer) {
          _commit(inbox, index: index, project: projects[i]);
        } else {
          _edit(() => destination = i < 0 ? null : projects[i]);
          _checkpoint();
        }
      },
      itemBuilder: (_) => [
        if (!transfer)
          CheckedPopupMenuItem(
            value: -1,
            checked: destination == null,
            child: const Text('В мысли'),
          ),
        for (final (i, p) in projects.indexed)
          CheckedPopupMenuItem(
            value: i,
            checked: !transfer && p == destination,
            child: Text(
              '${p['title']}',
              maxLines: 2,
              overflow: TextOverflow.ellipsis,
            ),
          ),
      ],
      child: transfer
          ? Center(
              child: VectorIcon(
                Icons.drive_file_move_outlined,
                size: 16,
                color: _muted.color,
              ),
            )
          : Row(
              children: [
                Expanded(
                  child: Text(
                    destination?['title']?.toString() ?? 'В мысли',
                    style: _muted,
                    overflow: TextOverflow.ellipsis,
                  ),
                ),
                VectorIcon(Icons.expand_more, size: 15, color: _muted.color),
              ],
            ),
    );
  }

  Widget _capture(IdeaInbox inbox) {
    void send() {
      if (writing ||
          !TickerMode.valuesOf(context).enabled ||
          ModalRoute.of(context)?.isCurrent != true) {
        return;
      }
      if (input.text.trim().isEmpty) {
        focus.requestFocus();
        return;
      }
      _commit(inbox, text: input.text, project: destination);
    }

    return ListenableBuilder(
      listenable: focus,
      builder: (_, child) => AnimatedContainer(
        duration: MediaQuery.disableAnimationsOf(context)
            ? Duration.zero
            : const Duration(milliseconds: 125),
        padding: const EdgeInsets.fromLTRB(13, 5, 7, 5),
        constraints: const BoxConstraints(minHeight: 46),
        decoration: BoxDecoration(
          color: _c(VectorColor.bg2),
          borderRadius: BorderRadius.circular(8),
          border: Border.all(
            color: _c(
              focus.hasFocus ? VectorColor.accent : VectorColor.stroke2,
            ),
          ),
        ),
        child: child,
      ),
      child: LayoutBuilder(
        builder: (_, box) => Row(
          children: [
            VectorIcon(
              Icons.edit_outlined,
              size: 18,
              color: _c(VectorColor.accent),
            ),
            const SizedBox(width: 10),
            Expanded(
              child: TextField(
                key: const ValueKey('idea-input'),
                controller: input,
                focusNode: focus,
                enabled: inbox.available,
                style: const TextStyle(fontSize: 15),
                minLines: 1,
                maxLines: 4,
                textInputAction: TextInputAction.done,
                onChanged: (_) => _checkpoint(),
                onSubmitted: (_) => send(),
                decoration: InputDecoration(
                  isDense: true,
                  border: InputBorder.none,
                  contentPadding: EdgeInsets.zero,
                  hintText: destination == null
                      ? 'Записать мысль…'
                      : 'Создать заметку…',
                ),
              ),
            ),
            const SizedBox(width: 6),
            SizedBox(
              width: (box.maxWidth * .28).clamp(72, 118),
              child: _destination(inbox),
            ),
            IconButton(
              style: _button,
              tooltip: 'Добавить · Enter',
              onPressed: writing || !inbox.available ? null : send,
              icon: VectorIcon(
                Icons.arrow_forward,
                size: 18,
                color: _c(VectorColor.accent),
              ),
            ),
          ],
        ),
      ),
    );
  }

  Widget _idea(IdeaInbox inbox, int i) {
    final item = inbox.entries[i];
    if (item is! String) return const SizedBox.shrink();
    final linked = data.linkedTasks.contains(inbox.taskIdAt(i));
    final list = inbox.hasListAt(i);
    final label = list
        ? 'Открыть задачи и оставшиеся пункты'
        : linked
        ? 'Открыть задачу'
        : 'Создать задачу из мысли';
    final action = writing || item.trim().isEmpty
        ? null
        : () => _taskFrom(inbox, i);
    return Container(
      padding: const EdgeInsets.only(left: 6, right: 2),
      decoration: BoxDecoration(
        border: Border(bottom: BorderSide(color: _c(VectorColor.stroke1))),
      ),
      child: LayoutBuilder(
        builder: (_, box) => Row(
          children: [
            Expanded(
              child: InkWell(
                onTap: writing ? null : () => _review(inbox, i),
                child: Padding(
                  padding: const EdgeInsets.symmetric(vertical: 8),
                  child: Text(
                    item,
                    maxLines: 2,
                    overflow: TextOverflow.ellipsis,
                    style: const TextStyle(fontSize: 14),
                  ),
                ),
              ),
            ),
            const SizedBox(width: 6),
            if (box.maxWidth >= 330)
              Tooltip(
                message: label,
                child: TextButton.icon(
                  key: ValueKey('idea-task-$i'),
                  style: vectorActionStyle(appearance: context.appearance)
                      .copyWith(
                        minimumSize: const WidgetStatePropertyAll(Size(0, 30)),
                        padding: const WidgetStatePropertyAll(
                          EdgeInsets.symmetric(horizontal: 6),
                        ),
                        foregroundColor: WidgetStatePropertyAll(
                          _c(
                            linked || list
                                ? VectorColor.text2
                                : VectorColor.accent,
                          ),
                        ),
                      ),
                  onPressed: action,
                  icon: VectorIcon(
                    list
                        ? Icons.format_list_bulleted
                        : linked
                        ? Icons.arrow_outward
                        : Icons.add,
                    size: 14,
                  ),
                  label: Text(
                    list
                        ? 'Задачи'
                        : linked
                        ? 'Задача'
                        : 'В задачу',
                  ),
                ),
              )
            else
              IconButton(
                key: ValueKey('idea-task-$i'),
                tooltip: label,
                style: _button,
                onPressed: action,
                icon: VectorIcon(
                  list
                      ? Icons.format_list_bulleted
                      : linked
                      ? Icons.arrow_outward
                      : Icons.add_task,
                  size: 16,
                  color: _c(VectorColor.accent),
                ),
              ),
            if (linked)
              IconButton(
                tooltip: 'Разобрать по пунктам',
                style: _button,
                onPressed: writing
                    ? null
                    : () => _taskFrom(inbox, i, asList: true),
                icon: const VectorIcon(Icons.format_list_bulleted, size: 16),
              ),
            if (writableProjects.isNotEmpty && item.trim().isNotEmpty)
              _noteAction(inbox, index: i, wide: box.maxWidth >= 465),
            if (inbox.slotAt(i) == null)
              SizedBox(width: 32, child: _destination(inbox, index: i)),
            IconButton(
              style: _button,
              tooltip: 'Удалить мысль',
              onPressed: writing ? null : () => _review(inbox, i, remove: true),
              icon: VectorIcon(Icons.close, size: 15, color: _muted.color),
            ),
          ],
        ),
      ),
    );
  }
}

/// Shared with Ctrl+K so a thought never replaces the live note editor.
Future<String?> reviewIdeaText(
  BuildContext context,
  WorkspaceStore store,
  String text, {
  IdeaSource? origin,
  bool remove = false,
}) async {
  final before = text;
  var value = before;
  final ok = await showVectorDialog<bool>(
    context: context,
    builder: (ctx) => StreamBuilder<void>(
      stream: origin == null ? null : store.changes,
      builder: (ctx, _) {
        try {
          if (origin != null &&
              !origin.inbox.proposals.readable(store.document.data)) {
            throw StateError('Мысль недоступна');
          }
          origin?.check(store.document.data);
        } on StateError {
          return VectorDialog(
            title: const Text('Источник недоступен'),
            content: const Text('Мысль или предложение изменились.'),
            confirmLabel: 'Закрыть',
            onConfirm: () => Navigator.pop(ctx),
          );
        }
        return StatefulBuilder(
          builder: (ctx, update) => VectorDialog(
            title: Text(remove ? 'Удалить мысль?' : 'Изменить мысль'),
            content: remove
                ? Text(before, maxLines: 5, overflow: TextOverflow.ellipsis)
                : TextFormField(
                    autofocus: true,
                    initialValue: before,
                    minLines: 2,
                    maxLines: 8,
                    onChanged: (v) => update(() => value = v),
                  ),
            destructive: remove,
            confirmLabel: remove ? 'Удалить' : 'Сохранить',
            onConfirm: remove || value.trim().isNotEmpty
                ? () => Navigator.pop(ctx, true)
                : null,
          ),
        );
      },
    ),
  );

  return ok == true ? value : null;
}
