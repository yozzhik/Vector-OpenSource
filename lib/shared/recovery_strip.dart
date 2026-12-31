import 'package:vector/shared/vector_icon.dart';
import 'package:material_ui/material_ui.dart';

import '../data/draft_book.dart';
import 'vector_palette.dart';

/// Show only the type and timestamp until the user chooses to resume.
class RecoveryStrip extends StatelessWidget {
  const RecoveryStrip({
    super.key,
    required this.book,
    required this.owner,
    required this.target,
    required this.available,
    required this.restore,
    this.showStatus = false,
    this.description,
  });
  final DraftBook? book;
  final Object owner;
  final DraftTarget target;
  final bool Function() available;
  final ValueChanged<LocalDraft> restore;
  final bool showStatus;
  final String? description;

  @override
  Widget build(BuildContext context) {
    final vault = book;
    if (vault == null) return const SizedBox.shrink();
    return StreamBuilder<void>(
      stream: vault.changes,
      builder: (ctx, _) {
        final status = vault.status(owner);
        final c = ctx.appearance.color;
        if (status != null) {
          final failed =
              status == DraftStatus.memoryOnly || status == DraftStatus.failed;
          if (!showStatus && !failed) return const SizedBox.shrink();
          return Padding(
            padding: const EdgeInsets.only(top: 3, bottom: 3),
            child: Row(
              children: [
                VectorIcon(
                  failed ? Icons.warning_amber : Icons.lock_outline,
                  size: 14,
                  color: c(failed ? VectorColor.danger : VectorColor.text2),
                ),
                const SizedBox(width: 5),
                Flexible(
                  child: Text(
                    switch (status) {
                      DraftStatus.pending => 'Запись копии…',
                      DraftStatus.saved => 'Копия на устройстве',
                      DraftStatus.memoryOnly => 'Только в памяти',
                      DraftStatus.failed => 'Копия не записана',
                    },
                    style: TextStyle(
                      fontSize: 12,
                      color: c(failed ? VectorColor.danger : VectorColor.text2),
                    ),
                  ),
                ),
              ],
            ),
          );
        }
        if (!available()) return const SizedBox.shrink();
        final item = vault.offer(target);
        if (item == null) return const SizedBox.shrink();
        final time = DateTime.fromMillisecondsSinceEpoch(item.time);
        String digits(int n) => n.toString().padLeft(2, '0');
        final stamp =
            '${digits(time.day)}.${digits(time.month)} · ${digits(time.hour)}:${digits(time.minute)}';
        final label = switch (target.kind) {
          DraftKind.idea =>
            item.target.project == null ? 'Мысль' : 'Заметка в проект',
          DraftKind.note => 'Правки заметки',
          DraftKind.projectTask => description ?? 'Задача проекта',
          DraftKind.subtask => 'Подзадача',
          DraftKind.diary => description ?? 'Запись дня',
          _ => 'Новое дело',
        };
        void error() {
          if (ctx.mounted) {
            ScaffoldMessenger.maybeOf(ctx)?.showSnackBar(
              const SnackBar(
                content: Text(
                  'Не удалось применить действие к копии. Проверьте доступ и версию записи.',
                ),
              ),
            );
          }
        }

        return Container(
          key: ValueKey('recovery-${target.kind.name}'),
          margin: const EdgeInsets.symmetric(vertical: 4),
          padding: const EdgeInsets.fromLTRB(10, 4, 5, 4),
          decoration: BoxDecoration(
            color: c(VectorColor.accentSoft),
            borderRadius: BorderRadius.circular(8),
          ),
          child: LayoutBuilder(
            builder: (_, box) {
              final compact =
                  box.maxWidth < 440 * MediaQuery.textScalerOf(ctx).scale(1);
              final info = Row(
                children: [
                  VectorIcon(
                    Icons.restore_rounded,
                    size: 19,
                    color: c(VectorColor.accent),
                  ),
                  const SizedBox(width: 8),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          compact && target.kind != DraftKind.projectTask
                              ? (description ?? 'Черновик')
                              : 'Черновик · $label',
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: TextStyle(
                            color: c(VectorColor.text1),
                            fontSize: 13,
                            fontWeight: FontWeight.w600,
                          ),
                        ),
                        Text(
                          stamp,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: TextStyle(
                            color: c(VectorColor.text2),
                            fontSize: 12,
                          ),
                        ),
                      ],
                    ),
                  ),
                ],
              );
              final actions = Wrap(
                crossAxisAlignment: WrapCrossAlignment.center,
                children: [
                  TextButton(
                    style: TextButton.styleFrom(
                      minimumSize: const Size(0, 34),
                      tapTargetSize: MaterialTapTargetSize.shrinkWrap,
                      padding: const EdgeInsets.symmetric(horizontal: 8),
                    ),
                    onPressed: () {
                      if (!available() || !vault.resume(owner, item)) {
                        error();
                        return;
                      }
                      restore(item);
                    },
                    child: Text(
                      target.kind == DraftKind.projectTask
                          ? 'Продолжить'
                          : 'Восстановить',
                    ),
                  ),
                  TextButton(
                    style: TextButton.styleFrom(
                      minimumSize: const Size(0, 34),
                      tapTargetSize: MaterialTapTargetSize.shrinkWrap,
                      padding: const EdgeInsets.symmetric(horizontal: 8),
                    ),
                    onPressed: () async {
                      if (!available() || !await vault.discard(item)) error();
                    },
                    child: Text(
                      'Отбросить',
                      style: TextStyle(color: c(VectorColor.text2)),
                    ),
                  ),
                ],
              );
              if (box.maxWidth < 325 * MediaQuery.textScalerOf(ctx).scale(1)) {
                return Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [info, actions],
                );
              }
              return Row(
                children: [
                  Expanded(child: info),
                  actions,
                ],
              );
            },
          ),
        );
      },
    );
  }
}

TextEditingValue resumedValue(LocalDraft item) => TextEditingValue(
  text: item.text,
  selection: TextSelection(
    baseOffset: (item.anchor ?? item.offset) < 0
        ? item.text.length
        : (item.anchor ?? item.offset).clamp(0, item.text.length),
    extentOffset: item.offset < 0
        ? item.text.length
        : item.offset.clamp(0, item.text.length),
  ),
);
