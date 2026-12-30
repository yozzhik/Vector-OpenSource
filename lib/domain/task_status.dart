import '../data/vector_document.dart';

/// Statuses of a task, in the order of the HTML original (`engine/core.js`).
const taskStatuses = ['todo', 'doing', 'done'];

JsonObject? _taskById(JsonObject data, String taskId) {
  final tasks = data['tasks'] as List;
  for (final task in tasks.cast<JsonObject>()) {
    if (task['id'] == taskId) return task;
  }
  return null;
}

/// One discrete status transition. It keeps the exact values that preceded
/// it, so an undo touches only this transition and nothing else.
class TaskStatusChange {
  const TaskStatusChange({
    required this.spaceId,
    required this.taskId,
    required this.previousStatus,
    required this.hadCompleted,
    required this.previousCompleted,
    required this.status,
    required this.completed,
  });

  final String spaceId;
  final String taskId;
  final String? previousStatus;
  final bool hadCompleted;
  final Object? previousCompleted;
  final String status;
  final Object? completed;

  JsonObject? _task(JsonObject data) =>
      data['activeWs'] == spaceId ? _taskById(data, taskId) : null;

  /// True while [data] still shows the result of this transition.
  bool isCurrent(JsonObject data) {
    final task = _task(data);
    return task != null &&
        task['status'] == status &&
        task['completed'] == completed;
  }

  @override
  String toString() =>
      'TaskStatusChange($spaceId/$taskId: $previousStatus → $status)';
}

/// Sets the status of the task [taskId] in the active space [spaceId].
///
/// Rules of the HTML original (`engine/domain/tasks.js`): a task that
/// becomes `done` gets the completion time, any other status clears it. A
/// task that is already `done` keeps its completion time. Throws
/// [ArgumentError] for an unknown status and [StateError] when the space is
/// not active or the task does not exist; the document is then untouched.
TaskStatusChange setTaskStatus(
  JsonObject data, {
  required String spaceId,
  required String taskId,
  required String status,
  int? now,
}) {
  if (!taskStatuses.contains(status)) {
    throw ArgumentError.value(status, 'status', 'Недопустимый статус');
  }
  if (data['activeWs'] != spaceId) {
    throw StateError('Пространство $spaceId не активно');
  }
  final task = _taskById(data, taskId);
  if (task == null) throw StateError('Задача $taskId не найдена');
  final previousStatus = task['status'] as String?;
  final previousCompleted = task['completed'];
  final change = TaskStatusChange(
    spaceId: spaceId,
    taskId: taskId,
    previousStatus: previousStatus,
    hadCompleted: task.containsKey('completed'),
    previousCompleted: previousCompleted,
    status: status,
    completed: status == 'done'
        ? (previousStatus == 'done'
              ? previousCompleted
              : now ?? DateTime.now().millisecondsSinceEpoch)
        : null,
  );
  _write(task, change);
  return change;
}

/// The checkbox rule of the HTML original: a done task returns to `todo`,
/// any other task becomes `done`.
TaskStatusChange toggleTaskStatus(
  JsonObject data, {
  required String spaceId,
  required String taskId,
  int? now,
}) {
  if (data['activeWs'] != spaceId) {
    throw StateError('Пространство $spaceId не активно');
  }
  final task = _taskById(data, taskId);
  if (task == null) throw StateError('Задача $taskId не найдена');
  return setTaskStatus(
    data,
    spaceId: spaceId,
    taskId: taskId,
    status: task['status'] == 'done' ? 'todo' : 'done',
    now: now,
  );
}

/// Restores the task to the state before [change]. It does nothing and
/// returns false when a newer edit has replaced the result of [change], so
/// that edit is never overwritten by an undo or by a failed command.
bool undoTaskStatus(JsonObject data, TaskStatusChange change) {
  if (!change.isCurrent(data)) return false;
  final task = _taskById(data, change.taskId)!;
  if (change.hadCompleted || change.previousCompleted != null) {
    task['completed'] = change.previousCompleted;
  } else {
    task.remove('completed');
  }
  if (change.previousStatus == null) {
    task.remove('status');
  } else {
    task['status'] = change.previousStatus;
  }
  return true;
}

/// Runs [transition] now and returns the rollback of that single transition.
/// The rollback reports whether it was applied (see [undoTaskStatus]).
bool Function() runTaskStatus(
  JsonObject data,
  TaskStatusChange Function(JsonObject data) transition,
) {
  final change = transition(data);
  return () => undoTaskStatus(data, change);
}

void _write(JsonObject task, TaskStatusChange change) {
  task['status'] = change.status;
  task['completed'] = change.completed;
}
