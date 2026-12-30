part of 'task_list_page.dart';

extension _DailyControls on TaskListPageState {
  void _selectDaily(DailyFilter filter) => _changeView(() {
    _view.filter = filter == _view.filter ? DailyFilter.all : filter;
  });

  Widget _filters({bool vertical = false}) {
    final c = context.appearance.color;
    Widget option(DailyFilter filter) {
      final selected = filter == _view.filter;
      final n = _daily.counts[filter]!;
      final (icon, role) = switch (filter) {
        DailyFilter.all => (Icons.view_headline_rounded, VectorColor.text2),
        DailyFilter.late => (Icons.schedule_outlined, VectorColor.danger),
        DailyFilter.today => (
          Icons.calendar_today_outlined,
          VectorColor.accent,
        ),
        DailyFilter.important => (Icons.flag_outlined, VectorColor.warn),
        DailyFilter.finished => (
          Icons.check_circle_outline,
          VectorColor.success,
        ),
      };
      final tone = c(n == 0 ? VectorColor.text3 : role);
      final ink = selected ? c(VectorColor.accent) : c(VectorColor.text2);
      final style = vectorActionStyle(appearance: context.appearance).copyWith(
        animationDuration: context.feedbackDuration,
        minimumSize: WidgetStatePropertyAll(
          Size(vertical ? double.infinity : 40, vertical ? 43 : 32),
        ),
        padding: WidgetStatePropertyAll(
          EdgeInsets.symmetric(horizontal: vertical ? 12 : 9),
        ),
        tapTargetSize: MaterialTapTargetSize.shrinkWrap,
        foregroundColor: WidgetStatePropertyAll(ink),
        backgroundColor: WidgetStatePropertyAll(
          selected ? c(VectorColor.accentSoft) : Colors.transparent,
        ),
      );
      return Semantics(
        selected: selected,
        child: TextButton(
          key: ValueKey('daily-filter-${filter.name}'),
          style: style,
          onPressed: () => _selectDaily(filter),
          child: vertical
              ? Row(
                  children: [
                    Icon(icon, size: 17, color: tone),
                    const SizedBox(width: 11),
                    Expanded(
                      child: Text(
                        filter.label,
                        style: TextStyle(
                          fontSize: 14,
                          fontWeight: selected
                              ? FontWeight.w600
                              : FontWeight.w500,
                        ),
                      ),
                    ),
                    Text(
                      '$n',
                      style: TextStyle(
                        fontSize: 17,
                        fontWeight: FontWeight.w700,
                        color: tone,
                      ),
                    ),
                  ],
                )
              : Text(
                  '${filter.label}  $n',
                  style: TextStyle(
                    fontSize: 13,
                    color: selected
                        ? ink
                        : filter == DailyFilter.late && n > 0
                        ? tone
                        : null,
                    fontWeight: selected ? FontWeight.w600 : FontWeight.w500,
                  ),
                ),
        ),
      );
    }

    final choices = DailyFilter.values.map(option).toList();
    return vertical
        ? Column(children: choices)
        : Wrap(spacing: 3, runSpacing: 3, children: choices);
  }

