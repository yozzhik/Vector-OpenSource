import 'package:flutter/gestures.dart' show DragStartBehavior;
import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';

import '../../data/workspace_store.dart';
import '../../shared/vector_palette.dart';

const defaultTitleRatio = 1.0;
const minimumTitleRatio = .25;
const _step = .025;
const _label = 'Ширина названий задач';

double taskTitleRatio(WorkspaceStore store) {
  final session = store.localTabs[store.document.data['activeWs'].toString()];
  final value = session is Map ? session['taskColumnRatio'] : null;
  return value is num && value.isFinite
      ? value.clamp(minimumTitleRatio, 1.0).toDouble()
      : defaultTitleRatio;
}

String _percent(double value) => '${(value * 100).round()}%';

/// One keyboard stop for the entire list. Only visible rows listen to drag
/// feedback. Never sort the list or write the session on pointer moves.
class TaskColumnList extends StatefulWidget {
  const TaskColumnList({
    super.key,
    required this.store,
    required this.enabled,
    required this.child,
  });
  final WorkspaceStore store;
  final bool enabled;
  final Widget child;

  @override
  State<TaskColumnList> createState() => _TaskColumnListState();
}

class _TaskColumnListState extends State<TaskColumnList> {
  final focus = FocusNode(debugLabel: _label);
  final feedback = ValueNotifier(0);
  Object? hover;
  double? preview;
  double? origin;
  int revision = 0;
  double get ratio => preview ?? taskTitleRatio(widget.store);
  bool get lit => hover != null || origin != null || focus.hasPrimaryFocus;

  @override
  void initState() {
    super.initState();
    focus.addListener(_refresh);
  }

  void _refresh() => feedback.value++;

  @override
  void didUpdateWidget(TaskColumnList oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (!widget.enabled) {
      hover = origin = preview = null;
      revision++;
    }
  }

  @override
  void dispose() {
    focus.removeListener(_refresh);
    focus.dispose();
    feedback.dispose();
    super.dispose();
  }

  void start(double x, double usable) {
    revision++;
    origin = x - (ratio * usable).clamp(112.0, usable);
    _refresh();
  }

  void drag(double x, double usable) {
    if (origin == null) return;
    preview = ((x - origin!) / usable).clamp(minimumTitleRatio, 1.0);
    _refresh();
  }

  void cancel() {
    if (origin == null) return;
    origin = preview = null;
    _refresh();
  }

  Future<void> save(double next) async {
    origin = null;
    final id = ++revision;
    preview = next.clamp(minimumTitleRatio, 1.0);
    _refresh();
    try {
      await widget.store.saveTaskColumnRatio(preview!);
    } catch (_) {
      if (mounted && revision == id) {
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(
            content: Text('Не удалось сохранить ширину. Повторите изменение.'),
          ),
        );
      }
    } finally {
      if (mounted && revision == id) {
        preview = null;
        _refresh();
      }
    }
  }

  KeyEventResult key(FocusNode node, KeyEvent event) {
    if (event is KeyUpEvent) return KeyEventResult.ignored;
    if (event.logicalKey == LogicalKeyboardKey.escape && origin != null) {
      cancel();
      return KeyEventResult.handled;
    }
    if (!node.hasPrimaryFocus) return KeyEventResult.ignored;
    final step = HardwareKeyboard.instance.isShiftPressed ? .1 : _step;
    final next = switch (event.logicalKey) {
      LogicalKeyboardKey.arrowLeft => ratio - step,
      LogicalKeyboardKey.arrowRight => ratio + step,
      LogicalKeyboardKey.home => minimumTitleRatio,
      LogicalKeyboardKey.end => 1.0,
      LogicalKeyboardKey.enter ||
      LogicalKeyboardKey.numpadEnter => defaultTitleRatio,
      _ => null,
    };
    if (next == null) return KeyEventResult.ignored;
    save(next);
    return KeyEventResult.handled;
  }

  @override
  Widget build(BuildContext context) => Focus(
    focusNode: focus,
    canRequestFocus: widget.enabled,
    onKeyEvent: key,
    child: ListenableBuilder(
      listenable: feedback,
      child: widget.child,
      builder: (_, child) => Semantics(
        container: widget.enabled,
        label: widget.enabled ? _label : null,
        value: widget.enabled ? _percent(ratio) : null,
        increasedValue: widget.enabled
            ? _percent((ratio + _step).clamp(minimumTitleRatio, 1.0))
            : null,
        decreasedValue: widget.enabled
            ? _percent((ratio - _step).clamp(minimumTitleRatio, 1.0))
            : null,
        hint: widget.enabled ? 'Стрелки меняют ширину, Enter сбрасывает' : null,
        onIncrease: widget.enabled ? () => save(ratio + _step) : null,
        onDecrease: widget.enabled ? () => save(ratio - _step) : null,
        child: child,
      ),
    ),
  );
}

class TaskTitleTrack extends StatelessWidget {
  const TaskTitleTrack({
    super.key,
    required this.id,
    required this.title,
    required this.tools,
    required this.toolsWidth,
  });
  final String id;
  final Widget title, tools;
  final double toolsWidth;

