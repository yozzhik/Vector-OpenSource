part of 'shell_page.dart';

extension _ShellBar on _MyHomePageState {
  // Positions in the scrolled strip overlap later toolbar controls. Use the
  // logical order so Tab and Shift+Tab cannot loop back into hidden tabs.
  Widget topBar() => FocusTraversalGroup(
    policy: WidgetOrderTraversalPolicy(),
    child: _toolbarContent(),
  );

  Widget _toolbarContent() => StreamBuilder<void>(
    stream: widget.store.changes,
    builder: (context, _) => WindowCaption(
      enabled: true,
      builder: (context, box, inset, addTab, gapEnd) {
        final c = context.appearance.chrome;
        final data = widget.store.document.data;
        final index = RouteIndex(
          _page == AppPage.ai
              ? {
                  'projects': contextCaptions(data),
                  'customTabs': data['customTabs'],
                }
              : data,
        );
        String tabTitle(AppRoute route, {bool full = false}) {
          final text = index.title(route, full: full);
          return route.id == null ? context.ui(text) : text;
        }

        final tabs = _session.tabs;
        final gap = inset == 0
            ? 0.0
            : box.maxWidth >= 900
            ? 68.0
            : 44.0;
        final width = box.maxWidth - inset - gap;
        final saved = _session.link(_route) != null;
        final names = <String, int>{};
        for (final tab in tabs) {
          names.update(index.title(tab.route), (n) => n + 1, ifAbsent: () => 1);
        }
        final crowded = tabs.length >= 4;
        // Preserve room for three primary destinations before expanding search.
        final fullSearch = width >= (tabs.length >= 3 ? 880 : 700);
        final showSearch =
            fullSearch ||
            (width >= 690 && !crowded) ||
            (width >= 580 && tabs.length < 3);
        IconData icon(AppRoute route) => switch (route.page) {
          AppPage.project => Icons.list,
          AppPage.tab => tabIcons[index.custom[route.id]?['type']] ?? Icons.tab,
          _ => route.page.icon,
        };

        return Material(
          color: c(VectorColor.bg1),
          child: Container(
            height: inset > 0
                ? (4200 / context.appearance.scale).clamp(42.0, 52.5)
                : 46,
            padding: const EdgeInsets.only(left: 7, right: 7),
            decoration: BoxDecoration(
              border: Border(bottom: BorderSide(color: c(VectorColor.stroke1))),
            ),
            child: Row(
              children: [
                if (width >= 700) ...[
                  Padding(
                    padding: const EdgeInsets.only(left: 9, right: 10),
                    child: CustomPaint(
                      size: const Size(21, 19),
                      painter: _VectorMark(c(VectorColor.accent)),
                    ),
                  ),
                  if (width >= 900 &&
                      (tabs.length < 3 || (width > 1350 && tabs.length < 8)))
                    Padding(
                      padding: const EdgeInsets.only(right: 18),
                      child: Text(
                        'VECTOR',
                        style: TextStyle(
                          fontSize: 14,
                          fontWeight: FontWeight.w700,
                          letterSpacing: 2.5,
                          color: c(VectorColor.text1),
                        ),
                      ),
                    ),
                  VerticalDivider(
                    width: 8,
                    indent: 13,
                    endIndent: 13,
                    color: c(VectorColor.stroke2),
                  ),
                ],
                _BarButton(
                  'Свернуть или развернуть панель',
                  Icons.vertical_split,
                  toggleSidebar,
                ),
                if (width >= 470) ...[
                  _BarButton(
                    'Назад',
                    Icons.arrow_back,
                    _canBack ? _back : null,
                  ),
                  _BarButton(
                    'Вперёд',
                    Icons.arrow_forward,
                    _canForward ? _forward : null,
                  ),
                ],
                const SizedBox(width: 7),
                Expanded(
                  child: Row(
                    children: [
                      if (width < 270)
                        Expanded(
                          child: Tooltip(
                            message:
                                'Вкладка · ${index.title(_route, full: true)}',
                            child: TextButton(
                              style: TextButton.styleFrom(
                                minimumSize: Size.zero,
                                padding: EdgeInsets.zero,
                              ),
                              onPressed: () => _manageTabs(index),
                              child: Text(
                                index.title(_route),
                                maxLines: 1,
                                overflow: TextOverflow.ellipsis,
                              ),
                            ),
                          ),
                        )
                      else
                        Flexible(
                          child: FocusTraversalGroup(
                            policy: WidgetOrderTraversalPolicy(),
                            child: LayoutBuilder(
                              builder: (context, box) {
                                final available =
                                    box.maxWidth / tabs.length - 2;
                                // Fit whole tabs between the two paging controls.
                                final paged =
                                    available < (crowded ? 115 : 90) &&
                                    tabs.length > 1;
                                final viewport = (box.maxWidth - 48).clamp(
                                  78.0,
                                  double.infinity,
                                );
                                final visible =
                                    (viewport / (width < 700 ? 108 : 132))
                                        .floor()
                                        .clamp(1, tabs.length);
                                final tabWidth = paged
                                    ? viewport / visible - 2
                                    : available.clamp(76.0, 216.0);
                                return _TabStrip(
                                  stride: paged ? tabWidth + 2 : null,
                                  tabs: tabs,
                                  active: _session.active,
                                  item: (tab, position, node, focusAt) =>
                                      _TabChip(
                                        focusNode: node,
                                        focusAt: focusAt,
                                        key: ObjectKey(tab),
                                        tab: tab,
                                        active: tab == _session.active,
                                        width: tabWidth,
                                        fill: paged,
                                        position: position,
                                        icon: icon(tab.route),
                                        title: tabTitle(
                                          tab.route,
                                          full:
                                              names[index.title(tab.route)]! >
                                              1,
                                        ),
                                        hint: tabTitle(tab.route, full: true),
                                        open: () => activateTab(tab),
                                        close: () => changeTabs(
                                          () => _session.close(tab),
                                        ),
                                        unpin: () =>
                                            changeTabs(() => _session.pin(tab)),
                                        menu: (p) => tabMenu(tab, p),
                                        move: (from, before) => changeTabs(
                                          () =>
                                              _session.move(from, tab, before),
                                        ),
                                      ),
                                );
                              },
                            ),
                          ),
                        ),
                      _BarButton(
                        'Новая рабочая вкладка (Ctrl+T)',
                        Icons.add,
                        () => search(separate: true),
                        key: addTab,
                      ),
                    ],
                  ),
                ),
                if (inset > 0)
                  SizedBox(key: gapEnd, width: gap, height: double.infinity),
                if (width >= 360)
                  TextFieldTapRegion(
                    child: _BarButton(
                      'Записать мысль (Ctrl+Shift+M)',
                      Icons.edit_note_outlined,
                      _captureIdea,
                    ),
                  ),
                if (width >= 380)
                  PopupMenuButton<String>(
                    popUpAnimationStyle: VectorMotion.menu(context),
                    clipBehavior: Clip.antiAlias,
                    tooltip: context.appearance.english
                        ? 'Quick links'
                        : 'Быстрые ссылки',
                    constraints: BoxConstraints.tightFor(
                      width: width < 410 ? width - 36 : 360,
                    ),
                    offset: const Offset(0, 6),
                    position: PopupMenuPosition.under,
                    itemBuilder: (ctx) => [
                      PopupMenuItem(
                        value: 'toggle',
                        child: Row(
                          children: [
                            VectorIcon(
                              saved ? Icons.star : Icons.star_border,
                              color: c(VectorColor.accent),
                              size: 16,
                            ),
                            const SizedBox(width: 9),
                            Expanded(
                              child: Text(
                                saved
                                    ? 'Убрать из быстрых ссылок'
                                    : 'Добавить в быстрые ссылки',
                                style: const TextStyle(fontSize: 13),
                              ),
                            ),
                            const Text(
                              'Ctrl+D',
                              style: TextStyle(fontSize: 11),
                            ),
                          ],
                        ),
                      ),
                      if (_session.links.isNotEmpty) const PopupMenuDivider(),
                      for (final (i, link) in _session.links.indexed)
                        PopupMenuItem(
                          value: '$i',
                          height: 38,
                          child: Row(
                            children: [
                              VectorIcon(icon(link.route), size: 15),
                              const SizedBox(width: 9),
                              Expanded(
                                child: Text(
                                  link.name ??
                                      index.title(link.route, full: true),
                                  maxLines: 2,
                                  overflow: TextOverflow.ellipsis,
                                  style: const TextStyle(fontSize: 13),
                                ),
                              ),
                              const SizedBox(width: 8),
                              if (i < 9)
                                Text(
                                  'Alt+${i + 1}',
                                  style: const TextStyle(fontSize: 11),
                                ),
                              Builder(
                                builder: (ctx) => _BarButton(
                                  'Изменить ссылку',
                                  Icons.more_horiz,
                                  () => Navigator.of(ctx).pop('edit$i'),
                                ),
                              ),
                            ],
                          ),
                        ),
                    ],
                    onSelected: (s) => quickAction(s, index),
                    child: SizedBox(
                      height: 30,
                      child: Row(
                        children: [
                          const SizedBox(width: 7),
                          VectorIcon(
                            saved ? Icons.star : Icons.star_border,
                            size: 15,
                            color: c(
                              saved ? VectorColor.accent : VectorColor.text3,
                            ),
                          ),
                          if (width > 1040 && !crowded)
                            Padding(
                              padding: const EdgeInsets.only(left: 7),
                              child: Text(
                                'Быстрые ссылки',
                                style: TextStyle(
                                  fontSize: 12,
                                  color: c(VectorColor.text3),
                                ),
                              ),
                            ),
                          const SizedBox(width: 8),
                        ],
                      ),
                    ),
                  ),
                if (showSearch)
                  Padding(
                    padding: const EdgeInsets.symmetric(horizontal: 8),
                    child: Tooltip(
                      message: 'Поиск и переход (Ctrl+K)',
                      child: Material(
                        color: c(VectorColor.bg3),
                        borderRadius: BorderRadius.circular(5),
                        child: InkWell(
                          onTap: search,
                          borderRadius: BorderRadius.circular(5),
                          child: Container(
                            height: 30,
                            width: !fullSearch
                                ? 88
                                : width > 1040 && !crowded
                                ? 204
                                : 144,
                            padding: const EdgeInsets.symmetric(horizontal: 10),
                            child: Row(
                              children: [
                                VectorIcon(
                                  Icons.search,
                                  size: 15,
                                  color: c(VectorColor.text3),
                                ),
                                const SizedBox(width: 8),
                                Expanded(
                                  child: Text(
                                    'Поиск',
                                    style: TextStyle(
                                      fontSize: 13,
                                      color: c(VectorColor.text2),
                                    ),
                                    overflow: TextOverflow.ellipsis,
                                  ),
                                ),
                                if (fullSearch &&
                                    MediaQuery.textScalerOf(context)
                                            .scale(11) <=
                                        14)
                                  DecoratedBox(
                                    decoration: BoxDecoration(
                                      borderRadius: BorderRadius.circular(4),
                                      border: Border.all(
                                        color: c(VectorColor.stroke3),
                                      ),
                                    ),
                                    child: Padding(
                                      padding: const EdgeInsets.symmetric(
                                        horizontal: 5,
                                        vertical: 1,
                                      ),
                                      child: Text(
                                        'Ctrl K',
                                        style: TextStyle(
                                          fontSize: 11,
                                          color: c(VectorColor.text2),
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
                  )
                else
                  _BarButton('Поиск и переход (Ctrl+K)', Icons.search, search),
                if (width >= 1100 && tabs.length < 8)
                  TextButton.icon(
                    key: const ValueKey('workspace-tabs'),
                    onPressed: () => _manageTabs(index),
                    icon: const VectorIcon(Icons.layers_outlined, size: 16),
                    label: Text(
                      'Вкладки · ${tabs.length}',
                      style: const TextStyle(fontSize: 12),
                    ),
                  )
                else
                  _BarButton(
                    'Рабочие вкладки',
                    Icons.layers_outlined,
                    () => _manageTabs(index),
                    key: const ValueKey('workspace-tabs'),
                  ),
                if (width >= 360) _scaleControl(),
                if (width >= 530)
                  Theme(
                    data: Theme.of(context).copyWith(
                      iconButtonTheme: IconButtonThemeData(
                        style: IconButton.styleFrom(
                          iconSize: 16,
                          foregroundColor: c(VectorColor.text3),
                          minimumSize: const Size.square(28),
                          padding: EdgeInsets.zero,
                          tapTargetSize: MaterialTapTargetSize.shrinkWrap,
                        ),
                      ),
                    ),
                    child: IconTheme(
                      data: IconThemeData(
                        size: 16,
                        color: c(VectorColor.text3),
                      ),
                      child: VectorUpdateActions(updates: _updates),
                    ),
                  ),
                if (inset > 0) ...[
                  VerticalDivider(
                    width: 12,
                    indent: 11,
                    endIndent: 11,
                    color: c(VectorColor.stroke2),
                  ),
                  SizedBox(width: inset - 7),
                ],
              ],
            ),
          ),
        );
      },
    ),
  );

  Future<void> quickAction(String action, RouteIndex index) async {
    if (action == 'toggle') {
      changeTabs(_session.bookmark);
      return;
    }
    final links = _session.links;
    final i = int.parse(action.replaceFirst('edit', ''));
    if (i >= links.length) return;
    final link = links[i];
    if (!action.startsWith('edit')) {
      visit(link.route, reuse: true);
      return;
    }
    final choice = await showSidebarMenu(
      context,
      Offset(MediaQuery.sizeOf(context).width - 225, 46) *
          (context.appearance.scale / 100),
      {
        'new': 'Открыть в новой вкладке',
        'name': 'Переименовать',
        if (i > 0) 'up': 'Выше в списке',
        if (i + 1 < links.length) 'down': 'Ниже в списке',
        'remove': 'Удалить ссылку',
      },
    );
    if (!mounted || choice == null || links != _session.links) return;
    if (choice == 'new') {
      visit(link.route, separate: true);
      return;
    }
    if (choice == 'name') {
      final result = await textDialog(
        'Название ссылки',
        link.name ?? index.title(link.route, full: true),
      );
      if (!mounted || result == null) return;
      changeTabs(
        () => link.name = result.trim().isEmpty ? null : result.trim(),
      );
    } else {
      changeTabs(() {
        links.remove(link);
        if (choice != 'remove') {
          links.insert(choice == 'up' ? i - 1 : i + 1, link);
        }
      });
    }
  }

  Future<void> tabMenu(WorkingTab tab, Offset where) async {
    final tabs = _session.tabs;
    final result = await showSidebarMenu(context, where, {
      'pin': tab.pinned ? 'Открепить вкладку' : 'Закрепить вкладку',
      if (tabs.indexOf(tab) > 0 &&
          tabs[tabs.indexOf(tab) - 1].pinned == tab.pinned)
        'leftStep': 'Переместить влево',
      if (tabs.indexOf(tab) + 1 < tabs.length &&
          tabs[tabs.indexOf(tab) + 1].pinned == tab.pinned)
        'rightStep': 'Переместить вправо',
      'duplicate': 'Дублировать',
      if (!tab.pinned) 'close': 'Закрыть вкладку',
      if (tabs.any((t) => t != tab && !t.pinned)) 'others': 'Закрыть остальные',
      if (tabs.skip(tabs.indexOf(tab) + 1).any((t) => !t.pinned))
        'right': 'Закрыть справа',
      if (_session.closed.isNotEmpty) 'restore': 'Вернуть закрытую вкладку',
    });
    if (!mounted || !tabs.contains(tab) || result == null) return;
    if (result == 'duplicate') {
      visit(tab.route, separate: true);
      return;
    }
    changeTabs(() {
      switch (result) {
        case 'leftStep':
        case 'rightStep':
          final left = result == 'leftStep';
          final at = tabs.indexOf(tab) + (left ? -1 : 1);
          if (at >= 0 && at < tabs.length) _session.move(tab, tabs[at], left);
        case 'pin':
          _session.pin(tab);
        case 'close':
          _session.close(tab);
        case 'restore':
          reopenTab();
        case 'others':
        case 'right':
          final closing = tabs
              .skip(result == 'right' ? tabs.indexOf(tab) + 1 : 0)
              .where((t) => t != tab)
              .toList();
          for (final t in closing.reversed) {
            _session.close(t);
          }
      }
    });
  }
}

class _VectorMark extends CustomPainter {
  const _VectorMark(this.accent);
  final Color accent;
  @override
  void paint(Canvas canvas, Size size) {
    final paint = Paint()..color = accent;
    canvas.drawPath(
      Path()
        ..moveTo(0, 2)
        ..lineTo(6, 2)
        ..lineTo(10, 10)
        ..lineTo(7, 16)
        ..close(),
      paint,
    );
    canvas.drawPath(
      Path()
        ..moveTo(8, 19)
        ..lineTo(16, 0)
        ..lineTo(21, 0)
        ..lineTo(13, 19)
        ..close(),
      paint,
    );
  }

  @override
  bool shouldRepaint(_VectorMark oldDelegate) => oldDelegate.accent != accent;
}

class _BarButton extends StatelessWidget {
  const _BarButton(this.hint, this.icon, this.action, {super.key});
  final String hint;
  final IconData icon;
  final VoidCallback? action;

  @override
  Widget build(BuildContext context) => IconButton(
    tooltip: hint,
    onPressed: action,
    style: IconButton.styleFrom(
      padding: EdgeInsets.zero,
      minimumSize: const Size.square(29),
      fixedSize: const Size.square(29),
      tapTargetSize: MaterialTapTargetSize.shrinkWrap,
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(5)),
    ),
    icon: VectorIcon(
      icon,
      size: 16,
      color: context.appearance
          .color(VectorColor.text3)
          .withValues(alpha: action == null ? .32 : 1),
    ),
  );
}

class _TabChip extends StatefulWidget {
  const _TabChip({
    super.key,
    required this.tab,
    required this.active,
    required this.width,
    required this.fill,
    required this.position,
    required this.focusNode,
    required this.focusAt,
    required this.icon,
    required this.title,
    required this.hint,
    required this.open,
    required this.close,
    required this.unpin,
    required this.menu,
    required this.move,
  });
  final WorkingTab tab;
  final bool active;
  final int position;
  final FocusNode focusNode;
  final ValueChanged<int> focusAt;
  final double width;
  final bool fill;
  final IconData icon;
  final String title, hint;
  final VoidCallback open, close, unpin;
  final ValueChanged<Offset> menu;
  final void Function(WorkingTab, bool) move;
  @override
  State<_TabChip> createState() => _TabChipState();
}

class _TabChipState extends State<_TabChip> {
  bool hover = false, before = true, focused = false;
  @override
  void initState() {
    super.initState();
    reveal();
  }

  @override
  void didUpdateWidget(_TabChip old) {
    super.didUpdateWidget(old);
    if (!old.active ||
        old.width != widget.width ||
        old.position != widget.position ||
        old.title != widget.title) {
      reveal();
    }
  }

  void reveal() {
    if (!widget.active) return;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted || !widget.active) return;
      _revealTab(context);
    });
  }

  void _menu() {
    final box = context.findRenderObject() as RenderBox;
    widget.menu(box.localToGlobal(Offset(0, box.size.height)));
  }

  @override
  Widget build(BuildContext context) {
    final c = context.appearance.chrome;
    final tab = widget.tab;
    final show = widget.active || hover || focused;
    final tile = MouseRegion(
      onEnter: (_) => setState(() => hover = true),
      onExit: (_) => setState(() => hover = false),
      child: Listener(
        onPointerDown: (e) {
          if (e.buttons == kMiddleMouseButton) widget.close();
        },
        child: GestureDetector(
          onSecondaryTapDown: (e) => widget.menu(e.globalPosition),
          child: Material(
            animationDuration: context.feedbackDuration,
            color: widget.active
                ? context.surfaceTint(c(VectorColor.accent), amount: .18)
                : Colors.transparent,
            borderRadius: VectorTab.round,
            clipBehavior: Clip.antiAlias,
            child: Semantics(
              selected: widget.active,
              button: true,
              child: InkWell(
                borderRadius: VectorTab.round,
                splashFactory: NoSplash.splashFactory,
                hoverColor: c(VectorColor.text1).withValues(alpha: .055),
                focusNode: widget.focusNode,
                onFocusChange: (value) {
                  if (!mounted) return;
                  setState(() => focused = value);
                  if (value) {
                    WidgetsBinding.instance.addPostFrameCallback((_) {
                      if (mounted && focused) _revealTab(context);
                    });
                  }
                },
                onTap: () {
                  final keyboard = widget.focusNode.hasPrimaryFocus;
                  widget.open();
                  if (keyboard) widget.focusNode.requestFocus();
                },
                child: Container(
                  height: 32,
                  constraints: BoxConstraints(
                    minWidth: widget.fill ? widget.width : 76,
                    maxWidth: widget.width,
                  ),
                  foregroundDecoration: BoxDecoration(
                    borderRadius: focused ? VectorTab.round : null,
                    border: focused
                        ? Border.all(color: c(VectorColor.accent), width: 1.5)
                        : widget.active
                        ? Border(
                            bottom: BorderSide(
                              color: c(VectorColor.accent),
                              width: 2,
                            ),
                          )
                        : null,
                  ),
                  padding: const EdgeInsets.only(left: 8, right: 3),
                  child: Stack(
                    alignment: Alignment.centerLeft,
                    children: [
                      Padding(
                        padding: const EdgeInsets.only(right: 23),
                        child: Row(
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            VectorIcon(
                              widget.icon,
                              size: 14,
                              color: c(
                                widget.active
                                    ? VectorColor.accent
                                    : VectorColor.text3,
                              ),
                            ),
                            const SizedBox(width: 6),
                            Flexible(
                              child: Tooltip(
                                message: 'Вкладка · ${widget.hint}',
                                child: Text.rich(
                                  TextSpan(text: widget.title),
                                  maxLines: 1,
                                  overflow: TextOverflow.ellipsis,
                                  style: TextStyle(
                                    fontSize: 13,
                                    fontWeight: widget.active
                                        ? FontWeight.w600
                                        : FontWeight.w500,
                                    color: c(
                                      show
                                          ? VectorColor.text1
                                          : VectorColor.text3,
                                    ),
                                  ),
                                ),
                              ),
                            ),
                          ],
                        ),
                      ),
                      Positioned(
                        right: 0,
                        child: SizedBox.square(
                          dimension: 22,
                          child: tab.pinned || show
                              ? Tooltip(
                                  message: tab.pinned
                                      ? 'Открепить вкладку'
                                      : 'Закрыть вкладку',
                                  child: InkWell(
                                    hoverColor: Colors.transparent,
                                    onTap: tab.pinned
                                        ? widget.unpin
                                        : widget.close,
                                    borderRadius: BorderRadius.circular(4),
                                    child: Center(
                                      child: VectorIcon(
                                        tab.pinned
                                            ? Icons.push_pin_outlined
                                            : Icons.close,
                                        size: 13,
                                        color: c(
                                          tab.pinned
                                              ? VectorColor.accent
                                              : VectorColor.text3,
                                        ),
                                      ),
                                    ),
                                  ),
                                )
                              : null,
                        ),
                      ),
                    ],
                  ),
                ),
              ),
            ),
          ),
        ),
      ),
    );
    return ExcludeFocusTraversal(
      excluding: !widget.active && !focused,
      child: Padding(
        padding: const EdgeInsets.only(right: 2),
        child: CallbackShortcuts(
          bindings: {
            const SingleActivator(LogicalKeyboardKey.home): () =>
                widget.focusAt(0),
            const SingleActivator(LogicalKeyboardKey.end): () =>
                widget.focusAt(-1),
            const SingleActivator(LogicalKeyboardKey.arrowLeft): () =>
                widget.focusAt(widget.position - 1),
            const SingleActivator(LogicalKeyboardKey.arrowRight): () =>
                widget.focusAt(widget.position + 1),
            const SingleActivator(LogicalKeyboardKey.contextMenu): _menu,
            const SingleActivator(LogicalKeyboardKey.f10, shift: true): _menu,
          },
          child: DragTarget<WorkingTab>(
            onWillAcceptWithDetails: (d) =>
                d.data != tab && d.data.pinned == tab.pinned,
            onMove: (d) {
              final box = context.findRenderObject() as RenderBox;
              final left = box.globalToLocal(d.offset).dx < box.size.width / 2;
              if (before != left) setState(() => before = left);
            },
            onAcceptWithDetails: (d) => widget.move(d.data, before),
            builder: (_, candidate, _) => DecoratedBox(
              position: DecorationPosition.foreground,
              decoration: BoxDecoration(
                border: candidate.isEmpty
                    ? null
                    : Border(
                        left: before
                            ? BorderSide(color: c(VectorColor.accent), width: 2)
                            : BorderSide.none,
                        right: !before
                            ? BorderSide(color: c(VectorColor.accent), width: 2)
                            : BorderSide.none,
                      ),
              ),
              child: Draggable<WorkingTab>(
                data: tab,
                dragAnchorStrategy: pointerDragAnchorStrategy,
                childWhenDragging: Opacity(opacity: .4, child: tile),
                feedback: Material(
                  color: c(VectorColor.bg3),
                  borderRadius: BorderRadius.circular(6),
                  child: Padding(
                    padding: const EdgeInsets.all(8),
                    child: Text(widget.title),
                  ),
                ),
                child: tile,
              ),
            ),
          ),
        ),
      ),
    );
  }
}
