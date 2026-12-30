part of 'overview_page.dart';

typedef _ProposalAction = ({ProposalRow row, bool reveal});

class _ProposalList extends StatefulWidget {
  const _ProposalList(this.writer, this.inbox, this.ideas, this.initial);
  final IdeaWriter writer;
  final ProposalInbox inbox;
  final IdeaProposals ideas;
  final ProposalKey? initial;

  @override
  State<_ProposalList> createState() => _ProposalListState();
}

class _ProposalListState extends State<_ProposalList> {
  Color _c(VectorColor role) => context.appearance.color(role);
  WorkspaceStore get store => widget.writer.store;
  late final StreamSubscription<void> changes;
  List<ProposalRow> rows = [];
  ProposalKey? selected;
  bool later = false, saving = false;
  String source = '', project = '', query = '';
  String? error;
  static const extent = 58.0;
  late final ScrollController scroll;

  @override
  void initState() {
    super.initState();
    refresh();
    final index = rows.indexWhere((r) => r.key == widget.initial);
    final initial = index < 0 ? null : rows[index];
    later = initial?.later ?? (rows.isNotEmpty && rows.every((r) => r.later));
    selected =
        widget.initial ?? rows.where((r) => r.later == later).firstOrNull?.key;
    scroll = ScrollController(
      initialScrollOffset: index < 0
          ? 0
          : rows.take(index).where((r) => r.later == later).length * extent,
    );
    changes = store.changes.listen((_) {
      if (mounted) setState(refresh);
    });
  }

  @override
  void dispose() {
    changes.cancel();
    scroll.dispose();
    super.dispose();
  }

  bool get available => widget.ideas.readable(store.document.data);
  void refresh() {
    rows = available ? widget.inbox.read(store.document.data) : [];
    if (project.isNotEmpty && !rows.any((r) => r.room == project)) project = '';
  }

  Future<void> settings() async {
    final q = widget.ideas;
    await showVectorDialog<JsonObject>(
      context: context,
      builder: (_) => ProposalDialog(
        store,
        q,
        startSettings: true,
        persist: (change) => widget.writer.updateRule(q, change),
      ),
    );
    if (mounted) setState(refresh);
  }

  bool matches(ProposalRow r) =>
      (source.isEmpty || (source == 'chat') == (r.room != null)) &&
      (project.isEmpty || r.room == project) &&
      (query.isEmpty || r.text.toLowerCase().contains(query));

  void filter(VoidCallback change) {
    if (scroll.hasClients) scroll.jumpTo(0);
    setState(() {
      change();
      selected = rows
          .where((r) => r.later == later && matches(r))
          .firstOrNull
          ?.key;
      error = null;
    });
  }

  Future<void> decide(ProposalRow row, bool dismiss) async {
    if (saving) return;
    setState(() {
      error = null;
      selected = row.key;
      saving = true;
    });
    try {
      await widget.writer.updateRule(row.queue, () {
        row.source(store.document.data);
        return row.queue.decide(row.item, dismiss: dismiss);
      });
    } on StateError catch (e) {
      error = e.message;
    } finally {
      if (mounted) {
        setState(() {
          saving = false;
          refresh();
        });
      }
    }
  }

  void open(ProposalRow row, {bool reveal = false}) {
    if (saving || ModalRoute.of(context)?.isCurrent != true) return;
    try {
      row.source(store.document.data);
      Navigator.pop<_ProposalAction>(context, (row: row, reveal: reveal));
    } on StateError catch (e) {
      setState(() {
        refresh();
        error = e.message;
      });
    }
  }

  Widget menu(
    String value,
    Map<String, String> labels,
    ValueChanged<String> change,
  ) => Expanded(
    child: DropdownButtonHideUnderline(
      child: DropdownButton<String>(
        key: ValueKey(
          Object.hashAll(labels.entries.map((e) => (e.key, e.value))),
        ),
        value: value,
        isExpanded: true,
        isDense: true,
        dropdownColor: _c(VectorColor.bg3),
        focusColor: _c(VectorColor.accentSoft),
        style: TextStyle(
          color: _c(VectorColor.text1),
          fontFamily: 'Segoe UI',
          fontSize: 13,
        ),
        items: [
          for (final option in labels.entries)
            DropdownMenuItem(
              value: option.key,
              child: Text(
                option.value,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
              ),
            ),
        ],
        onChanged: (v) {
          if (v != null) filter(() => change(v));
        },
      ),
    ),
  );

