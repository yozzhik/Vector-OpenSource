import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';

import 'vector_icon.dart';
import 'vector_palette.dart';

Future<T?> showVectorDialog<T>({
  required BuildContext context,
  required WidgetBuilder builder,
}) => showDialog<T>(
  context: context,
  barrierColor: context.appearance.light
      ? const Color(0x69302a1e)
      : context.appearance.color(VectorColor.bg0).withValues(alpha: .62),
  animationStyle: MediaQuery.disableAnimationsOf(context)
      ? AnimationStyle.noAnimation
      : const AnimationStyle(
          duration: Duration(milliseconds: 110),
          reverseDuration: Duration(milliseconds: 90),
          curve: Curves.easeOutCubic,
        ),
  builder: builder,
);

ButtonStyle vectorActionStyle({
  VectorAppearance appearance = const VectorAppearance(),
  bool primary = false,
  bool destructive = false,
}) {
  final c = appearance.color;
  final accent = c(destructive ? VectorColor.danger : VectorColor.accent);
  return TextButton.styleFrom(
    backgroundColor: primary ? accent : Colors.transparent,
    foregroundColor: c(
      primary
          ? VectorColor.onAccent
          : destructive
          ? VectorColor.danger
          : VectorColor.text2,
    ),
    disabledBackgroundColor: c(VectorColor.bg4),
    disabledForegroundColor: c(VectorColor.text3),
    padding: const EdgeInsets.symmetric(horizontal: 14),
    minimumSize: const Size(64, 34),
    animationDuration: Duration.zero,
    visualDensity: VisualDensity.standard,
    tapTargetSize: MaterialTapTargetSize.shrinkWrap,
    shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(8)),
    textStyle: const TextStyle(
      fontFamily: 'Segoe UI',
      fontSize: 13,
      fontWeight: FontWeight.w600,
    ),
  ).copyWith(
    side: WidgetStateProperty.resolveWith(
      (states) => states.contains(WidgetState.focused)
          ? BorderSide(color: primary ? c(VectorColor.text1) : accent, width: 2)
          : BorderSide.none,
    ),
    overlayColor: WidgetStateProperty.resolveWith((states) {
      if (states.contains(WidgetState.pressed)) return c(VectorColor.active);
      if (states.contains(WidgetState.hovered) ||
          states.contains(WidgetState.focused)) {
        return primary && !destructive
            ? c(VectorColor.accentHover)
            : c(VectorColor.active);
      }
      return null;
    }),
  );
}

/// A single form surface. Callers own the draft and decide what to commit.
/// Cancel, Esc, the close button and a click on the barrier return null.
class VectorDialog extends StatelessWidget {
  const VectorDialog({
    super.key,
    required this.title,
    required this.content,
    required this.confirmLabel,
    this.cancelLabel = 'Отмена',
    required this.onConfirm,
    this.contentWidth = 440,
    this.destructive = false,
    this.onDelete,
    this.onDismiss,
    this.confirmHint,
    this.alert,
    this.compact = false,
  });

  final Widget title;
  final Widget content;
  final String confirmLabel, cancelLabel;
  final VoidCallback? onConfirm;
  final double contentWidth;
  final bool destructive;
  final VoidCallback? onDelete, onDismiss;
  final String? confirmHint;
  final Widget? alert;
  final bool compact;

