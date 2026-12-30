part of 'diary_page.dart';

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
    this.rail = false,
  });
  final bool rail;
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
      draft.selectNote(n);
      focus.requestFocus();
    }

    Widget tab(JsonObject? n) {
      final active = identical(n, selected);
      final name = n == null ? 'Запись дня' : _caption(n);
      return Flexible(
        child: Semantics(
          selected: active,
          child: Tooltip(
            message: name,
            child: DecoratedBox(
              decoration: BoxDecoration(
                border: Border(
                  bottom: BorderSide(
                    width: 2,
                    color: active ? c(VectorColor.accent) : Colors.transparent,
                  ),
                ),
              ),
              child: TextButton(
                key: ValueKey('diary-tab-${n?['id'] ?? 'main'}'),
                style: vectorActionStyle(appearance: context.appearance),
                onPressed: () => choose(n),
                child: Text(
                  name,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(
                    color: c(active ? VectorColor.accent : VectorColor.text2),
                  ),
                ),
              ),
            ),
          ),
        ),
      );
    }

    Widget menu(List<JsonObject> list, {bool restore = false}) {
      return PopupMenuButton<JsonObject>(
        tooltip: restore ? 'Вернуть из архива' : 'Все заметки дня',
        icon: VectorIcon(
          restore ? Icons.unarchive_outlined : Icons.more_horiz,
          size: 18,
        ),
        color: c(VectorColor.bg2),
        popUpAnimationStyle: MediaQuery.disableAnimationsOf(context)
            ? AnimationStyle.noAnimation
            : null,
        onSelected: (n) {
          if (restore) {
            draft.setArchived(n, false);
            focus.requestFocus();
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
              draft.setArchived(selected, true);
              focus.requestFocus();
            },
          ),
        if (archived.isNotEmpty) menu(archived, restore: true),
        if (!rail && notes == null)
          const Text('Заметки недоступны')
        else if (!rail && !draft._dayLocked)
          _AddNote(draft: draft, focus: focus),
      ],
    );
  }
}

class _AddNote extends StatelessWidget {
  const _AddNote({required this.draft, required this.focus});
  final DiaryDraft draft;
  final FocusNode focus;
  @override
  Widget build(BuildContext context) {
    final c = context.appearance.color;
    return Tooltip(
      message: 'Добавить заметку · Ctrl+Shift+N',
      child: TextButton.icon(
        style: vectorActionStyle(appearance: context.appearance),
        onPressed: () {
          draft.addNote();
          focus.requestFocus();
        },
        icon: VectorIcon(Icons.add, color: c(VectorColor.accent), size: 17),
        label: const Text(
          'Добавить заметку',
          maxLines: 1,
          overflow: TextOverflow.ellipsis,
        ),
      ),
    );
  }
}
