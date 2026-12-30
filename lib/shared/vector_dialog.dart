import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';

import 'vector_icon.dart';
import 'vector_palette.dart';

final _c = VectorTheme.dark.color;

Future<T?> showVectorDialog<T>({
  required BuildContext context,
  required WidgetBuilder builder,
}) => showDialog<T>(
  context: context,
  barrierColor: _c(VectorColor.bg0).withValues(alpha: .62),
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
  bool primary = false,
  bool destructive = false,
}) {
  final accent = _c(destructive ? VectorColor.danger : VectorColor.accent);
  return TextButton.styleFrom(
    backgroundColor: primary ? accent : Colors.transparent,
    foregroundColor: _c(
      primary
          ? VectorColor.onAccent
          : destructive
          ? VectorColor.danger
          : VectorColor.text2,
    ),
    disabledBackgroundColor: _c(VectorColor.bg4),
    disabledForegroundColor: _c(VectorColor.text3),
    padding: const EdgeInsets.symmetric(horizontal: 14),
    minimumSize: const Size(64, 34),
    animationDuration: Duration.zero,
    visualDensity: VisualDensity.standard,
    tapTargetSize: MaterialTapTargetSize.shrinkWrap,
    shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(5)),
    textStyle: const TextStyle(
      fontFamily: 'Segoe UI',
      fontSize: 13,
      fontWeight: FontWeight.w600,
    ),
  ).copyWith(
    side: WidgetStateProperty.resolveWith(
      (states) => states.contains(WidgetState.focused)
          ? BorderSide(
              color: primary ? _c(VectorColor.text1) : accent,
              width: 2,
            )
          : BorderSide.none,
    ),
    overlayColor: WidgetStateProperty.resolveWith((states) {
      if (states.contains(WidgetState.pressed)) return _c(VectorColor.active);
      if (states.contains(WidgetState.hovered) ||
          states.contains(WidgetState.focused)) {
        return primary && !destructive
            ? _c(VectorColor.accentHover)
            : _c(VectorColor.active);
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
  });

  final Widget title;
  final Widget content;
  final String confirmLabel, cancelLabel;
  final VoidCallback? onConfirm;
  final double contentWidth;
  final bool destructive;
  final VoidCallback? onDelete;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    void cancel() => Navigator.of(context).pop();
    OutlineInputBorder border(VectorColor color) => OutlineInputBorder(
      borderRadius: BorderRadius.circular(5),
      borderSide: BorderSide(color: _c(color)),
    );
    final body = TextStyle(
      fontFamily: 'Segoe UI',
      color: _c(VectorColor.text1),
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
            (states) => _c(
              states.contains(WidgetState.selected)
                  ? VectorColor.onAccent
                  : VectorColor.text2,
            ),
          ),
          trackColor: WidgetStateProperty.resolveWith(
            (states) => _c(
              states.contains(WidgetState.selected)
                  ? VectorColor.accent
                  : VectorColor.bg4,
            ),
          ),
        ),
        chipTheme: theme.chipTheme.copyWith(
          backgroundColor: _c(VectorColor.bg3),
          selectedColor: _c(VectorColor.accentSoft),
          checkmarkColor: _c(VectorColor.accent),
        ),
        inputDecorationTheme: InputDecorationTheme(
          isDense: true,
          filled: true,
          fillColor: _c(VectorColor.bg0),
          hoverColor: _c(VectorColor.hover),
          hintStyle: body.copyWith(color: _c(VectorColor.text3)),
          labelStyle: body.copyWith(color: _c(VectorColor.text2)),
          floatingLabelStyle: TextStyle(
            color: _c(VectorColor.text2),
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
        backgroundColor: _c(VectorColor.bg2),
        surfaceTintColor: Colors.transparent,
        elevation: 0,
        shape: RoundedRectangleBorder(
          side: BorderSide(color: _c(VectorColor.stroke3)),
          borderRadius: BorderRadius.circular(10),
        ),
        insetPadding: const EdgeInsets.all(16),
        titlePadding: const EdgeInsets.fromLTRB(20, 14, 14, 0),
        titleTextStyle: TextStyle(
          fontFamily: 'Segoe UI',
          fontSize: 18,
          fontWeight: FontWeight.w600,
          color: _c(VectorColor.text1),
        ),
        title: Row(
          children: [
            Expanded(child: title),
            IconButton(
              tooltip: 'Закрыть',
              onPressed: cancel,
              style: IconButton.styleFrom(
                foregroundColor: _c(VectorColor.text2),
                focusColor: _c(VectorColor.accentSoft),
                shape: RoundedRectangleBorder(
                  borderRadius: BorderRadius.circular(5),
                ),
              ),
              icon: const VectorIcon(Icons.close, size: 16),
            ),
          ],
        ),
        contentPadding: const EdgeInsets.fromLTRB(20, 14, 20, 20),
        contentTextStyle: body,
        content: SizedBox(
          width: contentWidth,
          child: SingleChildScrollView(child: content),
        ),
        actionsPadding: const EdgeInsets.fromLTRB(16, 0, 16, 16),
        actionsOverflowButtonSpacing: 6,
        actions: [
          if (onDelete != null)
            TextButton(
              onPressed: onDelete,
              style: vectorActionStyle(destructive: true),
              child: const Text('Удалить'),
            ),
          TextButton(
            autofocus: destructive,
            onPressed: cancel,
            style: vectorActionStyle(),
            child: Text(cancelLabel),
          ),
          TextButton(
            onPressed: onConfirm,
            style: vectorActionStyle(primary: true, destructive: destructive),
            child: Text(confirmLabel),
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
