part of 'project_workspace.dart';

extension _Roadmap on _WorkspaceState {
  Future<void> createNode(bool stage) async {
    if (!_canEditStages) return;
    final title = await ask(stage ? 'Название этапа' : 'Название группы');
    if (!mounted || !_canEditStages || title == null || title.isEmpty) return;
    final list = stage ? stages : groups;
    final item = <String, dynamic>{
      'id': newEntityId(stage ? 's' : 'g'),
      'title': title,
      if (stage)
        'deadline': null
      else
        'stageId': scope == 'none' ? null : scope,
    };
    final old = selectedGroups[scope];
    commit(
      () {
        list.add(item);
        if (!stage) selectedGroups[scope] = item['id'];
      },
      () {
        list.remove(item);
        if (old == null) {
          selectedGroups.remove(scope);
        } else {
          selectedGroups[scope] = old;
        }
      },
    );
  }

  Future<void> nodeMenu(JsonObject item, bool stage, Offset pos) async {
    final list = stage ? stages : groups;
    bool valid() => mounted && _canEditStages && list.contains(item);
    if (!valid()) return;
    final peers = list
        .where((n) => stage || n['stageId'] == item['stageId'])
        .toList();
    final index = peers.indexOf(item);
    final action = await actionMenu(
      context,
      pos,
      {
        if (stage) 'dependencies': 'Зависимости этапа',
        if (stage) 'deadline': 'Срок этапа',
        if (stage && item['deadline'] != null) 'clear': 'Снять срок',
        'rename': 'Переименовать',
        if (!stage) 'move': 'Перенести в этап…',
        if (index > 0) 'prev': stage ? 'Выше' : 'Левее',
        if (index < peers.length - 1) 'next': stage ? 'Ниже' : 'Правее',
        'delete': stage ? 'Удалить этап' : 'Удалить группу',
      },
      separate: const {'rename'},
      icons: stage
          ? const {}
          : const {'prev': Icons.arrow_back, 'next': Icons.arrow_forward},
      deletionHint: 'Задачи останутся в проекте',
    );
    if (!mounted || !valid() || action == null) return;
    final id = item['id'];
    final field = stage ? 'stageId' : 'groupId';
    final affected = tasks
        .where((t) => t['projectId'] == p['id'] && t[field] == id)
        .toList();
    switch (action) {
      case 'dependencies':
        await inspectStage((
          projectId: p['id'] as String,
          stageId: id as String,
        ));
      case 'rename':
        await rename(item, stage ? 'Название этапа' : 'Название группы');
      case 'clear':
        await patch(item, {'deadline': null});
      case 'deadline':
        final date =
            DateTime.tryParse(item['deadline'] ?? '') ?? DateTime.now();
        final result = await showDatePicker(
          context: context,
          initialDate: date,
          firstDate: DateTime(date.year - 100),
          lastDate: DateTime(date.year + 100),
        );
        if (valid() && result != null) {
          await patch(item, {
            'deadline': result.toIso8601String().substring(0, 10),
          });
        }
      case 'move':
        final target = await menuAt(
          pos,
          {
            'heading': 'Этап группы',
            for (final s in stages) s['id']: s['title'],
            'none': 'Без этапа',
          },
          headings: {'heading'},
          checked: {item['stageId'] ?? 'none'},
        );
        if (!valid() || target == null) return;
        final old = item['stageId'];
        void move(String? value) {
          item['stageId'] = value;
          for (final t in affected) {
            t['stageId'] = value;
          }
          selectedGroups.remove(scope);
        }
        commit(
          () => move(target == 'none' ? null : target),
          () => move(old),
          undo: 'Группа перемещена',
        );
      case 'prev':
      case 'next':
        final a = list.indexOf(item),
            b = list.indexOf(peers[index + (action == 'prev' ? -1 : 1)]);
        if (a < 0 || b < 0) return;
        void swap() {
          final temp = list[a];
          list[a] = list[b];
          list[b] = temp;
        }
        commit(swap, swap, undo: 'Порядок изменён');
      case 'delete':
        final i = list.indexOf(item);
        if (stage) affected.addAll(groups.where((g) => g['stageId'] == id));
        commit(
          () {
            list.remove(item);
            for (final t in affected) {
              t[field] = null;
            }
            if (scope == id) scope = 'all';
            if (boardFilter == id) boardFilter = 'all';
            selectedGroups.removeWhere((k, v) => k == id || v == id);
          },
          () {
            list.insert(i.clamp(0, list.length), item);
            for (final t in affected) {
              if (t[field] == null) t[field] = id;
            }
          },
          undo: stage
              ? 'Этап удалён, задачи сохранены'
              : 'Группа удалена, задачи сохранены',
        );
    }
  }

  Widget dropScope({required Widget child, String? stage, String? group}) =>
      DragTarget<JsonObject>(
        onWillAcceptWithDetails: (d) =>
            _canEditStages &&
            TaskActionTarget(widget.store.document.data, d.data).current &&
            d.data['projectId'] == p['id'] &&
            (d.data['stageId'] != stage || d.data['groupId'] != group),
        onAcceptWithDetails: (d) {
          if (!_canEditStages ||
              !TaskActionTarget(widget.store.document.data, d.data).current) {
            return;
          }
          patch(d.data, {
            'stageId': stage,
            'groupId': group,
          }, undo: 'Задача перемещена');
        },
        builder: (_, c, _) => DecoratedBox(
          decoration: BoxDecoration(
            border: Border(
              bottom: BorderSide(
                color: c.isEmpty
                    ? Colors.transparent
                    : color(VectorColor.accent),
                width: 2,
              ),
            ),
          ),
          child: child,
        ),
      );

