import 'package:vector/shared/vector_icon.dart';
import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';

import '../../domain/calendar_week.dart';
import '../../shared/calendar_date.dart';
import '../../shared/vector_dialog.dart';
import '../../shared/vector_palette.dart';
import '../../shared/workspace_ui.dart';

class WeekOverview extends StatefulWidget {
  const WeekOverview({
    super.key,
    required this.week,
    required this.today,
    required this.selected,
    required this.returnDay,
    required this.choose,
    required this.move,
    required this.switchRange,
  });

  final CalendarWeek week;
  final String today;
  final String? selected, returnDay;
  final ValueChanged<String> choose;
  final ValueChanged<int> move;
  final VoidCallback switchRange;

  @override
  State<WeekOverview> createState() => _WeekOverviewState();
}

class _WeekOverviewState extends State<WeekOverview> {
  final nodes = List.generate(7, (_) => FocusNode());
  static const labels = ['Пн', 'Вт', 'Ср', 'Чт', 'Пт', 'Сб', 'Вс'];
  CalendarWeek get week => widget.week;
  Color c(VectorColor role) => context.appearance.color(role);

  @override
  void didUpdateWidget(WeekOverview oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.week.first == week.first &&
        oldWidget.selected == widget.selected) {
      return;
    }
    // The positions are reused across ranges. A focused Wednesday must
    // never turn into a second highlighted date after switching weeks.
    for (final (i, node) in nodes.indexed) {
      if (node.hasFocus && week.days[i] != widget.selected) {
        node.unfocus();
      }
    }
  }

  @override
  void dispose() {
    for (final n in nodes) {
      n.dispose();
    }
    super.dispose();
  }

  void _go(int index) {
    final day = shiftCalendarDay(week.first, index);
    widget.choose(day);
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted) return;
      final target = week.days.indexOf(day);
      if (target >= 0) nodes[target].requestFocus();
    });
  }

  Widget _step(int delta) {
    return IconButton(
      key: ValueKey(delta < 0 ? 'week-back' : 'week-next'),
      tooltip: delta < 0 ? 'Предыдущая неделя' : 'Следующая неделя',
      onPressed: () => widget.move(delta),
      constraints: const BoxConstraints.tightFor(width: 30, height: 30),
      padding: EdgeInsets.zero,
      icon: VectorIcon(
        delta < 0 ? Icons.chevron_left : Icons.chevron_right,
        size: 18,
      ),
    );
  }

  Widget _metric(bool event, int count, {bool label = false}) {
    final color = c(event ? VectorColor.accent : VectorColor.success);
    return Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        VectorIcon(
          event ? Icons.calendar_today_outlined : Icons.check_circle_outline,
          size: label ? 15 : 13,
          color: color,
        ),
        const SizedBox(width: 4),
        Text(
          label
              ? '${event ? 'События' : 'Открытые задачи'} · $count'
              : '$count',
          style: TextStyle(
            fontSize: label ? 12.5 : 12,
            fontWeight: FontWeight.w600,
            color: c(label ? VectorColor.text2 : VectorColor.text1),
          ),
        ),
      ],
    );
  }

  Widget _tile(int i, int peak, double width) {
    final day = week.days[i];
    final date = DateTime.parse('${day}T00:00:00Z');
    final selected = day == widget.selected, today = day == widget.today;
    final tasks = week.tasksOn[day]?.length ?? 0,
        events = week.eventsOn[day]?.length ?? 0;
    final total = tasks + events;
    final semantics =
        '${today ? 'Сегодня, ' : ''}${labels[date.weekday - 1]}, ${shortCalendarDate(day, '')}. События · $events. Открытые задачи · $tasks';
    final accent = c(VectorColor.accent);
    final narrow = width < 98;
    final tiny = width < 55;
    final counts = total == 0
        ? const SizedBox.shrink()
        : tiny || total >= 100
        ? Text(
            '$total',
            maxLines: 1,
            style: TextStyle(
              color: c(VectorColor.text1),
              fontSize: 12,
              fontWeight: FontWeight.w600,
            ),
          )
        : Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              if (events > 0) _metric(true, events),
              if (tasks > 0 && events > 0) const SizedBox(width: 6),
              if (tasks > 0) _metric(false, tasks),
            ],
          );
    final caption = Text(
      '${labels[date.weekday - 1]} ${date.day}',
      maxLines: 1,
      style: TextStyle(
        fontSize: 13,
        fontWeight: FontWeight.w600,
        decoration: today ? TextDecoration.underline : null,
        decorationColor: accent,
        decorationThickness: 2,
        color: selected || today
            ? accent
            : c(total == 0 ? VectorColor.text3 : VectorColor.text1),
      ),
    );
    final node = nodes[i];
    return CallbackShortcuts(
      bindings: {
        const SingleActivator(LogicalKeyboardKey.arrowLeft): () => _go(i - 1),
        const SingleActivator(LogicalKeyboardKey.arrowRight): () => _go(i + 1),
        const SingleActivator(LogicalKeyboardKey.home): () => _go(0),
        const SingleActivator(LogicalKeyboardKey.end): () => _go(6),
      },
      child: Semantics(
        button: true,
        selected: selected,
        label: semantics,
        child: Tooltip(
          message: '$semantics\nВыбрать день · ← →',
          excludeFromSemantics: true,
          child: ListenableBuilder(
            listenable: node,
            builder: (_, child) => Material(
              color: selected
                  ? context.surfaceTint(accent, amount: .14)
                  : c(VectorColor.bg1),
              shape: RoundedRectangleBorder(
                borderRadius: BorderRadius.circular(8),
                side: BorderSide(
                  width: node.hasFocus ? 2 : 1,
                  color: node.hasFocus
                      ? c(VectorColor.text1)
                      : selected
                      ? accent
                      : c(VectorColor.stroke2),
                ),
              ),
              child: child,
            ),
            child: InkWell(
              key: ValueKey('week-day:$day'),
              focusNode: node,
              borderRadius: BorderRadius.circular(8),
              onTap: () => _go(i),
              child: ExcludeSemantics(
                child: Padding(
                  padding: EdgeInsets.symmetric(
                    vertical: 7,
                    horizontal: narrow ? 5 : 10,
                  ),
                  child: Column(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      if (narrow) ...[
                        SizedBox(
                          height: 18,
                          width: double.infinity,
                          child: FittedBox(
                            fit: BoxFit.scaleDown,
                            child: caption,
                          ),
                        ),
                        SizedBox(
                          height: 18,
                          width: double.infinity,
                          child: FittedBox(
                            fit: BoxFit.scaleDown,
                            child: counts,
                          ),
                        ),
                      ] else
                        SizedBox(
                          height: 20,
                          child: Row(
                            children: [
                              Flexible(
                                child: FittedBox(
                                  fit: BoxFit.scaleDown,
                                  child: caption,
                                ),
                              ),
                              const SizedBox(width: 4),
                              Expanded(
                                child: Align(
                                  alignment: Alignment.centerRight,
                                  child: FittedBox(
                                    fit: BoxFit.scaleDown,
                                    child: counts,
                                  ),
                                ),
                              ),
                            ],
                          ),
                        ),
                      const SizedBox(height: 5),
                      ClipRRect(
                        borderRadius: BorderRadius.circular(2),
                        child: SizedBox(
                          height: 3,
                          child: Row(
                            children: [
                              if (events > 0)
                                Expanded(
                                  flex: events,
                                  child: ColoredBox(
                                    color: accent,
                                    child: const SizedBox.expand(),
                                  ),
                                ),
                              if (tasks > 0)
                                Expanded(
                                  flex: tasks,
                                  child: ColoredBox(
                                    color: c(VectorColor.success),
                                    child: const SizedBox.expand(),
                                  ),
                                ),
                              if (total < peak)
                                Expanded(
                                  flex: peak - total,
                                  child: ColoredBox(
                                    color: c(VectorColor.stroke2),
                                    child: const SizedBox.expand(),
                                  ),
                                ),
                            ],
                          ),
                        ),
                      ),
                    ],
                  ),
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final dates =
        '${shortCalendarDate(week.first, week.last)} — ${shortCalendarDate(week.last, '')}';
    final back = widget.returnDay;
    final peak = week.days.map(week.load).fold<int>(1, (a, b) => a > b ? a : b);
    final totals = Wrap(
      spacing: 16,
      runSpacing: 4,
      children: [
        _metric(true, week.meetings.length, label: true),
        _metric(false, week.openTasks.length, label: true),
      ],
    );
    final range = Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        if (!week.rolling) _step(-1),
        Flexible(
          child: Text(
            dates,
            key: const ValueKey('week-range'),
            style: TextStyle(
              fontSize: 14,
              fontWeight: FontWeight.w600,
              color: c(VectorColor.text1),
            ),
          ),
        ),
        if (!week.rolling) _step(1),
      ],
    );
    final change = TextButton.icon(
      key: const ValueKey('week-switch'),
      style: vectorActionStyle(appearance: context.appearance).copyWith(
        padding: const WidgetStatePropertyAll(
          EdgeInsets.symmetric(horizontal: 8),
        ),
        minimumSize: const WidgetStatePropertyAll(Size(0, 30)),
        foregroundColor: WidgetStatePropertyAll(c(VectorColor.accent)),
      ),
      icon: VectorIcon(
        back == null ? Icons.today_outlined : Icons.undo,
        size: 15,
      ),
      label: Text(
        back == null
            ? 'Ближайшие 7 дней'
            : 'К неделе ${shortCalendarDate(back, widget.today)}',
      ),
      onPressed: widget.switchRange,
    );
    return LayoutBuilder(
      builder: (_, box) {
        final scale = MediaQuery.textScalerOf(context).scale(1);
        final small = box.maxWidth < 715 * scale;
        final gap = box.maxWidth < 520 ? 4.0 : 6.0;
        final width = (box.maxWidth - gap * 6) / 7 / scale;
        return Padding(
          key: const ValueKey('calendar-week'),
          padding: const EdgeInsets.only(bottom: 10, top: 4),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Wrap(
                alignment: WrapAlignment.spaceBetween,
                crossAxisAlignment: WrapCrossAlignment.center,
                spacing: 8,
                children: [range, if (!small) totals, change],
              ),
              if (small)
                Padding(
                  padding: const EdgeInsets.only(left: 4, top: 3),
                  child: totals,
                ),
              const SizedBox(height: 6),
              Row(
                children: [
                  for (int i = 0; i < 7; i++) ...[
                    if (i != 0) SizedBox(width: gap),
                    Expanded(child: _tile(i, peak, width)),
                  ],
                ],
              ),
            ],
          ),
        );
      },
    );
  }
}
