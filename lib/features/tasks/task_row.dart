part of 'mine_page.dart';

extension _TaskRow on MinePageState {
  Widget groupHeader(String id, double availableWidth) {
    final by = state.grouping;
    final collapsed = state.folded.contains((by, id));
    final label = switch (by) {
      TaskGrouping.date =>
        id == TaskWindow.week.title
            ? 'Ближайшие 7 дней'
            : id == TaskWindow.done.title
            ? 'Завершённые'
            : id,
      TaskGrouping.person =>
        view.members[id] ?? (id.isEmpty ? 'Без исполнителя' : id),
      TaskGrouping.source => view.sources[id] ?? id,
    };
    final tone = by != TaskGrouping.date
        ? VectorColor.text1
        : id == TaskWindow.late.title
        ? VectorColor.danger
        : id == TaskWindow.today.title
        ? VectorColor.accent
        : VectorColor.text1;
    final tinted = context.appearance.tintedGroups;
    final header = Row(
      children: [
        Semantics(
          expanded: !collapsed,
          label: label,
          child: IconButton(
            tooltip: 'Свернуть или развернуть',
            onPressed: () => fold(id),
            icon: VectorIcon(
              collapsed ? Icons.chevron_right : Icons.expand_more,
              size: 16,
              color: _c(tone),
            ),
          ),
        ),
        ConstrainedBox(
          constraints: BoxConstraints(
            maxWidth: (availableWidth - 135).clamp(0.0, availableWidth * .6),
          ),
          child: InkWell(
            onTap: () =>
                by == TaskGrouping.source ? widget.openSource(id) : fold(id),
            child: Padding(
              padding: const EdgeInsets.symmetric(vertical: 6),
              child: Text(
                label,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: TextStyle(
                  fontSize: 16,
                  fontWeight: FontWeight.w600,
                  color: _c(tone),
                ),
              ),
            ),
          ),
        ),
        const SizedBox(width: 10),
        Text('${view.groups[id]!.length}', style: _muted),
        const SizedBox(width: 14),
        if (!tinted) Expanded(child: Divider(color: _c(VectorColor.stroke2))),
      ],
    );
    return tinted
        ? Material(
            key: ValueKey('tinted-group-$id'),
            color: _c(switch (tone) {
              VectorColor.danger => VectorColor.dangerSoft,
              VectorColor.accent => VectorColor.accentSoft,
              _ => VectorColor.bg3,
            }),
            borderRadius: BorderRadius.circular(5),
            child: header,
          )
        : header;
  }

  Widget row(
    JsonObject task,
    double width,
    double scale,
    TaskAppearance appearance,
  ) {
    final link = task['projectId'] ?? task['list'];
    final project = view.projects[link];
    final done = task['status'] == 'done';
    final selected = widget.selected == task['id'];
    final title = task['title']?.toString() ?? '';
    final due = task['due'] as String? ?? '';
    final compact = width < 965;
    final tiny = width < 610;
    final late = !done && due.isNotEmpty && due.compareTo(today) < 0;
    final now = !done && due == today;
    final name = view.sources[link] ?? '';
    final color = project?['color']?.toString().replaceFirst('#', '');
    final meta = state.grouping == TaskGrouping.source ? '' : name;
    final source = InkWell(
      onTap: () => widget.openSource(link),
      child: Row(
        children: [
          if (color != null) ...[
            Container(
              width: 7,
              height: 7,
              decoration: BoxDecoration(
                color: Color(int.tryParse('ff$color', radix: 16) ?? 0xfff2a66c),
                shape: BoxShape.circle,
              ),
            ),
            const SizedBox(width: 7),
          ],
          Expanded(
            child: Text(
              meta,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: _muted,
            ),
          ),
        ],
      ),
    );
    final text = Text(
      title,
      maxLines: tiny || context.appearance.compact ? 1 : 2,
      overflow: TextOverflow.ellipsis,
      style: TextStyle(
        fontSize: 14.5,
        height: 1.26,
        color: _c(done ? VectorColor.text3 : VectorColor.text1),
        decoration: done ? TextDecoration.lineThrough : null,
      ),
    );
    final heading = Tooltip(
      // Let the surface own long press. Desktop hover still shows the title.
      triggerMode: TooltipTriggerMode.manual,
      message: title,
      waitDuration: const Duration(milliseconds: 600),
      child: text,
    );
    final tiles = _tiles;
    final edge = _c(
      selected || now
          ? VectorColor.accent
          : late
          ? VectorColor.danger
          : VectorColor.stroke3,
    );
    final divider = appearance.divider(tiles, appearance: context.appearance);
    final radius = BorderRadius.circular(5);
    final content = TaskSurface(
      key: ObjectKey(task),
      host: context,
      task: task,
      store: widget.store,
      busy: writing,
      open: () => widget.openTask(task),
      deleted: () => widget.onDeleted?.call(task),
      commit: (apply, rollback) async {
        if (!mounted || writing) return false;
        apply();
        return _saveRow(rollback);
      },
      child: Padding(
        padding: tiles
            ? const EdgeInsets.symmetric(vertical: 2)
            : EdgeInsets.zero,
        child: Ink(
          decoration: BoxDecoration(
            color: selected
                ? _c(VectorColor.accentSoft)
                : tiles
                ? _c(VectorColor.cardBg)
                : null,
            borderRadius: tiles ? radius : null,
            border: tiles
                ? Border(left: BorderSide(width: 2, color: edge))
                : Border(
                    left: BorderSide(
                      width: 2,
                      color: selected
                          ? _c(VectorColor.accent)
                          : Colors.transparent,
                    ),
                    bottom: divider,
                  ),
          ),
          child: InkWell(
            onTap: () => widget.openTask(task),
            hoverColor: _c(VectorColor.hover),
            focusColor: _c(VectorColor.active),
            borderRadius: tiles ? radius : null,
            child: Row(
              children: [
                SubtaskHandle(width: tiny ? 17 : 24),
                _TaskActions(key: ObjectKey(task), page: this, task: task),
                Expanded(
                  child: tiny && meta.isNotEmpty
                      ? Column(
                          mainAxisAlignment: MainAxisAlignment.center,
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [heading, source],
                        )
                      : heading,
                ),
                if (!tiny && meta.isNotEmpty) ...[
                  const SizedBox(width: 12),
                  SizedBox(width: compact ? 135 : 185, child: source),
                ],
                if (!compact) const SubtaskHandle(count: true),
                InlineTaskFields(
                  dueWidth: appearance.detailed
                      ? (tiny ? 130.0 : 152.0) * scale.clamp(1.0, 1.6)
                      : tiny
                      ? 94
                      : compact
                      ? 104
                      : 116,
                  dueLabel: TaskDueLabel(
                    due: due,
                    today: today,
                    tomorrow: tomorrow,
                    done: done,
                    tiles: tiles,
                    compact: compact,
                    tiny: tiny,
                    detailed: appearance.detailed,
                    interactive: true,
                  ),
                  store: widget.store,
                  task: task,
                  busy: writing,
                  showStatus: false,
                  label: !tiny,
                  ownerLabel: !compact && state.grouping != TaskGrouping.person,
                  commit: (apply, undo) async {
                    if (writing) return false;
                    final before = TaskActionTarget(
                      widget.store.document.data,
                      task,
                    );
                    apply();
                    return _saveRow(undo, reassigned: before);
                  },
                ),
              ],
            ),
          ),
        ),
      ),
    );
    if (!tiles || appearance.lines != true) return content;
    return DecoratedBox(
      decoration: BoxDecoration(border: Border(bottom: divider)),
      child: content,
    );
  }
}
