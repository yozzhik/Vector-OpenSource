import 'dart:ui' show PointerDeviceKind;

import 'package:vector/shared/vector_motion.dart';
import 'package:flutter/foundation.dart'
    show TargetPlatform, defaultTargetPlatform;
import 'package:material_ui/material_ui.dart';

import 'vector_palette.dart';
import 'vector_icon.dart';

/// Only dependent controls repaint. Keep their slot, semantics and tab stop
/// even when there is no pointer over a desktop row.
class ActionReveal extends StatefulWidget {
  const ActionReveal({super.key, required this.child, this.highlight = false});
  final bool highlight;

  // A popup owns pointer and keyboard focus until it closes. Keep just its
  // invoking row revealed through nested menus and asynchronous dialogs.
  static Future<T> hold<T>(
    BuildContext context,
    Future<T> Function() body,
  ) async {
    final row = context.findAncestorStateOfType<_RevealState>();
    row?.hold(1);
    try {
      return await body();
    } finally {
      if (row != null && row.mounted) row.hold(-1);
    }
  }

  final Widget child;
  @override
  State<ActionReveal> createState() => _RevealState();
}

class _RevealState extends State<ActionReveal> {
  bool hover = false, focus = false, touch = false;
  int holds = 0;
  void hold(int delta) => setState(() => holds += delta);
  @override
  Widget build(BuildContext context) {
    final mobile =
        defaultTargetPlatform == TargetPlatform.android ||
        defaultTargetPlatform == TargetPlatform.iOS;
    return MouseRegion(
      onEnter: (_) => setState(() {
        hover = true;
        touch = false;
      }),
      onExit: (_) => setState(() => hover = false),
      child: Listener(
        onPointerDown: (e) {
          if (e.kind == PointerDeviceKind.touch ||
              e.kind == PointerDeviceKind.stylus) {
            setState(() => touch = true);
          }
        },
        child: Focus(
          canRequestFocus: false,
          onFocusChange: (v) => setState(() => focus = v),
          child: _Revealed(
            visible:
                holds > 0 ||
                hover ||
                focus ||
                touch ||
                mobile ||
                MediaQuery.accessibleNavigationOf(context),
            child: !widget.highlight
                ? widget.child
                : Stack(
                    children: [
                      widget.child,
                      Positioned.fill(
                        child: IgnorePointer(
                          child: AnimatedContainer(
                            duration: Duration(
                              milliseconds:
                                  MediaQuery.disableAnimationsOf(context)
                                  ? 0
                                  : 75,
                            ),
                            decoration: BoxDecoration(
                              color: hover || holds > 0
                                  ? context.appearance
                                        .color(VectorColor.text1)
                                        .withValues(
                                          alpha: context.appearance.light
                                              ? .055
                                              : .052,
                                        )
                                  : Colors.transparent,
                              border:
                                  focus &&
                                      !hover &&
                                      holds == 0 &&
                                      FocusManager.instance.highlightMode ==
                                          FocusHighlightMode.traditional
                                  ? Border.all(
                                      color: context.appearance.color(
                                        VectorColor.accentLine,
                                      ),
                                    )
                                  : null,
                              borderRadius: BorderRadius.circular(
                                context.appearance.separateTasks ? 8 : 2,
                              ),
                            ),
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

class _Revealed extends InheritedWidget {
  const _Revealed({required this.visible, required super.child});
  final bool visible;
  @override
  bool updateShouldNotify(_Revealed old) => old.visible != visible;
}

class AddAction extends StatelessWidget {
  const AddAction({super.key, required this.child});
  final Widget child;
  @override
  Widget build(BuildContext context) =>
      context.appearance.alwaysAdd ? child : RevealedAction(child: child);
}

class RevealedAction extends StatelessWidget {
  const RevealedAction({super.key, required this.child});
  final Widget child;
  @override
  Widget build(BuildContext context) {
    final show =
        context.dependOnInheritedWidgetOfExactType<_Revealed>()?.visible ??
        true;
    return TweenAnimationBuilder<double>(
      duration: VectorMotion.time(context, show ? 78 : 64),
      curve: Curves.easeOutCubic,
      tween: Tween(end: show ? 1 : 0),
      child: child,
      builder: (_, value, content) =>
          Opacity(opacity: value, alwaysIncludeSemantics: true, child: content),
    );
  }
}

const _icons = <String, IconData>{
  'open': Icons.arrow_outward,
  'new': Icons.add,
  'new-note': Icons.note_add_outlined,
  'new-folder': Icons.create_new_folder_outlined,
  'sort': Icons.sort,
  'leftStep': Icons.arrow_back,
  'rightStep': Icons.arrow_forward,
  'pin': Icons.push_pin_outlined,
  'close': Icons.close,
  'others': Icons.tab,
  'right': Icons.last_page,
  'restore': Icons.history,
  'separate': Icons.tab,
  'name': Icons.edit_outlined,
  'settings': Icons.tune,
  'count': Icons.list,
  'progress': Icons.timelapse_outlined,
  'due': Icons.calendar_month_outlined,
  'manual': Icons.drag_indicator,
  'date': Icons.calendar_month_outlined,
  'rename': Icons.edit_outlined,
  'edit': Icons.edit_outlined,
  'duplicate': Icons.copy_outlined,
  'move': Icons.drive_file_move_outline,
  'delete': Icons.delete_outline,
  'tab': Icons.tab,
  'up': Icons.arrow_upward,
  'down': Icons.arrow_downward,
  'color': Icons.palette_outlined,
  'desc': Icons.description_outlined,
  'stages': Icons.flag_outlined,
  'child': Icons.add,
  'hide': Icons.visibility_off_outlined,
  'dependencies': Icons.account_tree_outlined,
  'deadline': Icons.event_outlined,
  'clear': Icons.event_busy_outlined,
  'prev': Icons.arrow_upward,
  'next': Icons.arrow_downward,
  'archive': Icons.archive_outlined,
};

/// Use the navigator's actual coordinate space for mouse and keyboard anchors.
/// The window may contain a separately scaled shell.
RelativeRect menuAnchor(BuildContext context, Offset pointer) {
  final overlay =
      Navigator.of(context).overlay!.context.findRenderObject()! as RenderBox;
  final point = overlay.globalToLocal(pointer);
  final bounds = Offset.zero & overlay.size;
  final position = Offset(
    point.dx.clamp(0, bounds.right).toDouble(),
    point.dy.clamp(0, bounds.bottom).toDouble(),
  );
  return RelativeRect.fromRect(position & Size.zero, bounds);
}

class CommandLabel extends StatelessWidget {
  const CommandLabel(
    this.command,
    this.label, {
    super.key,
    this.danger = false,
    this.checked = false,
    this.icon,
    this.heading = false,
  });
  final String? command;
  final String label;
  final bool danger, checked, heading;
  final IconData? icon;
  @override
  Widget build(BuildContext context) {
    final c = context.appearance.color;
    final glyph = icon ?? _icons[command];
    final ink = danger
        ? VectorColor.danger
        : checked
        ? VectorColor.accent
        : heading
        ? VectorColor.text3
        : VectorColor.text1;
    return Row(
      children: [
        if (!heading && glyph != null) ...[
          VectorIcon(
            glyph,
            size: 16,
            color: c(danger ? VectorColor.danger : VectorColor.text2),
          ),
          const SizedBox(width: 10),
        ],
        Expanded(
          child: Text(
            label,
            style: TextStyle(
              fontSize: heading ? 11.5 : 13.5,
              color: c(ink),
              fontWeight: heading ? FontWeight.w600 : FontWeight.w400,
            ),
          ),
        ),
        if (checked) ...[
          const SizedBox(width: 8),
          VectorIcon(Icons.check, size: 15, color: c(VectorColor.accent)),
        ],
      ],
    );
  }
}

Future<String?> actionMenu(
  BuildContext context,
  Offset position,
  Map<String, String> actions, {
  Set<String> separate = const {},
  Map<String, IconData> icons = const {},
  String? deletionHint,
}) {
  final c = context.appearance.color;
  return showMenu<String>(
    popUpAnimationStyle: VectorMotion.menu(context),
    clipBehavior: Clip.antiAlias,
    context: context,
    requestFocus: true,
    position: menuAnchor(context, position),
    items: [
      for (final entry in actions.entries) ...[
        if (entry.key != actions.keys.first &&
            (entry.key == 'delete' || separate.contains(entry.key)))
          const PopupMenuDivider(height: 9),
        PopupMenuItem<String>(
          value: entry.key,
          height: entry.key == 'delete' && deletionHint != null ? 48 : 34,
          padding: const EdgeInsets.symmetric(horizontal: 12),
          child: Row(
            children: [
              VectorIcon(
                icons[entry.key] ?? _icons[entry.key] ?? Icons.chevron_right,
                size: 16,
                color: c(
                  entry.key == 'delete'
                      ? VectorColor.danger
                      : VectorColor.text2,
                ),
              ),
              const SizedBox(width: 10),
              Expanded(
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      entry.value,
                      style: TextStyle(
                        fontSize: 13.5,
                        color: c(
                          entry.key == 'delete'
                              ? VectorColor.danger
                              : VectorColor.text1,
                        ),
                      ),
                    ),
                    if (entry.key == 'delete' && deletionHint != null)
                      Text(
                        deletionHint,
                        style: TextStyle(
                          fontSize: 11.5,
                          color: c(VectorColor.text2),
                        ),
                      ),
                  ],
                ),
              ),
            ],
          ),
        ),
      ],
    ],
  );
}
