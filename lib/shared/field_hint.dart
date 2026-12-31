import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';

/// On Windows the label stays on the control. Put the visible description
/// into a regular overlay entry, independent of the recycled list row.
class FieldHint extends StatefulWidget {
  const FieldHint({super.key, required this.message, required this.child});
  final String message;
  final Widget child;
  @override
  State<FieldHint> createState() => _FieldHintState();
}

class _FieldHintState extends State<FieldHint> {
  Timer? _timer;
  OverlayEntry? _entry;

  void _hide() {
    if (_timer != null || _entry != null) {
      HardwareKeyboard.instance.removeHandler(_key);
    }
    _timer?.cancel();
    _timer = null;
    if (_entry == null) return;
    _entry!.remove();
    _entry!.dispose();
    _entry = null;
  }

  bool _key(KeyEvent event) {
    if (event is KeyDownEvent) _hide();
    return false;
  }

  void _show() {
    _hide();
    HardwareKeyboard.instance.addHandler(_key);
    _timer = Timer(const Duration(milliseconds: 450), () {
      if (!mounted ||
          !TickerMode.valuesOf(context).enabled ||
          ModalRoute.isCurrentOf(context) != true) {
        _hide();
        return;
      }
      final overlay = Overlay.of(context);
      final box = context.findRenderObject() as RenderBox;
      final surface = overlay.context.findRenderObject() as RenderBox;
      final target = box.localToGlobal(
        box.size.center(Offset.zero),
        ancestor: surface,
      );
      final theme = Theme.of(context).tooltipTheme;
      final message = widget.message;
      _entry = OverlayEntry(
        builder: (_) => Positioned.fill(
          child: IgnorePointer(
            child: CustomSingleChildLayout(
              delegate: _HintPosition(target),
              child: Semantics(
                container: true,
                liveRegion: true,
                child: Container(
                  padding: theme.padding,
                  decoration: theme.decoration,
                  child: DefaultTextStyle(
                    style: theme.textStyle ?? const TextStyle(fontSize: 13),
                    child: Text(message),
                  ),
                ),
              ),
            ),
          ),
        ),
      );
      overlay.insert(_entry!);
    });
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    if (_entry != null &&
        (!TickerMode.valuesOf(context).enabled ||
            ModalRoute.isCurrentOf(context) == false)) {
      _hide();
    }
  }

  @override
  void didUpdateWidget(FieldHint old) {
    super.didUpdateWidget(old);
    if (widget.message != old.message) _hide();
  }

  @override
  void dispose() {
    _hide();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    if (defaultTargetPlatform != TargetPlatform.windows) {
      return Tooltip(
        message: widget.message,
        waitDuration: const Duration(milliseconds: 450),
        child: widget.child,
      );
    }
    return MergeSemantics(
      child: Semantics(
        tooltip: widget.message,
        child: MouseRegion(
          onEnter: (_) => _show(),
          onExit: (_) => _hide(),
          child: Listener(onPointerDown: (_) => _hide(), child: widget.child),
        ),
      ),
    );
  }
}

class _HintPosition extends SingleChildLayoutDelegate {
  const _HintPosition(this.target);
  final Offset target;
  @override
  BoxConstraints getConstraintsForChild(BoxConstraints constraints) =>
      constraints.loosen();
  @override
  Offset getPositionForChild(Size size, Size childSize) => positionDependentBox(
    size: size,
    childSize: childSize,
    target: target,
    preferBelow: true,
    verticalOffset: 24,
  );
  @override
  bool shouldRelayout(_HintPosition oldDelegate) =>
      target != oldDelegate.target;
}
