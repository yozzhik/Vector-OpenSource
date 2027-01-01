part of 'project_notes.dart';

extension _NoteFiles on _ProjectNotesState {
  Widget _attachmentButton() => TextFieldTapRegion(
    child: _iconButton(
      tooltip: 'Прикрепить к заметке · Ctrl+Shift+U',
      icon: const VectorIcon(Icons.attach_file, size: 18),
      onPressed: _pickingFiles || _writingVersion ? null : _attachFiles,
      size: 30,
    ),
  );

  Future<void> _attachFiles() async {
    final note = editingNote;
    if (note == null ||
        note['mdImport'] != null ||
        _pickingFiles ||
        _historyOpen ||
        _writingVersion ||
        live ||
        _composing ||
        !_canEditNote(note)) {
      return;
    }
    final project = widget.project;
    final doc = widget.store?.document;
    final space = doc?.data['activeWs'];
    final list = project['attachments'];
    final names = files.map((f) => f['name'].toString()).toList();
    final folderId = _validFolder(note['folderId']);
    final draft = bodyCtrl.value;
    final title = titleCtrl.text;
    final old = note['body'];
    bool current() =>
        mounted &&
        _visible &&
        section == 0 &&
        editing &&
        !live &&
        identical(widget.current, note) &&
        identical(editingNote, note) &&
        identical(widget.project, project) &&
        identical(doc, widget.store?.document) &&
        doc?.data['activeWs'] == space &&
        _canEditNote(note);
    bool valid() =>
        current() &&
        !_historyOpen &&
        !_composing &&
        titleCtrl.text == title &&
        bodyCtrl.text == draft.text &&
        (note['body'] == old || _draftMatches()) &&
        identical(list, project['attachments']) &&
        files.length == names.length &&
        names.indexed.every((entry) => files[entry.$1]['name'] == entry.$2) &&
        _validFolder(note['folderId']) == folderId &&
        (folderId == null ||
            folders.any((f) => f['id'] == folderId && _canOrganize(f))) &&
        widget.store?.recovery?.maySaveNote(note) != false;
    _refresh(() => _pickingFiles = true);
    try {
      final picked = await openFiles();
      if (picked.isEmpty || !current()) return;
      final batch = await readLabFiles(
        [for (final file in picked) file.path],
        folder: folderId,
        order: _nextOrder(folderId),
        existing: names,
      );
      if (!current()) return;
      if (batch.added.isEmpty) {
        _notify('Файл больше 2 МиБ. Выберите другой.');
        return;
      }
      final refs = batch.added
          .map(
            (file) => labReference((
              type: LabTargetType.file,
              id: file['id'] as String,
              title: file['name'] as String,
              key: 'file:${project['id']}:${file['id']}',
              item: file,
              project: project,
            )),
          )
          .join('\n');
      final offset = draft.selection.isValid
          ? draft.selection.end
          : draft.text.length;
      final leading = offset > 0 && draft.text[offset - 1] != '\n' ? '\n' : '';
      final trailing = offset < draft.text.length && draft.text[offset] != '\n'
          ? '\n'
          : '';
      final inserted = '$leading$refs$trailing';
      final next = TextEditingValue(
        text: draft.text.replaceRange(offset, offset, inserted),
        selection: TextSelection.collapsed(offset: offset + inserted.length),
      );
      await _enqueue(() async {
        if (!valid()) {
          if (current()) {
            _notify('Заметка или файлы изменились. Повторите выбор.');
          }
          return false;
        }
        saveTimer?.cancel();
        final hadFiles = project.containsKey('attachments');
        final dest = list as List? ?? <JsonObject>[];
        late VoidCallback undo;
        _refresh(() => _writingVersion = true);
        final ok = await widget.commitInEditor(
          () {
            project['attachments'] = dest;
            dest.addAll(batch.added);
            undo = _history.write(
              note,
              next.text,
              title: title.trim().isEmpty ? 'Без названия' : title.trim(),
            );
            bodyCtrl.value = next;
          },
          () {
            undo();
            dest.removeWhere(batch.added.contains);
            if (dest.isEmpty &&
                list == null &&
                identical(project['attachments'], dest)) {
              if (hadFiles) {
                project['attachments'] = null;
              } else {
                project.remove('attachments');
              }
            }
            if (mounted &&
                identical(editingNote, note) &&
                bodyCtrl.text == next.text) {
              bodyCtrl.value = draft;
            }
          },
        );
        if (!current()) return ok;
        if (ok) {
          _history = NoteHistory();
          _undoVersion = null;
          widget.store?.recovery?.savedNote(note, fresh: _draftMatches());
          if (batch.skipped > 0) {
            _notify('Пропущено файлов больше 2 МиБ: ${batch.skipped}');
          }
        }
        _refresh(() => status = ok ? 'Сохранено' : 'Ошибка сохранения');
        return ok;
      });
    } catch (_) {
      if (current()) {
        _notify('Не удалось добавить файлы. Проверьте размер и доступ.');
      }
    } finally {
      if (mounted) {
        _refresh(() {
          _pickingFiles = false;
          _writingVersion = false;
        });
        if (current()) {
          bodyFocus.requestFocus();
          if (bodyCtrl.selection.isValid) {
            _scrollToOffset(bodyCtrl.selection.extentOffset);
          }
        }
      }
    }
  }
}
