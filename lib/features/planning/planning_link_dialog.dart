part of 'planning_page.dart';

class _LinkDialog extends StatefulWidget {
  const _LinkDialog({
    required this.project,
    required this.data,
    this.current,
    this.assigned = const {},
  });
  final JsonObject data;
  final bool project;
  final String? current;
  final Set<String> assigned;
  @override
  State<_LinkDialog> createState() => _LinkDialogState();
}

typedef _LinkRow = ({String id, String title, String source, String search});

class _LinkDialogState extends State<_LinkDialog> {
  Color _color(VectorColor role) => context.appearance.color(role);
  final _scroll = ScrollController();
  late final _rows = _index();
  late List<_LinkRow> _visible = _rows;
  int _cursor = 0;
  bool _searching = false;
  double _extent = 0;

  String _fold(String value) => value.toLowerCase().replaceAll('ё', 'е');

  // Resolve locations once per dialog. Arrow keys never rescan the document.
  List<_LinkRow> _index() {
    final projects = (widget.data['projects'] as List).whereType<JsonObject>();
    final names = <String, String>{};
    final stages = <(String, String), String>{};
    if (!widget.project) {
      for (final p in projects) {
        final id = p['id'];
        if (id is! String) continue;
        names[id] = p['title']?.toString() ?? '';
        final list = p['stages'];
        if (p['stagesOn'] != true || list is! List) continue;
        for (final stage in list.whereType<JsonObject>()) {
          final sid = stage['id'];
          if (sid is String && sid != 'none') {
            stages[(id, sid)] = stage['title']?.toString() ?? '';
          }
        }
      }
    }
    final rows = <_LinkRow>[];
    final items = widget.project
        ? projects
        : (widget.data['tasks'] as List).whereType<JsonObject>();
    for (final item in items) {
      final id = item['id'];
      if (id is! String || id.isEmpty) continue;
      final raw = item['title']?.toString().trim() ?? '';
      final title = raw.isEmpty ? 'Без названия' : raw;
      var source = '';
      if (widget.project) {
        source = [
          if (item['archived'] == true) 'Архив',
          if (widget.assigned.contains(id)) 'Уже в цели',
        ].join(' · ');
      } else {
        final project = item['projectId'];
        final stage = item['stageId'];
        source = project == null
            ? item['list'] == 'home'
                  ? 'Дом'
                  : 'Личные задачи'
            : names[project] ?? 'Проект недоступен';
        if (project is String && stage is String) {
          final label = stages[(project, stage)];
          if (label != null && label.isNotEmpty) source = '$source · $label';
        }
      }
      final row = (
        id: id,
        title: title,
        source: source,
        search: _fold('$title $source'),
      );
      if (id == widget.current) {
        rows.insert(0, row);
      } else {
        rows.add(row);
      }
    }
    return rows;
  }

  @override
  void dispose() {
    _scroll.dispose();
    super.dispose();
  }

  void _filter(String value) {
    final query = _fold(value.trim());
    setState(() {
      _searching = query.isNotEmpty;
      _visible = _searching
          ? _rows.where((e) => e.search.contains(query)).toList()
          : _rows;
      _cursor = 0;
    });
    if (_scroll.hasClients) _scroll.jumpTo(0);
  }

  void _step(int delta) {
    if (_visible.isEmpty) return;
    setState(() => _cursor = (_cursor + delta).clamp(0, _visible.length - 1));
    if (!_scroll.hasClients) return;
    final position = _scroll.position;
    final top = _cursor * _extent;
    final bottom = top + _extent - position.viewportDimension;
    if (top < position.pixels) {
      _scroll.jumpTo(top);
    } else if (bottom > position.pixels) {
      _scroll.jumpTo(bottom.clamp(0.0, position.maxScrollExtent));
    }
  }

  void _choose(int index) {
    if (_visible.isEmpty) return;
    final id = _visible[index].id;
    Navigator.pop(context, id == widget.current ? null : id);
  }

