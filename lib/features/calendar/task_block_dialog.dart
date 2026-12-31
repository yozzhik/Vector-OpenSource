import 'dart:async';

import 'package:vector/shared/vector_icon.dart';
import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';

import '../../data/vector_document.dart';
import '../../data/workspace_store.dart';
import '../../domain/day_plan.dart';
import '../../domain/event_time.dart';
import '../../shared/vector_dialog.dart';
import '../../shared/vector_palette.dart';

class TaskBlockDialog extends StatefulWidget {
  const TaskBlockDialog({super.key, required this.store, required this.edit});
  final WorkspaceStore store;
  final EventEdit edit;

  @override
  State<TaskBlockDialog> createState() => _TaskBlockDialogState();
}

class _TaskBlockDialogState extends State<TaskBlockDialog> {
  Color _c(VectorColor role) => context.appearance.color(role);
  TextStyle get _quiet => TextStyle(fontSize: 13, color: _c(VectorColor.text2));
  late final event = widget.edit.original!;
  late final JsonObject? task;
  late final BlockMove? operation;
  late final StreamSubscription<void> changes;
  final input = TextEditingController();
  final focus = FocusNode();
  Timer? timer;
  int ticket = 0;
  bool editing = false, saving = false, checking = false;
  String? error;
  MovePreview? preview;
  late DateTime date;

  @override
  void initState() {
    super.initState();
    final plan = event['taskPlan'];
    task = plan is Map
        ? readyTasks(widget.edit.data)
              .where(
                (t) =>
                    t['id'] == plan['taskId'] &&
                    t['projectId'] == event['projectId'],
              )
              .firstOrNull
        : null;
    operation = task == null ? null : BlockMove.open(widget.edit, task!);
    changes = widget.store.changes.listen((_) {
      if (!mounted || saving) return;
      if (editing) {
        _invalidate('Данные изменились. Проверьте перенос повторно.');
      } else {
        setState(() {});
      }
    });
  }

  @override
  void dispose() {
    timer?.cancel();
    changes.cancel();
    input.dispose();
    focus.dispose();
    super.dispose();
  }

  String _date(String day) => day.split('-').reversed.join('.');
  String get day => BlockMove.isoDate(date);
  int? get start {
    final t = eventClock(input.text);
    return t == null
        ? null
        : int.parse(t.substring(0, 2)) * 60 + int.parse(t.substring(3));
  }

