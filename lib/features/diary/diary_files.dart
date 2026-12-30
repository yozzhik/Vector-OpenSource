part of 'diary_page.dart';

/// Capture the actual local note before opening a picker. Re-resolve the
/// binding after each wait, including inside the preview dialog.
class DiaryFiles {
  DiaryFiles._(this.draft, this.note, this.key, this.items);
  final DiaryDraft draft;
  final JsonObject note;
  final DiaryBinding key;
  final List<JsonObject> items;
  static const stale = FormatException(
    'Запись или доступ изменились. Откройте вложения заново.',
  );

  static DiaryFiles? of(DiaryDraft draft) {
    final day = draft._note;
    if (day == null ||
        draft.empty ||
        !draft.available ||
        !draft._activeNote ||
        day['id'] is! String ||
        (day['id'] as String).isEmpty) {
      return null;
    }
    final selected = draft._selected;
    final note = selected ?? day;
    final DiaryBinding key = (
      workspace: draft._space as String,
      date: draft.day,
      dayId: day['id'] as String,
      noteId: note['id'] as String,
      extra: selected != null,
    );
    final items = DiaryFile.entries(note, key);
    if (items == null) return null;
    return DiaryFiles._(draft, note, key, items);
  }

  bool current({JsonObject? file, bool write = false}) {
    final live = of(draft);
    return live != null &&
        identical(live.note, note) &&
        key == live.key &&
        (file == null || live.items.contains(file)) &&
        (!write || (!draft.readOnly && !DiaryDraft._locked(file)));
  }

  void _check({JsonObject? file, bool write = false}) {
    if (!current(file: file, write: write)) throw stale;
  }

  Future<void> _commit(List<JsonObject> next) async {
    final before = note[DiaryFile.field];
    final had = note.containsKey(DiaryFile.field);
    note[DiaryFile.field] = next;
    try {
      await draft.store.save();
    } catch (_) {
      if (identical(note[DiaryFile.field], next)) {
        if (had) {
          note[DiaryFile.field] = before;
        } else {
          note.remove(DiaryFile.field);
        }
      }
      rethrow;
    } finally {
      draft._refreshFiles();
    }
  }

  Future<bool> attach(Future<String?> Function() pick) async {
    if (draft._fileBusy) return false;
    _check(write: true);
    draft._fileBusy = true;
    try {
      final path = await pick();
      if (path == null) return false;
      _check(write: true);
      final file = await DiaryFile.read(path, draft.store.directory.path, key);
      _check(write: true);
      await draft.flush();
      _check(write: true);
      final live = of(draft)!.items;
      if (live.any(
        (f) =>
            f['id'] == file['id'] ||
            (f['sha256'] == file['sha256'] && f['name'] == file['name']),
      )) {
        throw const FormatException(
          'Этот файл уже прикреплён. Проверьте также архив заметки.',
        );
      }
      await _commit([...live, file]);
      return true;
    } finally {
      draft._fileBusy = false;
    }
  }

  Future<void> archive(JsonObject file, bool archived) async {
    if (draft._fileBusy) return;
    _check(file: file, write: true);
    if ((file['archived'] == true) == archived) return;
    draft._fileBusy = true;
    try {
      await draft.flush();
      _check(file: file, write: true);
      await _commit([
        for (final f in of(draft)!.items)
          if (identical(f, file)) {...file, 'archived': archived} else f,
      ]);
    } finally {
      draft._fileBusy = false;
    }
  }

  Future<FileVersion> inspect(JsonObject file) async {
    _check(file: file);
    final snapshot = JsonObject.of(file);
    final result = await DiaryFile.inspect(snapshot);
    _check(file: file);
    if (!mapEquals(snapshot, file)) throw stale;
    return result;
  }

  Future<bool> copy(
    JsonObject file,
    Future<String?> Function(String) pick,
  ) async {
    _check(file: file);
    final snapshot = JsonObject.of(file);
    final path = await pick(file['name']);
    if (path == null) return false;
    if (!mapEquals(snapshot, file)) throw stale;
    final version = await inspect(file);
    _check(file: file);
    await DiaryFile.saveCopy(
      path,
      draft.store.directory.path,
      snapshot['name'],
      version,
    );
    return true;
  }
}

