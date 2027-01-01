import 'package:vector/shared/vector_motion.dart';
import 'package:flutter/foundation.dart' show mapEquals;
import 'package:material_ui/material_ui.dart';

import '../../data/vector_document.dart';
import '../../data/workspace_store.dart';
import '../../domain/task_center.dart';
import '../../domain/task_status.dart';
import '../../shared/vector_palette.dart';
import '../../shared/vector_icon.dart';
import '../../shared/field_hint.dart';
import '../../shared/calendar_date.dart';
import 'task_appearance.dart';
import 'task_surface.dart';
import '../../shared/context_actions.dart';
import 'task_due_picker.dart';

Color participantColor(String id) => const [
  Color(0xfff6aa6a),
  Color(0xff8fc7f1),
  Color(0xff9ad0ba),
  Color(0xffd0b6ed),
  Color(0xffedd590),
][id == 'me' ? 0 : 1 + id.codeUnits.fold<int>(0, (n, u) => n * 31 + u) % 4];
const inlineStatuses = {
  'todo': 'К выполнению',
  'doing': 'В работе',
  'done': 'Готово',
};
const inlinePriorities = {
  'high': 'Высокая',
  'med': 'Средняя',
  'low': 'Низкая',
  '': 'Без приоритета',
};

Widget statusGlyph(BuildContext context, String? status) => VectorIcon(
  switch (status) {
    'doing' => Icons.timelapse_outlined,
    'done' => Icons.task_alt,
    _ => Icons.play_circle_outline,
  },
  size: 17,
  color: context.appearance.color(
    status == 'doing'
        ? VectorColor.accent
        : status == 'done'
        ? VectorColor.success
        : VectorColor.text2,
  ),
);

enum TaskField {
  due('Срок'),
  status('Статус'),
  priority('Приоритет'),
  owner('Исполнитель');

  const TaskField(this.label);
  final String label;
}

/// Shared by the inspector and the compact list. The owner supplies its
/// transaction and refresh callbacks. No mutation before the final ACL check.
class TaskFieldMenu {
  const TaskFieldMenu(this.store, this.commit);
  final WorkspaceStore store;
  final Future<bool> Function(VoidCallback, VoidCallback) commit;
  Future<void> pick(
    BuildContext context,
    TaskActionTarget target,
    TaskField field,
    String current,
    Map<String, String> options, {
    Offset? menuOrigin,
  }) => ActionReveal.hold(context, () async {
    void stale() => ScaffoldMessenger.of(context).showSnackBar(
      const SnackBar(
        content: Text('Задача или доступ изменились. Проверьте список.'),
      ),
    );
    if (!identical(store.document.data, target.data) ||
        !target.current ||
        field == TaskField.owner && !mapEquals(target.people, options)) {
      stale();
      return;
    }
    final isDue = field == TaskField.due;
    if (isDue && target.task['due'] != target.due) {
      stale();
      return;
    }
    final value = await pickValue(
      context,
      field,
      current,
      options,
      menuOrigin: menuOrigin,
    );
    if (!context.mounted || value == null || value == current) return;
    final data = store.document.data;
    if (!identical(target.data, data) ||
        !target.current ||
        isDue && target.task['due'] != target.due ||
        field == TaskField.owner && target.people[value] != options[value]) {
      stale();
      return;
    }
    late VoidCallback undo;
    await commit(() {
      switch (field) {
        case TaskField.due:
          undo = target.rescheduleDue(data, value);
        case TaskField.priority:
          undo = target.prioritize(data, value);
        case TaskField.owner:
          undo = target.assign(data, value);
        case TaskField.status:
          final change = target.applyStatus(data, value);
          undo = () => undoTaskStatus(data, change);
      }
    }, () => undo());
  });

  static RelativeRect _belowButton(BuildContext context) {
    final box = context.findRenderObject()! as RenderBox;
    final overlay =
        Navigator.of(context).overlay!.context.findRenderObject()! as RenderBox;
    final start = box.localToGlobal(Offset.zero, ancestor: overlay);
    final anchor = Rect.fromLTWH(
      start.dx,
      start.dy + box.size.height,
      box.size.width,
      0,
    );
    return RelativeRect.fromRect(anchor, Offset.zero & overlay.size);
  }

