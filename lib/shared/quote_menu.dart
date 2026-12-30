import 'package:material_ui/material_ui.dart';

Widget quoteMenu(EditableTextState field, VoidCallback? quote) {
  final selected = field.textEditingValue.selection;
  return AdaptiveTextSelectionToolbar.buttonItems(
    anchors: field.contextMenuAnchors,
    buttonItems: [
      if (quote != null && selected.isValid && !selected.isCollapsed)
        ContextMenuButtonItem(
          label: 'В задачу',
          onPressed: () {
            field.hideToolbar(false);
            quote();
          },
        ),
      ...field.contextMenuButtonItems,
    ],
  );
}