  @override
  Widget build(BuildContext context) {
    final size = MediaQuery.sizeOf(context);
    final scale = MediaQuery.textScalerOf(context).scale(13) / 13;
    _extent = (widget.project ? 38 : 50) * math.max(1, scale);
    final unlink = widget.current != null && !_searching;
    final height =
        58 +
        (_visible.isEmpty ? 64 : _visible.length * _extent) +
        (unlink ? 40 : 0);
    final divider = BorderSide(color: _color(VectorColor.stroke2));
    return CallbackShortcuts(
      bindings: {
        const SingleActivator(LogicalKeyboardKey.arrowDown): () => _step(1),
        const SingleActivator(LogicalKeyboardKey.arrowUp): () => _step(-1),
        const SingleActivator(LogicalKeyboardKey.escape): () =>
            Navigator.pop(context),
      },
      child: Dialog(
        alignment: Alignment.topCenter,
        insetPadding: EdgeInsets.fromLTRB(12, size.height * .18, 12, 12),
        backgroundColor: _color(VectorColor.bg2),
        clipBehavior: Clip.antiAlias,
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(10),
          side: divider,
        ),
        child: SizedBox(
          width: 440,
          height: math.min(
            height.toDouble(),
            math.min(460.0, size.height * .72),
          ),
          child: Column(
            children: [
              Container(
                height: 46,
                padding: const EdgeInsets.only(left: 14, right: 8),
                decoration: BoxDecoration(border: Border(bottom: divider)),
                child: Row(
                  children: [
                    VectorIcon(
                      Icons.search,
                      size: 17,
                      color: _color(VectorColor.text3),
                    ),
                    const SizedBox(width: 10),
                    Expanded(
                      child: TextField(
                        autofocus: true,
                        textInputAction: TextInputAction.search,
                        style: const TextStyle(fontSize: 14),
                        decoration: InputDecoration(
                          border: InputBorder.none,
                          isDense: true,
                          contentPadding: EdgeInsets.zero,
                          hintText: widget.project
                              ? 'Найти проект'
                              : 'Задача, проект или этап',
                        ),
                        onChanged: _filter,
                        onEditingComplete: () => _choose(_cursor),
                      ),
                    ),
                    _smallIcon(
                      Icons.close,
                      'Закрыть поиск',
                      () => Navigator.pop(context),
                    ),
                  ],
                ),
              ),
              Expanded(
                child: _visible.isEmpty
                    ? Center(
                        child: Text(
                          _searching
                              ? 'Ничего не найдено'
                              : widget.project
                              ? 'Пока нет проектов'
                              : 'Пока нет задач',
                          style: TextStyle(
                            fontSize: 13,
                            color: _color(VectorColor.text3),
                          ),
                        ),
                      )
                    : Padding(
                        padding: const EdgeInsets.all(6),
                        child: ListView.builder(
                          controller: _scroll,
                          itemExtent: _extent,
                          itemCount: _visible.length,
                          itemBuilder: (_, i) => _row(i),
                        ),
                      ),
              ),
              if (unlink)
                Container(
                  height: 40,
                  alignment: Alignment.centerLeft,
                  decoration: BoxDecoration(border: Border(top: divider)),
                  padding: const EdgeInsets.symmetric(horizontal: 6),
                  child: _button(
                    'Снять связь',
                    () => Navigator.pop(context, ''),
                  ),
                ),
            ],
          ),
        ),
      ),
    );
  }

  Widget _row(int index) {
    final row = _visible[index];
    final current = row.id == widget.current;
    final active = _cursor == index;
    final color = _color(active ? VectorColor.accent : VectorColor.text3);
    return Semantics(
      selected: current,
      button: true,
      child: Material(
        color: active ? _color(VectorColor.accentSoft) : Colors.transparent,
        borderRadius: BorderRadius.circular(5),
        child: InkWell(
          borderRadius: BorderRadius.circular(5),
          onTap: () => _choose(index),
          child: Padding(
            padding: const EdgeInsets.symmetric(horizontal: 10),
            child: Row(
              children: [
                VectorIcon(
                  widget.project
                      ? Icons.layers_outlined
                      : Icons.check_circle_outline,
                  size: 16,
                  color: color,
                ),
                const SizedBox(width: 10),
                Expanded(
                  child: Column(
                    mainAxisAlignment: MainAxisAlignment.center,
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        row.title,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: const TextStyle(fontSize: 13.5, height: 1.35),
                      ),
                      if (!widget.project)
                        Text(
                          row.source,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: TextStyle(
                            fontSize: 12,
                            height: 1.4,
                            color: _color(VectorColor.text3),
                          ),
                        ),
                    ],
                  ),
                ),
                if (widget.project && row.source.isNotEmpty)
                  Text(
                    row.source,
                    style: TextStyle(
                      fontSize: 12,
                      color: _color(VectorColor.text3),
                    ),
                  ),
                const SizedBox(width: 8),
                SizedBox(
                  width: 18,
                  child: current
                      ? Tooltip(
                          message: 'Текущая связь',
                          child: VectorIcon(
                            Icons.check,
                            size: 15,
                            color: _color(VectorColor.accent),
                          ),
                        )
                      : active
                      ? VectorIcon(
                          Icons.subdirectory_arrow_left,
                          size: 15,
                          color: color,
                        )
                      : null,
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}
