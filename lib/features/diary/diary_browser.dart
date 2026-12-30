part of 'diary_page.dart';

/// Retain identities, not a second copy of the diary or its files.
typedef _Entry = ({JsonObject? day, JsonObject? child});

class _DiaryBrowser extends StatefulWidget {
  const _DiaryBrowser({
    super.key,
    required this.draft,
    required this.root,
    required this.today,
    required this.ascending,
    required this.sort,
    required this.onChoose,
    required this.search,
    required this.focus,
    required this.exit,
    required this.draftFor,
  });
  final DiaryDraft draft;
  final bool root, ascending;
  final String today;
  final VoidCallback sort, exit;
  final ValueChanged<_Entry> onChoose;
  final FocusNode search, focus;
  final DiaryDraft? Function(String)? draftFor;
  @override
  State<_DiaryBrowser> createState() => _DiaryBrowserState();
}

class _DiaryBrowserState extends State<_DiaryBrowser> {
  final query = TextEditingController();
  JsonObject? _lastSelected;
  @override
  void didUpdateWidget(_DiaryBrowser oldWidget) {
    super.didUpdateWidget(oldWidget);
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

  @override
  void dispose() {
    query.dispose();
    super.dispose();
  }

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

    if (root) {
      final days = draft.entries(widget.today);
      for (final day in widget.ascending ? days.reversed : days) {
        collect(day);
      }
    } else {
      collect(draft._note);
      if (draft._pending != null &&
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

  Widget row(_Entry item, String needle) {
    final child = item.child;
    final day = item.day?['date'] as String? ?? draft.day;
    final active = day == draft.day && identical(draft._selected, child);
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
    return Semantics(
      selected: active,
      child: Material(
        color: active ? c(VectorColor.accentSoft) : Colors.transparent,
        borderRadius: BorderRadius.circular(6),
        child: InkWell(
          key: ValueKey('diary-item-$day-${child?['id'] ?? 'main'}'),
          onTap: () => widget.onChoose(item),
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
                        Text(
                          name,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: TextStyle(
                            fontSize: root ? 15 : 13,
                            fontWeight: FontWeight.w600,
                            color: c(
                              active ? VectorColor.accent : VectorColor.text1,
                            ),
                          ),
                        ),
                        if (show) ...[
                          const SizedBox(height: 3),
                          RichText(
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            text: TextSpan(
                              text: preview,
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
            key: ValueKey((needle, widget.ascending)),
            padding: const EdgeInsets.symmetric(vertical: 8),
            itemCount: entries.length,
            itemBuilder: (_, i) {
              final e = entries[i];
              if (!root || i > 0 && identical(entries[i - 1].day, e.day)) {
                return row(e, needle);
              }
              final day = e.day!['date'] as String;
              final state = widget.draftFor?.call(day);
              final title = day == widget.today
                  ? 'Сегодня  ·  ${dateLabel(day)}'
                  : dateLabel(day);
              return Column(
                children: [
                  Padding(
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
                        Expanded(child: Divider(color: c(VectorColor.stroke2))),
                        if (state?.failed == true)
                          Text(
                            ' Не сохранено',
                            style: TextStyle(color: c(VectorColor.danger)),
                          ),
                      ],
                    ),
                  ),
                  row(e, needle),
                ],
              );
            },
          );
    final search = CallbackShortcuts(
      bindings: {
        const SingleActivator(LogicalKeyboardKey.escape): () {
          if (query.text.isNotEmpty) {
            setState(query.clear);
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
        controller: query,
        onChanged: (_) => setState(() {}),
        onSubmitted: (_) {
          if (entries.isNotEmpty) {
            widget.onChoose(entries.first);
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
                    setState(query.clear);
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
          hintText: root ? 'Поиск по названию и тексту' : 'Поиск за день',
          hintStyle: TextStyle(color: c(VectorColor.text3), fontSize: 13),
        ),
      ),
    );
    final count = Text(
      '${entries.length}',
      style: TextStyle(
        fontSize: 13,
        color: c(VectorColor.text3),
        fontWeight: FontWeight.w500,
      ),
    );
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
            Expanded(child: list),
            Divider(color: c(VectorColor.stroke2)),
            if (draft.canAdd)
              Align(
                alignment: Alignment.centerLeft,
                child: _AddNote(draft: draft, focus: widget.focus),
              )
            else if (!draft._dayLocked)
              const Text('Заметки недоступны'),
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
              TextButton.icon(
                style: vectorActionStyle(appearance: context.appearance),
                onPressed: widget.exit,
                icon: const VectorIcon(Icons.chevron_left, size: 16),
                label: Text('К записи · ${dateLabel(draft.day)}'),
              ),
              const SizedBox(height: 10),
              Row(
                crossAxisAlignment: CrossAxisAlignment.baseline,
                textBaseline: TextBaseline.alphabetic,
                children: [
                  Text(
                    'Все записи',
                    style: TextStyle(
                      fontSize: 26,
                      fontWeight: FontWeight.w600,
                      color: c(VectorColor.text1),
                    ),
                  ),
                  const SizedBox(width: 12),
                  count,
                ],
              ),
              const SizedBox(height: 16),
              Row(
                children: [
                  Expanded(child: search),
                  const SizedBox(width: 12),
                  TextButton.icon(
                    style: vectorActionStyle(appearance: context.appearance),
                    onPressed: widget.sort,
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
              ),
              Expanded(child: list),
            ],
          ),
        ),
      ),
    );
  }
}
