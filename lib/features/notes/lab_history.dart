part of 'project_notes.dart';

extension _LabHistory on _ProjectNotesState {
  Future<void> _openHistory(JsonObject note) async {
    final store = widget.store;
    if (store == null || _historyOpen) return;
    final review = NoteHistoryReview(store.document.data, widget.project, note);
    String? conflict() {
      if (!mounted ||
          !identical(widget.current, note) ||
          !review.current(store.document.data)) {
        return 'Заметка или доступ изменились. Откройте заметку заново.';
      }
      final editors = widget.openEditors?.whereType<_ProjectNotesState>();
      if (editing ||
          editors?.any((e) => e.editing && identical(e.editingNote, note)) ==
              true) {
        return 'Заметка открыта для правки. Нажмите «Готово» в редакторе и откройте историю снова.';
      }
      return null;
    }

    if (conflict() case final String reason) {
      _notify(reason);
      return;
    }
    _historyOpen = true;
    try {
      final entries = NoteHistory.entries(note);
      final chosen = await showVectorDialog<TextRevision>(
        context: context,
        builder: (_) => StreamBuilder<void>(
          stream: store.changes,
          builder: (_, _) => _HistoryDialog(
            title: note['title']?.toString() ?? '',
            entries: entries,
            body: review.body?.toString() ?? '',
            error: conflict(),
          ),
        ),
      );
      if (chosen == null || !mounted) return;
      if (conflict() case final String reason) {
        _notify(reason);
        return;
      }
      if (chosen.body == review.body) return;
      late VoidCallback rollback;
      final ok = await widget.commit(() {
        rollback = NoteHistory().write(note, chosen.body, restore: true);
      }, () => rollback());
      if (!mounted || !identical(widget.current, note)) return;
      _refresh();
      if (ok && note['body'] == chosen.body) {
        _notify('Версия восстановлена. Предыдущий текст сохранён в истории.');
      }
    } finally {
      _historyOpen = false;
    }
  }
}

class _HistoryDialog extends StatefulWidget {
  const _HistoryDialog({
    required this.entries,
    required this.body,
    required this.title,
    required this.error,
  });
  final List<TextRevision> entries;
  final String body, title;
  final String? error;

  @override
  State<_HistoryDialog> createState() => _HistoryDialogState();
}

class _HistoryDialogState extends State<_HistoryDialog> {
  int index = 0;
  Color color(VectorColor role) => context.appearance.color(role);
  String date(DateTime at) {
    String pad(int n) => n.toString().padLeft(2, '0');
    return '${pad(at.day)}.${pad(at.month)}.${at.year}  ·  ${pad(at.hour)}:${pad(at.minute)}:${pad(at.second)}';
  }

