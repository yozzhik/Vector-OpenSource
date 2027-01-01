part of 'project_notes.dart';

extension _LabHistory on _ProjectNotesState {
  bool _otherEditor(JsonObject note) =>
      widget.openEditors?.whereType<_ProjectNotesState>().any(
        (e) =>
            !identical(e, this) && e.editing && identical(e.editingNote, note),
      ) ==
      true;

  Future<void> _openHistory(JsonObject note) async {
    final store = widget.store;
    if (store == null ||
        _historyOpen ||
        _pickingFiles ||
        _writingVersion ||
        _composing) {
      return;
    }
    final review = NoteHistoryReview(store.document.data, widget.project, note);
    final links = _workspaceLinks();
    final catalog = [
      for (final f in files)
        (
          f,
          f['id'],
          f['name'],
          f['size'],
          f['data'],
          f['hidden'],
          f['archived'],
        ),
    ];
    final edit = editing;
    String? conflict() {
      if (!mounted ||
          !_visible ||
          section != 0 ||
          !identical(widget.store, store) ||
          !identical(widget.current, note) ||
          !identical(widget.project, review.project) ||
          !_canEditNote(note) ||
          !review.current(store.document.data) ||
          files.length != catalog.length ||
          !files.indexed.every((row) {
            final (i, f) = row;
            return catalog[i] ==
                (
                  f,
                  f['id'],
                  f['name'],
                  f['size'],
                  f['data'],
                  f['hidden'],
                  f['archived'],
                );
          })) {
        return 'Заметка, файлы или доступ изменились. Откройте историю заново.';
      }
      if (_otherEditor(note) ||
          editing != edit ||
          (editing &&
              (live ||
                  !identical(editingNote, note) ||
                  !_draftMatches() ||
                  saveTimer?.isActive == true))) {
        return 'Заметка открыта для правки. Сохраните изменения перед восстановлением.';
      }
      if (store.recovery?.offer(_target(note)) != null) {
        return 'Сначала проверьте несохранённый черновик заметки.';
      }
      return null;
    }

    if (conflict() case final String reason) {
      _notify(reason);
      return;
    }
    _closeRestoreError?.call();
    _closeRestoreError = null;
    _historyOpen = true;
    try {
      final entries = NoteHistory.entries(note);
      final chosen = await showVectorDialog<TextRevision>(
        context: context,
        builder: (_) => StreamBuilder<void>(
          stream: store.changes,
          builder: (_, _) => _HistoryDialog(
            title: note['title']?.toString() ?? '',
            entries: entries,
            body: review.body?.toString() ?? '',
            error: conflict(),
            compare: (body) => NoteComparison(
              review.body?.toString() ?? '',
              body,
              review.project,
              note,
              links,
            ),
          ),
        ),
      );
      if (chosen == null || !mounted || chosen.body == review.body) return;
      await _enqueue(() async {
        if (!mounted) return false;
        if (conflict() case final String reason) {
          _notify(reason);
          return false;
        }
        if (!NoteHistory.entries(note).contains(chosen)) {
          _notify('Версии изменились. Откройте историю заново.');
          return false;
        }
        final offset = changeOffset(review.body?.toString() ?? '', chosen.body);
        final before = bodyCtrl.value;
        late NoteRestore change;
        _refresh(() => _writingVersion = true);
        final ok = await widget.commit(
          () {
            change = NoteRestore(review, chosen.body);
            if (edit) {
              bodyCtrl.value = TextEditingValue(
                text: chosen.body,
                selection: TextSelection.collapsed(offset: offset),
              );
            }
          },
          () {
            change.rollback();
            if (mounted &&
                edit &&
                identical(editingNote, note) &&
                bodyCtrl.text == chosen.body) {
              bodyCtrl.value = before;
            }
          },
        );
        if (!mounted || !identical(widget.current, note) || !_visible) {
          return ok;
        }
        if (!ok) {
          final messenger = ScaffoldMessenger.of(context)
            ..removeCurrentSnackBar();
          final error = messenger.showSnackBar(
            const SnackBar(
              content: Text(
                'Не удалось восстановить версию. Изменения не сохранены.',
              ),
            ),
          );
          final close = error.close;
          _closeRestoreError = close;
          error.closed.then((_) {
            if (identical(_closeRestoreError, close)) _closeRestoreError = null;
          });
          return false;
        }
        if (!change.current(store.document.data) || !_canEditNote(note)) {
          return false;
        }
        _refresh(() {
          _writingVersion = false;
          _drawer = false;
          _history = NoteHistory();
          _undoVersion = change;
          _undoFailed = false;
          _matches = null;
          _dismissLinks();
        });
        if (!editing) {
          PageStorage.of(context)
              .writeState(context, null, identifier: _readerKey(note));
          _beginEdit(note, focusBody: true);
        }
        _locateOffset(offset);
        return true;
      });
    } finally {
      _historyOpen = false;
      if (mounted && _writingVersion) _refresh(() => _writingVersion = false);
    }
  }

