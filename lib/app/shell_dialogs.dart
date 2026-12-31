import 'package:material_ui/material_ui.dart';
import 'package:vector/shared/vector_dialog.dart';
import 'package:vector/shared/vector_icon.dart';

/// Opens a menu of [items] at [where]. Returns the chosen key.
Future<String?> showSidebarMenu(
  BuildContext context,
  Offset where,
  Map<String, String> items,
) {
  where =
      (Navigator.of(context).overlay!.context.findRenderObject()! as RenderBox)
          .globalToLocal(where);
  final size = MediaQuery.sizeOf(context);
  return showMenu<String>(
    popUpAnimationStyle: AnimationStyle.noAnimation,
    context: context,
    position: RelativeRect.fromLTRB(
      where.dx,
      where.dy,
      size.width - where.dx,
      size.height - where.dy,
    ),
    items: [
      for (final e in items.entries)
        PopupMenuItem(value: e.key, child: Text(e.value)),
    ],
  );
}

/// Asks the name of a new space. Returns null when cancelled; an empty
/// string means the default name.
Future<String?> askNewSpaceName(BuildContext context) {
  var draft = '';
  return showVectorDialog<String>(
    context: context,
    builder: (ctx) => VectorDialog(
      title: const Text('Новое пространство'),
      content: TextField(
        autofocus: true,
        decoration: const InputDecoration(labelText: 'Название'),
        onChanged: (v) => draft = v,
        onSubmitted: (v) => Navigator.pop(ctx, v),
      ),
      confirmLabel: 'Создать',
      onConfirm: () => Navigator.pop(ctx, draft),
    ),
  );
}

/// Offers the project colors. Returns the chosen hex value or null.
Future<String?> pickProjectColor(
  BuildContext context,
  Iterable<String> colors,
) => showVectorDialog<String>(
  context: context,
  builder: (ctx) => SimpleDialog(
    title: const Text('Цвет проекта'),
    children: [
      Wrap(
        children: [
          for (final hex in colors)
            IconButton(
              tooltip: hex,
              onPressed: () => Navigator.pop(ctx, hex),
              icon: VectorIcon(
                Icons.circle,
                color: Color(int.parse(hex.replaceFirst('#', 'ff'), radix: 16)),
              ),
            ),
        ],
      ),
    ],
  ),
);
