part of 'project_notes.dart';

class _LabMenuItem {
  const _LabMenuItem(
    this.key,
    this.label, {
    this.danger = false,
    this.checked = false,
  }) : header = false,
       divider = false;
  const _LabMenuItem.header(this.label)
    : key = null,
      header = true,
      danger = false,
      checked = false,
      divider = false;
  const _LabMenuItem.divider()
    : key = null,
      label = '',
      header = false,
      danger = false,
      checked = false,
      divider = true;
  final String? key;
  final String label;
  final bool header;
  final bool danger;
  final bool checked;
  final bool divider;
}

extension _LabMenu on _ProjectNotesState {
  Future<String?> _showLabMenu(Offset pos, List<_LabMenuItem> items) {
    return showMenu<String>(
      popUpAnimationStyle: VectorMotion.menu(context),
      clipBehavior: Clip.antiAlias,
      context: context,
      position: menuAnchor(context, pos),
      items: _labEntries(items),
    ).then((value) => value == 'section' ? null : value);
  }

  List<PopupMenuEntry<String>> _labEntries(List<_LabMenuItem> items) => [
    for (final it in items)
      if (it.divider)
        const PopupMenuDivider(height: 9)
      else
        PopupMenuItem<String>(
          value: it.key,
          enabled: !it.header && it.key != null,
          height: it.header ? 28 : 34,
          padding: const EdgeInsets.symmetric(horizontal: 12),
          child: CommandLabel(
            it.key,
            it.label,
            danger: it.danger,
            checked: it.checked,
            heading: it.header,
            icon: it.key == 'new' ? Icons.create_new_folder_outlined : null,
          ),
        ),
  ];

  List<_LabMenuItem> _labMenuItems(
    String kind,
    JsonObject? item, {
    bool header = false,
  }) {
    final current =
        kind == 'note' &&
        item != null &&
        widget.store != null &&
        identical(item, widget.current);
    final noteActions = [
      if (current && item['mdImport'] == null && !live)
        const _LabMenuItem('attach', 'Прикрепить к заметке'),
      if (current) const _LabMenuItem('history', 'История версий'),
    ];
    if (header && kind == 'note') {
      return [
        ...noteActions,
        const _LabMenuItem('rename', 'Переименовать'),
        const _LabMenuItem.divider(),
        const _LabMenuItem('delete', 'Удалить заметку', danger: true),
      ];
    }
    if (kind == 'folder') {
      return [
        const _LabMenuItem('new-note', 'Новая заметка'),
        const _LabMenuItem('new', 'Новая подпапка'),
        const _LabMenuItem('sort', 'Сортировка'),
        const _LabMenuItem('rename', 'Переименовать'),
        const _LabMenuItem('move', 'Переместить'),
        const _LabMenuItem.divider(),
        const _LabMenuItem('delete', 'Удалить', danger: true),
      ];
    }
    return [
      ...noteActions,
      const _LabMenuItem('rename', 'Переименовать'),
      const _LabMenuItem('move', 'Переместить'),
      const _LabMenuItem.divider(),
      const _LabMenuItem('delete', 'Удалить', danger: true),
    ];
  }

  Widget _moreButton(String kind, JsonObject item, {bool header = false}) {
    final color = _color;
    final spec = _labMenuItems(kind, item, header: header);
    return Builder(
      builder: (buttonContext) => PopupMenuButton<String>(
        popUpAnimationStyle: VectorMotion.menu(context),
        clipBehavior: Clip.antiAlias,
        enabled: _canOrganize(item),
        tooltip: header ? 'Ещё' : 'Действия',
        padding: EdgeInsets.zero,
        constraints: const BoxConstraints(minWidth: 190, maxWidth: 310),
        position: PopupMenuPosition.under,
        onOpened: () {
          final box = buttonContext.findRenderObject() as RenderBox?;
          if (box != null && box.hasSize) {
            popupPos = box.localToGlobal(Offset(0, box.size.height + 4));
          }
        },
        itemBuilder: (_) => _labEntries(spec),
        onSelected: (action) =>
            _menuSelected(action, kind, item, popupPos, header: header),
        child: SizedBox.square(
          dimension: header ? 28 : 24,
          child: Center(
            child: VectorIcon(
              Icons.more_horiz,
              size: header ? 16 : 14,
              color: color(VectorColor.text3),
            ),
          ),
        ),
      ),
    );
  }

