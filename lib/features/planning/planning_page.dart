import 'dart:async';
import 'dart:math' as math;
import 'dart:ui' as ui;

import 'package:flutter/gestures.dart';
import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';
import 'package:vector/shared/workspace_ui.dart';
import 'package:vector/shared/vector_dialog.dart';

import '../../core/save_change.dart';
import '../../data/vector_document.dart';
import '../../data/workspace_store.dart';
import '../../domain/planning_timeline.dart';
import '../../domain/planning_tree.dart';
import '../../domain/stage_dependencies.dart';
import '../../shared/vector_icon.dart';
import '../../shared/vector_palette.dart';

part 'planning_canvas.dart';
part 'planning_inspector.dart';
part 'planning_review_panel.dart';
part 'planning_link_dialog.dart';
part 'planning_toolbar.dart';

/// Only the node ID is persisted in tab history. Camera state is local to
/// the live tab and never modifies a workspace or triggers a document write.
typedef PlanningView = ({
  String nodeId,
  bool reviewing,
  bool timeline,
  String unit,
  int zoom,
  Offset scroll,
});
typedef PlanningDestination = ({
  String? projectId,
  String? stageId,
  JsonObject? task,
});

enum _LinkKind { project, stage, task }

class PlanningPage extends StatefulWidget {
  const PlanningPage({
    super.key,
    required this.store,
    this.initialNodeId,
    this.initialView,
    this.openLinked,
    this.registerFlush,
  });
  final WorkspaceStore store;
  final String? initialNodeId;
  final PlanningView? initialView;
  final void Function(PlanningView view, PlanningDestination target)?
  openLinked;
  final void Function(Object, Future<void> Function()?)? registerFlush;

  @override
  State<PlanningPage> createState() => _PlanningPageState();
}

class _PlanningPageState extends State<PlanningPage> {
  Color _color(VectorColor role) => context.appearance.color(role);
  late final _data = widget.store.document.data;
  late final _space = _data['activeWs'] as String;
  final _canvas = GlobalKey<_PlanCanvasState>();
  final _keyboard = FocusNode(debugLabel: 'Planning canvas');
  final _titleFocus = FocusNode();
  final _resultFocus = FocusNode();
  final _actualFocus = FocusNode();
  final _purposeFocus = FocusNode();
  final _actual = TextEditingController();
  final _purpose = TextEditingController();
  final _title = TextEditingController();
  final _result = TextEditingController();
  String? _selected;
  String? _reviewId, _fromReview;
  final _reviewFocus = FocusNode();
  String _unit = 'week';
  bool _timeline = false;
  int _zoom = 100;
  bool _fit = false;
  bool _panelHidden = false;
  Offset _beforeFit = Offset.zero;
  int _revision = 0;
  Timer? _timer;
  Future<Object?>? _pending;
  bool _leaving = false;
  bool _opening = false;
  bool _retryDraft = false;
  Offset _initialScroll = Offset.zero;
  int _indexedRevision = -1;
  late Map<String, JsonObject> _index;
  Map<String, JsonObject> get _nodes {
    if (_indexedRevision != _revision) {
      _index = {
        for (final n in planningNodes(_data))
          if (n['id'] is String) n['id'] as String: n,
      };
      _indexedRevision = _revision;
    }
    return _index;
  }

  bool get _active =>
      identical(widget.store.document.data, _data) &&
      _data['activeWs'] == _space;
  JsonObject? get _node => _nodes[_selected];

  @override
  void initState() {
    super.initState();
    widget.registerFlush?.call(this, _flush);
    _selected = widget.initialNodeId;
    if (_node == null) {
      _selected = null;
    } else {
      _readFields();
      final view = widget.initialView;
      if (view != null && view.nodeId == _selected) {
        if (view.reviewing) _reviewId = _selected;
        _zoom = view.zoom;
        _timeline = view.timeline;
        _unit = view.unit;
        _initialScroll = view.scroll;
      } else {
        _reveal();
      }
    }
    for (final focus in [
      _titleFocus,
      _resultFocus,
      _actualFocus,
      _purposeFocus,
    ]) {
      focus.addListener(() {
        if (!focus.hasFocus) _commitDraft();
      });
    }
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    // A second tab may have edited the same map while this one was hidden.
    final visible = TickerMode.valuesOf(context).enabled;
    if (visible && !_wasVisible && _active) {
      _revision++;
      if (_node == null) _selected = null;
      if (_timer == null && !_retryDraft) _readFields();
    }
    _wasVisible = visible;
  }

