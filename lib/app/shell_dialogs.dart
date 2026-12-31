import 'package:vector/shared/context_actions.dart';
import 'package:material_ui/material_ui.dart';
import 'package:vector/shared/vector_dialog.dart';
export 'package:vector/shared/project_tints.dart' show pickProjectColor;

/// Opens a menu of [items] at [where]. Returns the chosen key.
Future<String?> showSidebarMenu(
  BuildContext context,
  Offset where,
  Map<String, String> items,
) {
  return actionMenu(
    context,
    where,
    items,
    separate: const {'duplicate', 'close', 'restore', 'settings', 'hide'},
    icons: {
      if (items['name'] == 'По названию') 'name': Icons.sort,
      if (items['new'] == 'Открыть в новой вкладке') 'new': Icons.tab,
    },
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
