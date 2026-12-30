part of 'project_notes.dart';

typedef LabEntry = ({String kind, JsonObject item});
typedef LabRow = ({
  String kind,
  JsonObject item,
  int depth,
  String? parent,
  List<String> path,
});
typedef LabDrop = ({
  String key,
  String mode,
  String? dest,
  String? beforeKind,
  String? beforeId,
  String? afterKind,
  String? afterId,
});
typedef LabDrag = ({String kind, String id});

extension _LabTree on _ProjectNotesState {
  String? _folderParent(JsonObject f) {
    final pid = f['parentId'];
    return pid is String && folders.any((x) => x['id'] == pid) ? pid : null;
  }

  String? _leafParent(JsonObject x) {
    final id = x['folderId'];
    return id is String && folders.any((f) => f['id'] == id) ? id : null;
  }

  int _updatedOf(JsonObject n) {
    final value = n['updated'];
    return value is num ? value.toInt() : 0;
  }

  num _labCreated(JsonObject x, String kind) {
    final created = x['created'];
    if (created is num && created.isFinite) return created;
    if (kind == 'note') {
      final updated = x['updated'];
      if (updated is num && updated.isFinite) return updated;
    }
    return 0;
  }

  int _compareNames(String a, String b) {
    final x = labNorm(a), y = labNorm(b);
    List<String> parts(String s) =>
        RegExp(r'\d+|\D+').allMatches(s).map((m) => m[0]!).toList();
    final rx = parts(x), ry = parts(y);
    final count = math.min(rx.length, ry.length);
    for (var i = 0; i < count; i++) {
      final p = rx[i], q = ry[i];
      final pNum = RegExp(r'^\d+$').hasMatch(p),
          qNum = RegExp(r'^\d+$').hasMatch(q);
      int cmp;
      if (pNum && qNum) {
        cmp = BigInt.parse(p).compareTo(BigInt.parse(q));
        if (cmp == 0) cmp = p.length.compareTo(q.length);
      } else {
        cmp = p.compareTo(q);
      }
      if (cmp != 0) return cmp;
    }
    return rx.length.compareTo(ry.length);
  }

  List<LabEntry> _fallbackEntries(String? parent) {
    final ids = {for (final f in folders) f['id']};
    bool belongs(Object? id) =>
        parent == null ? !ids.contains(id) : parent == id;
    return _byKind([
      for (final f in folders)
        if (belongs(f['parentId'])) (kind: 'folder', item: f),
      for (final n in notes)
        if (belongs(n['folderId'])) (kind: 'note', item: n),
      for (final f in files)
        if (belongs(f['folderId'])) (kind: 'file', item: f),
    ]);
  }

  List<LabEntry> _byKind(List<LabEntry> items) {
    final dirs = items.where((e) => e.kind == 'folder').toList()
      ..sort(
        (a, b) =>
            _compareNames('${a.item['name'] ?? ''}', '${b.item['name'] ?? ''}'),
      );
    final docs = items.where((e) => e.kind == 'note').toList()
      ..sort((a, b) {
        final pin = (b.item['pinned'] == true ? 1 : 0).compareTo(
          a.item['pinned'] == true ? 1 : 0,
        );
        return pin != 0
            ? pin
            : _updatedOf(b.item).compareTo(_updatedOf(a.item));
      });
    return [...dirs, ...docs, ...items.where((e) => e.kind == 'file')];
  }

