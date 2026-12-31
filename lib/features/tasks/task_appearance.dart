import 'package:material_ui/material_ui.dart';

import '../../data/workspace_store.dart';
import '../../shared/calendar_date.dart';
import '../../shared/vector_icon.dart';
import '../../shared/vector_palette.dart';

class TaskAppearance {
  const TaskAppearance({this.detailed = false, this.lines});
  final bool detailed;
  // Default in #88: continuous lists have lines, separate tiles have gaps.
  final bool? lines;
  bool get isDefault => !detailed && lines == null;

  factory TaskAppearance.read(WorkspaceStore store) {
    final session = store.localTabs[store.document.data['activeWs'].toString()];
    final raw = session is Map ? session['taskAppearance'] : null;
    if (raw is! Map) return const TaskAppearance();
    return TaskAppearance(
      detailed: raw['detailed'] == true,
      lines: raw['lines'] is bool ? raw['lines'] : null,
    );
  }

  Map<String, dynamic> encode() => {
    if (detailed) 'detailed': true,
    if (lines != null) 'lines': lines,
  };

  BorderSide divider(
    bool tiles, {
    VectorAppearance appearance = const VectorAppearance(),
  }) => (lines ?? !tiles)
      ? BorderSide(
          color: appearance.color(
            lines == true ? VectorColor.stroke3 : VectorColor.stroke1,
          ),
        )
      : BorderSide.none;
}

/// Civil dates only. Local midnight can be 23 or 25 hours from the next one.
String? taskDueDetail(String due, String today, {required bool done}) {
  if (due.length != 10 || shortCalendarDate(due, today) == due) return null;
  final date = DateTime.parse('${due}T00:00:00Z');
  if (!done && due.compareTo(today) < 0) {
    final days = DateTime.parse('${today}T00:00:00Z').difference(date).inDays;
    return 'Просрочено · $days дн.';
  }
  return const [
    'Понедельник',
    'Вторник',
    'Среда',
    'Четверг',
    'Пятница',
    'Суббота',
    'Воскресенье',
  ][date.weekday - 1];
}

/// Shared by real rows and the synthetic example in Settings.
class TaskDueLabel extends StatelessWidget {
  const TaskDueLabel({
    super.key,
    required this.due,
    required this.today,
    required this.tomorrow,
    required this.detailed,
    this.done = false,
    this.interactive = false,
    this.tiles = true,
    this.compact = false,
    this.tiny = false,
  });
  final String due, today, tomorrow;
  final bool detailed, done, tiles, compact, tiny, interactive;

  @override
  Widget build(BuildContext context) {
    final c = context.appearance.color;
    final subtitle = detailed ? taskDueDetail(due, today, done: done) : null;
    final late = !done && due.isNotEmpty && due.compareTo(today) < 0;
    final now = !done && due == today;
    final date = subtitle != null
        ? shortCalendarDate(due, today)
        : due.isEmpty
        ? 'Без срока'
        : now
        ? 'Сегодня'
        : !done && due == tomorrow
        ? 'Завтра'
        : shortCalendarDate(due, today);
    final dateTone = c(
      late
          ? VectorColor.danger
          : now
          ? VectorColor.accent
          : due.isEmpty || done
          ? VectorColor.text3
          : VectorColor.text2,
    );
    final main = Text(
      context.ui(date),
      maxLines: 1,
      overflow: TextOverflow.ellipsis,
      textAlign: TextAlign.right,
      style: TextStyle(
        height: subtitle != null ? 1.15 : null,
        fontSize: tiles ? 12.5 : 13,
        fontWeight: now || late ? FontWeight.w600 : FontWeight.w400,
        color: dateTone,
      ),
    );

    final dueText = subtitle == null
        ? main
        : Column(
            crossAxisAlignment: CrossAxisAlignment.end,
            mainAxisSize: MainAxisSize.min,
            children: [
              main,
              Text(
                late && (tiny || subtitle.length > 19)
                    ? subtitle.replaceFirst('Просрочено · ', '−')
                    : subtitle,
                semanticsLabel: subtitle,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: TextStyle(
                  height: 1.15,
                  fontSize: 11.5,
                  color: late ? dateTone : c(VectorColor.text2),
                ),
              ),
            ],
          );
    if (interactive && (!tiles || due.isEmpty)) {
      return Semantics(
        label: due.isEmpty ? 'Без срока' : 'Срок $due',
        child: Container(
          padding: late
              ? const EdgeInsets.symmetric(vertical: 3, horizontal: 4)
              : null,
          decoration: late
              ? BoxDecoration(
                  color: c(VectorColor.dangerSoft),
                  borderRadius: BorderRadius.circular(5),
                )
              : null,
          child: Row(
            mainAxisSize: MainAxisSize.min,
            mainAxisAlignment: MainAxisAlignment.end,
            children: [
              VectorIcon(
                due.isEmpty
                    ? Icons.edit_calendar_outlined
                    : Icons.calendar_today_outlined,
                size: 13,
                color: dateTone,
              ),
              const SizedBox(width: 5),
              Flexible(child: dueText),
            ],
          ),
        ),
      );
    }
    final label = !tiles || due.isEmpty
        ? dueText
        : Align(
            alignment: Alignment.centerRight,
            child: Container(
              padding: EdgeInsets.symmetric(
                horizontal: tiny ? 4 : 6,
                vertical: subtitle == null ? 3 : 2,
              ),
              decoration: BoxDecoration(
                color: c(
                  late
                      ? VectorColor.dangerSoft
                      : now
                      ? VectorColor.accentSoft
                      : VectorColor.bg4,
                ),
                borderRadius: BorderRadius.circular(4),
              ),
              child: Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  if (subtitle == null &&
                      !tiny &&
                      (!compact || date.length <= 8)) ...[
                    VectorIcon(
                      Icons.calendar_today_outlined,
                      size: 12,
                      color: dateTone,
                    ),
                    const SizedBox(width: 5),
                  ],
                  Flexible(child: dueText),
                ],
              ),
            ),
          );
    if (interactive) return label;
    return Tooltip(
      message: due.isEmpty
          ? 'Без срока'
          : late
          ? subtitle == null
                ? 'Просрочено · $due'
                : '$due · $subtitle'
          : due,
      child: label,
    );
  }
}

class RowPreferences extends InheritedWidget {
  const RowPreferences({super.key, required this.tasks, required super.child});
  final TaskAppearance tasks;
  static TaskAppearance of(BuildContext context) =>
      context.dependOnInheritedWidgetOfExactType<RowPreferences>()?.tasks ??
      const TaskAppearance();
  @override
  bool updateShouldNotify(RowPreferences oldWidget) =>
      tasks.lines != oldWidget.tasks.lines ||
      tasks.detailed != oldWidget.tasks.detailed;
}