  bool _wasVisible = true;

  @override
  void dispose() {
    _leaving = true;
    _commitDraft();
    widget.registerFlush?.call(this, null);
    _keyboard.dispose();
    _reviewFocus.dispose();
    _titleFocus.dispose();
    _resultFocus.dispose();
    _purposeFocus.dispose();
    _actualFocus.dispose();
    _purpose.dispose();
    _actual.dispose();
    _title.dispose();
    _result.dispose();
    super.dispose();
  }

  void _draft(String value) {
    _timer?.cancel();
    _timer = Timer(const Duration(milliseconds: 350), _commitDraft);
  }

  void _readFields() {
    _retryDraft = false;
    final node = _node;
    void read(TextEditingController field, String key) {
      final value = node?[key]?.toString() ?? '';
      if (field.text != value) field.text = value;
    }

    read(_title, 'title');
    read(_result, 'result');
    read(_purpose, 'purpose');
    read(_actual, 'actualResult');
  }

  // Commit synchronously into this workspace, then use its existing disk queue.
  // Never apply a pending edit to whichever node is selected after navigation.
  void _commitDraft() {
    if (_timer == null && !_retryDraft) return;
    _retryDraft = false;
    _timer?.cancel();
    _timer = null;
    if (!_active) return;
    final node = _node;
    if (node == null) return;
    final id = _selected!;
    final changes = <PlanningChange>[];
    final titleChanged = _title.text != (node['title'] ?? '');
    try {
      if (titleChanged) {
        changes.add(
          renamePlanningNode(
            _data,
            spaceId: _space,
            nodeId: id,
            title: _title.text,
          ),
        );
      }
      if (_result.text != (node['result'] ?? '')) {
        changes.add(
          setPlanningNodeResult(
            _data,
            spaceId: _space,
            nodeId: id,
            result: _result.text,
          ),
        );
      }
      if (_purpose.text != (node['purpose']?.toString() ?? '')) {
        changes.add(
          setPlanningNodePurpose(
            _data,
            spaceId: _space,
            nodeId: id,
            purpose: _purpose.text,
          ),
        );
      }
      if (_actual.text != (node['actualResult']?.toString() ?? '')) {
        changes.add(
          setPlanningNodeActualResult(
            _data,
            spaceId: _space,
            nodeId: id,
            actualResult: _actual.text,
          ),
        );
      }
    } on StateError catch (error) {
      _report(error);
      return;
    }
    if (changes.isEmpty) return;
    // Only the title is drawn on the canvas. The inspector already owns
    // the other text controllers.
    if (!_leaving && titleChanged) setState(() {});
    _save(() {
      for (final change in changes.reversed) {
        undoPlanningChange(_data, change);
      }
    }, draftId: id);
  }

  void _report(Object error) {
    if (mounted && !_leaving) {
      showSaveError(context, error, 'Не удалось сохранить план');
    }
  }

  void _save(VoidCallback rollback, {String? draftId}) {
    final pending = saveOrRollback(widget.store, rollback);
    _pending = pending;
    pending.then((error) {
      if (identical(_pending, pending)) _pending = null;
      if (error == null || !mounted || !_active || _leaving) return;
      setState(() {
        _revision++;
        if (_node == null) _selected = null;
        if (draftId != null && draftId == _selected) _retryDraft = true;
        if (_timer == null && !_retryDraft) _readFields();
      });
      _report(error);
    });
  }

  Future<void> _flush() async {
    _commitDraft();
    final error = await _pending;
    if (error != null) throw error;
  }

