part of 'project_notes.dart';

enum _HitAction { read, edit, tree }

/// One-shot navigation to the tab that owns this note. A pre-existing editor
/// in that tab can have a newer draft, so it computes its own match offsets.
class LabSearchRequest {
  LabSearchRequest._(ProjectNotes source, this.note, this.query, this._action)
    : project = source.project,
      document = source.store?.document,
      space = source.store?.document.data['activeWs'],
      id = note['id'] as String;
  final VectorDocument? document;
  final Object? space;
  final JsonObject project, note;
  final String id;
  final NoteQuery query;
  final _HitAction _action;
  bool get navigate => _action != _HitAction.read;
  bool delivered = false;
}

extension _LabSearch on _ProjectNotesState {
  bool get _hasProject {
    final p = widget.project;
    final members = p['members'];
    final projects = widget.store?.document.data['projects'] ?? widget.projects;
    return p['archived'] != true &&
        p['hidden'] != true &&
        members is List &&
        members.contains('me') &&
        identical(
          (projects as List)
              .whereType<JsonObject>()
              .where((entry) => entry['id'] == p['id'])
              .singleOrNull,
          p,
        );
  }

  bool _locked(JsonObject item) =>
      item['readOnly'] == true ||
      item['readonly'] == true ||
      item['archived'] == true ||
      item['hidden'] == true;

  bool get _canWriteProject {
    final data = widget.store?.document.data;
    return _hasProject &&
        !_locked(widget.project) &&
        (data == null || TaskActionTarget.canWriteWorkspace(data));
  }

  bool _canEditNote(JsonObject note) =>
      _canWriteProject &&
      !_locked(note) &&
      note['id'] is String &&
      note['id'] != '' &&
      identical(notes.where((n) => n['id'] == note['id']).singleOrNull, note);

  bool _validHit(LabSearchRequest request) {
    if (!mounted ||
        !_visible ||
        !identical(widget.project, request.project) ||
        !identical(widget.store?.document, request.document) ||
        widget.store?.document.data['activeWs'] != request.space ||
        request.note['id'] != request.id ||
        !_hasProject ||
        request.note['hidden'] == true ||
        request.note['archived'] == true ||
        !identical(
          notes.where((n) => n['id'] == request.id).singleOrNull,
          request.note,
        ) ||
        request._action == _HitAction.edit && !_canEditNote(request.note) ||
        request._action == _HitAction.tree && !_canWriteProject) {
      if (mounted && _visible) {
        _notify('Заметка или доступ изменились. Повторите поиск.');
      }
      return false;
    }
    return true;
  }

  void _chooseHit(JsonObject note, {required bool edit}) {
    final query = NoteQuery(searchCtrl.text);
    if (query.text.isEmpty || note['id'] is! String || !_hits.contains(note)) {
      return;
    }
    final request = LabSearchRequest._(
      widget,
      note,
      query,
      edit ? _HitAction.edit : _HitAction.read,
    );
    if (!_validHit(request)) return;
    _hitIndex.value = _hits.indexOf(note);
    _openNote(request.id, search: request);
  }

  Future<void> _searchMenu(JsonObject note, Offset where) async {
    if (note['id'] is! String) return;
    final request = LabSearchRequest._(
      widget,
      note,
      NoteQuery(searchCtrl.text),
      _HitAction.read,
    );
    if (!_validHit(request)) return;
    final action = await _showLabMenu(where, [
      const _LabMenuItem('open', 'Открыть'),
      if (_canEditNote(note)) const _LabMenuItem('edit', 'К совпадению'),
      if (_canWriteProject) const _LabMenuItem('tree', 'Показать в дереве'),
    ]);
    if (!mounted ||
        action == null ||
        !_validHit(request) ||
        searchCtrl.text.trim() != request.query.text ||
        !_hits.contains(note)) {
      return;
    }
    if (action == 'tree') {
      final tree = LabSearchRequest._(
        widget,
        note,
        request.query,
        _HitAction.tree,
      );
      if (_validHit(tree)) await _openNote(tree.id, search: tree);
      return;
    }
    _chooseHit(note, edit: action == 'edit');
  }

  bool _canCreateTitle(String text) =>
      text.isNotEmpty &&
      !text.contains(RegExp(r'[\r\n]')) &&
      _canWriteProject &&
      !notes.any(
        (n) => labNorm(n['title']?.toString().trim() ?? '') == labNorm(text),
      );

