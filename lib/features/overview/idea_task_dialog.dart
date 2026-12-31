part of 'overview_page.dart';

Future<JsonObject?> showTaskDraft(
  BuildContext context,
  IdeaWriter writer,
  IdeaTaskDraft draft, {
  bool asList = false,
}) {
  final slot = draft.origin.slot;
  final list =
      asList || slot is Map || (draft.origin is QuoteSource && slot != null)
      ? IdeaTaskList(draft)
      : null;
  return showVectorDialog<JsonObject>(
    context: context,
    builder: (_) {
      final editor = _IdeaTaskDialog(writer, draft, list);
      final source = draft.origin;
      if (source is IdeaSource && source.proposal != null) {
        return StreamBuilder<void>(
          stream: writer.store.changes,
          builder: (context, _) {
            try {
              final data = writer.store.document.data;
              // Its own receipt removes the pending item during the exit animation.
              if (source.slot != null &&
                  ModalRoute.of(context)?.isCurrent == false) {
                source.inbox.checkCurrent(data, source.index);
              } else {
                source.check(data);
              }
              return editor;
            } on StateError {
              return VectorDialog(
                title: const Text('Источник недоступен'),
                content: const Text(
                  'Мысль или предложение изменились. Откройте очередь заново.',
                ),
                confirmLabel: 'Закрыть',
                onConfirm: () => Navigator.pop(context),
              );
            }
          },
        );
      }
      if (source is! ChatSource) return editor;
      return StreamBuilder<void>(
        stream: writer.store.changes,
        builder: (context, _) {
          final data = writer.store.document.data;
          if (source.quote.readable(data) &&
              (source.proposal == null || source.quote.resolve(data) != null)) {
            return editor;
          }
          return VectorDialog(
            title: const Text('Источник недоступен'),
            content: const Text('Проверьте доступ к сообщению в чате.'),
            confirmLabel: 'Закрыть',
            onConfirm: () => Navigator.pop(context),
          );
        },
      );
    },
  );
}

class _IdeaTaskDialog extends StatefulWidget {
  const _IdeaTaskDialog(this.writer, this.draft, this.initialList);
  final IdeaTaskList? initialList;
  final IdeaWriter writer;
  final IdeaTaskDraft draft;

  @override
  State<_IdeaTaskDialog> createState() => _IdeaTaskDialogState();
}

class _IdeaTaskDialogState extends State<_IdeaTaskDialog> {
  Color _c(VectorColor role) => context.appearance.color(role);
  TextStyle get _muted => TextStyle(fontSize: 12, color: _c(VectorColor.text3));
  late IdeaTaskList? batch = widget.initialList;
  late bool many = batch != null;
  IdeaTaskDraft get draft => many ? batch!.destination : widget.draft;
  bool get valid =>
      many ? batch!.selected.isNotEmpty : draft.title.trim().isNotEmpty;
  void toggle() {
    setState(() {
      batch ??= IdeaTaskList(widget.draft);
      many = !many;
      error = null;
    });
  }

  bool saving = false;
  String? error;

  Future<void> save() async {
    if (saving || !valid) return;
    setState(() {
      saving = true;
      error = null;
    });
    try {
      final result = many
          ? (await widget.writer.createTasks(batch!)).first
          : await widget.writer.createTask(draft);
      if (mounted) Navigator.pop(context, result);
    } catch (e) {
      if (!mounted) return;
      setState(() {
        saving = false;
        error = e is StateError ? e.message : 'Не удалось сохранить задачу. Проверьте доступ к диску и повторите попытку.';
      });
    }
  }

  Future<void> selectDay() async {
    final today = DateTime.now();
    final selected = await showDatePicker(
      context: context,
      initialDate: draft.due ?? today,
      firstDate: DateTime(today.year - 100),
      lastDate: DateTime(today.year + 100, 12, 31),
    );
    if (selected != null && mounted) setState(() => draft.due = selected);
  }

