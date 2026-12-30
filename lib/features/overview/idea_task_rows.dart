part of 'overview_page.dart';

class _ReviewRows extends StatefulWidget {
  const _ReviewRows(this.review, {required this.onChange});
  final IdeaTaskList review;
  final VoidCallback onChange;

  @override
  State<_ReviewRows> createState() => _ReviewRowsState();
}

class _ReviewRowsState extends State<_ReviewRows> {
  Color _c(VectorColor role) => context.appearance.color(role);
  TextStyle get _muted => TextStyle(fontSize: 12, color: _c(VectorColor.text3));
  static const extent = 44.0;
  final scroll = ScrollController();
  IdeaTaskList get review => widget.review;
  VoidCallback get onChange => widget.onChange;

  @override
  void dispose() {
    scroll.dispose();
    super.dispose();
  }

  Future<void> edit(BuildContext context, [IdeaTaskItem? item]) async {
    final result =
        await showVectorDialog<({String title, String note, int? split})>(
          context: context,
          builder: (_) => _ItemEditor(item),
        );
    if (!context.mounted || result == null) return;
    final row = item ?? review.add(result.title);
    row.title = result.title;
    row.note = result.note;
    if (result.split != null) review.split(row, result.split!);
    onChange();
    if (item != null && result.split == null) return;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted || !scroll.hasClients) return;
      final p = scroll.position;
      final end = item == null
          ? p.maxScrollExtent
          : (review.items.toList().indexOf(item) + 2) * extent -
                p.viewportDimension;
      if (end > p.pixels) scroll.jumpTo(math.min(p.maxScrollExtent, end));
    });
  }

  @override
  Widget build(BuildContext context) {
    final rows = review.items.toList();
    final count = review.pending.length;
    final selected = review.selected.length;
    final created = rows.length - count;
    final all = selected == count;
    return Column(
      mainAxisSize: MainAxisSize.min,
      children: [
        SizedBox(
          width: double.infinity,
          child: Wrap(
            alignment: WrapAlignment.spaceBetween,
            crossAxisAlignment: WrapCrossAlignment.center,
            children: [
              if (count > 0)
                TextButton.icon(
                  autofocus: true,
                  onPressed: () {
                    for (final row in review.pending) {
                      row.selected = !all;
                    }
                    onChange();
                  },
                  style: vectorActionStyle(appearance: context.appearance),
                  icon: VectorIcon(
                    all
                        ? Icons.check_box_outlined
                        : Icons.check_box_outline_blank,
                    size: 16,
                  ),
                  label: Text(all ? 'Снять выбор' : 'Выбрать все'),
                ),
              if (created > 0) Text('Создано · $created', style: _muted),
              TextButton.icon(
                style: vectorActionStyle(appearance: context.appearance),
                icon: VectorIcon(
                  Icons.add,
                  size: 16,
                  color: _c(VectorColor.accent),
                ),
                label: const Text('Добавить пункт'),
                onPressed: () => edit(context),
              ),
            ],
          ),
        ),
        const SizedBox(height: 4),
        if (rows.isEmpty)
          const Padding(
            padding: EdgeInsets.all(12),
            child: Text('Добавьте пункт для новой задачи.'),
          )
        else
          SizedBox(
            height: math.min(
              rows.length * extent,
              MediaQuery.sizeOf(context).height < 720 ? 176 : 308,
            ),
            child: ListView.builder(
              controller: scroll,
              itemCount: rows.length,
              itemExtent: extent,
              itemBuilder: (context, i) {
                final row = rows[i];
                final task = row.task;
                final open = row.created
                    ? task == null
                          ? null
                          : () => Navigator.pop(context, task)
                    : () => edit(context, row);
                return Container(
                  key: ValueKey(row.id),
                  decoration: BoxDecoration(
                    color: row.selected
                        ? _c(VectorColor.accentSoft)
                        : _c(VectorColor.bg1),
                    border: Border(
                      bottom: BorderSide(color: _c(VectorColor.stroke1)),
                    ),
                  ),
                  child: Row(
                    children: [
                      SizedBox(
                        width: 40,
                        child: row.created
                            ? Tooltip(
                                message: task == null
                                    ? 'Задача удалена'
                                    : 'Уже создана',
                                child: VectorIcon(
                                  task == null ? Icons.link_off : Icons.link,
                                  size: 17,
                                  color: _c(VectorColor.text2),
                                ),
                              )
                            : Checkbox(
                                shape: RoundedRectangleBorder(
                                  borderRadius: BorderRadius.circular(4),
                                ),
                                side: BorderSide(
                                  color: _c(VectorColor.text3),
                                  width: 1.2,
                                ),
                                semanticLabel: 'Выбрать пункт ${i + 1}',
                                value: row.selected,
                                activeColor: _c(VectorColor.accent),
                                checkColor: _c(VectorColor.onAccent),
                                onChanged: (v) {
                                  row.selected = v == true;
                                  onChange();
                                },
                              ),
                      ),
                      Expanded(
                        child: InkWell(
                          onTap: open,
                          child: Align(
                            alignment: Alignment.centerLeft,
                            child: Text(
                              row.title,
                              maxLines: 2,
                              overflow: TextOverflow.ellipsis,
                              style: TextStyle(
                                fontSize: 14,
                                height: 1.24,
                                color: _c(
                                  row.created
                                      ? VectorColor.text2
                                      : VectorColor.text1,
                                ),
                              ),
                            ),
                          ),
                        ),
                      ),
                      if (!row.created && i > created)
                        IconButton(
                          style: _button,
                          tooltip: 'Объединить с предыдущим',
                          icon: const VectorIcon(Icons.merge_type, size: 17),
                          onPressed: () {
                            review.mergeUp(row);
                            onChange();
                          },
                        ),
                      if (!row.created || task != null)
                        IconButton(
                          style: _button,
                          tooltip: row.created
                              ? 'Открыть задачу'
                              : 'Изменить или разделить',
                          icon: VectorIcon(
                            row.created
                                ? Icons.arrow_outward
                                : Icons.edit_outlined,
                            size: 16,
                          ),
                          onPressed: open,
                        ),
                      if (!row.created)
                        IconButton(
                          style: _button,
                          tooltip: 'Убрать пункт',
                          icon: const VectorIcon(Icons.close, size: 15),
                          onPressed: () {
                            review.remove(row);
                            onChange();
                          },
                        ),
                      const SizedBox(width: 4),
                    ],
                  ),
                );
              },
            ),
          ),
        if (count > 0)
          Padding(
            padding: const EdgeInsets.only(top: 10),
            child: Align(
              alignment: Alignment.centerLeft,
              child: Text(
                review.destination.origin is ChatSource
                    ? 'Параметры для выбранных пунктов'
                    : 'Проект и этап для выбранных пунктов',
                style: _muted,
              ),
            ),
          ),
      ],
    );
  }
}

