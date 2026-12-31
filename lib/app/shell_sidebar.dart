part of 'shell_page.dart';

extension _ShellSidebar on _MyHomePageState {
  bool get sidebarCompact => _session.compact || _useRail;

  Future<void> hideFromSidebar(String id) async {
    final session = _session;
    try {
      await widget.store.setSidebarVisible(id, false);
      if (mounted && session == _session) _refreshShell(() {});
    } catch (error) {
      if (mounted && session == _session) {
        showSaveError(context, error, 'Не удалось скрыть раздел');
      }
    }
  }

  Future<void> sectionMenu(AppPage page, Offset point) async {
    final session = _session;
    final hideable = page != AppPage.overview;
    final action = await showSidebarMenu(context, point, {
      'new': 'Открыть в новой вкладке',
      if (page == AppPage.projects) ...{
        'name': 'По названию',
        'count': 'По количеству дел',
        'progress': 'По прогрессу',
        'due': 'По ближайшему сроку',
      },
      if (hideable) 'hide': 'Скрыть с панели',
      'settings': 'Настройки вида',
    });
    if (!mounted || action == null || session != _session) return;
    switch (action) {
      case 'new':
        visit((page: page, id: null), separate: true);
      case 'settings':
        _go(AppPage.settings);
      case 'hide':
        await hideFromSidebar(page.name);
      default:
        withCatalog((page) => page.sort(action));
    }
  }

