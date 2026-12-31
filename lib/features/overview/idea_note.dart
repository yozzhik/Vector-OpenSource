part of 'overview_page.dart';

typedef _NoteChoice = ({IdeaDestination place, String title});

extension _CaptureNote on OverviewPageState {
  Future<void> _makeNote(IdeaInbox inbox, {int? index}) async {
    if (writing ||
        widget.ideas.busy ||
        !mounted ||
        ModalRoute.of(context)?.isCurrent != true) {
      return;
    }
    final doc = widget.store.document;
    try {
      inbox.checkCurrent(doc.data, index);
      final text = index == null ? input.text : inbox.entries[index] as String;
      if (text.trim().isEmpty) {
        focus.requestFocus();
        return;
      }
      final places = IdeaDestination.all(doc.data).toList();
      if (places.isEmpty) {
        throw StateError('Нет доступных для записи проектов.');
      }
      final preferred = destination?['id'] ?? widget.draft.sourceProject;
      final folder = destination == null ? widget.draft.sourceFolder : null;
      final first =
          places
              .where((p) => p.projectId == preferred && p.folderId == folder)
              .firstOrNull ??
          places.where((p) => p.projectId == preferred).firstOrNull;
      if (first != null) {
        places.remove(first);
        places.insert(0, first);
      }
      final linked = index != null && inbox.slotAt(index) != null;
      final choice = await showVectorDialog<_NoteChoice>(
        context: context,
        builder: (_) => _NotePicker(places, text, linked: linked),
      );
      if (!mounted || !TickerMode.valuesOf(context).enabled) {
        return;
      }
      if (choice == null) {
        if (index == null && ModalRoute.of(context)?.isCurrent == true) {
          focus.requestFocus();
        }
        return;
      }
      inbox.checkCurrent(widget.store.document.data, index);
      if (!identical(doc, widget.store.document) ||
          (index == null ? input.text : inbox.entries[index]) != text ||
          (index != null && linked != (inbox.slotAt(index) != null))) {
        throw StateError('Текст или связи изменились. Откройте мысль заново.');
      }
      // A linked thought is the source of a task. Keep that source intact.
      await _commit(
        inbox,
        index: linked ? null : index,
        text: index == null || linked ? text : null,
        project: choice.place.project,
        choice: choice,
        keepInput: linked,
      );
    } on StateError catch (error) {
      if (mounted) {
        ScaffoldMessenger.of(context)
            .showSnackBar(SnackBar(content: Text(error.message)));
      }
    }
  }

  Widget _noteAction(IdeaInbox inbox, {int? index, required bool wide}) {
    final quick = index == null;
    final hint = quick
        ? 'Создать заметку из ввода · Ctrl+Enter'
        : 'Открыть мысль как заметку';
    final key = ValueKey(quick ? 'write-note' : 'idea-note-$index');
    final action = writing || !inbox.available
        ? null
        : () => _makeNote(inbox, index: index);
    final icon = VectorIcon(
      Icons.note_add_outlined,
      size: 16,
      color: _c(VectorColor.accent),
    );
    if (!wide) {
      return IconButton(
        key: key,
        tooltip: hint,
        style: _button,
        icon: icon,
        onPressed: action,
      );
    }
    return Tooltip(
      message: hint,
      child: TextButton.icon(
        key: key,
        icon: icon,
        onPressed: action,
        style: vectorActionStyle(appearance: context.appearance).copyWith(
          minimumSize: const WidgetStatePropertyAll(Size(0, 30)),
          padding: const WidgetStatePropertyAll(
            EdgeInsets.symmetric(horizontal: 6),
          ),
        ),
        label: Text(
          quick && widget.returnAction != null ? 'В Лабораторию' : 'В заметку',
        ),
      ),
    );
  }
}

class _NotePicker extends StatefulWidget {
  const _NotePicker(this.places, this.text, {required this.linked});
  final List<IdeaDestination> places;
  final String text;
  final bool linked;
  @override
  State<_NotePicker> createState() => _NotePickerState();
}

class _NotePickerState extends State<_NotePicker> {
  late String title = String.fromCharCodes(
    widget.text.trim().split(RegExp(r'[\r\n]')).first.runes.take(72),
  );
  late List<IdeaDestination> visible = widget.places;
  int active = 0;
  bool submitted = false;
  final scroll = ScrollController();
  late final filter = FocusNode(
    onKeyEvent: (_, event) {
      if (event is KeyDownEvent &&
          event.logicalKey == LogicalKeyboardKey.escape &&
          !submitted &&
          ModalRoute.of(context)?.isCurrent == true) {
        Navigator.of(context).pop();
        return KeyEventResult.handled;
      }
      return KeyEventResult.ignored;
    },
  );
  static const extent = 40.0;

  @override
  void dispose() {
    scroll.dispose();
    filter.dispose();
    super.dispose();
  }

