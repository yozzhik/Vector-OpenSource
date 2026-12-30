part of 'diary_page.dart';

/// The date tab is the recovery destination even if a new child does not
/// exist in the document (and therefore cannot be the saved selection).
class _DiaryRecovery extends StatelessWidget {
  const _DiaryRecovery({required this.draft, required this.focus});
  final DiaryDraft draft;
  final FocusNode focus;

  @override
  Widget build(BuildContext context) {
    final book = draft.store.recovery!;
    return StreamBuilder<void>(
      stream: book.changes,
      builder: (context, _) {
        if (!draft.available || draft._dayLocked) {
          return const SizedBox.shrink();
        }
        final pending = book.pending.where(
          (t) => t.kind == DraftKind.diary && t.id == draft.day,
        );
        final target =
            pending.where((t) => t.child == null).firstOrNull ??
            pending.firstOrNull;
        final childId = target?.child;
        final existing = childId == null
            ? null
            : DiaryDraft._children(draft._note)
                  ?.where((n) => n['id'] == childId)
                  .singleOrNull;
        final child = childId == null
            ? null
            : existing ??
                  <String, dynamic>{
                    'id': childId,
                    'ownerId': 'me',
                    'title': '',
                    'body': '',
                  };
        bool ready() =>
            draft.available &&
            !draft._dayLocked &&
            !draft.dirty &&
            (child == null ||
                draft.canAdd &&
                    (existing == null ||
                        DiaryDraft._children(draft._note)!.contains(existing)));
        final caption = child == null
            ? 'Запись дня'
            : existing == null
            ? 'Новая заметка'
            : 'Правки · ${_caption(existing)}';
        return RecoveryStrip(
          book: book,
          owner: draft.dirty ? (draft._selected ?? draft) : (child ?? draft),
          target: target ?? draftTarget(DraftKind.diary, id: draft.day),
          description: pending.length > 1
              ? '${pending.length} · $caption'
              : caption,
          available: () => target != null && ready(),
          restore: (item) {
            if (child != null && existing == null) draft._pending = child;
            draft.selectNote(child);
            draft.controller.value = resumedValue(item);
            if (child != null) {
              final title = item.title ?? '';
              draft.title.text = title;
              if (title.trim().isNotEmpty) draft.rename(title);
              draft.edit(item.text);
              if (title.trim().isEmpty) draft.rename(title);
            } else {
              draft.edit(item.text);
            }
            focus.requestFocus();
          },
        );
      },
    );
  }
}