  Widget roadmap(
    List<JsonObject> rows,
    int total,
    StageDependencies graph, {
    required bool fitsRail,
    bool vertical = false,
  }) {
    final counts = {for (final s in stages) s['id']: (total: 0, done: 0)};
    var common = 0;
    for (final t in rows) {
      final c = counts[t['stageId']];
      if (c == null) {
        common++;
        continue;
      }
      counts[t['stageId']] = (
        total: c.total + 1,
        done: c.done + (t['status'] == 'done' ? 1 : 0),
      );
    }
    final stageIndex = {for (final (i, s) in stages.indexed) s['id']: i};
    Widget node(
      String id,
      String title,
      String count, [
      JsonObject? item,
      bool iconOnly = false,
    ]) {
      final selected = scope == id;
      final c = counts[id];
      final complete = c != null && stageComplete(c.total, c.done);
      final blocked = item == null
          ? null
          : graph.blocker((projectId: p['id'] as String, stageId: id));
      final status = blocked ?? (complete ? 'Завершён' : 'Доступен');
      final tone = color(
        blocked != null
            ? VectorColor.warn
            : complete
            ? VectorColor.success
            : VectorColor.text2,
      );
      final date = item?['deadline'];
      final label = Text(
        title,
        maxLines: item == null ? 1 : 2,
        overflow: TextOverflow.ellipsis,
        style: TextStyle(
          color: color(selected ? VectorColor.accent : VectorColor.text1),
          fontWeight: FontWeight.w600,
          height: 1.18,
          fontSize: 13,
        ),
      );
      final amount = Text(
        count,
        maxLines: 1,
        overflow: TextOverflow.ellipsis,
        style: TextStyle(color: color(VectorColor.text3), fontSize: 12),
      );
      final index = id == 'all'
          ? -2
          : id == 'none'
          ? -1
          : stageIndex[id]!;
      final focus = _stageFocus.putIfAbsent(
        id,
        () => FocusNode(debugLabel: 'Stage $id'),
      );
      void select() => _selectStage(selected ? 'all' : id);
      void move(int next) {
        if (next < -2 || next >= stages.length) return;
        _selectStage(
          next == -2
              ? 'all'
              : next == -1
              ? 'none'
              : stages[next]['id'],
        );
      }

      final hint = item == null
          ? title
          : '$title · $status · $count${date == null ? '' : ' · $date'}';
      final tile = vertical
          ? _railRow(
              id: id,
              title: title,
              count: c != null && c.total == 0 ? '—' : count,
              hint: hint,
              selected: selected,
              progress: c == null || c.total == 0 ? 0 : c.done / c.total,
              complete: complete,
              blocked: blocked,
              item: item,
              onTap: select,
              focus: focus,
            )
          : GestureDetector(
              onSecondaryTapDown: item == null || !_canEditStages
                  ? null
                  : (e) => nodeMenu(item, true, e.globalPosition),
              child: Tooltip(
                message: iconOnly ? '$title · $count' : hint,
                child: Semantics(
                  selected: selected,
                  child: InkWell(
                    borderRadius: BorderRadius.circular(10),
                    onTap: select,
                    focusNode: focus,
                    child: AnimatedContainer(
                      duration: MediaQuery.disableAnimationsOf(context)
                          ? Duration.zero
                          : const Duration(milliseconds: 100),
                      constraints: const BoxConstraints(minHeight: 54),
                      padding: EdgeInsets.only(
                        left: iconOnly ? 8 : 10,
                        right: iconOnly
                            ? 8
                            : item == null
                            ? 10
                            : 4,
                        top: 4,
                        bottom: 5,
                      ),
                      margin: EdgeInsets.only(right: iconOnly ? 0 : 5),
                      decoration: context.workPanel(
                        selected: selected,
                        radius: 10,
                        base: VectorColor.bg1,
                        tone: complete
                            ? color(VectorColor.success)
                            : blocked != null
                            ? color(VectorColor.warn)
                            : null,
                      ),
                      child: iconOnly
                          ? VectorIcon(
                              id == 'all' ? Icons.list : Icons.layers_outlined,
                              size: 16,
                              color: color(
                                selected
                                    ? VectorColor.accent
                                    : VectorColor.text2,
                              ),
                            )
                          : item == null
                          ? Row(
                              mainAxisSize: MainAxisSize.min,
                              children: [
                                label,
                                const SizedBox(width: 7),
                                amount,
                              ],
                            )
                          : Column(
                              mainAxisAlignment: MainAxisAlignment.spaceBetween,
                              children: [
                                Row(
                                  children: [
                                    if (c != null && c.total > 0) ...[
                                      SizedBox.square(
                                        dimension: 14,
                                        child: CircularProgressIndicator(
                                          strokeWidth: 2.5,
                                          value: c.done / c.total,
                                          color: color(
                                            complete
                                                ? VectorColor.success
                                                : VectorColor.accent,
                                          ),
                                          backgroundColor: color(
                                            VectorColor.stroke3,
                                          ),
                                        ),
                                      ),
                                      const SizedBox(width: 7),
                                    ],
                                    Expanded(child: label),
                                    Builder(
                                      builder: (ctx) => IconButton(
                                        tooltip: 'Действия с этапом',
                                        padding: EdgeInsets.zero,
                                        constraints:
                                            const BoxConstraints.tightFor(
                                              width: 26,
                                              height: 24,
                                            ),
                                        style: IconButton.styleFrom(
                                          tapTargetSize:
                                              MaterialTapTargetSize.shrinkWrap,
                                        ),
                                        onPressed: !_canEditStages
                                            ? null
                                            : () => nodeMenu(
                                                item,
                                                true,
                                                (ctx.findRenderObject()
                                                        as RenderBox)
                                                    .localToGlobal(
                                                      const Offset(0, 24),
                                                    ),
                                              ),
                                        icon: VectorIcon(
                                          Icons.more_horiz,
                                          size: 16,
                                          color: color(VectorColor.text3),
                                        ),
                                      ),
                                    ),
                                  ],
                                ),
                                Row(
                                  children: [
                                    VectorIcon(
                                      blocked != null
                                          ? Icons.lock_outline
                                          : complete
                                          ? Icons.check
                                          : Icons.play_arrow_outlined,
                                      size: 14,
                                      color: tone,
                                    ),
                                    const SizedBox(width: 4),
                                    Expanded(
                                      child: Text(
                                        status,
                                        maxLines: 1,
                                        overflow: TextOverflow.ellipsis,
                                        style: TextStyle(
                                          color: tone,
                                          fontSize: 11.5,
                                        ),
                                      ),
                                    ),
                                    if (date != null &&
                                        !complete &&
                                        blocked == null)
                                      ConstrainedBox(
                                        constraints: const BoxConstraints(
                                          maxWidth: 78,
                                        ),
                                        child: Text(
                                          maxLines: 1,
                                          overflow: TextOverflow.ellipsis,
                                          '${_shortDate(date)}  ',
                                          style: TextStyle(
                                            fontSize: 11,
                                            color: color(VectorColor.text3),
                                          ),
                                        ),
                                      ),
                                    const SizedBox(width: 4),
                                    ConstrainedBox(
                                      constraints: const BoxConstraints(
                                        maxWidth: 64,
                                      ),
                                      child: amount,
                                    ),
                                    const SizedBox(width: 4),
                                  ],
                                ),
                              ],
                            ),
                    ),
                  ),
                ),
              ),
            );
      final target = id == 'all'
          ? tile
          : dropScope(stage: id == 'none' ? null : id, child: tile);
      return Builder(
        key: ValueKey(('stage', id)),
        builder: (ctx) {
          void menu() {
            final box = ctx.findRenderObject() as RenderBox;
            nodeMenu(
              item!,
              true,
              box.localToGlobal(Offset(box.size.width - 22, box.size.height)),
            );
          }

          return CallbackShortcuts(
            bindings: {
              SingleActivator(
                vertical
                    ? LogicalKeyboardKey.arrowUp
                    : LogicalKeyboardKey.arrowLeft,
              ): () =>
                  move(index - 1),
              SingleActivator(
                vertical
                    ? LogicalKeyboardKey.arrowDown
                    : LogicalKeyboardKey.arrowRight,
              ): () =>
                  move(index + 1),
              if (item != null && _canEditStages) ...{
                const SingleActivator(LogicalKeyboardKey.f10, shift: true):
                    menu,
                const SingleActivator(LogicalKeyboardKey.contextMenu): menu,
              },
            },
            child: target,
          );
        },
      );
    }

    final scale = MediaQuery.textScalerOf(context).scale(1).clamp(1.0, 1.5);
    final filters = [
      node('all', context.ui('Все задачи'), '$total'),
      node('none', context.ui('Общие'), '$common'),
    ];
    Widget list(double extent) => LayoutBuilder(
      builder: (context, bounds) {
        final size = vertical ? bounds.maxHeight : bounds.maxWidth;
        final viewport = (vertical, extent, size);
        if (_stageViewport != viewport) {
          _stageViewport = viewport;
          _revealStage();
        }
        return ListView.builder(
          controller: _stageScroll,
          key: PageStorageKey(('stages', p['id'], vertical)),
          scrollDirection: vertical ? Axis.vertical : Axis.horizontal,
          padding: EdgeInsets.zero,
          itemExtent: extent,
          itemCount: stages.length,
          itemBuilder: (_, index) {
            final s = stages[index];
            final stat = counts[s['id']]!;
            return node(
              s['id'],
              s['title'],
              stat.total == 0 ? 'Нет задач' : '${stat.done}/${stat.total}',
              s,
            );
          },
        );
      },
    );
    if (vertical) return _rail(filters, list(56 * scale));

    return Padding(
      padding: const EdgeInsets.only(top: 9, bottom: 4),
      child: LayoutBuilder(
        builder: (_, bounds) {
          final fixed = bounds.maxWidth >= 540 * scale;
          final room = bounds.maxWidth >= 390;
          final empty = stages.isEmpty && room;
          return Row(
            crossAxisAlignment: CrossAxisAlignment.center,
            spacing: 5,
            children: [
              if (fixed)
                ...filters
              else ...[
                node('all', context.ui('Все задачи'), '$total', null, true),
                node('none', context.ui('Общие'), '$common', null, true),
              ],
              Expanded(
                child: SizedBox(
                  height: 66 * scale,
                  child: empty
                      ? Align(
                          alignment: Alignment.centerLeft,
                          child: _canEditStages
                              ? TextButton.icon(
                                  onPressed: () => createNode(true),
                                  icon: const VectorIcon(Icons.add, size: 16),
                                  label: const Text('Новый этап'),
                                )
                              : const Text('Нет этапов'),
                        )
                      : _stageStrip(list(242 * scale)),
                ),
              ),
              if (!empty && _canEditStages)
                IconButton(
                  tooltip: 'Новый этап',
                  style: smallTool,
                  onPressed: () => createNode(true),
                  icon: const VectorIcon(Icons.add, size: 15),
                ),
              if (room || fitsRail)
                _orientation(
                  vertical: false,
                  fits: fitsRail,
                  label: fitsRail && bounds.maxWidth > 720,
                ),
            ],
          );
        },
      ),
    );
  }