class _DiaryFileBar extends StatefulWidget {
  const _DiaryFileBar({super.key, required this.draft});
  final DiaryDraft draft;
  @override
  State<_DiaryFileBar> createState() => _DiaryFileBarState();
}

class _DiaryFileBarState extends State<_DiaryFileBar> {
  bool busy = false;
  String? selectedId;
  Color c(VectorColor role) => context.appearance.color(role);
  void message(String text) {
    if (mounted) {
      ScaffoldMessenger.of(context)
        ..removeCurrentSnackBar()
        ..showSnackBar(SnackBar(content: Text(text)));
    }
  }

  Future<void> run(Future<void> Function() action) async {
    if (busy) return;
    setState(() => busy = true);
    try {
      await action();
    } on FormatException catch (e) {
      message(
        e.source == null ? e.message : 'Не удалось проверить содержимое файла.',
      );
    } catch (_) {
      message(
        'Не удалось прочитать или сохранить файл. Проверьте доступ и место на диске.',
      );
    } finally {
      if (mounted) setState(() => busy = false);
    }
  }

  Future<void> attach() async {
    final files = DiaryFiles.of(widget.draft);
    if (files == null || widget.draft.readOnly) return;
    await run(() async {
      final added = await files.attach(() async {
        final file = await openFile(
          acceptedTypeGroups: [
            const XTypeGroup(
              label: 'Документы и изображения до 2 МиБ',
              extensions: DiaryFile.formats,
            ),
          ],
        );
        return mounted && identical(widget.draft, files.draft)
            ? file?.path
            : null;
      });
      if (added) selectedId = null;
    });
  }

  String size(JsonObject f) {
    final bytes = f['size'] as int;
    return bytes < 1024
        ? '$bytes Б'
        : '${(bytes / 1024).toStringAsFixed(1)} КиБ';
  }