  Future<void> _openLink(_LinkKind kind, {ReviewTarget? step}) async {
    final open = widget.openLinked;
    final id = _selected;
    final original = _node;
    if (open == null ||
        _opening ||
        !_active ||
        id == null ||
        original == null) {
      return;
    }
    final field = kind == _LinkKind.project ? 'projectId' : 'taskId';
    final linked = original[field];
    _opening = true;
    try {
      await _flush();
    } catch (_) {
      // The write already reported its error. Keep the editor available for retry.
      return;
    } finally {
      _opening = false;
    }
    if (!mounted ||
        !_active ||
        !_wasVisible ||
        id != _selected ||
        _timer != null ||
        _pending != null ||
        _retryDraft) {
      return;
    }
    final node = _node;
    if (node == null ||
        node[field] != linked ||
        !planningNodes(_data).contains(node)) {
      return;
    }
    final view = (
      nodeId: id,
      reviewing: _reviewId == id,
      timeline: _timeline,
      unit: _unit,
      zoom: _zoom,
      scroll: _canvas.currentState?.scroll ?? Offset.zero,
    );
    // Re-resolve against the active workspace after the asynchronous save.
    if (step != null) {
      final live = PlanReview(_data, node);
      if (!live.steps.any((s) => s.target == step)) {
        setState(() {});
        return;
      }
      final taskId = step.taskId;
      final task = taskId == null
          ? null
          : (_data['tasks'] as List)
                .whereType<JsonObject>()
                .where((t) => t['id'] == taskId)
                .firstOrNull;
      open(view, (
        projectId: step.stage?.projectId ?? task?['projectId'] as String?,
        stageId: step.stage?.stageId,
        task: task,
      ));
      return;
    }
    if (kind == _LinkKind.project) {
      final project = planningProjectLink(_data, node)?.target;
      if (project != null) {
        open(view, (
          projectId: project['id'] as String,
          stageId: null,
          task: null,
        ));
      }
      return;
    }
    final task = planningTaskLink(_data, node)?.target;
    if (task == null) return;
    final target = planningTaskContext(_data, task);
    if (kind == _LinkKind.stage && target.stage == null) return;
    open(view, (
      projectId: target.project?['id'] as String?,
      stageId: target.stage?['id'] as String?,
      task: kind == _LinkKind.task ? task : null,
    ));
  }

  void _change(
    PlanningChange Function() operation, {
    bool layout = false,
    bool select = false,
    bool reveal = false,
  }) {
    if (!_active) return;
    _commitDraft();
    try {
      final change = operation();
      final old = _selected;
      setState(() {
        if (layout) _revision++;
        if (select) {
          _panelHidden = false;
          _reviewId = _fromReview = null;
          final parent = change.removedNode?['parent'];
          _selected = change.kind == PlanningChangeKind.delete
              ? (parent is String ? parent : null)
              : change.nodeId;
          if (_node == null) _selected = null;
          _readFields();
        }
      });
      final next = _selected;
      _save(() {
        final reverted = undoPlanningChange(_data, change);
        if (reverted && select && mounted && _selected == next) _selected = old;
      });
      if (reveal || select) {
        _reveal(
          edit:
              change.kind == PlanningChangeKind.create &&
              _node?['projectId'] == null,
        );
      }
    } on StateError catch (error) {
      _report(error);
    }
  }

