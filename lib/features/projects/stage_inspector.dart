part of 'project_workspace.dart';

typedef _StageAction = ({int? index, StageRef? target, bool open});

extension _StageInspector on _WorkspaceState {
  void _followStage(StageRef ref) {
    final graph = StageDependencies(widget.store.document.data, ref);
    if (!graph.available(ref)) {
      ScaffoldMessenger.of(context)
          .showSnackBar(const SnackBar(content: Text('Этап недоступен')));
      return;
    }
    if (widget.openPredecessor != null) {
      widget.openPredecessor!(ref);
    } else if (ref.projectId == p['id']) {
      if (widget.onStage != null) {
        widget.onStage!(ref.stageId);
      } else {
        refresh(() => scope = ref.stageId);
      }
    }
  }

  Future<void> inspectStage(StageRef ref) async {
    if (busy) return;
    final data = widget.store.document.data;
    final space = data['activeWs'] as String;
    final graph = StageDependencies(data, ref);
    final action = await showDialog<_StageAction>(
      context: context,
      animationStyle: MediaQuery.disableAnimationsOf(context)
          ? AnimationStyle.noAnimation
          : null,
      builder: (_) => _DependencyDialog(graph: graph),
    );
    if (!mounted ||
        action == null ||
        !TickerMode.valuesOf(context).enabled ||
        !identical(data, widget.store.document.data) ||
        data['activeWs'] != space) {
      return;
    }
    if (action.open) {
      _followStage(action.target!);
      return;
    }
    try {
      late VoidCallback rollback;
      await commit(() {
        rollback = editStageDependency(
          data,
          spaceId: space,
          snapshot: graph,
          index: action.index,
          target: action.target,
        );
      }, () => rollback());
    } on StateError catch (error) {
      if (mounted) {
        ScaffoldMessenger.of(context)
            .showSnackBar(SnackBar(content: Text(error.message)));
      }
    }
  }

  Widget dependencyButton(StageRef ref, [int count = 0]) => TextButton.icon(
    key: const ValueKey('stage-dependencies'),
    style: TextButton.styleFrom(
      foregroundColor: color(VectorColor.text2),
      minimumSize: const Size(0, 32),
      padding: const EdgeInsets.symmetric(horizontal: 8),
      tapTargetSize: MaterialTapTargetSize.shrinkWrap,
      textStyle: const TextStyle(fontFamily: 'Segoe UI', fontSize: 12.5),
    ),
    onPressed: busy ? null : () => inspectStage(ref),
    icon: const VectorIcon(Icons.link, size: 15),
    label: Text(count == 0 ? 'Зависимости' : 'Зависимости  $count'),
  );

  Widget dependencySummary(StageRef ref, StageDependencies graph) {
    final first = graph.waits.where((e) => !e.ready).firstOrNull;
    final target = first?.target;
    final accent = color(
      first == null ? VectorColor.text2 : VectorColor.accent,
    );
    final external = target != null && target.projectId != ref.projectId;
    final project = external ? ' · ${graph.project(target)}' : '';
    final summary = first == null
        ? (graph.available(ref)
              ? 'Все предшественники выполнены'
              : 'Этап недоступен')
        : 'Заблокирован · ${first.title}$project · ${first.detail}';
    return Row(
      children: [
        Expanded(
          child: Tooltip(
            message: target == null || external
                ? summary
                : '$summary · ${graph.project(target)}',
            child: InkWell(
              onTap: target == null
                  ? () => inspectStage(ref)
                  : () => _followStage(target),
              child: Padding(
                padding: const EdgeInsets.symmetric(vertical: 6, horizontal: 4),
                child: Row(
                  children: [
                    VectorIcon(
                      first == null ? Icons.check : Icons.lock_outline,
                      size: 15,
                      color: accent,
                    ),
                    const SizedBox(width: 7),
                    Flexible(
                      child: Text(
                        summary,
                        maxLines: 2,
                        overflow: TextOverflow.ellipsis,
                        style: TextStyle(
                          fontSize: 12.5,
                          height: 1.35,
                          color: accent,
                        ),
                      ),
                    ),
                    if (target != null) ...[
                      const SizedBox(width: 6),
                      VectorIcon(Icons.arrow_outward, size: 13, color: accent),
                    ],
                  ],
                ),
              ),
            ),
          ),
        ),
        dependencyButton(ref, graph.waits.length),
      ],
    );
  }
}

