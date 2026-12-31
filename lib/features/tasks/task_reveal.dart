import 'package:vector/shared/vector_icon.dart';
import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';

import '../../data/vector_document.dart';
import '../../domain/task_list_target.dart';
import '../../shared/vector_palette.dart';
import '../../shared/vector_dialog.dart';

/// The tab owns the visit, the source list owns its filters and its scroll
/// position. Neither has to serialize or roll back a temporary filter.
class TaskReveal {
  const TaskReveal(this.target, this.dismiss, {this.calendar});
  final TaskListTarget target;
  final VoidCallback dismiss;
  final VoidCallback? calendar;
}

typedef RevealSection = ({
  String title,
  String back,
  List<JsonObject> rows,
  Widget Function(JsonObject task, bool target) buildRow,
  VoidCallback open,
});

class TaskRevealSlot extends StatelessWidget {
  const TaskRevealSlot({
    super.key,
    required this.visit,
    required this.section,
    this.filter,
    required this.child,
  });
  final TaskReveal? visit;
  final RevealSection? section;
  final Widget? filter;
  final Widget child;

  @override
  Widget build(BuildContext context) {
    final active = visit;
    final group = section;
    final index = active == null || group == null
        ? -1
        : group.rows.indexWhere((r) => identical(r, active.target.task));
    return Stack(
      fit: StackFit.expand,
      children: [
        // Retain the actual viewport, including variable-height rows, composer
        // draft and scroll offset. The hidden viewport must not receive keys.
        Offstage(
          offstage: index >= 0,
          child: ExcludeFocus(excluding: index >= 0, child: child),
        ),
        if (active != null && group != null && index >= 0)
          _LocatedRows(
            key: ObjectKey(active),
            visit: active,
            group: group,
            filter: filter,
            index: index,
          ),
      ],
    );
  }
}

class _LocatedRows extends StatefulWidget {
  const _LocatedRows({
    super.key,
    required this.visit,
    required this.group,
    required this.index,
    this.filter,
  });
  final TaskReveal visit;
  final RevealSection group;
  final Widget? filter;
  final int index;
  @override
  State<_LocatedRows> createState() => _LocatedRowsState();
}

class _LocatedRowsState extends State<_LocatedRows> {
  final scroll = ScrollController(keepScrollOffset: false);
  final focus = FocusNode(debugLabel: 'Located task');

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted &&
          TickerMode.valuesOf(context).enabled &&
          ModalRoute.of(context)?.isCurrent == true) {
        focus.requestFocus();
      }
    });
  }

  @override
  void dispose() {
    focus.dispose();
    scroll.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final c = context.appearance.color;
    final group = widget.group, visit = widget.visit;
    final at = widget.index, rows = group.rows;
    const center = ValueKey('reveal-center');
    return CallbackShortcuts(
      bindings: {
        const SingleActivator(LogicalKeyboardKey.escape): visit.dismiss,
      },
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Container(
            padding: const EdgeInsets.only(left: 8, right: 3),
            decoration: BoxDecoration(
              color: c(VectorColor.bg2),
              borderRadius: BorderRadius.circular(7),
            ),
            child: Row(
              children: [
                VectorIcon(
                  Icons.my_location_outlined,
                  size: 16,
                  color: c(VectorColor.accent),
                ),
                const SizedBox(width: 7),
                Expanded(
                  child: Tooltip(
                    message: group.title,
                    child: Text(
                      group.title,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: TextStyle(
                        fontSize: 13,
                        fontWeight: FontWeight.w600,
                        color: c(VectorColor.text1),
                      ),
                    ),
                  ),
                ),
                ?widget.filter,
                if (visit.calendar != null)
                  IconButton(
                    key: const ValueKey('reveal-calendar'),
                    onPressed: visit.calendar,
                    tooltip: 'В исходный календарь',
                    icon: const VectorIcon(
                      Icons.calendar_today_outlined,
                      size: 16,
                    ),
                  ),
                Tooltip(
                  message: 'Вернуться к прежнему списку (Esc)',
                  child: TextButton.icon(
                    key: const ValueKey('reveal-return'),
                    style: vectorActionStyle(appearance: context.appearance),
                    icon: const VectorIcon(Icons.undo, size: 16),
                    label: Text(group.back),
                    onPressed: visit.dismiss,
                  ),
                ),
              ],
            ),
          ),
          const SizedBox(height: 4),
          // Start layout at the exact item. Slivers on either side are lazy,
          // so no pixel estimates or eager scans of thousands of row widgets.
          Expanded(
            child: LayoutBuilder(
              builder: (_, box) => CustomScrollView(
                key: const ValueKey('reveal-scroll'),
                controller: scroll,
                center: center,
                anchor: at == 0
                    ? 0
                    : (at * 40 / (box.maxHeight + 1)).clamp(
                        0.0,
                        box.maxHeight < 170
                            ? .08
                            : at + 3 >= rows.length
                            ? .55
                            : .28,
                      ),
                slivers: [
                  if (at > 0)
                    SliverList.builder(
                      itemCount: at,
                      itemBuilder: (_, i) =>
                          group.buildRow(rows[at - 1 - i], false),
                    ),
                  SliverToBoxAdapter(
                    key: center,
                    child: Focus(
                      focusNode: focus,
                      onKeyEvent: (node, event) {
                        if (!node.hasPrimaryFocus ||
                            event is! KeyDownEvent ||
                            event.logicalKey != LogicalKeyboardKey.enter &&
                                event.logicalKey !=
                                    LogicalKeyboardKey.numpadEnter) {
                          return KeyEventResult.ignored;
                        }
                        group.open();
                        return KeyEventResult.handled;
                      },
                      child: Semantics(
                        key: const ValueKey('reveal-current'),
                        selected: true,
                        container: true,
                        child: group.buildRow(rows[at], true),
                      ),
                    ),
                  ),
                  if (at + 1 < rows.length)
                    SliverList.builder(
                      itemCount: rows.length - at - 1,
                      itemBuilder: (_, i) =>
                          group.buildRow(rows[at + 1 + i], false),
                    ),
                ],
              ),
            ),
          ),
        ],
      ),
    );
  }
}
