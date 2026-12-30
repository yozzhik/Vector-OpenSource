part of 'project_notes.dart';

/// Read-only projection of the editor controller, never a second draft.
/// The two panes can scroll independently. After a source scroll, align
/// the preview to the actual paragraph instead of the same pixel offset.
class _SplitPreview extends StatefulWidget {
  const _SplitPreview({
    super.key,
    required this.editor,
    required this.sourceScroll,
    required this.visibleLine,
    required this.project,
    required this.links,
    required this.onOpen,
    required this.onNewLink,
    required this.bindings,
  });
  final TextEditingController editor;
  final ScrollController sourceScroll;
  final int? Function() visibleLine;
  final JsonObject project;
  final NoteLinks links;
  final ValueChanged<LabTarget> onOpen;
  final ValueChanged<String>? onNewLink;
  final Map<String, String>? bindings;
  @override
  State<_SplitPreview> createState() => _SplitPreviewState();
}

class _SplitPreviewState extends State<_SplitPreview> {
  final _scroll = ScrollController(keepScrollOffset: false);
  Timer? _typing, _following;
  late String _text;
  late List<NoteBlock> _blocks;
  int _origin = 0;
  Widget? _view;

  @override
  void initState() {
    super.initState();
    _read();
    widget.editor.addListener(_input);
    widget.sourceScroll.addListener(_follow);
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted) _align();
    });
  }

  @override
  void didUpdateWidget(_SplitPreview old) {
    super.didUpdateWidget(old);
    // Both controllers belong to ProjectNotesState for this pane's lifetime.
    if (widget.links != old.links || widget.project != old.project) {
      _view = null;
    }
  }

  void _read() {
    _text = widget.editor.text;
    _blocks = parseNote(_text, bindings: widget.bindings).toList();
    // A replacement can collapse a reversed tail into one wrapped line.
    if (_blocks.length < 2) _origin = 0;
    _view = null;
  }

  void _input() {
    if (_text == widget.editor.text) return;
    _typing?.cancel();
    _typing = Timer(const Duration(milliseconds: 180), () {
      if (_text != widget.editor.text) {
        setState(_read);
        _align();
      }
    });
  }

  void _follow() {
    _following?.cancel();
    _following = Timer(const Duration(milliseconds: 70), _align);
  }

  void _align() {
    if (!widget.sourceScroll.hasClients || _text != widget.editor.text) return;
    if (_blocks.length < 2) {
      // A pasted JSON line can span hundreds of wrapped lines in both panes.
      // There is no paragraph boundary to anchor to inside that one block.
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (!mounted ||
            !_scroll.hasClients ||
            !widget.sourceScroll.hasClients) {
          return;
        }
        final source = widget.sourceScroll.position;
        if (source.maxScrollExtent <= 0) return;
        final fraction = (source.pixels / source.maxScrollExtent).clamp(0, 1);
        _scroll.jumpTo(_scroll.position.maxScrollExtent * fraction);
      });
      WidgetsBinding.instance.scheduleFrame();
      return;
    }
    final line = widget.visibleLine();
    final index = line == null ? -1 : _blocks.indexWhere((b) => b.line >= line);
    final origin = index < 0 ? _blocks.length : index;
    if (_origin == origin) return;
    setState(() {
      _origin = origin;
      _view = null;
    });
  }

  @override
  void dispose() {
    _typing?.cancel();
    _following?.cancel();
    widget.editor.removeListener(_input);
    widget.sourceScroll.removeListener(_follow);
    _scroll.dispose();
    super.dispose();
  }

  // A large jump must not lay out the prefix of a variable-height list.
  // Build outwards from the first source line, or upwards from the end.
  Widget _viewport() {
    final blocks = _blocks;
    final start = math.min(_origin, blocks.length);
    Widget row(int i) => LabBlockView(
      block: blocks[i],
      index: i,
      project: widget.project,
      links: widget.links,
      onOpen: widget.onOpen,
      onNewLink: widget.onNewLink,
    );
    final above = SliverList.builder(
      itemCount: start,
      itemBuilder: (_, i) => row(start - i - 1),
    );
    final end = start == blocks.length && start > 0;
    const center = ValueKey('split-anchor');
    return CustomScrollView(
      key: ValueKey(start),
      controller: _scroll,
      reverse: end,
      center: end ? null : center,
      slivers: [
        if (start > 0) above,
        if (!end)
          SliverList.builder(
            key: center,
            itemCount: blocks.length - start,
            itemBuilder: (_, i) => row(start + i),
          ),
      ],
    );
  }

  @override
  Widget build(BuildContext context) =>
      RepaintBoundary(child: _view ??= _viewport());
}
