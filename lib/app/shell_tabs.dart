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
    final draft = await editTabDialog(context, widget.store.document, existing);
    if (draft == null || !mounted) return;
    final list = tabs,
        index = existing == null ? list.length : list.indexOf(existing);
    if (index < 0) return;
    if (await applyChange(
          () {
            if (existing == null) {
              list.add(draft);
            } else {
              list[index] = draft;
            }
          },
          () {
            if (existing == null) {
              list.remove(draft);
            } else {
              list[index] = existing;
            }
          },
        ) &&
        mounted) {
      _go(AppPage.tab, draft['id']);
    }
  }

  Future<void> deleteTab(JsonObject t) async {
    final list = tabs, index = list.indexOf(t);
    if (index < 0) return;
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
                          color: _page == AppPage.tab && _route.id == t['id']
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
