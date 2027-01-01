part of 'events_page.dart';

/// The row can disappear immediately after a move. Its page owns the write
/// and the undo. Never roll back the calendar document as a whole.
extension _CalendarDeadline on EventsPageState {
  bool _canMove(JsonObject task) =>
      task['id'] is String &&
      task['hidden'] != true &&
      task['archived'] != true &&
      TaskActionTarget(widget.store.document.data, task).writable;

  bool _current(TaskActionTarget target) =>
      mounted &&
      identical(target.data, widget.store.document.data) &&
      target.task['hidden'] != true &&
      target.task['archived'] != true &&
      target.current &&
      target.task['due'] == target.due;

  Future<void> _pickDue(
    BuildContext anchor,
    JsonObject task, [
    Offset? point,
  ]) async {
    if (_moving || busy || !_canMove(task)) return;
    final target = TaskActionTarget(widget.store.document.data, task);
    final next = await TaskFieldMenu.pickValue(
      anchor,
      TaskField.due,
      target.due?.toString() ?? '',
      taskDueChoices,
      menuOrigin: point,
      clock: widget.clock,
    );
    if (!mounted || next == null || next == target.due) return;
    await _moveDue(target, next);
  }

  Widget _deadlineMenu(JsonObject task, Widget row, {bool button = false}) {
    if (!_canMove(task)) return row;
    return Builder(
      builder: (anchor) {
        void show() => _pickDue(anchor, task);
        return CallbackShortcuts(
          bindings: {
            const SingleActivator(LogicalKeyboardKey.f10, shift: true): show,
            const SingleActivator(LogicalKeyboardKey.contextMenu): show,
          },
          child: GestureDetector(
            behavior: HitTestBehavior.opaque,
            onSecondaryTapUp: (event) =>
                _pickDue(anchor, task, event.globalPosition),
            child: !button
                ? row
                : Row(
                    children: [
                      Expanded(child: row),
                      IconButton(
                        key: ValueKey('calendar-due:${task['id']}'),
                        tooltip: 'Изменить срок · Shift+F10',
                        onPressed: show,
                        icon: const VectorIcon(
                          Icons.edit_calendar_outlined,
                          size: 17,
                        ),
                      ),
                    ],
                  ),
          ),
        );
      },
    );
  }

  Future<void> _moveDue(
    TaskActionTarget target,
    String date, {
    bool undo = false,
  }) async {
    if (_moving || busy || !mounted || date == target.due) return;
    final messenger = ScaffoldMessenger.of(context);
    messenger.removeCurrentSnackBar();
    if (!_current(target)) {
      messenger.showSnackBar(
        const SnackBar(
          content: Text('Задача или доступ изменились. Проверьте срок.'),
        ),
      );
      return;
    }
    final rollback = target.rescheduleDue(widget.store.document.data, date);
    final changed = TaskActionTarget(target.data, target.task);
    _markMoving(true);
    final error = await saveOrRollback(widget.store, rollback);
    if (!mounted) return;
    _markMoving(false);
    if (error != null) {
      if (!_current(target)) return;
      messenger.showSnackBar(
        SnackBar(
          content: Text(
            undo ? 'Не удалось отменить перенос' : 'Не удалось изменить срок',
          ),
          action: SnackBarAction(
            label: 'Повторить',
            onPressed: () => _moveDue(target, date, undo: undo),
          ),
        ),
      );
      return;
    }
    if (undo || !_current(changed)) return;
    final label = date.isEmpty
        ? 'Срок снят'
        : 'Срок · ${shortCalendarDate(date, _today)}';
    messenger.showSnackBar(
      SnackBar(
        duration: const Duration(seconds: 7),
        content: Text(
          '$label · ${target.task['title']}',
          maxLines: 1,
          overflow: TextOverflow.ellipsis,
        ),
        action: SnackBarAction(
          label: 'Отменить',
          onPressed: () =>
              _moveDue(changed, target.due?.toString() ?? '', undo: true),
        ),
      ),
    );
  }
}
