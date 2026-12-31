part of 'task_list_page.dart';

/// Assignees span all open household tasks. Groups reflect the selected
/// person, period and grouping. Narrow windows use the same commands in a sheet.
extension _HomePanel on TaskListPageState {
  void _toggleHomePanel(bool dockable) {
    if (dockable && widget.list != 'home') {
      context.changeLook(
        (look) => look.copyWith(personalHidden: !look.personalHidden),
      );
      return;
    }
    if (dockable) {
      _changeView(() => _view.panelHidden = !_view.panelHidden, reset: false);
      return;
    }
    showVectorDialog<void>(
      context: context,
      builder: (ctx) => Dialog(
        alignment: Alignment.centerLeft,
        insetPadding: const EdgeInsets.only(
          left: 12,
          top: 12,
          bottom: 12,
          right: 32,
        ),
        child: SizedBox(
          width: 270,
          child: _homePanel(() => Navigator.pop(ctx), floating: true),
        ),
      ),
    );
  }

  Widget _homePanel(VoidCallback close, {bool floating = false}) {
    final c = context.appearance.color;
    void choose(VoidCallback update) {
      if (floating) close();
      if (mounted && !_busy) _changeView(update);
    }

    final home = widget.list == 'home';
    final members = widget.store.document.data['members'] as List;
    Widget row(
      String id,
      String label,
      int? count,
      IconData icon,
      bool selected,
      VoidCallback action,
    ) {
      return Semantics(
        selected: selected,
        button: true,
        child: Material(
          borderRadius: BorderRadius.circular(7),
          animationDuration: Duration.zero,
          color:
              selected && id != 'person-all' && id != 'group-all' && id != 'all'
              ? c(VectorColor.accentSoft)
              : Colors.transparent,
          child: InkWell(
            key: ValueKey('home-$id'),
            borderRadius: BorderRadius.circular(7),
            onTap: _busy ? null : () => choose(action),
            child: Padding(
              padding: EdgeInsets.symmetric(
                horizontal: 8,
                vertical: context.appearance.compact ? 6 : 9,
              ),
              child: Row(
                children: [
                  VectorIcon(
                    icon,
                    size: 16,
                    color: c(selected ? VectorColor.accent : VectorColor.text3),
                  ),
                  const SizedBox(width: 8),
                  Expanded(
                    child: Tooltip(
                      message: label,
                      child: Text(
                        label,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: TextStyle(
                          fontSize: 13,
                          fontWeight: selected
                              ? FontWeight.w600
                              : FontWeight.normal,
                          color: c(
                            selected ? VectorColor.text1 : VectorColor.text2,
                          ),
                        ),
                      ),
                    ),
                  ),
                  if (count != null)
                    Padding(
                      padding: const EdgeInsets.only(left: 6),
                      child: Text(
                        '$count',
                        style: TextStyle(
                          color: c(VectorColor.text3),
                          fontSize: 12,
                        ),
                      ),
                    ),
                ],
              ),
            ),
          ),
        ),
      );
    }

    Widget heading(String label) => Padding(
      padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 9),
      child: Text(
        label,
        style: TextStyle(
          fontSize: 12,
          fontWeight: FontWeight.w600,
          color: c(VectorColor.text3),
        ),
      ),
    );
    return Container(
      key: ValueKey(home ? 'home-panel' : 'personal-panel'),
      decoration: BoxDecoration(
        color: c(VectorColor.bg1),
        border: Border(right: BorderSide(color: c(VectorColor.stroke1))),
      ),
      padding: const EdgeInsets.all(8),
      child: ListView(
        primary: false,
        children: [
          Row(
            children: [
              Expanded(
                child: Text(
                  home ? 'Люди' : 'Списки',
                  style: const TextStyle(
                    fontWeight: FontWeight.w600,
                    fontSize: 16,
                  ),
                ),
              ),
              if (home && !floating) _memberPicker(iconOnly: true),
              if (home && !floating)
                PopupMenuButton<double>(
                  popUpAnimationStyle: VectorMotion.menu(context),
                  clipBehavior: Clip.antiAlias,
                  tooltip: 'Ширина панели «Дома»',
                  padding: EdgeInsets.zero,
                  constraints: const BoxConstraints(maxWidth: 200),
                  onSelected: (width) =>
                      _changeView(() => _view.panelWidth = width, reset: false),
                  itemBuilder: (_) => [
                    for (final width in [176.0, 212.0, 268.0, 310.0])
                      CheckedPopupMenuItem(
                        value: width,
                        checked: _view.panelWidth == width,
                        child: Text('${width.toInt()} пкс'),
                      ),
                  ],
                  child: const SizedBox.square(
                    dimension: 28,
                    child: VectorIcon(Icons.more_horiz, size: 17),
                  ),
                ),
              IconButton(
                tooltip: home ? 'Скрыть панель «Дома»' : 'Скрыть списки',
                icon: const VectorIcon(Icons.chevron_left, size: 18),
                onPressed: close,
                constraints: const BoxConstraints.tightFor(
                  width: 28,
                  height: 28,
                ),
                padding: EdgeInsets.zero,
              ),
            ],
          ),
          if (!home) ...[
            const Divider(height: 18),
            row(
              'all',
              'Все задачи',
              _daily.openCount,
              Icons.list,
              _group == null,
              () => _group = null,
            ),
          ],
          if (home) ...[
            row(
              'person-all',
              'Все · открыто',
              _daily.openCount,
              Icons.people_outline,
              _memberFilter == null,
              () => _view.member = null,
            ),
            for (final member in members.whereType<JsonObject>())
              if (member['id'] case final String id
                  when floating ||
                      _daily.openByPerson.containsKey(id) ||
                      id == _memberFilter ||
                      id == 'me')
                row(
                  'person-$id',
                  member['name']?.toString() ?? id,
                  _daily.openByPerson[id] ?? 0,
                  Icons.person_outline,
                  _memberFilter == id,
                  () => _view.member = _memberFilter == id ? null : id,
                ),
          ],
          if (_daily.groups.isNotEmpty) ...[
            const Divider(height: 22),
            heading(_byPriority ? 'Важность' : 'Группы дел'),
            if (home)
              row(
                'group-all',
                'Все группы',
                null,
                Icons.view_headline_rounded,
                _group == null,
                () => _group = null,
              ),
            for (final entry in _daily.groups.entries)
              row(
                'group-${entry.key.name}',
                entry.key.label,
                entry.key == DailyGroup.today
                    ? entry.value.where((t) => t['status'] != 'done').length
                    : entry.value.length,
                entry.key == DailyGroup.archive
                    ? Icons.check_circle_outline
                    : Icons.chevron_right,
                _group == entry.key,
                () {
                  _group = _group == entry.key ? null : entry.key;
                  _view.folded.remove((_view.filter, entry.key));
                },
              ),
          ],
        ],
      ),
    );
  }

  Widget _panelDivider(double limit) => MouseRegion(
    cursor: SystemMouseCursors.resizeColumn,
    child: GestureDetector(
      key: const ValueKey('home-resize'),
      behavior: HitTestBehavior.opaque,
      onHorizontalDragUpdate: (d) => _draftChanged(() {
        final width = _view.panelWidth.clamp(176.0, limit);
        _view.panelWidth = (width + d.delta.dx).clamp(176.0, limit);
      }),
      onHorizontalDragEnd: (_) => widget.onViewChange?.call(),
      onHorizontalDragCancel: () => widget.onViewChange?.call(),
      onDoubleTap: () =>
          _changeView(() => _view.panelWidth = 212, reset: false),
      child: SizedBox(
        width: 18,
        child: Center(
          child: Container(
            width: 3,
            height: 54,
            decoration: BoxDecoration(
              borderRadius: BorderRadius.circular(4),
              color: context.appearance.color(VectorColor.stroke3),
            ),
          ),
        ),
      ),
    ),
  );
}
