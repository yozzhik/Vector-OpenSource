import 'dart:async';

import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';

import '../../data/calendar_zones.dart';
import '../../data/draft_book.dart';
import '../../data/event_draft.dart';
import '../../shared/calendar_date.dart';
import '../../shared/recovery_strip.dart' show resumedValue;
import '../../shared/vector_icon.dart';
import '../../data/vector_document.dart';
import '../../data/workspace_store.dart';
import '../../domain/event_time.dart';
import '../../domain/calendar_conflicts.dart';
import '../../domain/ics_import.dart';
import '../../shared/vector_dialog.dart';
import '../../shared/vector_palette.dart';
import '../../shared/vector_view_toggle.dart';

part 'event_schedule.dart';

class EventDialog extends StatefulWidget {
  const EventDialog({
    super.key,
    required this.store,
    required this.edit,
    required this.day,
    this.resume,
    this.timed = false,
  });
  final WorkspaceStore store;
  final EventEdit edit;
  final String day;
  final LocalDraft? resume;
  final bool timed;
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
      (event == null ? !widget.timed : oldTime.isEmpty);
  late String? zone = local?['zone'] ?? source?['zone'];
  late String? project = event == null
      ? widget.edit.originProject as String?
      : event?['projectId'];
  late String? localChoice = event?['localTransp'];
  late bool editingTime = source == null || local != null;
  bool dirty = false, saving = false;
  String? error;

  final _beginFocus = FocusNode();
  EventHours? _previewHours;
  Future<JsonObject>? _preview;
  bool calculating = false, leaving = false;
  DraftBook? get book => widget.store.recovery;
  EventHours get hours => (
    start: start,
    end: end,
    allDay: allDay,
    begin: begin.text,
    finish: finish.text,
    zone: zone,
  );
  bool get available =>
      widget.edit.available(widget.store.document.data, project);
  DraftTarget get target => draftTarget(
    event == null ? DraftKind.newEvent : DraftKind.eventEdit,
    id: widget.edit.id,
    origin: widget.edit.originProject as String?,
    project: project == '' ? null : project,
  );

  (String, String, String?, EventHours, String?, bool) get _values =>
      (title, note.text, project, hours, localChoice, editingTime);
  late final (String, String, String?, EventHours, String?, bool) _initial;

  @override
  void initState() {
    super.initState();
    _initial = _values;
    final item = widget.resume;
    if (item == null) return;
    final form = item.event!;
    title = item.title!;
    note.value = resumedValue(item);
    begin.text = form.begin;
    finish.text = form.finish;
    start = form.start;
    end = form.end;
    allDay = form.allDay;
    zone = form.zone;
    localChoice = form.availability;
    editingTime = form.editingTime;
    project = item.target.project;
    dirty = true;
  }

  @override
  void dispose() {
    _beginFocus.dispose();
    for (final c in [note, begin, finish]) {
      c.dispose();
    }
    super.dispose();
  }

  void change([VoidCallback? fn]) {
    if (saving || leaving || !mounted || !available) return;
    setState(() {
      fn?.call();
      dirty = _values != _initial;
      error = null;
    });
    if (!available) return;
    if (!dirty) {
      book?.finish(widget.edit);
      return;
    }
    book?.stage(
      widget.edit,
      target,
      note.text,
      title: title,
      offset: note.selection.extentOffset,
      event: EventDraft(
        start: start,
        end: end,
        allDay: allDay,
        begin: begin.text,
        finish: finish.text,
        zone: zone,
        availability: localChoice,
        editingTime: editingTime,
      ),
    );
  }