  Widget entry(ProposalRow row, bool active) {
    final tint = _c(active ? VectorColor.accent : VectorColor.text2);
    return Semantics(
      selected: active,
      child: TextButton(
        key: ValueKey(row.key),
        style: vectorActionStyle(appearance: context.appearance).copyWith(
          backgroundColor: WidgetStatePropertyAll(
            _c(active ? VectorColor.accentSoft : VectorColor.bg2),
          ),
          padding: const WidgetStatePropertyAll(
            EdgeInsets.symmetric(horizontal: 10),
          ),
        ),
        onPressed: () => setState(() {
          selected = row.key;
          error = null;
        }),
        child: Row(
          spacing: 12,
          children: [
            VectorIcon(
              row.room == null
                  ? Icons.lightbulb_outline
                  : Icons.chat_bubble_outline,
              size: 17,
              color: tint,
            ),
            Expanded(
              child: Column(
                mainAxisAlignment: MainAxisAlignment.center,
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    row.project == null ? 'Мысль' : 'Чат · ${row.project}',
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: TextStyle(
                      color: tint,
                      fontSize: 12,
                      fontWeight: FontWeight.w400,
                    ),
                  ),
                  Text(
                    row.title.replaceAll(RegExp(r'[\r\n]+'), ' '),
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: TextStyle(
                      color: _c(VectorColor.text1),
                      fontSize: 14,
                    ),
                  ),
                ],
              ),
            ),
            if (active) VectorIcon(Icons.check, size: 16, color: tint),
          ],
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    if (!available) {
      return VectorDialog(
        title: const Text('Предложения'),
        content: const Text(
          'Пространство недоступно. Откройте очередь заново.',
        ),
        confirmLabel: 'Закрыть',
        onConfirm: () => Navigator.pop(context),
      );
    }
    final projects = {
      for (final row in rows)
        if (row.room != null) row.room!: row.project!,
    };
    final filtered = rows.where(matches).toList();
    final visible = filtered.where((r) => r.later == later).toList();
    final current = visible.where((r) => r.key == selected).firstOrNull;
    final n = filtered.where((r) => !r.later).length;
    Widget tab(bool deferred, String label) => TextButton(
      style: vectorActionStyle(appearance: context.appearance).copyWith(
        foregroundColor: WidgetStatePropertyAll(
          _c(later == deferred ? VectorColor.accent : VectorColor.text2),
        ),
        backgroundColor: WidgetStatePropertyAll(
          _c(later == deferred ? VectorColor.accentSoft : VectorColor.bg2),
        ),
      ),
      onPressed: () => filter(() => later = deferred),
      child: Text(label),
    );
    final blank = rows.isEmpty;
    return PopScope(
      canPop: !saving,
      child: AbsorbPointer(
        absorbing: saving,
        child: ExcludeFocus(
          excluding: saving,
          child: VectorDialog(
            contentWidth: 610,
            title: Row(
              children: [
                Expanded(child: Text('Предложения · ${rows.length}')),
                TextButton(
                  style: vectorActionStyle(appearance: context.appearance),
                  onPressed: settings,
                  child: const Text('Правило для мыслей'),
                ),
              ],
            ),
            content: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              spacing: 10,
              children: [
                Row(
                  spacing: 14,
                  children: [
                    menu(
                      source,
                      const {
                        '': 'Все источники',
                        'idea': 'Мысли',
                        'chat': 'Чаты',
                      },
                      (v) {
                        source = v;
                        project = '';
                      },
                    ),
                    if (source != 'idea')
                      menu(project, {
                        '': 'Все проекты',
                        ...projects,
                      }, (v) => project = v),
                    Expanded(
                      child: TextField(
                        decoration: const InputDecoration(
                          hintText: 'Поиск',
                          contentPadding: EdgeInsets.all(9),
                        ),
                        onChanged: (v) =>
                            filter(() => query = v.trim().toLowerCase()),
                      ),
                    ),
                  ],
                ),
                Row(
                  spacing: 6,
                  children: [
                    tab(false, 'Новые · $n'),
                    tab(true, 'Позже · ${filtered.length - n}'),
                  ],
                ),
                if (visible.isEmpty)
                  Padding(
                    padding: const EdgeInsets.symmetric(vertical: 24),
                    child: Text(
                      blank
                          ? 'Нет доступных предложений. Настройте правило для мыслей или проверьте сообщения в чате проекта.'
                          : filtered.isEmpty
                          ? 'По этим условиям ничего нет. Измените фильтры или поиск.'
                          : later
                          ? 'Нет отложенных предложений.'
                          : 'Новых предложений нет.',
                      textAlign: TextAlign.center,
                    ),
                  )
                else
                  SizedBox(
                    height: math.min(4, visible.length) * extent,
                    child: Scrollbar(
                      controller: scroll,
                      child: ListView.builder(
                        controller: scroll,
                        itemExtent: extent,
                        itemCount: visible.length,
                        itemBuilder: (_, i) =>
                            entry(visible[i], visible[i] == current),
                      ),
                    ),
                  ),
                if (current != null) ...[
                  Text(
                    'Маркер ${current.item['marker']} в начале ${current.room == null ? 'мысли' : 'сообщения'}',
                    style: TextStyle(
                      color: _c(VectorColor.text2),
                      fontSize: 12,
                    ),
                  ),
                  Row(
                    children: [
                      TextButton(
                        style: vectorActionStyle(
                          appearance: context.appearance,
                        ),
                        onPressed: () => open(current, reveal: true),
                        child: Text(
                          current.room == null ? 'К мысли' : 'К сообщению',
                        ),
                      ),
                      const Spacer(),
                      TextButton(
                        style: vectorActionStyle(
                          appearance: context.appearance,
                        ),
                        onPressed: () => decide(current, false),
                        child: Text(later ? 'Вернуть' : 'Отложить'),
                      ),
                      TextButton(
                        style: vectorActionStyle(
                          appearance: context.appearance,
                          destructive: true,
                        ),
                        onPressed: () => decide(current, true),
                        child: const Text('Отклонить'),
                      ),
                    ],
                  ),
                ] else if (visible.isNotEmpty)
                  const SizedBox(
                    height: 60,
                    child: Align(
                      alignment: Alignment.centerLeft,
                      child: Text('Выберите предложение.'),
                    ),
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
            cancelLabel: 'Закрыть',
            confirmLabel: saving ? 'Сохранение…' : 'К черновику',
            onConfirm: current == null ? null : () => open(current),
          ),
        ),
      ),
    );
  }
}
