part of 'project_workspace.dart';

/// One composer per project list destination in a working tab. Switching
/// pages keeps it live. Closing the tab releases an offer without submitting.
class _ProjectTaskDraft {
  _ProjectTaskDraft(this.store, this.target) : source = store.document;
  final WorkspaceStore store;
  final VectorDocument source;
  final DraftTarget target;
  final controller = TextEditingController();
  final bindings = QuickBindings();
  final focus = FocusNode(debugLabel: 'Project task');
  DraftBook? get book => store.recovery;
  String? _id;
  ({String text, String id})? _saving;
  bool _released = false;
  bool get available =>
      !_released &&
      _saving == null &&
      controller.text.isEmpty &&
      identical(source, store.document);

  void checkpoint() {
    final vault = book;
    if (_released || vault == null || !identical(source, store.document)) {
      return;
    }
    final value = controller.value;
    if (_id == null && value.text == _saving?.text) return;
    if (value.text.trim().isEmpty) {
      _id = null;
      vault.finish(this);
      return;
    }
    vault.stage(
      this,
      target,
      value.text,
      offset: value.selection.extentOffset,
      anchor: value.selection.baseOffset,
      bindings: bindings.snapshot(value.text),
      taskId: _id ??= newEntityId('t'),
    );
  }

  bool canSubmit(String text) =>
      !_released &&
      _saving == null &&
      controller.text == text &&
      identical(source, store.document) &&
      (book?.allowsProjectTask(target) ?? true);

  String begin(String text) {
    final id = _id ?? newEntityId('t');
    _saving = (text: text, id: id);
    _id = null;
    return id;
  }

  void complete(bool saved) {
    final submission = _saving!;
    _saving = null;
    if (_id == null && controller.text == submission.text) {
      if (saved) {
        book?.finish(this, matching: submission.text);
        bindings.clear();
        controller.clear();
      } else {
        _id = submission.id;
      }
    }
    if (_released) _detach();
  }

  void restore(LocalDraft item) {
    _id = item.taskId;
    bindings.restore(item.bindings);
    controller.value = resumedValue(item);
    checkpoint();
  }

  void clear() {
    if (_released || _saving != null) return;
    bindings.clear();
    controller.clear();
    checkpoint();
  }

  void release() {
    if (_released) return;
    _released = true;
    if (_saving == null) _detach();
  }

  void _detach() {
    book?.parkProjectTask(this);
    // Tab removal happens before Flutter unmounts its EditableText.
    WidgetsBinding.instance.addPostFrameCallback((_) {
      controller.dispose();
      focus.dispose();
    });
  }
}

extension _ProjectRecovery on _WorkspaceState {
  _ProjectTaskDraft _entry(DraftTarget target) => (widget.session ?? _local)
      ._entries
      .putIfAbsent(target, () => _ProjectTaskDraft(widget.store, target));

  _ProjectTaskDraft get _listEntry => _entry(
    draftTarget(
      DraftKind.projectTask,
      project: p['id'],
      id: scope,
      child: selectedGroups[scope],
    ),
  );

  Widget _projectRecovery(_ProjectTaskDraft current) {
    final vault = widget.store.recovery;
    if (vault == null) return const SizedBox.shrink();
    return StreamBuilder<void>(
      stream: vault.changes,
      builder: (ctx, _) {
        if (!mounted || !identical(current.source, widget.store.document)) {
          return const SizedBox.shrink();
        }
        final status = vault.status(current);
        if (status != null) {
          final failed =
              status == DraftStatus.failed || status == DraftStatus.memoryOnly;
          final color = context.appearance.color(
            failed ? VectorColor.danger : VectorColor.text2,
          );
          Widget action(String label, VoidCallback onTap) => TextButton(
            style: TextButton.styleFrom(
              minimumSize: const Size(0, 30),
              padding: const EdgeInsets.symmetric(horizontal: 8),
              tapTargetSize: MaterialTapTargetSize.shrinkWrap,
              foregroundColor: context.appearance.color(VectorColor.text2),
            ),
            onPressed: busy ? null : onTap,
            child: Text(label, style: const TextStyle(fontSize: 12)),
          );
          return Row(
            children: [
              const SizedBox(width: 8),
              VectorIcon(
                failed ? Icons.warning_amber : Icons.lock_outline,
                size: 14,
                color: color,
              ),
              const SizedBox(width: 6),
              Expanded(
                child: Text(
                  switch (status) {
                    DraftStatus.saved => 'Черновик на устройстве',
                    DraftStatus.pending => 'Сохраняем черновик…',
                    DraftStatus.memoryOnly => 'Только в памяти',
                    DraftStatus.failed => 'Черновик не записан',
                  },
                  maxLines: 2,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(fontSize: 12, color: color),
                ),
              ),
              if (failed)
                action('Повторить', () {
                  current.checkpoint();
                  vault.flush();
                }),
              action('Отбросить', current.clear),
            ],
          );
        }
        if (!current.available || !_canEditStages) {
          return const SizedBox.shrink();
        }
        final target =
            vault.offer(current.target)?.target ??
            vault.pending
                .where(
                  (t) =>
                      t.kind == DraftKind.projectTask && t.project == p['id'],
                )
                .firstOrNull;
        if (target == null) return const SizedBox.shrink();
        final draft = _entry(target);
        final id = target.id!;
        final stage = id == 'all'
            ? 'Все задачи'
            : id == 'none'
            ? 'Общие'
            : stages.where((e) => e['id'] == id).firstOrNull?['title'];
        final group = target.child == null
            ? null
            : groups
                  .where((e) => e['id'] == target.child)
                  .firstOrNull?['title'];
        return RecoveryStrip(
          book: vault,
          owner: draft,
          target: target,
          description: [stage, ?group].join(' / '),
          available: () =>
              mounted && !busy && current.available && draft.available,
          restore: (item) {
            draft.restore(item);
            refresh(() {
              if (target.child == null) {
                selectedGroups.remove(id);
              } else {
                selectedGroups[id] = target.child!;
              }
            });
            if (scope != id) _selectStage(id);
            WidgetsBinding.instance.addPostFrameCallback((_) {
              if (!mounted ||
                  !identical(_listEntry, draft) ||
                  !TickerMode.valuesOf(context).enabled) {
                return;
              }
              draft.focus.requestFocus();
              final field = draft.focus.context;
              if (field != null) Scrollable.ensureVisible(field, alignment: .5);
            });
          },
        );
      },
    );
  }
}
