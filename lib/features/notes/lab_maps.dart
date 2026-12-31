part of 'project_notes.dart';

extension _MindMaps on _ProjectNotesState {
  Future<void> _openMaps() async {
    if (!_hasProject) return;
    final project = widget.project;
    final doc = widget.store?.document;
    bool available() =>
        mounted &&
        identical(project, widget.project) &&
        identical(doc, widget.store?.document) &&
        _hasProject;
    if (editing && !await _flushDraft()) return;
    if (!mounted || !available()) return;
    final raw = project['mindMaps'];
    if (raw != null && raw is! List) return;
    final maps = (raw as List? ?? const []).whereType<JsonObject>().where(
      (m) => m['archived'] != true && m['hidden'] != true,
    );
    final original = await showDialog<JsonObject>(
      context: context,
      builder: (ctx) => SimpleDialog(
        title: const Text('Интеллект-карты'),
        children: [
          for (final entry in maps)
            SimpleDialogOption(
              onPressed: () => Navigator.pop(ctx, entry),
              child: Text(entry['title'].toString()),
            ),
          if (_canWriteProject)
            SimpleDialogOption(
              onPressed: () => Navigator.pop(ctx, <String, dynamic>{}),
              child: const Row(
                children: [
                  VectorIcon(Icons.add),
                  SizedBox(width: 8),
                  Text('Новая карта'),
                ],
              ),
            ),
          if (maps.isEmpty && !_canWriteProject)
            const SimpleDialogOption(child: Text('В проекте нет карт')),
        ],
      ),
    );
    if (!mounted ||
        original == null ||
        !available() ||
        !identical(project['mindMaps'], raw) ||
        (original.isEmpty ? !_canWriteProject : !maps.contains(original))) {
      return;
    }
    final fresh = original.isEmpty;
    final snapshot = jsonEncode(original);
    final clone = jsonDecode(snapshot) as JsonObject;
    if (fresh) {
      final id = newEntityId('node');
      clone.addAll({
        'id': newEntityId('map'),
        'title': 'Новая карта',
        'nodes': <dynamic>[
          <String, dynamic>{
            'id': id,
            'text': 'Главная идея',
            'x': 42.0,
            'y': 96.0,
          },
        ],
        'links': <dynamic>[],
      });
    }
    final ids = <String>{};
    if (clone['nodes'] is! List ||
        clone['links'] is! List ||
        clone['title'] is! String ||
        (clone['nodes'] as List).any(
          (n) =>
              n is! JsonObject ||
              n['text'] is! String ||
              n['id'] is! String ||
              !ids.add(n['id']) ||
              n['x'] is! num ||
              n['y'] is! num ||
              !(n['x'] as num).isFinite ||
              !(n['y'] as num).isFinite,
        )) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(
          content: Text('Не удалось открыть карту. Проверьте формат узлов.'),
        ),
      );
      return;
    }
    await showDialog<void>(
      context: context,
      barrierDismissible: false,
      builder: (_) => _MapEditor(
        draft: clone,
        readOnly: !_canWriteProject || _locked(original),
        commit: () async {
          if (!available() ||
              !_canWriteProject ||
              _locked(original) ||
              !identical(project['mindMaps'], raw) ||
              !fresh &&
                  (!maps.contains(original) ||
                      snapshot != jsonEncode(original))) {
            return false;
          }
          final rows = List<dynamic>.of(raw ?? []);
          if (fresh) {
            rows.add(clone);
          } else {
            rows[rows.indexOf(original)] = clone;
          }
          return widget.commit(() => project['mindMaps'] = rows, () {
            if (raw == null) {
              project.remove('mindMaps');
            } else {
              project['mindMaps'] = raw;
            }
          });
        },
      ),
    );
  }
}

class _MapEditor extends StatefulWidget {
  const _MapEditor({
    required this.draft,
    required this.commit,
    required this.readOnly,
  });
  final bool readOnly;
  final JsonObject draft;
  final Future<bool> Function() commit;
  @override
  State<_MapEditor> createState() => _MapEditorState();
}

class _MapEditorState extends State<_MapEditor> {
  late final nodes = (widget.draft['nodes'] as List).cast<JsonObject>();
  late final links = widget.draft['links'] as List;
  late JsonObject? selected = nodes.firstOrNull;
  final transform = TransformationController();
  bool linking = false, busy = false, error = false;
  @override
  void dispose() {
    transform.dispose();
    super.dispose();
  }