  Future<void> _undoRestore() async {
    final change = _undoVersion;
    if (change == null ||
        _writingVersion ||
        _historyOpen ||
        _pickingFiles ||
        _composing) {
      return;
    }
    final note = change.applied.note;
    await _enqueue(() async {
      if (!mounted ||
          !_visible ||
          !editing ||
          live ||
          _writingVersion ||
          !identical(_undoVersion, change) ||
          !identical(widget.current, note) ||
          !identical(editingNote, note) ||
          !identical(widget.project, change.applied.project)) {
        return false;
      }
      final data = widget.store?.document.data;
      if (data == null ||
          !change.current(data) ||
          !_draftMatches() ||
          _otherEditor(note) ||
          !_canEditNote(note)) {
        _refresh(() => _undoVersion = null);
        _notify('Заметка или доступ изменились. Отмена недоступна.');
        return false;
      }
      final before = bodyCtrl.value;
      final offset = changeOffset(before.text, change.original);
      late VoidCallback redo;
      _refresh(() => _writingVersion = true);
      try {
        final ok = await widget.commit(
          () {
            redo = change.undo(data);
            bodyCtrl.value = TextEditingValue(
              text: change.original,
              selection: TextSelection.collapsed(offset: offset),
            );
          },
          () {
            redo();
            if (mounted &&
                identical(editingNote, note) &&
                bodyCtrl.text == change.original) {
              bodyCtrl.value = before;
            }
          },
        );
        if (!mounted || !identical(editingNote, note) || !_visible) return ok;
        if (ok) {
          _refresh(() {
            _undoVersion = null;
            _history = NoteHistory();
            status = 'Сохранено';
          });
          _locateOffset(offset);
        } else {
          // A bottom snackbar would cover the very action needed to retry.
          ScaffoldMessenger.of(context).removeCurrentSnackBar();
          _refresh(() => _undoFailed = true);
        }
        return ok;
      } finally {
        if (mounted) _refresh(() => _writingVersion = false);
      }
    });
  }
}

class _HistoryDialog extends StatefulWidget {
  const _HistoryDialog({
    required this.entries,
    required this.body,
    required this.title,
    required this.error,
    required this.compare,
  });
  final List<TextRevision> entries;
  final String body, title;
  final String? error;
  final NoteComparison Function(String) compare;

  @override
  State<_HistoryDialog> createState() => _HistoryDialogState();
}

class _HistoryDialogState extends State<_HistoryDialog> {
  int index = 0;
  bool full = false;
  Color color(VectorColor role) => context.appearance.color(role);
  TextRevision? get version =>
      widget.error == null ? widget.entries.elementAtOrNull(index) : null;
  final cache = <int, NoteComparison>{};
  NoteComparison get comparison =>
      cache.putIfAbsent(index, () => widget.compare(version!.body));
  final scroll = ScrollController();
  @override
  void dispose() {
    scroll.dispose();
    super.dispose();
  }

