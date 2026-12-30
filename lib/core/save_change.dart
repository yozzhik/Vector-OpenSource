import 'package:material_ui/material_ui.dart';

import '../data/workspace_store.dart';

/// Saves the document after a change. When the write fails, the change is
/// undone by [rollback] — only that change — and the error is returned
/// instead of being thrown, so callers show it and keep their state.
Future<Object?> saveOrRollback(
  WorkspaceStore store,
  VoidCallback rollback,
) async {
  try {
    await store.save();
    return null;
  } catch (error) {
    rollback();
    return error;
  }
}

/// Reports a failed save: "[what]: [error]".
void showSaveError(BuildContext context, Object error, String what) {
  ScaffoldMessenger.of(context)
      .showSnackBar(SnackBar(content: Text('$what: $error')));
}