  Future<void> dismiss() async {
    if (saving || leaving) return;
    final vault = book;
    if (!dirty || vault == null || !available) {
      Navigator.pop(context);
      return;
    }
    setState(() => leaving = true);
    if (vault.status(widget.edit) != DraftStatus.saved) {
      await vault.flush();
    }
    if (!mounted) return;
    if (vault.status(widget.edit) != DraftStatus.saved) {
      final discard = await showVectorDialog<bool>(
        context: context,
        builder: (ctx) => VectorDialog(
          title: const Text('Закрыть без копии?'),
          content: const Text(
            'Не удалось записать черновик на устройстве. После закрытия несохранённый ввод будет потерян.',
          ),
          confirmLabel: 'Закрыть без копии',
          cancelLabel: 'Вернуться',
          destructive: true,
          onConfirm: () => Navigator.pop(ctx, true),
        ),
      );
      if (!mounted) return;
      if (discard != true) {
        setState(() => leaving = false);
        return;
      }
      vault.finish(widget.edit);
    }
    if (mounted) Navigator.pop(context);
  }

  Future<void> remove() async {
    if (saving || leaving || !available) return;
    final yes = await showVectorDialog<bool>(
      context: context,
      builder: (ctx) => VectorDialog(
        title: const Text('Удалить событие?'),
        content: Text('«${event?['title']}» будет удалено из календаря.'),
        confirmLabel: 'Удалить',
        destructive: true,
        onConfirm: () => Navigator.pop(ctx, true),
      ),
    );
    if (yes == true && mounted && available) await save(delete: true);
  }

  Future<void> save({bool delete = false}) async {
    if (saving || leaving || calculating || !available) return;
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
        hours: editingTime ? hours : null,
      );
      book?.finish(widget.edit);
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

  void _calculating(bool value) => setState(() => calculating = value);
  void _showScheduleError(String message) => setState(() => error = message);
  Future<void> pickDate(bool first) async {
    final initial = DateTime.tryParse(first ? start : end);
    final picked = await showDatePicker(
      context: context,
      initialDate:
          initial != null && initial.year >= 1970 && initial.year <= 2099
          ? initial
          : DateTime.now(),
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

  Widget _project(List<JsonObject> projects) {
    final byId = {for (final p in projects) p['id']: p};
    final count = <String, int>{}, ordinal = <String, int>{};
    String titleOf(JsonObject p) => p['title']?.toString() ?? '';
    for (final p in projects) {
      count.update(titleOf(p), (n) => n + 1, ifAbsent: () => 1);
    }
    String name(JsonObject p) {
      final title = titleOf(p);
      if (count[title] == 1) return title;
      final parent = byId[p['parentId']];
      final prefix = parent == null ? '' : '${titleOf(parent)} / ';
      final index = ordinal.update(title, (n) => n + 1, ifAbsent: () => 1);
      return '$index · $prefix$title';
    }

    return DropdownButtonFormField<String>(
      key: const ValueKey('event-project'),
      isExpanded: true,
      initialValue: project ?? '',
      decoration: const InputDecoration(
        labelText: 'Проект',
        prefixIcon: VectorIcon(Icons.folder_outlined, size: 16),
        prefixIconConstraints: BoxConstraints(minWidth: 32),
      ),
      items: [
        const DropdownMenuItem(value: '', child: Text('Без проекта')),
        for (final p in projects)
          DropdownMenuItem(
            value: p['id'] as String,
            child: Text(name(p), maxLines: 1, overflow: TextOverflow.ellipsis),
          ),
      ],
      onChanged: (v) => change(() => project = v == '' ? null : v),
    );
  }

  bool get _compact => MediaQuery.sizeOf(context).height < 545;

  Widget _body(List<JsonObject> projects) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      mainAxisSize: MainAxisSize.min,
      children: [
        const SizedBox(height: 7),
        Row(
          children: [
            Expanded(
              flex: 5,
              child: DialogTitleField(
                label: 'Название события',
                initialValue: title,
                onChanged: (value) => change(() => title = value),
              ),
            ),
            const SizedBox(width: 10),
            Expanded(flex: 3, child: _project(projects)),
          ],
        ),
        SizedBox(height: _compact ? 9 : 12),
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
        SizedBox(height: _compact ? 9 : 12),
        TextField(
          controller: note,
          minLines: 1,
          maxLines: _compact ? 2 : 3,
          decoration: const InputDecoration(
            labelText: 'Заметка',
            hintText: 'Место, подготовка и детали',
            floatingLabelBehavior: FloatingLabelBehavior.always,
          ),
          onChanged: (_) => change(),
        ),
      ],
    );
  }