  // Distinguish namesakes without using display names for addressing.
  Map<String, String> labels(Iterable<JsonObject> rows) {
    final names = <String, String>{};
    final seen = <String>{};
    final duplicates = <String>{};
    for (final item in rows) {
      final name = item['title']?.toString() ?? '';
      if (!seen.add(name)) duplicates.add(name);
      names[item['id']] = name;
    }
    var number = 0;
    return names.map(
      (id, title) => MapEntry(
        id,
        duplicates.contains(title) || title.trim().isEmpty
            ? '${++number} · ${title.trim().isEmpty ? id : title}'
            : title,
      ),
    );
  }

  Widget picker(
    String label,
    String? value,
    Map<String, String> choices,
    ValueChanged<String?> select,
  ) {
    return DropdownButtonFormField<String>(
      key: ValueKey('idea-$label-${value ?? ''}'),
      isExpanded: true,
      decoration: InputDecoration(labelText: label),
      initialValue: value ?? '',
      items: [
        for (final option in choices.entries)
          DropdownMenuItem(
            value: option.key,
            child: Text(
              option.value,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
            ),
          ),
        if (value != null && !choices.containsKey(value))
          DropdownMenuItem(
            value: value,
            enabled: false,
            child: Text(
              'Недоступно',
              style: TextStyle(color: _c(VectorColor.danger)),
            ),
          ),
      ],
      onChanged: saving || choices.length == 1 && value == null
          ? null
          : (id) => setState(() {
              error = null;
              select(id == '' ? null : id);
            }),
    );
  }

