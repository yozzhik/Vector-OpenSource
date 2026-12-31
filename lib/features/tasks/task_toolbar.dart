part of 'mine_page.dart';

extension _TaskToolbar on MinePageState {
  Widget menu<T>(
    String hint,
    String title,
    Map<T, String> values,
    ValueChanged<T> select, {
    T? current,
    bool active = false,
    double maxWidth = 186,
  }) {
    final color = _c(active ? VectorColor.accent : VectorColor.text2);
    return PopupMenuButton<T>(
      tooltip: hint,
      onSelected: select,
      position: PopupMenuPosition.under,
      color: _c(VectorColor.bg3),
      surfaceTintColor: Colors.transparent,
      popUpAnimationStyle: MediaQuery.disableAnimationsOf(context)
          ? AnimationStyle.noAnimation
          : null,
      shape: RoundedRectangleBorder(
        side: BorderSide(color: _c(VectorColor.stroke3)),
        borderRadius: BorderRadius.circular(7),
      ),
      itemBuilder: (_) => [
        for (final e in values.entries)
          PopupMenuItem(
            value: e.key,
            height: 36,
            child: Row(
              children: [
                SizedBox(
                  width: 22,
                  child: current == e.key
                      ? VectorIcon(
                          Icons.check,
                          size: 15,
                          color: _c(VectorColor.accent),
                        )
                      : null,
                ),
                Flexible(
                  child: Text(
                    e.value,
                    maxLines: 2,
                    overflow: TextOverflow.ellipsis,
                    style: TextStyle(
                      fontSize: 14,
                      color: _c(
                        current == e.key
                            ? VectorColor.accent
                            : VectorColor.text1,
                      ),
                    ),
                  ),
                ),
              ],
            ),
          ),
      ],
      child: Container(
        constraints: BoxConstraints(maxWidth: maxWidth, minHeight: 32),
        padding: const EdgeInsets.symmetric(horizontal: 9, vertical: 5),
        decoration: BoxDecoration(
          color: active ? _c(VectorColor.accentSoft) : Colors.transparent,
          borderRadius: BorderRadius.circular(6),
        ),
        child: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            Flexible(
              child: Text(
                title,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: TextStyle(fontSize: 13.5, color: color),
              ),
            ),
            const SizedBox(width: 6),
            VectorIcon(Icons.expand_more, size: 14, color: color),
          ],
        ),
      ),
    );
  }

  void selectOwner(TaskOwner value) => filter(() {
    state.owner = value;
    state.person = null;
  });

  Widget owners(bool wide) {
    if (!wide) {
      final choices = {
        for (final e in view.owners.entries)
          e.key: '${e.key.title}  ${e.value}',
      };
      return menu(
        'Чьи задачи',
        choices[state.owner]!,
        choices,
        selectOwner,
        active: true,
        current: state.owner,
        maxWidth: 168,
      );
    }
    return Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        for (final entry in view.owners.entries)
          Semantics(
            selected: entry.key == state.owner,
            button: true,
            child: InkWell(
              onTap: () => selectOwner(entry.key),
              borderRadius: BorderRadius.circular(6),
              child: Container(
                decoration: BoxDecoration(
                  borderRadius: BorderRadius.circular(6),
                  color: entry.key == state.owner
                      ? _c(VectorColor.accentSoft)
                      : null,
                ),
                padding: const EdgeInsets.symmetric(
                  vertical: 7,
                  horizontal: 10,
                ),
                child: Row(
                  children: [
                    Text(
                      entry.key.title,
                      style: TextStyle(
                        fontSize: 13.5,
                        fontWeight: FontWeight.w500,
                        color: _c(
                          entry.key == state.owner
                              ? VectorColor.accent
                              : VectorColor.text2,
                        ),
                      ),
                    ),
                    const SizedBox(width: 7),
                    Text('${entry.value}', style: _muted),
                  ],
                ),
              ),
            ),
          ),
      ],
    );
  }

  Widget periodButton(TaskWindow p, bool compact) {
    final active = p == state.period;
    final count = view.periods[p]!;
    final color = active
        ? VectorColor.accent
        : switch (p) {
            TaskWindow.late when count > 0 => VectorColor.danger,
            TaskWindow.today when count > 0 => VectorColor.accent,
            _ => VectorColor.text3,
          };
    return Semantics(
      selected: active,
      button: true,
      child: InkWell(
        onTap: () => filter(() => state.period = p),
        splashFactory: MediaQuery.disableAnimationsOf(context)
            ? NoSplash.splashFactory
            : null,
        child: Container(
          padding: EdgeInsets.symmetric(
            vertical: 8,
            horizontal: compact ? 9 : 12,
          ),
          decoration: BoxDecoration(
            color: active ? _c(VectorColor.accentSoft) : null,
            borderRadius: const BorderRadius.vertical(top: Radius.circular(8)),
            border: Border(
              bottom: BorderSide(
                width: 2,
                color: active ? _c(VectorColor.accent) : Colors.transparent,
              ),
            ),
          ),
          child: Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              Text(
                p.title,
                style: TextStyle(
                  fontSize: compact ? 13 : 14,
                  fontWeight: active ? FontWeight.w600 : FontWeight.w500,
                  color: _c(active ? VectorColor.accent : VectorColor.text2),
                ),
              ),
              SizedBox(width: compact ? 6 : 9),
              Text(
                '$count',
                style: TextStyle(
                  fontSize: compact ? 14 : 16,
                  fontWeight: FontWeight.w600,
                  color: _c(color),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }

  Widget filterBar() {
    return Wrap(
      spacing: 6,
      runSpacing: 4,
      crossAxisAlignment: WrapCrossAlignment.center,
      children: [
        menu(
          'Фильтр по проекту',
          view.sources[state.source] ?? 'Все проекты',
          {'*': 'Все проекты', ...view.sources},
          (id) => filter(() {
            state.source = id == '*' ? null : id;
            state.target = state.source ?? 'personal';
          }),
          active: state.source != null,
          current: state.source ?? '*',
        ),
        menu(
          'Фильтр по важности',
          MinePageState.priorities[state.priority] ?? 'Важность',
          {'*': 'Любая важность', ...MinePageState.priorities},
          (id) => filter(() => state.priority = id == '*' ? null : id),
          active: state.priority != null,
          current: state.priority ?? '*',
        ),
        if (view.members.length > 1)
          menu(
            'Фильтр по исполнителю',
            view.members[state.person] ?? 'Участник',
            {'*': 'Все участники', ...view.members},
            (id) => filter(() {
              state.person = id == '*' ? null : id;
              state.owner = TaskOwner.all;
            }),
            active: state.person != null,
            current: state.person ?? '*',
          ),
        if (state.filters > 0)
          TextButton(
            onPressed: () => filter(() {
              state.source = state.priority = state.person = null;
              state.target = 'personal';
            }),
            child: const Text('Сбросить'),
          ),
      ],
    );
  }

  Widget searchBox() {
    void clear() {
      search.clear();
      find('');
      searchFocus.requestFocus();
    }

    return CallbackShortcuts(
      bindings: {
        const SingleActivator(LogicalKeyboardKey.escape): () {
          if (search.text.isNotEmpty) {
            clear();
          } else {
            searchFocus.unfocus();
          }
        },
      },
      child: fieldFrame(
        searchFocus,
        Row(
          children: [
            VectorIcon(Icons.search, size: 15, color: _muted.color),
            const SizedBox(width: 9),
            Expanded(
              child: TextField(
                key: const ValueKey('task-search'),
                controller: search,
                focusNode: searchFocus,
                style: const TextStyle(fontSize: 14),
                onChanged: find,
                decoration: const InputDecoration(
                  isDense: true,
                  border: InputBorder.none,
                  hintText: 'Поиск задач',
                  contentPadding: EdgeInsets.zero,
                ),
              ),
            ),
            if (state.query.isNotEmpty)
              SizedBox.square(
                dimension: 34,
                child: IconButton(
                  padding: EdgeInsets.zero,
                  tooltip: 'Очистить поиск',
                  onPressed: clear,
                  icon: const VectorIcon(Icons.close, size: 16),
                ),
              )
            else
              InkWell(
                onTap: focusSearch,
                canRequestFocus: false,
                child: Padding(
                  padding: const EdgeInsets.symmetric(horizontal: 6),
                  child: Text('Ctrl F', style: _muted),
                ),
              ),
          ],
        ),
      ),
    );
  }

  Widget fieldFrame(FocusNode node, Widget child) {
    final reduce = MediaQuery.disableAnimationsOf(context);
    return ListenableBuilder(
      listenable: node,
      child: child,
      builder: (_, field) => AnimatedContainer(
        duration: reduce ? Duration.zero : const Duration(milliseconds: 90),
        constraints: const BoxConstraints(minHeight: 36),
        padding: const EdgeInsets.only(left: 12, right: 4),
        decoration: BoxDecoration(
          color: _c(VectorColor.bg2),
          borderRadius: BorderRadius.circular(7),
          border: Border.all(
            color: _c(node.hasFocus ? VectorColor.accent : VectorColor.stroke2),
          ),
        ),
        child: field,
      ),
    );
  }

  Widget quickEntry() => fieldFrame(
    focus,
    LayoutBuilder(
      builder: (_, box) => Row(
        children: [
          VectorIcon(Icons.add, size: 17, color: _c(VectorColor.accent)),
          const SizedBox(width: 10),
          Expanded(
            child: TextField(
              key: const ValueKey('task-quick-add'),
              controller: input,
              focusNode: focus,
              onChanged: (s) => state.draft = s,
              onSubmitted: add,
              style: const TextStyle(fontSize: 14),
              decoration: const InputDecoration(
                isDense: true,
                border: InputBorder.none,
                hintText: 'Добавить задачу',
                contentPadding: EdgeInsets.zero,
              ),
            ),
          ),
          menu(
            'Куда добавить задачу',
            'в ${view.sources[state.target]}',
            view.sources,
            (id) => updateUi(() => state.target = id),
            current: state.target,
            maxWidth: box.maxWidth * .40,
          ),
          IconButton(
            tooltip: 'Добавить · Enter',
            onPressed: writing
                ? null
                : () {
                    if (input.text.trim().isEmpty) {
                      focus.requestFocus();
                    } else {
                      add(input.text);
                    }
                  },
            icon: VectorIcon(
              Icons.subdirectory_arrow_left,
              size: 17,
              color: _c(VectorColor.accent),
            ),
          ),
        ],
      ),
    ),
  );

  Widget toolbar(double width) {
    final wide = width >= 980;
    final small = width < 690;
    final filters = Semantics(
      button: true,
      expanded: state.expanded,
      child: InkWell(
        key: const ValueKey('task-filters'),
        borderRadius: BorderRadius.circular(6),
        onTap: () => updateUi(() => state.expanded = !state.expanded),
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 8),
          child: Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              Icon(
                Icons.tune,
                size: 17,
                color: _c(
                  state.expanded || state.filters > 0
                      ? VectorColor.accent
                      : VectorColor.text2,
                ),
              ),
              const SizedBox(width: 7),
              Text(
                state.filters > 0 ? 'Фильтры · ${state.filters}' : 'Фильтры',
                style: TextStyle(
                  fontSize: 13.5,
                  color: _c(
                    state.expanded || state.filters > 0
                        ? VectorColor.accent
                        : VectorColor.text2,
                  ),
                ),
              ),
            ],
          ),
        ),
      ),
    );
    String groupTitle(TaskGrouping g) =>
        state.period == TaskWindow.done && g == TaskGrouping.date
        ? 'Сначала новые'
        : g.title;
    final group = menu(
      'Группировка',
      groupTitle(state.grouping),
      {for (final g in TaskGrouping.values) g: groupTitle(g)},
      (g) => filter(() => state.grouping = g),
      current: state.grouping,
      active: state.grouping != TaskGrouping.date,
    );
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        const SizedBox(height: 14),
        Row(
          children: [
            if (width >= 560)
              const WorkspaceTitle('Задачи', Icons.check_circle_outline)
            else
              const Text(
                'Задачи',
                style: TextStyle(fontSize: 22, fontWeight: FontWeight.w700),
              ),
            SizedBox(width: wide ? 24 : 12),
            // Keep space for the heading, gaps and an editable search field.
            owners(wide && width >= inlineToolsWidth + 400),
            if (!small) ...[
              const SizedBox(width: 16),
              Expanded(
                child: Align(
                  alignment: Alignment.centerRight,
                  child: ConstrainedBox(
                    constraints: const BoxConstraints(maxWidth: 258),
                    child: searchBox(),
                  ),
                ),
              ),
              const SizedBox(width: 8),
              filters,
              if (wide) group,
            ],
          ],
        ),
        if (small) ...[
          const SizedBox(height: 8),
          Row(
            children: [
              Expanded(child: searchBox()),
              filters,
            ],
          ),
        ],
        if (state.expanded) ...[const SizedBox(height: 6), filterBar()],
        const SizedBox(height: 5),
        // Keep hover and press repaints inside the period strip.
        RepaintBoundary(
          child: Material(
            color: _c(VectorColor.bg1),
            child: DecoratedBox(
              decoration: BoxDecoration(
                border: Border(
                  bottom: BorderSide(color: _c(VectorColor.stroke2)),
                ),
              ),
              child: Row(
                children: [
                  Expanded(
                    child: Wrap(
                      crossAxisAlignment: WrapCrossAlignment.center,
                      spacing: width >= roomyPeriodsWidth ? 12 : 4,
                      children: [
                        for (final p in TaskWindow.values)
                          periodButton(p, width < roomyPeriodsWidth),
                      ],
                    ),
                  ),
                  VectorViewToggle(
                    first: 'Список',
                    second: 'Плашки',
                    icons: (
                      Icons.view_headline_rounded,
                      Icons.view_agenda_outlined,
                    ),
                    showSecond: _tiles,
                    onChanged: (value) {
                      updateUi(() => state.tiles = value);
                      if (context.appearance.separateTasks ||
                          context.appearance.explicitList) {
                        context
                            .changeLook((v) => v.copyWith(separateTasks: value))
                            .catchError((Object error) {
                              if (mounted) {
                                ScaffoldMessenger.of(context).showSnackBar(
                                  const SnackBar(
                                    content: Text(
                                      'Не удалось сохранить вид списка',
                                    ),
                                  ),
                                );
                              }
                            });
                      }
                    },
                  ),
                ],
              ),
            ),
          ),
        ),
        const SizedBox(height: 10),
        if (wide)
          quickEntry()
        else
          Row(
            children: [
              Expanded(child: quickEntry()),
              const SizedBox(width: 6),
              if (width >= 425) group,
            ],
          ),
        if (width < 425) Align(alignment: Alignment.centerRight, child: group),
        const SizedBox(height: 3),
      ],
    );
  }
}
