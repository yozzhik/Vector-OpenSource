part of 'planning_page.dart';

class _PlanCanvas extends StatefulWidget {
  const _PlanCanvas({
    super.key,
    required this.nodes,
    required this.path,
    required this.initialScroll,
    required this.fit,
    required this.focusNode,
    required this.revision,
    required this.selected,
    required this.timeline,
    required this.unit,
    required this.zoom,
    required this.select,
    required this.add,
    required this.drop,
    required this.zoomBy,
  });
  final Map<String, JsonObject> nodes;
  final List<JsonObject> path;
  final Offset initialScroll;
  final bool fit;
  final ValueChanged<String> focusNode;
  final int revision;
  final String? selected;
  final bool timeline;
  final String unit;
  final double zoom;
  final ValueChanged<String?> select;
  final ValueChanged<String> add;
  final void Function(String, Offset, int?) drop;
  final void Function(int, Offset) zoomBy;

  @override
  State<_PlanCanvas> createState() => _PlanCanvasState();
}

class _PlanCanvasState extends State<_PlanCanvas> {
  Color _color(VectorColor role) => context.appearance.color(role);
  late final _x = ScrollController(
    initialScrollOffset: widget.initialScroll.dx,
    keepScrollOffset: false,
  );
  late final _y = ScrollController(
    initialScrollOffset: widget.initialScroll.dy,
    keepScrollOffset: false,
  );
  late final _scroll = Listenable.merge([_x, _y]);
  Offset get scroll => _x.hasClients && _y.hasClients
      ? Offset(_x.offset, _y.offset)
      : Offset.zero;
  Map<String, JsonObject> get _nodes => widget.nodes;
  Set<String> _path = const {};
  void _updatePath() {
    _path = {for (final node in widget.path) node['id'] as String};
  }

  late Map<String, Offset> _positions;
  late Size _size;
  PlanTimelineLayout? _time;
  bool _panning = false;
  String? _drag;
  Offset? _origin;
  Offset? _preview;
  int? _day;

  @override
  void initState() {
    super.initState();
    _layout();
  }

