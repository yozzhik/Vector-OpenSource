part of 'diary_page.dart';

/// Replacing a keyed EditableText while its FocusNode is already focused can
/// leave Windows without an input client. Activate the new field after layout.
void _changeEditor(FocusNode focus, VoidCallback change) {
  if (focus.hasFocus) focus.unfocus();
  change();
  WidgetsBinding.instance.addPostFrameCallback((_) {
    final ctx = focus.context;
    if (ctx != null &&
        ctx.mounted &&
        focus.canRequestFocus &&
        TickerMode.getValuesNotifier(ctx).value.enabled &&
        ModalRoute.isCurrentOf(ctx) == true) {
      focus.requestFocus();
    }
  });
}

String _caption(JsonObject note) {
  final name = (note['title'] as String).trim();
  if (name.isNotEmpty) return name;
  final text = note['body'] as String;
  final first = text
      .substring(0, text.length.clamp(0, 100))
      .trim()
      .split('\n')
      .first;
  return first.isEmpty ? 'Новая заметка' : first;
}

class _DayNotes extends StatelessWidget {
  const _DayNotes({
    required this.draft,
    required this.focus,
    required this.today,
    this.rail = false,
  });
  final bool rail;
  final String today;
  final DiaryDraft draft;
  final FocusNode focus;

  @override
  Widget build(BuildContext context) {
    final c = context.appearance.color;
    final notes = DiaryDraft._children(draft._note);
    final open = [
      ...?notes?.where(DiaryDraft._visible),
      if (draft._pending != null && draft._pending == draft._selected)
        draft._pending!,
    ];
    final archived = notes?.where((n) => n['archived'] == true).toList() ?? [];
    final selected = draft._selected;
    void choose(JsonObject? n) {
      _changeEditor(focus, () => draft.selectNote(n));
    }

    Widget tab(JsonObject? n) {
      final active = identical(n, selected);
      final name = n == null ? 'Запись дня' : _caption(n);
      return Flexible(
        child: Tooltip(
          message: name,
          child: VectorTab(
            key: ValueKey('diary-tab-${n?['id'] ?? 'main'}'),
            tint: true,
            selected: active,
            height: 34,
            onTap: () => choose(n),
            child: Text(
              name,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: TextStyle(
                fontSize: 13,
                fontWeight: active ? FontWeight.w600 : FontWeight.w500,
                color: c(active ? VectorColor.accent : VectorColor.text2),
              ),
            ),
          ),
        ),
      );
    }

    Widget menu(List<JsonObject> list, {bool restore = false}) {
      return PopupMenuButton<JsonObject>(
        popUpAnimationStyle: VectorMotion.menu(context),
        clipBehavior: Clip.antiAlias,
        tooltip: restore ? 'Вернуть из архива' : 'Все заметки дня',
        icon: VectorIcon(
          restore ? Icons.unarchive_outlined : Icons.more_horiz,
          size: 18,
        ),
        color: c(VectorColor.bg2),
        onSelected: (n) {
          if (restore) {
            _changeEditor(focus, () => draft.setArchived(n, false));
          } else {
            choose(n);
          }
        },
        itemBuilder: (_) => [
          for (final n in list)
            PopupMenuItem(
              height: 38,
              value: n,
              enabled: !restore || (!DiaryDraft._locked(n) && draft.canAdd),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                mainAxisSize: MainAxisSize.min,
                children: [
                  Text(
                    restore ? 'Вернуть · ${_caption(n)}' : _caption(n),
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: TextStyle(
                      color: c(
                        identical(selected, n)
                            ? VectorColor.accent
                            : VectorColor.text1,
                      ),
                      fontSize: 13,
                    ),
                  ),
                  if ((n['body'] as String).trim().isNotEmpty &&
                      _caption(n) != n['body'])
                    Text(
                      (n['body'] as String).trim(),
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: TextStyle(
                        fontSize: 12,
                        color: c(VectorColor.text3),
                      ),
                    ),
                ],
              ),
            ),
        ],
      );
    }

    return Row(
      mainAxisSize: rail ? MainAxisSize.min : MainAxisSize.max,
      children: [
        if (!rail)
          Expanded(
            child: Row(
              children: [
                tab(null),
                if (open.length <= 2)
                  for (final n in open) tab(n)
                else ...[tab(selected ?? open.first), menu(open)],
              ],
            ),
          ),
        if (selected != null && selected != draft._pending && !draft.readOnly)
          IconButton(
            tooltip: 'В архив дня',
            icon: const VectorIcon(Icons.archive_outlined, size: 17),
            onPressed: () {
              _changeEditor(focus, () => draft.setArchived(selected, true));
            },
          ),
        if (archived.isNotEmpty) menu(archived, restore: true),
        if (!rail && notes == null)
          const Text('Заметки недоступны')
        else if (!rail && !draft._dayLocked)
          _AddNote(draft: draft, focus: focus, today: today),
      ],
    );
  }
}

class _AddNote extends StatelessWidget {
  const _AddNote({
    required this.draft,
    required this.focus,
    required this.today,
  });
  final DiaryDraft draft;
  final FocusNode focus;
  final String today;
  @override
  Widget build(BuildContext context) {
    final c = context.appearance.color;
    final date = shortCalendarDate(draft.day, draft.day);
    final current = draft.day == today;
    return Tooltip(
      message: current
          ? 'Добавить заметку · Ctrl+Shift+N'
          : 'Добавить заметку за $date · Ctrl+Shift+N',
      child: TextButton.icon(
        key: const ValueKey('diary-add'),
        style: vectorActionStyle(appearance: context.appearance),
        onPressed: () => _changeEditor(focus, draft.addNote),
        icon: VectorIcon(Icons.add, color: c(VectorColor.accent), size: 17),
        label: Text(
          current ? 'Добавить заметку' : 'Добавить за $date',
          maxLines: 1,
          overflow: TextOverflow.ellipsis,
        ),
      ),
    );
  }
}
