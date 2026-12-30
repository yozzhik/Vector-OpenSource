import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';

import '../../data/calendar_zones.dart';
import '../../data/vector_document.dart';
import '../../data/workspace_store.dart';
import '../../domain/event_time.dart';
import '../../domain/ics_import.dart';
import '../../shared/vector_dialog.dart';
import '../../shared/vector_palette.dart';
import '../../shared/vector_view_toggle.dart';

class EventDialog extends StatefulWidget {
  const EventDialog({
    super.key,
    required this.store,
    required this.edit,
    required this.day,
  });
  final WorkspaceStore store;
  final EventEdit edit;
  final String day;
  @override
  State<EventDialog> createState() => _EventDialogState();
}

class _EventDialogState extends State<EventDialog> {
  Color _c(VectorColor role) => context.appearance.color(role);
  TextStyle get _quiet =>
      TextStyle(fontSize: 12.5, color: _c(VectorColor.text2));
  late final event = widget.edit.original;
  late final source = event?['icsImport'] as Map?;
  late final local = event?['localInterval'] as Map?;
  late final oldTime = event?['time']?.toString() ?? '';
  late String title = event?['title']?.toString() ?? '';
  late final note = TextEditingController(text: event?['note']?.toString());
  late final begin = TextEditingController(
    text: local?['begin'] ?? eventClock(oldTime),
  );
  late final finish = TextEditingController(text: local?['finish']);
  late String start = eventDay(event?['start'] ?? widget.day);
  late String end = eventDay(local?['endDay'] ?? event?['end'] ?? start);
  late bool allDay =
      local?['allDay'] ??
      source?['allDay'] ??
      (event != null && oldTime.isEmpty);
  late String? zone = local?['zone'] ?? source?['zone'];
  late String? project = event == null
      ? widget.edit.originProject as String?
      : event?['projectId'];
  late String? localChoice = event?['localTransp'];
  late bool editingTime = source == null || local != null;
  bool dirty = false, saving = false;
  String? error;

  @override
  void dispose() {
    for (final c in [note, begin, finish]) {
      c.dispose();
    }
    super.dispose();
  }

  void change([VoidCallback? fn]) {
    if (saving || !mounted) return;
    setState(() {
      fn?.call();
      dirty = true;
      error = null;
    });
  }

  Future<void> save({bool delete = false}) async {
    if (saving) return;
    setState(() {
      saving = true;
      error = null;
    });
    try {
      final result = await widget.edit.commit(
        widget.store,
        title: title,
        note: note.text,
        projectId: project,
        localTransp: localChoice,
        delete: delete,
        hours: editingTime
            ? (
                start: start,
                end: end,
                allDay: allDay,
                begin: begin.text,
                finish: finish.text,
                zone: zone,
              )
            : null,
      );
      if (mounted) Navigator.pop(context, (event: result));
    } catch (e) {
      if (mounted) {
        setState(() {
          saving = false;
          error = e is FormatException
              ? e.message
              : 'Не удалось проверить событие. Проверьте даты и пояс.';
        });
      }
    }
  }

  Future<void> pickDate(bool first) async {
    final now = DateTime.now();
    final initial = DateTime.tryParse(first ? start : end);
    final picked = await showDatePicker(
      context: context,
      initialDate:
          initial != null && initial.year >= 1970 && initial.year <= 2099
          ? initial
          : now,
      firstDate: DateTime(1970),
      lastDate: DateTime(2099, 12, 31),
    );
    if (picked == null || !mounted) return;
    final day = picked.toIso8601String().substring(0, 10);
    change(() {
      if (first) {
        if (end == start) end = day;
        start = day;
      } else {
        end = day;
      }
    });
  }

  Widget dateButton(bool first) {
    final raw = first ? start : end;
    final date = DateTime.tryParse(raw);
    final label = date == null
        ? 'Указать дату'
        : raw.split('-').reversed.join('.');
    final hint = first
        ? 'Начало'
        : allDay
        ? 'Последний день'
        : 'Окончание';
    return OutlinedButton.icon(
      style: OutlinedButton.styleFrom(
        minimumSize: const Size(0, 37),
        padding: const EdgeInsets.symmetric(horizontal: 10),
        side: BorderSide(color: _c(VectorColor.stroke3)),
      ),
      onPressed: () => pickDate(first),
      icon: const Icon(Icons.calendar_today_outlined, size: 15),
      label: Text(label, semanticsLabel: '$hint $label'),
    );
  }

