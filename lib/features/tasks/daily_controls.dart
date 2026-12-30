part of 'task_list_page.dart';

extension _DailyControls on TaskListPageState {
  Widget _filters() {
    final c = context.appearance.color;
    return Wrap(
      spacing: 4,
      runSpacing: 4,
      children: [
        for (final filter in DailyFilter.values)
          Builder(
            builder: (context) {
              final selected = filter == _view.filter;
              final n = _daily.counts[filter]!;
              final tone = selected
                  ? VectorColor.accent
                  : filter == DailyFilter.late && n > 0
                  ? VectorColor.danger
                  : VectorColor.text2;
              return Semantics(
                selected: selected,
                child: TextButton(
                  key: ValueKey('daily-filter-${filter.name}'),
                  style: vectorActionStyle(appearance: context.appearance)
                      .copyWith(
                        minimumSize: const WidgetStatePropertyAll(Size(40, 30)),
                        tapTargetSize: MaterialTapTargetSize.shrinkWrap,
                        foregroundColor: WidgetStatePropertyAll(c(tone)),
                        backgroundColor: WidgetStatePropertyAll(
                          selected
                              ? c(VectorColor.accentSoft)
                              : Colors.transparent,
                        ),
                      ),
                  onPressed: () => _changeView(() {
                    _view.filter = selected ? DailyFilter.all : filter;
                  }),
                  child: Text(
                    '${filter.label}  $n',
                    style: TextStyle(
                      fontSize: 13,
                      fontWeight: selected ? FontWeight.w600 : FontWeight.w500,
                    ),
                  ),
                ),
              );
            },
          ),
      ],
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
            borderRadius: BorderRadius.circular(6),
            borderSide: BorderSide(color: c(VectorColor.stroke2)),
          ),
          focusedBorder: OutlineInputBorder(
            borderRadius: BorderRadius.circular(6),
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