  @override
  void didUpdateWidget(_PlanCanvas oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.selected != widget.selected) _updatePath();
    if (oldWidget.revision != widget.revision ||
        oldWidget.timeline != widget.timeline ||
        oldWidget.unit != widget.unit) {
      final old = _time;
      final anchor =
          old != null &&
              widget.timeline &&
              oldWidget.unit != widget.unit &&
              _x.hasClients
          ? old.start + (_x.offset + 36 - planAxisLeft) / old.px
          : null;
      _layout();
      if (anchor != null) {
        WidgetsBinding.instance.addPostFrameCallback((_) {
          final time = _time;
          if (mounted && time != null) {
            _jump(_x, planAxisLeft + (anchor - time.start) * time.px - 36);
          }
        });
      }
    }
  }

  void _layout() {
    _drag = null;
    _preview = null;
    _updatePath();
    if (widget.timeline) {
      final l = planTimelineLayout(
        _nodes.values,
        unit: widget.unit,
        today: planToday(DateTime.now()),
      );
      _time = l;
      _positions = l.positions.map((id, p) => MapEntry(id, Offset(p.x, p.y)));
      _size = Size(l.width, l.height);
    } else {
      _time = null;
      final l = planLayout(_nodes.values);
      _positions = l.positions.map((id, p) => MapEntry(id, Offset(p.x, p.y)));
      _size = Size(l.width, l.height);
    }
  }

  @override
  void dispose() {
    _x.dispose();
    _y.dispose();
    super.dispose();
  }

  void _jump(ScrollController c, double value) {
    if (c.hasClients && c.position.hasContentDimensions) {
      final next = value.clamp(0.0, c.position.maxScrollExtent);
      if (c.offset != next) c.jumpTo(next);
    }
  }

  bool get busy => _origin != null || _panning;

  void jumpTo(Offset position) {
    _jump(_x, position.dx);
    _jump(_y, position.dy);
  }

  void centerOn(String? id) {
    if (!_x.hasClients || !_y.hasClients) return;
    final p = _positions[id];
    if (p == null) return home();
    final center = p + const Offset(planNodeWidth / 2, 0);
    jumpTo(
      center * widget.zoom -
          Offset(
            _x.position.viewportDimension / 2,
            _y.position.viewportDimension / 2,
          ),
    );
  }

  void home() {
    _jump(_x, 0);
    _jump(_y, 0);
  }

  void jumpToday() {
    _jump(_x, (_time?.todayX ?? 24) - 24);
    _jump(_y, 0);
  }

  void jumpUndated() {
    _jump(_x, (_time?.boundary ?? 24) - 24);
    _jump(_y, 0);
  }

  // Hold the same world point under the cursor. Toolbar zoom favours the
  // selected card when visible and otherwise the centre of the viewport.
  void anchorZoom(Offset? pointer) {
    final box = context.findRenderObject() as RenderBox?;
    if (box == null || !box.hasSize || !_x.hasClients || !_y.hasClients) return;
    final view = Offset.zero & box.size;
    final point = _positions[widget.selected];
    final center = point == null
        ? null
        : (point + const Offset(planNodeWidth / 2, 0)) * widget.zoom - scroll;
    final anchor = pointer != null
        ? box.globalToLocal(pointer)
        : center != null && view.contains(center)
        ? center
        : view.center;
    final world = (scroll + anchor) / widget.zoom;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted || widget.timeline) return;
      final next = world * widget.zoom - anchor;
      _jump(_x, next.dx);
      _jump(_y, next.dy);
    });
  }

  void reveal(String id, {bool animate = false}) {
    void go(ScrollController c, double value) {
      if (!animate ||
          MediaQuery.disableAnimationsOf(context) ||
          (value - c.offset).abs() > 2 * c.position.viewportDimension) {
        _jump(c, value);
        return;
      }
      c.animateTo(
        value.clamp(0.0, c.position.maxScrollExtent),
        duration: const Duration(milliseconds: 170),
        curve: Curves.easeOutCubic,
      );
    }

    final p = _positions[id];
    if (p == null || !_x.hasClients || !_y.hasClients) return;
    final z = widget.zoom;
    if (p.dx * z < _x.offset + 12 ||
        (p.dx + planNodeWidth) * z >
            _x.offset + _x.position.viewportDimension - 12) {
      go(_x, p.dx * z - 36);
    }
    if ((p.dy - 42) * z < _y.offset + (widget.timeline ? 47 : 0) ||
        (p.dy + 56) * z > _y.offset + _y.position.viewportDimension) {
      go(_y, p.dy * z - 110);
    }
  }

  void _move(String id, Offset global) {
    if (_origin == null || !_positions.containsKey(id)) return;
    final delta = global - _origin!;
    final start = _positions[id]!;
    final time = _time;
    if (_drag == null && (time == null ? delta.distance : delta.dx.abs()) < 5) {
      return;
    }
    setState(() {
      _drag = id;
      if (time != null) {
        final target = planTimelineDragTarget(
          layout: time,
          startLeft: start.dx,
          deltaX: delta.dx,
          undated: time.positions[id]!.day == null,
        );
        _preview = Offset(target.x, start.dy);
        _day = target.day;
      } else {
        final target = planMapDragPosition(
          startLeft: start.dx,
          startTop: start.dy - 30,
          deltaX: delta.dx,
          deltaY: delta.dy,
          zoom: widget.zoom,
        );
        _preview = Offset(target.x, target.y);
        _day = null;
      }
    });
  }

  void _finish({bool cancelled = false}) {
    final id = _drag, pos = _preview;
    _origin = null;
    if (id == null || pos == null) return;
    setState(() {
      _drag = null;
      _preview = null;
    });
    if (!cancelled) widget.drop(id, pos, _day);
  }

  void _wheel(PointerSignalEvent event) {
    if (event is! PointerScrollEvent || event.scrollDelta.dy == 0) return;
    final keys = HardwareKeyboard.instance;
    if (!widget.timeline && keys.isAltPressed) {
      GestureBinding.instance.pointerSignalResolver.register(
        event,
        (_) =>
            widget.zoomBy(event.scrollDelta.dy < 0 ? 10 : -10, event.position),
      );
    } else if (keys.isShiftPressed ||
        (widget.timeline &&
            _y.hasClients &&
            _y.position.maxScrollExtent == 0)) {
      GestureBinding.instance.pointerSignalResolver.register(
        event,
        (_) => _jump(_x, _x.offset + event.scrollDelta.dy),
      );
    }
  }

  @override
  Widget build(BuildContext context) => LayoutBuilder(
    builder: (context, box) {
      if (widget.fit) {
        // Toolbar ink and focus ticks should not repaint the fitted graph.
        return RepaintBoundary(
          key: const ValueKey('planning-fit-layer'),
          child: _wholeMap(box.biggest),
        );
      }
      final z = widget.zoom;
      final width = math.max(_size.width * z, box.maxWidth);
      final height = math.max(_size.height * z, box.maxHeight);
      return ScrollConfiguration(
        behavior: ScrollConfiguration.of(context).copyWith(scrollbars: false),
        child: Scrollbar(
          controller: _x,
          notificationPredicate: (n) => n.metrics.axis == Axis.horizontal,
          child: Scrollbar(
            controller: _y,
            notificationPredicate: (n) => n.metrics.axis == Axis.vertical,
            child: SingleChildScrollView(
              scrollDirection: Axis.horizontal,
              controller: _x,
              child: SingleChildScrollView(
                controller: _y,
                child: Listener(
                  onPointerSignal: _wheel,
                  child: SizedBox(
                    width: width,
                    height: height,
                    child: ListenableBuilder(
                      listenable: _scroll,
                      builder: (context, child) {
                        final left = _x.hasClients ? _x.offset : 0.0;
                        final top = _y.hasClients ? _y.offset : 0.0;
                        final viewport = Rect.fromLTWH(
                          left,
                          top,
                          box.maxWidth,
                          box.maxHeight,
                        );
                        return _visible(viewport, z);
                      },
                    ),
                  ),
                ),
              ),
            ),
          ),
        ),
      );
    },
  );

  // Fit actual node bounds, including manually moved nodes. This view has
  // no drag targets and never applies the destructive auto-layout command.
  Widget _wholeMap(Size size) {
    Rect? bounds;
    for (final p in _positions.values) {
      final rect = Rect.fromLTWH(p.dx, p.dy - 30, planNodeWidth, 60);
      bounds = bounds?.expandToInclude(rect) ?? rect;
    }
    if (bounds == null || size.isEmpty) return const SizedBox.shrink();
    final zoom = math.min(
      1.0,
      math.min(
        math.max(1.0, size.width - 32) / bounds.width,
        math.max(1.0, size.height - 32) / bounds.height,
      ),
    );
    final offset = bounds.center * zoom - size.center(Offset.zero);
    final miniature = zoom < .32 || _positions.length > 200;
    return Stack(
      fit: StackFit.expand,
      children: [
        CustomPaint(
          isComplex: true,
          painter: _PlanPainter(
            appearance: context.appearance,
            nodes: _nodes,
            positions: _positions,
            path: _path,
            zoom: zoom,
            offset: offset,
            time: null,
            drag: null,
            preview: null,
            miniature: miniature,
          ),
        ),
        if (miniature)
          MouseRegion(
            cursor: SystemMouseCursors.zoomIn,
            child: GestureDetector(
              behavior: HitTestBehavior.opaque,
              onTapUp: (event) {
                final point = (event.localPosition + offset) / zoom;
                String? nearest;
                // Leave empty space inert, even at very small scales.
                final hit = math.max(12.0, planNodeWidth * zoom / 2);
                double distance = hit * hit / (zoom * zoom);
                for (final e in _positions.entries) {
                  final center = e.value + const Offset(planNodeWidth / 2, 0);
                  final d = (point - center).distanceSquared;
                  if (d < distance) {
                    nearest = e.key;
                    distance = d;
                  }
                }
                if (nearest != null) widget.focusNode(nearest);
              },
            ),
          )
        else
          for (final e in _positions.entries)
            Positioned(
              key: ValueKey('fit-${e.key}'),
              left: e.value.dx * zoom - offset.dx,
              top: (e.value.dy - 30) * zoom - offset.dy,
              width: planNodeWidth * zoom,
              height: 60 * zoom,
              child: _overviewNode(e.key, zoom),
            ),
      ],
    );
  }

  Widget _overviewNode(String id, double zoom) {
    final node = _nodes[id]!;
    final title = node['title']?.toString() ?? '';
    final label = title.trim().isEmpty ? 'Без названия' : title;
    final goal = node['parent'] == null;
    final active = _path.contains(id);
    final radius = BorderRadius.circular(7 * zoom);
    final accent = _color(VectorColor.accent);
    return Tooltip(
      message: label,
      child: Material(
        color: widget.selected == id
            ? accent
            : active || goal
            ? Color.alphaBlend(
                _color(VectorColor.accentSoft),
                _color(VectorColor.bg0),
              )
            : _color(VectorColor.bg2),
        shape: RoundedRectangleBorder(
          borderRadius: radius,
          side: BorderSide(
            color: active ? accent : _color(VectorColor.stroke3),
            width: widget.selected == id ? 2 : 1,
          ),
        ),
        child: InkWell(
          mouseCursor: SystemMouseCursors.zoomIn,
          borderRadius: radius,
          hoverColor: _color(VectorColor.accentSoft),
          onTap: () => widget.focusNode(id),
          child: Padding(
            padding: EdgeInsets.symmetric(horizontal: 10 * zoom),
            child: Row(
              children: [
                if (zoom >= .55) ...[
                  VectorIcon(
                    node['done'] == true ? Icons.check : _symbol(node),
                    size: 15 * zoom,
                    color: _color(
                      widget.selected == id
                          ? VectorColor.onAccent
                          : active || goal
                          ? VectorColor.accent
                          : node['done'] == true
                          ? VectorColor.success
                          : VectorColor.text2,
                    ),
                  ),
                  SizedBox(width: 6 * zoom),
                ],
                Expanded(
                  child: Text(
                    label,
                    maxLines: zoom < .55 ? 1 : 2,
                    overflow: TextOverflow.ellipsis,
                    style: TextStyle(
                      fontSize: (14 * zoom).clamp(10.0, 14.0),
                      height: 1.2,
                      color: _color(
                        widget.selected == id
                            ? VectorColor.onAccent
                            : VectorColor.text1,
                      ),
                      fontWeight: active || goal
                          ? FontWeight.w600
                          : FontWeight.w400,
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

  // Keep the viewport, not a potential 750,000 px canvas, in the layer tree.
  // Only cards intersecting the visible area have elements and gesture targets.
  Widget _visible(Rect view, double z) {
    final children = <Widget>[
      Positioned.fill(
        child: MouseRegion(
          cursor: _panning
              ? SystemMouseCursors.grabbing
              : SystemMouseCursors.grab,
          child: GestureDetector(
            behavior: HitTestBehavior.opaque,
            onTap: () => widget.select(null),
            dragStartBehavior: DragStartBehavior.down,
            onPanStart: (_) => setState(() => _panning = true),
            onPanUpdate: (event) {
              _jump(_x, _x.offset - event.delta.dx);
              _jump(_y, _y.offset - event.delta.dy);
            },
            onPanEnd: (_) => setState(() => _panning = false),
            onPanCancel: () {
              if (_panning) setState(() => _panning = false);
            },
          ),
        ),
      ),
      Positioned.fromRect(
        rect: view,
        child: IgnorePointer(
          child: CustomPaint(
            painter: _PlanPainter(
              appearance: context.appearance,
              nodes: _nodes,
              path: _path,
              positions: _positions,
              drag: _drag,
              preview: _preview,
              time: _time,
              zoom: z,
              offset: view.topLeft,
            ),
          ),
        ),
      ),
    ];
    Widget? front, selected;
    for (final entry in _positions.entries) {
      final id = entry.key;
      final moving = id == _drag;
      final p = moving ? _preview! : entry.value;
      final x = p.dx * z, y = (p.dy - (widget.timeline ? 42 : 30)) * z;
      if (!moving &&
          (x > view.right + 12 * z ||
              x + planNodeWidth * z < view.left ||
              y > view.bottom ||
              y + 90 * z < view.top)) {
        continue;
      }
      final node = _nodes[id]!;
      final card = Positioned(
        key: ValueKey('position-$id'),
        left: x - 11 * z,
        top: y,
        width: (planNodeWidth + 11) * z,
        height: 86 * z,
        child: FittedBox(
          alignment: Alignment.topLeft,
          child: SizedBox(
            width: planNodeWidth + 11,
            height: 86,
            child: _PlanCard(
              node: node,
              selected: widget.selected == id,
              onPath: _path.contains(id),
              timeline: widget.timeline,
              dragging: moving,
              day: moving ? _day : _time?.positions[id]?.day,
              select: () => widget.select(id),
              add: () => widget.add(id),
              start: (pos) => _origin = pos,
              move: (pos) => _move(id, pos),
              end: _finish,
              cancel: () => _finish(cancelled: true),
            ),
          ),
        ),
      );
      if (moving) {
        front = card;
      } else if (widget.selected == id) {
        selected = card;
      } else {
        children.add(card);
      }
    }
    if (selected != null) children.add(selected);
    if (front != null) children.add(front);
    final time = _time;
    if (time != null) {
      children.add(
        Positioned(
          left: view.left,
          top: view.top,
          width: view.width,
          height: 47,
          child: _ruler(time, view),
        ),
      );
    }
    return Stack(clipBehavior: Clip.none, children: children);
  }

  Widget _ruler(PlanTimelineLayout time, Rect view) {
    Widget label(
      double x,
      String text, {
      double top = 6,
      bool accent = false,
      bool bold = false,
    }) => Positioned(
      left: x - view.left + 7,
      top: top,
      child: Text(
        text,
        style: TextStyle(
          fontSize: 11,
          height: 1.55,
          fontWeight: accent || bold ? FontWeight.w600 : FontWeight.normal,
          color: _color(accent ? VectorColor.accent : VectorColor.text2),
        ),
      ),
    );
    return Container(
      decoration: BoxDecoration(
        color: _color(VectorColor.bg1),
        border: Border(bottom: BorderSide(color: _color(VectorColor.stroke2))),
      ),
      child: Stack(
        children: [
          for (final tick in time.ticks)
            if (tick.x > view.left - 130 && tick.x < view.right) ...[
              Positioned(
                left: tick.x - view.left,
                top: 6,
                bottom: 0,
                width: 1,
                child: ColoredBox(color: _color(VectorColor.stroke2)),
              ),
              label(tick.x, tick.label),
            ],
          Positioned(
            left: time.todayX - view.left,
            top: 26,
            height: 16,
            width: 2,
            child: ColoredBox(color: _color(VectorColor.accent)),
          ),
          label(time.todayX, 'Сегодня', top: 25, accent: true),
          if (time.undatedCount > 0)
            label(
              time.boundary + 24,
              'Без срока · ${time.undatedCount}',
              top: 12,
              bold: true,
            ),
        ],
      ),
    );
  }
}

class _PlanPainter extends CustomPainter {
  final VectorAppearance appearance;
  Color _color(VectorColor role) => appearance.color(role);
  _PlanPainter({
    required this.appearance,
    this.miniature = false,
    required this.path,
    required this.nodes,
    required this.positions,
    required this.drag,
    required this.preview,
    required this.time,
    required this.zoom,
    required this.offset,
  });
  final Map<String, JsonObject> nodes;
  final Set<String> path;
  final bool miniature;
  final Map<String, Offset> positions;
  final String? drag;
  final Offset? preview;
  final PlanTimelineLayout? time;
  final double zoom;
  final Offset offset;

  @override
  void paint(Canvas canvas, Size size) {
    final l = time;
    final paint = Paint()..color = _color(VectorColor.stroke1);
    canvas.save();
    canvas.clipRect(Offset.zero & size);
    if (l == null) {
      // Round 2 px points keep the original radius and grid origin, with one
      // draw call for this viewport instead of one per dot.
      final dots = <Offset>[];
      for (double x = 10 - offset.dx % 20; x < size.width; x += 20) {
        for (double y = 10 - offset.dy % 20; y < size.height; y += 20) {
          dots.add(Offset(x, y));
        }
      }
      canvas.drawPoints(
        ui.PointMode.points,
        dots,
        Paint()
          ..color = paint.color
          ..strokeCap = StrokeCap.round
          ..strokeWidth = 2,
      );
    } else {
      void line(double x, VectorColor color) {
        final dx = x - offset.dx;
        if (dx < 0 || dx > size.width) return;
        canvas.drawRect(
          Rect.fromLTWH(dx, 0, 1, size.height),
          paint..color = _color(color),
        );
      }

      for (final tick in l.ticks) {
        line(tick.x, VectorColor.stroke1);
      }
      line(l.todayX, VectorColor.accentLine);
      if (l.undatedCount > 0) {
        final x = l.boundary - offset.dx;
        if (x < size.width) {
          canvas.drawRect(
            Rect.fromLTRB(x, 0, size.width, size.height),
            paint..color = _color(VectorColor.bg1),
          );
          for (double y = 0; y < size.height; y += 8) {
            canvas.drawRect(
              Rect.fromLTWH(x, y, 1, 4),
              paint..color = _color(VectorColor.stroke3),
            );
          }
        }
      }
    }
    canvas.translate(-offset.dx, -offset.dy);
    canvas.scale(zoom);
    final visible = Rect.fromLTWH(
      offset.dx / zoom,
      offset.dy / zoom,
      size.width / zoom,
      size.height / zoom,
    ).inflate(32);
    paint
      ..style = PaintingStyle.stroke
      ..strokeWidth = l == null ? 1.5 : 1.6
      ..color = _color(
        l == null && path.length < 2 ? VectorColor.text4 : VectorColor.stroke4,
      );
    final accent = Paint()
      ..style = PaintingStyle.stroke
      ..color = _color(VectorColor.accent)
      ..strokeCap = StrokeCap.round
      ..strokeJoin = StrokeJoin.round
      ..strokeWidth = math.max(2.6, (miniature ? 1.5 : 2.2) / zoom);
    Offset? at(Object? id) =>
        id == drag && drag != null ? preview : positions[id];
    // In the miniature only, batch the uniform background strokes. The
    // selected route and arrowheads stay on top and retain their own paint.
    final branches = miniature ? Path() : null;
    void connect(String id, {required bool active}) {
      final a = at(id), b = at(nodes[id]?['parent']);
      if (a == null || b == null || a == b) return;
      if (math.max(a.dy, b.dy) < visible.top ||
          math.min(a.dy, b.dy) > visible.bottom ||
          math.min(a.dx, b.dx) > visible.right ||
          math.max(a.dx, b.dx) + planNodeWidth < visible.left) {
        return;
      }
      final c = planCurve(
        (x: a.dx, y: a.dy),
        (x: b.dx, y: b.dy),
        timeline: l != null,
      );
      final line = active ? Path() : branches ?? Path();
      line
        ..moveTo(c.start.toDouble(), a.dy)
        ..cubicTo(
          c.c1.toDouble(),
          a.dy,
          c.c2.toDouble(),
          b.dy,
          c.end.toDouble(),
          b.dy,
        );
      if (line != branches) canvas.drawPath(line, active ? accent : paint);
      // Midpoint and tangent of the cubic at t = 1/2. Keep the arrow
      // oriented even when a deadline makes the connection run backwards.
      if (active) {
        final tangent = Offset(
          (c.end + c.c2 - c.c1 - c.start).toDouble(),
          2 * (b.dy - a.dy),
        );
        if (tangent.distance * zoom < 20) return;
        final midpoint = Offset(
          (c.start + 3 * c.c1 + 3 * c.c2 + c.end) / 8,
          (a.dy + b.dy) / 2,
        );
        final forward = tangent / tangent.distance;
        final side = Offset(-forward.dy, forward.dx);
        final tip = midpoint + forward * 4;
        final base = midpoint - forward * 3;
        canvas.drawLine(base + side * 4, tip, accent);
        canvas.drawLine(base - side * 4, tip, accent);
      }
    }

    // Draw the route last so a crossing branch never hides its direction.
    for (final id in nodes.keys) {
      if (!path.contains(id)) connect(id, active: false);
    }
    if (branches != null) canvas.drawPath(branches, paint);
    for (final id in path) {
      connect(id, active: true);
    }
    if (miniature) {
      paint.style = PaintingStyle.fill;
      final width = math.max(planNodeWidth.toDouble(), 4 / zoom);
      final height = math.max(60.0, 3 / zoom);
      // Batch identical fills. Draw goals above ordinary nodes and the
      // selected route last so it stays visible where marks overlap.
      final marks = <VectorColor, Path>{};
      for (final e in positions.entries) {
        final center = e.value + const Offset(planNodeWidth / 2, 0);
        final color = path.contains(e.key)
            ? VectorColor.accent
            : nodes[e.key]?['parent'] == null
            ? VectorColor.text1
            : VectorColor.text3;
        (marks[color] ??= Path()).addRect(
          Rect.fromCenter(center: center, width: width, height: height),
        );
      }
      for (final color in [
        VectorColor.text3,
        VectorColor.text1,
        VectorColor.accent,
      ]) {
        final mark = marks[color];
        if (mark != null) canvas.drawPath(mark, paint..color = _color(color));
      }
    }
    canvas.restore();
  }

  @override
  bool shouldRepaint(_PlanPainter old) =>
      appearance != old.appearance ||
      old.miniature != miniature ||
      old.path != path ||
      old.positions != positions ||
      old.offset != offset ||
      old.zoom != zoom ||
      old.preview != preview ||
      old.drag != drag;
}

class _PlanCard extends StatefulWidget {
  const _PlanCard({
    required this.node,
    required this.selected,
    required this.onPath,
    required this.timeline,
    required this.dragging,
    required this.day,
    required this.select,
    required this.add,
    required this.start,
    required this.move,
    required this.end,
    required this.cancel,
  });
  final JsonObject node;
  final bool selected, onPath, timeline, dragging;
  final int? day;
  final VoidCallback select, add, end, cancel;
  final ValueChanged<Offset> start, move;
  @override
  State<_PlanCard> createState() => _PlanCardState();
}

class _PlanCardState extends State<_PlanCard> {
  Color _color(VectorColor role) => context.appearance.color(role);
  bool hover = false;
  @override
  Widget build(BuildContext context) {
    final n = widget.node;
    final goal = n['parent'] == null;
    final done = n['done'] == true;
    final title = n['title']?.toString() ?? '';
    final iso = n['due']?.toString() ?? '';
    final due = widget.timeline
        ? (widget.day == null ? '' : formatPlanDay(widget.day!))
        : planDay(iso) == null
        ? iso
        : iso.split('-').reversed.join('.');
    final linked = [
      n['projectId'],
      n['taskId'],
    ].any((id) => id is String && id.isNotEmpty);
    final selected = widget.selected || widget.dragging;
    final strong = goal || isPlanningProjectBranch(n);
    final ink = _color(
      selected
          ? VectorColor.onAccent
          : done
          ? VectorColor.success
          : widget.onPath || goal
          ? VectorColor.accent
          : VectorColor.text2,
    );
    final background = _color(
      hover
          ? VectorColor.bg4
          : strong
          ? VectorColor.bg3
          : VectorColor.bg2,
    );
    return MouseRegion(
      cursor: widget.dragging
          ? SystemMouseCursors.grabbing
          : SystemMouseCursors.grab,
      onEnter: (_) => setState(() => hover = true),
      onExit: (_) => setState(() => hover = false),
      child: Stack(
        children: [
          Padding(
            padding: const EdgeInsets.only(left: 11),
            child: GestureDetector(
              key: ValueKey("plan-node-${n['id']}"),
              behavior: HitTestBehavior.opaque,
              onTap: widget.select,
              dragStartBehavior: DragStartBehavior.down,
              // Compete with the scroll views on each axis. A pan recognizer
              // loses short one-day drags to the horizontal scroll view.
              onHorizontalDragStart: (e) => widget.start(e.globalPosition),
              onHorizontalDragUpdate: (e) => widget.move(e.globalPosition),
              onHorizontalDragEnd: (_) => widget.end(),
              onHorizontalDragCancel: widget.cancel,
              onVerticalDragStart: widget.timeline
                  ? null
                  : (e) => widget.start(e.globalPosition),
              onVerticalDragUpdate: widget.timeline
                  ? null
                  : (e) => widget.move(e.globalPosition),
              onVerticalDragEnd: widget.timeline ? null : (_) => widget.end(),
              onVerticalDragCancel: widget.timeline ? null : widget.cancel,
              child: Container(
                width: planNodeWidth,
                height: widget.timeline ? 84 : null,
                constraints: const BoxConstraints(minHeight: 60),
                decoration: BoxDecoration(
                  color: selected
                      ? _color(VectorColor.accent)
                      : widget.onPath
                      ? Color.alphaBlend(
                          _color(VectorColor.accentSoft),
                          background,
                        )
                      : background,
                  border: Border.all(
                    color: _color(
                      selected || widget.onPath
                          ? VectorColor.accent
                          : hover
                          ? VectorColor.text3
                          : goal
                          ? VectorColor.accentLine
                          : strong
                          ? VectorColor.stroke4
                          : VectorColor.stroke3,
                    ),
                  ),
                  borderRadius: BorderRadius.circular(10),
                  boxShadow: selected || hover
                      ? const [
                          BoxShadow(
                            color: Colors.black26,
                            blurRadius: 10,
                            offset: Offset(0, 3),
                          ),
                        ]
                      : null,
                ),
                padding: const EdgeInsets.symmetric(
                  horizontal: 11,
                  vertical: 7,
                ),
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Row(
                      children: [
                        VectorIcon(
                          done ? Icons.check : _symbol(n),
                          size: 14,
                          color: ink,
                        ),
                        const SizedBox(width: 4),
                        Expanded(
                          child: FittedBox(
                            fit: BoxFit.scaleDown,
                            alignment: Alignment.centerLeft,
                            child: Text(
                              done ? 'Выполнено' : _kind(n),
                              style: TextStyle(
                                fontSize: 11.5,
                                height: 1.28,
                                fontWeight: FontWeight.w600,
                                color: ink,
                              ),
                            ),
                          ),
                        ),
                        if (linked) ...[
                          VectorIcon(Icons.link, size: 12, color: ink),
                          const SizedBox(width: 5),
                        ],
                        if (due.isNotEmpty)
                          ConstrainedBox(
                            constraints: const BoxConstraints(maxWidth: 72),
                            child: Text(
                              due,
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                              style: TextStyle(
                                fontSize: 11.5,
                                height: 1.28,
                                color: _color(
                                  selected
                                      ? VectorColor.onAccent
                                      : VectorColor.text2,
                                ),
                              ),
                            ),
                          ),
                      ],
                    ),
                    const SizedBox(height: 4),
                    Flexible(
                      child: Tooltip(
                        message: title,
                        waitDuration: const Duration(milliseconds: 450),
                        child: Text(
                          title.isEmpty ? 'Без названия' : title,
                          style: TextStyle(
                            fontSize: widget.timeline ? 13 : 14,
                            height: 1.25,
                            color: _color(
                              selected
                                  ? VectorColor.onAccent
                                  : VectorColor.text1,
                            ),
                            fontWeight: strong || selected
                                ? FontWeight.w600
                                : FontWeight.w400,
                          ),
                          maxLines: 2,
                          overflow: TextOverflow.ellipsis,
                        ),
                      ),
                    ),
                  ],
                ),
              ),
            ),
          ),
          if (hover || widget.selected)
            Positioned(
              left: 0,
              top: 20,
              child: Material(
                color: _color(VectorColor.bg2),
                shape: CircleBorder(
                  side: BorderSide(color: _color(VectorColor.stroke2)),
                ),
                child: Tooltip(
                  message: 'Добавить ветвь',
                  child: InkWell(
                    onTap: widget.add,
                    customBorder: const CircleBorder(),
                    child: const SizedBox.square(
                      dimension: 20,
                      child: Center(child: VectorIcon(Icons.add, size: 13)),
                    ),
                  ),
                ),
              ),
            ),
        ],
      ),
    );
  }
}