  Future<void> review(DiaryFiles files, JsonObject file) => run(() async {
    final original = JsonObject.of(file);
    final version = await files.inspect(file);
    bool current() =>
        mounted &&
        identical(widget.draft, files.draft) &&
        files.current(file: file) &&
        mapEquals(original, file);
    if (!mounted || !current()) return;
    final save = await showVectorDialog<bool>(
      context: context,
      builder: (ctx) => CallbackShortcuts(
        bindings: {
          const SingleActivator(LogicalKeyboardKey.escape): () =>
              Navigator.pop(ctx),
        },
        child: Focus(
          autofocus: true,
          child: StreamBuilder<void>(
            stream: files.draft.store.changes,
            builder: (_, _) => !current()
                ? VectorDialog(
                    title: const Text('Вложение недоступно'),
                    content: const Text('Откройте запись заново.'),
                    confirmLabel: 'Закрыть',
                    onConfirm: () => Navigator.pop(ctx),
                  )
                : VectorDialog(
                    title: Text(
                      file['name'],
                      maxLines: 2,
                      overflow: TextOverflow.ellipsis,
                    ),
                    content: Column(
                      mainAxisSize: MainAxisSize.min,
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          '${version.type}  ·  ${size(file)}  ·  ${shortCalendarDate(files.key.date, '')}',
                          style: TextStyle(color: c(VectorColor.accent)),
                        ),
                        const SizedBox(height: 12),
                        Text(
                          version.excerpt ?? 'Можно сохранить копию под новым именем. Перед открытием проверьте источник.',
                          maxLines: 7,
                          overflow: TextOverflow.ellipsis,
                        ),
                        const SizedBox(height: 16),
                        Text(
                          'SHA-256  ·  ${version.hash}',
                          style: TextStyle(
                            fontSize: 12,
                            color: c(VectorColor.text2),
                          ),
                        ),
                        const SizedBox(height: 10),
                        const Text(
                          'Личное вложение. Входит в незашифрованную резервную копию.',
                        ),
                      ],
                    ),
                    confirmLabel: 'Сохранить копию',
                    cancelLabel: 'Закрыть',
                    onConfirm: () => Navigator.pop(ctx, true),
                  ),
          ),
        ),
      ),
    );
    if (save != true || !current()) return;
    if (await files.copy(file, (name) async {
      final dest = await getSaveLocation(suggestedName: name);
      return current() ? dest?.path : null;
    })) {
      message('Копия сохранена');
    }
  });

  @override
  Widget build(BuildContext context) {
    final files = DiaryFiles.of(widget.draft);
    final readonly = widget.draft.readOnly;
    final items = files?.items ?? const <JsonObject>[];
    final active = items.where((f) => f['archived'] != true).toList();
    final archived = items.where((f) => f['archived'] == true).toList();
    final chosen =
        active.where((f) => f['id'] == selectedId).firstOrNull ??
        active.lastOrNull;
    Widget row(JsonObject file) => TextButton.icon(
      style: vectorActionStyle(appearance: context.appearance),
      icon: VectorIcon(
        Icons.insert_drive_file_outlined,
        size: 16,
        color: c(VectorColor.accent),
      ),
      onPressed: busy ? null : () => review(files!, file),
      label: Text(
        '${file['name']}  ·  ${size(file)}',
        overflow: TextOverflow.ellipsis,
        maxLines: 1,
      ),
    );
    Widget menu(
      List<JsonObject> list, {
      bool restore = false,
    }) => PopupMenuButton<JsonObject>(
      enabled: !busy,
      tooltip: restore ? 'Вернуть файл из архива' : 'Все вложения',
      color: c(VectorColor.bg2),
      popUpAnimationStyle: MediaQuery.disableAnimationsOf(context)
          ? AnimationStyle.noAnimation
          : null,
      onSelected: (file) {
        setState(() => selectedId = file['id']);
        if (restore) {
          run(() => files!.archive(file, false));
        } else {
          review(files!, file);
        }
      },
      itemBuilder: (_) => [
        for (final f in list)
          PopupMenuItem(
            value: f,
            height: 38,
            enabled: !restore || (!readonly && !DiaryDraft._locked(f)),
            child: Text(
              '${restore ? "Вернуть · " : ""}${f['name']} · ${size(f)} · ${(f['sha256'] as String).substring(0, 8)}',
              maxLines: 2,
              overflow: TextOverflow.ellipsis,
              style: TextStyle(fontSize: 13, color: c(VectorColor.text1)),
            ),
          ),
      ],
      child: Padding(
        padding: const EdgeInsets.all(8),
        child: Text(
          '${restore ? "Архив" : "Все"} · ${list.length}',
          style: TextStyle(fontSize: 13, color: c(VectorColor.text2)),
        ),
      ),
    );
    return Row(
      children: [
        if (!readonly)
          Tooltip(
            message: widget.draft.empty
                ? 'Сначала введите название или текст'
                : 'Ctrl+Shift+U · до 2 МиБ · файл войдёт в личную копию',
            child: TextButton.icon(
              style: vectorActionStyle(appearance: context.appearance),
              onPressed: busy || files == null ? null : attach,
              icon: VectorIcon(
                Icons.attach_file,
                size: 17,
                color: c(
                  files == null ? VectorColor.text3 : VectorColor.accent,
                ),
              ),
              label: const Text('Прикрепить файл'),
            ),
          ),
        if (files == null && !widget.draft.empty)
          const Expanded(child: Text('Вложения недоступны'))
        else if (chosen != null) ...[
          Flexible(child: row(chosen)),
          if (!readonly && !DiaryDraft._locked(chosen))
            IconButton(
              tooltip: 'В архив вложений',
              onPressed: busy
                  ? null
                  : () => run(() => files!.archive(chosen, true)),
              icon: const VectorIcon(Icons.archive_outlined, size: 16),
            ),
          if (active.length > 1) menu(active),
        ],
        if (archived.isNotEmpty) menu(archived, restore: true),
      ],
    );
  }
}
