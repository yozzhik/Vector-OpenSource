part of 'project_notes.dart';

enum _LibraryView { tree, recent, pins }

extension _LabLibrary on _ProjectNotesState {
  bool get _canCreateHere => folder == null
      ? _canWriteProject
      : folders.any((f) => f['id'] == folder && _canOrganize(f));

  bool _canOrganize(JsonObject? item) =>
      _canWriteProject &&
      (item == null ||
          !_locked(item) &&
              (notes.contains(item)
                  ? _canEditNote(item)
                  : folders.contains(item) || files.contains(item)));

  void _setPanelWidth(double width) {
    _panelWidth.value = width;
    _rememberLayout();
  }

  void _chooseLibrary(_LibraryView mode) {
    if (creatingFolder || renamingKey != null) return;
    searchCtrl.clear();
    _refresh(() => _library = mode);
    final current = widget.current;
    if (mode == _LibraryView.tree && current != null) _scrollToNote(current);
  }

  Widget _libraryHeader() {
    final color = _color;
    return Padding(
      padding: const EdgeInsets.fromLTRB(12, 6, 8, 4),
      child: Row(
        children: [
          Expanded(
            child: Text(
              '${context.ui("Материалы")} · ${notes.length}',
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: TextStyle(
                fontWeight: FontWeight.w600,
                fontSize: 14,
                color: color(VectorColor.text1),
              ),
            ),
          ),
          if (!_narrow)
            PopupMenuButton<double>(
              popUpAnimationStyle: VectorMotion.menu(context),
              clipBehavior: Clip.antiAlias,
              tooltip: 'Ширина панели заметок',
              padding: EdgeInsets.zero,
              onSelected: _setPanelWidth,
              itemBuilder: (_) => [
                for (final item in const [
                  (212.0, 'Узкая'),
                  (_labPaneWidth, 'Обычная'),
                  (350.0, 'Широкая'),
                ])
                  CheckedPopupMenuItem(
                    value: item.$1,
                    checked: _panelWidth.value == item.$1,
                    child: Text('${item.$2} · ${item.$1.toInt()}'),
                  ),
              ],
              child: Center(
                child: SizedBox.square(
                  dimension: 28,
                  child: Center(
                    child: VectorIcon(
                      Icons.tune,
                      size: 16,
                      color: color(VectorColor.text3),
                    ),
                  ),
                ),
              ),
            ),
          _iconButton(
            tooltip: 'Скрыть дерево',
            icon: const VectorIcon(Icons.view_sidebar_outlined, size: 16),
            onPressed: () => _leaveTree(hide: true),
            size: 28,
          ),
        ],
      ),
    );
  }

  Widget _libraryTabs() {
    final color = _color;
    return Padding(
      padding: const EdgeInsets.fromLTRB(9, 6, 9, 3),
      child: Row(
        children: [
          for (final (mode, label, icon) in const [
            (_LibraryView.tree, 'Папки', Icons.folder_outlined),
            (_LibraryView.recent, 'Недавние', Icons.history),
            (
              _LibraryView.pins,
              'Закреплённые заметки',
              Icons.push_pin_outlined,
            ),
          ])
            Flexible(
              fit: FlexFit.tight,
              flex: mode == _LibraryView.pins
                  ? 4
                  : mode == _LibraryView.recent
                  ? 11
                  : 9,
              child: Semantics(
                selected: _library == mode,
                button: true,
                child: Tooltip(
                  message: label,
                  child: InkWell(
                    key: ValueKey('library-${mode.name}'),
                    borderRadius: BorderRadius.circular(6),
                    onTap: () => _chooseLibrary(mode),
                    child: AnimatedContainer(
                      duration: _motion,
                      height: 28,
                      alignment: Alignment.center,
                      decoration: BoxDecoration(
                        borderRadius: BorderRadius.circular(6),
                        color: _library == mode
                            ? color(VectorColor.accentSoft)
                            : Colors.transparent,
                      ),
                      child: mode == _LibraryView.pins
                          ? VectorIcon(
                              icon,
                              size: 16,
                              color: color(
                                _library == mode
                                    ? VectorColor.accent
                                    : VectorColor.text3,
                              ),
                            )
                          : Text(
                              label,
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                              style: TextStyle(
                                fontSize: 12.5,
                                fontWeight: FontWeight.w600,
                                color: color(
                                  _library == mode
                                      ? VectorColor.accent
                                      : VectorColor.text3,
                                ),
                              ),
                            ),
                    ),
                  ),
                ),
              ),
            ),
        ],
      ),
    );
  }

