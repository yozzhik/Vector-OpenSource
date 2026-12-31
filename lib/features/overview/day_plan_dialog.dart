import 'dart:async';

import 'package:vector/shared/vector_icon.dart';
import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';

import '../../data/calendar_zones.dart';
import '../../data/vector_document.dart';
import '../../data/workspace_store.dart';
import '../../domain/day_plan.dart';
import '../../domain/ics_import.dart';
import '../../shared/vector_dialog.dart';
import '../../shared/vector_palette.dart';
import '../projects/projects.dart';
import 'overview_tasks.dart';

part 'day_schedule_dialog.dart';

mixin _WindowControls<T extends StatefulWidget> on State<T> {
  Color _c(VectorColor role) => context.appearance.color(role);
  TextStyle get _quiet =>
      TextStyle(fontSize: 12.5, color: _c(VectorColor.text2));
  final begin = TextEditingController(), end = TextEditingController();
  final avoid = <String>{};
  DateTime date = DateTime.now();
  String zone = 'Europe/Moscow';
  void calculate();
  void markerChanged(DayReview r);
  @override
  void dispose() {
    begin.dispose();
    end.dispose();
    super.dispose();
  }

  int? parse(String s) {
    if (s == '24:00') return 1440;
    final m = RegExp(r'^([01]?\d|2[0-3]):([0-5]\d)$').firstMatch(s);
    return m == null ? null : int.parse(m[1]!) * 60 + int.parse(m[2]!);
  }

  Future<void> day() async {
    final value = await showDatePicker(
      context: context,
      initialDate: date,
      firstDate: DateTime(1970),
      lastDate: DateTime(2099, 12, 31),
    );
    if (value != null && mounted) {
      date = value;
      calculate();
    }
  }

  Widget _number(TextEditingController c, String label, {bool time = false}) =>
      SizedBox(
        width: 82,
        child: TextField(
          controller: c,
          decoration: InputDecoration(
            labelText: label,
            hintText: time ? 'ЧЧ:ММ' : 'мин',
          ),
          keyboardType: time ? TextInputType.datetime : TextInputType.number,
          inputFormatters: [
            FilteringTextInputFormatter.allow(
              time ? RegExp('[0-9:]') : RegExp('[0-9]'),
            ),
            LengthLimitingTextInputFormatter(time ? 5 : 4),
          ],
          onChanged: (_) => calculate(),
        ),
      );

  Widget _preset(String label, bool active, VoidCallback action) => TextButton(
    style: vectorActionStyle(appearance: context.appearance).copyWith(
      minimumSize: const WidgetStatePropertyAll(Size(40, 34)),
      padding: const WidgetStatePropertyAll(
        EdgeInsets.symmetric(horizontal: 10),
      ),
      foregroundColor: active
          ? WidgetStatePropertyAll(_c(VectorColor.accent))
          : null,
      backgroundColor: active
          ? WidgetStatePropertyAll(_c(VectorColor.accentSoft))
          : null,
    ),
    onPressed: action,
    child: Text(label),
  );

  Widget _window({bool inline = false}) {
    final dayLabel = isoDay(date).split('-').reversed.join('.');
    Widget step(int delta) {
      final target = DateTime(date.year, date.month, date.day + delta);
      return IconButton(
        tooltip: delta > 0 ? 'Следующий день' : 'Предыдущий день',
        icon: VectorIcon(
          delta > 0 ? Icons.chevron_right : Icons.chevron_left,
          size: 18,
        ),
        style: IconButton.styleFrom(
          minimumSize: const Size(30, 34),
          tapTargetSize: MaterialTapTargetSize.shrinkWrap,
        ),
        onPressed: target.year < 1970 || target.year > 2099
            ? null
            : () {
                date = target;
                calculate();
              },
      );
    }

    final dateRow = Row(
      children: [
        step(-1),
        TextButton.icon(
          style: vectorActionStyle(appearance: context.appearance),
          onPressed: day,
          icon: const VectorIcon(Icons.calendar_today_outlined, size: 16),
          label: Text(dayLabel),
        ),
        step(1),
        const SizedBox(width: 8),
        Expanded(
          child: DropdownButtonFormField<String>(
            isExpanded: true,
            initialValue: zone,
            decoration: const InputDecoration(labelText: 'Часовой пояс'),
            items: [
              for (final z in calendarZones.keys)
                DropdownMenuItem(
                  value: z,
                  child: Text(z, overflow: TextOverflow.ellipsis),
                ),
            ],
            onChanged: (v) {
              if (v != null) {
                zone = v;
                calculate();
              }
            },
          ),
        ),
      ],
    );
    final times = Wrap(
      spacing: 8,
      runSpacing: 8,
      crossAxisAlignment: WrapCrossAlignment.center,
      children: [
        _number(begin, 'От', time: true),
        _number(end, 'До', time: true),
        for (final pair in [('09:00', '18:00'), ('18:00', '21:00')])
          _preset(
            '${pair.$1}–${pair.$2}',
            begin.text == pair.$1 && end.text == pair.$2,
            () {
              begin.text = pair.$1;
              end.text = pair.$2;
              calculate();
            },
          ),
      ],
    );
    if (inline) {
      return Row(
        children: [
          Expanded(child: dateRow),
          const SizedBox(width: 16),
          times,
        ],
      );
    }
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      mainAxisSize: MainAxisSize.min,
      children: [dateRow, const SizedBox(height: 14), times],
    );
  }

  List<Widget> _calendarInfo(DayReview r) {
    final warning = TextStyle(color: _c(VectorColor.warn), fontSize: 13);
    return <Widget>[
      if (r.busy.isNotEmpty || r.transparent > 0)
        Text(
          [
            if (r.busy.isNotEmpty)
              'Занято  ·  ${r.busy.map(planRange).join(', ')}',
            if (r.transparent > 0) 'Без блокировки  ·  ${r.transparent}',
          ].join('     '),
          style: _quiet,
        ),
      if (avoid.isNotEmpty && r.markers.isEmpty)
        Text('Здесь нет отметки. Это не гарантирует выходной.', style: warning),
      for (final s in r.warnings)
        Padding(
          padding: const EdgeInsets.only(top: 6),
          child: Text(s, style: warning),
        ),
      for (final marker in r.markers)
        Row(
          children: [
            Checkbox(
              value: avoid.contains(marker),
              activeColor: _c(VectorColor.accent),
              checkColor: _c(VectorColor.onAccent),
              semanticLabel: 'Избегать дней с отметкой «$marker»',
              onChanged: (v) => setState(() {
                if (v == true) {
                  avoid.add(marker);
                } else {
                  avoid.remove(marker);
                }
                markerChanged(r);
              }),
            ),
            Expanded(
              child: Text('Избегать дней с отметкой «$marker»', style: _quiet),
            ),
          ],
        ),
    ];
  }
}