  @override
  Widget build(BuildContext context) {
    final c = context.appearance.color;
    final theme = Theme.of(context);
    final cancel = onDismiss ?? () => Navigator.of(context).pop();
    OutlineInputBorder border(VectorColor color) => OutlineInputBorder(
      borderRadius: BorderRadius.circular(8),
      borderSide: BorderSide(color: c(color)),
    );
    final body = TextStyle(
      fontFamily: 'Segoe UI',
      color: c(VectorColor.text1),
      fontSize: 13.5,
      height: 1.35,
    );
    return Theme(
      data: theme.copyWith(
        textTheme: theme.textTheme.copyWith(
          bodyLarge: body,
          bodyMedium: body,
          titleMedium: body,
        ),
        switchTheme: SwitchThemeData(
          thumbColor: WidgetStateProperty.resolveWith(
            (states) => c(
              states.contains(WidgetState.selected)
                  ? VectorColor.onAccent
                  : VectorColor.text2,
            ),
          ),
          trackColor: WidgetStateProperty.resolveWith(
            (states) => c(
              states.contains(WidgetState.selected)
                  ? VectorColor.accent
                  : VectorColor.bg4,
            ),
          ),
        ),
        chipTheme: theme.chipTheme.copyWith(
          backgroundColor: c(VectorColor.bg3),
          selectedColor: c(VectorColor.accentSoft),
          checkmarkColor: c(VectorColor.accent),
        ),
        inputDecorationTheme: InputDecorationTheme(
          isDense: true,
          filled: true,
          fillColor: c(VectorColor.bg0),
          hoverColor: c(VectorColor.hover),
          hintStyle: body.copyWith(color: c(VectorColor.text3)),
          labelStyle: body.copyWith(color: c(VectorColor.text2)),
          floatingLabelStyle: TextStyle(
            color: c(VectorColor.text2),
            fontSize: 15,
          ),
          contentPadding: const EdgeInsets.symmetric(
            horizontal: 11,
            vertical: 12,
          ),
          border: border(VectorColor.stroke3),
          enabledBorder: border(VectorColor.stroke3),
          focusedBorder: border(VectorColor.accent),
          errorBorder: border(VectorColor.danger),
        ),
      ),
      child: AlertDialog(
        backgroundColor: c(VectorColor.bg2),
        surfaceTintColor: Colors.transparent,
        elevation: 7,
        shape: RoundedRectangleBorder(
          side: BorderSide(color: c(VectorColor.stroke3)),
          borderRadius: BorderRadius.circular(14),
        ),
        insetPadding: EdgeInsets.all(compact ? 8 : 16),
        titlePadding: EdgeInsets.zero,
        titleTextStyle: TextStyle(
          fontFamily: 'Segoe UI',
          fontSize: 18,
          fontWeight: FontWeight.w600,
          color: c(VectorColor.text1),
        ),
        title: Container(
          padding: compact
              ? const EdgeInsets.fromLTRB(16, 5, 10, 5)
              : const EdgeInsets.fromLTRB(20, 10, 12, 10),
          decoration: BoxDecoration(
            color: c(VectorColor.headBg),
            borderRadius: const BorderRadius.vertical(top: Radius.circular(14)),
            border: Border(bottom: BorderSide(color: c(VectorColor.stroke2))),
          ),
          child: Row(
            children: [
              Expanded(child: title),
              IconButton(
                tooltip: 'Закрыть',
                onPressed: cancel,
                style: IconButton.styleFrom(
                  foregroundColor: c(VectorColor.text2),
                  focusColor: c(VectorColor.accentSoft),
                  shape: RoundedRectangleBorder(
                    borderRadius: BorderRadius.circular(8),
                  ),
                ),
                icon: const VectorIcon(Icons.close, size: 16),
              ),
            ],
          ),
        ),
        contentPadding: compact
            ? const EdgeInsets.fromLTRB(16, 6, 16, 10)
            : const EdgeInsets.fromLTRB(20, 14, 20, 20),
        contentTextStyle: body,
        content: SizedBox(
          width: contentWidth,
          child: alert == null
              ? SingleChildScrollView(child: content)
              : Column(
                  mainAxisSize: MainAxisSize.min,
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    Flexible(child: SingleChildScrollView(child: content)),
                    alert!,
                  ],
                ),
        ),
        actionsPadding: EdgeInsets.fromLTRB(16, 0, 16, compact ? 9 : 16),
        actionsOverflowButtonSpacing: 6,
        actions: [
          if (onDelete != null)
            TextButton(
              onPressed: onDelete,
              style: vectorActionStyle(
                appearance: context.appearance,
                destructive: true,
              ),
              child: const Text('Удалить'),
            ),
          TextButton(
            autofocus: destructive,
            onPressed: cancel,
            style: vectorActionStyle(appearance: context.appearance),
            child: Text(cancelLabel),
          ),
          TextButton(
            onPressed: onConfirm,
            style: vectorActionStyle(
              appearance: context.appearance,
              primary: true,
              destructive: destructive,
            ),
            child: confirmHint == null
                ? Text(confirmLabel)
                : Tooltip(message: confirmHint, child: Text(confirmLabel)),
          ),
        ],
      ),
    );
  }
}

// Keep titles single-line in storage but let them wrap while typing.
class DialogTitleField extends StatelessWidget {
  const DialogTitleField({
    super.key,
    required this.label,
    required this.initialValue,
    required this.onChanged,
    this.onSubmitted,
  });
  final String label;
  final String? initialValue;
  final ValueChanged<String> onChanged;
  final ValueChanged<String>? onSubmitted;

  @override
  Widget build(BuildContext context) => TextFormField(
    autofocus: true,
    initialValue: initialValue,
    keyboardType: TextInputType.text,
    textInputAction: TextInputAction.done,
    minLines: 1,
    maxLines: 3,
    inputFormatters: [FilteringTextInputFormatter.singleLineFormatter],
    decoration: InputDecoration(labelText: label),
    onChanged: onChanged,
    onFieldSubmitted: onSubmitted,
  );
}
