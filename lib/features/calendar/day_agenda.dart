part of 'events_page.dart';

/// Full-height alternative to the compact selected-day preview. The calendar
/// owns both the active date and the lists already filtered for this workspace.
class _DayAgenda extends StatefulWidget {
  const _DayAgenda({
    super.key,
    required this.date,
    required this.view,
    required this.remember,
    required this.add,
    required this.events,
    required this.tasks,
    required this.source,
    required this.entry,
    required this.choose,
    required this.close,
    required this.tools,
  });
  final String date;
  final CalendarDayView view;
  final VoidCallback remember, add;
  final List<JsonObject> events, tasks;
  final String Function(JsonObject, bool) source;
  final Widget Function(JsonObject, bool, FocusNode?) entry;
  final ValueChanged<String> choose;
  final VoidCallback close;
  final List<Widget> tools;
  @override
  State<_DayAgenda> createState() => _DayAgendaState();
}

class _DayAgendaState extends State<_DayAgenda> {
  late final search = TextEditingController(text: widget.view.query);
  final input = FocusNode();
  final firstResult = FocusNode(debugLabel: 'First day result');

  void focusResult() {
    if (!scroll.hasClients) return;
    scroll.jumpTo(0);
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted && firstResult.context != null) firstResult.requestFocus();
    });
  }

  late final ScrollController scroll =
      ScrollController(
        initialScrollOffset: widget.view.offset,
        keepScrollOffset: false,
      )..addListener(() {
        if (scroll.hasClients && widget.view.expanded) {
          widget.view.offset = scroll.offset;
        }
      });
  int get filter => widget.view.filter;

  void showCreated() {
    search.clear();
    refresh(0);
  }

  @override
  void didUpdateWidget(_DayAgenda oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.date != widget.date) {
      widget.view.offset = 0;
      if (scroll.hasClients) scroll.jumpTo(0);
    }
  }

  @override
  void dispose() {
    input.dispose();
    firstResult.dispose();
    search.dispose();
    scroll.dispose();
    super.dispose();
  }

  void refresh([int? next]) {
    if (scroll.hasClients) scroll.jumpTo(0);
    final changed = next != null && next != filter;
    setState(() {
      widget.view
        ..query = search.text
        ..offset = 0
        ..filter = next ?? filter;
    });
    if (changed) widget.remember();
  }

  void escape() {
    if (search.text.isNotEmpty) {
      search.clear();
      refresh();
      return;
    }
    widget.close();
  }

  @override
  Widget build(BuildContext context) {
    final c = context.appearance.color;
    final query = search.text.trim().toLowerCase();
    final rows = <({JsonObject row, bool event, int section})>[];
    final counts = [0, 0, 0, 0];
    void collect(JsonObject item, bool event) {
      final group = event
          ? 1
          : item['status'] == 'done' || item['done'] == true
          ? 3
          : 2;
      if (query.isNotEmpty &&
          !'${item['title']} ${widget.source(item, event)} ${item['time'] ?? ''}'
              .toLowerCase()
              .contains(query)) {
        return;
      }
      counts[0]++;
      counts[group]++;
      if (filter == 0 || group == filter) {
        rows.add((row: item, event: event, section: group));
      }
    }

    for (final e in widget.events) {
      collect(e, true);
    }
    // Completed tasks can interleave by priority. Keep one section per kind.
    bool done(JsonObject task) =>
        task['done'] == true || task['status'] == 'done';
    for (final t in widget.tasks) {
      if (!done(t)) collect(t, false);
    }
    for (final t in widget.tasks) {
      if (done(t)) collect(t, false);
    }
    const labels = ['Все', 'События', 'Сроки', 'Готово'];
    const headers = ['', 'События', 'Сроки задач', 'Выполнено'];
    return CallbackShortcuts(
      bindings: {
        const SingleActivator(LogicalKeyboardKey.escape): escape,
        const SingleActivator(
          LogicalKeyboardKey.enter,
          control: true,
          includeRepeats: false,
        ): widget.add,
        const SingleActivator(LogicalKeyboardKey.keyF, control: true):
            input.requestFocus,
      },
      child: Focus(
        autofocus: true,
        child: Center(
          child: ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 980),
            child: LayoutBuilder(
              builder: (_, box) {
                final slim = box.maxWidth < 680 || box.maxHeight < 440;
                return Padding(
                  padding: EdgeInsets.all(slim ? 8 : 18),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      Row(
                        children: [
                          IconButton(
                            key: const ValueKey('agenda-back'),
                            tooltip: 'К календарю · Esc',
                            onPressed: widget.close,
                            icon: const VectorIcon(Icons.arrow_back, size: 19),
                          ),
                          const SizedBox(width: 8),
                          Expanded(
                            child: Text(
                              shortCalendarDate(widget.date, ''),
                              style: TextStyle(
                                fontSize: slim ? 17 : 21,
                                fontWeight: FontWeight.w600,
                              ),
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                            ),
                          ),
                          for (final d in [-1, 1])
                            IconButton(
                              tooltip: d < 0
                                  ? 'Предыдущий день'
                                  : 'Следующий день',
                              onPressed: () {
                                refresh();
                                widget.choose(shiftCalendarDay(widget.date, d));
                              },
                              icon: VectorIcon(
                                d < 0
                                    ? Icons.chevron_left
                                    : Icons.chevron_right,
                                size: 18,
                              ),
                            ),
                          if (!slim) ...widget.tools,
                        ],
                      ),
                      const SizedBox(height: 6),
                      Row(
                        children: [
                          Expanded(
                            child: TextField(
                              key: const ValueKey('agenda-query'),
                              focusNode: input,
                              controller: search,
                              onChanged: (_) => refresh(),
                              textInputAction: TextInputAction.search,
                              onEditingComplete: focusResult,
                              decoration: InputDecoration(
                                isDense: true,
                                hintText: slim
                                    ? 'Поиск за день'
                                    : 'Название, проект или время',
                                prefixIconConstraints:
                                    const BoxConstraints.tightFor(
                                      width: 30,
                                      height: 20,
                                    ),
                                prefixIcon: const Center(
                                  child: VectorIcon(Icons.search, size: 17),
                                ),
                                suffixIcon: search.text.isEmpty
                                    ? null
                                    : IconButton(
                                        tooltip: 'Очистить поиск',
                                        onPressed: escape,
                                        icon: const VectorIcon(
                                          Icons.close,
                                          size: 16,
                                        ),
                                      ),
                              ),
                            ),
                          ),
                          if (slim) ...widget.tools,
                        ],
                      ),
                      const SizedBox(height: 6),
                      SingleChildScrollView(
                        scrollDirection: Axis.horizontal,
                        child: Row(
                          children: [
                            for (final (i, label) in labels.indexed)
                              Semantics(
                                selected: filter == i,
                                child: TextButton(
                                  key: ValueKey('agenda-filter-$i'),
                                  onPressed: () => refresh(i),
                                  style: vectorActionStyle(
                                    appearance: context.appearance,
                                    primary: filter == i,
                                  ),
                                  child: Text('$label  ${counts[i]}'),
                                ),
                              ),
                          ],
                        ),
                      ),
                      const Divider(height: 12),
                      Expanded(
                        child: rows.isEmpty
                            ? WorkspaceEmpty(
                                Icons.date_range_outlined,
                                query.isEmpty && filter == 0
                                    ? 'На этот день ничего не запланировано'
                                    : 'Нет совпадений',
                                action: query.isEmpty && filter == 0
                                    ? null
                                    : TextButton(
                                        onPressed: () {
                                          search.clear();
                                          refresh(0);
                                        },
                                        child: const Text('Сбросить фильтры'),
                                      ),
                              )
                            : Scrollbar(
                                controller: scroll,
                                child: ListView.builder(
                                  controller: scroll,
                                  itemCount: rows.length,
                                  padding: const EdgeInsets.only(right: 10),
                                  itemBuilder: (_, i) {
                                    final x = rows[i];
                                    return Column(
                                      crossAxisAlignment:
                                          CrossAxisAlignment.stretch,
                                      children: [
                                        if (filter == 0 &&
                                            (i == 0 ||
                                                rows[i - 1].section !=
                                                    x.section))
                                          Padding(
                                            padding: const EdgeInsets.fromLTRB(
                                              5,
                                              10,
                                              0,
                                              4,
                                            ),
                                            child: Text(
                                              headers[x.section],
                                              style: TextStyle(
                                                fontSize: 13,
                                                fontWeight: FontWeight.w600,
                                                color: c(VectorColor.accent),
                                              ),
                                            ),
                                          ),
                                        widget.entry(
                                          x.row,
                                          x.event,
                                          i == 0 ? firstResult : null,
                                        ),
                                      ],
                                    );
                                  },
                                ),
                              ),
                      ),
                    ],
                  ),
                );
              },
            ),
          ),
        ),
      ),
    );
  }
}