  Widget versions() => ListView.builder(
    padding: EdgeInsets.zero,
    itemCount: widget.entries.length,
    itemBuilder: (context, i) {
      final v = widget.entries[i];
      final active = i == index;
      return Semantics(
        selected: active,
        button: true,
        child: Material(
          color: color(active ? VectorColor.accentSoft : VectorColor.bg2),
          child: InkWell(
            key: ValueKey('version-$i'),
            focusColor: color(VectorColor.accentLine),
            onTap: () => setState(() => index = i),
            child: Padding(
              padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 12),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    date(v.at),
                    style: TextStyle(
                      fontSize: 13,
                      fontWeight: FontWeight.w600,
                      color: color(
                        active ? VectorColor.accent : VectorColor.text1,
                      ),
                    ),
                  ),
                  const SizedBox(height: 4),
                  Text(
                    v.beforeRestore ? 'До восстановления' : 'До правки',
                    style: TextStyle(
                      fontSize: 12,
                      color: color(VectorColor.text2),
                    ),
                  ),
                ],
              ),
            ),
          ),
        ),
      );
    },
  );

  Widget preview(TextRevision version) => ColoredBox(
    color: color(VectorColor.bg1),
    child: SingleChildScrollView(
      key: ValueKey(version),
      primary: false,
      padding: const EdgeInsets.all(18),
      child: Align(
        alignment: Alignment.topLeft,
        child: SelectableText(
          version.body.isEmpty ? 'Пустая версия' : version.body,
          style: TextStyle(
            fontSize: 15,
            height: 1.55,
            color: color(
              version.body.isEmpty ? VectorColor.text3 : VectorColor.text1,
            ),
          ),
        ),
      ),
    ),
  );

  @override
  Widget build(BuildContext context) {
    final version = widget.error == null
        ? widget.entries.elementAtOrNull(index)
        : null;
    final same = version?.body == widget.body;
    final muted = TextStyle(fontSize: 13, color: color(VectorColor.text2));
    return Dialog(
      insetPadding: const EdgeInsets.all(22),
      backgroundColor: color(VectorColor.bg2),
      surfaceTintColor: Colors.transparent,
      elevation: 0,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(9),
        side: BorderSide(color: color(VectorColor.stroke3)),
      ),
      child: ConstrainedBox(
        constraints: BoxConstraints(
          maxWidth: 920,
          maxHeight: version == null ? 270 : 580,
        ),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Padding(
              padding: const EdgeInsets.fromLTRB(18, 16, 18, 14),
              child: Row(
                children: [
                  VectorIcon(
                    Icons.history,
                    size: 21,
                    color: color(VectorColor.accent),
                  ),
                  const SizedBox(width: 10),
                  Text(
                    'История версий',
                    style: TextStyle(
                      fontSize: 18,
                      fontWeight: FontWeight.w600,
                      color: color(VectorColor.text1),
                    ),
                  ),
                  const SizedBox(width: 18),
                  Expanded(
                    child: Text(
                      widget.error == null ? widget.title : '',
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: muted,
                    ),
                  ),
                ],
              ),
            ),
            Divider(height: 1, color: color(VectorColor.stroke2)),
            Expanded(
              child: version == null
                  ? Center(
                      child: Padding(
                        padding: const EdgeInsets.all(18),
                        child: Text(
                          widget.error ?? 'Прошлых версий пока нет. Измените текст и сохраните заметку.',
                          textAlign: TextAlign.center,
                          style: muted,
                        ),
                      ),
                    )
                  : LayoutBuilder(
                      builder: (_, box) {
                        final small =
                            box.maxWidth <
                            590 * MediaQuery.textScalerOf(context).scale(1);
                        return small
                            ? Column(
                                crossAxisAlignment: CrossAxisAlignment.stretch,
                                children: [
                                  SizedBox(
                                    height: math.min(108, box.maxHeight * .38),
                                    child: versions(),
                                  ),
                                  Expanded(child: preview(version)),
                                ],
                              )
                            : Row(
                                crossAxisAlignment: CrossAxisAlignment.stretch,
                                children: [
                                  SizedBox(width: 210, child: versions()),
                                  Expanded(child: preview(version)),
                                ],
                              );
                      },
                    ),
            ),
            Divider(height: 1, color: color(VectorColor.stroke2)),
            Padding(
              padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 13),
              child: Wrap(
                alignment: WrapAlignment.spaceBetween,
                crossAxisAlignment: WrapCrossAlignment.center,
                runSpacing: 8,
                children: [
                  if (widget.error == null)
                    Text(
                      same
                          ? 'Текст совпадает с текущим.'
                          : 'До ${NoteHistory.limit} версий на этом устройстве.\nТекущий текст останется в истории.',
                      style: muted,
                    ),
                  Wrap(
                    spacing: 8,
                    children: [
                      TextButton(
                        style: vectorActionStyle(
                          appearance: context.appearance,
                        ),
                        onPressed: () => Navigator.pop(context),
                        child: const Text('Закрыть'),
                      ),
                      if (version != null && !same)
                        TextButton(
                          style: vectorActionStyle(
                            appearance: context.appearance,
                            primary: true,
                          ),
                          onPressed: () => Navigator.pop(context, version),
                          child: const Text('Восстановить'),
                        ),
                    ],
                  ),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }
}