  Future<void> _openLabMenu(
    Offset pos, {
    String kind = 'root',
    JsonObject? item,
  }) async {
    if (!_canOrganize(item)) return;
    final items = kind == 'root'
        ? const [
            _LabMenuItem('new-note', 'Новая заметка'),
            _LabMenuItem('new-folder', 'Новая папка'),
            _LabMenuItem.divider(),
            _LabMenuItem('sort', 'Сортировка'),
          ]
        : _labMenuItems(kind, item);
    final action = await _showLabMenu(pos, items);
    if (!mounted || action == null) return;
    await _menuSelected(action, kind, item, pos);
  }

  Future<void> _menuSelected(
    String action,
    String kind,
    JsonObject? item,
    Offset pos, {
    bool header = false,
  }) async {
    if (!mounted || !_canOrganize(item)) return;
    switch (action) {
      case 'attach':
        if (item == null ||
            !identical(widget.current, item) ||
            live ||
            !_canEditNote(item)) {
          return;
        }
        if (_drawer) _refresh(() => _drawer = false);
        if (!editing) _beginEdit(item, focusBody: true);
        await _attachFiles();
        return;
      case 'history':
        if (item != null && identical(widget.current, item)) {
          await _openHistory(item);
        }
        return;
      case 'new':
        if (item != null) _startNewFolder(item['id'] as String);
        return;
      case 'new-note':
        _refresh(() => folder = _validFolder(item?['id']));
        await _createNote();
        return;
      case 'new-folder':
        _startNewFolder(null);
        return;
      case 'sort':
        await _openSortMenu(
          pos,
          kind: kind == 'folder' ? 'folder' : 'root',
          item: item,
        );
        return;
      case 'rename':
        if (item == null) return;
        if (header) {
          await _beginEditFromMenu(item);
        } else {
          _startRename(kind, item);
        }
        return;
      case 'move':
        if (item == null) return;
        await _openMoveMenu(pos, kind, item);
        return;
      case 'delete':
        if (item == null) return;
        await _deleteLabItem(kind, item);
        return;
    }
  }

  Future<void> _beginEditFromMenu(JsonObject note) async {
    if (editing && !await _flushDraft()) return;
    if (!mounted) return;
    _beginEdit(note, focusTitle: true);
  }

  Future<void> _openSortMenu(
    Offset pos, {
    required String kind,
    JsonObject? item,
  }) async {
    final current = kind == 'folder'
        ? (folders.where((f) => f['id'] == item?['id']).firstOrNull?['sort'] ??
              'manual')
        : (widget.project['labSort'] ?? 'manual');
    final action = await _showLabMenu(pos, [
      const _LabMenuItem.header('Сортировка'),
      for (final (id, label) in const [
        ('manual', 'Ручная'),
        ('name', 'По алфавиту'),
        ('date', 'По дате создания'),
      ])
        _LabMenuItem(id, label, checked: id == current),
    ]);
    if (!mounted || action == null) return;
    final value = action == 'name' || action == 'date' ? action : 'manual';
    if (kind == 'folder') {
      final f = folders.where((x) => x['id'] == item?['id']).firstOrNull;
      if (f == null) return;
      final old = f['sort'];
      _ensureManualOrders(_fallbackEntries(f['id'] as String));
      await widget.commit(() => f['sort'] = value, () => f['sort'] = old);
    } else {
      final old = widget.project['labSort'];
      _ensureManualOrders(_fallbackEntries(null));
      await widget.commit(
        () => widget.project['labSort'] = value,
        () => widget.project['labSort'] = old,
      );
    }
  }

  Future<void> _openMoveMenu(Offset pos, String kind, JsonObject item) async {
    final current = kind == 'folder' ? _folderParent(item) : _leafParent(item);
    final blocked = kind == 'folder'
        ? _subtreeFolders(item['id'] as String)
        : const <String>{};
    final action = await _showLabMenu(pos, [
      const _LabMenuItem.header('Переместить в'),
      _LabMenuItem('__root__', 'Корень', checked: current == null),
      for (final f in folders)
        if (!blocked.contains(f['id']))
          _LabMenuItem(
            'folder:${f['id']}',
            f['name']?.toString() ?? '',
            checked: f['id'] == current,
          ),
    ]);
    if (!mounted || action == null) return;
    final dest = action == '__root__' ? null : action.substring(7);
    if (dest == current) return;
    await _performDrop(
      (kind: kind, id: item['id'].toString()),
      (
        key: 'move-menu',
        mode: 'move-menu',
        dest: dest,
        beforeKind: null,
        beforeId: null,
        afterKind: null,
        afterId: null,
      ),
    );
  }