  Future<void> label([JsonObject? node]) async {
    var value = node?['text']?.toString() ?? '';
    final result = await showVectorDialog<String>(
      context: context,
      builder: (ctx) => VectorDialog(
        title: Text(node == null ? 'Добавить узел' : 'Название узла'),
        content: TextFormField(
          initialValue: value,
          autofocus: true,
          onChanged: (v) => value = v,
          onFieldSubmitted: (v) => Navigator.pop(ctx, v.trim()),
        ),
        confirmLabel: 'Готово',
        onConfirm: () => Navigator.pop(ctx, value.trim()),
      ),
    );
    if (!mounted || result == null || result.isEmpty || busy) return;
    setState(() {
      linking = false;
      if (node != null) {
        node['text'] = result;
        return;
      }
      final id = newEntityId('node');
      final parent = selected;
      final x = ((parent?['x'] as num? ?? 10) + 192).clamp(0, 2180).toDouble();
      var y = (parent?['y'] as num? ?? 36).toDouble();
      while (nodes.any(
            (n) => (n['x'] - x).abs() < 168 && (n['y'] - y).abs() < 58,
          ) &&
          y < 1710) {
        y += 78;
      }
      selected = <String, dynamic>{'id': id, 'text': result, 'x': x, 'y': y};
      nodes.add(selected!);
      if (parent != null) links.add([parent['id'], id]);
      final zoom = transform.value.getMaxScaleOnAxis();
      final offset = transform.value.getTranslation();
      final size = context.size;
      if (size != null &&
          (x * zoom + offset.x > size.width - 240 ||
              y * zoom + offset.y > size.height - 230)) {
        transform.value = Matrix4.translationValues(128 - x, 116 - y, 0);
      }
    });
  }

  void choose(JsonObject n) {
    setState(() {
      if (linking && selected != null && n != selected) {
        final a = selected!['id'], b = n['id'];
        final exists = links
            .whereType<List>()
            .where((e) => e.length == 2 && e.contains(a) && e.contains(b))
            .firstOrNull;
        if (exists != null) {
          links.remove(exists);
        } else {
          links.add([a, b]);
        }
      }
      selected = n;
      linking = false;
    });
  }

  Future<void> save() async {
    if (widget.readOnly ||
        busy ||
        widget.draft['title'].toString().trim().isEmpty) {
      return;
    }
    setState(() => busy = true);
    final ok = await widget.commit();
    if (!mounted) return;
    if (ok) {
      Navigator.pop(context);
    } else {
      setState(() {
        busy = false;
        error = true;
      });
    }
  }