  Widget _creationRow() {
    final color = _color;
    final target = folders.where((f) => f['id'] == folder).firstOrNull;
    final canCreate = _canCreateHere && !_creatingNote;
    final label = target?['name']?.toString() ?? 'Корень проекта';
    return Container(
      padding: const EdgeInsets.fromLTRB(9, 7, 9, 6),
      decoration: BoxDecoration(
        border: Border(top: BorderSide(color: color(VectorColor.stroke2))),
      ),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          if (target != null)
            Row(
              children: [
                Expanded(
                  child: Tooltip(
                    message: 'Создать в папке «$label»',
                    child: Text(
                      'В папке · $label',
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: TextStyle(
                        fontSize: 12,
                        color: color(VectorColor.text3),
                      ),
                    ),
                  ),
                ),
                _iconButton(
                  tooltip: 'Корень проекта',
                  size: 24,
                  icon: const VectorIcon(Icons.close, size: 14),
                  onPressed: () => _refresh(() => folder = null),
                ),
              ],
            ),
          Row(
            children: [
              Expanded(
                child: Tooltip(
                  message: 'Новая заметка · Ctrl+N',
                  child: TextButton(
                    onPressed: canCreate ? _createNote : null,
                    style: TextButton.styleFrom(
                      foregroundColor: color(VectorColor.accent),
                      backgroundColor: color(VectorColor.accentSoft),
                      shape: RoundedRectangleBorder(
                        borderRadius: BorderRadius.circular(6),
                      ),
                      padding: const EdgeInsets.symmetric(horizontal: 6),
                      minimumSize: const Size(0, 32),
                      tapTargetSize: MaterialTapTargetSize.shrinkWrap,
                    ),
                    child: const Row(
                      mainAxisAlignment: MainAxisAlignment.center,
                      children: [
                        VectorIcon(Icons.add, size: 16),
                        SizedBox(width: 5),
                        Flexible(
                          child: Text(
                            'Новая заметка',
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: TextStyle(
                              fontSize: 13,
                              fontWeight: FontWeight.w600,
                            ),
                          ),
                        ),
                      ],
                    ),
                  ),
                ),
              ),
              const SizedBox(width: 4),
              _iconButton(
                tooltip: 'Новая папка',
                size: 30,
                icon: const VectorIcon(
                  Icons.create_new_folder_outlined,
                  size: 17,
                ),
                onPressed: canCreate
                    ? () {
                        _chooseLibrary(_LibraryView.tree);
                        _startNewFolder(_validFolder(folder));
                      }
                    : null,
              ),
            ],
          ),
        ],
      ),
    );
  }

  Widget _browseList() {
    final color = _color;
    final pinned = _library == _LibraryView.pins;
    final visible =
        notes
            .where(
              (n) =>
                  n['archived'] != true &&
                  n['hidden'] != true &&
                  n['id'] is String &&
                  (!pinned || n['pinned'] == true),
            )
            .toList()
          ..sort((a, b) => _updatedOf(b).compareTo(_updatedOf(a)));
    if (visible.isEmpty || !_hasProject) {
      return Center(
        child: Padding(
          padding: const EdgeInsets.all(14),
          child: Text(
            !_hasProject
                ? 'Нет доступа'
                : pinned
                ? 'Закрепите заметку кнопкой с булавкой в режиме чтения.'
                : 'Заметок пока нет',
            style: TextStyle(color: color(VectorColor.text3), fontSize: 13),
            textAlign: TextAlign.center,
          ),
        ),
      );
    }
    return ListView.builder(
      key: PageStorageKey('browse-${widget.project['id']}-${_library.name}'),
      controller: _browseScroll,
      padding: const EdgeInsets.fromLTRB(7, 3, 7, 10),
      itemCount: visible.length,
      itemExtent: 60,
      itemBuilder: (context, i) {
        final note = visible[i];
        final active = identical(note, widget.current);
        final title = identical(note, editingNote)
            ? titleCtrl.text
            : note['title']?.toString() ?? '';
        final path = _parents(note).map((f) => f['name']).join(' / ');
        final detail = path.isEmpty ? 'Корень проекта' : path;
        final pinned = note['pinned'] == true;
        final id = note['id'] as String;
        return Padding(
          padding: const EdgeInsets.only(bottom: 3),
          child: Semantics(
            selected: active,
            button: true,
            child: Material(
              borderRadius: BorderRadius.circular(7),
              color: active
                  ? context.surfaceTint(color(VectorColor.accent), amount: .18)
                  : Colors.transparent,
              child: InkWell(
                key: ValueKey('browse-$id'),
                borderRadius: BorderRadius.circular(7),
                onTap: () => _openNote(id),
                onSecondaryTapDown: (e) => _browseMenu(e.globalPosition, note),
                child: Padding(
                  padding: const EdgeInsets.only(left: 9, right: 3),
                  child: Row(
                    children: [
                      VectorIcon(
                        pinned
                            ? Icons.push_pin_outlined
                            : Icons.description_outlined,
                        size: 16,
                        color: color(
                          pinned || active
                              ? VectorColor.accent
                              : VectorColor.text3,
                        ),
                      ),
                      const SizedBox(width: 8),
                      Expanded(
                        child: Tooltip(
                          message: '$detail / $title',
                          child: Column(
                            mainAxisAlignment: MainAxisAlignment.center,
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Text(
                                title,
                                maxLines: 1,
                                overflow: TextOverflow.ellipsis,
                                style: TextStyle(
                                  fontSize: 13.5,
                                  fontWeight: FontWeight.w600,
                                  color: color(
                                    active
                                        ? VectorColor.accent
                                        : VectorColor.text1,
                                  ),
                                ),
                              ),
                              const SizedBox(height: 2),
                              Text(
                                detail,
                                maxLines: 1,
                                overflow: TextOverflow.ellipsis,
                                style: TextStyle(
                                  fontSize: 12,
                                  color: color(VectorColor.text3),
                                ),
                              ),
                            ],
                          ),
                        ),
                      ),
                      Builder(
                        builder: (ctx) => _iconButton(
                          tooltip: 'Действия · $title',
                          icon: const VectorIcon(Icons.more_horiz, size: 15),
                          onPressed: () {
                            final box = ctx.findRenderObject() as RenderBox;
                            _browseMenu(
                              box.localToGlobal(Offset(0, box.size.height)),
                              note,
                            );
                          },
                        ),
                      ),
                    ],
                  ),
                ),
              ),
            ),
          ),
        );
      },
    );
  }

  Future<void> _browseMenu(Offset where, JsonObject note) async {
    final action = await _showLabMenu(where, [
      const _LabMenuItem('read', 'Открыть'),
      const _LabMenuItem('tree', 'Показать в дереве'),
      if (_canEditNote(note))
        _LabMenuItem(
          'pin',
          note['pinned'] == true ? 'Открепить заметку' : 'Закрепить заметку',
        ),
    ]);
    if (!mounted ||
        !_visible ||
        !_hasProject ||
        !notes.contains(note) ||
        action == null ||
        note['hidden'] == true ||
        note['archived'] == true) {
      return;
    }
    if (action == 'pin') {
      await _pinNote(note);
      return;
    }
    if (action == 'tree') {
      await _revealNote(note, _parents(note));
      return;
    }
    await _openNote(note['id']);
  }
}
