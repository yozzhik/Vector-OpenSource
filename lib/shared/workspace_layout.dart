import 'package:vector/shared/vector_motion.dart';
import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';
import 'package:vector/shared/vector_palette.dart';

/// Resizing is transient until release. A narrow window never overwrites
/// the user's preferred desktop width.
class WorkspacePane extends StatefulWidget {
  const WorkspacePane({
    super.key,
    required this.child,
    this.primary = false,
    this.maximum = 420,
  });
  final Widget child;
  final bool primary;
  final double maximum;

  @override
  State<WorkspacePane> createState() => _PaneState();
}

class _PaneState extends State<WorkspacePane> {
  double? drag;
  bool hover = false, focus = false;
  double limit(double v) => v.clamp(204.0, widget.maximum.clamp(204.0, 420.0));
  Future<void> save(double v) async {
    final n = limit(v).round();
    try {
      await context.changeLook(
        (look) => widget.primary
            ? look.copyWith(primaryWidth: n)
            : look.copyWith(secondaryWidth: n),
      );
    } catch (_) {
      if (mounted) {
        ScaffoldMessenger.maybeOf(context)?.showSnackBar(
          const SnackBar(content: Text('Не удалось сохранить ширину панели')),
        );
      }
    } finally {
      if (mounted) setState(() => drag = null);
    }
  }

  @override
  Widget build(BuildContext context) {
    final look = context.appearance;
    final width = limit(
      drag ??
          (widget.primary ? look.primaryWidth : look.secondaryWidth).toDouble(),
    );
    final active = focus || hover || drag != null;
    return SizedBox(
      width: width,
      child: Stack(
        fit: StackFit.expand,
        children: [
          widget.child,
          Positioned(
            right: 0,
            top: 0,
            bottom: 0,
            width: 6,
            child: Semantics(
              label: look.english ? 'Resize sidebar' : 'Изменить ширину панели',
              value: '${width.round()} px',
              increasedValue: '${limit(width + 12).round()} px',
              decreasedValue: '${limit(width - 12).round()} px',
              onIncrease: () => save(width + 12),
              onDecrease: () => save(width - 12),
              child: Focus(
                onFocusChange: (v) => setState(() => focus = v),
                onKeyEvent: (_, event) {
                  if (event is KeyUpEvent) return KeyEventResult.ignored;
                  final k = event.logicalKey;
                  if (k == LogicalKeyboardKey.arrowRight ||
                      k == LogicalKeyboardKey.arrowLeft) {
                    save(
                      width + (k == LogicalKeyboardKey.arrowRight ? 12 : -12),
                    );
                    return KeyEventResult.handled;
                  }
                  return KeyEventResult.ignored;
                },
                child: MouseRegion(
                  cursor: SystemMouseCursors.resizeColumn,
                  onEnter: (_) => setState(() => hover = true),
                  onExit: (_) => setState(() => hover = false),
                  child: GestureDetector(
                    key: ValueKey(
                      widget.primary ? 'resize-primary' : 'resize-context',
                    ),
                    behavior: HitTestBehavior.opaque,
                    onDoubleTap: () => save(widget.primary ? 280 : 240),
                    onHorizontalDragUpdate: (e) => setState(
                      () => drag = limit((drag ?? width) + e.delta.dx),
                    ),
                    onHorizontalDragCancel: () => setState(() => drag = null),
                    onHorizontalDragEnd: (_) => save(drag ?? width),
                    child: Align(
                      alignment: Alignment.centerRight,
                      child: AnimatedContainer(
                        duration: VectorMotion.time(context, 88),
                        curve: Curves.easeOutCubic,
                        width: drag != null
                            ? 4
                            : active
                            ? 3
                            : 2,
                        height: double.infinity,
                        color: active
                            ? look.color(VectorColor.accent)
                            : Colors.transparent,
                      ),
                    ),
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

class ReadingArea extends StatelessWidget {
  const ReadingArea({super.key, required this.child, this.standard = 1140});
  final Widget child;
  final double standard;
  @override
  Widget build(BuildContext context) => Align(
    alignment: Alignment.topCenter,
    child: ConstrainedBox(
      constraints: BoxConstraints(
        maxWidth: context.appearance.listWidth(standard),
      ),
      child: SizedBox(width: double.infinity, child: child),
    ),
  );
}
