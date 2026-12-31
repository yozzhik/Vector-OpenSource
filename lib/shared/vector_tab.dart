import 'package:vector/shared/vector_motion.dart';
import 'package:material_ui/material_ui.dart';

import 'vector_palette.dart';

/// A section changes the page, a sheet selects the content attached below,
/// and a compact control stands alone. Ink never extends beyond its shape.
enum TabKind { section, sheet, compact }

class VectorTab extends StatefulWidget {
  const VectorTab({
    super.key,
    required this.selected,
    required this.child,
    required this.onTap,
    this.kind = TabKind.section,
    this.padding = const EdgeInsets.symmetric(horizontal: 11),
    this.onDoubleTap,
    this.height = 36,
    this.tint = false,
    this.appearance,
  });

  final bool selected, tint;
  final Widget child;
  final TabKind kind;
  final EdgeInsets padding;
  final VoidCallback? onTap, onDoubleTap;
  final double height;
  final VectorAppearance? appearance;

  static const top = BorderRadius.vertical(top: Radius.circular(8));
  static const round = BorderRadius.all(Radius.circular(6));
  static const gap = 4.0;

  @override
  State<VectorTab> createState() => _VectorTabState();
}

class _VectorTabState extends State<VectorTab> {
  bool keyboard = false, held = false;

  @override
  Widget build(BuildContext context) {
    final look = widget.appearance ?? context.appearance;
    final c = look.color;
    final sheet = widget.kind == TabKind.sheet;
    final compact = widget.kind == TabKind.compact;
    final active = widget.selected;
    final radius = compact ? VectorTab.round : VectorTab.top;
    final rule = c(VectorColor.stroke1);
    final background = sheet
        ? active
              ? c(VectorColor.bg1)
              : Color.alphaBlend(
                  c(VectorColor.bg2).withValues(alpha: .68),
                  c(VectorColor.bg0),
                )
        : active && (compact || widget.tint)
        ? c(VectorColor.accentSoft)
        : Colors.transparent;
    return Semantics(
      button: true,
      selected: active,
      child: Material(
        color: background,
        animationDuration: Duration.zero,
        borderRadius: radius,
        clipBehavior: Clip.antiAlias,
        child: InkWell(
          onTap: widget.onTap,
          onDoubleTap: widget.onDoubleTap,
          onHighlightChanged: (v) {
            if (mounted && held != v) setState(() => held = v);
          },
          onFocusChange: (focus) {
            final next =
                focus &&
                FocusManager.instance.highlightMode ==
                    FocusHighlightMode.traditional;
            if (next != keyboard) setState(() => keyboard = next);
            if (next) {
              WidgetsBinding.instance.addPostFrameCallback((_) {
                if (mounted && keyboard) {
                  Scrollable.ensureVisible(context, alignment: .5);
                }
              });
            }
          },
          borderRadius: radius,
          splashFactory: NoSplash.splashFactory,
          overlayColor: WidgetStateProperty.resolveWith((states) {
            if (states.contains(WidgetState.pressed)) {
              return c(VectorColor.text1).withValues(alpha: .11);
            }
            if (states.contains(WidgetState.hovered)) {
              return c(VectorColor.text1).withValues(alpha: .055);
            }
            return Colors.transparent;
          }),
          child: Stack(
            children: [
              Container(
                constraints: BoxConstraints(minHeight: widget.height),
                padding: widget.padding,
                child: Center(
                  widthFactor: 1,
                  heightFactor: 1,
                  child: VectorMotion.press(context, held, widget.child),
                ),
              ),
              if (sheet && active)
                Positioned.fill(
                  bottom: -1,
                  child: IgnorePointer(
                    child: DecoratedBox(
                      decoration: BoxDecoration(
                        border: Border.all(
                          color: widget.tint ? c(VectorColor.accentLine) : rule,
                        ),
                        borderRadius: radius,
                      ),
                    ),
                  ),
                ),
              if (sheet && !active || !compact && !sheet && active)
                Positioned(
                  left: 0,
                  right: 0,
                  bottom: 0,
                  height: sheet ? 1 : 2,
                  child: IgnorePointer(
                    child: ColoredBox(
                      color: sheet ? rule : c(VectorColor.accent),
                    ),
                  ),
                ),
              if (keyboard)
                Positioned.fill(
                  child: IgnorePointer(
                    child: DecoratedBox(
                      decoration: BoxDecoration(
                        border: Border.all(
                          color: c(VectorColor.accent),
                          width: 1.5,
                        ),
                        borderRadius: radius,
                      ),
                    ),
                  ),
                ),
            ],
          ),
        ),
      ),
    );
  }
}

/// One baseline behind the tabs. Opaque selected tabs leave an opening into
/// the sheet, including when a later tab is active or scrolled into view.
class SheetBaseline extends StatelessWidget {
  const SheetBaseline({
    super.key,
    required this.child,
    required this.attached,
    this.appearance,
  });
  final Widget child;
  final bool attached;
  final VectorAppearance? appearance;
  @override
  Widget build(BuildContext context) {
    if (!attached) return child;
    return Stack(
      children: [
        Positioned(
          left: 0,
          right: 10,
          bottom: 0,
          height: 1,
          child: ColoredBox(
            color: (appearance ?? context.appearance).color(
              VectorColor.stroke1,
            ),
          ),
        ),
        child,
      ],
    );
  }
}

/// Match the opening in [SheetBaseline] with a continuous right corner and
/// vertical edges. The scrollable list still sizes to its actual contents.
class SheetOutline extends Decoration {
  const SheetOutline(this.color, {this.start = true, this.end = true});
  final Color color;
  final bool start, end;
  @override
  BoxPainter createBoxPainter([VoidCallback? onChanged]) => _SheetPainter(this);
}

class _SheetPainter extends BoxPainter {
  _SheetPainter(this.outline);
  final SheetOutline outline;
  @override
  void paint(Canvas canvas, Offset offset, ImageConfiguration configuration) {
    final size = configuration.size!;
    if (size.width < 24 || size.height < 20) return;
    final x = offset.dx + .5, y = offset.dy;
    final right = offset.dx + size.width - .5, bottom = y + size.height;
    final path = Path();
    if (outline.start) {
      path.moveTo(right - 10, y - .5);
      path.arcToPoint(
        Offset(right, y + 9.5),
        radius: const Radius.circular(10),
      );
    } else {
      path.moveTo(right, y);
    }
    if (outline.end) {
      path.lineTo(right, bottom - 10.5);
      path.arcToPoint(
        Offset(right - 10, bottom - .5),
        radius: const Radius.circular(10),
      );
      path.lineTo(x + 10, bottom - .5);
      path.arcToPoint(
        Offset(x, bottom - 10.5),
        radius: const Radius.circular(10),
      );
    } else {
      path.lineTo(right, bottom);
      path.moveTo(x, bottom);
    }
    path.lineTo(x, y);
    canvas.drawPath(
      path,
      Paint()
        ..style = PaintingStyle.stroke
        ..strokeWidth = 1
        ..color = outline.color,
    );
  }
}