  String date(DateTime at) {
    String pad(int n) => n.toString().padLeft(2, '0');
    return '${pad(at.day)}.${pad(at.month)}.${at.year} · ${pad(at.hour)}:${pad(at.minute)}:${pad(at.second)}';
  }

  TextStyle style(VectorColor role, {double size = 13, bool strong = false}) =>
      TextStyle(
        fontSize: size,
        height: 1.35,
        fontWeight: strong ? FontWeight.w600 : FontWeight.w400,
        color: color(role),
      );
  void choose(int i) {
    if (i < 0 || i >= widget.entries.length || i == index) return;
    setState(() {
      index = i;
      full = false;
    });
    if (scroll.hasClients) {
      final top = i * rowHeight;
      final pos = scroll.position;
      if (top < pos.pixels ||
          top + rowHeight > pos.pixels + pos.viewportDimension) {
        scroll.jumpTo(top.clamp(0, pos.maxScrollExtent));
      }
    }
  }

  double get rowHeight => MediaQuery.textScalerOf(context).scale(44) + 20;
  Widget versions() => ListView.builder(
    padding: EdgeInsets.zero,
    controller: scroll,
    itemExtent: rowHeight,
    itemCount: widget.entries.length,
    itemBuilder: (context, i) {
      final v = widget.entries[i], active = i == index;
      return Semantics(
        selected: active,
        button: true,
        child: Material(
          color: color(active ? VectorColor.accentSoft : VectorColor.bg2),
          child: InkWell(
            key: ValueKey('version-$i'),
            focusColor: color(VectorColor.accentLine),
            onTap: () => choose(i),
            child: Padding(
              padding: const EdgeInsets.symmetric(horizontal: 14),
              child: Column(
                mainAxisAlignment: MainAxisAlignment.center,
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    date(v.at),
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: style(
                      active ? VectorColor.accent : VectorColor.text1,
                      strong: true,
                    ),
                  ),
                  const SizedBox(height: 4),
                  Text(
                    v.beforeRestore ? 'До восстановления' : 'До правки',
                    style: style(VectorColor.text2, size: 12),
                  ),
                ],
              ),
            ),
          ),
        ),
      );
    },
  );
  Widget arrow(int delta) => IconButton(
    tooltip: delta > 0 ? 'Предыдущая версия · ↓' : 'Следующая версия · ↑',
    onPressed: index + delta < 0 || index + delta >= widget.entries.length
        ? null
        : () => choose(index + delta),
    icon: VectorIcon(
      delta > 0 ? Icons.chevron_right : Icons.chevron_left,
      size: 18,
    ),
    visualDensity: VisualDensity.compact,
  );
  Widget compactVersions() => Row(
    children: [
      arrow(-1),
      Expanded(
        child: Semantics(
          liveRegion: true,
          child: Text(
            '${index + 1} из ${widget.entries.length}   ·   ${date(version!.at)}',
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            textAlign: TextAlign.center,
            style: style(VectorColor.accent, strong: true),
          ),
        ),
      ),
      arrow(1),
    ],
  );
  Widget fileRow(FileChange row) {
    final ref = row.ref;
    final file = ref.file;
    final problem =
        ref.problem ??
        (file != null && !hasAttachmentData(file) ? 'Нет данных файла' : null);
    final (label, icon) = switch (row.change) {
      ReferenceChange.added => ('Вернётся ссылка', Icons.add),
      ReferenceChange.removed => ('Уйдёт ссылка', Icons.remove),
      ReferenceChange.kept => ('Без изменений', Icons.link),
    };
    final tone = problem != null
        ? VectorColor.warn
        : row.change == ReferenceChange.kept
        ? VectorColor.text3
        : VectorColor.accent;
    final size = file?['size'];
    final details = size is int && problem == null
        ? ' · ${size < 1024 ? '$size Б' : '${(size / 1024).round()} КиБ'}'
        : '';
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 3),
      child: Row(
        children: [
          VectorIcon(
            problem == null ? icon : Icons.link_off,
            size: 16,
            color: color(tone),
          ),
          const SizedBox(width: 7),
          Expanded(
            child: Text(
              '${ref.name}$details',
              style: style(VectorColor.text1, size: 12.5),
            ),
          ),
          const SizedBox(width: 8),
          Flexible(
            child: Text(
              problem ?? label,
              textAlign: TextAlign.end,
              style: style(tone, size: 12),
            ),
          ),
        ],
      ),
    );
  }

  Widget block(
    String label,
    String text, {
    bool next = false,
    bool selectable = false,
  }) {
    final value = text.isEmpty ? 'Пустая версия' : text;
    final tone = next ? VectorColor.accent : VectorColor.text2;
    return Container(
      padding: const EdgeInsets.only(left: 10),
      margin: const EdgeInsets.only(bottom: 11),
      decoration: BoxDecoration(
        border: Border(
          left: BorderSide(
            width: 2,
            color: color(next ? VectorColor.accent : VectorColor.stroke4),
          ),
        ),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Text(label, style: style(tone, size: 12, strong: true)),
          const SizedBox(height: 3),
          if (selectable)
            SelectableText(value, style: style(VectorColor.text1, size: 14))
          else
            Text(
              text.isEmpty ? '—' : text,
              maxLines: 4,
              overflow: TextOverflow.ellipsis,
              style: style(
                next ? VectorColor.text1 : VectorColor.text2,
                size: 14,
              ),
            ),
        ],
      ),
    );
  }

  Widget preview(TextRevision v) {
    final diff = comparison;
    final missing = diff.files.any(
      (row) =>
          row.change != ReferenceChange.removed &&
          (row.ref.problem != null || !hasAttachmentData(row.ref.file!)),
    );
    final showFull = full || v.body == widget.body;
    return ColoredBox(
      color: color(VectorColor.bg1),
      child: SingleChildScrollView(
        key: ValueKey((index, full)),
        primary: false,
        padding: const EdgeInsets.fromLTRB(16, 8, 16, 12),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Row(
              children: [
                Expanded(
                  child: Semantics(
                    liveRegion: true,
                    child: Text(
                      showFull
                          ? 'Выбранная версия'
                          : 'Изменения со строки ${diff.line}',
                      style: style(VectorColor.text2, size: 12.5, strong: true),
                    ),
                  ),
                ),
                if (v.body != widget.body)
                  TextButton(
                    onPressed: () => setState(() => full = !full),
                    style: vectorActionStyle(appearance: context.appearance),
                    child: Text(full ? 'Сравнить' : 'Весь текст'),
                  ),
              ],
            ),
            if (showFull)
              SelectableText(
                v.body.isEmpty ? 'Пустая версия' : v.body,
                style: style(VectorColor.text1, size: 14),
              )
            else ...[
              block('Сейчас', diff.before),
              block(
                'После восстановления',
                diff.files.isEmpty && v.body.length < 320 ? v.body : diff.after,
                next: true,
                selectable: diff.files.isEmpty && v.body.length < 320,
              ),
            ],
            if (diff.files.isNotEmpty) ...[
              Divider(height: 13, color: color(VectorColor.stroke2)),
              Text(
                'Вложения · ссылки в тексте',
                style: style(VectorColor.text2, size: 12, strong: true),
              ),
              for (final row in diff.files) fileRow(row),
              const SizedBox(height: 4),
              Text(
                missing
                    ? 'Нет доступной копии. Вернётся только текст ссылки.'
                    : 'Файлы проекта и их содержимое не изменятся.',
                style: style(
                  missing ? VectorColor.warn : VectorColor.text3,
                  size: 12,
                ),
              ),
            ],
          ],
        ),
      ),
    );
  }

  void restore() {
    final v = version;
    if (v != null && v.body != widget.body) Navigator.pop(context, v);
  }

  @override
  Widget build(BuildContext context) {
    final v = version;
    final same = v?.body == widget.body;
    final small =
        MediaQuery.sizeOf(context).width <
        720 * MediaQuery.textScalerOf(context).scale(1);
    return Dialog(
      insetPadding: EdgeInsets.all(small ? 12 : 22),
      backgroundColor: color(VectorColor.bg2),
      surfaceTintColor: Colors.transparent,
      elevation: 0,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(9),
        side: BorderSide(color: color(VectorColor.stroke3)),
      ),
      child: CallbackShortcuts(
        bindings: {
          const SingleActivator(LogicalKeyboardKey.arrowDown): () =>
              choose(index + 1),
          const SingleActivator(LogicalKeyboardKey.arrowUp): () =>
              choose(index - 1),
          const SingleActivator(LogicalKeyboardKey.enter, control: true):
              restore,
        },
        child: Focus(
          autofocus: true,
          child: ConstrainedBox(
            constraints: BoxConstraints(
              maxWidth: 920,
              maxHeight: v == null ? 270 : 580,
            ),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Padding(
                  padding: const EdgeInsets.fromLTRB(16, 12, 16, 10),
                  child: Row(
                    children: [
                      VectorIcon(
                        Icons.history,
                        size: 20,
                        color: color(VectorColor.accent),
                      ),
                      const SizedBox(width: 9),
                      Flexible(
                        child: Text(
                          'История версий',
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: style(
                            VectorColor.text1,
                            size: 17,
                            strong: true,
                          ),
                        ),
                      ),
                      const SizedBox(width: 14),
                      Expanded(
                        child: Text(
                          widget.error == null ? widget.title : '',
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: style(VectorColor.text2),
                        ),
                      ),
                    ],
                  ),
                ),
                Divider(height: 1, color: color(VectorColor.stroke2)),
                if (v != null && small) compactVersions(),
                Expanded(
                  child: v == null
                      ? Center(
                          child: Padding(
                            padding: const EdgeInsets.all(14),
                            child: Text(
                              widget.error ?? 'Прошлых версий пока нет. Измените текст и сохраните заметку.',
                              textAlign: TextAlign.center,
                              style: style(VectorColor.text2),
                            ),
                          ),
                        )
                      : Row(
                          crossAxisAlignment: CrossAxisAlignment.stretch,
                          children: [
                            if (!small)
                              SizedBox(
                                width: MediaQuery.textScalerOf(context)
                                    .scale(212),
                                child: versions(),
                              ),
                            Expanded(child: preview(v)),
                          ],
                        ),
                ),
                Divider(height: 1, color: color(VectorColor.stroke2)),
                Padding(
                  padding: const EdgeInsets.symmetric(
                    horizontal: 12,
                    vertical: 10,
                  ),
                  child: Row(
                    children: [
                      Expanded(
                        child: Text(
                          v == null
                              ? ''
                              : same
                              ? 'Текст совпадает с текущим.'
                              : 'Текущий текст останется в истории.',
                          style: style(VectorColor.text2, size: 12),
                        ),
                      ),
                      TextButton(
                        style: vectorActionStyle(
                          appearance: context.appearance,
                        ),
                        onPressed: () => Navigator.pop(context),
                        child: const Text('Закрыть'),
                      ),
                      if (v != null && !same) ...[
                        const SizedBox(width: 6),
                        Tooltip(
                          message: 'Восстановить текст · Ctrl+Enter',
                          child: TextButton(
                            style: vectorActionStyle(
                              appearance: context.appearance,
                              primary: true,
                            ),
                            onPressed: restore,
                            child: const Text('Восстановить'),
                          ),
                        ),
                      ],
                    ],
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}