  void _reveal({bool edit = false, bool today = false, bool animate = false}) {
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted) return;
      if (_selected != null) {
        _canvas.currentState?.reveal(_selected!, animate: animate);
        if (edit) _editTitle();
      } else if (today) {
        _canvas.currentState?.jumpToday();
      }
    });
  }

  void _showReview(bool value) {
    setState(() => _reviewId = value ? _selected : null);
    if (!value) _reviewFocus.requestFocus();
  }

  void _select(
    String? id, {
    bool reveal = true,
    bool animate = false,
    bool review = false,
    String? fromReview,
  }) {
    _commitDraft();
    _keyboard.requestFocus();
    if (_selected == id && !_panelHidden) return;
    setState(() {
      _panelHidden = false;
      _reviewId = review ? id : null;
      _fromReview = fromReview;
      _selected = id;
      _readFields();
    });
    if (reveal) _reveal(animate: animate);
  }

  void _toggleInspector() {
    _commitDraft();
    _keyboard.requestFocus();
    setState(() => _panelHidden = !_panelHidden);
    if (!_panelHidden) _reveal();
  }

  void _editTitle() {
    if (_panelHidden || _reviewId == _selected) {
      setState(() {
        _panelHidden = false;
        _reviewId = null;
      });
      _reveal(edit: true);
      return;
    }
    _titleFocus.requestFocus();
    _title.selection = TextSelection(
      baseOffset: 0,
      extentOffset: _title.text.length,
    );
  }

  void _add([String? parent]) {
    _fit = false;
    _change(
      () => createPlanningNode(_data, spaceId: _space, parentId: parent),
      layout: true,
      select: true,
    );
  }

  Future<String?> _pickLink({
    required bool project,
    String? current,
    Set<String> assigned = const {},
  }) => showDialog<String>(
    context: context,
    animationStyle: MediaQuery.disableAnimationsOf(context)
        ? AnimationStyle.noAnimation
        : null,
    builder: (_) => _LinkDialog(
      project: project,
      data: _data,
      current: current,
      assigned: assigned,
    ),
  );

  Future<void> _addProject(String goalId) async {
    final projectId = await _pickLink(
      project: true,
      assigned: {
        for (final n in _nodes.values)
          if (n['parent'] == goalId && isPlanningProjectBranch(n))
            n['projectId'] as String,
      },
    );
    if (!mounted ||
        !_active ||
        !_wasVisible ||
        _selected != goalId ||
        projectId == null ||
        projectId.isEmpty) {
      return;
    }
    final goal = _node;
    if (goal == null || goal['parent'] != null) return;
    // A project may contribute to several goals. Reuse its branch only here.
    final branch = _nodes.values
        .where(
          (n) =>
              n['parent'] == goalId &&
              n['projectId'] == projectId &&
              isPlanningProjectBranch(n),
        )
        .firstOrNull;
    if (branch != null) {
      _select(branch['id'] as String, animate: true);
      return;
    }
    _change(
      () => createPlanningNode(
        _data,
        spaceId: _space,
        parentId: goalId,
        projectId: projectId,
      ),
      layout: true,
      select: true,
    );
    final selected = _selected;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted &&
          _wasVisible &&
          selected != goalId &&
          selected == _selected) {
        _purposeFocus.requestFocus();
      }
    });
  }

  Future<void> _delete() async {
    final id = _selected;
    if (id == null) return;
    _commitDraft();
    final confirmed = await showVectorDialog<bool>(
      context: context,
      builder: (ctx) => VectorDialog(
        title: const Text('Удалить узел?'),
        content: const Text('Его ветви будут сохранены.'),
        destructive: true,
        confirmLabel: 'Удалить',
        onConfirm: () => Navigator.pop(ctx, true),
      ),
    );
    if (!mounted || confirmed != true || !_active || _selected != id) return;
    _change(
      () => deletePlanningNode(_data, spaceId: _space, nodeId: id),
      layout: true,
      select: true,
    );
    _keyboard.requestFocus();
  }

  void _arrange() {
    _commitDraft();
    final rollback = resetPlanningPositions(_data, spaceId: _space);
    setState(() => _revision++);
    _save(rollback);
    _canvas.currentState?.home();
    _reveal();
  }

  void _due(String id, String due) {
    _change(
      () => setPlanningNodeDue(_data, spaceId: _space, nodeId: id, due: due),
      layout: true,
      reveal: _timeline,
    );
  }

  void _drop(String id, Offset position, int? day) {
    _select(id, reveal: false);
    if (_timeline) {
      if (day != null) _due(id, planISO(day));
    } else {
      _change(
        () => movePlanningNode(
          _data,
          spaceId: _space,
          nodeId: id,
          x: position.dx,
          y: position.dy,
        ),
        layout: true,
        reveal: true,
      );
    }
  }

  KeyEventResult _key(FocusNode focus, KeyEvent event) {
    final keys = HardwareKeyboard.instance;
    if (event is! KeyDownEvent ||
        keys.isControlPressed ||
        keys.isMetaPressed ||
        keys.isAltPressed ||
        keys.isShiftPressed) {
      return KeyEventResult.ignored;
    }
    if (!_timeline && _nodes.isNotEmpty) {
      final key = event.logicalKey;
      if (key == LogicalKeyboardKey.keyF ||
          (_fit && key == LogicalKeyboardKey.escape)) {
        _toggleFit();
        return KeyEventResult.handled;
      }
      if (key == LogicalKeyboardKey.digit0 ||
          key == LogicalKeyboardKey.numpad0) {
        _resetView();
        return KeyEventResult.handled;
      }
      if (_fit) return KeyEventResult.ignored;
    }
    final forward = event.logicalKey == LogicalKeyboardKey.arrowDown;
    if ((forward || event.logicalKey == LogicalKeyboardKey.arrowUp) &&
        _nodes.isNotEmpty &&
        _canvas.currentState?.busy == false) {
      final ids = _nodes.keys.toList(growable: false);
      final current = _selected == null
          ? (forward ? -1 : 0)
          : ids.indexOf(_selected!);
      _select(ids[(current + (forward ? 1 : -1)) % ids.length]);
      return KeyEventResult.handled;
    }
    final id = _selected;
    if (id == null) return KeyEventResult.ignored;
    switch (event.logicalKey) {
      case LogicalKeyboardKey.keyI:
        _toggleInspector();
      case LogicalKeyboardKey.tab:
        _add(id);
      case LogicalKeyboardKey.enter:
      case LogicalKeyboardKey.numpadEnter:
        final parent = _node?['parent'];
        _add(parent is String ? parent : null);
      case LogicalKeyboardKey.f2:
        _editTitle();
      case LogicalKeyboardKey.delete:
        _delete();
      case LogicalKeyboardKey.escape:
        _select(null);
      default:
        return KeyEventResult.ignored;
    }
    return KeyEventResult.handled;
  }

  void _toggleFit() {
    final canvas = _canvas.currentState;
    if (canvas == null || canvas.busy) return;
    _commitDraft();
    _keyboard.requestFocus();
    if (!_fit) _beforeFit = canvas.scroll;
    setState(() => _fit = !_fit);
    if (!_fit) {
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted && !_timeline && !_fit) {
          _canvas.currentState?.jumpTo(_beforeFit);
        }
      });
    }
  }

  void _resetView([String? id]) {
    if (_canvas.currentState?.busy == true) return;
    _commitDraft();
    _keyboard.requestFocus();
    setState(() {
      _fit = false;
      _zoom = 100;
      if (id != null) _panelHidden = false;
      if (id != null && id != _selected) {
        _reviewId = _fromReview = null;
        _selected = id;
        _readFields();
      }
    });
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted || _timeline || _fit) return;
      _canvas.currentState?.centerOn(_selected);
    });
  }

  void _scale(int value, [Offset? pointer]) {
    if (_canvas.currentState?.busy == true) return;
    final next = value.clamp(40, 200);
    if (_zoom == next) return;
    _canvas.currentState?.anchorZoom(pointer);
    setState(() => _zoom = next);
  }

  void _setUnit(String value) {
    if (_unit != value) setState(() => _unit = value);
  }

  void _mode(bool timeline) {
    if (_timeline == timeline) return;
    _commitDraft();
    setState(() {
      _fit = false;
      _timeline = timeline;
    });
    _keyboard.requestFocus();
    _canvas.currentState?.home();
    _reveal(today: timeline);
  }

  @override
  Widget build(BuildContext context) {
    final node = _fit || _panelHidden ? null : _node;
    final nodes = _nodes;
    final path = planningPath(nodes, _selected);
    final narrow = MediaQuery.sizeOf(context).width < 1000;
    return Padding(
      padding: EdgeInsets.fromLTRB(
        narrow ? 8 : 16,
        narrow ? 6 : 12,
        narrow ? 8 : 16,
        0,
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          _toolbar(nodes.values),
          if (nodes.isNotEmpty)
            SizedBox(height: 40, child: _navigation(path))
          else
            const SizedBox(height: 8),

          Expanded(
            child: DecoratedBox(
              decoration: nodes.isEmpty
                  ? const BoxDecoration()
                  : context.workPanel(base: VectorColor.bg1),
              child: Padding(
                padding: const EdgeInsets.all(1),
                child: ClipRRect(
                  borderRadius: BorderRadius.circular(11),
                  child: LayoutBuilder(
                    builder: (context, box) {
                      final overlay = box.maxWidth < 500;
                      final width = overlay
                          ? math.min(270.0, box.maxWidth)
                          : (box.maxWidth * .24).clamp(238.0, 292.0);
                      return Stack(
                        children: [
                          Positioned.fill(
                            right: node != null && !overlay ? width : 0,
                            child: Focus(
                              autofocus: nodes.isNotEmpty,
                              focusNode: _keyboard,
                              onKeyEvent: _key,
                              child: nodes.isEmpty
                                  ? _empty()
                                  : _PlanCanvas(
                                      key: _canvas,
                                      nodes: nodes,
                                      initialScroll: _initialScroll,
                                      path: path,
                                      revision: _revision,
                                      selected: _selected,
                                      timeline: _timeline,
                                      fit: _fit,
                                      focusNode: _resetView,
                                      unit: _unit,
                                      zoom: _timeline ? 1 : _zoom / 100,
                                      select: _select,
                                      add: _add,
                                      drop: _drop,
                                      zoomBy: (delta, at) =>
                                          _scale(_zoom + delta, at),
                                    ),
                            ),
                          ),
                          if (node != null)
                            Positioned(
                              top: 0,
                              bottom: 0,
                              right: 0,
                              width: width,
                              child: _reviewId == _selected
                                  ? _review(node)
                                  : _inspector(node, path),
                            ),
                        ],
                      );
                    },
                  ),
                ),
              ),
            ),
          ),
          const SizedBox(height: 8),
        ],
      ),
    );
  }
}