  Widget nav(
    AppPage page,
    bool compact, {
    int count = 0,
    bool overdue = false,
    bool primary = false,
  }) {
    final c = context.appearance.chrome;
    final label = context.ui(
      page == AppPage.projects ? 'Рабочая зона' : page.title,
    );
    final active =
        page == _page ||
        (compact &&
            (_useRail || MediaQuery.sizeOf(context).height < 660) &&
            page == AppPage.projects &&
            projectOf(_route) != null);
    // Keep all main destinations above the fixed footer on short rails.
    final shortRail = compact && MediaQuery.sizeOf(context).height < 580;
    return Padding(
      padding: EdgeInsets.symmetric(
        horizontal: compact ? 8 : 10,
        vertical: primary && !shortRail ? 1 : 0,
      ),
      child: Tooltip(
        message: label,
        waitDuration: const Duration(milliseconds: 600),
        child: Semantics(
          selected: active,
          button: true,
          label: compact && count > 0 ? '$label · $count' : null,
          child: middleOpen(
            page,
            GestureDetector(
              onSecondaryTapDown: (e) => sectionMenu(page, e.globalPosition),
              child: Material(
                animationDuration: context.feedbackDuration,
                color: active
                    ? context.surfaceTint(c(VectorColor.accent), amount: .18)
                    : Colors.transparent,
                borderRadius: BorderRadius.circular(8),
                clipBehavior: Clip.antiAlias,
                child: InkWell(
                  onTap: () => sidebarGo(page),
                  hoverColor: active
                      ? Colors.transparent
                      : c(VectorColor.text1).withValues(alpha: .035),
                  child: SizedBox(
                    height: shortRail
                        ? ((MediaQuery.sizeOf(context).height - 201) / 12)
                              .clamp(21.0, 32.0)
                        : context.appearance.compact
                        ? (primary ? 32 : 29)
                        : primary && !shortRail
                        ? 37
                        : 32,
                    child: Row(
                      children: [
                        AnimatedContainer(
                          duration: context.feedbackDuration,
                          curve: Curves.easeOutCubic,
                          width: 3,
                          height: active ? 22 : 0,
                          decoration: BoxDecoration(
                            color: c(VectorColor.accent),
                            borderRadius: BorderRadius.circular(2),
                          ),
                        ),
                        SizedBox(width: compact ? 8 : 7),
                        VectorIcon(
                          page.icon,
                          size: shortRail
                              ? 16
                              : primary
                              ? 18
                              : 17,
                          color: c(
                            active ? VectorColor.accent : VectorColor.text3,
                          ),
                        ),
                        if (!compact) ...[
                          const SizedBox(width: 9),
                          Expanded(
                            child: Text(
                              label,
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                              style: TextStyle(
                                fontSize: 13.5,
                                color: c(
                                  active
                                      ? VectorColor.accent
                                      : VectorColor.text2,
                                ),
                                fontWeight: active
                                    ? FontWeight.w600
                                    : FontWeight.normal,
                              ),
                            ),
                          ),
                          if (count > 0)
                            Padding(
                              padding: const EdgeInsets.only(right: 8),
                              child: WorkCount(
                                count,
                                tone: overdue ? c(VectorColor.danger) : null,
                              ),
                            ),
                        ],
                      ],
                    ),
                  ),
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }

  Widget sidebar(bool compact) {
    final c = context.appearance.chrome;
    return Container(
      width: compact ? 56 : null,
      decoration: BoxDecoration(
        color: context.appearance.sidebar,
        border: Border(right: BorderSide(color: c(VectorColor.stroke1))),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Expanded(
            child: StreamBuilder<void>(
              stream: widget.store.changes,
              builder: (context, _) {
                final data = widget.store.document.data;
                final counts = computeSidebarCounts(data, now: DateTime.now());
                final hidden = widget.store.hiddenSidebar;
                final projects = _page == AppPage.ai
                    ? contextProjects(data).values.toList()
                    : (data['projects'] as List).cast<JsonObject>();
                final organizer = [
                  AppPage.personal,
                  AppPage.home,
                  AppPage.events,
                  AppPage.focus,
                ].where((p) => !hidden.contains(p.name));
                final folded = _session.folded;
                return CustomScrollView(
                  slivers: [
                    SliverToBoxAdapter(
                      child: Column(
                        children: [
                          SizedBox(height: compact ? 6 : 14),
                          for (final page in [
                            AppPage.overview,
                            AppPage.projects,
                            AppPage.planning,
                            AppPage.mine,
                            AppPage.knowledge,
                            AppPage.chat,
                            AppPage.ai,
                            AppPage.diary,
                          ])
                            if (!hidden.contains(page.name) ||
                                page == AppPage.overview)
                              nav(
                                page,
                                compact,
                                primary: true,
                                count: counts.counts[page.name] ?? 0,
                                overdue: counts.overdue.contains(page.name),
                              ),
                          Divider(
                            height: 10,
                            indent: 16,
                            endIndent: 16,
                            color: c(VectorColor.stroke2),
                          ),
                        ],
                      ),
                    ),
                    if (!hidden.contains(AppPage.projects.name)) ...[
                      SliverToBoxAdapter(
                        child: compact
                            ? const SizedBox.shrink()
                            : Padding(
                                padding: const EdgeInsets.symmetric(
                                  horizontal: 10,
                                ),
                                child: middleOpen(
                                  AppPage.projects,
                                  _SidebarGroup(
                                    title: context.ui('Проекты'),
                                    isFolded: folded.contains('projects'),
                                    active: false,
                                    toggle: () => fold('projects'),
                                    open: () => sidebarGo(AppPage.projects),
                                    onMenu: (p) =>
                                        sectionMenu(AppPage.projects, p),
                                    create: () => withCatalog((p) => p.edit()),
                                    createTitle: 'Создать проект',
                                    empty: !projects.any(
                                      (p) =>
                                          p['hidden'] != true &&
                                          p['archived'] != true,
                                    ),
                                  ),
                                ),
                              ),
                      ),
                      if (!compact && !folded.contains('projects'))
                        ProjectTree(
                          onMove: moveProject,
                          onMenu: projectMenu,
                          counts: counts.counts,
                          overdue: counts.overdue,
                          projects: projects,
                          selected: projectOf(_route),
                          open: (id) => sidebarGo(AppPage.project, id),
                          openBackground: (id) => visit(
                            (page: AppPage.project, id: id),
                            separate: true,
                            background: true,
                          ),
                        ),
                    ],
                    if (compact &&
                        !_useRail &&
                        !hidden.contains(AppPage.projects.name) &&
                        _page != AppPage.ai)
                      _projectShortcuts(projects),
                    SliverToBoxAdapter(child: customSidebar(compact, hidden)),
                    if (organizer.isNotEmpty)
                      SliverToBoxAdapter(
                        child: Column(
                          children: [
                            if (!compact)
                              Padding(
                                padding: const EdgeInsets.symmetric(
                                  horizontal: 10,
                                ),
                                child: _SidebarGroup(
                                  title: context.ui('Органайзер'),
                                  isFolded: folded.contains('organizer'),
                                  toggle: () => fold('organizer'),
                                ),
                              ),
                            if (compact || !folded.contains('organizer'))
                              for (final page in organizer)
                                nav(
                                  page,
                                  compact,
                                  count: counts.counts[page.name] ?? 0,
                                  overdue: counts.overdue.contains(page.name),
                                ),
                            SizedBox(height: compact ? 3 : 12),
                          ],
                        ),
                      ),
                  ],
                );
              },
            ),
          ),
          Divider(height: 1, color: c(VectorColor.stroke1)),
          workspaceFooter(compact),
        ],
      ),
    );
  }

  Widget _projectShortcuts(List<JsonObject> projects) {
    final active = projectOf(_route);
    final list = projects
        .where(
          (p) =>
              p['hidden'] != true &&
              p['archived'] != true &&
              p['id'] is String &&
              p['members'] is List &&
              (p['members'] as List).contains('me'),
        )
        .toList();
    final count = ((MediaQuery.sizeOf(context).height - 624) / 36)
        .floor()
        .clamp(0, 6);
    final visible = list.take(count).toList();
    if (visible.isNotEmpty &&
        active != null &&
        !visible.any((p) => p['id'] == active)) {
      final current = list.where((p) => p['id'] == active).firstOrNull;
      if (current != null) visible.last = current;
    }
    return SliverToBoxAdapter(
      child: Column(
        children: [
          for (final p in visible)
            Builder(
              builder: (ctx) {
                final id = p['id'] as String;
                final name = p['title'].toString().trim();
                final color = Color(
                  int.tryParse(
                        p['color'].toString().replaceFirst('#', 'ff'),
                        radix: 16,
                      ) ??
                      0xfff0a262,
                );
                final selected = id == active;
                return Padding(
                  padding: const EdgeInsets.only(bottom: 4),
                  child: Tooltip(
                    message: name,
                    child: Semantics(
                      selected: selected,
                      button: true,
                      label: name,
                      child: middleOpen(
                        AppPage.project,
                        GestureDetector(
                          onSecondaryTapDown: (e) =>
                              projectMenu(p, e.globalPosition),
                          child: Material(
                            color: context.surfaceTint(
                              color,
                              amount: selected ? .24 : .09,
                            ),
                            shape: RoundedRectangleBorder(
                              borderRadius: BorderRadius.circular(7),
                              side: selected
                                  ? BorderSide(color: color)
                                  : BorderSide.none,
                            ),
                            clipBehavior: Clip.antiAlias,
                            child: InkWell(
                              key: ValueKey('rail-project-$id'),
                              onTap: () => sidebarGo(AppPage.project, id),
                              child: SizedBox.square(
                                dimension: 30,
                                child: Center(
                                  child: Text(
                                    name.characters
                                        .take(2)
                                        .toString()
                                        .toUpperCase(),
                                    style: TextStyle(
                                      fontSize: 11,
                                      fontWeight: FontWeight.w700,
                                      color:
                                          context.appearance.light ||
                                              context.appearance.contrast
                                          ? context.appearance.color(
                                              VectorColor.text1,
                                            )
                                          : Color.lerp(
                                              color,
                                              Colors.white,
                                              .38,
                                            ),
                                    ),
                                  ),
                                ),
                              ),
                            ),
                          ),
                        ),
                        id,
                      ),
                    ),
                  ),
                );
              },
            ),
          if (visible.isNotEmpty)
            const Divider(indent: 15, endIndent: 15, height: 12),
        ],
      ),
    );
  }

  Widget workspaceFooter(bool compact) {
    final c = context.appearance.chrome;
    final data = widget.store.document.data;
    final spaces = data['workspaces'] as List;
    final name =
        spaces.firstWhere((w) => w['id'] == data['activeWs'])['name'] as String;
    final picker = PopupMenuButton<String>(
      popUpAnimationStyle: VectorMotion.menu(context),
      clipBehavior: Clip.antiAlias,
      tooltip: 'Пространства',
      onSelected: (id) => id == '#tab' ? editCustomTab() : selectSpace(id),
      itemBuilder: (_) => [
        for (final w in spaces)
          CheckedPopupMenuItem(
            value: w['id'],
            checked: w['id'] == data['activeWs'],
            child: Text(w['name']),
          ),
        const PopupMenuDivider(),
        const PopupMenuItem(value: '#tab', child: Text('Создать вкладку')),
        const PopupMenuItem(value: '#new', child: Text('Новое пространство')),
      ],
      child: SizedBox(
        height: 36,
        child: Row(
          mainAxisAlignment: compact
              ? MainAxisAlignment.center
              : MainAxisAlignment.start,
          children: [
            CircleAvatar(
              radius: 13,
              backgroundColor: c(VectorColor.accent),
              child: Text(
                name.trim().isEmpty
                    ? 'Я'
                    : name.trim().characters.first.toUpperCase(),
                style: TextStyle(
                  fontSize: 12,
                  fontWeight: FontWeight.bold,
                  color: c(VectorColor.onAccent),
                ),
              ),
            ),
            if (!compact) ...[
              const SizedBox(width: 8),
              Flexible(
                child: Text(
                  name,
                  overflow: TextOverflow.ellipsis,
                  style: const TextStyle(
                    fontSize: 12.5,
                    fontWeight: FontWeight.w600,
                  ),
                ),
              ),
            ],
          ],
        ),
      ),
    );
    final settings = middleOpen(
      AppPage.settings,
      _BarButton(
        'Настройки',
        Icons.settings_outlined,
        () => sidebarGo(AppPage.settings),
      ),
    );
    return Padding(
      padding: EdgeInsets.symmetric(
        horizontal: compact ? 5 : 12,
        vertical: compact ? 5 : 10,
      ),
      child: compact
          ? Column(children: [picker, settings])
          : Row(
              children: [
                Expanded(child: picker),
                settings,
              ],
            ),
    );
  }
}

class _SidebarGroup extends StatelessWidget {
  const _SidebarGroup({
    required this.title,
    required this.isFolded,
    required this.toggle,
    this.create,
    this.createTitle,
    this.open,
    this.onMenu,
    this.active = false,
    this.empty = false,
  });
  final String title;
  final bool isFolded, active, empty;
  final VoidCallback toggle;
  final VoidCallback? create, open;
  final String? createTitle;
  final ValueChanged<Offset>? onMenu;
  @override
  Widget build(BuildContext context) {
    final c = context.appearance.chrome;
    final toggleLabel = '${isFolded ? "Развернуть" : "Свернуть"} «$title»';
    final icon = isFolded ? Icons.chevron_right : Icons.expand_more;
    final canFold = !empty;
    final combined = open == null && canFold;
    final label = Text(
      title,
      overflow: TextOverflow.ellipsis,
      maxLines: 1,
      style: TextStyle(
        fontSize: 12.5,
        letterSpacing: .45,
        fontWeight: FontWeight.w600,
        color: c(active ? VectorColor.accent : VectorColor.text3),
      ),
    );
    return Padding(
      padding: const EdgeInsets.only(top: 8),
      child: ActionReveal(
        child: GestureDetector(
          onSecondaryTapDown: (e) => onMenu?.call(e.globalPosition),
          child: Material(
            color: active
                ? context.surfaceTint(c(VectorColor.accent), amount: .18)
                : Colors.transparent,
            borderRadius: BorderRadius.circular(8),
            animationDuration: Duration.zero,
            child: SizedBox(
              height: 30,
              child: Row(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  Expanded(
                    child: !canFold && open == null && create == null
                        ? Padding(
                            padding: const EdgeInsets.only(left: 8),
                            child: Align(
                              alignment: Alignment.centerLeft,
                              child: label,
                            ),
                          )
                        : Tooltip(
                            message: combined ? toggleLabel : '',
                            child: Semantics(
                              button: true,
                              expanded: combined ? !isFolded : null,
                              selected: open == null ? null : active,
                              child: InkWell(
                                onTap: open ?? (empty ? create : toggle),
                                focusColor: c(VectorColor.active),
                                borderRadius: BorderRadius.circular(8),
                                child: Padding(
                                  padding: const EdgeInsets.only(left: 8),
                                  child: Row(
                                    children: [
                                      Expanded(child: label),
                                      if (combined)
                                        SizedBox(
                                          width: 29,
                                          child: Center(
                                            child: AnimatedRotation(
                                              turns: isFolded ? 0 : .25,
                                              duration: VectorMotion.time(
                                                context,
                                                125,
                                              ),
                                              curve: Curves.easeOutCubic,
                                              child: VectorIcon(
                                                Icons.chevron_right,
                                                size: 15,
                                                color: c(VectorColor.text3),
                                              ),
                                            ),
                                          ),
                                        ),
                                    ],
                                  ),
                                ),
                              ),
                            ),
                          ),
                  ),
                  if (canFold && open != null)
                    Semantics(
                      expanded: !isFolded,
                      child: RevealedAction(
                        child: _BarButton(toggleLabel, icon, toggle),
                      ),
                    ),
                  // Reserve the action column so disclosure controls align
                  // and never move when the pointer or focus enters a group.
                  SizedBox(
                    width: 29,
                    child: create == null
                        ? null
                        : AddAction(
                            child: _BarButton(createTitle!, Icons.add, create),
                          ),
                  ),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }
}
