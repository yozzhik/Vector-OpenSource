part of 'shell_page.dart';

/// Both entry points write the same local preference as InterfaceSettings.
/// Never persist the temporary contrast override supplied by Windows.
extension _WorkspaceControls on _MyHomePageState {
  void _captureIdea() {
    final selected = _selected;
    final _ThoughtOrigin? origin =
        _live.thoughtOrigin ??
        (selected != null || _page == AppPage.home || _page == AppPage.personal
            ? (
                tab: _session.active,
                route: _route,
                task: selected == null
                    ? null
                    : TaskListTarget(widget.store.document.data, selected),
              )
            : null);
    final project = projectOf(_route);
    final folder = _page == AppPage.note ? activeNote?.note['folderId'] : null;
    if (!visit(overview, separate: true, reuse: true)) return;
    _live.thoughtOrigin = origin;
    if (_ideaDraft.empty) {
      _ideaDraft.sourceProject = project;
      _ideaDraft.sourceFolder = folder is String ? folder : null;
    }
    final page = _live.overview;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted && page == _live.overview && _page == AppPage.overview) {
        page.currentState?.focusIdea();
      }
    });
  }

  Future<void> _saveScale(int percent) async {
    if (_savingScale ||
        switchingSpace ||
        !VectorAppearance.scales.contains(percent)) {
      return;
    }
    final value = VectorAppearance.decode(widget.store.appearanceData);
    if (value.scale == percent) return;
    _savingScale = true;
    try {
      await widget.store.saveAppearance(
        value.copyWith(scale: percent).encode(),
      );
      if (mounted) widget.onAppearanceChanged?.call();
    } catch (error) {
      if (mounted) {
        showSaveError(context, error, 'Не удалось сохранить масштаб');
      }
    } finally {
      _savingScale = false;
    }
  }

  void _stepScale(int delta) {
    const steps = VectorAppearance.scales;
    final index = steps.indexOf(context.appearance.scale);
    _saveScale(steps[(index + delta).clamp(0, steps.length - 1)]);
  }

  Widget _scaleControl() {
    final scale = context.appearance.scale;
    return PopupMenuButton<int>(
      popUpAnimationStyle: VectorMotion.menu(context),
      clipBehavior: Clip.antiAlias,
      tooltip: 'Масштаб интерфейса',
      position: PopupMenuPosition.under,
      onSelected: _saveScale,
      itemBuilder: (_) => [
        for (final n in VectorAppearance.scales)
          CheckedPopupMenuItem(
            value: n,
            checked: n == scale,
            height: 32,
            child: Text('$n%'),
          ),
        const PopupMenuDivider(),
        const PopupMenuItem(value: 100, child: Text('Сбросить до 100%')),
      ],
      child: SizedBox(
        width: 49,
        height: 30,
        child: Center(
          child: FittedBox(
            fit: BoxFit.scaleDown,
            child: Text(
              '$scale%',
              style: TextStyle(
                fontSize: 12.5,
                fontWeight: FontWeight.w600,
                color: context.appearance.chrome(
                  scale == 100 ? VectorColor.text2 : VectorColor.accent,
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }

  Future<void> _chooseScale() async {
    final n = await showVectorDialog<int>(
      context: context,
      builder: (ctx) => SimpleDialog(
        title: const Text('Масштаб интерфейса'),
        children: [
          for (final n in VectorAppearance.scales)
            SimpleDialogOption(
              onPressed: () => Navigator.pop(ctx, n),
              child: Text(n == 100 ? '100% · Сбросить' : '$n%'),
            ),
        ],
      ),
    );
    if (n != null && mounted) await _saveScale(n);
  }

  /// A draft may outlive its tab or the day it was written. Resolve only
  /// destinations with current access. The window never sees draft text.
  Widget _draftRoutes(RouteIndex index, ValueChanged<VoidCallback> finish) {
    final book = widget.store.recovery;
    if (book == null) return const SizedBox.shrink();
    final source = widget.store.document;
    return StreamBuilder<void>(
      stream: book.changes,
      builder: (ctx, _) {
        if (!mounted || source != widget.store.document) {
          return const SizedBox.shrink();
        }
        final routes = <AppRoute>{};
        final tasks = <AppRoute, JsonObject>{};
        for (final target in book.pending) {
          final route = switch (target.kind) {
            DraftKind.newEvent ||
            DraftKind.eventEdit => (page: AppPage.events, id: null),
            DraftKind.idea => overview,
            DraftKind.projectTask =>
              target.id == 'all'
                  ? (page: AppPage.project, id: target.project)
                  : stageRoute(target.project!, target.id!),
            DraftKind.subtask => (page: AppPage.mine, id: target.id),
            DraftKind.home => (page: AppPage.home, id: null),
            DraftKind.personal => (page: AppPage.personal, id: null),
            DraftKind.diary => (page: AppPage.diary, id: target.id),
            DraftKind.note => (
              page: AppPage.note,
              id: Uri(pathSegments: [target.project!, target.id!]).toString(),
            ),
          };
          if (target.kind == DraftKind.subtask) {
            final task = uniqueTabItem(source.data['tasks'], target.id);
            if (task != null &&
                TaskListTarget(source.data, task).current(source.data)) {
              tasks[route] = task;
              routes.add(route);
            }
          } else if (index.exists(route) && index.trail(route) != null) {
            routes.add(route);
          }
        }
        if (routes.isEmpty) return const SizedBox.shrink();
        return PopupMenuButton<AppRoute>(
          popUpAnimationStyle: VectorMotion.menu(context),
          clipBehavior: Clip.antiAlias,
          key: const ValueKey('draft-routes'),
          tooltip: 'К черновикам',
          position: PopupMenuPosition.under,
          onSelected: (route) => finish(() {
            if (tasks[route] case final task?) {
              if (source != widget.store.document ||
                  !book.pending.any(
                    (t) => t.kind == DraftKind.subtask && t.id == route.id,
                  )) {
                unavailable();
                return;
              }
              _openLinkedTask(task, resumeDraft: true);
              return;
            }
            if (!routes.contains(route) ||
                source != widget.store.document ||
                !RouteIndex(source.data).exists(route) ||
                RouteIndex(source.data).trail(route) == null) {
              unavailable();
              return;
            }
            if (!visit(route, separate: true, reuse: true, validate: true)) {
              return;
            }
            if (route.page == AppPage.diary) _live.dayRequest++;
            if (route.page == AppPage.events) {
              final page = _live;
              WidgetsBinding.instance.addPostFrameCallback((_) {
                if (mounted && identical(page, _live)) {
                  page.events.currentState?.revealDrafts();
                }
              });
            }
          }),
          itemBuilder: (_) => [
            for (final route in routes)
              PopupMenuItem(
                value: route,
                child: Text(
                  tasks.containsKey(route)
                      ? 'Подзадача · ${tasks[route]!['title']}'
                      : index.title(route, full: true),
                  maxLines: 2,
                  overflow: TextOverflow.ellipsis,
                ),
              ),
          ],
          child: Padding(
            padding: const EdgeInsets.all(8),
            child: Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                VectorIcon(
                  Icons.restore_rounded,
                  size: 18,
                  color: ctx.appearance.color(VectorColor.accent),
                ),
                if (MediaQuery.sizeOf(ctx).width >= 500)
                  Text(
                    ' Черновики · ${routes.length}',
                    style: TextStyle(
                      fontSize: 13,
                      color: ctx.appearance.color(VectorColor.accent),
                    ),
                  ),
              ],
            ),
          ),
        );
      },
    );
  }

  Future<void> _manageTabs(RouteIndex index) async {
    _rememberInput();
    final session = _session;
    final list = session.tabs;
    final rowKeys = <WorkingTab, GlobalKey>{};
    var query = '', cursor = -1;
    var recent = list.length > 10;
    var sections = list.length <= 10;
    final result = await showVectorDialog<VoidCallback>(
      context: context,
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, rebuild) {
          final c = ctx.appearance.color;
          void apply(VoidCallback change) {
            if (!mounted || session != _session) return;
            changeTabs(change);
            rebuild(() {});
          }

          void finish(VoidCallback action) => Navigator.pop(ctx, action);

          final terms = query.trim().toLowerCase().split(RegExp(r'\s+'));
          final paths = {for (final tab in list) tab: index.trail(tab.route)};
          final order = recent
              ? <WorkingTab>{...session.recent, ...list}
              : list;
          final exact = <WorkingTab>[],
              prefix = <WorkingTab>[],
              partial = <WorkingTab>[];
          for (final tab in order) {
            final path = paths[tab];
            if (path == null || !index.exists(tab.route)) {
              if (query.isEmpty) partial.add(tab);
              continue;
            }
            final label = '$path ${index.title(tab.route, full: true)}'
                .toLowerCase();
            if (!terms.every(label.contains)) continue;
            final words = label.split(RegExp(r'\s+'));
            if (query.trim().isEmpty || terms.every(words.contains)) {
              exact.add(tab);
            } else if (terms.every(
              (term) => words.any((w) => w.startsWith(term)),
            )) {
              prefix.add(tab);
            } else {
              partial.add(tab);
            }
          }
          final hits = [...exact, ...prefix, ...partial];
          final selected = cursor >= 0 && cursor < hits.length
              ? hits[cursor]
              : null;
          void select(WorkingTab tab) => finish(() {
            final live = RouteIndex(widget.store.document.data);
            if (!live.exists(tab.route) || live.trail(tab.route) == null) {
              unavailable();
              return;
            }
            activateTab(tab);
          });

          KeyEventResult navigate(FocusNode _, KeyEvent event) {
            if (event is KeyUpEvent || hits.isEmpty) {
              return KeyEventResult.ignored;
            }
            final step = event.logicalKey == LogicalKeyboardKey.arrowDown
                ? 1
                : event.logicalKey == LogicalKeyboardKey.arrowUp
                ? -1
                : 0;
            if (step == 0) return KeyEventResult.ignored;
            rebuild(
              () => cursor = cursor < 0
                  ? (step > 0 ? 0 : hits.length - 1)
                  : (cursor + step) % hits.length,
            );
            final key = rowKeys[hits[cursor]];
            WidgetsBinding.instance.addPostFrameCallback((_) {
              final row = key?.currentContext;
              if (row != null && row.mounted) {
                Scrollable.ensureVisible(row, alignment: .4);
              }
            });
            return KeyEventResult.handled;
          }

          Widget row(int i) {
            final tab = list[i];
            final path = paths[tab];
            final allowed = path != null && index.exists(tab.route);
            final title = allowed
                ? index.title(tab.route, full: true)
                : 'Недоступно';
            final label = allowed ? index.title(tab.route) : title;
            final active = tab == session.active;
            final left = i > 0 && list[i - 1].pinned == tab.pinned;
            final right =
                i + 1 < list.length && list[i + 1].pinned == tab.pinned;
            return Material(
              key: rowKeys.putIfAbsent(tab, GlobalKey.new),
              color: (selected == null ? active : tab == selected)
                  ? c(VectorColor.accentSoft)
                  : Colors.transparent,
              borderRadius: BorderRadius.circular(7),
              child: Row(
                children: [
                  Expanded(
                    child: Semantics(
                      selected: active,
                      button: true,
                      child: InkWell(
                        onTap: allowed ? () => select(tab) : null,
                        child: Padding(
                          padding: const EdgeInsets.symmetric(
                            horizontal: 8,
                            vertical: 8,
                          ),
                          child: Row(
                            children: [
                              VectorIcon(
                                tab.route.page.icon,
                                size: 16,
                                color: c(
                                  active
                                      ? VectorColor.accent
                                      : VectorColor.text3,
                                ),
                              ),
                              const SizedBox(width: 8),
                              Expanded(
                                child: Tooltip(
                                  message: allowed && path.isNotEmpty
                                      ? '$path / $label'
                                      : title,
                                  child: Column(
                                    crossAxisAlignment:
                                        CrossAxisAlignment.start,
                                    children: [
                                      Text(
                                        allowed && path.isNotEmpty
                                            ? label
                                            : title,
                                        maxLines: 1,
                                        overflow: TextOverflow.ellipsis,
                                        style: TextStyle(
                                          fontSize: 14,
                                          fontWeight: active
                                              ? FontWeight.w600
                                              : FontWeight.w500,
                                        ),
                                      ),
                                      if (allowed && path.isNotEmpty)
                                        Text(
                                          path,
                                          maxLines: 1,
                                          overflow: TextOverflow.ellipsis,
                                          style: TextStyle(
                                            color: c(VectorColor.text2),
                                            fontSize: 12,
                                          ),
                                        ),
                                    ],
                                  ),
                                ),
                              ),
                              if (i < 9 && MediaQuery.sizeOf(ctx).width > 600)
                                Text(
                                  'Ctrl+${i + 1}',
                                  style: TextStyle(
                                    fontSize: 11,
                                    color: c(VectorColor.text3),
                                  ),
                                ),
                            ],
                          ),
                        ),
                      ),
                    ),
                  ),
                  _BarButton(
                    'Влево · $title',
                    Icons.chevron_left,
                    left
                        ? () =>
                              apply(() => session.move(tab, list[i - 1], true))
                        : null,
                  ),
                  _BarButton(
                    'Вправо · $title',
                    Icons.chevron_right,
                    right
                        ? () =>
                              apply(() => session.move(tab, list[i + 1], false))
                        : null,
                  ),
                  _BarButton(
                    '${tab.pinned ? "Открепить" : "Закрепить"} · $title',
                    tab.pinned ? Icons.push_pin : Icons.push_pin_outlined,
                    () => apply(() => session.pin(tab)),
                  ),
                  _BarButton(
                    'Закрыть · $title',
                    Icons.close,
                    tab.pinned ? null : () => apply(() => closeWorkingTab(tab)),
                  ),
                ],
              ),
            );
          }

          return Dialog(
            insetPadding: const EdgeInsets.all(14),
            child: ConstrainedBox(
              constraints: const BoxConstraints(maxWidth: 690, maxHeight: 650),
              child: Padding(
                padding: const EdgeInsets.all(16),
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Row(
                      children: [
                        const Expanded(
                          child: Text(
                            'Рабочие вкладки',
                            style: TextStyle(
                              fontSize: 18,
                              fontWeight: FontWeight.w600,
                            ),
                          ),
                        ),
                        _draftRoutes(index, finish),
                        _BarButton(
                          'Закрыть окно вкладок',
                          Icons.close,
                          () => Navigator.pop(ctx),
                        ),
                      ],
                    ),
                    const SizedBox(height: 8),
                    Focus(
                      onKeyEvent: navigate,
                      child: TextField(
                        key: const ValueKey('tab-search'),
                        autofocus: true,
                        onChanged: (value) => rebuild(() {
                          query = value;
                          cursor = value.trim().isEmpty ? -1 : 0;
                        }),
                        onSubmitted: (_) {
                          if (hits.isNotEmpty) select(selected ?? hits.first);
                        },
                        decoration: InputDecoration(
                          isDense: true,
                          prefixIcon: const VectorIcon(Icons.search, size: 19),
                          hintText: 'Вкладка, проект или папка',
                          suffixIcon: MediaQuery.sizeOf(ctx).width < 620
                              ? null
                              : const Padding(
                                  padding: EdgeInsets.all(12),
                                  child: Text(
                                    'Ctrl+Shift+A  ·  ↑ ↓  Enter',
                                    style: TextStyle(fontSize: 12),
                                  ),
                                ),
                        ),
                      ),
                    ),
                    Row(
                      children: [
                        TextButton(
                          onPressed: () => rebuild(() {
                            recent = false;
                            cursor = -1;
                          }),
                          child: Text(
                            query.isEmpty
                                ? 'Открыто · ${list.length}'
                                : 'Найдено · ${hits.length}',
                            style: TextStyle(
                              color: c(
                                !recent
                                    ? VectorColor.accent
                                    : VectorColor.text2,
                              ),
                            ),
                          ),
                        ),
                        TextButton(
                          onPressed: () => rebuild(() {
                            recent = true;
                            cursor = -1;
                          }),
                          child: Text(
                            'Недавние',
                            style: TextStyle(
                              color: c(
                                recent ? VectorColor.accent : VectorColor.text2,
                              ),
                            ),
                          ),
                        ),
                        const Spacer(),
                        if (query.isEmpty)
                          _BarButton(
                            'Основные разделы',
                            sections
                                ? Icons.expand_less
                                : Icons.grid_view_rounded,
                            () => rebuild(() => sections = !sections),
                          ),
                      ],
                    ),
                    Flexible(
                      child: ListView(
                        shrinkWrap: true,
                        children: [
                          if (sections && query.isEmpty) ...[
                            Text(
                              'Основные разделы',
                              style: TextStyle(
                                fontSize: 13,
                                color: c(VectorColor.text3),
                              ),
                            ),
                            const SizedBox(height: 5),
                            Wrap(
                              spacing: 5,
                              runSpacing: 5,
                              children: [
                                for (final page in [
                                  AppPage.overview,
                                  AppPage.home,
                                  AppPage.personal,
                                  AppPage.mine,
                                  AppPage.projects,
                                  AppPage.events,
                                  AppPage.diary,
                                  AppPage.focus,
                                  AppPage.planning,
                                  AppPage.chat,
                                  AppPage.ai,
                                  AppPage.settings,
                                ])
                                  OutlinedButton.icon(
                                    key: ValueKey('main-tab-${page.name}'),
                                    style: OutlinedButton.styleFrom(
                                      minimumSize: const Size(0, 36),
                                      padding: const EdgeInsets.symmetric(
                                        horizontal: 10,
                                        vertical: 6,
                                      ),
                                    ),
                                    icon: VectorIcon(page.icon, size: 14),
                                    label: Text(page.title),
                                    onPressed: () => finish(
                                      () => visit(
                                        (page: page, id: null),
                                        separate: true,
                                        reuse: true,
                                      ),
                                    ),
                                  ),
                              ],
                            ),
                            const SizedBox(height: 12),
                          ],
                          if (hits.isEmpty)
                            const Padding(
                              padding: EdgeInsets.all(16),
                              child: Text(
                                'Открытых вкладок по этому запросу нет',
                              ),
                            ),
                          for (final tab in hits) row(list.indexOf(tab)),
                        ],
                      ),
                    ),
                    const Divider(height: 18),
                    Wrap(
                      spacing: 8,
                      runSpacing: 4,
                      children: [
                        TextButton.icon(
                          icon: const VectorIcon(Icons.add, size: 16),
                          onPressed: () => finish(() => search(separate: true)),
                          label: const Text('Новая вкладка'),
                        ),
                        TextButton(
                          onPressed: () => finish(() => editCustomTab()),
                          child: const Text('Создать свою'),
                        ),
                        if (MediaQuery.sizeOf(ctx).width < 660)
                          TextButton(
                            onPressed: () => finish(_captureIdea),
                            child: const Text('Записать мысль'),
                          ),
                        if (MediaQuery.sizeOf(ctx).width < 550)
                          TextButton(
                            onPressed: () => apply(session.bookmark),
                            child: Text(
                              session.link(_route) == null
                                  ? 'Добавить в быстрые ссылки'
                                  : 'Убрать из быстрых ссылок',
                            ),
                          ),
                        if (session.closed.isNotEmpty)
                          TextButton(
                            onPressed: () => apply(reopenTab),
                            child: const Text('Вернуть закрытую вкладку'),
                          ),
                        if (MediaQuery.sizeOf(ctx).width < 550)
                          TextButton(
                            onPressed: () => finish(_chooseScale),
                            child: Text('Масштаб · ${ctx.appearance.scale}%'),
                          ),
                      ],
                    ),
                  ],
                ),
              ),
            ),
          );
        },
      ),
    );
    if (mounted && session == _session) result?.call();
  }
}