class _ItemEditor extends StatefulWidget {
  const _ItemEditor(this.row);
  final IdeaTaskItem? row;
  @override
  State<_ItemEditor> createState() => _ItemEditorState();
}

class _ItemEditorState extends State<_ItemEditor> {
  late final title = TextEditingController(text: widget.row?.title);
  late String note = widget.row?.note ?? '';

  @override
  void dispose() {
    title.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => ValueListenableBuilder(
    valueListenable: title,
    builder: (context, value, child) {
      final offset = value.selection.extentOffset;
      final canSplit =
          value.selection.isCollapsed &&
          IdeaTaskList.canSplit(value.text, offset);
      void finish([int? split]) =>
          Navigator.pop(context, (title: value.text, note: note, split: split));
      return VectorDialog(
        title: Text(widget.row == null ? 'Новый пункт' : 'Изменить пункт'),
        content: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            TextFormField(
              autofocus: true,
              controller: title,
              minLines: 1,
              maxLines: 5,
              keyboardType: TextInputType.text,
              inputFormatters: [
                FilteringTextInputFormatter.singleLineFormatter,
              ],
              decoration: const InputDecoration(labelText: 'Название задачи'),
            ),
            const SizedBox(height: 12),
            TextFormField(
              initialValue: note,
              minLines: 2,
              maxLines: 4,
              onChanged: (v) => note = v,
              decoration: const InputDecoration(
                labelText: 'Описание',
                alignLabelWithHint: true,
              ),
            ),
            const SizedBox(height: 12),
            Tooltip(
              message: 'Поставьте курсор внутри названия. Описание останется у первой задачи.',
              child: TextButton.icon(
                style: vectorActionStyle(appearance: context.appearance),
                icon: const VectorIcon(Icons.content_cut, size: 16),
                label: const Text('Разделить у курсора'),
                onPressed: canSplit ? () => finish(offset) : null,
              ),
            ),
          ],
        ),
        confirmLabel: widget.row == null ? 'Добавить' : 'Применить',
        onConfirm: value.text.trim().isEmpty ? null : () => finish(),
      );
    },
  );
}