class DayPlanDialog extends StatefulWidget {
  const DayPlanDialog({super.key, required this.store, required this.initial});
  final WorkspaceStore store;
  final JsonObject initial;
  @override
  State<DayPlanDialog> createState() => _DayPlanDialogState();
}

class _DayPlanDialogState extends State<DayPlanDialog>
    with _WindowControls<DayPlanDialog> {
  late final data = widget.store.document.data;
  late final choices = readyTasks(data);
  late final names = {
    for (final p in calendarProjects(data)) p['id']: p['title'],
  };
  late DayPlanner planner = DayPlanner(
    data,
    choices.contains(widget.initial) ? widget.initial : choices.first,
  );
  final minutes = TextEditingController();
  bool saving = false, loading = false;
  int? pick;
  int generation = 0;
  Timer? timer;
  String? error;
  DayReview? review;

  @override
  void dispose() {
    timer?.cancel();
    minutes.dispose();
    super.dispose();
  }

  @override
  void markerChanged(DayReview r) => pick = r.gaps(avoid).firstOrNull?.start;

  @override
  void calculate() {
    final request = ++generation;
    timer?.cancel();
    final a = parse(begin.text),
        b = parse(end.text),
        n = int.tryParse(minutes.text);
    setState(() {
      loading = false;
      pick = null;
      review = null;
      error = null;
      if (begin.text.isEmpty || end.text.isEmpty || minutes.text.isEmpty) {
        return;
      }
      if (a == null || b == null || a >= b || n == null || n < 1 || n > 1440) {
        error =
            'Введите время в формате ЧЧ:ММ и длительность от 1 до 1440 минут.';
        return;
      }
      final window = (
        day: isoDay(date),
        zone: zone,
        start: a,
        end: b,
        minutes: n,
      );
      loading = true;
      timer = Timer(const Duration(milliseconds: 120), () async {
        try {
          final result = await reviewDay(data, window);
          if (!mounted || generation != request) return;
          setState(() {
            review = result;
            loading = false;
            pick = result.gaps(avoid).firstOrNull?.start;
          });
        } catch (e) {
          if (!mounted || generation != request) return;
          setState(() {
            error = e is FormatException
                ? e.message
                : 'Не удалось проверить календарь';
            loading = false;
          });
        }
      });
    });
  }

  Future<void> save() async {
    final value = review, start = pick;
    if (saving || start == null || value == null) return;
    setState(() => saving = true);
    try {
      final event = await planner.confirm(
        widget.store,
        value,
        start,
        avoid,
        () => newEntityId('ev'),
      );
      if (mounted) Navigator.pop(context, (event: event, created: true));
    } on FormatException catch (e) {
      if (mounted) {
        setState(() {
          saving = false;
          error = e.message;
          review = null;
          pick = null;
        });
      }
    }
  }

  Widget _form() {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      mainAxisSize: MainAxisSize.min,
      children: [
        _window(),
        const SizedBox(height: 12),
        Wrap(
          spacing: 8,
          runSpacing: 8,
          crossAxisAlignment: WrapCrossAlignment.center,
          children: [
            _number(minutes, 'Минут'),
            for (final n in ['25', '60', '90'])
              _preset('$n мин', minutes.text == n, () {
                minutes.text = n;
                calculate();
              }),
          ],
        ),
        Divider(height: 25, color: _c(VectorColor.stroke3)),
        ConstrainedBox(
          constraints: const BoxConstraints(minHeight: 138),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              if (error != null)
                Row(
                  children: [
                    Expanded(
                      child: Text(
                        error!,
                        style: TextStyle(color: _c(VectorColor.warn)),
                      ),
                    ),
                    TextButton(
                      onPressed: calculate,
                      child: const Text('Проверить'),
                    ),
                  ],
                )
              else if (review case final r?)
                _result(r)
              else
                Text(
                  loading ? 'Проверяем календарь…' : 'Выберите окно и длительность или введите свои значения.',
                  style: _quiet,
                ),
            ],
          ),
        ),
        const SizedBox(height: 10),
        Text(
          'Учтены только события этого пространства. Срок задачи не изменится.',
          style: _quiet,
        ),
      ],
    );
  }

  Widget _result(DayReview r) {
    final gaps = r.gaps(avoid);
    final blocked = r.markers.any(avoid.contains);
    final warning = TextStyle(color: _c(VectorColor.warn), fontSize: 13);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      mainAxisSize: MainAxisSize.min,
      children: [
        ..._calendarInfo(r),
        if (r.blockers.isNotEmpty)
          Text(r.blockers.join('\n'), style: warning)
        else if (blocked)
          Text('День исключён по выбранной отметке.', style: warning)
        else if (gaps.isEmpty)
          Text(
            r.earliest >= r.window.end
                ? 'Окно уже прошло. Выберите другое время.'
                : 'Нет непрерывного интервала на ${r.window.minutes} мин. Расширьте окно или сократите длительность.',
            style: warning,
          )
        else ...[
          const SizedBox(height: 8),
          for (final gap in gaps)
            Padding(
              padding: const EdgeInsets.only(bottom: 4),
              child: Material(
                color: _c(
                  pick == gap.start ? VectorColor.accentSoft : VectorColor.bg3,
                ),
                borderRadius: BorderRadius.circular(5),
                child: Semantics(
                  selected: pick == gap.start,
                  button: true,
                  child: InkWell(
                    onTap: () => setState(() => pick = gap.start),
                    focusColor: _c(VectorColor.accentLine),
                    child: Padding(
                      padding: const EdgeInsets.symmetric(
                        horizontal: 12,
                        vertical: 9,
                      ),
                      child: Row(
                        children: [
                          VectorIcon(
                            pick == gap.start
                                ? Icons.radio_button_checked
                                : Icons.radio_button_unchecked,
                            size: 17,
                            color: _c(
                              pick == gap.start
                                  ? VectorColor.accent
                                  : VectorColor.text3,
                            ),
                          ),
                          const SizedBox(width: 10),
                          Expanded(
                            child: Text(
                              planRange(r.slot(gap.start)),
                              style: TextStyle(
                                color: _c(
                                  pick == gap.start
                                      ? VectorColor.accent
                                      : VectorColor.text1,
                                ),
                                fontWeight: FontWeight.w600,
                                fontSize: 15,
                              ),
                            ),
                          ),
                          Flexible(
                            child: Text(
                              gap.end - gap.start == r.window.minutes
                                  ? 'Ровно ${r.window.minutes} мин'
                                  : 'Окно ${planRange(gap)}',
                              style: _quiet,
                            ),
                          ),
                        ],
                      ),
                    ),
                  ),
                ),
              ),
            ),
        ],
      ],
    );
  }

  @override
  Widget build(BuildContext context) {
    if (saving) {
      return const PopScope(
        canPop: false,
        child: Center(
          child: Material(
            color: Colors.transparent,
            child: Text('Сохранение плана…'),
          ),
        ),
      );
    }
    final current = widget.store.document.data;
    final valid =
        choices.isNotEmpty &&
        identical(data, current) &&
        data['activeWs'] == planner.space;
    final existing = valid ? existingPlan(current, planner.task['id']) : null;
    final canSave = valid && existing == null && pick != null;
    return CallbackShortcuts(
      bindings: {
        if (canSave)
          const SingleActivator(LogicalKeyboardKey.enter, control: true): save,
      },
      child: VectorDialog(
        title: const Text('Подобрать время'),
        contentWidth: 552,
        content: !valid
            ? const Text('Нет доступных задач для планирования.')
            : Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  DropdownButtonFormField<JsonObject>(
                    initialValue: planner.task,
                    isExpanded: true,
                    autofocus: true,
                    decoration: const InputDecoration(
                      labelText: 'Готовая задача',
                    ),
                    items: [
                      for (final t in choices)
                        DropdownMenuItem(
                          value: t,
                          child: Tooltip(
                            message: t['title'],
                            child: Text(
                              '${names[t['projectId']] ?? 'Личные'}  ·  ${t['title']}',
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                            ),
                          ),
                        ),
                    ],
                    onChanged: (t) {
                      if (t == null) return;
                      planner = DayPlanner(data, t);
                      calculate();
                    },
                  ),
                  const SizedBox(height: 14),
                  if (existing != null) ...[
                    const Text(
                      'Задача уже запланирована',
                      style: TextStyle(fontWeight: FontWeight.w600),
                    ),
                    Text(
                      '${existing['start'].toString().split('-').reversed.join('.')}  ·  ${existing['time']}',
                    ),
                  ] else
                    _form(),
                ],
              ),
        confirmLabel: existing != null
            ? 'Открыть план'
            : 'Добавить в календарь',
        onConfirm: existing != null
            ? () => Navigator.pop(context, (event: existing, created: false))
            : canSave
            ? save
            : null,
      ),
    );
  }
}