  void _edit() {
    final w = operation!.original;
    date = DateTime.parse(w.day);
    input.text = planClock(w.start);
    setState(() => editing = true);
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted) focus.requestFocus();
    });
  }

  void _invalidate(String? message) {
    timer?.cancel();
    ticket++;
    setState(() {
      preview = null;
      checking = false;
      error = message;
    });
  }

  void _check() {
    if (saving) return;
    final value = start;
    final op = operation!;
    if (value == null) {
      _invalidate('Введите время в формате ЧЧ:ММ.');
      return;
    }
    _invalidate(null);
    if (day == op.original.day && value == op.original.start) return;
    final request = ticket;
    checking = true;
    timer = Timer(const Duration(milliseconds: 110), () async {
      try {
        final result = await op.preview(widget.store, day, value);
        if (!mounted || ticket != request) return;
        setState(() {
          checking = false;
          preview = result;
        });
      } catch (e) {
        if (mounted && ticket == request) {
          _invalidate(
            e is FormatException ? e.message : 'Не удалось проверить время.',
          );
        }
      }
    });
  }

  Future<void> _confirm() async {
    final result = preview;
    if (saving || result == null || result.problem != null) return;
    setState(() => saving = true);
    try {
      await operation!.confirm(widget.store, result);
      if (mounted) Navigator.pop(context, 'moved');
    } catch (e) {
      if (!mounted) return;
      saving = false;
      _invalidate(
        e is FormatException ? e.message : 'Не удалось перенести блок.',
      );
    }
  }

  Future<void> _chooseDate() async {
    final picked = await showDatePicker(
      context: context,
      initialDate: date,
      firstDate: DateTime(1970),
      lastDate: DateTime(2099, 12, 31),
    );
    if (picked != null && mounted) {
      date = picked;
      _check();
    }
  }

  Widget _adjust(int by) {
    final value = (start ?? operation!.original.start) + by;
    return TextButton(
      style: vectorActionStyle(appearance: context.appearance),
      onPressed: value < 0 || value + operation!.original.minutes > 1440
          ? null
          : () {
              input.text = planClock(value);
              _check();
            },
      child: Text(by < 0 ? '−5 мин' : '+5 мин'),
    );
  }

  Widget _compare(
    String label,
    String day,
    String hours, {
    bool next = false,
  }) => Expanded(
    child: Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text('$label   ·   ${_date(day)}', style: _quiet),
        const SizedBox(height: 3),
        Text(
          hours,
          style: TextStyle(
            fontSize: 21,
            fontWeight: FontWeight.w600,
            color: _c(next ? VectorColor.accent : VectorColor.text1),
          ),
        ),
      ],
    ),
  );

  Widget _editor() {
    final w = operation!.original;
    final value = start;
    final current = preview;
    final problem = error ?? current?.problem;
    final range = value == null || value + w.minutes > 1440
        ? null
        : (start: value, end: value + w.minutes);
    return Column(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Wrap(
          crossAxisAlignment: WrapCrossAlignment.center,
          spacing: 10,
          runSpacing: 10,
          children: [
            TextButton.icon(
              style: vectorActionStyle(appearance: context.appearance),
              onPressed: _chooseDate,
              icon: const VectorIcon(Icons.calendar_today_outlined, size: 16),
              label: Text(_date(day)),
            ),
            SizedBox(
              width: 96,
              child: TextField(
                controller: input,
                focusNode: focus,
                decoration: const InputDecoration(
                  labelText: 'Начало',
                  hintText: 'ЧЧ:ММ',
                ),
                inputFormatters: [
                  FilteringTextInputFormatter.allow(RegExp('[0-9:]')),
                  LengthLimitingTextInputFormatter(5),
                ],
                onTap: () => input.selection = TextSelection(
                  baseOffset: 0,
                  extentOffset: input.text.length,
                ),
                onChanged: (_) => _check(),
              ),
            ),
            _adjust(-5),
            _adjust(5),
          ],
        ),
        const SizedBox(height: 16),
        Row(
          children: [
            _compare('Было', w.day, planRange((start: w.start, end: w.end))),
            Padding(
              padding: const EdgeInsets.only(right: 24),
              child: VectorIcon(
                Icons.arrow_forward,
                size: 18,
                color: _c(VectorColor.text2),
              ),
            ),
            _compare(
              'Стало',
              day,
              range == null ? '—' : planRange(range),
              next: true,
            ),
          ],
        ),
        const SizedBox(height: 9),
        Text('${w.zone}   ·   ${w.minutes} мин', style: _quiet),
        Divider(height: 24, color: _c(VectorColor.stroke3)),
        Semantics(
          liveRegion: true,
          child: Text(
            problem ??
                (checking
                    ? 'Проверяем календарь…'
                    : current == null
                    ? 'Измените дату или начало блока.'
                    : 'Пересечений в календаре нет.'),
            style: problem == null
                ? null
                : TextStyle(color: _c(VectorColor.warn)),
          ),
        ),
        if (current != null)
          for (final warning in current.review.warnings)
            Text(
              warning,
              style: TextStyle(color: _c(VectorColor.warn), fontSize: 13),
            ),
        if (error != null && value != null)
          Align(
            alignment: Alignment.centerLeft,
            child: TextButton(
              onPressed: _check,
              style: vectorActionStyle(appearance: context.appearance),
              child: const Text('Проверить ещё раз'),
            ),
          ),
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
            child: Text('Сохранение переноса…'),
          ),
        ),
      );
    }
    final data = widget.store.document.data;
    final valid = widget.edit.available(data, event['projectId']);
    final canMove = valid && operation?.available(data) == true;
    final canOpen =
        valid && task != null && (canMove || readyTasks(data).contains(task));
    final due = task?['due']?.toString() ?? '';
    final confirm =
        canMove && editing && preview != null && preview!.problem == null;
    return CallbackShortcuts(
      bindings: {
        if (confirm)
          const SingleActivator(
            LogicalKeyboardKey.enter,
            control: true,
            includeRepeats: false,
          ): _confirm,
      },
      child: VectorDialog(
        title: Text(editing ? 'Перенести блок' : 'План задачи'),
        contentWidth: 482,
        content: !valid
            ? const Text(
                'Блок или проект недоступен. Откройте календарь заново.',
              )
            : Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  Text(
                    (canOpen ? task!['title'] : event['title']).toString(),
                    maxLines: 3,
                    overflow: TextOverflow.ellipsis,
                    style: const TextStyle(
                      fontSize: 16,
                      fontWeight: FontWeight.w600,
                    ),
                  ),
                  const SizedBox(height: 14),
                  if (canMove && editing)
                    _editor()
                  else ...[
                    Text(
                      '${_date(eventDay(event['start']))}   ·   ${event["time"]}',
                      style: TextStyle(
                        fontSize: 15,
                        color: _c(VectorColor.accent),
                      ),
                    ),
                    const SizedBox(height: 6),
                    if (!canMove)
                      const Text('Блок или задача недоступны для переноса.'),
                    if (canOpen)
                      Align(
                        alignment: Alignment.centerLeft,
                        child: TextButton.icon(
                          style: vectorActionStyle(
                            appearance: context.appearance,
                          ),
                          onPressed: () => Navigator.pop(context, 'task'),
                          icon: const VectorIcon(Icons.open_in_new, size: 15),
                          label: const Text('Открыть задачу'),
                        ),
                      ),
                  ],
                  const SizedBox(height: 10),
                  if (canMove)
                    Text(
                      'Срок задачи не меняется${due.isEmpty ? "" : " · ${_date(due)}"}',
                      style: _quiet,
                    ),
                  if (!editing)
                    Text(
                      'Удаление блока сохранит задачу и её срок.',
                      style: _quiet,
                    ),
                ],
              ),
        onDelete: !valid || editing
            ? null
            : () => Navigator.pop(context, 'delete'),
        confirmLabel: editing ? 'Сохранить перенос' : 'Перенести блок',
        onConfirm: !canMove
            ? null
            : !editing
            ? _edit
            : confirm
            ? _confirm
            : null,
      ),
    );
  }
}