  List<LabEntry> _entries(List<LabEntry> fallback, Object? mode) {
    if (mode == 'name') {
      final head = fallback.where((e) => e.kind == 'folder').toList()
        ..sort(
          (a, b) => _compareNames(
            '${a.item['name'] ?? ''}',
            '${b.item['name'] ?? ''}',
          ),
        );
      final rest = fallback.where((e) => e.kind != 'folder').toList()
        ..sort(
          (a, b) => _compareNames(
            '${a.item['title'] ?? a.item['name'] ?? ''}',
            '${b.item['title'] ?? b.item['name'] ?? ''}',
          ),
        );
      return [...head, ...rest];
    }
    if (mode == 'date') {
      int newest(LabEntry a, LabEntry b) =>
          _labCreated(b.item, b.kind).compareTo(_labCreated(a.item, a.kind));
      final head = fallback.where((e) => e.kind == 'folder').toList()
        ..sort(newest);
      final rest = fallback.where((e) => e.kind != 'folder').toList()
        ..sort(newest);
      return [...head, ...rest];
    }
    if (!fallback.every((e) => e.item['labOrder'] is num)) {
      return _byKind(fallback);
    }
    return fallback..sort(
      (a, b) =>
          (a.item['labOrder'] as num).compareTo(b.item['labOrder'] as num),
    );
  }

  void _ensureManualOrders(List<LabEntry> fallback) {
    if (!fallback.any((e) => e.item['labOrder'] is! num)) return;
    for (final (i, e) in fallback.indexed) {
      e.item['labOrder'] = (i + 1) * 1000;
    }
  }

  int _nextOrder(String? parent) => _orderAfter(_fallbackEntries(parent));

  int _orderAfter(List<LabEntry> entries) {
    var max = 0;
    for (final e in entries) {
      final order = e.item['labOrder'];
      if (order is num && order.isFinite && order > max) {
        max = order.ceil();
      }
    }
    return max + 1000;
  }

  List<LabRow> _buildRows() {
    final result = <LabRow>[];
    final seenFolders = <String>{};
    // Partition the tree once, even when hundreds of folders are expanded.
    final byFolder = <String, JsonObject>{
      for (final f in folders)
        if (f['id'] is String) f['id']: f,
    };
    final children = <String?, List<LabEntry>>{};
    final collapsed = closed.toSet();
    void add(String kind, JsonObject item) {
      final parent = item[kind == 'folder' ? 'parentId' : 'folderId'];
      (children[byFolder.containsKey(parent) ? parent : null] ??= []).add((
        kind: kind,
        item: item,
      ));
    }

    for (final f in folders) {
      add('folder', f);
    }
    for (final n in notes) {
      add('note', n);
    }
    for (final f in files) {
      add('file', f);
    }
    void visit(String? parent, int depth, List<String> path) {
      final mode = parent == null
          ? widget.project['labSort']
          : byFolder[parent]?['sort'];
      for (final e in _entries(children[parent] ?? [], mode)) {
        final id = e.item['id'];
        if (e.kind == 'folder') {
          if (id is! String || !seenFolders.add(id)) continue;
          result.add((
            kind: 'folder',
            item: e.item,
            depth: depth,
            parent: parent,
            path: path,
          ));
          if (!collapsed.contains(id)) {
            visit(id, depth + 1, [...path, id]);
          }
          if (creatingFolder && creatingIn == id) {
            result.add((
              kind: 'new',
              item: const <String, dynamic>{},
              depth: depth + 1,
              parent: id,
              path: [...path, id],
            ));
          }
        } else {
          result.add((
            kind: e.kind,
            item: e.item,
            depth: depth,
            parent: parent,
            path: path,
          ));
        }
      }
      if (parent == null && creatingFolder && creatingIn == null) {
        result.add((
          kind: 'new',
          item: const <String, dynamic>{},
          depth: 0,
          parent: null,
          path: const [],
        ));
      }
    }

    visit(null, 0, const []);
    return result;
  }

