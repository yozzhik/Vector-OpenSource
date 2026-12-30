import 'dart:async';

import '../shared/vector_palette.dart';

import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';

/// Windows owns non-client input. Only the gap between the last tab
/// action and the first toolbar action can initiate a window drag.
class WindowCaption extends StatefulWidget {
  const WindowCaption({
    super.key,
    required this.enabled,
    required this.builder,
  });

  final bool enabled;
  final Widget Function(
    BuildContext context,
    BoxConstraints box,
    double inset,
    Key? addTab,
    Key? gapEnd,
  )
  builder;

  @override
  State<WindowCaption> createState() => _WindowCaptionState();
}

class _WindowCaptionState extends State<WindowCaption> {
  static const channel = MethodChannel('vector/caption');
  final _add = GlobalKey();
  final _end = GlobalKey();
  double _inset = 0;
  Int32List? _last;
  final _state = ValueNotifier(0);
  static _WindowCaptionState? _owner;

  @override
  void initState() {
    super.initState();
    if (widget.enabled &&
        !kIsWeb &&
        defaultTargetPlatform == TargetPlatform.windows) {
      _owner = this;
      channel.setMethodCallHandler((call) async {
        if (mounted && call.method == 'state') {
          _state.value = call.arguments as int;
        }
      });
      unawaited(_enable());
    }
  }

  Future<void> _enable() async {
    try {
      final inset = await channel.invokeMethod<int>('enable') ?? 0;
      if (mounted && inset > 0) setState(() => _inset = inset.toDouble());
    } on PlatformException {
      // The runner leaves the standard frame in place on failure.
    } on MissingPluginException {
      // Widget tests and older runners retain the system caption.
    }
  }

  @override
  void dispose() {
    if (_owner == this) {
      _owner = null;
      channel.setMethodCallHandler(null);
      if (_last != null) {
        unawaited(channel.invokeMethod<void>('gap', Int32List(6)));
      }
    }
    _state.dispose();
    super.dispose();
  }

  void _report() {
    if (!mounted) return;
    final view = View.of(context);
    final ratio = view.devicePixelRatio;
    final add = _add.currentContext?.findRenderObject() as RenderBox?;
    final end = _end.currentContext?.findRenderObject() as RenderBox?;
    final bounds = Int32List(6);
    if (ModalRoute.isCurrentOf(context) != false &&
        add != null &&
        end != null) {
      final left = add.localToGlobal(Offset(add.size.width, 0)).dx;
      final edge = end.localToGlobal(Offset(end.size.width, 0));
      bounds[0] = view.physicalSize.width.round();
      bounds[1] = (96 * ratio).round();
      bounds[2] = (left * ratio).ceil();
      bounds[3] = (edge.dy * ratio).ceil();
      bounds[4] = (edge.dx * ratio).floor();
      bounds[5] = (end.localToGlobal(Offset(0, end.size.height)).dy * ratio)
          .floor();
    }
    if (listEquals(bounds, _last)) return;
    _last = bounds;
    unawaited(channel.invokeMethod<void>('gap', bounds));
  }

  @override
  Widget build(BuildContext context) {
    if (_inset == 0) {
      return LayoutBuilder(
        builder: (context, box) => widget.builder(context, box, 0, null, null),
      );
    }
    final scale = context.appearance.scale / 100;
    ModalRoute.isCurrentOf(context);
    MediaQuery.sizeOf(context);
    MediaQuery.devicePixelRatioOf(context);
    WidgetsBinding.instance.addPostFrameCallback((_) => _report());
    return LayoutBuilder(
      builder: (context, box) => Stack(
        children: [
          widget.builder(context, box, _inset / scale, _add, _end),
          Positioned(
            right: 0,
            top: 0,
            child: ValueListenableBuilder<int>(
              valueListenable: _state,
              // These 3 buttons must always match the runner's 138 × 42 DIP hit zones.
              builder: (context, state, _) => SizedBox(
                width: _inset / scale,
                height: 42 / scale,
                child: FittedBox(
                  fit: BoxFit.fill,
                  child: _SystemActions(state),
                ),
              ),
            ),
          ),
        ],
      ),
    );
  }
}

// Mouse input arrives via Win32. Accessibility activation, touch and keyboard
// use the same command path; WM_CLOSE still passes through the save hook.
class _SystemActions extends StatelessWidget {
  const _SystemActions(this.state);
  final int state;
  @override
  Widget build(BuildContext context) {
    final maximized = state & 256 != 0;
    final scheme = Theme.of(context).colorScheme;
    Widget button(int hit, String label, int glyph) {
      final hover = state & 255 == hit;
      final down = hover && state & 512 != 0;
      final close = hit == 20 && hover;
      return SizedBox(
        width: 46,
        height: 42,
        child: Material(
          color: close
              ? Color(down ? 0xffb91b26 : 0xffc42b1c)
              : hover
              ? scheme.onSurface.withValues(alpha: down ? .17 : .1)
              : Colors.transparent,
          animationDuration: Duration.zero,
          child: Semantics(
            button: true,
            label: label,
            child: Tooltip(
              message: label,
              child: InkWell(
                focusColor: scheme.primary.withValues(alpha: .28),
                onTap: () => _WindowCaptionState.channel.invokeMethod<void>(
                  'command',
                  hit,
                ),
                child: Center(
                  child: CustomPaint(
                    size: const Size(12, 12),
                    painter: _Glyph(
                      glyph,
                      close ? Colors.white : scheme.onSurface,
                    ),
                  ),
                ),
              ),
            ),
          ),
        ),
      );
    }

    return Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        button(8, 'Свернуть', 8),
        button(
          9,
          maximized ? 'Восстановить' : 'Развернуть',
          maximized ? 10 : 9,
        ),
        button(20, 'Закрыть окно', 20),
      ],
    );
  }
}

class _Glyph extends CustomPainter {
  const _Glyph(this.kind, this.color);
  final int kind;
  final Color color;
  @override
  void paint(Canvas canvas, Size size) {
    final pen = Paint()
      ..color = color
      ..style = PaintingStyle.stroke
      ..strokeWidth = 1;
    switch (kind) {
      case 8:
        canvas.drawLine(const Offset(1, 6.5), const Offset(11, 6.5), pen);
      case 9:
        canvas.drawRect(const Rect.fromLTWH(1.5, 1.5, 9, 9), pen);
      case 10:
        canvas.drawRect(const Rect.fromLTWH(1.5, 3.5, 7, 7), pen);
        canvas.drawPath(
          Path()
            ..moveTo(3.5, 3)
            ..lineTo(3.5, 1.5)
            ..lineTo(10.5, 1.5)
            ..lineTo(10.5, 8.5)
            ..lineTo(9, 8.5),
          pen,
        );
      case 20:
        canvas.drawLine(const Offset(1, 1), const Offset(11, 11), pen);
        canvas.drawLine(const Offset(1, 11), const Offset(11, 1), pen);
    }
  }

  @override
  bool shouldRepaint(_Glyph old) => kind != old.kind || color != old.color;
}