  Widget _stageStrip(Widget row) {
    bool edges(ScrollMetrics metrics) {
      if (mounted && metrics.axis == Axis.horizontal) {
        _stageEdges.value = (
          left: metrics.extentBefore > 0,
          right: metrics.extentAfter > 0,
        );
      }
      return false;
    }

    Widget fade(bool left) {
      final bg = color(VectorColor.bg0);
      return Positioned(
        top: 0,
        bottom: 0,
        left: left ? 0 : null,
        right: left ? null : 0,
        width: 22,
        child: DecoratedBox(
          decoration: BoxDecoration(
            gradient: LinearGradient(
              begin: left ? Alignment.centerLeft : Alignment.centerRight,
              end: left ? Alignment.centerRight : Alignment.centerLeft,
              colors: [bg, bg.withValues(alpha: 0)],
            ),
          ),
        ),
      );
    }

    return Stack(
      children: [
        NotificationListener<ScrollMetricsNotification>(
          onNotification: (event) => edges(event.metrics),
          child: NotificationListener<ScrollNotification>(
            onNotification: (event) => edges(event.metrics),
            child: Listener(
              key: const ValueKey('stage-strip'),
              behavior: HitTestBehavior.opaque,
              onPointerSignal: (event) {
                if (event is! PointerScrollEvent ||
                    event.scrollDelta.dx != 0 ||
                    !_stageScroll.hasClients) {
                  return;
                }
                final pos = _stageScroll.position;
                final dy = event.scrollDelta.dy;
                if (dy < 0 && pos.extentBefore == 0 ||
                    dy > 0 && pos.extentAfter == 0) {
                  return;
                }
                GestureBinding.instance.pointerSignalResolver.register(
                  event,
                  (_) => pos.pointerScroll(dy),
                );
              },
              child: row,
            ),
          ),
        ),
        Positioned.fill(
          child: IgnorePointer(
            child: ValueListenableBuilder(
              valueListenable: _stageEdges,
              builder: (_, state, _) => Stack(
                children: [
                  if (state.left) fade(true),
                  if (state.right) fade(false),
                ],
              ),
            ),
          ),
        ),
      ],
    );
  }