  @override
  Widget build(BuildContext context) {
    final data = widget.writer.store.document.data;
    final project = draft.project(data);
    final day = draft.due;
    final projects = (data['projects'] as List).cast<JsonObject>().where(
      draft.canSelect,
    );
    final missing = draft.origin.slot is String;
    final source = draft.origin;
    final chat = source is ChatSource ? source : null;
    final note = source is NoteSource ? source : null;
    return PopScope(
      canPop: !saving,
      child: CallbackShortcuts(
        bindings: {
          const SingleActivator(LogicalKeyboardKey.enter, control: true): save,
        },
        child: AbsorbPointer(
          absorbing: saving,
          child: ExcludeFocus(
            excluding: saving,
            child: VectorDialog(
              contentWidth: many ? 556 : 440,
              title: Row(
                children: [
                  Expanded(
                    child: Text(
                      chat != null
                          ? (many
                                ? 'Задачи из сообщения'
                                : 'Задача из сообщения')
                          : note != null
                          ? (many ? 'Задачи из заметки' : 'Задача из заметки')
                          : many
                          ? 'Задачи из мысли'
                          : 'Задача из мысли',
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                    ),
                  ),
                  if (widget.initialList == null)
                    TextButton.icon(
                      style: vectorActionStyle(appearance: context.appearance),
                      icon: VectorIcon(
                        many ? Icons.add_task : Icons.format_list_bulleted,
                        size: 16,
                        color: _c(VectorColor.accent),
                      ),
                      onPressed: toggle,
                      label: Text(many ? 'Одна задача' : 'Списком'),
                    ),
                ],
              ),
              content: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                mainAxisSize: MainAxisSize.min,
                spacing: many ? 10 : 14,
                children: [
                  Container(
                    padding: const EdgeInsets.only(left: 12),
                    decoration: BoxDecoration(
                      border: Border(
                        left: BorderSide(
                          width: 2,
                          color: _c(VectorColor.accent),
                        ),
                      ),
                    ),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          chat != null
                              ? chat.quote.label(data)
                              : note == null
                              ? 'Исходная мысль останется в Обзоре'
                              : note.quote.title,
                          maxLines: 2,
                          overflow: TextOverflow.ellipsis,
                          style: _muted,
                        ),
                        const SizedBox(height: 4),
                        ConstrainedBox(
                          constraints: BoxConstraints(
                            maxHeight: many ? 94 : 74,
                          ),
                          child: SingleChildScrollView(
                            child: SelectableText(
                              draft.source,
                              style: TextStyle(
                                color: _c(VectorColor.text2),
                                fontSize: 13.5,
                              ),
                            ),
                          ),
                        ),
                      ],
                    ),
                  ),
                  if (chat != null && chat.otherQuote)
                    const Text(
                      'Для другой цитаты из этого сообщения уже есть задачи. Сейчас создаются отдельные.',
                    ),
                  if (note != null && note.earlierVersion)
                    Text(
                      'Такая цитата уже была в другой версии заметки. Сейчас создаются отдельные задачи.',
                      style: _muted,
                    ),
                  if (note != null && note.draftOnly)
                    Text(
                      'Из черновика · В задачах останется цитата. Заметка не будет сохранена этим действием.',
                      style: _muted,
                    ),
                  if (many)
                    _ReviewRows(
                      batch!,
                      onChange: () => setState(() {
                        error = null;
                      }),
                    )
                  else ...[
                    if (missing)
                      const Text(
                        'Прежняя задача удалена. Можно создать новую.',
                      ),
                    DialogTitleField(
                      label: 'Название задачи',
                      initialValue: draft.title,
                      onChanged: (text) {
                        final changed =
                            draft.title.trim().isEmpty != text.trim().isEmpty;
                        draft.title = text;
                        if (changed) setState(() {});
                      },
                    ),
                    TextFormField(
                      initialValue: draft.description,
                      minLines: 2,
                      maxLines: 4,
                      decoration: const InputDecoration(
                        labelText: 'Описание',
                        alignLabelWithHint: true,
                      ),
                      onChanged: (text) => draft.description = text,
                    ),
                  ],
                  if (!many || batch!.pending.isNotEmpty)
                    Row(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Expanded(
                          child: picker(
                            'Проект',
                            draft.projectId,
                            {'': 'Личные задачи', ...labels(projects)},
                            (id) {
                              if (draft.projectId != id) draft.stage = null;
                              draft.projectId = id;
                            },
                          ),
                        ),
                        const SizedBox(width: 12),
                        Expanded(
                          child: picker(
                            'Этап',
                            draft.stage?.id,
                            {'': 'Без этапа', ...labels(draft.stages(project))},
                            (id) {
                              draft.stage = id == null
                                  ? null
                                  : (project: draft.projectId!, id: id);
                            },
                          ),
                        ),
                      ],
                    ),
                  if (!many || chat != null && batch!.pending.isNotEmpty)
                    Row(
                      children: [
                        Expanded(
                          child: Row(
                            children: [
                              Expanded(
                                child: TextButton.icon(
                                  key: const ValueKey('idea-due'),
                                  onPressed: selectDay,
                                  style:
                                      vectorActionStyle(
                                        appearance: context.appearance,
                                      ).copyWith(
                                        padding: const WidgetStatePropertyAll(
                                          EdgeInsets.symmetric(horizontal: 6),
                                        ),
                                        alignment: Alignment.centerLeft,
                                      ),
                                  icon: const VectorIcon(
                                    Icons.calendar_month_outlined,
                                    size: 16,
                                  ),
                                  label: Text(
                                    day == null
                                        ? 'Без срока'
                                        : shortCalendarDate(
                                            isoDay(day),
                                            isoDay(DateTime.now()),
                                          ),
                                  ),
                                ),
                              ),
                              if (day != null)
                                IconButton(
                                  tooltip: 'Снять срок',
                                  onPressed: () =>
                                      setState(() => draft.due = null),
                                  icon: const VectorIcon(Icons.close, size: 16),
                                  style: _button,
                                ),
                            ],
                          ),
                        ),
                        const SizedBox(width: 12),
                        Expanded(
                          child: picker('Важность', draft.priority, const {
                            '': 'Без приоритета',
                            'high': 'Высокая',
                            'med': 'Средняя',
                            'low': 'Низкая',
                          }, (value) => draft.priority = value),
                        ),
                      ],
                    ),
                  if (error != null)
                    Semantics(
                      liveRegion: true,
                      child: Text(
                        error!,
                        style: TextStyle(color: _c(VectorColor.danger)),
                      ),
                    ),
                ],
              ),
              confirmLabel: saving
                  ? 'Сохранение…'
                  : many
                  ? 'Создать · ${batch!.selected.length}'
                  : 'Создать задачу',
              onConfirm: saving || !valid ? null : save,
            ),
          ),
        ),
      ),
    );
  }
}
