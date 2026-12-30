import 'package:material_ui/material_ui.dart';

import 'vector_dialog.dart';
import 'vector_palette.dart';

/// Two alternative ways to display the same data.
class VectorViewToggle extends StatelessWidget {
  const VectorViewToggle({
    super.key,
    required this.first,
    required this.second,
    required this.showSecond,
    required this.onChanged,
    this.icons,
  });
  final String first;
  final String second;
  final bool showSecond;
  final (IconData, IconData)? icons;
  final ValueChanged<bool> onChanged;

  @override
  Widget build(BuildContext context) {
    final c = context.appearance.color;
    final style = vectorActionStyle(appearance: context.appearance).copyWith(
      minimumSize: WidgetStatePropertyAll(Size(icons == null ? 52 : 34, 30)),
      tapTargetSize: icons == null ? null : MaterialTapTargetSize.shrinkWrap,
      padding: WidgetStatePropertyAll(
        EdgeInsets.symmetric(horizontal: icons == null ? 10 : 6),
      ),
      animationDuration: MediaQuery.disableAnimationsOf(context)
          ? Duration.zero
          : null,
    );
    Widget option(bool index) {
      final selected = showSecond == index;
      final label = index ? second : first;
      final button = Semantics(
        selected: selected,
        child: TextButton(
          style: selected
              ? style.copyWith(
                  foregroundColor: WidgetStatePropertyAll(
                    c(VectorColor.accent),
                  ),
                  backgroundColor: WidgetStatePropertyAll(
                    c(VectorColor.accentSoft),
                  ),
                )
              : style,
          onPressed: () {
            if (!selected) onChanged(index);
          },
          child: icons == null
              ? Text(label)
              : Icon(index ? icons!.$2 : icons!.$1, size: 18),
        ),
      );
      return icons == null ? button : Tooltip(message: label, child: button);
    }

    return DecoratedBox(
      decoration: BoxDecoration(
        color: c(VectorColor.bg2),
        borderRadius: BorderRadius.circular(6),
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [option(false), option(true)],
      ),
    );
  }
}
