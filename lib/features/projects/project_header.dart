part of 'project_workspace.dart';

String _shortDate(String raw) =>
    shortCalendarDate(raw, taskDay(DateTime.now()));

extension _ProjectHeader on _WorkspaceState {
  Widget header(List<JsonObject> tree) {
    JsonObject? nearest;
    var done = 0;
    for (final task in tree) {
      if (task['status'] == 'done') {
        done++;
        continue;
      }
      final due = task['due'];
      if (due is String &&
          due.isNotEmpty &&
          (nearest == null || due.compareTo(nearest['due']) < 0)) {
        nearest = task;
      }
    }
    final dueTask = nearest;
    final today = taskDay(DateTime.now());
    final due = dueTask?['due'] as String?;
    final late = due != null && due.compareTo(today) < 0;
    final dueInk = color(
      late
          ? VectorColor.danger
          : due == today
          ? VectorColor.accent
          : VectorColor.text2,
    );
    final when = due == null
        ? ''
        : due == today
        ? context.ui('Сегодня')
        : due == taskDay(DateTime.now(), offset: 1)
        ? context.ui('Завтра')
        : shortCalendarDate(due, today);
    final lab = widget.lab != null;
    return LayoutBuilder(
      builder: (_, box) {
        final compact = box.maxWidth < 630;
        final deadline = late && box.maxWidth > 860
            ? '${context.appearance.english ? "Overdue" : "Просрочено"} · $when'
            : when;
        final titleBar = Row(
          children: [
            Expanded(
              child: Row(
                children: [
                  PopupMenuButton<String>(
                    tooltip: 'Цвет проекта',
                    onSelected: (v) => patch(p, {'color': v}),
                    itemBuilder: (_) => [
                      for (final hex in projectColors)
                        PopupMenuItem(
                          value: hex,
                          child: VectorIcon(Icons.circle, color: tint(hex)),
                        ),
                    ],
                    child: Container(
                      padding: EdgeInsets.all(compact ? 5 : 8),
                      decoration: BoxDecoration(
                        color: context.surfaceTint(
                          tint(p['color']),
                          amount: .15,
                        ),
                        borderRadius: BorderRadius.circular(9),
                      ),
                      child: VectorIcon(
                        Icons.layers_outlined,
                        size: compact ? 16 : 20,
                        color: tint(p['color']),
                      ),
                    ),
                  ),
                  const SizedBox(width: 8),
                  Flexible(
                    child: InkWell(
                      onTap: () => rename(p, 'Название проекта'),
                      child: Text(
                        p['title'],
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: TextStyle(
                          fontSize: compact ? 19 : 25,
                          letterSpacing: -.4,
                          fontWeight: FontWeight.w700,
                        ),
                      ),
                    ),
                  ),
                ],
              ),
            ),
            if (tree.isNotEmpty)
              Tooltip(
                message:
                    'Выполнено $done из ${tree.length} задач · Открыть доску',
                child: InkWell(
                  onTap: () => navigate(ProjectView.board),
                  child: Padding(
                    padding: const EdgeInsets.symmetric(
                      vertical: 6,
                      horizontal: 8,
                    ),
                    child: Row(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        if (!compact) ...[
                          SizedBox(
                            width: 78,
                            child: LinearProgressIndicator(
                              value: done / tree.length,
                              minHeight: 6,
                              borderRadius: BorderRadius.circular(4),
                              backgroundColor: color(VectorColor.stroke2),
                              color: done == tree.length
                                  ? color(VectorColor.success)
                                  : tint(p['color']),
                            ),
                          ),
                          const SizedBox(width: 9),
                        ],
                        Text(
                          compact
                              ? '$done/${tree.length}'
                              : 'Выполнено  $done из ${tree.length}',
                          style: TextStyle(
                            fontSize: 12,
                            color: color(VectorColor.text2),
                          ),
                        ),
                      ],
                    ),
                  ),
                ),
              ),
            if (dueTask != null)
              Tooltip(
                message:
                    'Ближайший срок · ${dueTask['due']} · ${dueTask['title']}',
                child: InkWell(
                  onTap: () => widget.open(dueTask),
                  child: Padding(
                    padding: const EdgeInsets.all(6),
                    child: Row(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        VectorIcon(
                          late ? Icons.schedule : Icons.calendar_today_outlined,
                          size: 15,
                          color: dueInk,
                        ),
                        if (!compact)
                          Text(
                            '  $deadline',
                            style: TextStyle(
                              fontSize: 12.5,
                              fontWeight: late
                                  ? FontWeight.w600
                                  : FontWeight.w500,
                              color: dueInk,
                            ),
                          ),
                      ],
                    ),
                  ),
                ),
              ),
            if (members.length > 1 &&
                !compact &&
                (!lab || box.maxWidth >= 820)) ...[
              const SizedBox(width: 12),
              participantAvatars(),
            ],
            memberMenu(),
            Builder(
              builder: (ctx) => IconButton(
                tooltip: 'Свойства проекта',
                padding: EdgeInsets.zero,
                constraints: const BoxConstraints.tightFor(
                  width: 30,
                  height: 30,
                ),
                icon: const VectorIcon(Icons.more_horiz, size: 17),
                onPressed: () => widget.menu(
                  p,
                  (ctx.findRenderObject() as RenderBox).localToGlobal(
                    const Offset(0, 30),
                  ),
                ),
              ),
            ),
          ],
        );
        final tabs = Wrap(
          alignment: WrapAlignment.spaceBetween,
          crossAxisAlignment: WrapCrossAlignment.center,
          children: [
            Wrap(
              children: [
                for (final (title, active, action)
                    in <(String, bool, VoidCallback)>[
                      (
                        'Задачи',
                        widget.lab == null && view != ProjectView.chat,
                        () => navigate(ProjectView.list),
                      ),
                      ('Лаборатория', widget.lab != null, widget.openLab),
                      (
                        'Чат',
                        view == ProjectView.chat,
                        () => navigate(ProjectView.chat),
                      ),
                    ])
                  InkWell(
                    onTap: action,
                    child: AnimatedContainer(
                      duration: MediaQuery.disableAnimationsOf(context)
                          ? Duration.zero
                          : const Duration(milliseconds: 75),
                      curve: Curves.easeOutCubic,
                      padding: EdgeInsets.symmetric(
                        horizontal: compact ? 6 : 11,
                        vertical: 8,
                      ),
                      decoration: BoxDecoration(
                        color: active && context.appearance.compactTabs
                            ? color(VectorColor.accentSoft)
                            : Colors.transparent,
                        borderRadius: const BorderRadius.vertical(
                          top: Radius.circular(8),
                        ),
                        border: Border(
                          bottom: BorderSide(
                            width: 2,
                            color: active
                                ? color(VectorColor.accent)
                                : Colors.transparent,
                          ),
                        ),
                      ),
                      child: Row(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          if (!compact)
                            VectorIcon(
                              title == 'Задачи'
                                  ? Icons.list
                                  : title == 'Чат'
                                  ? Icons.chat_bubble_outline
                                  : Icons.description_outlined,
                              size: 16,
                              color: color(
                                active ? VectorColor.accent : VectorColor.text3,
                              ),
                            ),
                          if (!compact) const SizedBox(width: 6),
                          Text(
                            context.ui(title),
                            style: TextStyle(
                              fontSize: 13,
                              fontWeight: active
                                  ? FontWeight.w600
                                  : FontWeight.w500,
                              color: color(
                                active ? VectorColor.accent : VectorColor.text2,
                              ),
                            ),
                          ),
                        ],
                      ),
                    ),
                  ),
              ],
            ),
            if (!lab && view != ProjectView.chat && view != ProjectView.list)
              modes(labels: box.maxWidth >= 780),
          ],
        );
        return Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            titleBar,
            if (!lab && (view != ProjectView.chat || box.maxWidth > 500))
              _brief(box.maxWidth),
            const SizedBox(height: 6),
            tabs,
            Divider(height: 1, thickness: 1, color: color(VectorColor.stroke2)),
            if (!lab && view != ProjectView.list) const SizedBox(height: 8),
          ],
        );
      },
    );
  }

  Widget _brief(double width) {
    final data = widget.store.document.data;
    final desc = data['settings']['showDesc'] == false
        ? ''
        : (p['desc'] ?? '').toString().trim();
    Widget line(String value) => Tooltip(
      message: value,
      child: Text(
        value,
        maxLines: 1,
        overflow: TextOverflow.ellipsis,
        style: TextStyle(color: color(VectorColor.text2), fontSize: 13),
      ),
    );
    Widget description() => desc.isEmpty ? const SizedBox.shrink() : line(desc);
    final raw = data['planning'];
    if (view != ProjectView.list || raw is! List || widget.openPlan == null) {
      return description();
    }
    final nodes = <String, JsonObject?>{};
    for (final node in raw.whereType<JsonObject>()) {
      final id = node['id'];
      if (id is String && id.isNotEmpty) {
        nodes[id] = nodes.containsKey(id) ? null : node;
      }
    }
    final branches = nodes.values
        .whereType<JsonObject>()
        .where((n) => isPlanningProjectBranch(n) && n['projectId'] == p['id'])
        .toList();
    if (branches.isEmpty) return description();
    if (branches.length > 1) {
      return Align(
        alignment: Alignment.centerLeft,
        child: PopupMenuButton<String>(
          tooltip: 'Открыть в плане',
          onSelected: widget.openPlan,
          itemBuilder: (_) => [
            for (final branch in branches)
              PopupMenuItem(
                value: branch['id'] as String,
                child: Text(
                  '${nodes[branch['parent']]?['title'] ?? 'План'} · ${branch['title']}',
                ),
              ),
          ],
          child: Text(
            'В плане · ${branches.length}  ▾',
            style: TextStyle(color: color(VectorColor.accent)),
          ),
        ),
      );
    }
    final branch = branches.single;
    final goal = nodes[branch['parent']];
    final purpose = (branch['purpose'] ?? '').toString().trim();
    final criterion = (branch['result'] ?? '').toString().trim();
    final actual = (branch['actualResult'] ?? '').toString().trim();
    final why = Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        if (goal != null)
          InkWell(
            key: const ValueKey('project-goal'),
            onTap: () => widget.openPlan!(goal['id']),
            child: Padding(
              padding: const EdgeInsets.symmetric(vertical: 3),
              child: Row(
                children: [
                  VectorIcon(
                    Icons.track_changes,
                    size: 15,
                    color: color(VectorColor.accent),
                  ),
                  const SizedBox(width: 6),
                  Flexible(
                    child: Text(
                      goal['title'] ?? 'Цель',
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: TextStyle(
                        fontSize: 13,
                        fontWeight: FontWeight.w600,
                        color: color(VectorColor.accent),
                      ),
                    ),
                  ),
                  VectorIcon(
                    Icons.north_east,
                    size: 13,
                    color: color(VectorColor.accent),
                  ),
                ],
              ),
            ),
          ),
        if (purpose.isNotEmpty || desc.isNotEmpty)
          Tooltip(
            message: [
              purpose,
              desc,
            ].where((s) => s.isNotEmpty).toSet().join('\n'),
            child: Text(
              purpose.isEmpty ? desc : purpose,
              maxLines: width < 500 ? 1 : 2,
              overflow: TextOverflow.ellipsis,
              style: TextStyle(fontSize: 13, color: color(VectorColor.text2)),
            ),
          ),
      ],
    );
    Widget result(String label, String value) => Row(
      children: [
        SizedBox(
          width: 76,
          child: Text(
            label,
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: TextStyle(fontSize: 12, color: color(VectorColor.text3)),
          ),
        ),
        Expanded(child: line(value.isEmpty ? 'Не указан' : value)),
      ],
    );
    final results = InkWell(
      key: const ValueKey('project-results'),
      onTap: () => widget.openPlan!(branch['id']),
      child: Row(
        children: [
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                result('Критерий', criterion),
                const SizedBox(height: 3),
                result('Факт', actual),
              ],
            ),
          ),
          VectorIcon(
            Icons.chevron_right,
            size: 16,
            color: color(VectorColor.text3),
          ),
        ],
      ),
    );
    return Padding(
      padding: const EdgeInsets.only(top: 4),
      child: width >= 680
          ? Row(
              children: [
                Expanded(flex: 4, child: why),
                Container(
                  width: 1,
                  height: 36,
                  color: color(VectorColor.stroke2),
                  margin: const EdgeInsets.symmetric(horizontal: 18),
                ),
                Expanded(flex: 3, child: results),
              ],
            )
          : Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [why, const SizedBox(height: 4), results],
            ),
    );
  }
}
