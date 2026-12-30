part of 'overview_page.dart';

extension _Today on OverviewPageState {
  Widget _toolbar(double width, bool first) {
    final date = fullDate(now).split(', ');
    return Row(
      children: [
        Expanded(
          child: Tooltip(
            message: 'Открыть события',
            child: InkWell(
              onTap: widget.openEvents,
              child: Row(
                children: [
                  Flexible(
                    child: Text(
                      date.last.split(' ').take(2).join(' '),
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: TextStyle(
                        fontSize: width < 500 ? 19 : 23,
                        fontWeight: FontWeight.w600,
                        letterSpacing: -.45,
                      ),
                    ),
                  ),
                  if (width >= 560) ...[
                    const SizedBox(width: 12),
                    Text(date.first, style: _muted.copyWith(fontSize: 14)),
                  ],
                ],
              ),
            ),
          ),
        ),
        if (width >= 495)
          TextButton.icon(
            style: vectorActionStyle(appearance: context.appearance),
            onPressed: writing ? null : _schedule,
            icon: const Icon(Icons.view_agenda_outlined, size: 16),
            label: const Text('План дня'),
          )
        else
          IconButton(
            tooltip: 'План дня',
            style: _button,
            onPressed: writing ? null : _schedule,
            icon: const Icon(Icons.view_agenda_outlined, size: 16),
          ),
        if (!first)
          TextButton.icon(
            onPressed: widget.createProject,
            icon: const VectorIcon(Icons.add, size: 15),
            label: const Text('Проект'),
            style: TextButton.styleFrom(foregroundColor: _c(VectorColor.text2)),
          ),
        if (width >= 380) const SizedBox(width: 10),
        Tooltip(
          message: 'Новое дело (N)',
          child: TextButton.icon(
            onPressed: writing ? null : newTask,
            icon: const VectorIcon(Icons.add, size: 16),
            label: const Text('Задача'),
            style: TextButton.styleFrom(
              backgroundColor: _c(VectorColor.accentSoft),
              minimumSize: const Size(0, 32),
              tapTargetSize: MaterialTapTargetSize.shrinkWrap,
              shape: RoundedRectangleBorder(
                borderRadius: BorderRadius.circular(5),
              ),
            ),
          ),
        ),
      ],
    );
  }

  String _reason(JsonObject task) {
    final raw = task['due']?.toString() ?? '';
    final date = DateTime.tryParse(raw);
    final deadline = date == null
        ? 'Без срока'
        : raw == isoDay(now)
        ? 'Сегодня'
        : raw == isoDay(DateTime(now.year, now.month, now.day + 1))
        ? 'Завтра'
        : '${date.isBefore(now) ? "Просрочено · " : "До "}${date.day.toString().padLeft(2, "0")}.${date.month.toString().padLeft(2, "0")}.${date.year}';
    return task['priority'] == 'high'
        ? '$deadline   ·   Высокая важность'
        : deadline;
  }

