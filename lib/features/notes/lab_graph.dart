import 'dart:math' as math;

import 'package:material_ui/material_ui.dart';
import 'package:vector/shared/workspace_ui.dart';

import '../../shared/vector_palette.dart';
import '../../data/vector_document.dart';
import '../../domain/note_links.dart';

import '../../shared/vector_icon.dart';

class LabGraph extends StatefulWidget {
  const LabGraph({
    super.key,
    required this.project,
    required this.links,
    required this.open,
  });
  final JsonObject project;
  final NoteLinks links;
  final ValueChanged<LabTarget> open;

  @override
  State<LabGraph> createState() => _LabGraphState();
}

class _LabGraphState extends State<LabGraph> {
  bool? asList;
  @override
  Widget build(BuildContext context) {
    final links = widget.links, project = widget.project;
    final color = context.appearance.color;
    final data = links.graph(project);
    if (data.nodes.isEmpty) {
      return const WorkspaceEmpty(
        Icons.description_outlined,
        'Нет документов',
        hint: 'Создайте документ и добавьте ссылки [[Название]].',
      );
    }
    final adjacent = <String, List<String>>{};
    final titles = {for (final n in data.nodes) n.key: n.title};
    for (final (start, end) in data.edges) {
      (adjacent[start] ??= []).add(titles[end]!);
      (adjacent[end] ??= []).add(titles[start]!);
    }
    Widget node(LabTarget item, bool list) {
      final names = adjacent[item.key] ?? const <String>[];
      final details = names.isEmpty ? 'Нет связей' : names.join(' · ');
      final icon = switch (item.type) {
        LabTargetType.note => Icons.description_outlined,
        LabTargetType.task => Icons.check_circle_outline,
        LabTargetType.stage => Icons.layers_outlined,
        LabTargetType.file => Icons.attach_file,
        LabTargetType.project => Icons.folder_outlined,
      };
      return Tooltip(
        message: '${item.title}\n$details',
        child: OutlinedButton(
          key: ValueKey('graph-${item.key}'),
          onPressed: () => widget.open(item),
          style: OutlinedButton.styleFrom(
            shape: RoundedRectangleBorder(
              borderRadius: BorderRadius.circular(9),
            ),
            side: BorderSide(color: color(VectorColor.stroke2)),
            backgroundColor: color(VectorColor.bg2),
            padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
          ),
          child: Row(
            children: [
              VectorIcon(icon, size: 17, color: color(VectorColor.accent)),
              const SizedBox(width: 9),
              Expanded(
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      item.title,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: TextStyle(
                        fontSize: 14,
                        color: color(VectorColor.text1),
                      ),
                    ),
                    if (list)
                      Text(
                        details,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: TextStyle(
                          fontSize: 12,
                          color: color(VectorColor.text3),
                        ),
                      ),
                  ],
                ),
              ),
              if (names.isNotEmpty) ...[
                const SizedBox(width: 6),
                Text(
                  '${names.length}',
                  semanticsLabel: 'Связи ${names.length}',
                  style: TextStyle(
                    color: color(VectorColor.accent),
                    fontSize: 13,
                  ),
                ),
              ],
            ],
          ),
        ),
      );
    }

    return LayoutBuilder(
      builder: (_, bounds) {
        final list =
            asList ??
            (bounds.maxWidth < 610 ||
                bounds.maxHeight < 320 ||
                data.nodes.length > 8);
        return Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Row(
              children: [
                if (bounds.maxWidth > 460)
                  const Expanded(
                    child: WorkspaceTitle(
                      'Связи проекта',
                      Icons.link,
                      small: true,
                    ),
                  ),
                Flexible(
                  child: Text(
                    'Объекты  ${data.nodes.length}    Связи  ${data.edges.length}',
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: TextStyle(
                      fontSize: 13,
                      color: color(VectorColor.text2),
                    ),
                  ),
                ),
                const SizedBox(width: 10),
                IconButton(
                  tooltip: list ? 'Показать карту' : 'Список связей',
                  onPressed: () => setState(() => asList = !list),
                  icon: VectorIcon(
                    list ? Icons.hub_outlined : Icons.list,
                    size: 18,
                  ),
                ),
              ],
            ),
            const SizedBox(height: 8),
            Expanded(
              child: list
                  ? ListView.separated(
                      primary: false,
                      itemCount: data.nodes.length,
                      separatorBuilder: (_, _) => const SizedBox(height: 5),
                      itemBuilder: (_, i) => node(data.nodes[i], true),
                    )
                  : Container(
                      decoration: context.workPanel(base: VectorColor.bg1),
                      clipBehavior: Clip.antiAlias,
                      child: LayoutBuilder(
                        builder: (_, box) {
                          final n = data.nodes.length;
                          final w = math.max(
                            box.maxWidth,
                            n <= 6 ? 688.0 : 900.0,
                          );
                          final h = math.max(
                            box.maxHeight,
                            math.max(330.0, 126.0 * (n / 3).ceil()),
                          );
                          final positions = <String, Offset>{};
                          for (var i = 0; i < n; i++) {
                            final a = 2 * math.pi * i / n - math.pi / 2;
                            positions[data.nodes[i].key] = n <= 8
                                ? Offset(
                                    w / 2 +
                                        (n == 1
                                            ? 0
                                            : math.min(w / 2 - 126, 366.0) *
                                                  math.cos(a)),
                                    h / 2 +
                                        (n == 1
                                            ? 0
                                            : math.min(h / 2 - 48, 224.0) *
                                                  math.sin(a)),
                                  )
                                : Offset(
                                    w / 6 + (i % 3) * w / 3,
                                    63 + (i ~/ 3) * 126.0,
                                  );
                          }
                          return InteractiveViewer(
                            constrained: false,
                            minScale: .35,
                            maxScale: 2,
                            child: SizedBox(
                              width: w,
                              height: h,
                              child: Stack(
                                children: [
                                  Positioned.fill(
                                    child: CustomPaint(
                                      painter: _Edges(
                                        [
                                          for (final (a, b) in data.edges)
                                            (positions[a]!, positions[b]!),
                                        ],
                                        color(VectorColor.accent)
                                            .withValues(alpha: .55),
                                      ),
                                    ),
                                  ),
                                  for (final t in data.nodes)
                                    Positioned(
                                      left: positions[t.key]!.dx - 108,
                                      top: positions[t.key]!.dy - 24,
                                      width: 216,
                                      height: 48,
                                      child: node(t, false),
                                    ),
                                ],
                              ),
                            ),
                          );
                        },
                      ),
                    ),
            ),
          ],
        );
      },
    );
  }
}

class _Edges extends CustomPainter {
  _Edges(this.edges, this.color);
  final List<(Offset, Offset)> edges;
  final Color color;
  @override
  void paint(Canvas canvas, Size size) {
    final paint = Paint()
      ..color = color
      ..strokeWidth = 1.4;
    for (final (a, b) in edges) {
      canvas.drawLine(a, b, paint);
    }
  }

  @override
  bool shouldRepaint(_Edges oldDelegate) =>
      oldDelegate.edges != edges || oldDelegate.color != color;
}
