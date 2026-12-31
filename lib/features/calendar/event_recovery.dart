part of 'events_page.dart';

/// Before consent, show only the intended time and an accessible project.
/// No titles, descriptions or query fragments from drafts enter navigation.
class _EventRecovery extends StatefulWidget {
  const _EventRecovery({
    required this.book,
    required this.data,
    required this.project,
    required this.restore,
  });
  final DraftBook book;
  final JsonObject data;
  final String? project;
  final ValueChanged<LocalDraft> restore;
  @override
  State<_EventRecovery> createState() => _EventRecoveryState();
}

class _EventRecoveryState extends State<_EventRecovery> {
  DraftTarget? _choice;
  bool removing = false;

  Future<void> discard(LocalDraft item) async {
    if (removing) return;
    setState(() => removing = true);
    final confirmed = await showVectorDialog<bool>(
      context: context,
      builder: (ctx) => VectorDialog(
        title: const Text('Отбросить черновик?'),
        content: Text(
          'Копия от ${DateTime.fromMillisecondsSinceEpoch(item.time).toString().substring(0, 19)} будет удалена с устройства. События в календаре останутся без изменений.',
        ),
        destructive: true,
        confirmLabel: 'Отбросить копию',
        onConfirm: () => Navigator.pop(ctx, true),
      ),
    );
    if (!mounted) return;
    if (confirmed != true) {
      setState(() => removing = false);
      return;
    }
    final removed = await widget.book.discard(item);
    if (!mounted) return;
    setState(() => removing = false);
    if (!removed) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(
          content: Text('Не удалось удалить копию. Проверьте доступ.'),
        ),
      );
    }
  }

  @override
  Widget build(BuildContext context) => StreamBuilder<void>(
    stream: widget.book.changes,
    builder: (ctx, _) {
      final items =
          widget.book.pendingEvents
              .where(
                (item) =>
                    widget.project == null ||
                    item.target.project == widget.project ||
                    item.target.origin == widget.project,
              )
              .toList()
            ..sort((a, b) => b.time.compareTo(a.time));
      if (items.isEmpty) return const SizedBox.shrink();
      final item =
          items.where((d) => d.target == _choice).firstOrNull ?? items.first;
      final c = context.appearance.color;
      final projects = calendarProjects(widget.data);
      String detail(LocalDraft row) {
        final form = row.event!;
        final date = shortCalendarDate(form.start, '');
        final time = form.allDay
            ? 'весь день'
            : eventClock(form.begin) ?? 'время не указано';
        final project = projects
            .where((p) => p['id'] == row.target.project)
            .singleOrNull;
        return [date, time, if (project != null) project['title']].join(' · ');
      }

      String label(LocalDraft row) => row.target.kind == DraftKind.newEvent
          ? 'Новое событие'
          : 'Правки события';
      final summary = Expanded(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(
              'Черновик · ${label(item)}',
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: TextStyle(
                fontSize: 13,
                fontWeight: FontWeight.w600,
                color: c(VectorColor.text1),
              ),
            ),
            Text(
              detail(item),
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: TextStyle(color: c(VectorColor.text2), fontSize: 12),
            ),
          ],
        ),
      );
      final info = Row(
        children: [
          Padding(
            padding: const EdgeInsets.only(right: 9),
            child: VectorIcon(
              Icons.restore_rounded,
              size: 19,
              color: c(VectorColor.accent),
            ),
          ),
          summary,
          if (items.length > 1)
            PopupMenuButton<DraftTarget>(
              popUpAnimationStyle: VectorMotion.menu(context),
              clipBehavior: Clip.antiAlias,
              key: const ValueKey('event-drafts'),
              tooltip: 'Выбрать черновик',
              onSelected: (v) => setState(() => _choice = v),
              itemBuilder: (_) => [
                for (final (i, row) in items.indexed)
                  PopupMenuItem(
                    value: row.target,
                    child: Text(
                      '${i + 1} · ${label(row)}\n${detail(row)}\nКопия · ${DateTime.fromMillisecondsSinceEpoch(row.time).toString().substring(0, 19)}',
                      style: const TextStyle(fontSize: 13),
                    ),
                  ),
              ],
              child: Padding(
                padding: const EdgeInsets.all(8),
                child: Text(
                  '${items.indexOf(item) + 1}/${items.length} ▾',
                  style: TextStyle(color: c(VectorColor.accent), fontSize: 13),
                ),
              ),
            ),
        ],
      );
      final buttons = Wrap(
        children: [
          TextButton(
            key: const ValueKey('event-restore'),
            style: vectorActionStyle(appearance: context.appearance),
            onPressed: removing ? null : () => widget.restore(item),
            child: Text(
              'Восстановить',
              style: TextStyle(color: c(VectorColor.accent)),
            ),
          ),
          TextButton(
            key: const ValueKey('event-discard'),
            style: vectorActionStyle(appearance: context.appearance),
            onPressed: removing ? null : () => discard(item),
            child: const Text('Отбросить'),
          ),
        ],
      );
      return Container(
        key: const ValueKey('event-recovery'),
        margin: const EdgeInsets.only(top: 9, bottom: 3),
        padding: const EdgeInsets.fromLTRB(13, 7, 5, 7),
        decoration: BoxDecoration(
          color: c(VectorColor.accentSoft),
          borderRadius: BorderRadius.circular(9),
        ),
        child: LayoutBuilder(
          builder: (_, box) =>
              box.maxWidth < 555 * MediaQuery.textScalerOf(context).scale(1)
              ? Column(
                  mainAxisSize: MainAxisSize.min,
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [info, buttons],
                )
              : Row(
                  children: [
                    Expanded(child: info),
                    buttons,
                  ],
                ),
        ),
      );
    },
  );
}