  Widget _trail(IconData icon, String title, VoidCallback go) => Flexible(
    child: Tooltip(
      message: title,
      child: InkWell(
        onTap: go,
        child: Padding(
          padding: const EdgeInsets.symmetric(vertical: 6),
          child: Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              VectorIcon(icon, size: 16, color: _c(VectorColor.accent)),
              const SizedBox(width: 8),
              Flexible(
                child: Text(
                  title,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(fontSize: 14, color: _c(VectorColor.text2)),
                ),
              ),
            ],
          ),
        ),
      ),
    ),
  );

  Widget _today(double width, bool first) {
    final task = data.next, project = data.nextProject, goal = data.nextGoal;
    final progress = project == null
        ? null
        : data.targets[(type: 'project', id: project['id'] as String)];
    final title =
        task?['title']?.toString() ??
        (first ? 'Создать первый проект' : 'Открыть приоритеты');
    final accent = _c(VectorColor.accent);
    final compact = width < 620;
    return DecoratedBox(
      decoration: BoxDecoration(
        gradient: LinearGradient(
          colors: [
            Color.alphaBlend(
              _c(VectorColor.accentSoft).withValues(alpha: .09),
              _c(VectorColor.bg2),
            ),
            _c(VectorColor.bg2),
          ],
          stops: const [0, .68],
        ),
        border: Border(left: BorderSide(color: accent, width: 3)),
      ),
      child: Material(
        color: Colors.transparent,
        child: Padding(
          padding: EdgeInsets.fromLTRB(
            compact ? 14 : 22,
            16,
            compact ? 12 : 25,
            12,
          ),
          child: Row(
            children: [
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Wrap(
                      spacing: 16,
                      runSpacing: 4,
                      crossAxisAlignment: WrapCrossAlignment.center,
                      children: [
                        Text(
                          task == null ? 'ПЛАНИРОВАНИЕ' : 'БЛИЖАЙШЕЕ ДЕЛО',
                          style: TextStyle(
                            color: accent,
                            fontSize: 11.5,
                            fontWeight: FontWeight.w700,
                            letterSpacing: 1.55,
                          ),
                        ),
                        if (task != null)
                          TextButton.icon(
                            style:
                                vectorActionStyle(
                                  appearance: context.appearance,
                                ).copyWith(
                                  minimumSize: const WidgetStatePropertyAll(
                                    Size(0, 27),
                                  ),
                                  padding: const WidgetStatePropertyAll(
                                    EdgeInsets.symmetric(horizontal: 9),
                                  ),
                                  foregroundColor: WidgetStatePropertyAll(
                                    accent,
                                  ),
                                  backgroundColor: WidgetStatePropertyAll(
                                    _c(VectorColor.accentSoft),
                                  ),
                                ),
                            icon: const Icon(Icons.schedule_outlined, size: 15),
                            label: const Text('Подобрать время'),
                            onPressed: writing ? null : () => _plan(task),
                          ),
                        if (task != null)
                          Text(
                            _reason(task),
                            style: _muted.copyWith(
                              fontSize: 13,
                              color: _c(VectorColor.text2),
                            ),
                          ),
                      ],
                    ),
                    const SizedBox(height: 6),
                    Tooltip(
                      message: task == null ? title : 'Открыть задачу · $title',
                      child: InkWell(
                        key: const ValueKey('overview-next'),
                        onTap: task == null
                            ? (first ? widget.createProject : widget.openFocus)
                            : () => widget.openTask(task),
                        child: Row(
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            Flexible(
                              child: Text(
                                title,
                                maxLines: 2,
                                overflow: TextOverflow.ellipsis,
                                style: TextStyle(
                                  fontSize: compact
                                      ? 22
                                      : width < 900
                                      ? 26
                                      : 31,
                                  height: 1.2,
                                  fontWeight: FontWeight.w600,
                                  letterSpacing: -.65,
                                ),
                              ),
                            ),
                            const SizedBox(width: 12),
                            Icon(
                              Icons.arrow_outward,
                              size: compact ? 18 : 22,
                              color: accent,
                            ),
                          ],
                        ),
                      ),
                    ),
                    const SizedBox(height: 5),
                    if (task == null)
                      Padding(
                        padding: const EdgeInsets.symmetric(vertical: 6),
                        child: Text(
                          first
                              ? 'Объедините задачи и заметки в одном месте.'
                              : 'Свяжите главное с задачами и проектами.',
                          style: _muted.copyWith(fontSize: 14),
                        ),
                      )
                    else
                      Row(
                        children: [
                          if (project != null)
                            _trail(
                              Icons.folder_outlined,
                              project['title'].toString(),
                              () => widget.openProject(project['id']),
                            )
                          else
                            Flexible(
                              child: Text('Личные задачи', style: _muted),
                            ),
                          if (goal != null) ...[
                            Padding(
                              padding: const EdgeInsets.symmetric(
                                horizontal: 10,
                              ),
                              child: Icon(
                                Icons.arrow_forward,
                                size: 15,
                                color: _muted.color,
                              ),
                            ),
                            _trail(
                              Icons.track_changes,
                              goal['title'].toString(),
                              () => widget.openGoal(goal['id']),
                            ),
                          ],
                        ],
                      ),
                  ],
                ),
              ),
              if (!compact && progress != null && progress.total > 0) ...[
                const SizedBox(width: 20),
                Tooltip(
                  message:
                      'Выполнено в проекте · ${progress.done} из ${progress.total}',
                  child: InkWell(
                    onTap: () => widget.openProject(project!['id']),
                    child: _ProjectDial(progress.done, progress.total),
                  ),
                ),
              ],
            ],
          ),
        ),
      ),
    );
  }
}

class _ProjectDial extends StatelessWidget {
  const _ProjectDial(this.done, this.total);
  final int done, total;
  @override
  Widget build(BuildContext context) => CustomPaint(
    painter: _DialTicks(done / total, context.appearance),
    child: SizedBox.square(
      dimension: 102,
      child: Center(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Text(
              '${(100 * done / total).round()}%',
              style: const TextStyle(fontSize: 21, fontWeight: FontWeight.w600),
            ),
            Text(
              'проект',
              style: TextStyle(
                fontSize: 12,
                color: context.appearance.color(VectorColor.text3),
              ),
            ),
          ],
        ),
      ),
    ),
  );
}

class _DialTicks extends CustomPainter {
  const _DialTicks(this.value, this.appearance);
  final VectorAppearance appearance;
  Color _c(VectorColor role) => appearance.color(role);
  final double value;
  @override
  void paint(Canvas canvas, Size size) {
    final paint = Paint()..strokeWidth = 2;
    canvas.save();
    canvas.translate(size.width / 2, size.height / 2);
    canvas.rotate(-math.pi * .8);
    for (var i = 0; i < 49; i++) {
      paint.color = _c(
        i < 49 * value ? VectorColor.accent : VectorColor.stroke3,
      );
      canvas.drawLine(
        Offset(0, i % 6 == 0 ? -39 : -43),
        const Offset(0, -49),
        paint,
      );
      canvas.rotate(math.pi / 30);
    }
    canvas.restore();
  }

  @override
  bool shouldRepaint(_DialTicks oldDelegate) =>
      value != oldDelegate.value || appearance != oldDelegate.appearance;
}