  @override
  Widget build(BuildContext context) {
    final state = context.findAncestorStateOfType<_TaskColumnListState>()!;
    if (!state.widget.enabled) {
      return Row(
        children: [
          Expanded(child: title),
          tools,
        ],
      );
    }
    return LayoutBuilder(
      builder: (_, box) {
        final usable = box.maxWidth - toolsWidth - 12;
        if (usable < 112) {
          return Row(
            children: [
              Expanded(child: title),
              tools,
            ],
          );
        }
        return ListenableBuilder(
          listenable: state.feedback,
          builder: (_, _) => Row(
            children: [
              SizedBox(
                width: (state.ratio * usable).clamp(112.0, usable),
                child: title,
              ),
              MouseRegion(
                key: ValueKey('task-divider-$id'),
                cursor: SystemMouseCursors.resizeColumn,
                onEnter: (_) {
                  state.hover = id;
                  state._refresh();
                },
                onExit: (_) {
                  if (state.hover == id) {
                    state.hover = null;
                    state._refresh();
                  }
                },
                child: Tooltip(
                  message:
                      '$_label · ${_percent(state.ratio)}\nПотяните границу · Двойной щелчок для сброса',
                  triggerMode: TooltipTriggerMode.manual,
                  child: GestureDetector(
                    behavior: HitTestBehavior.opaque,
                    dragStartBehavior: DragStartBehavior.down,
                    onTap: state.focus.requestFocus,
                    onDoubleTap: () => state.save(defaultTitleRatio),
                    onLongPress: state.focus.requestFocus,
                    onHorizontalDragStart: (e) =>
                        state.start(e.globalPosition.dx, usable),
                    onHorizontalDragUpdate: (e) =>
                        state.drag(e.globalPosition.dx, usable),
                    onHorizontalDragCancel: state.cancel,
                    onHorizontalDragEnd: (_) {
                      if (state.origin != null) state.save(state.ratio);
                    },
                    child: SizedBox(
                      width: 12,
                      height: 34,
                      child: Center(
                        child: Container(
                          width: state.hover == id ? 2 : 1,
                          height: state.lit ? 32 : 16,
                          color: context.appearance.color(
                            state.lit
                                ? VectorColor.accent
                                : VectorColor.stroke1,
                          ),
                        ),
                      ),
                    ),
                  ),
                ),
              ),
              Expanded(
                child: Align(alignment: Alignment.centerLeft, child: tools),
              ),
            ],
          ),
        );
      },
    );
  }
}

class TaskColumnSettings extends StatefulWidget {
  const TaskColumnSettings({
    super.key,
    required this.store,
    required this.onSave,
  });
  final WorkspaceStore store;
  final Future<void> Function(double) onSave;
  @override
  State<TaskColumnSettings> createState() => _TaskColumnSettingsState();
}

class _TaskColumnSettingsState extends State<TaskColumnSettings> {
  double? preview;
  Future<void> save(double value) async {
    await widget.onSave(value);
    if (mounted) setState(() => preview = null);
  }

  @override
  Widget build(BuildContext context) {
    final c = context.appearance.color;
    final value = preview ?? taskTitleRatio(widget.store);
    final flex = (value * 1000).round();
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Row(
          children: [
            const Expanded(
              child: Text(
                'Названия задач в проектах',
                style: TextStyle(fontSize: 15, fontWeight: FontWeight.w600),
              ),
            ),
            Text(
              _percent(value),
              style: TextStyle(color: c(VectorColor.accent)),
            ),
            IconButton(
              tooltip: 'Сбросить только ширину',
              onPressed: value == defaultTitleRatio
                  ? null
                  : () => save(defaultTitleRatio),
              icon: const Icon(Icons.restart_alt, size: 18),
            ),
          ],
        ),
        Row(
          children: [
            Expanded(
              flex: flex,
              child: const Text(
                'Подготовить макеты для согласования',
                overflow: TextOverflow.ellipsis,
                maxLines: 1,
                style: TextStyle(fontSize: 13),
              ),
            ),
            Container(
              width: 2,
              height: 18,
              margin: const EdgeInsets.symmetric(horizontal: 8),
              color: c(VectorColor.accent),
            ),
            Text(
              '31 дек',
              style: TextStyle(color: c(VectorColor.text2), fontSize: 12),
            ),
            if (flex < 1000) Spacer(flex: 1000 - flex),
          ],
        ),
        Semantics(
          label: _label,
          child: Slider(
            min: minimumTitleRatio,
            max: 1,
            value: value,
            activeColor: c(VectorColor.accent),
            inactiveColor: c(VectorColor.stroke1),
            semanticFormatterCallback: _percent,
            onChanged: (v) => setState(() => preview = v),
            onChangeEnd: save,
          ),
        ),
        Text(
          'В широком списке тяните границу названия. Двойной щелчок вернёт 72%. В узком окне ширина автоматическая.',
          style: TextStyle(color: c(VectorColor.text2), fontSize: 12),
        ),
      ],
    );
  }
}
