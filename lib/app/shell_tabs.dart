part of 'shell_page.dart';

/// Custom tabs of the space: creation, deletion, order and the panel lines.
extension _ShellTabs on _MyHomePageState {
  List get tabs => widget.store.document.data['customTabs'];
  JsonObject? get activeTab =>
      tabs.where((t) => t['id'] == _route.id).firstOrNull;
  ({JsonObject project, JsonObject note})? get activeNote {
    final path = Uri.tryParse(_route.id ?? '')?.pathSegments;
    if (path == null || path.length != 2) return null;
    for (final p in widget.store.document.data['projects']) {
      if (p['id'] != path.first) continue;
      for (final n in p['notes']) {
        if (n['id'] == path.last) {
          return (project: p as JsonObject, note: n as JsonObject);
        }
      }
    }
    return null;
  }

  Future<void> editCustomTab([JsonObject? existing]) async {
    final doc = widget.store.document;
    final space = doc.data['activeWs'];
    final list = tabs;
    final before = jsonEncode(existing);
    final draft = await editTabDialog(context, doc, existing);
    if (!mounted || draft == null) return;
    if (!identical(doc, widget.store.document) ||
        doc.data['activeWs'] != space ||
        !identical(list, tabs) ||
        jsonEncode(existing) != before) {
      unavailable();
      return;
    }
    await _saveShortcut(draft, existing);
  }

  Future<void> pinProjectNote(JsonObject project, JsonObject note) async {
    final draft = <String, dynamic>{
      'id': newEntityId('ct'),
      'projectId': project['id'],
      'type': 'shared',
      'targetId': note['id'],
      'title': note['title'],
      'created': DateTime.now().millisecondsSinceEpoch,
    };
    final data = widget.store.document.data;
    if (!identical(project, tabProject(data, draft)) ||
        !identical(note, tabDocument(data, draft))) {
      unavailable();
      return;
    }
    await _saveShortcut(draft, null);
  }