  /// The same choices are used by the quick composer before a task exists.
  static Future<String?> pickValue(
    BuildContext context,
    TaskField field,
    String current,
    Map<String, String> options, {
    Offset? menuOrigin,
    DateTime Function() clock = DateTime.now,
  }) async {
    final isDue = field == TaskField.due;
    final now = clock();
    final selected = !isDue
        ? current
        : current == taskDay(now)
        ? 'today'
        : current == taskDay(now, offset: 1)
        ? 'tomorrow'
        : current.isEmpty
        ? null
        : 'calendar';
    final command = await showMenu<String>(
      popUpAnimationStyle: VectorMotion.menu(context),
      clipBehavior: Clip.antiAlias,
      context: context,
      semanticLabel: field.label,
      requestFocus: true,
      position: menuOrigin == null
          ? _belowButton(context)
          : menuAnchor(context, menuOrigin),
      items: [
        for (final e in options.entries)
          PopupMenuItem<String>(
            key: ValueKey('pick-${field.name}-${e.key}'),
            value: e.key,
            enabled: !isDue || e.key != 'none' || current.isNotEmpty,
            height: 38,
            padding: const EdgeInsets.symmetric(horizontal: 12),
            child: Semantics(
              selected: selected == e.key,
              child: Row(
                children: [
                  if (isDue)
                    VectorIcon(
                      switch (e.key) {
                        'today' => Icons.today_outlined,
                        'tomorrow' => Icons.arrow_forward,
                        'none' => Icons.event_busy_outlined,
                        _ => Icons.calendar_month_outlined,
                      },
                      size: 16,
                      color: context.appearance.color(VectorColor.text2),
                    )
                  else if (field == TaskField.priority)
                    priorityGlyph(context, e.key)
                  else if (field == TaskField.status)
                    statusGlyph(context, e.key),
                  if (field != TaskField.owner) const SizedBox(width: 10),
                  Expanded(
                    child: Text(
                      isDue && e.key == 'calendar' && selected == 'calendar'
                          ? 'Выбрать дату · ${shortCalendarDate(current, '')}'
                          : e.value,
                      maxLines: 2,
                      overflow: TextOverflow.ellipsis,
                      style: TextStyle(
                        fontSize: 13.5,
                        color: context.appearance.color(
                          isDue && e.key == 'none' && current.isEmpty
                              ? VectorColor.text3
                              : selected == e.key
                              ? VectorColor.accent
                              : VectorColor.text1,
                        ),
                      ),
                    ),
                  ),
                  if (selected == e.key)
                    VectorIcon(
                      Icons.check,
                      size: 16,
                      color: context.appearance.color(VectorColor.accent),
                    ),
                ],
              ),
            ),
          ),
      ],
    );
    if (!context.mounted || command == null) return null;
    return isDue
        ? await pickTaskDue(context, command, current, clock())
        : command;
  }

  static Color tone(BuildContext context, String rank) =>
      context.appearance.color(switch (rank) {
        'high' => VectorColor.danger,
        'med' => VectorColor.warn,
        'low' => VectorColor.text2,
        _ => VectorColor.text3,
      });
  static Widget priorityGlyph(BuildContext context, String rank) => CustomPaint(
    size: const Size(16, 16),
    painter: _PriorityBars(
      switch (rank) {
        'high' => 3,
        'med' => 2,
        'low' => 1,
        _ => 0,
      },
      tone(context, rank),
      context.appearance.color(
        rank.isEmpty ? VectorColor.text3 : VectorColor.stroke4,
      ),
    ),
  );
}

/// The list owns the write lock, invalidation and error feedback. Validate the
/// displayed snapshot twice, never a row index across the async gap.
class InlineTaskFields extends StatelessWidget {
  const InlineTaskFields({
    super.key,
    required this.store,
    required this.task,
    required this.commit,
    this.busy = false,
    this.dueLabel,
    this.dueWidth = 96,
    this.showStatus = true,
    this.label = false,
    this.ownerLabel = false,
    this.reserveOwner = false,
  });
  final WorkspaceStore store;
  final JsonObject task;
  final Future<bool> Function(VoidCallback, VoidCallback) commit;
  final TaskDueLabel? dueLabel;
  final double dueWidth;
  final bool busy, showStatus, label, ownerLabel, reserveOwner;

  @override
  Widget build(BuildContext context) {
    final target = TaskActionTarget(store.document.data, task);
    final writable = target.writable;
    final people = target.people;
    final rank = inlinePriorities.containsKey(target.priority)
        ? target.priority as String
        : '';
    final owner = target.assignee ?? '';
    final name = people[owner] ?? 'Недоступен';
    Widget button(
      TaskField field,
      String value,
      Map<String, String> values,
      Widget glyph, {
      String? text,
    }) {
      final tip = field == TaskField.due
          ? "${writable ? 'Изменить срок' : 'Только чтение'} · ${value.isEmpty ? 'Без срока' : value}"
          : '${field.label} · ${values[value] ?? 'Недоступен'}${writable ? '' : ' · Только чтение'}';
      final empty =
          value.isEmpty || field == TaskField.status && value == 'todo';
      final control = Builder(
        builder: (ctx) => FieldHint(
          message: tip,
          child: TextButton(
            key: ValueKey('inline-${field.name}-${target.id}'),
            onPressed: busy || !writable
                ? null
                : () => TaskFieldMenu(
                    store,
                    commit,
                  ).pick(ctx, target, field, value, values),
            style:
                TextButton.styleFrom(
                  padding: const EdgeInsets.symmetric(horizontal: 4),
                  minimumSize: const Size(34, 32),
                  alignment: field == TaskField.due
                      ? Alignment.centerLeft
                      : Alignment.center,
                  overlayColor: context.appearance.color(VectorColor.text1),
                  foregroundColor: context.appearance.color(VectorColor.accent),
                  animationDuration: Duration.zero,
                  tapTargetSize: MaterialTapTargetSize.shrinkWrap,
                  shape: RoundedRectangleBorder(
                    borderRadius: BorderRadius.circular(6),
                  ),
                ).copyWith(
                  side: WidgetStateProperty.resolveWith(
                    (states) => states.contains(WidgetState.focused)
                        ? BorderSide(
                            color: context.appearance.color(VectorColor.accent),
                          )
                        : BorderSide.none,
                  ),
                ),
            child: field == TaskField.due
                ? glyph
                : Row(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      glyph,
                      if (text != null) ...[
                        const SizedBox(width: 6),
                        SizedBox(
                          width: 68,
                          child: Text(
                            text,
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: TextStyle(
                              color: field == TaskField.priority
                                  ? TaskFieldMenu.tone(context, rank)
                                  : context.appearance.color(VectorColor.text2),
                              fontSize: 12.5,
                              fontWeight: FontWeight.w500,
                            ),
                          ),
                        ),
                      ],
                    ],
                  ),
          ),
        ),
      );
      return empty ? RevealedAction(child: control) : control;
    }