  void _save() {
    if (submitted ||
        visible.isEmpty ||
        title.trim().isEmpty ||
        ModalRoute.of(context)?.isCurrent != true) {
      return;
    }
    submitted = true;
    Navigator.of(context).pop((place: visible[active], title: title.trim()));
  }

  void _pick(int i) {
    if (visible.isEmpty) return;
    setState(() => active = i.clamp(0, visible.length - 1));
    if (scroll.hasClients) {
      final pos = scroll.position;
      final top = active * extent;
      final last = top + extent - pos.viewportDimension;
      if (top < pos.pixels || last > pos.pixels) {
        scroll.jumpTo(
          (top < pos.pixels ? top : last).clamp(0.0, pos.maxScrollExtent),
        );
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    final c = context.appearance.color;
    final short = MediaQuery.sizeOf(context).height < 570;
    return VectorDialog(
      title: const Text('Заметка в Лаборатории'),
      contentWidth: 510,
      confirmLabel: 'Создать и открыть',
      onConfirm: visible.isEmpty || title.trim().isEmpty ? null : _save,
      content: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        mainAxisSize: MainAxisSize.min,
        children: [
          TextFormField(
            key: const ValueKey('idea-note-title'),
            initialValue: title,
            decoration: const InputDecoration(
              labelText: 'Название заметки',
              isDense: true,
            ),
            onChanged: (v) => setState(() => title = v),
            onFieldSubmitted: (_) => filter.requestFocus(),
          ),
          if ((!short && widget.text.trim() != title.trim()) || widget.linked)
            Padding(
              padding: const EdgeInsets.only(top: 8),
              child: Text(
                widget.linked
                    ? 'Связанная с задачей мысль останется в «Обзоре».'
                    : widget.text,
                maxLines: 2,
                overflow: TextOverflow.ellipsis,
                style: TextStyle(color: c(VectorColor.text3), fontSize: 13),
              ),
            ),
          const SizedBox(height: 12),
          CallbackShortcuts(
            bindings: {
              const SingleActivator(LogicalKeyboardKey.arrowDown): () =>
                  _pick(active + 1),
              const SingleActivator(LogicalKeyboardKey.arrowUp): () =>
                  _pick(active - 1),
            },
            child: TextField(
              key: const ValueKey('idea-note-path'),
              autofocus: true,
              focusNode: filter,
              textInputAction: TextInputAction.search,
              decoration: const InputDecoration(
                prefixIcon: Center(
                  widthFactor: 1,
                  child: VectorIcon(Icons.search, size: 16),
                ),
                hintText: 'Найти проект или папку',
                isDense: true,
              ),
              onSubmitted: (_) => _save(),
              onChanged: (v) => setState(() {
                active = 0;
                if (scroll.hasClients) scroll.jumpTo(0);
                final query = v.trim().toLowerCase();
                visible = widget.places
                    .where((p) => p.path.toLowerCase().contains(query))
                    .toList();
              }),
            ),
          ),
          const SizedBox(height: 6),
          SizedBox(
            height:
                extent *
                math.min(math.max(widget.places.length, 1), short ? 2 : 5),
            child: visible.isEmpty
                ? const Center(child: Text('Проект или папка не найдены'))
                : ListView.builder(
                    controller: scroll,
                    itemExtent: extent,
                    padding: EdgeInsets.zero,
                    itemCount: visible.length,
                    itemBuilder: (_, i) {
                      final target = visible[i];
                      final selected = active == i;
                      return Semantics(
                        selected: selected,
                        button: true,
                        child: Material(
                          color: selected
                              ? c(VectorColor.accentSoft)
                              : Colors.transparent,
                          borderRadius: BorderRadius.circular(7),
                          child: InkWell(
                            onTap: () => _pick(i),
                            child: Padding(
                              padding: const EdgeInsets.symmetric(
                                horizontal: 10,
                              ),
                              child: Row(
                                children: [
                                  VectorIcon(
                                    target.folder == null
                                        ? Icons.layers_outlined
                                        : Icons.folder_outlined,
                                    size: 16,
                                    color: c(
                                      selected
                                          ? VectorColor.accent
                                          : VectorColor.text3,
                                    ),
                                  ),
                                  const SizedBox(width: 8),
                                  Expanded(
                                    child: Tooltip(
                                      message: target.path,
                                      child: Text(
                                        target.path,
                                        maxLines: 2,
                                        overflow: TextOverflow.ellipsis,
                                        style: TextStyle(
                                          fontSize: 13,
                                          color: c(VectorColor.text1),
                                        ),
                                      ),
                                    ),
                                  ),
                                  if (selected)
                                    VectorIcon(
                                      Icons.check,
                                      size: 16,
                                      color: c(VectorColor.accent),
                                    ),
                                ],
                              ),
                            ),
                          ),
                        ),
                      );
                    },
                  ),
          ),
        ],
      ),
    );
  }
}
