part of 'shell_page.dart';

/// Changes that several screens share: text and
/// confirmation dialogs, and "apply, save, roll back on failure".
extension _ShellChanges on _MyHomePageState {
  Future<String?> textDialog(String title, String initial, {int lines = 1}) {
    var value = initial;
    return showVectorDialog<String>(
      context: context,
      builder: (ctx) => VectorDialog(
        title: Text(title),
        content: TextFormField(
          initialValue: initial,
          autofocus: true,
          maxLines: lines,
          onChanged: (v) => value = v,
        ),
        confirmLabel: 'Сохранить',
        onConfirm: () => Navigator.pop(ctx, value),
      ),
    );
  }

  Future<bool> applyChange(
    VoidCallback change,
    VoidCallback rollback, {
    bool showError = true,
  }) async {
    final workspace = widget.store.document;
    _refreshShell(change);
    final error = await saveOrRollback(widget.store, rollback);
    if (error == null) return true;
    if (mounted && identical(workspace, widget.store.document)) {
      _refreshShell(() {});
      if (showError) showSaveError(context, error, 'Не удалось сохранить');
    }
    return false;
  }

  Future<void> deleteProjectDialog(JsonObject p) async {
    if (!_canManageProject(p)) return;
    final doc = widget.store.document;
    final space = doc.data['activeWs'];
    final n = (doc.data['tasks'] as List)
        .where((t) => t['projectId'] == p['id'])
        .length;
    final ok = await showVectorDialog<bool>(
      context: context,
      builder: (ctx) => VectorDialog(
        title: const Text('Удалить проект?'),
        content: Text(
          'Проект «${p['title']}», его задачи ($n), заметки и чат будут удалены. События останутся без привязки к проекту.',
        ),
        destructive: true,
        confirmLabel: 'Удалить',
        onConfirm: () => Navigator.pop(ctx, true),
      ),
    );
    if (ok != true ||
        !mounted ||
        space != widget.store.document.data['activeWs'] ||
        !_canManageProject(p)) {
      return;
    }
    late VoidCallback undo;
    if (await applyChange(() => undo = removeProject(doc, p), () => undo()) &&
        mounted) {
      _go(AppPage.projects);
      ScaffoldMessenger.of(context).removeCurrentSnackBar();
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text('Проект «${p['title']}» удалён'),
          action: SnackBarAction(
            label: 'Отменить',
            onPressed: () {
              if (identical(doc, widget.store.document)) {
                applyChange(undo, () => removeProject(doc, p));
              }
            },
          ),
        ),
      );
    }
  }
}
