import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';

import '../../data/vector_document.dart';
import '../../data/workspace_store.dart';
import '../../domain/task_center.dart';
import '../../shared/context_actions.dart';
import '../../shared/vector_dialog.dart';
import '../../shared/vector_palette.dart';

/// Share the same action path across rows, tiles, and board cards. The owner
/// of the list (not the transient row) owns saving, rollback and the undo.
class TaskSurface extends StatelessWidget {
  const TaskSurface({
    super.key,
    required this.host,
    required this.store,
    required this.task,
    required this.busy,
    required this.open,
    required this.commit,
    required this.child,
    this.deleted,
    this.quickActions = const {},
    this.duplicate,
    this.move,
  });
  final BuildContext host;
  final WorkspaceStore store;
  final JsonObject task;
  final bool busy;
  final VoidCallback open;
  final VoidCallback? deleted, duplicate;
  final Map<String, ({String label, IconData icon, VoidCallback run})>
  quickActions;
  final ValueChanged<Offset>? move;
  final Future<bool> Function(VoidCallback, VoidCallback) commit;
  final Widget child;

  Future<void> act(BuildContext row, Offset? where) async {
    if (busy || !row.mounted || ModalRoute.of(row)?.isCurrent != true) return;
    final target = TaskActionTarget(store.document.data, task);
    final title = task['title'] as String? ?? '';
    final stage = task['stageId'], group = task['groupId'];
    final messenger = ScaffoldMessenger.of(host);
    void stale() {
      if (host.mounted) {
        messenger.showSnackBar(
          const SnackBar(
            content: Text('Задача или права изменились. Проверьте список.'),
          ),
        );
      }
    }

    bool valid() {
      if (!row.mounted || !host.mounted) return false;
      if (identical(store.document.data, target.data) &&
          target.current &&
          target.due == task['due'] &&
          title == task['title'] &&
          stage == task['stageId'] &&
          group == task['groupId']) {
        return true;
      }
      stale();
      return false;
    }

    if (!valid()) return;
    final action = where == null
        ? 'delete'
        : await actionMenu(
            row,
            where,
            {
              'open': 'Открыть',
              for (final entry in quickActions.entries)
                entry.key: entry.value.label,
              'rename': 'Переименовать',
              if (duplicate != null) 'duplicate': 'Дублировать',
              if (move != null) 'move': 'Переместить…',
              'delete': 'Удалить задачу',
            },
            icons: {
              for (final entry in quickActions.entries)
                entry.key: entry.value.icon,
            },
          );
    if (action == null || !row.mounted || !valid()) return;
    if (quickActions[action] case final quick?) {
      quick.run();
      return;
    }
    switch (action) {
      case 'open':
        open();
        return;
      case 'duplicate':
        duplicate!();
        return;
      case 'move':
        move!(where!);
        return;
      case 'rename':
        var text = title;
        final name = await showVectorDialog<String>(
          context: row,
          builder: (ctx) => VectorDialog(
            title: const Text('Название задачи'),
            content: DialogTitleField(
              label: 'Название',
              initialValue: title,
              onChanged: (v) => text = v,
              onSubmitted: (v) => Navigator.pop(ctx, v),
            ),
            confirmLabel: 'Сохранить',
            onConfirm: () => Navigator.pop(ctx, text),
          ),
        );
        if (name == null ||
            name.trim().isEmpty ||
            name.trim() == title ||
            !valid()) {
          return;
        }
        await commit(
          () => task['title'] = name.trim(),
          () => task['title'] = title,
        );
        return;
      case 'delete':
        final ok = await showVectorDialog<bool>(
          context: row,
          builder: (ctx) => VectorDialog(
            title: const Text('Удалить задачу?'),
            content: Text(
              '«$title»',
              maxLines: 5,
              overflow: TextOverflow.ellipsis,
            ),
            destructive: true,
            confirmLabel: 'Удалить',
            onConfirm: () => Navigator.pop(ctx, true),
          ),
        );
        if (ok != true || !valid()) return;
        final tasks = target.data['tasks'] as List;
        final index = tasks.indexOf(task);
        void remove() => tasks.remove(task);
        void restore() {
          if (!tasks.any((t) => t['id'] == target.id)) {
            tasks.insert(index.clamp(0, tasks.length), task);
          }
        }
        if (!await commit(remove, restore) ||
            !host.mounted ||
            !identical(store.document.data, target.data)) {
          return;
        }
        deleted?.call();
        messenger
          ..removeCurrentSnackBar()
          ..showSnackBar(
            SnackBar(
              content: const Text('Задача удалена'),
              action: SnackBarAction(
                label: 'Отменить',
                onPressed: () {
                  if (!host.mounted ||
                      !identical(store.document.data, target.data) ||
                      target.space != target.data['activeWs'] ||
                      !identical(tasks, target.data['tasks']) ||
                      !target.writable ||
                      tasks.any((t) => t['id'] == target.id)) {
                    stale();
                    return;
                  }
                  commit(restore, remove);
                },
              ),
            ),
          );
    }
  }

  @override
  Widget build(BuildContext context) {
    final enabled =
        !busy && TaskActionTarget(store.document.data, task).writable;
    void keyboard() {
      final box = context.findRenderObject()! as RenderBox;
      act(
        context,
        box.localToGlobal(Offset(box.size.width * .55, box.size.height / 2)),
      );
    }

    return ActionReveal(
      child: CallbackShortcuts(
        bindings: {
          if (enabled) ...{
            const SingleActivator(LogicalKeyboardKey.f10, shift: true):
                keyboard,
            const SingleActivator(LogicalKeyboardKey.contextMenu): keyboard,
          },
        },
        child: GestureDetector(
          behavior: HitTestBehavior.translucent,
          onSecondaryTapUp: enabled
              ? (e) => act(context, e.globalPosition)
              : null,
          onLongPressStart: enabled
              ? (e) => act(context, e.globalPosition)
              : null,
          child: child,
        ),
      ),
    );
  }
}

class TaskDeleteButton extends StatelessWidget {
  const TaskDeleteButton({super.key});
  @override
  Widget build(BuildContext context) {
    final surface = context.findAncestorWidgetOfExactType<TaskSurface>();
    if (surface == null) return const SizedBox.shrink();
    final c = context.appearance.color;
    return RevealedAction(
      child: IconButton(
        key: ValueKey('remove-task-${surface.task['id']}'),
        tooltip: 'Удалить задачу',
        style: IconButton.styleFrom(
          foregroundColor: c(VectorColor.text3),
          hoverColor: c(VectorColor.dangerSoft),
          padding: EdgeInsets.zero,
          minimumSize: const Size.square(30),
          fixedSize: const Size.square(30),
          tapTargetSize: MaterialTapTargetSize.shrinkWrap,
        ),
        icon: const Icon(Icons.delete_outline, size: 17),
        onPressed:
            surface.busy ||
                !TaskActionTarget(
                  surface.store.document.data,
                  surface.task,
                ).writable
            ? null
            : () => surface.act(context, null),
      ),
    );
  }
}