  Widget _dayPanel() {
    final c = context.appearance.color;
    final days = _daily.upcoming;
    final maximum = days.values.reduce((a, b) => a > b ? a : b);
    final today = days.keys.first;
    final now = DateTime.parse(today);
    const weekdays = ['Пн', 'Вт', 'Ср', 'Чт', 'Пт', 'Сб', 'Вс'];
    return SingleChildScrollView(
      primary: false,
      key: const ValueKey('daily-summary'),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Container(
            decoration: context.workPanel(base: VectorColor.bg1),
            padding: const EdgeInsets.fromLTRB(10, 18, 10, 10),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Padding(
                  padding: const EdgeInsets.only(left: 12, bottom: 13),
                  child: Text(
                    '${weekdays[now.weekday - 1]}, ${shortCalendarDate(today, today)}',
                    style: TextStyle(
                      fontWeight: FontWeight.w700,
                      fontSize: 19,
                      color: c(VectorColor.text1),
                    ),
                  ),
                ),
                _filters(vertical: true),
              ],
            ),
          ),
          if (maximum > 0) ...[
            const SizedBox(height: 16),
            Container(
              padding: const EdgeInsets.all(18),
              decoration: context.workPanel(base: VectorColor.bg1),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    'Сроки на 7 дней',
                    style: TextStyle(
                      fontSize: 15,
                      fontWeight: FontWeight.w600,
                      color: c(VectorColor.text1),
                    ),
                  ),
                  const SizedBox(height: 14),
                  for (final (i, entry) in days.entries.indexed)
                    Padding(
                      padding: const EdgeInsets.symmetric(vertical: 5),
                      child: Row(
                        children: [
                          SizedBox(
                            width: 68,
                            child: Text(
                              i == 0
                                  ? 'Сегодня'
                                  : i == 1
                                  ? 'Завтра'
                                  : '${weekdays[(now.weekday - 1 + i) % 7]}, ${int.parse(entry.key.substring(8))}',
                              style: TextStyle(
                                color: c(
                                  i == 0
                                      ? VectorColor.accent
                                      : VectorColor.text2,
                                ),
                                fontWeight: i == 0
                                    ? FontWeight.w600
                                    : FontWeight.w400,
                                fontSize: 12.5,
                              ),
                            ),
                          ),
                          Expanded(
                            child: ExcludeSemantics(
                              child: LinearProgressIndicator(
                                borderRadius: BorderRadius.circular(4),
                                minHeight: 6,
                                color: c(
                                  i == 0
                                      ? VectorColor.accent
                                      : VectorColor.success,
                                ),
                                value: entry.value / maximum,
                              ),
                            ),
                          ),
                          const SizedBox(width: 12),
                          Text(
                            '${entry.value}',
                            style: TextStyle(
                              color: c(VectorColor.text2),
                              fontSize: 13,
                              fontWeight: FontWeight.w600,
                            ),
                          ),
                        ],
                      ),
                    ),
                ],
              ),
            ),
          ],
        ],
      ),
    );
  }

  String get _due =>
      _view.due ??
      (_view.filter == DailyFilter.today ? taskDay(DateTime.now()) : '');
  String get _priority =>
      _view.priority ?? (_view.filter == DailyFilter.important ? 'high' : '');

  Widget _draftField(TaskField field, bool compact) {
    final isDue = field == TaskField.due;
    final value = isDue ? _due : _priority;
    final now = DateTime.now(), today = taskDay(now);
    final label = isDue
        ? value.isEmpty
              ? 'Срок'
              : value == today
              ? 'Сегодня'
              : value == taskDay(now, offset: 1)
              ? 'Завтра'
              : shortCalendarDate(value, today)
        : value.isEmpty
        ? 'Приоритет'
        : inlinePriorities[value]!;
    final tip = isDue ? 'Срок нового дела' : 'Приоритет нового дела';
    final c = context.appearance.color;
    return Builder(
      builder: (ctx) => Tooltip(
        message: '$tip · $label',
        child: TextButton(
          key: ValueKey('daily-new-${field.name}'),
          style: vectorActionStyle(appearance: context.appearance).copyWith(
            minimumSize: const WidgetStatePropertyAll(Size.square(32)),
            tapTargetSize: MaterialTapTargetSize.shrinkWrap,
            padding: const WidgetStatePropertyAll(
              EdgeInsets.symmetric(horizontal: 6),
            ),
            foregroundColor: WidgetStatePropertyAll(
              c(value.isEmpty ? VectorColor.text3 : VectorColor.accent),
            ),
          ),
          onPressed: _busy || !_canAdd
              ? null
              : () async {
                  final data = widget.store.document.data;
                  final view = _view;
                  final next = await TaskFieldMenu.pickValue(
                    ctx,
                    field,
                    value,
                    isDue ? taskDueChoices : inlinePriorities,
                  );
                  if (!mounted ||
                      next == null ||
                      !identical(data, widget.store.document.data) ||
                      !identical(view, _view) ||
                      !_canAdd) {
                    return;
                  }
                  _draftChanged(() {
                    if (isDue) {
                      _view.due = next;
                    } else {
                      _view.priority = next;
                    }
                  });
                  _checkpoint();
                  _focus.requestFocus();
                },
          child: Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              Icon(
                isDue ? Icons.calendar_today_outlined : Icons.flag_outlined,
                size: 15,
              ),
              if (!compact) ...[
                const SizedBox(width: 5),
                Text(label, style: const TextStyle(fontSize: 12.5)),
              ],
            ],
          ),
        ),
      ),
    );
  }

  Widget _composer() => LayoutBuilder(
    builder: (context, box) {
      final c = context.appearance.color;
      final compact =
          box.maxWidth < 550 || MediaQuery.textScalerOf(context).scale(13) > 16;
      return TextField(
        controller: _input,
        focusNode: _focus,
        enabled: _canAdd,
        onChanged: (text) {
          // Freeze filter defaults when typing starts. Changing the view should
          // never silently reschedule an existing draft.
          if (_view.draft.isEmpty && text.isNotEmpty) {
            _view.due = _due;
            _view.priority = _priority;
          }
          _view.draft = text;
          _checkpoint();
        },
        onSubmitted: _add,
        style: const TextStyle(fontSize: 14),
        decoration: InputDecoration(
          isDense: true,
          filled: true,
          fillColor: c(VectorColor.bg2),
          hintStyle: TextStyle(color: c(VectorColor.text3), fontSize: 13),
          hintText: !_canAdd
              ? 'Только чтение'
              : compact
              ? 'Новое дело'
              : 'Добавьте дело и нажмите Enter',
          hintMaxLines: 1,
          prefixIconConstraints: const BoxConstraints.tightFor(
            width: 38,
            height: 36,
          ),
          prefixIcon: IconButton(
            tooltip: 'Добавить дело (Ctrl+N)',
            onPressed: _busy || !_canAdd
                ? null
                : () {
                    if (_input.text.trim().isEmpty) {
                      _focus.requestFocus();
                    } else {
                      _add(_input.text);
                    }
                  },
            icon: Icon(Icons.add, size: 17, color: c(VectorColor.accent)),
          ),
          suffixIconConstraints: const BoxConstraints(minHeight: 36),
          suffixIcon: Padding(
            padding: const EdgeInsets.only(right: 5),
            child: Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                _draftField(TaskField.due, compact),
                _draftField(TaskField.priority, compact),
              ],
            ),
          ),
          contentPadding: const EdgeInsets.symmetric(vertical: 11),
          enabledBorder: OutlineInputBorder(
            borderRadius: BorderRadius.circular(9),
            borderSide: BorderSide(color: c(VectorColor.stroke2)),
          ),
          focusedBorder: OutlineInputBorder(
            borderRadius: BorderRadius.circular(9),
            borderSide: BorderSide(color: c(VectorColor.accent)),
          ),
        ),
      );
    },
  );

  Widget _nextAction(JsonObject task, double available) {
    final doing = task['status'] == 'doing';
    final label = doing ? 'Завершить' : 'Начать';
    final compact =
        available < 520 || MediaQuery.textScalerOf(context).scale(13) > 16;
    return Tooltip(
      message: '$label · ${task['title']}',
      child: TextButton(
        key: ValueKey('daily-next-${task['id']}'),
        onPressed: _busy
            ? null
            : () => _setStatus(task, doing ? 'done' : 'doing'),
        style: vectorActionStyle(appearance: context.appearance).copyWith(
          minimumSize: const WidgetStatePropertyAll(Size(30, 28)),
          padding: const WidgetStatePropertyAll(
            EdgeInsets.symmetric(horizontal: 6),
          ),
          tapTargetSize: MaterialTapTargetSize.shrinkWrap,
          foregroundColor: WidgetStatePropertyAll(
            context.appearance.color(VectorColor.accent),
          ),
          backgroundColor: WidgetStatePropertyAll(
            context.appearance.color(VectorColor.accentSoft),
          ),
        ),
        child: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            Icon(doing ? Icons.done : Icons.play_arrow_outlined, size: 16),
            if (!compact) ...[
              const SizedBox(width: 4),
              Text(label, style: const TextStyle(fontSize: 12)),
            ],
          ],
        ),
      ),
    );
  }
}
