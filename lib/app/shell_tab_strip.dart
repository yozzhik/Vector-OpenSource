part of 'shell_page.dart';

/// The window drag area starts after this strip and its adjacent "+" action.
/// Scroll only the tabs. Keep both arrows in place while there is overflow.
class _TabStrip extends StatefulWidget {
  const _TabStrip({
    required this.tabs,
    required this.active,
    required this.stride,
    required this.item,
  });

  final List<WorkingTab> tabs;
  final WorkingTab active;
  final double? stride;
  final Widget Function(
    WorkingTab tab,
    int index,
    FocusNode node,
    ValueChanged<int> focusAt,
  )
  item;

  @override
  State<_TabStrip> createState() => _TabStripState();
}

class _TabStripState extends State<_TabStrip> {
  static const _arrow = 24.0;
  final _scroll = ScrollController(keepScrollOffset: false);
  final _nodes = <WorkingTab, FocusNode>{};
  bool _overflow = false, _left = false, _right = false;

  @override
  void initState() {
    super.initState();
    _scroll.addListener(_edges);
  }

  @override
  void didUpdateWidget(_TabStrip oldWidget) {
    super.didUpdateWidget(oldWidget);
    _nodes.removeWhere((tab, node) {
      if (widget.tabs.contains(tab)) return false;
      node.dispose();
      return true;
    });
  }

  @override
  void dispose() {
    for (final node in _nodes.values) {
      node.dispose();
    }
    _scroll.dispose();
    super.dispose();
  }

  void _edges() {
    final p = _scroll.position;
    final left = p.extentBefore > .5, right = p.extentAfter > .5;
    if (left != _left || right != _right) {
      setState(() {
        _left = left;
        _right = right;
      });
    }
  }

  void _move(double delta) {
    final p = _scroll.position;
    final step = widget.stride;
    final to = step == null
        ? p.pixels + delta
        : ((p.pixels / step).round() +
                  delta.sign *
                      (delta.abs() / step).round().clamp(
                        1,
                        widget.tabs.length,
                      )) *
              step;
    _scroll.jumpTo(to.clamp(0.0, p.maxScrollExtent).toDouble());
  }

  void _focusAt(int index) {
    final tabs = widget.tabs;
    _nodes[tabs[index % tabs.length]]?.requestFocus();
  }

  bool _metrics(ScrollMetricsNotification event) {
    if (event.depth != 0) return false;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted || !_scroll.hasClients) return;
      final p = _scroll.position;
      // Ignore the space occupied by the arrows when deciding to remove them.
      final overflow = p.maxScrollExtent > (_overflow ? _arrow * 2 : 0) + .5;
      if (_overflow != overflow) setState(() => _overflow = overflow);
      _edges();
      final target =
          _nodes.values.where((n) => n.hasFocus).firstOrNull ??
          _nodes[widget.active];
      final ctx = target?.context;
      if (ctx != null && ctx.mounted) _revealTab(ctx);
    });
    return false;
  }

  Widget _step(bool left) {
    final enabled = left ? _left : _right;
    return IconButton(
      tooltip: left ? 'Прокрутить вкладки влево' : 'Прокрутить вкладки вправо',
      onPressed: enabled
          ? () => _move(_scroll.position.viewportDimension * (left ? -.8 : .8))
          : null,
      style: IconButton.styleFrom(
        minimumSize: const Size(_arrow, 30),
        fixedSize: const Size(_arrow, 30),
        padding: EdgeInsets.zero,
        tapTargetSize: MaterialTapTargetSize.shrinkWrap,
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(4)),
      ),
      icon: VectorIcon(
        left ? Icons.chevron_left : Icons.chevron_right,
        size: 15,
        color: context.appearance
            .chrome(VectorColor.text2)
            .withValues(alpha: enabled ? 1 : .3),
      ),
    );
  }

  @override
  Widget build(BuildContext context) => Row(
    mainAxisSize: MainAxisSize.min,
    children: [
      if (_overflow) _step(true),
      Flexible(
        key: const ValueKey('tab-viewport'),
        child: NotificationListener<ScrollMetricsNotification>(
          onNotification: _metrics,
          child: Listener(
            onPointerSignal: (event) {
              if (event is PointerScrollEvent && event.scrollDelta.dy != 0) {
                _move(event.scrollDelta.dy);
              }
            },
            child: ScrollConfiguration(
              behavior: ScrollConfiguration.of(context)
                  .copyWith(scrollbars: false),
              child: SingleChildScrollView(
                scrollDirection: Axis.horizontal,
                controller: _scroll,
                child: Row(
                  children: [
                    for (final (index, tab) in widget.tabs.indexed)
                      widget.item(
                        tab,
                        index,
                        _nodes.putIfAbsent(tab, FocusNode.new),
                        _focusAt,
                      ),
                  ],
                ),
              ),
            ),
          ),
        ),
      ),
      if (_overflow) _step(false),
    ],
  );
}

void _revealTab(BuildContext context) {
  final box = context.findRenderObject() as RenderBox;
  final viewport =
      Scrollable.of(context).context.findRenderObject() as RenderBox;
  final x = box.localToGlobal(Offset.zero, ancestor: viewport).dx;
  if (x < 0 || x + box.size.width > viewport.size.width) {
    Scrollable.ensureVisible(context, alignment: x < 0 ? 0 : 1);
  }
}