  void _createFromSearch() {
    final text = searchCtrl.text.trim();
    if (_emptyQuery == text &&
        _hits.isEmpty &&
        _canCreateTitle(text) &&
        NoteQuery(text).search(notes).isEmpty) {
      _createNote(initialTitle: text);
    }
  }

  Widget _searchResults(String raw) {
    final query = NoteQuery(raw);
    if (query.text.isEmpty) {
      return _library == _LibraryView.tree ? _treeList() : _browseList();
    }
    final color = _color;
    final access = _hasProject;
    final hits = access
        ? query.search(
            notes,
            draft: editing ? editingNote : null,
            draftTitle: titleCtrl.text,
            draftBody: bodyCtrl.text,
          )
        : const <JsonObject>[];
    _hits = hits;
    _emptyQuery = hits.isEmpty ? query.text : null;
    if (hits.isEmpty) {
      final name = folders.where((f) => f['id'] == folder).firstOrNull?['name'];
      return SingleChildScrollView(
        padding: const EdgeInsets.fromLTRB(12, 12, 12, 0),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(
              access ? 'Ничего не найдено' : 'Проект недоступен',
              style: TextStyle(fontSize: 13, color: color(VectorColor.text2)),
            ),
            if (_canCreateTitle(query.text)) ...[
              const SizedBox(height: 10),
              Tooltip(
                message: 'Создать заметку · Ctrl+Enter',
                child: TextButton.icon(
                  key: const ValueKey('lab-create-query'),
                  onPressed: _creatingNote ? null : _createFromSearch,
                  icon: const VectorIcon(Icons.add, size: 16),
                  label: Text(
                    'Создать «${query.text}»',
                    maxLines: 2,
                    overflow: TextOverflow.ellipsis,
                  ),
                  style: TextButton.styleFrom(
                    foregroundColor: color(VectorColor.accent),
                    backgroundColor: color(VectorColor.accentSoft),
                    padding: const EdgeInsets.symmetric(
                      horizontal: 8,
                      vertical: 8,
                    ),
                    textStyle: const TextStyle(fontSize: 13),
                  ),
                ),
              ),
              const SizedBox(height: 6),
              Text(
                '${name ?? 'Корень проекта'}  ·  Ctrl+Enter',
                maxLines: 2,
                overflow: TextOverflow.ellipsis,
                style: TextStyle(fontSize: 12, color: color(VectorColor.text3)),
              ),
            ],
          ],
        ),
      );
    }
    _hitHeight = math.max(
      71,
      MediaQuery.textScalerOf(context).scale(13) * 4.5 + 14,
    );
    final byId = {for (final f in folders) f['id']: f};
    String path(JsonObject note) {
      final names = <String>[], seen = <Object>{};
      var parent = note['folderId'];
      while (parent != null && seen.add(parent)) {
        final folder = byId[parent];
        if (folder == null) break;
        names.add(folder['name']?.toString() ?? '');
        parent = folder['parentId'];
      }
      return names.isEmpty ? 'Корень проекта' : names.reversed.join(' / ');
    }

    void rowMenu(JsonObject note) {
      final box = FocusManager.instance.primaryFocus?.context
          ?.findRenderObject();
      if (box is RenderBox) {
        _searchMenu(note, box.localToGlobal(box.size.center(Offset.zero)));
      }
    }

    final writable = _canWriteProject;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Padding(
          padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 4),
          child: Row(
            children: [
              Expanded(
                child: Semantics(
                  liveRegion: true,
                  child: Text(
                    'Заметки · ${hits.length}',
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: TextStyle(
                      fontSize: 12,
                      color: color(VectorColor.text2),
                    ),
                  ),
                ),
              ),
              if (writable)
                Flexible(
                  child: Align(
                    alignment: Alignment.centerRight,
                    child: Tooltip(
                      message: 'К совпадению · Ctrl+Enter',
                      child: Text(
                        'Ctrl+Enter',
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: TextStyle(
                          fontSize: 11,
                          color: color(VectorColor.text2),
                        ),
                      ),
                    ),
                  ),
                ),
            ],
          ),
        ),
        Expanded(
          child: ValueListenableBuilder<int>(
            valueListenable: _hitIndex,
            builder: (_, active, _) => ListView.builder(
              key: const ValueKey('lab-results'),
              controller: _hitScroll,
              padding: const EdgeInsets.fromLTRB(8, 5, 8, 16),
              itemExtent: _hitHeight,
              itemCount: hits.length,
              itemBuilder: (_, i) {
                final n = hits[i], draft = editing && identical(n, editingNote);
                final title = draft
                    ? titleCtrl.text
                    : n['title']?.toString() ?? '';
                final body = draft
                    ? bodyCtrl.text
                    : n['body']?.toString() ?? '';
                final location = path(n);
                final selected = i == active.clamp(0, hits.length - 1);
                return CallbackShortcuts(
                  bindings: {
                    const SingleActivator(LogicalKeyboardKey.contextMenu): () =>
                        rowMenu(n),
                    const SingleActivator(
                      LogicalKeyboardKey.f10,
                      shift: true,
                    ): () =>
                        rowMenu(n),
                    const SingleActivator(
                      LogicalKeyboardKey.enter,
                      control: true,
                    ): () =>
                        _chooseHit(n, edit: true),
                  },
                  child: Semantics(
                    selected: selected,
                    child: Material(
                      color: selected
                          ? color(VectorColor.accentSoft)
                          : Colors.transparent,
                      borderRadius: BorderRadius.circular(6),
                      child: InkWell(
                        key: ValueKey("lab-hit-${n['id']}"),
                        onTap: () => _chooseHit(n, edit: false),
                        onSecondaryTapDown: (e) =>
                            _searchMenu(n, e.globalPosition),
                        onFocusChange: (focused) {
                          if (focused && _hits == hits) _hitIndex.value = i;
                        },
                        borderRadius: BorderRadius.circular(6),
                        child: Padding(
                          padding: const EdgeInsets.only(left: 9, right: 4),
                          child: Row(
                            children: [
                              Expanded(
                                child: Column(
                                  mainAxisAlignment: MainAxisAlignment.center,
                                  crossAxisAlignment: CrossAxisAlignment.start,
                                  children: [
                                    _excerpt(query.excerpt(title), true),
                                    const SizedBox(height: 2),
                                    _excerpt(query.excerpt(body), false),
                                    const SizedBox(height: 3),
                                    Tooltip(
                                      message: location,
                                      child: Row(
                                        children: [
                                          VectorIcon(
                                            Icons.folder_outlined,
                                            size: 12,
                                            color: color(VectorColor.text3),
                                          ),
                                          const SizedBox(width: 5),
                                          Expanded(
                                            child: Text(
                                              location,
                                              maxLines: 1,
                                              overflow: TextOverflow.ellipsis,
                                              style: TextStyle(
                                                fontSize: 11.5,
                                                color: color(VectorColor.text3),
                                              ),
                                            ),
                                          ),
                                        ],
                                      ),
                                    ),
                                  ],
                                ),
                              ),
                              if (writable && !_locked(n))
                                _iconButton(
                                  tooltip: 'К совпадению · Ctrl+Enter',
                                  icon: VectorIcon(
                                    Icons.edit_outlined,
                                    size: 16,
                                    color: color(
                                      selected
                                          ? VectorColor.accent
                                          : VectorColor.text3,
                                    ),
                                  ),
                                  onPressed: () => _chooseHit(n, edit: true),
                                  size: 30,
                                ),
                            ],
                          ),
                        ),
                      ),
                    ),
                  ),
                );
              },
            ),
          ),
        ),
      ],
    );
  }

  Widget _excerpt(NoteExcerpt excerpt, bool title) {
    final color = _color;
    return Text.rich(
      TextSpan(
        children: [
          TextSpan(text: excerpt.before),
          if (excerpt.match.isNotEmpty)
            TextSpan(
              text: excerpt.match,
              style: TextStyle(
                color: color(VectorColor.accent),
                fontWeight: FontWeight.w600,
              ),
            ),
          TextSpan(text: excerpt.after),
        ],
      ),
      style: TextStyle(
        fontSize: title ? 13.5 : 12.5,
        fontWeight: title ? FontWeight.w600 : FontWeight.w400,
        color: color(title ? VectorColor.text1 : VectorColor.text2),
      ),
      maxLines: 1,
      overflow: TextOverflow.ellipsis,
    );
  }
}