class _DependencyDialog extends StatefulWidget {
  const _DependencyDialog({required this.graph});
  final StageDependencies graph;
  @override
  State<_DependencyDialog> createState() => _DependencyDialogState();
}

class _DependencyDialogState extends State<_DependencyDialog> {
  StageDependencies get graph => widget.graph;
  Color color(VectorColor role) => context.appearance.color(role);
  final _query = TextEditingController();
  final _focus = FocusNode();
  final _scroll = ScrollController();
  int? _editing;
  late final _targets = graph.choices.toList();
  late final _unassigned = _targets.where((r) => !graph.assigned(r)).toList();
  late List<StageRef> _visible = _unassigned;

  @override
  void dispose() {
    _query.dispose();
    _focus.dispose();
    _scroll.dispose();
    super.dispose();
  }

  void _search(String text) {
    final needle = text.trim().toLowerCase();
    setState(() {
      _visible = needle.isEmpty
          ? _unassigned
          : _targets
                .where(
                  (ref) => '${graph.title(ref)} ${graph.project(ref)}'
                      .toLowerCase()
                      .contains(needle),
                )
                .toList();
    });
    if (_scroll.hasClients) _scroll.jumpTo(0);
  }

  void _edit(int? index) {
    _editing = index;
    _query.clear();
    _search('');
    _focus.requestFocus();
  }

  void _choose(StageRef target) {
    if (graph.rejection(target) != null) return;
    Navigator.pop(context, (index: _editing, target: target, open: false));
  }

  Widget _icon(IconData icon, String hint, VoidCallback onPressed) =>
      IconButton(
        tooltip: hint,
        onPressed: onPressed,
        padding: EdgeInsets.zero,
        constraints: const BoxConstraints.tightFor(width: 32, height: 32),
        icon: VectorIcon(icon, size: 16, color: color(VectorColor.text2)),
      );