  Widget clock(TextEditingController c, String label) => SizedBox(
    width: 90,
    child: TextField(
      controller: c,
      decoration: InputDecoration(labelText: label, hintText: 'ЧЧ:ММ'),
      keyboardType: TextInputType.datetime,
      onChanged: (_) => change(),
      inputFormatters: [
        FilteringTextInputFormatter.allow(RegExp('[0-9:]')),
        LengthLimitingTextInputFormatter(5),
      ],
    ),
  );

  Widget _dates() {
    final next = DateTime.tryParse('${start}T00:00:00Z')
        ?.add(const Duration(days: 1))
        .toIso8601String()
        .substring(0, 10);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      mainAxisSize: MainAxisSize.min,
      children: [
        Wrap(
          crossAxisAlignment: WrapCrossAlignment.center,
          spacing: 10,
          runSpacing: 6,
          children: [
            VectorViewToggle(
              first: 'С указанием времени',
              second: 'Весь день',
              showSecond: allDay,
              onChanged: (v) => change(() => allDay = v),
            ),
            if (!allDay && next != null)
              TextButton(
                style: vectorActionStyle(appearance: context.appearance),
                onPressed: () => change(() => end = next),
                child: const Text('Конец на следующий день'),
              ),
          ],
        ),
        if (event != null &&
            local == null &&
            source == null &&
            oldTime.isNotEmpty)
          Text(
            'Было указано «$oldTime». Уточните интервал или выберите весь день.',
            style: _quiet,
          ),
        const SizedBox(height: 10),
        Wrap(
          crossAxisAlignment: WrapCrossAlignment.center,
          spacing: 9,
          runSpacing: 10,
          children: [
            dateButton(true),
            if (!allDay) clock(begin, 'Начало'),
            const Icon(Icons.arrow_forward, size: 15),
            dateButton(false),
            if (!allDay) clock(finish, 'Конец'),
            if (allDay) Text('Последний день включён', style: _quiet),
          ],
        ),
        if (!allDay) ...[
          const SizedBox(height: 12),
          DropdownButtonFormField<String>(
            isExpanded: true,
            initialValue: calendarZones.containsKey(zone) ? zone : null,
            decoration: const InputDecoration(
              labelText: 'Часовой пояс',
              hintText: 'Выберите пояс',
            ),
            items: [
              for (final z in calendarZones.keys)
                DropdownMenuItem(value: z, child: Text(z)),
            ],
            onChanged: (v) => change(() => zone = v),
          ),
        ],
      ],
    );
  }

  Widget _busy() {
    final selected =
        localChoice ?? (event == null ? 'UNKNOWN' : eventAvailability(event!));
    return Wrap(
      crossAxisAlignment: WrapCrossAlignment.center,
      spacing: 6,
      runSpacing: 4,
      children: [
        Text('Занятость', style: _quiet),
        for (final item in availabilityLabels.entries)
          Semantics(
            selected: item.key == selected,
            child: TextButton(
              style: vectorActionStyle(appearance: context.appearance).copyWith(
                minimumSize: const WidgetStatePropertyAll(Size(54, 32)),
                padding: const WidgetStatePropertyAll(
                  EdgeInsets.symmetric(horizontal: 11),
                ),
                backgroundColor: WidgetStatePropertyAll(
                  _c(
                    selected == item.key
                        ? VectorColor.accentSoft
                        : VectorColor.bg3,
                  ),
                ),
                foregroundColor: WidgetStatePropertyAll(
                  _c(
                    selected == item.key
                        ? VectorColor.accent
                        : VectorColor.text2,
                  ),
                ),
              ),
              onPressed: () => change(() => localChoice = item.key),
              child: Text(item.value),
            ),
          ),
      ],
    );
  }

  Widget _body(List<JsonObject> projects) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      mainAxisSize: MainAxisSize.min,
      children: [
        DialogTitleField(
          label: 'Название события',
          initialValue: title,
          onChanged: (value) => change(() => title = value),
        ),
        const SizedBox(height: 10),
        if (source case final meta?) ...[
          Text(
            [
              'ICS',
              meta['allDay'] == true ? 'Весь день' : meta['zone'],
              availabilityLabels[meta['transp']] ?? 'Занятость неизвестна',
            ].join('  ·  '),
            style: _quiet,
          ),
          Text(
            '${meta['beginLabel']}  →  ${meta['endLabel']}${meta['allDay'] == true ? ' (не включая)' : ''}',
            style: _quiet,
          ),
          if (local == null)
            Align(
              alignment: Alignment.centerLeft,
              child: TextButton(
                style: vectorActionStyle(appearance: context.appearance),
                onPressed: () => change(() => editingTime = !editingTime),
                child: Text(
                  editingTime
                      ? 'Оставить время источника'
                      : 'Изменить время здесь',
                ),
              ),
            ),
          if (local != null) const SizedBox(height: 8),
        ],
        if (editingTime) _dates(),
        const SizedBox(height: 9),
        _busy(),
        if (source != null)
          Text(
            'Мой выбор действует только для этой встречи. Файл ICS не меняется.',
            style: _quiet,
          )
        else if ((localChoice ?? 'UNKNOWN') == 'UNKNOWN')
          Text(
            'Пока занятость неизвестна, подбор исключит ${allDay ? 'этот день' : 'этот интервал'}.',
            style: _quiet,
          )
        else if (allDay && localChoice == 'TRANSPARENT')
          Text(
            'Отметка без часов. При подборе день можно исключить по названию.',
            style: _quiet,
          ),
        const SizedBox(height: 12),
        DropdownButtonFormField<String>(
          isExpanded: true,
          initialValue: project ?? '',
          decoration: const InputDecoration(labelText: 'Проект'),
          items: [
            const DropdownMenuItem(value: '', child: Text('Без проекта')),
            for (final p in projects)
              DropdownMenuItem(
                value: p['id'] as String,
                child: Text(
                  p['title']?.toString() ?? '',
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                ),
              ),
          ],
          onChanged: (v) => change(() => project = v == '' ? null : v),
        ),
        const SizedBox(height: 12),
        TextField(
          controller: note,
          minLines: 1,
          maxLines: 3,
          decoration: const InputDecoration(labelText: 'Заметка'),
          onChanged: (_) => change(),
        ),
        if (error != null)
          Padding(
            padding: const EdgeInsets.only(top: 9),
            child: Text(error!, style: TextStyle(color: _c(VectorColor.warn))),
          ),
      ],
    );
  }

  @override
  Widget build(BuildContext context) => StreamBuilder<void>(
    stream: widget.store.changes,
    builder: (ctx, _) {
      if (saving) {
        return const PopScope(
          canPop: false,
          child: Center(
            child: Material(
              color: Colors.transparent,
              child: Text('Сохранение события…'),
            ),
          ),
        );
      }
      final data = widget.store.document.data;
      final valid = widget.edit.available(data, project);
      return CallbackShortcuts(
        bindings: {
          if (valid)
            const SingleActivator(
              LogicalKeyboardKey.enter,
              control: true,
            ): () =>
                save(),
        },
        child: VectorDialog(
          title: Row(
            children: [
              Text(event == null ? 'Новое событие' : 'Событие'),
              if (dirty) ...[
                const SizedBox(width: 12),
                Flexible(
                  child: Text(
                    'Не сохранено',
                    style: TextStyle(fontSize: 12, color: _c(VectorColor.warn)),
                  ),
                ),
              ],
            ],
          ),
          contentWidth: 558,
          content: valid
              ? _body(calendarProjects(data))
              : const Text(
                  'Событие или проект больше недоступны. Откройте календарь заново.',
                ),
          onDelete: !valid || event == null ? null : () => save(delete: true),
          confirmLabel: event == null ? 'Добавить событие' : 'Сохранить',
          onConfirm: !valid || title.trim().isEmpty ? null : () => save(),
        ),
      );
    },
  );
}
