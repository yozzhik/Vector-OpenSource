part of 'project_workspace.dart';

extension _Board on _WorkspaceState {
  void moveCard(
    JsonObject task,
    String status,
    List<JsonObject> rows, {
    JsonObject? target,
    bool before = true,
  }) {
    if (task == target ||
        !TaskActionTarget(widget.store.document.data, task).current) {
      return;
    }
    final oldStatus = task['status'];
    final oldOrder = {for (final t in tasks) t: t['order']};
    bool Function()? undoStatus;
    commit(
      () {
        if (status != oldStatus) {
          undoStatus = runTaskStatus(
            widget.store.document.data,
            (data) => setTaskStatus(
              data,
              spaceId: data['activeWs'] as String,
              taskId: task['id'] as String,
              status: status,
            ),
          );
        }
        if (target != null) {
          placeWork(tasks, rows, task, target, before);
        } else {
          task['order'] = rows.isEmpty
              ? 1000
              : (rows.last['order'] ?? 0) + 1000;
        }
      },
      () {
        undoStatus?.call();
        for (final e in oldOrder.entries) {
          e.key['order'] = e.value;
        }
      },
      undo: status == oldStatus ? 'Порядок изменён' : 'Статус изменён',
    );
  }

  // Bind dragging to the task body. A press on an inline editor must
  // never enter Flutter's multi-drag recognizer, even on a touch screen.
  Widget dragBody(JsonObject task, Widget child) {
    if (widget.revealTask != null) return child;
    if (busy || !TaskActionTarget(widget.store.document.data, task).writable) {
      return child;
    }
    final title = task['title'].toString();
    return Draggable<JsonObject>(
      data: task,
      dragAnchorStrategy: pointerDragAnchorStrategy,
      feedback: Material(
        color: color(VectorColor.bg3),
        borderRadius: BorderRadius.circular(8),
        child: Container(
          constraints: const BoxConstraints(maxWidth: 260),
          padding: const EdgeInsets.all(10),
          child: Text(title, maxLines: 2, overflow: TextOverflow.ellipsis),
        ),
      ),
      childWhenDragging: Opacity(opacity: .35, child: child),
      child: child,
    );
  }

  Widget movable(
    JsonObject task,
    List<JsonObject> rows,
    Widget child, {
    String? column,
  }) {
    if (widget.revealTask != null) return child;
    if (column == null && (p['taskSort']?['mode'] ?? 'manual') != 'manual') {
      return child;
    }
    var above = true;
    return StatefulBuilder(
      builder: (ctx, update) => DragTarget<JsonObject>(
        onMove: (d) {
          final box = ctx.findRenderObject() as RenderBox;
          final next = box.globalToLocal(d.offset).dy < box.size.height / 2;
          if (next != above) update(() => above = next);
        },
        onWillAcceptWithDetails: (d) =>
            d.data != task && (column != null || rows.contains(d.data)),
        onAcceptWithDetails: (d) {
          final box = ctx.findRenderObject() as RenderBox;
          moveCard(
            d.data,
            column ?? d.data['status'],
            rows,
            target: task,
            before: box.globalToLocal(d.offset).dy < box.size.height / 2,
          );
        },
        builder: (_, c, _) => DecoratedBox(
          position: DecorationPosition.foreground,
          decoration: BoxDecoration(
            border: c.isEmpty
                ? null
                : Border(
                    top: above
                        ? BorderSide(width: 2, color: color(VectorColor.accent))
                        : BorderSide.none,
                    bottom: above
                        ? BorderSide.none
                        : BorderSide(
                            width: 2,
                            color: color(VectorColor.accent),
                          ),
                  ),
          ),
          child: child,
        ),
      ),
    );
  }

