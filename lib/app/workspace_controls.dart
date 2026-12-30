part of 'shell_page.dart';

/// Both entry points write the same local preference as InterfaceSettings.
/// Never persist the temporary contrast override supplied by Windows.
extension _WorkspaceControls on _MyHomePageState {
  void _captureIdea() {
    final project = projectOf(_route);
    final folder = _page == AppPage.note ? activeNote?.note['folderId'] : null;
    if (!visit(overview, separate: true, reuse: true)) return;
    if (project != null) {
      _live.ideaDraft.sourceProject = project;
      _live.ideaDraft.sourceFolder = folder is String ? folder : null;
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
    final n = await showDialog<int>(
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

  Future<void> _manageTabs(RouteIndex index) async {
    final session = _session;
    final list = session.tabs;
    final result = await showDialog<VoidCallback>(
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
          Widget row(int i) {
            final tab = list[i];
            final title = index.title(tab.route, full: true);
            final active = tab == session.active;
            final left = i > 0 && list[i - 1].pinned == tab.pinned;
            final right =
                i + 1 < list.length && list[i + 1].pinned == tab.pinned;
            return Material(
              key: ObjectKey(tab),
              color: active ? c(VectorColor.accentSoft) : Colors.transparent,
              borderRadius: BorderRadius.circular(7),
              child: Row(
                children: [
                  Expanded(
                    child: Semantics(
                      selected: active,
                      button: true,
                      child: InkWell(
                        onTap: () => finish(() => activateTab(tab)),
                        child: Padding(
                          padding: const EdgeInsets.symmetric(
                            horizontal: 8,
                            vertical: 10,
                          ),
                          child: Row(
                            children: [
                              Icon(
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
                                  message: title,
                                  child: Text(
                                    title,
                                    maxLines: 1,
                                    overflow: TextOverflow.ellipsis,
                                    style: const TextStyle(fontSize: 14),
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
                    tab.pinned ? null : () => apply(() => session.close(tab)),
                  ),
                ],
              ),
            );
          }

          return Dialog(
            insetPadding: const EdgeInsets.all(14),
            child: ConstrainedBox(
              constraints: const BoxConstraints(maxWidth: 630, maxHeight: 580),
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
                        _BarButton(
                          'Закрыть окно вкладок',
                          Icons.close,
                          () => Navigator.pop(ctx),
                        ),
                      ],
                    ),
                    const SizedBox(height: 8),
                    Flexible(
                      child: ListView(
                        shrinkWrap: true,
                        children: [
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
                                  icon: Icon(page.icon, size: 14),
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
                          Text(
                            'Открыто · ${list.length}',
                            style: TextStyle(
                              fontSize: 13,
                              color: c(VectorColor.text3),
                            ),
                          ),
                          const SizedBox(height: 4),
                          for (var i = 0; i < list.length; i++) row(i),
                        ],
                      ),
                    ),
                    const Divider(height: 18),
                    Wrap(
                      spacing: 8,
                      runSpacing: 4,
                      children: [
                        TextButton.icon(
                          icon: const Icon(Icons.add, size: 16),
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