  Widget _status() {
    final c = context.appearance.color;
    return StreamBuilder<void>(
      stream: book?.changes,
      builder: (ctx, _) {
        final status = book?.status(widget.edit);
        final warning =
            status == DraftStatus.failed || status == DraftStatus.memoryOnly;
        final text = switch (status) {
          DraftStatus.pending => 'Запись копии…',
          DraftStatus.saved => 'Черновик на устройстве',
          DraftStatus.failed => 'Сбой записи копии',
          DraftStatus.memoryOnly => 'Только в памяти',
          null => 'Не сохранено',
        };
        return Tooltip(
          message: 'В календарь попадёт только после подтверждения',
          child: Text(
            text,
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: TextStyle(
              fontSize: 12,
              color: c(warning ? VectorColor.danger : VectorColor.text2),
            ),
          ),
        );
      },
    );
  }

  @override
  Widget build(BuildContext context) => StreamBuilder<void>(
    stream: widget.store.changes,
    builder: (ctx, _) {
      final valid = available;
      final data = widget.store.document.data;
      final protected = dirty && book != null && valid;
      return PopScope(
        canPop: !protected && !saving && !leaving,
        onPopInvokedWithResult: (popped, result) {
          if (!popped) unawaited(dismiss());
        },
        child: CallbackShortcuts(
          bindings: {
            const SingleActivator(LogicalKeyboardKey.escape): dismiss,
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
                Container(
                  width: 35,
                  height: 35,
                  decoration: BoxDecoration(
                    color: _c(VectorColor.accentSoft),
                    borderRadius: BorderRadius.circular(9),
                  ),
                  child: Center(
                    child: VectorIcon(
                      Icons.calendar_month_outlined,
                      size: 20,
                      color: _c(VectorColor.accent),
                    ),
                  ),
                ),
                const SizedBox(width: 11),
                Expanded(
                  child: Column(
                    mainAxisSize: MainAxisSize.min,
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Row(
                        children: [
                          Expanded(
                            child: Text(
                              event == null ? 'Новое событие' : 'Событие',
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                            ),
                          ),
                          if (dirty && valid) Flexible(child: _status()),
                        ],
                      ),
                      if (valid)
                        Text(
                          _summary,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: _quiet,
                        ),
                    ],
                  ),
                ),
              ],
            ),
            compact: _compact,
            contentWidth: 638,
            content: valid
                ? AbsorbPointer(
                    absorbing: saving || leaving,
                    child: ExcludeFocus(
                      excluding: saving || leaving,
                      child: _body(
                        calendarProjects(data)
                            .where(
                              (p) =>
                                  p['readOnly'] != true &&
                                  p['readonly'] != true,
                            )
                            .toList(),
                      ),
                    ),
                  )
                : const Text(
                    'Событие изменилось или доступ к проекту закрыт. Откройте календарь заново.',
                  ),
            onDelete: !valid || event == null || saving ? null : remove,
            onDismiss: dismiss,
            cancelLabel: protected ? 'Отложить' : 'Отмена',
            confirmLabel: saving
                ? 'Сохранение…'
                : event == null
                ? 'Добавить событие'
                : 'Сохранить',
            confirmHint: 'Сохранить · Ctrl+Enter',
            // Keep the field subtree mounted when a validation hint appears.
            alert: error == null || !valid
                ? const SizedBox.shrink()
                : Semantics(
                    liveRegion: true,
                    child: Padding(
                      padding: const EdgeInsets.only(top: 8),
                      child: Text(
                        error!,
                        key: const ValueKey('event-error'),
                        style: TextStyle(
                          color: _c(VectorColor.danger),
                          fontSize: 13,
                        ),
                      ),
                    ),
                  ),
            onConfirm:
                !valid ||
                    saving ||
                    leaving ||
                    calculating ||
                    title.trim().isEmpty
                ? null
                : () => save(),
          ),
        ),
      );
    },
  );
}