  Widget sortButton() {
    final mode = p['taskSort']?['mode'] ?? 'manual',
        desc = p['taskSort']?['desc'] == true;
    return PopupMenuButton<String>(
      popUpAnimationStyle: VectorMotion.menu(context),
      clipBehavior: Clip.antiAlias,
      tooltip: 'Сортировка задач',
      style: smallTool,
      icon: const VectorIcon(Icons.sort, size: 17),
      itemBuilder: (_) => [
        for (final e in projectSorts.entries)
          CheckedPopupMenuItem(
            value: e.key,
            checked: mode == e.key,
            child: Text(e.value),
          ),
        if (mode != 'manual')
          CheckedPopupMenuItem(
            value: 'asc',
            checked: !desc,
            child: const Text('По возрастанию'),
          ),
        if (mode != 'manual')
          CheckedPopupMenuItem(
            value: 'reverse',
            checked: desc,
            child: const Text('По убыванию'),
          ),
      ],
      onSelected: (value) => patch(p, {
        'taskSort': {
          'mode': projectSorts.containsKey(value) ? value : mode,
          'desc': value == 'reverse' || value == mode && desc,
        },
      }, undo: 'Сортировка изменена'),
    );
  }

  Widget taskList(
    List<JsonObject> tree,
    List<JsonObject> direct,
    StageDependencies? graph,
    double width,
  ) {
    final stageIds = stages.map((s) => s['id']).toSet();
    final current = staged && (scope == 'none' || stageIds.contains(scope))
        ? scope
        : 'all';
    final selectedStage = stages.where((s) => s['id'] == current).firstOrNull;
    final stageName = selectedStage?['title'];
    final ref = selectedStage == null
        ? null
        : (projectId: p['id'] as String, stageId: current);
    final raw = selectedStage?['predecessors'];
    final linked =
        selectedStage != null &&
        selectedStage.containsKey('predecessors') &&
        (raw is! List || raw.isNotEmpty);
    final available = groups
        .where((g) => current != 'all' && (g['stageId'] ?? 'none') == current)
        .toList();
    final group = available
        .where((g) => g['id'] == selectedGroups[current])
        .firstOrNull;
    final scoped = current == 'all'
        ? tree
        : direct
              .where(
                (t) =>
                    matchesPerson(t) &&
                    (current == 'none'
                        ? !stageIds.contains(t['stageId'])
                        : t['stageId'] == current),
              )
              .toList();
    final shown = scoped.where(
      (t) => group == null || group['id'] == t['groupId'],
    );
    final active = shown.where((t) => t['status'] != 'done').toList(),
        done = shown.where((t) => t['status'] == 'done').toList();
    sortWork(active, p);
    sortWork(done, p);
    final tinted = context.appearance.tintedGroups;
    final chips = context.appearance.compactTabs;
    final dense = context.appearance.compact;
    final sheet = !chips && !context.appearance.separateTasks;
    final counts = <String, int>{};
    for (final task in scoped) {
      final id = task['groupId'];
      if (id is String) counts[id] = (counts[id] ?? 0) + 1;
    }
    void selectGroup(JsonObject? item) {
      if (!mounted || item != null && !groups.contains(item)) return;
      widget.revealTask?.dismiss();
      refresh(() {
        if (item == null) {
          selectedGroups.remove(current);
        } else {
          selectedGroups[current] = item['id'];
        }
      });
    }

    Widget tab(JsonObject? g) {
      final id = g?['id'];
      final n = g == null ? scoped.length : counts[id] ?? 0;
      final active = group == g;
      final title = (g?['title'] ?? context.ui('Все')).toString();
      final button = GestureDetector(
        onSecondaryTapDown: g == null
            ? null
            : (e) => nodeMenu(g, false, e.globalPosition),
        child: VectorTab(
          key: ValueKey('project-group-$id'),
          height: dense ? 30 : 37,
          selected: active,
          tint: tinted,
          kind: sheet
              ? TabKind.sheet
              : chips
              ? TabKind.compact
              : TabKind.section,
          padding: EdgeInsets.symmetric(horizontal: dense ? 9 : 13),
          onDoubleTap: g == null ? null : () => rename(g, 'Название группы'),
          onTap: () => selectGroup(g),
          child: ConstrainedBox(
            constraints: BoxConstraints(maxWidth: width < 600 ? 140 : 210),
            child: Tooltip(
              message: '$title · $n',
              waitDuration: const Duration(milliseconds: 500),
              child: Text.rich(
                TextSpan(
                  text: title,
                  children: [
                    TextSpan(
                      text: '  $n',
                      style: TextStyle(
                        fontSize: 12,
                        fontWeight: FontWeight.w500,
                        color: color(VectorColor.text2),
                      ),
                    ),
                  ],
                ),
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: TextStyle(
                  fontSize: dense ? 12.5 : 13.5,
                  height: 1.2,
                  fontWeight: FontWeight.w600,
                  color: color(active ? VectorColor.accent : VectorColor.text2),
                ),
              ),
            ),
          ),
        ),
      );
      return current == 'all'
          ? button
          : dropScope(
              stage: current == 'none' ? null : current,
              group: id,
              child: button,
            );
    }

    final projects = {
      for (final source in widget.store.document.data['projects'])
        source['id']: source['title'],
    };
    final names = {for (final g in groups) g['id']: g['title']};
    final stageTitles = {for (final s in stages) s['id']: s['title']};
    StageRef? stageRef(JsonObject t) {
      final pid = t['projectId'], sid = t['stageId'];
      if (pid is! String || sid is! String || sid.isEmpty) return null;
      return (projectId: pid, stageId: sid);
    }

    final next = active.where((task) {
      final key = stageRef(task);
      return key == null || graph?.canStart(key) == true;
    }).firstOrNull;
    final compact = width < 530;
    final adjustable =
        width >= 735 && (active.isNotEmpty || expanded && done.isNotEmpty);
    Widget row(JsonObject t, List<JsonObject> siblings, {bool? located}) {
      final recommended =
          located == null && widget.selected == null && t == next;
      final selected = located ?? (widget.selected == t['id']);
      final taskRef = stageRef(t);
      final blocker = taskRef == null ? null : graph?.blocker(taskRef);
      final completed = t['status'] == 'done';
      final tag = t['projectId'] != p['id']
          ? projects[t['projectId']]
          : group == null
          ? names[t['groupId']]
          : null;
      final stage = t['projectId'] == p['id'] && current == 'all' && staged
          ? stageTitles[t['stageId']]
          : null;
      final detail = [?stage, ?tag].join(' · ');
      return movable(
        t,
        siblings,
        taskSurface(
          t,
          TaskRowFrame(
            child: Material(
              color: selected
                  ? color(VectorColor.active)
                  : recommended
                  ? context.surfaceTint(
                      color(VectorColor.accent),
                      base: VectorColor.bg1,
                      amount: .075,
                    )
                  : color(VectorColor.bg1),
              child: InkWell(
                onTap: () => widget.open(t),
                hoverColor: Colors.transparent,
                child: Container(
                  decoration: BoxDecoration(
                    border: Border(
                      left: BorderSide(
                        width: 3,
                        color: recommended || selected
                            ? color(VectorColor.accent)
                            : Colors.transparent,
                      ),
                    ),
                  ),
                  constraints: BoxConstraints(
                    minHeight: recommended
                        ? 56
                        : dense
                        ? 38
                        : 46,
                  ),
                  padding: EdgeInsets.only(
                    top: dense ? 2 : 5,
                    bottom: dense ? 2 : 5,
                    right: 10,
                  ),
                  child: Row(
                    children: [
                      SubtaskHandle(width: compact ? 18 : 26),
                      IconButton(
                        constraints: const BoxConstraints.tightFor(
                          width: 32,
                          height: 32,
                        ),
                        padding: EdgeInsets.zero,
                        tooltip: completed
                            ? 'Вернуть в работу'
                            : 'Завершить задачу',
                        onPressed:
                            busy ||
                                !TaskActionTarget(
                                  widget.store.document.data,
                                  t,
                                ).writable
                            ? null
                            : () => patch(
                                t,
                                {
                                  'status': completed ? 'todo' : 'done',
                                  'completed': completed
                                      ? null
                                      : DateTime.now().millisecondsSinceEpoch,
                                },
                                undo: completed
                                    ? 'Задача возвращена в работу'
                                    : 'Задача выполнена',
                              ),
                        icon: VectorIcon(
                          completed
                              ? Icons.check_circle_outline
                              : Icons.radio_button_unchecked,
                          color: color(
                            completed ? VectorColor.accent : VectorColor.text3,
                          ),
                          size: dense ? 18 : 20,
                        ),
                      ),
                      const SizedBox(width: 6),
                      Expanded(
                        child: TaskTitleTrack(
                          id: t['id'],
                          title: dragBody(
                            t,
                            Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              mainAxisSize: MainAxisSize.min,
                              children: [
                                if (recommended)
                                  Tooltip(
                                    message: 'Первая доступная задача в текущем порядке',
                                    child: Text(
                                      'Следующий шаг',
                                      style: TextStyle(
                                        fontWeight: FontWeight.w600,
                                        color: color(VectorColor.accent),
                                        fontSize: 11.5,
                                      ),
                                    ),
                                  ),
                                LayoutBuilder(
                                  builder: (_, constraints) {
                                    final name = Tooltip(
                                      triggerMode: TooltipTriggerMode.manual,
                                      message: t['title'],
                                      child: Text(
                                        t['title'],
                                        maxLines: 2,
                                        overflow: TextOverflow.ellipsis,
                                        style: TextStyle(
                                          fontSize: recommended
                                              ? 15.5
                                              : dense
                                              ? 14
                                              : 14.5,
                                          height: 1.3,
                                          fontWeight: recommended
                                              ? FontWeight.w600
                                              : FontWeight.w400,
                                          color: color(
                                            completed
                                                ? VectorColor.text3
                                                : VectorColor.text1,
                                          ),
                                          decoration: completed
                                              ? TextDecoration.lineThrough
                                              : null,
                                        ),
                                      ),
                                    );
                                    if (detail.isEmpty && blocker == null) {
                                      return name;
                                    }
                                    final blocked = blocker != null;
                                    final tight =
                                        compact || constraints.maxWidth < 250;
                                    final label = Tooltip(
                                      message: [
                                        if (detail.isNotEmpty) detail,
                                        ?blocker,
                                      ].join(' · '),
                                      child: Container(
                                        constraints: BoxConstraints(
                                          maxWidth: tight
                                              ? constraints.maxWidth
                                              : (constraints.maxWidth * .36)
                                                    .clamp(84, 200)
                                                    .toDouble(),
                                        ),
                                        padding: tight
                                            ? EdgeInsets.zero
                                            : const EdgeInsets.symmetric(
                                                horizontal: 7,
                                                vertical: 3,
                                              ),
                                        decoration: BoxDecoration(
                                          color: tight
                                              ? null
                                              : color(VectorColor.bg3),
                                          borderRadius: BorderRadius.circular(
                                            6,
                                          ),
                                        ),
                                        child: Row(
                                          mainAxisSize: MainAxisSize.min,
                                          children: [
                                            if (blocked) ...[
                                              VectorIcon(
                                                Icons.lock_outline,
                                                size: 13,
                                                color: color(VectorColor.warn),
                                              ),
                                              const SizedBox(width: 4),
                                            ],
                                            Flexible(
                                              child: Text(
                                                detail.isNotEmpty
                                                    ? detail
                                                    : blocker!,
                                                maxLines: 1,
                                                overflow: TextOverflow.ellipsis,
                                                style: TextStyle(
                                                  height: 1.25,
                                                  color: color(
                                                    blocked
                                                        ? VectorColor.warn
                                                        : VectorColor.text2,
                                                  ),
                                                  fontSize: tight ? 11.5 : 12.5,
                                                ),
                                              ),
                                            ),
                                          ],
                                        ),
                                      ),
                                    );
                                    if (tight) {
                                      return Column(
                                        crossAxisAlignment:
                                            CrossAxisAlignment.start,
                                        mainAxisSize: MainAxisSize.min,
                                        children: [name, label],
                                      );
                                    }
                                    return Row(
                                      children: [
                                        Flexible(child: name),
                                        const SizedBox(width: 9),
                                        label,
                                      ],
                                    );
                                  },
                                ),
                              ],
                            ),
                          ),
                          toolsWidth:
                              // Gap, 96 px deadline, three 34 px controls and delete.
                              6 + 96 + 3 * 34 + 30 + 42,
                          tools: Row(
                            mainAxisSize: MainAxisSize.min,
                            children: [
                              if (width >= 640)
                                const SubtaskHandle(count: true),
                              const SizedBox(width: 6),
                              InlineTaskFields(
                                store: widget.store,
                                task: t,
                                commit: commit,
                                busy: busy,
                                reserveOwner: width >= 510,
                                dueWidth: width < 385 ? 76 : 96,
                              ),
                            ],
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
      );
    }

    RevealSection? locate() {
      final visit = widget.revealTask;
      final doc = widget.store.document;
      if (visit == null || !visit.target.current(doc.data)) return null;
      final task = visit.target.task;
      final pid = task['projectId'];
      if (pid != p['id']) return null;
      final possible = direct;
      if (!possible.contains(task)) return null;
      final owner = (doc.data['projects'] as List)
          .whereType<JsonObject>()
          .singleWhere((r) => r['id'] == pid);
      final completed = task['status'] == 'done';
      final rows = possible
          .where(
            (r) =>
                visibleTaskRow(r) &&
                r['projectId'] == pid &&
                (r['status'] == 'done') == completed &&
                (owner['stagesOn'] != true ||
                    r['stageId'] == task['stageId']) &&
                (task['groupId'] == null || r['groupId'] == task['groupId']),
          )
          .toList();
      sortWork(rows, owner);
      String? label(String key, Object? id) {
        final source = owner[key];
        if (id == null || source is! List) return null;
        return source
            .whereType<JsonObject>()
            .where((r) => r['id'] == id)
            .firstOrNull?['title']
            ?.toString();
      }

      final path = [
        if (pid != p['id']) owner['title'],
        if (owner['stagesOn'] == true) ?label('stages', task['stageId']),
        ?label('groups', task['groupId']),
        if (completed) 'Выполнено',
      ];
      return (
        title:
            'Временно · ${path.isEmpty ? 'Задачи' : path.join(' › ')}${rows.length == 1 ? '' : '  ${rows.indexOf(task) + 1}/${rows.length}'}',
        back: 'К списку',
        rows: rows,
        buildRow: (item, isTarget) => row(item, rows, located: isTarget),
        open: () {
          if (visit.target.current(widget.store.document.data)) {
            widget.open(task);
          }
        },
      );
    }

    final inlineComposer =
        active.isEmpty || width >= 620 && active.length <= 12;
    final destination = group?['title'] ?? stageName;
    final double inset = width < 530 ? 10 : 29;
    final frame = color(VectorColor.stroke1);
    final tiles = context.appearance.separateTasks;
    final entry = _listEntry;
    final composer = Row(
      children: [
        Expanded(
          child: ColoredBox(
            color: color(VectorColor.bg1),
            child: Padding(
              padding: EdgeInsets.only(left: inset),
              child: ProjectQuickField(
                key: ObjectKey(input),
                controller: input,
                editorFocus: entry.focus,
                onEdit: entry.checkpoint,
                bindings: picks(null),
                targets: quickTargets,
                submit: addTask,
                busy: busy,
                showButton: true,
                decoration: InputDecoration(
                  hintText: destination == null
                      ? 'Добавить задачу'
                      : 'Добавить задачу в «$destination»',
                  hintMaxLines: 1,
                  hintStyle: TextStyle(
                    color: color(VectorColor.text2),
                    fontSize: 13,
                  ),
                  prefixIconConstraints: const BoxConstraints.tightFor(
                    width: 40,
                  ),
                  prefixIcon: VectorIcon(
                    Icons.add,
                    size: 17,
                    color: color(VectorColor.text2),
                  ),
                  isDense: true,
                  filled: true,
                  fillColor: color(VectorColor.bg1),
                  contentPadding: const EdgeInsets.symmetric(vertical: 10),
                  border: InputBorder.none,
                  focusedBorder: UnderlineInputBorder(
                    borderSide: BorderSide(color: color(VectorColor.accent)),
                  ),
                ),
              ),
            ),
          ),
        ),
      ],
    );
    final stage = current != 'all';
    final split =
        width <
        (available.isEmpty && members.length <= 1
            ? (stage ? 365 : 300)
            : (stage ? 710 : 485));
    final iconsOnly = width < (stage ? 995 : 760);
    final groupTabs = _ProjectGroupStrip(
      key: ValueKey((p['id'], current)),
      available: available,
      selected: group,
      counts: counts,
      total: scoped.length,
      onSelect: selectGroup,
      buildTab: tab,
    );
    Widget actions() => Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        if (stage) ...[
          if (!iconsOnly && width >= 1090)
            Tooltip(
              message: 'Новая группа',
              child: TextButton.icon(
                onPressed: _canEditStages ? () => createNode(false) : null,
                style: TextButton.styleFrom(
                  minimumSize: const Size(0, 32),
                  padding: const EdgeInsets.symmetric(horizontal: 8),
                  tapTargetSize: MaterialTapTargetSize.shrinkWrap,
                  foregroundColor: color(VectorColor.text2),
                ),
                icon: const VectorIcon(Icons.add, size: 16),
                label: const Text('Группа'),
              ),
            )
          else
            IconButton(
              tooltip: 'Новая группа',
              onPressed: _canEditStages ? () => createNode(false) : null,
              style: smallTool,
              icon: const VectorIcon(Icons.add, size: 17),
            ),
          if (ref != null && !linked)
            IconButton(
              key: const ValueKey('stage-dependencies'),
              tooltip: 'Зависимости этапа',
              style: smallTool,
              onPressed: busy ? null : () => inspectStage(ref),
              icon: const VectorIcon(Icons.link, size: 17),
            ),
          const SizedBox(width: 6),
        ],
        modes(labels: !iconsOnly),
        if (members.length > 1) ...[
          const SizedBox(width: 6),
          peopleFilter(brief: width < (stage ? 890 : 640)),
        ],
        sortButton(),
      ],
    );
    return Column(
      children: [
        SizedBox(height: dense ? 8 : 12),
        if (ref != null && linked) dependencySummary(ref, graph!),
        if (split)
          Padding(
            padding: const EdgeInsets.only(bottom: 6),
            child: Align(
              alignment: Alignment.centerRight,
              child: SingleChildScrollView(
                scrollDirection: Axis.horizontal,
                child: actions(),
              ),
            ),
          ),
        SheetBaseline(
          attached: sheet,
          child: Row(
            key: const ValueKey('project-groups-bar'),
            crossAxisAlignment: CrossAxisAlignment.end,
            children: [
              Expanded(child: groupTabs),
              if (!split)
                Padding(
                  padding: EdgeInsets.only(left: 8, bottom: sheet ? 4 : 0),
                  child: actions(),
                ),
            ],
          ),
        ),
        if (!sheet) const SizedBox(height: 8),
        Expanded(
          child: TaskColumnList(
            store: widget.store,
            enabled: adjustable,
            child: TaskRevealSlot(
              visit: widget.revealTask,
              section: locate(),
              filter: members.length > 1 && width < 620
                  ? peopleFilter(brief: true)
                  : null,
              child: Column(
                children: [
                  _projectRecovery(entry),
                  if (!inlineComposer)
                    DecoratedBox(
                      position: DecorationPosition.foreground,
                      decoration: sheet
                          ? SheetOutline(frame, end: false)
                          : const BoxDecoration(),
                      child: ClipRRect(
                        borderRadius: const BorderRadius.only(
                          topRight: Radius.circular(10),
                        ),
                        child: composer,
                      ),
                    ),
                  Expanded(
                    child: ClipRRect(
                      borderRadius: sheet && inlineComposer
                          ? const BorderRadius.only(
                              topRight: Radius.circular(10),
                            )
                          : BorderRadius.zero,
                      child: CustomScrollView(
                        key: PageStorageKey((
                          'project-list',
                          p['id'],
                          current,
                          group?['id'],
                        )),
                        slivers: [
                          DecoratedSliver(
                            decoration: sheet
                                ? SheetOutline(frame, start: inlineComposer)
                                : BoxDecoration(
                                    border: tiles
                                        ? null
                                        : Border.all(color: frame),
                                    borderRadius: BorderRadius.circular(10),
                                  ),
                            position: DecorationPosition.foreground,
                            sliver: SliverMainAxisGroup(
                              slivers: [
                                SliverList.builder(
                                  addRepaintBoundaries: true,
                                  itemCount: active.length,
                                  itemBuilder: (_, i) => row(active[i], active),
                                ),
                                if (inlineComposer)
                                  SliverToBoxAdapter(child: composer),
                                if (active.isEmpty && done.isEmpty)
                                  SliverToBoxAdapter(
                                    child: Padding(
                                      padding: const EdgeInsets.symmetric(
                                        vertical: 24,
                                      ),
                                      child: Center(
                                        child: Text(
                                          person != 'all'
                                              ? 'Нет задач для этого исполнителя'
                                              : group != null
                                              ? 'В группе пока нет задач'
                                              : current == 'none'
                                              ? 'Нет общих задач'
                                              : ref != null
                                              ? 'В этапе пока нет задач'
                                              : 'В проекте пока нет задач',
                                          style: TextStyle(
                                            color: color(VectorColor.text3),
                                            fontSize: 14,
                                          ),
                                        ),
                                      ),
                                    ),
                                  ),
                                if (done.isNotEmpty)
                                  SliverToBoxAdapter(
                                    child: Material(
                                      color: color(VectorColor.bg0),
                                      clipBehavior: Clip.antiAlias,
                                      borderRadius: expanded
                                          ? BorderRadius.zero
                                          : const BorderRadius.vertical(
                                              bottom: Radius.circular(10),
                                            ),
                                      child: InkWell(
                                        onTap: () =>
                                            refresh(() => expanded = !expanded),
                                        child: Container(
                                          height: dense ? 36 : 42,
                                          padding: const EdgeInsets.symmetric(
                                            horizontal: 12,
                                          ),
                                          decoration: BoxDecoration(
                                            border: Border(
                                              top: BorderSide(color: frame),
                                            ),
                                          ),
                                          child: Row(
                                            children: [
                                              VectorIcon(
                                                expanded
                                                    ? Icons.expand_more
                                                    : Icons.chevron_right,
                                                size: 15,
                                                color: color(VectorColor.text2),
                                              ),
                                              const SizedBox(width: 10),
                                              Text(
                                                'Выполнено  ${done.length}',
                                                style: TextStyle(
                                                  fontSize: 13,
                                                  fontWeight: FontWeight.w600,
                                                  color: color(
                                                    VectorColor.text2,
                                                  ),
                                                ),
                                              ),
                                            ],
                                          ),
                                        ),
                                      ),
                                    ),
                                  ),
                                if (expanded)
                                  SliverList.builder(
                                    addRepaintBoundaries: true,
                                    itemCount: done.length,
                                    itemBuilder: (_, i) => row(done[i], done),
                                  ),
                              ],
                            ),
                          ),
                        ],
                      ),
                    ),
                  ),
                ],
              ),
            ),
          ),
        ),
      ],
    );
  }
}

/// Show a picker only if the tabs genuinely overflow. Keep the chosen group
/// in the viewport when the user resizes or creates a group off screen.
class _ProjectGroupStrip extends StatefulWidget {
  const _ProjectGroupStrip({
    super.key,
    required this.available,
    required this.selected,
    required this.counts,
    required this.total,
    required this.onSelect,
    required this.buildTab,
  });
  final List<JsonObject> available;
  final JsonObject? selected;
  final Map<String, int> counts;
  final int total;
  final ValueChanged<JsonObject?> onSelect;
  final Widget Function(JsonObject?) buildTab;
  @override
  State<_ProjectGroupStrip> createState() => _ProjectGroupStripState();
}

class _ProjectGroupStripState extends State<_ProjectGroupStrip> {
  final controller = ScrollController();
  final keys = <Object?, GlobalKey>{};
  bool overflow = false;
  @override
  void dispose() {
    controller.dispose();
    super.dispose();
  }

  @override
  void didUpdateWidget(_ProjectGroupStrip old) {
    super.didUpdateWidget(old);
    if (widget.available.length != old.available.length) {
      final live = widget.available.map((e) => e['id']).toSet();
      keys.removeWhere((key, _) => key != null && !live.contains(key));
    }
    if (widget.selected != old.selected) reveal();
  }

  void reveal() {
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted || !controller.hasClients) return;
      final box = keys[widget.selected?['id']]?.currentContext
          ?.findRenderObject();
      if (box == null || !box.attached) return;
      final pos = controller.position;
      final start = pos.pixels;
      final dx = (box as RenderBox)
          .localToGlobal(Offset.zero, ancestor: context.findRenderObject())
          .dx;
      if (dx < 0 || dx + box.size.width > pos.viewportDimension) {
        final desired =
            start + dx - (pos.viewportDimension - box.size.width) / 2;
        pos.jumpTo(desired.clamp(0, pos.maxScrollExtent));
      }
    });
  }

  @override
  Widget build(BuildContext context) {
    const menuWidth = 34.0;
    final entries = <JsonObject?>[null, ...widget.available];
    return Row(
      children: [
        Expanded(
          child: NotificationListener<ScrollMetricsNotification>(
            onNotification: (event) {
              final next =
                  event.metrics.maxScrollExtent >
                  (overflow ? menuWidth : 0) + .5;
              if (overflow != next) {
                setState(() => overflow = next);
              }
              reveal();
              return false;
            },
            child: SingleChildScrollView(
              scrollDirection: Axis.horizontal,
              controller: controller,
              child: Row(
                spacing: VectorTab.gap,
                children: [
                  for (final item in entries)
                    KeyedSubtree(
                      key: keys.putIfAbsent(item?['id'], () => GlobalKey()),
                      child: widget.buildTab(item),
                    ),
                ],
              ),
            ),
          ),
        ),
        if (overflow)
          SizedBox(
            width: menuWidth,
            child: PopupMenuButton<int>(
              popUpAnimationStyle: VectorMotion.menu(context),
              clipBehavior: Clip.antiAlias,
              key: const ValueKey('all-project-groups'),
              tooltip: 'Все группы этапа',
              icon: const VectorIcon(Icons.expand_more, size: 17),
              padding: EdgeInsets.zero,
              onSelected: (i) => widget.onSelect(entries[i]),
              itemBuilder: (_) => [
                for (final (i, g) in entries.indexed)
                  CheckedPopupMenuItem<int>(
                    value: i,
                    checked: g == widget.selected,
                    child: Text(
                      '${g?['title'] ?? context.ui('Все')}   ${g == null ? widget.total : widget.counts[g['id']] ?? 0}',
                      maxLines: 2,
                      overflow: TextOverflow.ellipsis,
                    ),
                  ),
              ],
            ),
          ),
      ],
    );
  }
}