  Widget card(JsonObject t) {
    final tag =
        groups.where((g) => g['id'] == t['groupId']).firstOrNull ??
        (staged
            ? stages.where((s) => s['id'] == t['stageId']).firstOrNull
            : null);
    final subs = t['subs'] as List? ?? const [],
        comments = t['comments'] as List? ?? const [];
    final done = t['status'] == 'done';
    return taskSurface(
      t,
      Material(
        color: t['status'] == 'doing'
            ? context.surfaceTint(
                color(VectorColor.accent),
                base: VectorColor.cardBg,
                amount: .05,
              )
            : color(VectorColor.cardBg),
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(10),
          side: BorderSide(
            color: color(
              widget.selected == t['id']
                  ? VectorColor.accentLine
                  : VectorColor.stroke2,
            ),
          ),
        ),
        child: InkWell(
          key: ValueKey('card-${t['id']}'),
          onTap: () => widget.open(t),
          borderRadius: BorderRadius.circular(10),
          child: Padding(
            padding: EdgeInsets.symmetric(
              horizontal: 12,
              vertical: context.appearance.compact ? 7 : 11,
            ),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                dragBody(
                  t,
                  Column(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      Text(
                        t['title'],
                        style: TextStyle(
                          fontSize: 14,
                          fontWeight: done ? FontWeight.w400 : FontWeight.w600,
                          height: 1.4,
                          color: color(
                            done ? VectorColor.text4 : VectorColor.text1,
                          ),
                          decoration: done ? TextDecoration.lineThrough : null,
                        ),
                      ),
                      if (tag != null ||
                          subs.isNotEmpty ||
                          (t['note'] ?? '') != '' ||
                          comments.isNotEmpty)
                        Padding(
                          padding: const EdgeInsets.only(top: 4),
                          child: DefaultTextStyle.merge(
                            style: TextStyle(
                              fontSize: 12,
                              color: color(VectorColor.text3),
                            ),
                            child: Row(
                              children: [
                                if (tag != null) ...[
                                  VectorIcon(
                                    Icons.flag_outlined,
                                    size: 13,
                                    color: color(VectorColor.text3),
                                  ),
                                  const SizedBox(width: 5),
                                ],
                                Expanded(
                                  child: Text(
                                    tag?['title'] ?? '',
                                    maxLines: 1,
                                    overflow: TextOverflow.ellipsis,
                                  ),
                                ),
                                if (subs.isNotEmpty)
                                  Text(
                                    '${subs.where((s) => s['done'] == true).length}/${subs.length}  ',
                                  ),
                                if ((t['note'] ?? '') != '')
                                  const VectorIcon(
                                    Icons.description_outlined,
                                    size: 13,
                                  ),
                                if (comments.isNotEmpty) ...[
                                  const VectorIcon(
                                    Icons.chat_bubble_outline,
                                    size: 13,
                                  ),
                                  Text(' ${comments.length}'),
                                ],
                              ],
                            ),
                          ),
                        ),
                      const SizedBox(height: 4),
                    ],
                  ),
                ),
                Align(
                  alignment: Alignment.centerRight,
                  child: InlineTaskFields(
                    store: widget.store,
                    task: t,
                    commit: commit,
                    busy: busy,
                    dueWidth: 100,
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }

  Widget board(List<JsonObject> shown) {
    final stageNames = {
      if (staged) 'none': 'Общие',
      if (staged)
        for (final s in stages) s['id'] as String: s['title'].toString(),
    };
    final labels = {
      'all': 'Все',
      ...stageNames,
      for (final g in groups)
        g['id'] as String: staged
            ? "${stageNames[g['stageId']] ?? 'Общие'} / ${g['title']}"
            : g['title'].toString(),
    };
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        const SizedBox(height: 9),
        LayoutBuilder(
          builder: (_, available) => Wrap(
            crossAxisAlignment: WrapCrossAlignment.center,
            spacing: 8,
            children: [
              if (staged || groups.isNotEmpty)
                filter(
                  'Фильтр по этапу или группе',
                  boardFilter,
                  labels,
                  (id) => refresh(() => boardFilter = id),
                  prefix:
                      staged &&
                          (boardFilter == 'all' ||
                              stageNames.containsKey(boardFilter))
                      ? 'Этап: '
                      : 'Группа: ',
                ),
              if (members.length > 1) peopleFilter(),
              if (available.maxWidth < 864)
                for (final side in [-1, 1])
                  IconButton(
                    key: ValueKey('board-slide-$side'),
                    tooltip: side < 0
                        ? 'Предыдущая колонка'
                        : 'Следующая колонка',
                    icon: VectorIcon(
                      side < 0 ? Icons.chevron_left : Icons.chevron_right,
                      size: 16,
                    ),
                    onPressed: () {
                      if (!_boardScroll.hasClients) return;
                      final next = (_boardScroll.offset + 292 * side).clamp(
                        0.0,
                        _boardScroll.position.maxScrollExtent,
                      );
                      if (MediaQuery.disableAnimationsOf(context)) {
                        _boardScroll.jumpTo(next);
                      } else {
                        _boardScroll.animateTo(
                          next,
                          duration: const Duration(milliseconds: 160),
                          curve: Curves.easeOutCubic,
                        );
                      }
                    },
                  ),
            ],
          ),
        ),
        const SizedBox(height: 7),
        Expanded(
          child: LayoutBuilder(
            builder: (_, c) {
              // Keep 232 px for the date, status, owner, priority and
              // delete action even with the card and column insets.
              final width = ((c.maxWidth - 24) / 3).clamp(
                280.0,
                double.infinity,
              );
              return SingleChildScrollView(
                controller: _boardScroll,
                scrollDirection: Axis.horizontal,
                child: Row(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    for (final key in projectStatuses.keys) ...[
                      if (key != 'todo') const SizedBox(width: 12),
                      SizedBox(
                        width: width,
                        child: boardColumn(
                          key,
                          shown.where((t) => t['status'] == key).toList(),
                        ),
                      ),
                    ],
                  ],
                ),
              );
            },
          ),
        ),
      ],
    );
  }

  Widget boardColumn(String key, List<JsonObject> rows) {
    final collapsed = folded.contains(key);
    final tone = color(switch (key) {
      'doing' => VectorColor.accent,
      'done' => VectorColor.success,
      _ => VectorColor.text2,
    });
    final icon = switch (key) {
      'doing' => Icons.schedule_outlined,
      'done' => Icons.check_circle_outline,
      _ => Icons.radio_button_unchecked,
    };
    return DragTarget<JsonObject>(
      key: ValueKey('column-$key'),
      onAcceptWithDetails: (d) => moveCard(d.data, key, rows),
      builder: (_, c, _) => Container(
        padding: const EdgeInsets.all(10),
        decoration: context.workPanel(
          base: VectorColor.bg1,
          tone: key == 'todo' ? null : tone,
          selected: c.isNotEmpty,
        ),

        child: Column(
          children: [
            InkWell(
              onTap: () => refresh(() {
                if (!folded.remove(key)) folded.add(key);
              }),
              child: SizedBox(
                height: 29,
                child: Row(
                  children: [
                    const SizedBox(width: 4),
                    VectorIcon(icon, size: 17, color: tone),
                    const SizedBox(width: 9),
                    Expanded(
                      child: Text(
                        projectStatuses[key]!,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: TextStyle(
                          color: tone,
                          fontWeight: FontWeight.w700,
                          fontSize: 14,
                        ),
                      ),
                    ),
                    WorkCount(rows.length, tone: tone),
                    VectorIcon(
                      collapsed ? Icons.chevron_right : Icons.expand_more,
                      size: 17,
                      color: tone,
                    ),
                    const SizedBox(width: 4),
                  ],
                ),
              ),
            ),
            if (!collapsed) ...[
              Divider(
                height: 18,
                thickness: 2,
                color: tone.withValues(alpha: .28),
              ),
              Expanded(
                child: ListView.builder(
                  primary: false,
                  itemCount: rows.length + 1,
                  itemBuilder: (_, i) {
                    if (i == rows.length) {
                      return ProjectQuickField(
                        key: ObjectKey(cardInput(key)),
                        fieldKey: ValueKey('add-$key'),
                        controller: cardInput(key),
                        bindings: picks(key),
                        targets: quickTargets,
                        busy: busy,
                        submit: (v, parsed) => addTask(v, parsed, column: key),
                        decoration: InputDecoration(
                          contentPadding: const EdgeInsets.fromLTRB(
                            12,
                            14,
                            12,
                            10,
                          ),
                          hintStyle: TextStyle(
                            fontSize: 12.5,
                            color: color(VectorColor.text2),
                          ),
                          hintText: '+ Добавить карточку',
                          border: InputBorder.none,
                          isDense: true,
                        ),
                      );
                    }
                    return Padding(
                      padding: const EdgeInsets.only(bottom: 6),
                      child: movable(rows[i], rows, card(rows[i]), column: key),
                    );
                  },
                ),
              ),
            ],
          ],
        ),
      ),
    );
  }

  Widget taskSurface(JsonObject t, Widget child) {
    final owner = (widget.store.document.data['projects'] as List)
        .whereType<JsonObject>()
        .where((p) => p['id'] == t['projectId'])
        .singleOrNull;
    final canMove =
        owner != null &&
        ((owner['groups'] as List?)?.isNotEmpty == true ||
            owner['stagesOn'] == true &&
                (owner['stages'] as List?)?.isNotEmpty == true);
    return TaskSurface(
      key: ObjectKey(t),
      host: context,
      store: widget.store,
      task: t,
      busy: busy,
      commit: commit,
      open: () => widget.open(t),
      deleted: () {
        if (identical(widget.revealTask?.target.task, t)) {
          widget.revealTask?.dismiss();
        } else if (widget.selected == t['id']) {
          widget.open(null);
        }
      },
      duplicate: () => duplicateTask(t),
      move: canMove ? (where) => taskDestination(t, where) : null,
      child: child,
    );
  }

  Future<void> taskDestination(JsonObject t, Offset where) async {
    final target = TaskActionTarget(widget.store.document.data, t);
    final oldStage = t['stageId'], oldGroup = t['groupId'];
    final owner = (widget.store.document.data['projects'] as List)
        .cast<JsonObject>()
        .firstWhere((e) => e['id'] == t['projectId']);
    final destinations = <String, ({String? stage, String? group})>{};
    final labels = <String, String>{};
    final stageNames = {
      if (owner['stagesOn'] == true)
        for (final s in owner['stages'] ?? []) s['id']: s['title'],
    };
    final groups = owner['groups'] as List? ?? [];
    if (groups.isNotEmpty) {
      labels['groups'] = 'Группа';
      for (final g in groups) {
        final key = "g:${g['id']}";
        labels[key] = [
          stageNames[g['stageId']],
          g['title'],
        ].whereType<String>().join(' / ');
        destinations[key] = (stage: g['stageId'], group: g['id']);
      }
      labels['ungroup'] = 'Без группы';
      destinations['ungroup'] = (stage: t['stageId'], group: null);
    }
    if (stageNames.isNotEmpty) {
      labels['stages'] = 'Этап';
      for (final s in stageNames.entries) {
        labels['s:${s.key}'] = s.value;
        destinations['s:${s.key}'] = (stage: s.key, group: null);
      }
      labels['common'] = 'Без этапа';
      destinations['common'] = (stage: null, group: null);
    }
    final act = await menuAt(
      where,
      labels,
      headings: {'groups', 'stages'},
      checked: {
        for (final e in destinations.entries)
          if (e.value.stage == t['stageId'] && e.value.group == t['groupId'])
            e.key,
      },
    );
    if (!mounted ||
        busy ||
        act == null ||
        !identical(widget.store.document.data, target.data) ||
        !target.current ||
        oldStage != t['stageId'] ||
        oldGroup != t['groupId']) {
      return;
    }
    final destination = destinations[act];
    if (destination != null) {
      if (destination.stage != null &&
          !(owner['stages'] as List).any((s) => s['id'] == destination.stage)) {
        return;
      }
      if (destination.group != null &&
          !(owner['groups'] as List).any(
            (g) =>
                g['id'] == destination.group &&
                g['stageId'] == destination.stage,
          )) {
        return;
      }
      if (t['stageId'] != destination.stage ||
          t['groupId'] != destination.group) {
        await patch(t, {
          'stageId': destination.stage,
          'groupId': destination.group,
        }, undo: 'Задача перемещена');
      }
      return;
    }
  }

  Future<void> duplicateTask(JsonObject t) async {
    final now = DateTime.now();
    final copy = jsonDecode(jsonEncode(t)) as JsonObject;
    copy.addAll({
      'id': newEntityId('t'),
      'title': "${t['title']} (копия)",
      'status': 'todo',
      'completed': null,
      'created': now.millisecondsSinceEpoch,
      'comments': [],
      'order': (t['order'] ?? 0) + 500,
    });
    if (await commit(() => tasks.add(copy), () => tasks.remove(copy)) &&
        mounted) {
      widget.open(copy);
    }
    return;
  }
}
