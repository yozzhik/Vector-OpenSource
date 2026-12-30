import 'package:flutter/gestures.dart' show kMiddleMouseButton;
import 'package:material_ui/material_ui.dart';

import '../../shared/vector_icon.dart';
import '../../shared/vector_palette.dart';
import '../../data/vector_document.dart';

/// Visible project rows in sidebar order. The sliver only builds visible rows.
class ProjectTree extends StatefulWidget {
  const ProjectTree({
    super.key,
    required this.projects,
    required this.counts,
    required this.overdue,
    required this.selected,
    required this.open,
    this.openBackground,
    required this.onMove,
    required this.onMenu,
  });
  final List<JsonObject> projects;
  final Map<String, int> counts;
  final Set<String> overdue;
  final String? selected;
  final ValueChanged<String> open;
  final ValueChanged<String>? openBackground;
  final void Function(String source, String target, bool before) onMove;
  final void Function(JsonObject project, Offset position) onMenu;
  @override
  State<ProjectTree> createState() => _ProjectTreeState();
}

class _ProjectTreeState extends State<ProjectTree> {
  final folded = <String>{};
  @override
  Widget build(BuildContext context) {
    final children = <String?, List<JsonObject>>{};
    final visibleIds = {
      for (final p in widget.projects)
        if (p['archived'] != true && p['hidden'] != true) p['id'],
    };
    for (final p in widget.projects) {
      if (p['archived'] == true || p['hidden'] == true || p['id'] is! String) {
        continue;
      }
      (children[visibleIds.contains(p['parentId']) ? p['parentId'] : null] ??=
              [])
          .add(p);
    }
    final rows = <({JsonObject p, int depth})>[];
    final seen = <String>{};
    final stack = [
      for (final p in (children[null] ?? []).reversed) (p: p, depth: 0),
    ];
    while (stack.isNotEmpty) {
      final row = stack.removeLast(), id = row.p['id'] as String;
      if (!seen.add(id)) continue;
      rows.add(row);
      if (!folded.contains(id)) {
        for (final child in (children[id] ?? <JsonObject>[]).reversed) {
          stack.add((p: child, depth: row.depth + 1));
        }
      }
    }
    final color = context.appearance.chrome;
    return SliverList.builder(
      itemCount: rows.length,
      itemBuilder: (context, index) {
        final row = rows[index], id = row.p['id'] as String;
        final title = row.p['title']?.toString() ?? '';
        final tile = Padding(
          padding: EdgeInsets.only(
            left: 10 + row.depth.clamp(0, 5) * 16.0,
            right: 10,
          ),
          child: Row(
            children: [
              Expanded(
                child: Material(
                  color: id == widget.selected
                      ? color(VectorColor.accentSoft)
                      : Colors.transparent,
                  borderRadius: BorderRadius.circular(8),
                  child: InkWell(
                    onTap: () => widget.open(id),
                    child: SizedBox(
                      height: 30,
                      child: Row(
                        children: [
                          const SizedBox(width: 7),
                          if (children.containsKey(id))
                            SizedBox(
                              width: 20,
                              height: 26,
                              child: IconButton(
                                tooltip: folded.contains(id)
                                    ? 'Развернуть подпроекты'
                                    : 'Свернуть подпроекты',
                                icon: VectorIcon(
                                  folded.contains(id)
                                      ? Icons.chevron_right
                                      : Icons.expand_more,
                                  size: 13,
                                ),
                                constraints: const BoxConstraints.tightFor(
                                  width: 20,
                                  height: 26,
                                ),
                                padding: EdgeInsets.zero,
                                onPressed: () => setState(() {
                                  if (!folded.remove(id)) folded.add(id);
                                }),
                              ),
                            )
                          else
                            const SizedBox(width: 20),
                          const SizedBox(width: 5),
                          VectorIcon(
                            Icons.circle,
                            size: 9,
                            color: Color(
                              int.tryParse(
                                    'ff${row.p['color']?.toString().replaceFirst('#', '')}',
                                    radix: 16,
                                  ) ??
                                  0xfff2a66c,
                            ),
                          ),
                          const SizedBox(width: 8),
                          Expanded(
                            child: Text(
                              title,
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                              style: TextStyle(
                                fontSize: 13.5,
                                color: color(
                                  id == widget.selected
                                      ? VectorColor.text1
                                      : VectorColor.text2,
                                ),
                                fontWeight: id == widget.selected
                                    ? FontWeight.w600
                                    : FontWeight.normal,
                              ),
                            ),
                          ),
                          if ((widget.counts[id] ?? 0) > 0)
                            Container(
                              margin: const EdgeInsets.only(right: 6),
                              constraints: const BoxConstraints(minWidth: 18),
                              height: 18,
                              alignment: Alignment.center,
                              child: Text(
                                '${widget.counts[id]}',
                                style: TextStyle(
                                  fontSize: 11,
                                  color: color(
                                    widget.overdue.contains(id)
                                        ? VectorColor.danger
                                        : VectorColor.text3,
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
        );
        return Builder(
          builder: (rowContext) => GestureDetector(
            onSecondaryTapDown: (e) => widget.onMenu(row.p, e.globalPosition),
            child: DragTarget<String>(
              onWillAcceptWithDetails: (d) =>
                  d.data != id &&
                  widget.projects.any(
                    (p) =>
                        p['id'] == d.data && p['parentId'] == row.p['parentId'],
                  ),
              onAcceptWithDetails: (d) {
                final box = rowContext.findRenderObject() as RenderBox;
                widget.onMove(
                  d.data,
                  id,
                  box.globalToLocal(d.offset).dy < box.size.height / 2,
                );
              },
              builder: (_, c, r) => DecoratedBox(
                decoration: BoxDecoration(
                  border: c.isEmpty
                      ? null
                      : Border(
                          top: BorderSide(color: color(VectorColor.accent)),
                        ),
                ),
                child: Draggable<String>(
                  data: id,
                  dragAnchorStrategy: pointerDragAnchorStrategy,
                  feedback: Material(
                    child: Padding(
                      padding: const EdgeInsets.all(6),
                      child: Text(title),
                    ),
                  ),
                  child: Listener(
                    onPointerDown: (e) {
                      if (e.buttons == kMiddleMouseButton) {
                        widget.openBackground?.call(id);
                      }
                    },
                    child: tile,
                  ),
                ),
              ),
            ),
          ),
        );
      },
    );
  }
}