  @override
  Widget build(BuildContext context) {
    final c = context.appearance.color;
    final centers = {
      for (final n in nodes)
        n['id'] as String: Offset(
          (n['x'] as num).toDouble() + 80,
          (n['y'] as num).toDouble() + 26,
        ),
    };
    return Dialog(
      insetPadding: const EdgeInsets.all(14),
      child: ConstrainedBox(
        constraints: const BoxConstraints(maxWidth: 1120, maxHeight: 810),
        child: Padding(
          padding: const EdgeInsets.all(12),
          child: AbsorbPointer(
            absorbing: busy,
            child: Column(
              children: [
                Row(
                  children: [
                    Expanded(
                      child: TextFormField(
                        key: const ValueKey('map-title'),
                        readOnly: widget.readOnly,
                        initialValue: widget.draft['title'],
                        onChanged: (v) =>
                            setState(() => widget.draft['title'] = v),
                        style: const TextStyle(
                          fontSize: 17,
                          fontWeight: FontWeight.w600,
                        ),
                      ),
                    ),
                    const SizedBox(width: 10),
                    if (widget.readOnly)
                      const Text('Только чтение')
                    else
                      FilledButton(
                        onPressed:
                            widget.draft['title'].toString().trim().isEmpty
                            ? null
                            : save,
                        child: const Text('Сохранить'),
                      ),
                    IconButton(
                      tooltip: widget.readOnly
                          ? 'Закрыть'
                          : 'Закрыть без сохранения',
                      onPressed: () => Navigator.pop(context),
                      icon: const VectorIcon(Icons.close),
                    ),
                  ],
                ),
                if (error)
                  Text(
                    'Проверьте доступ и актуальность карты. Изменения не записаны.',
                    style: TextStyle(color: c(VectorColor.danger)),
                  ),
                SingleChildScrollView(
                  scrollDirection: Axis.horizontal,
                  child: Row(
                    children: [
                      if (!widget.readOnly) ...[
                        TextButton.icon(
                          onPressed: label,
                          icon: const VectorIcon(Icons.add),
                          label: const Text('Добавить узел'),
                        ),
                        TextButton.icon(
                          onPressed: selected == null
                              ? null
                              : () => label(selected),
                          icon: const Icon(Icons.edit_outlined, size: 16),
                          label: const Text('Переименовать'),
                        ),
                        TextButton.icon(
                          onPressed: selected == null || nodes.length < 2
                              ? null
                              : () => setState(() => linking = !linking),
                          icon: const Icon(Icons.link, size: 17),
                          label: Text(
                            linking
                                ? 'Выберите второй узел'
                                : 'Связать / разъединить',
                          ),
                        ),
                      ],
                      IconButton(
                        tooltip: 'К началу',
                        onPressed: () => transform.value = Matrix4.identity(),
                        icon: const VectorIcon(Icons.home_outlined),
                      ),
                    ],
                  ),
                ),
                Expanded(
                  child: ColoredBox(
                    color: c(VectorColor.bg0),
                    child: InteractiveViewer(
                      transformationController: transform,
                      minScale: .3,
                      maxScale: 2,
                      constrained: false,
                      child: SizedBox(
                        width: 2400,
                        height: 1900,
                        child: Stack(
                          children: [
                            Positioned.fill(
                              child: CustomPaint(
                                painter: _MapEdges(
                                  centers,
                                  links,
                                  c(VectorColor.accent),
                                ),
                              ),
                            ),
                            for (final n in nodes)
                              Positioned(
                                key: ValueKey(n['id']),
                                left: centers[n['id']]!.dx - 80,
                                top: centers[n['id']]!.dy - 26,
                                width: 160,
                                height: 52,
                                child: GestureDetector(
                                  dragStartBehavior: DragStartBehavior.down,
                                  onPanUpdate: widget.readOnly
                                      ? null
                                      : (e) => setState(() {
                                          n['x'] = (n['x'] + e.delta.dx).clamp(
                                            0.0,
                                            2240.0,
                                          );
                                          n['y'] = (n['y'] + e.delta.dy).clamp(
                                            0.0,
                                            1848.0,
                                          );
                                        }),
                                  child: OutlinedButton(
                                    onPressed: () => choose(n),
                                    style: OutlinedButton.styleFrom(
                                      backgroundColor: c(
                                        n == selected
                                            ? VectorColor.bg4
                                            : VectorColor.bg2,
                                      ),
                                      side: BorderSide(
                                        color: c(
                                          n == selected
                                              ? VectorColor.accent
                                              : VectorColor.stroke3,
                                        ),
                                      ),
                                      shape: RoundedRectangleBorder(
                                        borderRadius: BorderRadius.circular(9),
                                      ),
                                    ),
                                    child: Text(
                                      n['text'],
                                      maxLines: 2,
                                      overflow: TextOverflow.ellipsis,
                                      textAlign: TextAlign.center,
                                    ),
                                  ),
                                ),
                              ),
                          ],
                        ),
                      ),
                    ),
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

class _MapEdges extends CustomPainter {
  const _MapEdges(this.centers, this.edges, this.color);
  final Map<String, Offset> centers;
  final List edges;
  final Color color;
  @override
  void paint(Canvas canvas, Size size) {
    final p = Paint()
      ..color = color
      ..strokeWidth = 1.6
      ..style = PaintingStyle.stroke;
    for (final edge in edges.whereType<List>()) {
      if (edge.length != 2) continue;
      final a = centers[edge.first], b = centers[edge.last];
      if (a == null || b == null) continue;
      final x = (a.dx + b.dx) / 2;
      canvas.drawPath(
        Path()
          ..moveTo(a.dx, a.dy)
          ..cubicTo(x, a.dy, x, b.dy, b.dx, b.dy),
        p,
      );
    }
  }

  @override
  bool shouldRepaint(_MapEdges oldDelegate) => true;
}
