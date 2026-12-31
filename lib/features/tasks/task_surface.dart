import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';

import '../../data/vector_document.dart';
import '../../data/workspace_store.dart';
import '../../domain/task_center.dart';
import 'inline_task_fields.dart';
import 'task_appearance.dart';
import 'task_due_picker.dart';
import '../../shared/context_actions.dart';
import '../../shared/vector_icon.dart';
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
    this.commitField,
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

  /// Lists with field-level undo share it with the inline buttons. Rename,
  /// delete and subtasks still use the ordinary row transaction.
  final Future<bool> Function(VoidCallback, VoidCallback)? commitField;
  final Widget child;

  Future<void> act(BuildContext row, Offset? where) =>
      ActionReveal.hold(row, () => _act(row, where));

  Future<void> _act(BuildContext row, Offset? where) async {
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
              'statusField': 'Статус…',
              'priorityField': 'Приоритет…',
              'dueField': 'Срок…',
              if (target.people.isNotEmpty) 'ownerField': 'Исполнитель…',
              if (duplicate != null) 'duplicate': 'Дублировать',
              if (move != null) 'move': 'Переместить…',
              'delete': 'Удалить задачу',
            },
            icons: {
              'statusField': Icons.timelapse_outlined,
              'priorityField': Icons.signal_cellular_alt,
              'dueField': Icons.calendar_today_outlined,
              'ownerField': Icons.person_outline,
              for (final entry in quickActions.entries)
                entry.key: entry.value.icon,
            },
          );
    if (action == null || !row.mounted || !valid()) return;
    if (quickActions[action] case final quick?) {
      quick.run();
      return;
    }
    final field = TaskField.values
        .where((f) => '${f.name}Field' == action)
        .firstOrNull;
    if (field != null) {
      final (value, options) = switch (field) {
        TaskField.status => (target.status ?? 'todo', inlineStatuses),
        TaskField.priority => (
          target.priority?.toString() ?? '',
          inlinePriorities,
        ),
        TaskField.owner => (target.assignee ?? '', target.people),
        TaskField.due => (target.due?.toString() ?? '', taskDueChoices),
      };
      await TaskFieldMenu(
        store,
        commitField ?? commit,
      ).pick(row, target, field, value, options, menuOrigin: where);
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
    return ActionReveal(
      highlight: true,
      child: Builder(
        builder: (row) {
          void keyboard() {
            final box = row.findRenderObject()! as RenderBox;
            act(
              row,
              box.localToGlobal(
                Offset(box.size.width * .55, box.size.height / 2),
              ),
            );
          }

          return CallbackShortcuts(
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
                  ? (e) => act(row, e.globalPosition)
                  : null,
              onLongPressStart: enabled
                  ? (e) => act(row, e.globalPosition)
                  : null,
              child: task['subs'] is List && (task['subs'] as List).isNotEmpty
                  ? _Subtasks(key: ObjectKey(task), surface: this)
                  : child,
            ),
          );
        },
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
        icon: const VectorIcon(Icons.delete_outline, size: 16),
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

/// Keep the disclosure local. Existing subtask IDs and the parent's
/// transaction are shared with the inspector.
class _Subtasks extends StatefulWidget {
  const _Subtasks({super.key, required this.surface});
  final TaskSurface surface;
  @override
  State<_Subtasks> createState() => _SubtasksState();
}

class _SubtasksState extends State<_Subtasks> {
  bool expanded = false;
  @override
  Widget build(BuildContext context) {
    final s = widget.surface;
    final subs = (s.task['subs'] as List).whereType<JsonObject>();
    final target = TaskActionTarget(s.store.document.data, s.task);
    return _Progress(
      expanded: expanded,
      toggle: () => setState(() => expanded = !expanded),
      label:
          '${subs.where((item) => item["done"] == true).length}/${subs.length}',
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          s.child,
          if (expanded)
            for (final sub in subs)
              Padding(
                padding: const EdgeInsets.only(left: 46, right: 12),
                child: Row(
                  children: [
                    Checkbox(
                      value: sub['done'] == true,
                      shape: const CircleBorder(),
                      onChanged: s.busy || !target.writable
                          ? null
                          : (next) {
                              if (!target.current ||
                                  !identical(
                                    s.store.document.data,
                                    target.data,
                                  ) ||
                                  !subs.contains(sub)) {
                                return;
                              }
                              final old = sub['done'];
                              final had = sub.containsKey('done');
                              s.commit(() => sub['done'] = next == true, () {
                                if (had) {
                                  sub['done'] = old;
                                } else {
                                  sub.remove('done');
                                }
                              });
                            },
                    ),
                    Expanded(
                      child: Text(
                        sub['title']?.toString() ?? '',
                        maxLines: 2,
                        overflow: TextOverflow.ellipsis,
                        style: TextStyle(
                          fontSize: 13,
                          decoration: sub['done'] == true
                              ? TextDecoration.lineThrough
                              : null,
                        ),
                      ),
                    ),
                  ],
                ),
              ),
        ],
      ),
    );
  }
}

class _Progress extends InheritedWidget {
  const _Progress({
    required this.expanded,
    required this.toggle,
    required this.label,
    required super.child,
  });
  final bool expanded;
  final String label;
  final VoidCallback toggle;
  @override
  bool updateShouldNotify(_Progress oldWidget) =>
      expanded != oldWidget.expanded || label != oldWidget.label;
}

class SubtaskHandle extends StatelessWidget {
  const SubtaskHandle({super.key, this.width = 24, this.count = false});
  final double width;
  final bool count;
  @override
  Widget build(BuildContext context) {
    final state = context.dependOnInheritedWidgetOfExactType<_Progress>();
    if (count) {
      return SizedBox(
        width: 40,
        child: state == null
            ? null
            : Padding(
                padding: const EdgeInsets.only(right: 5),
                child: Text(
                  state.label,
                  maxLines: 1,
                  textAlign: TextAlign.end,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(
                    fontSize: 12,
                    color: context.appearance.color(VectorColor.text2),
                  ),
                ),
              ),
      );
    }
    return SizedBox(
      width: width,
      child: state == null
          ? null
          : IconButton(
              padding: EdgeInsets.zero,
              constraints: BoxConstraints.tightFor(width: width, height: 32),
              tooltip: state.expanded
                  ? 'Свернуть подзадачи'
                  : 'Показать подзадачи',
              onPressed: state.toggle,
              icon: VectorIcon(
                state.expanded ? Icons.expand_more : Icons.chevron_right,
                size: 16,
              ),
            ),
    );
  }
}

class TaskRowFrame extends StatelessWidget {
  const TaskRowFrame({super.key, required this.child});
  final Widget child;
  @override
  Widget build(BuildContext context) {
    final v = context.appearance;
    final tile = v.separateTasks;
    final side = RowPreferences.of(context).divider(tile, appearance: v);
    return Container(
      key: ValueKey(tile ? 'task-card' : 'task-line'),
      margin: tile ? const EdgeInsets.symmetric(vertical: 3) : null,
      decoration: BoxDecoration(
        color: v.color(VectorColor.bg1),
        borderRadius: tile ? BorderRadius.circular(9) : null,
        border: tile
            ? Border.all(color: v.color(VectorColor.stroke2))
            : Border(bottom: side),
      ),
      clipBehavior: tile ? Clip.antiAlias : Clip.none,
      child: Material(
        type: MaterialType.transparency,
        child: DecoratedBox(
          decoration: BoxDecoration(
            border: Border(bottom: tile ? side : BorderSide.none),
          ),
          child: child,
        ),
      ),
    );
  }
}
