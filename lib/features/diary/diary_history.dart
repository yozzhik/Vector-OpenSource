part of 'diary_page.dart';

/// Only existing entries appear here. Opening the picker has no storage side effects.
class _DiaryHistory extends StatefulWidget {
  const _DiaryHistory({
    required this.draft,
    required this.today,
    required this.draftFor,
  });
  final DiaryDraft draft;
  final String today;
  final DiaryDraft? Function(String)? draftFor;
  @override
  State<_DiaryHistory> createState() => _DiaryHistoryState();
}

class _DiaryHistoryState extends State<_DiaryHistory> {
  static const extent = 56.0;
  late final rows = widget.draft.entries(widget.today);
  late int selected = rows
      .indexWhere((r) => r['date'] == widget.draft.day)
      .clamp(0, rows.length);
  final scroll = ScrollController();
  Color c(VectorColor role) => context.appearance.color(role);
  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted) reveal();
    });
  }

  @override
  void dispose() {
    scroll.dispose();
    super.dispose();
  }

  void reveal() {
    if (!scroll.hasClients) return;
    final p = scroll.position;
    final y = selected * extent;
    if (y < p.pixels) {
      scroll.jumpTo(y);
    } else if (y + extent > p.pixels + p.viewportDimension) {
      scroll.jumpTo(y + extent - p.viewportDimension);
    }
  }

  void move(int delta) {
    if (rows.isEmpty) return;
    setState(() => selected = (selected + delta).clamp(0, rows.length - 1));
    reveal();
  }

  void choose(int i) {
    if (rows.isNotEmpty) Navigator.pop(context, rows[i]['date']);
  }

  @override
  Widget build(BuildContext context) {
    return Dialog(
      insetPadding: const EdgeInsets.symmetric(horizontal: 20, vertical: 32),
      backgroundColor: c(VectorColor.bg1),
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(9),
        side: BorderSide(color: c(VectorColor.stroke2)),
      ),
      child: CallbackShortcuts(
        bindings: {
          const SingleActivator(LogicalKeyboardKey.arrowDown): () => move(1),
          const SingleActivator(LogicalKeyboardKey.arrowUp): () => move(-1),
          const SingleActivator(LogicalKeyboardKey.enter): () =>
              choose(selected),
          const SingleActivator(LogicalKeyboardKey.numpadEnter): () =>
              choose(selected),
        },
        child: Focus(
          autofocus: true,
          child: SizedBox(
            width: 560,
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                Padding(
                  padding: const EdgeInsets.fromLTRB(18, 8, 6, 8),
                  child: Row(
                    children: [
                      VectorIcon(
                        Icons.history,
                        size: 18,
                        color: c(VectorColor.accent),
                      ),
                      const SizedBox(width: 10),
                      const Expanded(
                        child: Text(
                          'Записи дневника',
                          style: TextStyle(
                            fontSize: 16,
                            fontWeight: FontWeight.w600,
                          ),
                        ),
                      ),
                      Text(
                        'Ctrl+J',
                        style: TextStyle(
                          fontSize: 12,
                          color: c(VectorColor.text3),
                        ),
                      ),
                      IconButton(
                        tooltip: 'Закрыть',
                        onPressed: () => Navigator.pop(context),
                        icon: const VectorIcon(Icons.close, size: 16),
                      ),
                    ],
                  ),
                ),
                Divider(height: 1, color: c(VectorColor.stroke2)),
                if (rows.isEmpty)
                  const Padding(
                    padding: EdgeInsets.all(28),
                    child: Text(
                      'Здесь появятся дни, в которые вы сделали запись.',
                    ),
                  )
                else
                  Flexible(
                    child: SizedBox(
                      height: extent * rows.length.clamp(1, 8),
                      child: ListView.builder(
                        controller: scroll,
                        padding: EdgeInsets.zero,
                        itemExtent: extent,
                        itemCount: rows.length,
                        itemBuilder: (_, i) => row(i),
                      ),
                    ),
                  ),
                const SizedBox(height: 6),
              ],
            ),
          ),
        ),
      ),
    );
  }

  Widget row(int i) {
    final item = rows[i];
    final day = item['date'] as String;
    if (!widget.draft._inSpace ||
        item['ownerId'] != 'me' ||
        !DiaryDraft._visible(item)) {
      return const SizedBox.shrink();
    }
    final date = DateTime.parse('${day}T00:00:00Z');
    final active = day == widget.draft.day;
    final text = item['body'] as String;
    final first = text
        .substring(0, text.length.clamp(0, 160))
        .trim()
        .split('\n')
        .first;
    final extra = first.isEmpty
        ? DiaryDraft._children(item)?.where(DiaryDraft._visible).firstOrNull
        : null;
    final preview = extra == null ? first : _caption(extra);
    final draft = widget.draftFor?.call(day);
    return Semantics(
      selected: i == selected,
      child: InkWell(
        key: ValueKey('diary-day-$day'),
        onTap: () => choose(i),
        onFocusChange: (focused) {
          if (focused) setState(() => selected = i);
        },
        child: Ink(
          padding: const EdgeInsets.symmetric(horizontal: 18),
          color: i == selected ? c(VectorColor.accentSoft) : null,
          child: Row(
            children: [
              SizedBox(
                width: 122,
                child: Align(
                  alignment: Alignment.centerLeft,
                  child: FittedBox(
                    fit: BoxFit.scaleDown,
                    child: Column(
                      mainAxisSize: MainAxisSize.min,
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          shortCalendarDate(day, ''),
                          style: TextStyle(
                            color: c(
                              active ? VectorColor.accent : VectorColor.text1,
                            ),
                            fontWeight: FontWeight.w600,
                            fontSize: 13,
                          ),
                        ),
                        Text(
                          day == widget.today
                              ? 'Сегодня'
                              : _DiaryPageState.weekdays[date.weekday - 1],
                          style: TextStyle(
                            color: c(VectorColor.text2),
                            fontSize: 12,
                          ),
                        ),
                      ],
                    ),
                  ),
                ),
              ),
              Expanded(
                child: Text(
                  preview.isEmpty ? 'Пустая запись' : preview,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(fontSize: 13, color: c(VectorColor.text2)),
                ),
              ),
              if (draft != null)
                ListenableBuilder(
                  listenable: draft,
                  builder: (_, _) => draft.dirty
                      ? Padding(
                          padding: const EdgeInsets.only(left: 8),
                          child: Text(
                            draft.failed ? 'Не сохранено' : 'Черновик',
                            style: TextStyle(
                              color: c(
                                draft.failed
                                    ? VectorColor.danger
                                    : VectorColor.accent,
                              ),
                              fontSize: 12,
                            ),
                          ),
                        )
                      : const SizedBox.shrink(),
                ),
              if (active)
                Padding(
                  padding: const EdgeInsets.only(left: 8),
                  child: VectorIcon(
                    Icons.check,
                    size: 16,
                    color: c(VectorColor.accent),
                  ),
                ),
            ],
          ),
        ),
      ),
    );
  }
}