  void _startNewFolder(String? parent) {
    final p = parent != null && folders.any((f) => f['id'] == parent)
        ? parent
        : null;
    var up = p;
    final seen = <String>{};
    while (up != null && seen.add(up)) {
      closed.remove(up);
      up =
          folders.where((f) => f['id'] == up).firstOrNull?['parentId']
              as String?;
    }
    _refresh(() {
      renamingKey = null;
      creatingFolder = true;
      creatingIn = p;
      folder = p;
      renameCtrl.text = '';
    });
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted || !creatingFolder || !_treeScroll.hasClients) return;
      // The inline field can be far beyond the current lazy viewport.
      final i = rows.indexWhere((r) => r.kind == 'new');
      if (i < 0) return;
      final position = _treeScroll.position;
      final y = 4 + i * _labRowHeight;
      if (y < position.pixels ||
          y + _labRowHeight > position.pixels + position.viewportDimension) {
        position.jumpTo(
          (y - position.viewportDimension / 2).clamp(
            0,
            position.maxScrollExtent,
          ),
        );
      }
      renameFocus.requestFocus();
      renameCtrl.selection = TextSelection.collapsed(
        offset: renameCtrl.text.length,
      );
    });
  }

  void _startRename(String kind, JsonObject item) {
    final id = item['id'].toString();
    _refresh(() {
      creatingFolder = false;
      creatingIn = null;
      renamingKey = _rowKey(kind, id);
      renameCtrl.text = (item[kind == 'note' ? 'title' : 'name'] ?? '')
          .toString();
    });
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted) return;
      renameFocus.requestFocus();
      renameCtrl.selection = TextSelection(
        baseOffset: 0,
        extentOffset: renameCtrl.text.length,
      );
    });
  }

  void _onRenameFocus() {
    renameBlur?.cancel();
    if (renameFocus.hasFocus) return;
    if (renamingKey == null && !creatingFolder) return;
    // A tap on a toolbar button can move focus in the same frame as the
    // inline field appears; finish only after focus stays away.
    renameBlur = Timer(const Duration(milliseconds: 120), () {
      if (mounted &&
          !renameFocus.hasFocus &&
          (renamingKey != null || creatingFolder)) {
        _finishRename();
      }
    });
  }

  Future<void> _finishRename({bool cancel = false}) async {
    if (savingRename) return;
    if (cancel || !_canWriteProject) {
      _refresh(() {
        renamingKey = null;
        creatingFolder = false;
        creatingIn = null;
      });
      return;
    }
    final name = renameCtrl.text.trim();
    if (creatingFolder) {
      if (name.isEmpty) {
        _refresh(() {
          creatingFolder = false;
          creatingIn = null;
        });
        return;
      }
      final parent = creatingIn;
      if (parent != null &&
          !folders.any((f) => f['id'] == parent && _canOrganize(f))) {
        _refresh(() {
          creatingFolder = false;
          creatingIn = null;
        });
        _notify('Папка больше недоступна.');
        return;
      }
      final siblings = _fallbackEntries(parent);
      final before = {
        for (final e in siblings)
          e.item: (
            had: e.item.containsKey('labOrder'),
            value: e.item['labOrder'],
          ),
      };
      final folderItem = <String, dynamic>{
        'id': newEntityId('lf'),
        'name': name,
        'parentId': parent,
        'created': DateTime.now().millisecondsSinceEpoch,
        'sort': 'manual',
        'labOrder': _nextOrder(parent),
      };
      savingRename = true;
      _refresh(() {
        creatingFolder = false;
        creatingIn = null;
      });
      final ok = await widget.commit(
        () {
          _ensureManualOrders(siblings);
          folderItem['labOrder'] = _orderAfter(siblings);
          folders.add(folderItem);
        },
        () {
          folders.remove(folderItem);
          for (final e in before.entries) {
            if (e.value.had) {
              e.key['labOrder'] = e.value.value;
            } else {
              e.key.remove('labOrder');
            }
          }
        },
      );
      savingRename = false;
      if (!mounted) return;
      if (ok) {
        _refresh(() => folder = folderItem['id']);
      } else {
        renameFocus.unfocus();
      }
      return;
    }
    final key = renamingKey;
    if (key == null) return;
    final separator = key.indexOf(':');
    if (separator < 0) return;
    final kind = key.substring(0, separator);
    final id = key.substring(separator + 1);
    final item = _findLabItem(kind, id);
    if (item == null || !_canOrganize(item)) {
      _refresh(() => renamingKey = null);
      return;
    }
    if (name.isEmpty) {
      _refresh(() => renamingKey = null);
      return;
    }
    final field = kind == 'note' ? 'title' : 'name';
    final old = item[field];
    if (old == name) {
      _refresh(() => renamingKey = null);
      return;
    }
    final sameNote = kind == 'note' && identical(editingNote, item);
    savingRename = true;
    _refresh(() => renamingKey = null);
    final ok = await widget.commit(
      () => item[field] = name,
      () => item[field] = old,
    );
    savingRename = false;
    if (ok && sameNote && mounted) {
      titleCtrl.text = name;
    }
  }

  Future<void> _deleteLabItem(String kind, JsonObject item) async {
    if (kind == 'note') {
      // Undo must bring back the last edit, even before the autosave delay.
      if (identical(editingNote, item) && editing) {
        if (!await _flushDraft() ||
            !mounted ||
            !_canOrganize(item) ||
            !identical(editingNote, item) ||
            !_draftMatches()) {
          return;
        }
      }
      final index = notes.indexOf(item);
      if (index < 0) return;
      final origin = widget.project;
      final document = widget.store?.document;
      final space = document?.data['activeWs'];
      bool stillHere() =>
          mounted &&
          identical(widget.project, origin) &&
          identical(widget.store?.document, document) &&
          document?.data['activeWs'] == space;
      final wasCurrent = widget.current?['id'] == item['id'];
      final back = wasCurrent ? _deletionOrigin(item) : null;
      if (identical(editingNote, item)) {
        _cancelTimers();
        editing = false;
        editingNote = null;
        live = false;
        split = false;
        liveLine = null;
        suggestions = const [];
        status = _labStatusAuto;
      }
      final title = item['title']?.toString() ?? '';
      final ok = await widget.commit(
        () => notes.removeAt(index),
        () => notes.insert(index.clamp(0, notes.length), item),
      );
      if (!ok || !stillHere()) return;
      if (wasCurrent) {
        bool available(NoteMention row) =>
            row.source.note['body'] == row.body &&
            row.source.note['id'] == row.id &&
            _canEditNote(row.source.note);
        if (back != null && available(back.row)) {
          widget.select(back.row.id as String);
          WidgetsBinding.instance.addPostFrameCallback((_) {
            if (stillHere() &&
                _visible &&
                !editing &&
                identical(widget.current, back.row.source.note) &&
                available(back.row)) {
              _revealMention(back.row, back.caret);
            }
          });
        } else {
          widget.select(notes.firstOrNull?['id'] as String? ?? '');
        }
      }
      _notify(
        back == null
            ? 'Заметка «${_trimChars(title, 36)}» удалена'
            : 'Заметка удалена. Ссылка сохранена.',
        action: SnackBarAction(
          label: 'Отменить',
          onPressed: () {
            if (!stillHere() ||
                !_canWriteProject ||
                _locked(item) ||
                notes.any((n) => n['id'] == item['id'])) {
              return;
            }
            widget.commit(
              () => notes.insert(index.clamp(0, notes.length), item),
              () => notes.remove(item),
            );
          },
        ),
      );
      return;
    }
    if (kind == 'file') {
      final index = files.indexOf(item);
      if (index < 0) return;
      final name = item['name']?.toString() ?? '';
      final ok = await widget.commit(
        () => files.removeAt(index),
        () => files.insert(index.clamp(0, files.length), item),
      );
      if (!ok || !mounted) return;
      _notify(
        'Файл «${_trimChars(name, 36)}» удалён',
        action: SnackBarAction(
          label: 'Отменить',
          onPressed: () {
            if (files.contains(item)) return;
            widget.commit(
              () => files.insert(index.clamp(0, files.length), item),
              () => files.remove(item),
            );
          },
        ),
      );
      return;
    }
    // Folder: children are lifted to the parent folder.
    final index = folders.indexOf(item);
    if (index < 0) return;
    final id = item['id'];
    final up = _folderParent(item);
    final affected = <JsonObject, String>{
      for (final f in folders)
        if (f['parentId'] == id) f: 'parentId',
      for (final x in [...notes, ...files])
        if (x['folderId'] == id) x: 'folderId',
    };
    final wasClosed = closed.contains(id);
    final wasSelected = folder == id;
    final name = item['name']?.toString() ?? '';
    final ok = await widget.commit(
      () {
        folders.removeAt(index);
        closed.remove(id);
        for (final e in affected.entries) {
          e.key[e.value] = up;
        }
        if (folder == id) folder = up;
      },
      () {
        folders.insert(index.clamp(0, folders.length), item);
        if (wasClosed) closed.add(id);
        for (final e in affected.entries) {
          e.key[e.value] = id;
        }
        if (wasSelected) folder = id;
      },
    );
    if (!ok || !mounted) return;
    _refresh(() {});
    _notify(
      'Папка «${_trimChars(name, 36)}» удалена, содержимое поднято выше',
      action: SnackBarAction(
        label: 'Отменить',
        onPressed: () {
          if (folders.contains(item)) return;
          widget.commit(
            () {
              folders.insert(index.clamp(0, folders.length), item);
              closed.remove(id);
              for (final e in affected.entries) {
                e.key[e.value] = id;
              }
            },
            () {
              folders.remove(item);
              for (final e in affected.entries) {
                e.key[e.value] = up;
              }
            },
          );
        },
      ),
    );
  }

  Future<void> _newLinkMenu(String rawTarget) async {
    final target = rawTarget.trim();
    final projectBefore = widget.project;
    final noteBefore = widget.current;
    final document = widget.store?.document;
    final space = document?.data['activeWs'];
    bool canCreate() =>
        _visible &&
        _canWriteProject &&
        identical(widget.project, projectBefore) &&
        identical(widget.current, noteBefore) &&
        identical(widget.store?.document, document) &&
        document?.data['activeWs'] == space &&
        !_workspaceLinks().hasName(widget.project, target);
    if (typedLabId.hasMatch(target) || !canCreate()) {
      _notify('Объект удалён или больше недоступен');
      return;
    }
    final pos = lastLabTapPosition == Offset.zero
        ? Offset(MediaQuery.sizeOf(context).width * .4, 220)
        : lastLabTapPosition;
    final action = await _showLabMenu(pos, [
      _LabMenuItem.header('«$target» ещё не существует'),
      const _LabMenuItem('project', 'Создать проект'),
      const _LabMenuItem('note', 'Создать заметку в проекте'),
    ]);
    if (!mounted || action == null) return;
    if (!canCreate()) {
      _notify('Объект или доступ изменились');
      return;
    }
    if (action == 'project') {
      final project = createProject(
        title: target,
        color: projectColors[widget.projects.length % projectColors.length],
        stages: false,
      );
      final ok = await widget.commit(
        () => widget.projects.add(project),
        () => widget.projects.remove(project),
      );
      if (ok && mounted) {
        _notify('Проект «$target» создан по ссылке');
      }
    } else if (action == 'note') {
      final note = <String, dynamic>{
        'id': newEntityId('n'),
        'title': target,
        'body': '',
        'updated': DateTime.now().millisecondsSinceEpoch,
        'pinned': false,
      };
      await widget.commit(() => notes.add(note), () => notes.remove(note));
    }
    if (mounted) _refresh(() {});
  }

  Future<void> _activateTarget(LabTarget target, {_AtLink? fromEditor}) async {
    if (!mounted || !TickerMode.valuesOf(context).enabled) return;
    final original = widget.current;
    final document = widget.store?.document;
    final space = document?.data['activeWs'];
    bool valid() =>
        _visible &&
        _hasProject &&
        identical(widget.current, original) &&
        identical(document, widget.store?.document) &&
        space == document?.data['activeWs'] &&
        _workspaceLinks().containsTarget(target);
    if (!valid()) {
      _notify('Объект удалён или больше недоступен');
      return;
    }
    // Another tab can already own the destination. Keep the source editor
    // alive until the shell actually changes its route.
    if (editing &&
        (!await _flushDraft() ||
            !mounted ||
            !_draftMatches() ||
            !TickerMode.valuesOf(context).enabled)) {
      return;
    }
    if (!valid()) {
      _notify('Объект удалён или больше недоступен');
      return;
    }
    if (target.type == LabTargetType.file) {
      await _openAttachment(target.item!);
      return;
    }
    if (target.type == LabTargetType.note) {
      if (fromEditor != null) _rememberSource(fromEditor, target);
      if (identical(target.project, widget.project)) {
        if (target.id != widget.current?['id']) widget.select(target.id);
      } else {
        widget.openNote(target.project, target.id);
      }
      return;
    }
    widget.openTarget(target);
  }

  Future<void> _openAttachment(JsonObject file) async {
    try {
      final origin = widget.project;
      await saveAttachmentToDisk(
        file,
        store: widget.store,
        available: () =>
            mounted &&
            _visible &&
            identical(origin, widget.project) &&
            _hasProject,
      );
    } catch (e) {
      _notify('Не удалось сохранить файл. $e');
    }
  }
}