  Widget _notesPanel(BuildContext context) {
    final color = _color;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Padding(
          padding: const EdgeInsets.fromLTRB(7, 8, 7, 6),
          child: Row(
            children: [
              Expanded(
                child: Tooltip(
                  message: 'Новая заметка · Ctrl+N',
                  child: TextButton(
                    onPressed: _creatingNote || !_canWriteProject
                        ? null
                        : _createNote,
                    style: TextButton.styleFrom(
                      foregroundColor: color(VectorColor.accent),
                      backgroundColor: color(VectorColor.accentSoft),
                      shape: RoundedRectangleBorder(
                        borderRadius: BorderRadius.circular(4),
                      ),
                      padding: const EdgeInsets.symmetric(horizontal: 5),
                      tapTargetSize: MaterialTapTargetSize.shrinkWrap,
                    ),
                    child: const Row(
                      children: [
                        VectorIcon(Icons.add, size: 16),
                        SizedBox(width: 5),
                        Expanded(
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
              _iconButton(
                tooltip: 'Корень проекта',
                icon: const VectorIcon(Icons.home_outlined, size: 16),
                onPressed: () => _refresh(() => folder = null),
              ),
              _iconButton(
                tooltip: 'Новая папка',
                icon: const VectorIcon(
                  Icons.create_new_folder_outlined,
                  size: 16,
                ),
                onPressed: () {
                  searchCtrl.clear();
                  _startNewFolder(null);
                },
              ),
              _iconButton(
                tooltip: 'Скрыть дерево',
                icon: const VectorIcon(Icons.view_sidebar_outlined, size: 16),
                onPressed: () => _leaveTree(hide: true),
              ),
            ],
          ),
        ),
        Padding(
          padding: const EdgeInsets.symmetric(horizontal: 10),
          child: _findField(),
        ),
        const SizedBox(height: 7),
        Expanded(
          child: DragTarget<LabDrag>(
            onWillAcceptWithDetails: (d) => !_overAnyRow(d.offset),
            onMove: (d) => _onRootMove(d.data, d.offset),
            onLeave: (_) {
              if (drop?.mode == 'root') _refresh(() => drop = null);
            },
            onAcceptWithDetails: (d) => _onRootAccept(d.data),
            builder: (_, _, _) => GestureDetector(
              behavior: HitTestBehavior.translucent,
              onSecondaryTapDown: (e) {
                if (searchCtrl.text.trim().isEmpty) {
                  _openLabMenu(e.globalPosition);
                }
              },
              child: Stack(
                children: [
                  Positioned.fill(
                    child: ValueListenableBuilder<TextEditingValue>(
                      valueListenable: searchCtrl,
                      builder: (_, value, _) => _searchResults(value.text),
                    ),
                  ),
                  if (drop?.mode == 'root')
                    Positioned(
                      left: 6,
                      right: 6,
                      bottom: 12,
                      height: 2,
                      child: DecoratedBox(
                        decoration: BoxDecoration(
                          color: color(VectorColor.accent),
                          borderRadius: BorderRadius.circular(2),
                        ),
                      ),
                    ),
                ],
              ),
            ),
          ),
        ),
      ],
    );
  }

  Widget _treeList() {
    rows = _buildRows();
    return ListView.builder(
      key: PageStorageKey('lab-tree-${widget.project['id']}'),
      controller: _treeScroll,
      // The tree viewport already has an isolated layer. Keep rows lightweight.
      addRepaintBoundaries: false,
      padding: const EdgeInsets.fromLTRB(6, 4, 8, 24),
      itemCount: rows.length,
      itemExtent: _labRowHeight,
      itemBuilder: (_, i) => Padding(
        padding: const EdgeInsets.only(bottom: 1),
        child: rows[i].kind == 'new'
            ? _newFolderRow(rows[i].depth)
            : _treeRow(rows[i]),
      ),
    );
  }

  String _rowKey(String kind, Object? id) => '$kind:$id';

  Widget _rowIcon(String kind, {required bool accent}) {
    final color = _color;
    final tint = color(accent ? VectorColor.accent : VectorColor.text3);
    return switch (kind) {
      'folder' => VectorIcon(Icons.folder_outlined, size: 16, color: tint),
      'note' => VectorIcon(Icons.description_outlined, size: 15, color: tint),
      _ => VectorIcon(Icons.insert_drive_file_outlined, size: 15, color: tint),
    };
  }

  Widget _inlineRenameField() {
    final color = _color;
    return SizedBox(
      height: 24,
      child: Container(
        decoration: BoxDecoration(
          color: color(VectorColor.bg1),
          border: Border.all(color: color(VectorColor.accentLine)),
          borderRadius: BorderRadius.circular(6),
          boxShadow: [
            BoxShadow(color: color(VectorColor.accentSoft), spreadRadius: 2),
          ],
        ),
        child: Focus(
          canRequestFocus: false,
          onKeyEvent: (_, event) {
            if (event is KeyDownEvent &&
                event.logicalKey == LogicalKeyboardKey.escape) {
              _finishRename(cancel: true);
              return KeyEventResult.handled;
            }
            return KeyEventResult.ignored;
          },
          child: TextField(
            key: const ValueKey('lab-inline-rename'),
            controller: renameCtrl,
            focusNode: renameFocus,
            style: TextStyle(fontSize: 13, color: color(VectorColor.text1)),
            decoration: const InputDecoration(
              isCollapsed: true,
              contentPadding: EdgeInsets.symmetric(horizontal: 5, vertical: 4),
              border: InputBorder.none,
            ),
            onSubmitted: (_) => _finishRename(),
          ),
        ),
      ),
    );
  }

  Widget _newFolderRow(int depth) {
    final color = _color;
    return Padding(
      padding: EdgeInsets.only(
        left: math.min(depth * 12.0, 78.0) + 2,
        right: 2,
      ),
      child: Container(
        height: _labRowHeight - 1,
        decoration: BoxDecoration(
          color: color(VectorColor.accentSoft),
          borderRadius: BorderRadius.circular(6),
        ),
        padding: const EdgeInsets.only(left: 20, right: 2),
        child: Row(
          children: [
            _rowIcon('folder', accent: true),
            const SizedBox(width: 7),
            Expanded(child: _inlineRenameField()),
          ],
        ),
      ),
    );
  }

  Widget _treeRow(LabRow row) {
    final color = _color;
    final kind = row.kind, item = row.item;
    final id = item['id'] as String;
    final key = _rowKey(kind, id);
    final isFolder = kind == 'folder';
    final isNote = kind == 'note';
    final active = isNote && widget.current?['id'] == id;
    final selected = isFolder && folder == id;
    final isClosed = isFolder && closed.contains(id);
    final isRenaming = renamingKey == key;
    final dropHere = drop?.key == key && drop?.mode != 'root';
    final dropMode = dropHere ? drop!.mode : '';
    final label = item[isFolder ? 'name' : 'title'] ?? item['name'] ?? '';
    final motion = _motion;
    Widget content = _LabHover(
      key: ValueKey(key),
      builder: (isHover) => AnimatedContainer(
        duration: motion,
        curve: Curves.easeOutCubic,
        height: _labRowHeight - 1,
        margin: EdgeInsets.only(left: math.min(row.depth * 12.0, 78.0)),
        padding: const EdgeInsets.only(left: 2, right: 2),
        decoration: BoxDecoration(
          color: active || dropMode == 'into'
              ? context.surfaceTint(color(VectorColor.accent), amount: .18)
              : isHover
              ? color(VectorColor.bg3)
              : Colors.transparent,
          borderRadius: BorderRadius.circular(7),
          border: dropMode == 'into'
              ? Border.all(color: color(VectorColor.accentLine))
              : null,
        ),
        child: Row(
          children: [
            AnimatedContainer(
              duration: motion,
              width: 2,
              height: 16,
              decoration: BoxDecoration(
                color: active ? color(VectorColor.accent) : Colors.transparent,
                borderRadius: BorderRadius.circular(2),
              ),
            ),
            SizedBox(
              width: isFolder ? 16 : 4,
              height: 24,
              child: isFolder
                  ? InkWell(
                      borderRadius: BorderRadius.circular(6),
                      onTap: () => _toggleFolder(id),
                      child: Center(
                        child: AnimatedRotation(
                          turns: isClosed ? 0 : .25,
                          duration: motion,
                          curve: Curves.easeOutCubic,
                          child: VectorIcon(
                            Icons.chevron_right,
                            size: 14,
                            color: color(VectorColor.text3),
                          ),
                        ),
                      ),
                    )
                  : null,
            ),
            _rowIcon(kind, accent: active || selected),
            const SizedBox(width: 7),
            Expanded(
              child: isRenaming
                  ? _inlineRenameField()
                  : Text(
                      label.toString(),
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: TextStyle(
                        fontSize: 12.5,
                        fontWeight: active || isFolder
                            ? FontWeight.w600
                            : FontWeight.w400,
                        color: active || selected
                            ? color(VectorColor.accent)
                            : isHover
                            ? color(VectorColor.text1)
                            : color(VectorColor.text2),
                      ),
                    ),
            ),
            if (isHover || active || selected || dropMode.isNotEmpty)
              Builder(
                builder: (context) => _iconButton(
                  size: 24,
                  tooltip: 'Действия',
                  icon: const VectorIcon(Icons.more_horiz, size: 14),
                  onPressed: () {
                    final box = context.findRenderObject() as RenderBox;
                    _openLabMenu(
                      box.localToGlobal(Offset(0, box.size.height + 4)),
                      kind: kind,
                      item: item,
                    );
                  },
                ),
              )
            else
              const SizedBox(width: 24),
          ],
        ),
      ),
    );
    Widget rowWidget = Semantics(
      container: true,
      selected: active,
      button: true,
      child: InkWell(
        onTap: () => _rowTap(kind, item),
        onSecondaryTapDown: (e) =>
            _openLabMenu(e.globalPosition, kind: kind, item: item),
        focusColor: color(VectorColor.active),
        hoverColor: Colors.transparent,
        child: content,
      ),
    );
    final drag = (kind: kind, id: id);
    final gk = rowKeys.putIfAbsent(key, () => GlobalKey());
    return LayoutBuilder(
      builder: (_, box) {
        Widget draggable = Draggable<LabDrag>(
          data: drag,
          maxSimultaneousDrags: isRenaming ? 0 : 1,
          dragAnchorStrategy: pointerDragAnchorStrategy,
          onDragStarted: () {
            expandTimer?.cancel();
            _refresh(() {
              draggingKey = key;
              drop = null;
            });
          },
          onDragEnd: (_) => _clearDrag(),
          onDraggableCanceled: (_, _) => _clearDrag(),
          onDragCompleted: _clearDrag,
          feedback: Material(
            color: Colors.transparent,
            child: SizedBox(
              width: math.min(320, box.maxWidth),
              height: _labRowHeight - 1,
              child: _dragGhost(kind, label.toString()),
            ),
          ),
          childWhenDragging: Opacity(opacity: 0.4, child: rowWidget),
          child: rowWidget,
        );
        return DragTarget<LabDrag>(
          key: gk,
          onWillAcceptWithDetails: (d) => _canDropOn(d.data, row),
          onMove: (d) => _onRowMove(d.data, row, d.offset),
          onLeave: (_) {
            if (drop?.key == key) _refresh(() => drop = null);
          },
          onAcceptWithDetails: (d) => _onRowAccept(d.data, row, d.offset),
          builder: (_, _, _) => Stack(
            clipBehavior: Clip.none,
            children: [
              Positioned.fill(child: draggable),
              if (dropMode == 'before')
                Positioned(
                  left: 4,
                  right: 4,
                  top: -2,
                  height: 2,
                  child: DecoratedBox(
                    decoration: BoxDecoration(
                      color: color(VectorColor.accent),
                      borderRadius: BorderRadius.circular(2),
                    ),
                  ),
                ),
              if (dropMode == 'after')
                Positioned(
                  left: 4,
                  right: 4,
                  bottom: -2,
                  height: 2,
                  child: DecoratedBox(
                    decoration: BoxDecoration(
                      color: color(VectorColor.accent),
                      borderRadius: BorderRadius.circular(2),
                    ),
                  ),
                ),
            ],
          ),
        );
      },
    );
  }

  Widget _dragGhost(String kind, String label) {
    final color = _color;
    return Opacity(
      opacity: 0.88,
      child: Container(
        height: _labRowHeight - 1,
        padding: const EdgeInsets.only(left: 8, right: 8),
        decoration: BoxDecoration(
          color: color(VectorColor.bg2),
          border: Border.all(color: color(VectorColor.stroke3)),
          borderRadius: BorderRadius.circular(6),
          boxShadow: const [
            BoxShadow(
              color: Color(0x99000000),
              blurRadius: 40,
              offset: Offset(0, 16),
            ),
            BoxShadow(
              color: Color(0x73000000),
              blurRadius: 8,
              offset: Offset(0, 2),
            ),
          ],
        ),
        child: Row(
          children: [
            _rowIcon(kind, accent: false),
            const SizedBox(width: 7),
            Expanded(
              child: Text(
                label,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: TextStyle(fontSize: 13, color: color(VectorColor.text1)),
              ),
            ),
          ],
        ),
      ),
    );
  }

  void _rowTap(String kind, JsonObject item) {
    final id = item['id'].toString();
    final key = _rowKey(kind, id);
    final now = DateTime.now();
    if (_lastTapKey == key &&
        now.difference(_lastTapTime) < const Duration(milliseconds: 400)) {
      _lastTapKey = null;
      _startRename(kind, item);
      return;
    }
    _lastTapKey = key;
    _lastTapTime = now;
    if (kind == 'folder') {
      _selectFolder(id);
    } else if (kind == 'note') {
      _openNote(id);
    } else if (kind == 'file') {
      _openAttachment(item);
    }
  }

  Future<void> _openNote(String id, {LabSearchRequest? search}) async {
    final request = ++_switchRequest;
    if (id == widget.current?['id']) {
      _leaveTree();
      if (search != null && search.navigate) _receiveMatch(search);
      return;
    }
    if (editing) {
      if (!await _flushDraft() || !mounted || request != _switchRequest) return;
      if (!_draftMatches()) return;
      if (search != null && !_validHit(search)) return;
      _cancelTimers();
      _refresh(() {
        editing = false;
        editingNote = null;
        live = false;
        split = false;
        liveLine = null;
        suggestions = const [];
        status = _labStatusAuto;
      });
    }
    _leaveTree();
    if (search != null && search.navigate) {
      if (widget.openSearch != null) {
        widget.openSearch!(search);
        return;
      }
      widget.select(id);
      _receiveMatch(search);
    } else {
      widget.select(id);
    }
  }

  void _selectFolder(String id) {
    _refresh(() => folder = id);
    _toggleFolder(id);
  }

  Future<void> _toggleFolder(String id) async {
    final wasClosed = closed.contains(id);
    final saved = await widget.commit(
      () {
        if (wasClosed) {
          closed.remove(id);
        } else {
          closed.add(id);
        }
      },
      () {
        if (wasClosed) {
          closed.add(id);
        } else {
          closed.remove(id);
        }
      },
    );
    if (!saved && mounted) _refresh(() {});
  }

  // ───────────── Drag and drop ─────────────

  Set<String> _subtreeFolders(String folderId) {
    final result = <String>{folderId};
    var changed = true;
    while (changed) {
      changed = false;
      for (final f in folders) {
        final pid = f['parentId'];
        if (pid is String && result.contains(pid)) {
          final id = f['id'];
          if (id is String && result.add(id)) changed = true;
        }
      }
    }
    return result;
  }

  bool _inDraggedSubtree(LabDrag data, LabRow row) {
    if (row.kind == data.kind && row.item['id'] == data.id) return true;
    if (data.kind == 'folder') {
      final blocked = _subtreeFolders(data.id);
      if (row.kind == 'folder' && blocked.contains(row.item['id'])) {
        return true;
      }
      if (row.path.any(blocked.contains)) return true;
      if (row.parent != null && blocked.contains(row.parent)) return true;
    }
    return false;
  }

  bool _canDropOn(LabDrag data, LabRow row) => !_inDraggedSubtree(data, row);

  bool _overAnyRow(Offset pointer) {
    for (final key in rowKeys.values) {
      final box = key.currentContext?.findRenderObject() as RenderBox?;
      if (box == null || !box.hasSize || !box.attached) continue;
      final local = box.globalToLocal(pointer);
      if ((Offset.zero & box.size).contains(local)) return true;
    }
    return false;
  }

  LabDrop? _computeRowDrop(LabDrag data, LabRow row, Offset pointer) {
    if (!_canDropOn(data, row)) return null;
    final key = _rowKey(row.kind, row.item['id']);
    final box = rowKeys[key]?.currentContext?.findRenderObject() as RenderBox?;
    var rel = 0.5;
    if (box != null && box.hasSize) {
      rel = (box.globalToLocal(pointer).dy / box.size.height).clamp(0.0, 1.0);
    }
    final blocked = data.kind == 'folder'
        ? _subtreeFolders(data.id)
        : const <String>{};
    if (row.kind == 'folder' && rel > .22 && rel < .78) {
      final id = row.item['id'] as String;
      if (blocked.contains(id)) return null;
      return (
        key: key,
        mode: 'into',
        dest: id,
        beforeKind: null,
        beforeId: null,
        afterKind: null,
        afterId: null,
      );
    }
    final parent = row.parent;
    if (parent != null && blocked.contains(parent)) return null;
    final mode = rel < .5 ? 'before' : 'after';
    final siblings = rows
        .where((r) => r.parent == parent && !_inDraggedSubtree(data, r))
        .toList();
    final idx = siblings.indexWhere(
      (r) => r.kind == row.kind && r.item['id'] == row.item['id'],
    );
    final beforeRow = mode == 'before'
        ? row
        : (idx >= 0 && idx + 1 < siblings.length ? siblings[idx + 1] : null);
    final afterRow = mode == 'after'
        ? row
        : (idx > 0 ? siblings[idx - 1] : null);
    return (
      key: key,
      mode: mode,
      dest: parent,
      beforeKind: beforeRow?.kind,
      beforeId: beforeRow?.item['id']?.toString(),
      afterKind: afterRow?.kind,
      afterId: afterRow?.item['id']?.toString(),
    );
  }

  void _onRowMove(LabDrag data, LabRow row, Offset pointer) {
    final info = _computeRowDrop(data, row, pointer);
    if (!_sameDrop(drop, info)) {
      _refresh(() => drop = info);
    }
    if (info?.mode == 'into' && info!.dest != null) {
      final dest = info.dest!;
      if (closed.contains(dest)) {
        final key = '${widget.project['id']}:$dest';
        if (expandKey != key) {
          expandTimer?.cancel();
          expandKey = key;
          expandTimer = Timer(const Duration(milliseconds: 550), () {
            if (!mounted) return;
            if (drop?.mode == 'into' && drop?.dest == dest) {
              _refresh(() {
                closed.remove(dest);
                expandKey = '';
              });
              widget.commit(() {}, () {});
            }
          });
        }
      } else {
        expandTimer?.cancel();
        expandKey = '';
      }
    } else {
      expandTimer?.cancel();
      expandKey = '';
    }
  }

  bool _sameDrop(LabDrop? a, LabDrop? b) =>
      a?.key == b?.key &&
      a?.mode == b?.mode &&
      a?.dest == b?.dest &&
      a?.beforeId == b?.beforeId &&
      a?.afterId == b?.afterId;

  void _onRowAccept(LabDrag data, LabRow row, Offset pointer) {
    final info = _computeRowDrop(data, row, pointer);
    final target = info ?? drop;
    if (target == null || target.mode == 'root') {
      _clearDrag();
      return;
    }
    _performDrop(data, target);
  }

  void _onRootMove(LabDrag data, Offset pointer) {
    if (_overAnyRow(pointer)) {
      if (drop?.mode == 'root') _refresh(() => drop = null);
      return;
    }
    final info = (
      key: 'root',
      mode: 'root',
      dest: null,
      beforeKind: null,
      beforeId: null,
      afterKind: null,
      afterId: null,
    );
    if (!_sameDrop(drop, info)) _refresh(() => drop = info);
    expandTimer?.cancel();
    expandKey = '';
  }

  void _onRootAccept(LabDrag data) {
    final info = drop;
    if (info == null || info.mode != 'root') {
      _clearDrag();
      return;
    }
    _performDrop(data, info);
  }

  void _clearDrag() {
    expandTimer?.cancel();
    expandKey = '';
    if (!mounted) return;
    _refresh(() {
      draggingKey = null;
      drop = null;
    });
  }

  JsonObject? _findLabItem(String kind, String? id) {
    if (id == null) return null;
    final list = switch (kind) {
      'folder' => folders,
      'note' => notes,
      'file' => files,
      _ => const <JsonObject>[],
    };
    return list.where((x) => x['id'] == id).firstOrNull;
  }

  Future<void> _performDrop(LabDrag data, LabDrop info) async {
    final item = _findLabItem(data.kind, data.id);
    if (item == null) {
      _clearDrag();
      return;
    }
    final dest = info.mode == 'root' ? null : info.dest;
    if (dest != null && !folders.any((f) => f['id'] == dest)) {
      _clearDrag();
      return;
    }
    if (data.kind == 'folder') {
      final blocked = _subtreeFolders(data.id);
      if (dest != null && blocked.contains(dest)) {
        _clearDrag();
        return;
      }
    }
    final snapshot = <JsonObject, Map<String, dynamic>>{};
    for (final x in [...folders, ...notes, ...files]) {
      snapshot[x] = {
        'labOrder': x['labOrder'],
        'folderId': x['folderId'],
        'parentId': x['parentId'],
      };
    }
    final oldClosed = List.of(closed);
    final srcParent = data.kind == 'folder'
        ? _folderParent(item)
        : _leafParent(item);
    final before = _findLabItem(info.beforeKind ?? '', info.beforeId);
    final after = _findLabItem(info.afterKind ?? '', info.afterId);
    if (srcParent == dest && info.mode != 'before' && info.mode != 'after') {
      // Dropping into the same folder appends to its end, as in the original.
    }
    final entries = _fallbackEntries(dest);
    _ensureManualOrders(entries);
    double order;
    if (info.mode == 'before' || info.mode == 'after') {
      final hiRaw = before?['labOrder'];
      final loRaw = after?['labOrder'];
      final hi = hiRaw is num && hiRaw.isFinite
          ? hiRaw.toDouble()
          : double.infinity;
      final lo = loRaw is num && loRaw.isFinite
          ? loRaw.toDouble()
          : double.negativeInfinity;
      if (lo.isFinite && hi.isFinite) {
        order = lo < hi ? (lo + hi) / 2 : lo + 1;
      } else if (lo.isFinite) {
        order = lo + 1000;
      } else if (hi.isFinite) {
        order = hi - 1000;
      } else {
        order = _orderAfter(entries).toDouble();
      }
    } else {
      order = _orderAfter(entries).toDouble();
    }
    final parentField = data.kind == 'folder' ? 'parentId' : 'folderId';
    final ok = await widget.commit(
      () {
        item['labOrder'] = order;
        item[parentField] = dest;
        var up = dest;
        final seen = <String>{};
        while (up != null && seen.add(up)) {
          closed.remove(up);
          up =
              folders.where((f) => f['id'] == up).firstOrNull?['parentId']
                  as String?;
        }
      },
      () {
        for (final e in snapshot.entries) {
          e.key.addAll(e.value);
        }
        closed
          ..clear()
          ..addAll(oldClosed);
      },
    );
    if (!mounted) return;
    _clearDrag();
    if (!ok) return;
    if (data.kind == 'note' &&
        widget.current?['id'] == data.id &&
        dest != null) {
      _refresh(() => folder = dest);
    }
  }
}

class _LabHover extends StatefulWidget {
  const _LabHover({super.key, required this.builder});
  final Widget Function(bool) builder;
  @override
  State<_LabHover> createState() => _LabHoverState();
}

class _LabHoverState extends State<_LabHover> {
  bool hovered = false;
  @override
  Widget build(BuildContext context) => MouseRegion(
    cursor: SystemMouseCursors.click,
    onEnter: (_) => setState(() => hovered = true),
    onExit: (_) => setState(() => hovered = false),
    child: widget.builder(Focus.maybeOf(context)?.hasFocus == true || hovered),
  );
}
