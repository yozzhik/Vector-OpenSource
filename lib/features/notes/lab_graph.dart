import 'dart:math' as math;

import 'package:material_ui/material_ui.dart';

import '../../shared/vector_icon.dart';
import '../../shared/vector_palette.dart';
import '../../data/vector_document.dart';
import '../../domain/note_links.dart';

String _trimTitle(String s) => s.length > 24 ? '${s.substring(0, 23)}…' : s;

class LabGraph extends StatelessWidget {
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
  Widget build(BuildContext context) {
    final color = context.appearance.color;
    final data = links.graph(project);
    if (data.nodes.isEmpty) {
      return Center(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            VectorIcon(
              Icons.description_outlined,
              size: 28,
              color: color(VectorColor.text4),
            ),
            const SizedBox(height: 10),
            const Text(
              'Нет документов',
              style: TextStyle(fontSize: 15, fontWeight: FontWeight.w600),
            ),
            const SizedBox(height: 6),
            Text(
              'Создайте документ и добавьте ссылки [[Название]].',
              textAlign: TextAlign.center,
              style: TextStyle(fontSize: 13, color: color(VectorColor.text3)),
            ),
          ],
        ),
      );
    }
    const w = 760.0;
    final h = math.max(360.0, (data.nodes.length / 5).ceil() * 110.0);
    final positions = <String, Offset>{};
    for (final (i, n) in data.nodes.indexed) {
      final angle = i * 2 * math.pi / data.nodes.length;
      positions[n.key] = Offset(
        w / 2 + math.min(290, w * .38) * math.cos(angle),
        h / 2 + (h / 2 - 48) * math.sin(angle),
      );
    }
    return Container(
      decoration: BoxDecoration(
        color: color(VectorColor.bg1),
        border: Border.all(color: color(VectorColor.stroke1)),
        borderRadius: BorderRadius.circular(12),
      ),
      padding: const EdgeInsets.all(16),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Row(
            children: [
              Text(
                'Связи проекта',
                style: TextStyle(
                  fontSize: 13,
                  fontWeight: FontWeight.w600,
                  color: color(VectorColor.text2),
                ),
              ),
              const Spacer(),
              Text(
                '${data.nodes.length} записей · ${data.edges.length} связей',
                style: TextStyle(fontSize: 13, color: color(VectorColor.text3)),
              ),
            ],
          ),
          const SizedBox(height: 12),
          Expanded(
            child: Align(
              alignment: Alignment.topCenter,
              child: FittedBox(
                fit: BoxFit.contain,
                alignment: Alignment.topCenter,
                child: SizedBox(
                  width: w,
                  height: h,
                  child: Stack(
                    children: [
                      Positioned.fill(
                        child: CustomPaint(
                          painter: _Edges([
                            for (final (a, b) in data.edges)
                              if (positions[a] != null && positions[b] != null)
                                (positions[a]!, positions[b]!),
                          ], color(VectorColor.stroke4)),
                        ),
                      ),
                      for (final node in data.nodes)
                        _node(
                          node,
                          positions[node.key]!,
                          color(VectorColor.accent),
                          color(VectorColor.text2),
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
  }

  Widget _node(LabTarget node, Offset at, Color accent, Color text) {
    return Positioned(
      left: at.dx - 90,
      top: at.dy - 34,
      width: 180,
      height: 50,
      child: MouseRegion(
        cursor: SystemMouseCursors.click,
        child: GestureDetector(
          behavior: HitTestBehavior.translucent,
          onTap: () => open(node),
          child: Tooltip(
            message: node.title,
            waitDuration: const Duration(milliseconds: 500),
            child: Stack(
              children: [
                Positioned(
                  left: 0,
                  right: 0,
                  top: 0,
                  height: 18,
                  child: Text(
                    _trimTitle(node.title),
                    textAlign: TextAlign.center,
                    maxLines: 1,
                    style: TextStyle(fontSize: 12, color: text),
                  ),
                ),
                Positioned(
                  left: 83,
                  top: 27,
                  width: 14,
                  height: 14,
                  child: DecoratedBox(
                    decoration: BoxDecoration(
                      color: accent,
                      shape: BoxShape.circle,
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
