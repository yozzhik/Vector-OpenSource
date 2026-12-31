part of 'diary_page.dart';

/// Retain identities, not a second copy of the diary or its files.
typedef _Entry = ({JsonObject? day, JsonObject? child});

/// Per live tab. Queries and result positions never enter local-tabs.json.
class DiarySearchHistory {
  TextEditingValue _query = TextEditingValue.empty;
  double _offset = 0;
  ({String date, String? id})? _hit;
  void _clear() {
    _query = TextEditingValue.empty;
    _offset = 0;
    _hit = null;
  }
}

class _DiaryBrowser extends StatefulWidget {
  const _DiaryBrowser({
    super.key,
    required this.draft,
    required this.root,
    required this.trail,
    required this.onToday,
    required this.today,
    required this.ascending,
    required this.sort,
    required this.onChoose,
    required this.search,
    required this.query,
    required this.focus,
    required this.exit,
    required this.draftFor,
    required this.onCalendar,
    required this.dayOnly,
    required this.scope,
  });
  final DiaryDraft draft;
  final DiarySearchHistory trail;
  final VoidCallback onToday;
  final bool root, ascending, dayOnly;
  final VoidCallback scope;
  final ValueChanged<String>? onCalendar;
  final String today;
  final VoidCallback sort, exit;
  final ValueChanged<_Entry> onChoose;
  final FocusNode search, focus;
  final TextEditingController query;
  final DiaryDraft? Function(String)? draftFor;
  @override
  State<_DiaryBrowser> createState() => _DiaryBrowserState();
}

class _DiaryBrowserState extends State<_DiaryBrowser> {
  TextEditingController get query => widget.query;
  int _cursor = 0;
  bool _navigating = false;
  final _anchor = GlobalKey();
  bool get _history => root && !widget.dayOnly;
  late final _scroll = ScrollController(
    keepScrollOffset: false,
    initialScrollOffset: _history ? widget.trail._offset : 0,
  );
  bool _restore = true;
  _Entry? _sortAnchor;
  List<_Entry> _shown = const [];

  @override
  void dispose() {
    _scroll.dispose();
    super.dispose();
  }

  void _choose(_Entry item) {
    if (_history) {
      widget.trail
        .._offset = _scroll.hasClients ? _scroll.offset : 0
        .._hit = (
          date: item.day!['date'] as String,
          id: item.child?['id'] as String?,
        );
    }
    widget.onChoose(item);
  }

  void _reset() {
    if (_history) widget.trail._clear();
    if (_scroll.hasClients) _scroll.jumpTo(0);
    _cursor = 0;
    _navigating = false;
  }

  // Root results have two known extents. A jump to a distant match after
  // reversing the dates must work even when its row has never been built.
  double get _rowHeight =>
      (MediaQuery.textScalerOf(context).scale(15) * 2.8 + 18).clamp(
        60.0,
        double.infinity,
      );
  bool _header(List<_Entry> entries, int i) =>
      root && (i == 0 || !identical(entries[i - 1].day, entries[i].day));

  void _sort() {
    // When the user has scrolled past the keyboard cursor, anchor the
    // visible page instead of jumping to an offscreen first match.
    if (_scroll.hasClients && _scroll.offset > 0 && _shown.isNotEmpty) {
      final height = _rowHeight;
      final top = _scroll.offset,
          bottom = top + _scroll.position.viewportDimension;
      var start = 8.0;
      int? first;
      for (int i = 0; i < _shown.length && start < bottom; i++) {
        if (_header(_shown, i)) start += 48;
        if (start + height > top && start < bottom) {
          first ??= i;
          if (i == _cursor && (_navigating || query.text.isNotEmpty)) {
            first = i;
            break;
          }
        }
        start += height;
      }
      if (first != null) {
        _cursor = first;
        _navigating = true;
      }
    }
    widget.sort();
  }