    final due = target.due?.toString() ?? '';
    final now = dueLabel == null ? DateTime.now() : null;
    return Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        if (showStatus)
          button(
            TaskField.status,
            target.status ?? 'todo',
            inlineStatuses,
            statusGlyph(context, target.status),
          ),
        if (people.isNotEmpty)
          button(
            TaskField.owner,
            owner,
            people,
            owner.isEmpty || name.isEmpty
                ? _EmptyOwner(
                    color: context.appearance.color(VectorColor.text2),
                  )
                : CircleAvatar(
                    radius: 12,
                    backgroundColor: participantColor(owner),
                    child: Text(
                      name.characters.first.toUpperCase(),
                      style: TextStyle(
                        fontSize: 11,
                        color: const Color(0xff171717),
                      ),
                    ),
                  ),
            // A one-letter name (e.g. «Я») already fits in the avatar.
            // Keep the column aligned with longer names.
            text: ownerLabel ? (name.characters.length == 1 ? '' : name) : null,
          )
        else if (!showStatus || reserveOwner)
          SizedBox(width: ownerLabel ? 108 : 34),
        button(
          TaskField.priority,
          rank,
          inlinePriorities,
          TaskFieldMenu.priorityGlyph(context, rank),
          text: label ? (rank.isEmpty ? '—' : inlinePriorities[rank]) : null,
        ),
        SizedBox(
          width: dueWidth,
          child: button(
            TaskField.due,
            due,
            taskDueChoices,
            dueLabel ??
                TaskDueLabel(
                  due: due,
                  today: taskDay(now!),
                  tomorrow: taskDay(now, offset: 1),
                  done: task['status'] == 'done',
                  detailed: RowPreferences.of(context).detailed,
                  tiles: false,
                  compact: true,
                  interactive: true,
                ),
          ),
        ),
        TaskDeleteButton(),
      ],
    );
  }
}

class _EmptyOwner extends StatelessWidget {
  const _EmptyOwner({required this.color});
  final Color color;
  @override
  Widget build(BuildContext context) => CustomPaint(
    painter: _OwnerRing(color.withValues(alpha: .62)),
    child: SizedBox.square(
      dimension: 24,
      child: Center(
        child: VectorIcon(Icons.person_outline, size: 16, color: color),
      ),
    ),
  );
}

class _OwnerRing extends CustomPainter {
  const _OwnerRing(this.color);
  final Color color;
  @override
  void paint(Canvas canvas, Size size) {
    final pen = Paint()
      ..color = color
      ..style = PaintingStyle.stroke
      ..strokeWidth = 1;
    final oval = (Offset.zero & size).deflate(.5);
    for (var i = 0; i < 16; i++) {
      canvas.drawArc(oval, i * 3.14159265 / 8, .21, false, pen);
    }
  }

  @override
  bool shouldRepaint(_OwnerRing old) => old.color != color;
}

class _PriorityBars extends CustomPainter {
  const _PriorityBars(this.level, this.active, this.inactive);
  final int level;
  final Color active, inactive;

  @override
  void paint(Canvas canvas, Size size) {
    final paint = Paint();
    for (var i = 0; i < 3; i++) {
      final height = 3.0 + 4.5 * i;
      paint.color = i < level ? active : inactive;
      canvas.drawRRect(
        RRect.fromRectAndRadius(
          Rect.fromLTWH(.5 + 5.8 * i, 14 - height, 3.2, height),
          const Radius.circular(.8),
        ),
        paint,
      );
    }
  }

  @override
  bool shouldRepaint(_PriorityBars old) =>
      old.level != level || old.active != active || old.inactive != inactive;
}
