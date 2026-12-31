import 'package:material_ui/material_ui.dart';

/// Feedback is paint-only. Commands never wait on a transition.
abstract final class VectorMotion {
  static bool reduced(BuildContext context) =>
      MediaQuery.disableAnimationsOf(context) ||
      MediaQuery.accessibleNavigationOf(context);
  static Duration time(BuildContext context, int ms) =>
      reduced(context) ? Duration.zero : Duration(milliseconds: ms);
  static AnimationStyle menu(BuildContext context) => reduced(context)
      ? AnimationStyle.noAnimation
      : const AnimationStyle(
          duration: Duration(milliseconds: 82),
          reverseDuration: Duration(milliseconds: 54),
          curve: Curves.easeOutCubic,
          reverseCurve: Curves.easeInQuad,
        );

  static AnimationStyle dialog(BuildContext context) => reduced(context)
      ? AnimationStyle.noAnimation
      : const AnimationStyle(
          duration: Duration(milliseconds: 138),
          reverseDuration: Duration(milliseconds: 92),
          curve: Curves.easeOutCubic,
          reverseCurve: Curves.easeInQuad,
        );

  static Widget button(
    BuildContext context,
    Set<WidgetState> states,
    Widget? child,
  ) => press(
    context,
    states.contains(WidgetState.pressed) &&
        !states.contains(WidgetState.disabled),
    child!,
    depth: .035,
  );
  static Widget icon(
    BuildContext context,
    Set<WidgetState> states,
    Widget? child,
  ) => press(
    context,
    states.contains(WidgetState.pressed) &&
        !states.contains(WidgetState.disabled),
    child!,
    depth: .12,
  );

  /// Keep the content and the input bounds in place, including on cancellation.
  static Widget press(
    BuildContext context,
    bool held,
    Widget child, {
    double depth = .035,
  }) {
    final still = reduced(context);
    return TweenAnimationBuilder<double>(
      tween: Tween(end: held && !still ? 1 : 0),
      duration: still ? Duration.zero : Duration(milliseconds: held ? 68 : 148),
      curve: held ? Curves.easeOutCubic : Curves.easeOutBack,
      child: child,
      builder: (_, amount, content) => Transform.translate(
        transformHitTests: false,
        offset: Offset(0, .8 * amount),
        child: Transform.scale(
          scale: 1 - amount * depth,
          transformHitTests: false,
          child: content,
        ),
      ),
    );
  }
}

/// A press lights the contact point inside the actual control shape.
/// The paint lives on Material, without extra boxes or pointer listeners.
class SurfacePress extends InteractiveInkFeatureFactory {
  const SurfacePress(this.tone);
  final Color tone;
  @override
  InteractiveInkFeature create({
    required MaterialInkController controller,
    required RenderBox referenceBox,
    required Offset position,
    required Color color,
    required TextDirection textDirection,
    bool containedInkWell = false,
    RectCallback? rectCallback,
    BorderRadius? borderRadius,
    ShapeBorder? customBorder,
    double? radius,
    VoidCallback? onRemoved,
  }) => _Contact(
    controller: controller,
    referenceBox: referenceBox,
    position: position,
    color: tone,
    rect: rectCallback,
    corners: borderRadius,
    customBorder: customBorder,
    direction: textDirection,
    onRemoved: onRemoved,
  );
}

class _Contact extends InteractiveInkFeature {
  _Contact({
    required super.controller,
    required super.referenceBox,
    required super.color,
    required this.position,
    required this.rect,
    required this.corners,
    required this.direction,
    super.customBorder,
    super.onRemoved,
  }) {
    pulse =
        AnimationController(
            vsync: controller.vsync,
            duration: const Duration(milliseconds: 86),
            value: .22,
          )
          ..addListener(controller.markNeedsPaint)
          ..addStatusListener((status) {
            if (status == AnimationStatus.dismissed) dispose();
          })
          ..forward();
    controller.addInkFeature(this);
  }
  final Offset position;
  final RectCallback? rect;
  final BorderRadius? corners;
  final TextDirection direction;
  late final AnimationController pulse;
  @override
  void confirm() => pulse.animateBack(
    0,
    duration: const Duration(milliseconds: 158),
    curve: Curves.easeOutQuad,
  );
  @override
  void cancel() => pulse.animateBack(
    0,
    duration: const Duration(milliseconds: 68),
    curve: Curves.easeOut,
  );
  @override
  void dispose() {
    pulse.dispose();
    super.dispose();
  }

  @override
  void paintFeature(Canvas canvas, Matrix4 transform) {
    final r = rect?.call() ?? Offset.zero & referenceBox.size;
    if (r.isEmpty) return;
    final path =
        customBorder?.getOuterPath(r, textDirection: direction) ??
        (Path()..addRRect((corners ?? BorderRadius.zero).toRRect(r)));
    final t = Curves.easeOut.transform(pulse.value);
    final reach = r.longestSide.clamp(48.0, 230.0) * (.28 + .54 * t);
    final tint = RadialGradient(
      colors: [
        color.withValues(alpha: .095 * t),
        color.withValues(alpha: 0),
      ],
    );
    canvas.save();
    canvas.transform(transform.storage);
    canvas.clipPath(path);
    canvas.drawRect(
      r,
      Paint()
        ..shader = tint.createShader(
          Rect.fromCircle(center: position, radius: reach),
        ),
    );
    canvas.restore();
  }
}

/// Enter from the owning edge. The final rectangle is laid out once. Removing
/// the pane also removes its focus targets immediately, without a ghost copy.
class PanelEntrance extends StatelessWidget {
  const PanelEntrance({super.key, required this.child, this.right = false});
  final Widget child;
  final bool right;
  @override
  Widget build(BuildContext context) => ClipRect(
    child: TweenAnimationBuilder<double>(
      curve: Curves.easeOutCubic,
      tween: Tween(begin: 0, end: 1),
      duration: VectorMotion.time(context, 154),
      child: child,
      builder: (_, value, content) => Transform.translate(
        offset: Offset((right ? 14 : -14) * (1 - value), 0),
        transformHitTests: false,
        child: Opacity(opacity: .78 + .22 * value, child: content),
      ),
    ),
  );
}