  void _reveal(List<_Entry> entries, int index) {
    final height = _rowHeight;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted || !_scroll.hasClients || index != _cursor) return;
      final ctx = _anchor.currentContext;
      if (ctx != null) {
        Scrollable.ensureVisible(ctx, alignment: .45);
      } else if (root) {
        double offset = 8 + height * index;
        for (int i = 0; i < index; i++) {
          if (_header(entries, i)) offset += 48;
        }
        _scroll.jumpTo(offset.clamp(0, _scroll.position.maxScrollExtent));
      }
    });
  }

  void _step(int delta, List<_Entry> items) {
    if (items.isEmpty) return;
    setState(() {
      _navigating = true;
      _cursor = (_cursor + delta).clamp(0, items.length - 1);
    });
    _reveal(items, _cursor);
  }

  Future<void> _menu(_Entry item, Offset position) async {
    final day = item.day?['date'] as String? ?? draft.day;
    final action = await actionMenu(context, position, {
      'open': 'Открыть запись',
      if (widget.onCalendar != null) 'date': 'Календарь · ${dateLabel(day)}',
    });
    if (!mounted || action == null || !draft.available) return;
    if (action == 'open') {
      _choose(item);
      return;
    }
    if (day == draft.day || draft.entries(widget.today).contains(item.day)) {
      widget.onCalendar?.call(day);
    }
  }

  JsonObject? _lastSelected;
  @override
  void didUpdateWidget(_DiaryBrowser oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (widget.ascending != oldWidget.ascending &&
        _shown.isNotEmpty &&
        (_navigating || query.text.isNotEmpty)) {
      _sortAnchor = _shown[_cursor];
    }
    if (widget.dayOnly != oldWidget.dayOnly) {
      _cursor = 0;
      _navigating = false;
    }
    if (!root &&
        _lastSelected != draft._selected &&
        draft._selected == draft._pending &&
        draft._pending != null) {
      query.clear();
    }
    _lastSelected = draft._selected;
  }

  Color c(VectorColor role) => context.appearance.color(role);
  bool get root => widget.root;
  DiaryDraft get draft => widget.draft;

  List<_Entry> matches(String needle) {
    final results = <_Entry>[];
    if (!draft.available) return results;
    void append(JsonObject? parent, JsonObject? child) {
      final row = child ?? parent;
      final body = row?['body'] as String? ?? '';
      // A parent created only to hold extra notes is not a blank journal entry.
      if (root &&
          child == null &&
          body.trim().isEmpty &&
          row?[DiaryFile.field] == null) {
        return;
      }
      if (needle.isNotEmpty &&
          !(child == null
                  ? 'запись дня'
                  : (child['title'] as String).toLowerCase())
              .contains(needle) &&
          !body.toLowerCase().contains(needle)) {
        return;
      }
      results.add((day: parent, child: child));
    }

    void collect(JsonObject? day) {
      append(day, null);
      for (final child in DiaryDraft._children(day) ?? const <JsonObject>[]) {
        if (DiaryDraft._visible(child)) append(day, child);
      }
    }

    if (root && !widget.dayOnly) {
      final days = draft.entries(widget.today);
      for (final day in widget.ascending ? days.reversed : days) {
        collect(day);
      }
    } else {
      collect(draft._note);
      if (!root &&
          draft._pending != null &&
          identical(draft._pending, draft._selected)) {
        append(draft._note, draft._pending);
      }
    }
    return results;
  }

  String dateLabel(String iso) {
    final d = DateTime.parse(iso);
    return '${d.day} ${_DiaryPageState.months[d.month - 1]} ${d.year}';
  }

  Widget row(_Entry item, String needle, int index) {
    final child = item.child;
    final day = item.day?['date'] as String? ?? draft.day;
    final pointer =
        (_navigating || needle.isNotEmpty) && widget.search.hasFocus;
    final active = pointer
        ? index == _cursor
        : day == draft.day && identical(draft._selected, child);
    final name = child == null ? 'Запись дня' : _caption(child);
    final body = (child ?? item.day)?['body'] as String? ?? '';
    final start = needle.isEmpty
        ? 0
        : (body.toLowerCase().indexOf(needle) - 18).clamp(0, body.length);
    final preview =
        (start > 0 ? '…' : '') +
        body
            .substring(start, (start + 180).clamp(0, body.length))
            .trim()
            .replaceAll(RegExp(r'\s+'), ' ');
    final show = preview.isNotEmpty && preview != name;
    final created = child?['created'];
    final at = created is int && created > 0 && created <= 8640000000000000
        ? DateTime.fromMillisecondsSinceEpoch(created)
        : null;
    // A backdated entry's clock is not the time of an event on that day.
    final clock = at != null && at.toIso8601String().split('T').first == day
        ? '${at.hour.toString().padLeft(2, '0')}:${at.minute.toString().padLeft(2, '0')}'
        : null;
    final attachments = (child ?? item.day)?[DiaryFile.field];
    final match = needle.isEmpty ? -1 : preview.toLowerCase().indexOf(needle);
    return Semantics(
      key: pointer && active ? _anchor : null,
      selected: active,
      child: Material(
        color: active ? c(VectorColor.accentSoft) : Colors.transparent,
        borderRadius: BorderRadius.circular(6),
        child: InkWell(
          key: ValueKey('diary-item-$day-${child?['id'] ?? 'main'}'),
          onTap: () {
            setState(() => _navigating = false);
            _choose(item);
          },
          onSecondaryTapDown: (e) => _menu(item, e.globalPosition),
          borderRadius: BorderRadius.circular(6),
          hoverColor: c(VectorColor.hover),
          focusColor: c(VectorColor.accentLine),
          child: ConstrainedBox(
            constraints: const BoxConstraints(minHeight: 46),
            child: Row(
              children: [
                Container(
                  width: 3,
                  height: 26,
                  decoration: BoxDecoration(
                    borderRadius: BorderRadius.circular(3),
                    color: active ? c(VectorColor.accent) : Colors.transparent,
                  ),
                ),
                const SizedBox(width: 10),
                if (root) ...[
                  VectorIcon(
                    child == null
                        ? Icons.calendar_month_outlined
                        : Icons.description_outlined,
                    size: 16,
                    color: c(active ? VectorColor.accent : VectorColor.text3),
                  ),
                  const SizedBox(width: 12),
                ],
                Expanded(
                  child: Padding(
                    padding: const EdgeInsets.symmetric(vertical: 8),
                    child: Column(
                      mainAxisSize: MainAxisSize.min,
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Row(
                          children: [
                            Expanded(
                              child: Text(
                                name,
                                maxLines: 1,
                                overflow: TextOverflow.ellipsis,
                                style: TextStyle(
                                  fontSize: root ? 15 : 13,
                                  fontWeight: FontWeight.w600,
                                  color: c(
                                    active
                                        ? VectorColor.accent
                                        : VectorColor.text1,
                                  ),
                                ),
                              ),
                            ),
                            if (attachments is List && attachments.isNotEmpty)
                              Padding(
                                padding: const EdgeInsets.only(left: 4),
                                child: Tooltip(
                                  message: 'Есть вложения',
                                  child: VectorIcon(
                                    Icons.attach_file,
                                    size: 14,
                                    color: c(VectorColor.text2),
                                  ),
                                ),
                              ),
                            if (clock != null)
                              Padding(
                                padding: const EdgeInsets.only(left: 6),
                                child: Tooltip(
                                  message: 'Создано в $clock',
                                  child: Text(
                                    clock,
                                    style: TextStyle(
                                      fontSize: 11,
                                      color: c(VectorColor.text3),
                                    ),
                                  ),
                                ),
                              ),
                          ],
                        ),
                        if (show) ...[
                          const SizedBox(height: 3),
                          RichText(
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            text: TextSpan(
                              children:
                                  match < 0 ||
                                      match + needle.length > preview.length
                                  ? [TextSpan(text: preview)]
                                  : [
                                      TextSpan(
                                        text: preview.substring(0, match),
                                      ),
                                      TextSpan(
                                        text: preview.substring(
                                          match,
                                          match + needle.length,
                                        ),
                                        style: TextStyle(
                                          color: c(VectorColor.accent),
                                          fontWeight: FontWeight.w600,
                                        ),
                                      ),
                                      TextSpan(
                                        text: preview.substring(
                                          match + needle.length,
                                        ),
                                      ),
                                    ],
                              style: TextStyle(
                                fontFamily: DefaultTextStyle.of(context)
                                    .style
                                    .fontFamily,
                                fontSize: root ? 13 : 12,
                                color: c(VectorColor.text3),
                              ),
                            ),
                          ),
                        ],
                      ],
                    ),
                  ),
                ),
                const SizedBox(width: 10),
              ],
            ),
          ),
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    if (!draft.available) return const Center(child: Text('Записи недоступны'));
    final needle = query.text.trim().toLowerCase();
    final entries = matches(needle);
    _shown = entries;
    if (_restore && _history && widget.trail._hit != null) {
      final hit = widget.trail._hit!;
      final index = entries.indexWhere(
        (e) => e.day?['date'] == hit.date && e.child?['id'] == hit.id,
      );
      if (index >= 0) {
        _cursor = index;
        _navigating = true;
      }
    }
    _restore = false;
    if (_sortAnchor case final previous?) {
      _sortAnchor = null;
      final index = entries.indexOf(previous);
      if (index >= 0) {
        _cursor = index;
        _navigating = true;
        _reveal(entries, index);
      }
    }
    if (_cursor >= entries.length) _cursor = 0;
    final rowHeight = _rowHeight;
    final yesterday = DateTime.parse('${widget.today}T00:00:00Z')
        .subtract(const Duration(days: 1))
        .toIso8601String()
        .substring(0, 10);
    final list = entries.isEmpty
        ? Center(
            child: Text(
              needle.isNotEmpty
                  ? 'Ничего не найдено'
                  : 'Здесь появятся записи дневника',
              textAlign: TextAlign.center,
              style: TextStyle(color: c(VectorColor.text3)),
            ),
          )
        : ListView.builder(
            controller: _scroll,
            itemExtentBuilder: root
                ? (i, _) => i >= entries.length
                      ? null
                      : rowHeight + (_header(entries, i) ? 48 : 0)
                : null,
            padding: const EdgeInsets.symmetric(vertical: 8),
            itemCount: entries.length,
            itemBuilder: (_, i) {
              final e = entries[i];
              if (!_header(entries, i)) {
                return row(e, needle, i);
              }
              final day = e.day?['date'] as String? ?? draft.day;
              final state = widget.draftFor?.call(day);
              final title = day == widget.today
                  ? 'Сегодня  ·  ${dateLabel(day)}'
                  : day == yesterday
                  ? 'Вчера  ·  ${dateLabel(day)}'
                  : dateLabel(day);
              return Column(
                children: [
                  SizedBox(
                    height: 48,
                    child: Padding(
                      padding: const EdgeInsets.fromLTRB(2, 14, 2, 6),
                      child: Row(
                        children: [
                          Text(
                            title,
                            style: TextStyle(
                              color: c(VectorColor.accent),
                              fontWeight: FontWeight.w600,
                              fontSize: 13,
                            ),
                          ),
                          const SizedBox(width: 12),
                          Expanded(
                            child: Divider(color: c(VectorColor.stroke2)),
                          ),
                          if (widget.onCalendar != null)
                            IconButton(
                              key: ValueKey('diary-calendar:$day'),
                              tooltip: 'В календарь · ${dateLabel(day)}',
                              onPressed: () => widget.onCalendar!(day),
                              visualDensity: VisualDensity.compact,
                              constraints: const BoxConstraints.tightFor(
                                width: 30,
                                height: 28,
                              ),
                              padding: EdgeInsets.zero,
                              icon: VectorIcon(
                                Icons.calendar_month_outlined,
                                size: 16,
                                color: c(VectorColor.text2),
                              ),
                            ),
                          if (state?.failed == true)
                            Text(
                              ' Не сохранено',
                              style: TextStyle(color: c(VectorColor.danger)),
                            ),
                        ],
                      ),
                    ),
                  ),
                  Expanded(child: row(e, needle, i)),
                ],
              );
            },
          );
    final search = CallbackShortcuts(
      bindings: {
        const SingleActivator(LogicalKeyboardKey.arrowDown): () =>
            _step(1, entries),
        const SingleActivator(LogicalKeyboardKey.arrowUp): () =>
            _step(-1, entries),
        const SingleActivator(LogicalKeyboardKey.escape): () {
          if (query.text.isNotEmpty) {
            setState(() {
              _reset();
              query.clear();
            });
          } else if (root) {
            widget.exit();
          } else {
            widget.focus.requestFocus();
          }
        },
      },
      child: TextField(
        key: const ValueKey('diary-search'),
        focusNode: widget.search,
        selectAllOnFocus: false,
        controller: query,
        onChanged: (_) => setState(_reset),
        onSubmitted: (_) {
          if (entries.isNotEmpty) {
            _navigating = false;
            _choose(entries[_cursor]);
          } else {
            widget.search.requestFocus();
          }
        },
        style: TextStyle(color: c(VectorColor.text1), fontSize: 13),
        cursorColor: c(VectorColor.accent),
        decoration: InputDecoration(
          isDense: true,
          filled: true,
          fillColor: c(VectorColor.bg3),
          prefixIcon: VectorIcon(
            Icons.search,
            size: 16,
            color: c(VectorColor.text3),
          ),
          prefixIconConstraints: const BoxConstraints(minWidth: 34),
          suffixIconConstraints: const BoxConstraints(
            minWidth: 32,
            maxHeight: 34,
          ),
          suffixIcon: query.text.isEmpty
              ? null
              : IconButton(
                  tooltip: 'Очистить поиск',
                  onPressed: () {
                    setState(() {
                      _reset();
                      query.clear();
                    });
                    widget.search.requestFocus();
                  },
                  icon: const VectorIcon(Icons.close, size: 15),
                ),
          contentPadding: const EdgeInsets.symmetric(
            vertical: 10,
            horizontal: 8,
          ),
          enabledBorder: OutlineInputBorder(
            borderRadius: BorderRadius.circular(6),
            borderSide: BorderSide(color: c(VectorColor.stroke2)),
          ),
          focusedBorder: OutlineInputBorder(
            borderRadius: BorderRadius.circular(6),
            borderSide: BorderSide(color: c(VectorColor.accent)),
          ),
          hintText: root && !widget.dayOnly
              ? 'Поиск по названию и тексту'
              : 'Поиск за день',
          hintStyle: TextStyle(color: c(VectorColor.text3), fontSize: 13),
        ),
      ),
    );
    final count = WorkCount(entries.length);
    if (!root) {
      return Padding(
        padding: const EdgeInsets.fromLTRB(9, 0, 9, 10),
        child: Column(
          children: [
            Divider(height: 1, color: c(VectorColor.stroke2)),
            Padding(
              padding: const EdgeInsets.fromLTRB(5, 15, 6, 12),
              child: Row(
                children: [
                  Expanded(
                    child: Text(
                      'Заметки дня',
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: TextStyle(
                        color: c(VectorColor.text1),
                        fontSize: 15,
                        fontWeight: FontWeight.w600,
                      ),
                    ),
                  ),
                  count,
                ],
              ),
            ),
            search,
            const SizedBox(height: 6),
            if (draft.canAdd)
              Align(
                alignment: Alignment.centerLeft,
                child: _AddNote(
                  draft: draft,
                  focus: widget.focus,
                  today: widget.today,
                ),
              )
            else if (!draft._dayLocked)
              const Text('Заметки недоступны'),
            Expanded(child: list),
          ],
        ),
      );
    }
    return Align(
      alignment: Alignment.topCenter,
      child: ConstrainedBox(
        constraints: const BoxConstraints(maxWidth: 930),
        child: Padding(
          padding: const EdgeInsets.fromLTRB(24, 16, 24, 0),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Row(
                children: [
                  Flexible(
                    child: TextButton.icon(
                      style: vectorActionStyle(appearance: context.appearance),
                      onPressed: widget.exit,
                      icon: const VectorIcon(Icons.chevron_left, size: 16),
                      label: Text(
                        'К записи · ${dateLabel(draft.day)}',
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                      ),
                    ),
                  ),
                  if (draft.day != widget.today) ...[
                    const SizedBox(width: 12),
                    TextButton.icon(
                      key: const ValueKey('diary-root-today'),
                      onPressed: widget.onToday,
                      style: vectorActionStyle(appearance: context.appearance),
                      icon: VectorIcon(
                        Icons.today_outlined,
                        size: 16,
                        color: c(VectorColor.accent),
                      ),
                      label: const Text('Сегодня'),
                    ),
                  ],
                ],
              ),
              const SizedBox(height: 10),
              Row(
                crossAxisAlignment: CrossAxisAlignment.baseline,
                textBaseline: TextBaseline.alphabetic,
                children: [
                  Flexible(
                    child: WorkspaceTitle(
                      widget.dayOnly ? 'Заметки дня' : 'Все записи',
                      Icons.book_outlined,
                    ),
                  ),
                  const SizedBox(width: 12),
                  count,
                  const SizedBox(width: 16),
                  Tooltip(
                    message: 'Изменить область поиска',
                    child: TextButton.icon(
                      key: const ValueKey('diary-scope'),
                      style: vectorActionStyle(appearance: context.appearance),
                      onPressed: widget.scope,
                      icon: VectorIcon(
                        Icons.filter_list,
                        size: 16,
                        color: c(VectorColor.accent),
                      ),
                      label: Text(widget.dayOnly ? 'За день' : 'Вся история'),
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 12),
              Row(
                children: [
                  Expanded(child: search),
                  if (!widget.dayOnly) ...[
                    const SizedBox(width: 12),
                    TextButton.icon(
                      style: vectorActionStyle(appearance: context.appearance),
                      onPressed: _sort,
                      icon: VectorIcon(
                        widget.ascending
                            ? Icons.arrow_upward
                            : Icons.arrow_downward,
                        size: 16,
                        color: c(VectorColor.accent),
                      ),
                      label: Text(
                        widget.ascending ? 'Сначала старые' : 'Сначала новые',
                      ),
                    ),
                  ],
                ],
              ),
              Expanded(child: list),
            ],
          ),
        ),
      ),
    );
  }
}
