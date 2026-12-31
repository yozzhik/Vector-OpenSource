import 'package:material_ui/material_ui.dart';

import 'vector_dialog.dart';
import 'vector_icon.dart';
import 'vector_motion.dart';
import 'vector_palette.dart';

/// Same swatches in project properties, the sidebar and the project header.
class ProjectTints extends StatelessWidget {
  const ProjectTints({
    super.key,
    required this.colors,
    required this.value,
    required this.select,
  });
  final Iterable<String> colors;
  final String? value;
  final ValueChanged<String> select;
  static const names = {
    '#f2a66c': ('Персиковый', 'Peach'),
    '#e4cf8a': ('Песочный', 'Sand'),
    '#9dccb8': ('Мятный', 'Mint'),
    '#7fd0c4': ('Бирюзовый', 'Teal'),
    '#8fc3ee': ('Голубой', 'Sky'),
    '#c5b3ea': ('Сиреневый', 'Lilac'),
    '#efa3b4': ('Розовый', 'Rose'),
    '#a9b6c2': ('Серо-голубой', 'Slate'),
  };
  @override
  Widget build(BuildContext context) {
    final look = context.appearance;
    return Wrap(
      spacing: 3,
      runSpacing: 4,
      children: [
        for (final hex in colors)
          Builder(
            builder: (context) {
              final selected = value?.toLowerCase() == hex.toLowerCase();
              final color = Color(
                int.parse(hex.replaceFirst('#', 'ff'), radix: 16),
              );
              final name = names[hex.toLowerCase()];
              return Semantics(
                selected: selected,
                child: IconButton(
                  key: ValueKey('project-tint-$hex'),
                  tooltip: name == null
                      ? hex
                      : look.english
                      ? name.$2
                      : name.$1,
                  style: IconButton.styleFrom(
                    minimumSize: const Size.square(36),
                    padding: const EdgeInsets.all(3),
                    tapTargetSize: MaterialTapTargetSize.shrinkWrap,
                  ),
                  onPressed: () => select(hex),
                  icon: AnimatedContainer(
                    duration: VectorMotion.time(context, 100),
                    width: 28,
                    height: 28,
                    padding: const EdgeInsets.all(2),
                    decoration: BoxDecoration(
                      shape: BoxShape.circle,
                      border: Border.all(
                        width: 1.5,
                        color: selected
                            ? look.color(VectorColor.text1)
                            : Colors.transparent,
                      ),
                    ),
                    child: DecoratedBox(
                      decoration: BoxDecoration(
                        color: color,
                        shape: BoxShape.circle,
                      ),
                      child: selected
                          ? Center(
                              child: VectorIcon(
                                Icons.check,
                                size: 15,
                                color: color.computeLuminance() > .18
                                    ? Colors.black
                                    : Colors.white,
                              ),
                            )
                          : null,
                    ),
                  ),
                ),
              );
            },
          ),
      ],
    );
  }
}

Future<String?> pickProjectColor(
  BuildContext context,
  Iterable<String> colors, {
  String? current,
}) => showVectorDialog<String>(
  context: context,
  builder: (ctx) => SimpleDialog(
    titlePadding: const EdgeInsets.fromLTRB(17, 8, 7, 0),
    contentPadding: const EdgeInsets.fromLTRB(14, 8, 14, 16),
    title: Row(
      children: [
        Expanded(
          child: Text(
            context.appearance.english ? 'Project color' : 'Цвет проекта',
            style: const TextStyle(fontSize: 16, fontWeight: FontWeight.w600),
          ),
        ),
        IconButton(
          tooltip: context.ui('Закрыть'),
          icon: const VectorIcon(Icons.close, size: 16),
          onPressed: () => Navigator.of(ctx).pop(),
        ),
      ],
    ),
    children: [
      ProjectTints(
        colors: colors,
        value: current,
        select: (color) => Navigator.pop(ctx, color),
      ),
    ],
  ),
);