  Widget _titles(String title, String subtitle, {bool disabled = false}) =>
      Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            title,
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: TextStyle(
              fontSize: 13.5,
              fontWeight: FontWeight.w500,
              color: color(disabled ? VectorColor.text3 : VectorColor.text1),
            ),
          ),
          Text(
            subtitle,
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: TextStyle(fontSize: 12, color: color(VectorColor.text2)),
          ),
        ],
      );

  Widget _existing(int i) {
    final item = graph.waits[i];
    final target = item.target;
    final subtitle = target == null
        ? item.detail
        : '${item.detail} · ${graph.project(target)}';
    final editing = _editing == i;
    return ColoredBox(
      color: color(editing ? VectorColor.accentSoft : VectorColor.bg1),
      child: Row(
        children: [
          Expanded(
            child: Tooltip(
              message: '${item.title} · $subtitle',
              child: InkWell(
                key: ValueKey('predecessor-$i'),
                onTap: target == null
                    ? null
                    : () => Navigator.pop(context, (
                        index: i,
                        target: target,
                        open: true,
                      )),
                child: Padding(
                  padding: const EdgeInsets.symmetric(
                    horizontal: 14,
                    vertical: 8,
                  ),
                  child: Row(
                    children: [
                      VectorIcon(
                        item.ready ? Icons.check : Icons.lock_outline,
                        size: 16,
                        color: color(
                          item.ready ? VectorColor.text2 : VectorColor.accent,
                        ),
                      ),
                      const SizedBox(width: 10),
                      Expanded(child: _titles(item.title, subtitle)),
                      if (target != null)
                        VectorIcon(
                          Icons.arrow_outward,
                          size: 14,
                          color: color(VectorColor.text2),
                        ),
                    ],
                  ),
                ),
              ),
            ),
          ),
          _icon(
            Icons.edit_outlined,
            'Заменить связь',
            () => _edit(editing ? null : i),
          ),
          _icon(
            Icons.close,
            'Снять связь',
            () => Navigator.pop(context, (index: i, target: null, open: false)),
          ),
          const SizedBox(width: 6),
        ],
      ),
    );
  }

  Widget _choice(StageRef ref) {
    final issue = graph.rejection(ref);
    return InkWell(
      key: ValueKey(ref),
      onTap: issue != null ? null : () => _choose(ref),
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 7),
        child: Row(
          children: [
            Expanded(
              child: Tooltip(
                message: '${graph.title(ref)} · ${graph.project(ref)}',
                child: _titles(
                  graph.title(ref),
                  graph.project(ref),
                  disabled: issue != null,
                ),
              ),
            ),
            const SizedBox(width: 6),
            if (issue != null)
              Flexible(
                fit: FlexFit.loose,
                child: Text(
                  issue,
                  style: TextStyle(
                    fontSize: 12,
                    color: color(VectorColor.text2),
                  ),
                ),
              )
            else
              VectorIcon(Icons.add, size: 16, color: color(VectorColor.accent)),
          ],
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final maxHeight = MediaQuery.sizeOf(context).height;
    final line = color(VectorColor.stroke2);
    return Dialog(
      alignment: Alignment.topCenter,
      insetPadding: EdgeInsets.fromLTRB(12, maxHeight * .14, 12, 16),
      backgroundColor: color(VectorColor.bg2),
      clipBehavior: Clip.antiAlias,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(9),
        side: BorderSide(color: line),
      ),
      child: SizedBox(
        width: 480,
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Padding(
              padding: const EdgeInsets.fromLTRB(14, 7, 6, 7),
              child: Row(
                children: [
                  Expanded(
                    child: Text(
                      'Зависимости · ${graph.title(graph.source)}',
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: const TextStyle(
                        fontSize: 15,
                        fontWeight: FontWeight.w600,
                      ),
                    ),
                  ),
                  _icon(Icons.close, 'Закрыть', () => Navigator.pop(context)),
                ],
              ),
            ),
            if (graph.waits.isNotEmpty)
              ConstrainedBox(
                constraints: BoxConstraints(maxHeight: maxHeight * .26),
                child: ListView.builder(
                  primary: false,
                  shrinkWrap: true,
                  itemCount: graph.waits.length,
                  itemBuilder: (_, i) => _existing(i),
                ),
              ),
            Divider(height: 1, color: line),
            if (graph.malformed && _editing == null)
              const Padding(
                padding: EdgeInsets.all(14),
                child: Text('Сначала замените или снимите повреждённую связь'),
              )
            else ...[
              Row(
                children: [
                  const SizedBox(width: 14),
                  VectorIcon(
                    Icons.search,
                    size: 16,
                    color: color(VectorColor.text3),
                  ),
                  const SizedBox(width: 10),
                  Expanded(
                    child: TextField(
                      autofocus: true,
                      controller: _query,
                      focusNode: _focus,
                      textInputAction: TextInputAction.search,
                      style: const TextStyle(fontSize: 13.5),
                      decoration: InputDecoration(
                        isDense: true,
                        border: InputBorder.none,
                        contentPadding: const EdgeInsets.symmetric(
                          vertical: 13,
                        ),
                        hintText: _editing == null
                            ? 'Добавить предшественника'
                            : 'Выбрать замену',
                      ),
                      onChanged: _search,
                      onSubmitted: (_) {
                        if (_visible.length == 1) _choose(_visible.single);
                      },
                    ),
                  ),
                  if (_editing != null)
                    TextButton(
                      onPressed: () => _edit(null),
                      child: const Text('Отмена'),
                    ),
                ],
              ),
              Divider(height: 1, color: line),
              Flexible(
                child: ConstrainedBox(
                  constraints: BoxConstraints(maxHeight: maxHeight * .4),
                  child: _visible.isEmpty
                      ? const Padding(
                          padding: EdgeInsets.all(18),
                          child: Text('Этапы не найдены'),
                        )
                      : ListView.builder(
                          controller: _scroll,
                          shrinkWrap: true,
                          itemCount: _visible.length,
                          itemBuilder: (_, i) => _choice(_visible[i]),
                        ),
                ),
              ),
            ],
          ],
        ),
      ),
    );
  }
}