  Future<void> _saveShortcut(JsonObject draft, JsonObject? existing) async {
    final list = tabs, data = widget.store.document.data;
    final index = existing == null ? list.length : list.indexOf(existing);
    final space = data['activeWs'];
    if (index < 0 || !TaskActionTarget.canWriteWorkspace(data)) {
      unavailable();
      return;
    }
    final shared = draft['type'] == 'shared', map = draft['type'] == 'map';
    final project = tabProject(data, draft);
    final field = tabCollection(draft);
    final old = project?[field];
    List? replacement;
    if (map && draft['projectId'] == '') {
      if (existing == null || existing['type'] != 'map') {
        draft['mindMap'] = newMindMap(draft['title']);
      }
    } else if (map || shared) {
      if (project == null) {
        unavailable();
        return;
      }
      if ((draft['targetId'] ?? '') == '') {
        if (tabLocked(project) || old != null && old is! List) {
          unavailable();
          return;
        }
        final now = DateTime.now().millisecondsSinceEpoch;
        final item = map
            ? newMindMap(draft['title'])
            : <String, dynamic>{
                'id': newEntityId('n'),
                'title': draft['title'],
                'body': '',
                'created': now,
                'updated': now,
                'pinned': false,
                'folderId': null,
              };
        draft['targetId'] = item['id'];
        replacement = [...?old as List?, item];
      } else {
        if (tabDocument(data, draft) == null) {
          unavailable();
          return;
        }
        final match = list
            .whereType<JsonObject>()
            .where(
              (row) =>
                  row['type'] == draft['type'] &&
                  row['targetId'] == draft['targetId'] &&
                  row['projectId'] == draft['projectId'] &&
                  row != existing,
            )
            .firstOrNull;
        if (match != null) {
          visit((page: AppPage.tab, id: match['id'] as String), reuse: true);
          ScaffoldMessenger.of(context).showSnackBar(
            const SnackBar(content: Text('Уже в «Моих вкладках»')),
          );
          return;
        }
      }
    }
    if (await applyChange(
          () {
            if (replacement != null) project![field] = replacement;
            if (existing == null) {
              list.add(draft);
            } else {
              list[index] = draft;
            }
          },
          () {
            if (replacement != null) {
              if (old == null) {
                project!.remove(field);
              } else {
                project![field] = old;
              }
            }
            if (existing == null) {
              list.remove(draft);
            } else {
              list[index] = existing;
            }
          },
        ) &&
        mounted &&
        identical(list, tabs) &&
        data['activeWs'] == space) {
      if (shared && activeNote?.note == tabDocument(data, draft)) {
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(content: Text('Заметка в «Моих вкладках»')),
        );
      } else {
        visit((page: AppPage.tab, id: draft['id'] as String), reuse: true);
      }
    }
  }

  Future<void> deleteTab(JsonObject t) async {
    final list = tabs, index = list.indexOf(t);
    if (index < 0 ||
        !TaskActionTarget.canWriteWorkspace(widget.store.document.data)) {
      return;
    }
    if (t['type'] == 'map' && t['projectId'] == '') {
      final remove = await showVectorDialog<bool>(
        context: context,
        builder: (ctx) => VectorDialog(
          title: const Text('Удалить вкладку вместе с картой?'),
          content: const Text('Эта карта хранится только во вкладке.'),
          confirmLabel: 'Удалить карту',
          onConfirm: () => Navigator.pop(ctx, true),
        ),
      );
      if (!mounted ||
          remove != true ||
          !identical(tabs, list) ||
          list.indexOf(t) != index ||
          !TaskActionTarget.canWriteWorkspace(widget.store.document.data)) {
        return;
      }
    }
    void restore() => list.insert(index.clamp(0, list.length), t);
    if (await applyChange(() => list.remove(t), restore) && mounted) {
      if (_page == AppPage.tab && _route.id == t['id']) {
        _go(AppPage.overview);
      }
      ScaffoldMessenger.of(context).removeCurrentSnackBar();
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: const Text('Вкладка удалена'),
          action: SnackBarAction(
            label: 'Отменить',
            onPressed: () {
              if (identical(list, tabs)) {
                applyChange(restore, () => list.remove(t));
              }
            },
          ),
        ),
      );
    }
  }

  void moveTab(JsonObject t, JsonObject destination, bool before) {
    final list = tabs, old = list.indexOf(t);
    if (t == destination || old < 0 || !list.contains(destination)) return;
    applyChange(
      () {
        list.removeAt(old);
        list.insert(list.indexOf(destination) + (before ? 0 : 1), t);
      },
      () {
        list.remove(t);
        list.insert(old, t);
      },
    );
  }

  Widget customSidebar(bool compact, Set<String> hidden) {
    final visible = tabs
        .where((t) => !hidden.contains('tab:${t['id']}'))
        .toList();
    final data = widget.store.document.data;
    final group = data['customTabGroupTitle'] ?? context.ui('Мои вкладки');
    return Padding(
      padding: EdgeInsets.symmetric(horizontal: compact ? 8 : 10),
      child: Column(
        children: [
          if (!compact)
            _SidebarGroup(
              title: group.toString(),
              isFolded: _session.folded.contains('custom'),
              toggle: () => fold('custom'),
              create: () => editCustomTab(),
              createTitle: 'Новая вкладка',
              empty: visible.isEmpty,
              onMenu: (where) async {
                final action = await showSidebarMenu(context, where, {
                  'name': 'Переименовать раздел',
                  'new': 'Новая вкладка',
                });
                if (!mounted) return;
                if (action == 'new') {
                  editCustomTab();
                  return;
                }
                if (action == 'name') {
                  final v = await textDialog('Название раздела', group);
                  if (v != null && v.trim().isNotEmpty && mounted) {
                    await applyChange(
                      () => data['customTabGroupTitle'] = v.trim(),
                      () => data['customTabGroupTitle'] = group,
                    );
                  }
                }
              },
            ),
          if (compact || !_session.folded.contains('custom'))
            for (final t in visible)
              Builder(
                builder: (rowContext) {
                  final idx = visible.indexOf(t);
                  return DragTarget<({String tab})>(
                    onWillAcceptWithDetails: (d) => d.data.tab != t['id'],
                    onAcceptWithDetails: (d) {
                      final box = rowContext.findRenderObject() as RenderBox;
                      final source = tabs
                          .where((x) => x['id'] == d.data.tab)
                          .firstOrNull;
                      if (source != null) {
                        moveTab(
                          source,
                          t,
                          box.globalToLocal(d.offset).dy < box.size.height / 2,
                        );
                      }
                    },
                    builder: (_, hover, _) => Draggable<({String tab})>(
                      data: (tab: t['id'] as String),
                      dragAnchorStrategy: pointerDragAnchorStrategy,
                      feedback: Material(child: Text(t['title'])),
                      child: GestureDetector(
                        onSecondaryTapDown: (e) async {
                          final action = await showSidebarMenu(
                            context,
                            e.globalPosition,
                            {
                              'open': 'Открыть',
                              'separate': 'Открыть в новой вкладке',
                              if (idx > 0) 'up': 'Выше в списке',
                              if (idx + 1 < visible.length)
                                'down': 'Ниже в списке',
                              'edit': 'Переименовать / настроить',
                              'hide': 'Скрыть с панели',
                              'delete': 'Удалить вкладку',
                            },
                          );
                          if (!mounted ||
                              !identical(data, widget.store.document.data) ||
                              !tabs.contains(t)) {
                            return;
                          }
                          switch (action) {
                            case 'separate':
                              visit((
                                page: AppPage.tab,
                                id: t['id'] as String,
                              ), separate: true);
                            case 'open':
                              _go(AppPage.tab, t['id']);
                            case 'up':
                              moveTab(t, visible[idx - 1], true);
                            case 'down':
                              moveTab(t, visible[idx + 1], false);
                            case 'edit':
                              editCustomTab(t);
                            case 'hide':
                              await hideFromSidebar('tab:${t['id']}');
                            case 'delete':
                              deleteTab(t);
                          }
                        },
                        child: Material(
                          animationDuration: Duration.zero,
                          color:
                              (_page == AppPage.tab && _route.id == t['id']) ||
                                  (_page == AppPage.note &&
                                      t['type'] == 'shared' &&
                                      activeNote != null &&
                                      identical(
                                        activeNote!.note,
                                        tabDocument(data, t),
                                      ))
                              ? context.appearance.chrome(
                                  VectorColor.accentSoft,
                                )
                              : Colors.transparent,
                          shape: RoundedRectangleBorder(
                            borderRadius: BorderRadius.circular(8),
                            side: hover.isEmpty
                                ? BorderSide.none
                                : BorderSide(
                                    color: context.appearance.chrome(
                                      VectorColor.accent,
                                    ),
                                  ),
                          ),
                          child: InkWell(
                            hoverColor: context.appearance
                                .chrome(VectorColor.text1)
                                .withValues(alpha: .035),
                            onTap: () => sidebarGo(AppPage.tab, t['id']),
                            child: middleOpen(
                              AppPage.tab,
                              Tooltip(
                                message: t['title'],
                                child: SizedBox(
                                  height: 30,
                                  child: Row(
                                    children: [
                                      const SizedBox(width: 8),
                                      VectorIcon(
                                        tabIcons[t['type']] ?? Icons.tab,
                                        size: 16,
                                        color: context.appearance.chrome(
                                          VectorColor.text3,
                                        ),
                                      ),
                                      if (!compact) ...[
                                        const SizedBox(width: 8),
                                        Expanded(
                                          child: Text(
                                            t['title'],
                                            style: TextStyle(
                                              color: context.appearance.chrome(
                                                VectorColor.text2,
                                              ),
                                              fontSize: 13.5,
                                            ),
                                            overflow: TextOverflow.ellipsis,
                                          ),
                                        ),
                                      ],
                                    ],
                                  ),
                                ),
                              ),
                              t['id'],
                            ),
                          ),
                        ),
                      ),
                    ),
                  );
                },
              ),
        ],
      ),
    );
  }
}
