import '../data/vector_document.dart';
import 'task_status.dart';

enum TaskOwner {
  mine('Мои'),
  others('Других'),
  free('Без исполнителя'),
  all('Все');

  const TaskOwner(this.title);
  final String title;
}

enum TaskWindow {
  active('Активные'),
  late('Просрочено'),
  today('Сегодня'),
  week('7 дней'),
  undated('Без срока'),
  done('Готово');

  const TaskWindow(this.title);
  final String title;
}

enum TaskGrouping {
  date('По сроку'),
  source('По проекту'),
  person('По исполнителю');

  const TaskGrouping(this.title);
  final String title;
}

String? effectiveOwner(JsonObject task, JsonObject? project) {
  final assigned = task['assignee'];
  if (assigned is String && assigned.isNotEmpty) return assigned;
  final members = project?['members'];
  if (task['projectId'] == null && task['list'] == 'personal' ||
      members is List && members.length == 1 && members.first == 'me') {
    return 'me';
  }
  return null;
}

String _due(JsonObject t) {
  final due = t['due'];
  return due is String && due.isNotEmpty ? due : '9999-12-31';
}

int compareTaskDeadlines(JsonObject a, JsonObject b) {
  final date = _due(a).compareTo(_due(b));
  if (date != 0) return date;
  const rank = {'high': 0, 'med': 1, 'low': 2};
  final priority = (rank[a['priority']] ?? 3).compareTo(
    rank[b['priority']] ?? 3,
  );
  if (priority != 0) return priority;
  num order(JsonObject row) => row['order'] is num ? row['order'] as num : 0;
  return order(a).compareTo(order(b));
}

int _recentFirst(JsonObject a, JsonObject b) {
  // Legacy tasks may be done without a recorded completion time.
  int stamp(JsonObject t) => switch (t['completed']) {
    int ms => ms,
    _ => -1,
  };
  final byTime = stamp(b).compareTo(stamp(a));
  if (byTime != 0) return byTime;
  final byDue = compareTaskDeadlines(a, b);
  return byDue != 0 ? byDue : '${a['id']}'.compareTo('${b['id']}');
}

/// One scan for both sets of counters. Only sort the matching rows.
class TaskCenter {
  TaskCenter(
    JsonObject data, {
    required DateTime now,
    required TaskOwner owner,
    required TaskWindow period,
    required TaskGrouping grouping,
    String? source,
    String? priority,
    String? person,
    String query = '',
  }) {
    final needle = query.trim().toLowerCase();
    String day(DateTime d) => d.toIso8601String().substring(0, 10);
    final today = day(now),
        week = day(DateTime(now.year, now.month, now.day + 7));
    projects = <String, JsonObject>{
      for (final p in (data['projects'] as List).cast<JsonObject>())
        if (p['id'] is String && p['archived'] != true) p['id']: p,
    };
    for (final p in projects.values) {
      sources[p['id']] = p['title']?.toString() ?? '';
    }
    for (final m in data['members']) {
      if (m['id'] is String) members[m['id']] = m['name']?.toString() ?? '';
    }
    TaskWindow? bucket(JsonObject t) {
      if (t['status'] == 'done') return TaskWindow.done;
      final date = _due(t);
      if (date == '9999-12-31') return TaskWindow.undated;
      if (date.compareTo(today) < 0) return TaskWindow.late;
      if (date == today) return TaskWindow.today;
      return date.compareTo(week) <= 0 ? TaskWindow.week : null;
    }

    final rows = <JsonObject>[];
    for (final t in (data['tasks'] as List).cast<JsonObject>()) {
      final id = t['projectId'] ?? t['list'];
      if (!sources.containsKey(id)) continue;
      total++;
      if (source != null && id != source) continue;
      if (priority != null) {
        final rank = t['priority'];
        // Older workspaces also used "normal" for an unset priority.
        if ((rank == 'normal' ? '' : rank ?? '') != priority) continue;
      }
      if (needle.isNotEmpty &&
          !(t['title'] ?? '').toString().toLowerCase().contains(needle) &&
          !sources[id]!.toLowerCase().contains(needle)) {
        continue;
      }
      final who = effectiveOwner(t, projects[id]);
      if (person != null && who != person) continue;
      final category = who == 'me'
          ? TaskOwner.mine
          : who == null
          ? TaskOwner.free
          : TaskOwner.others;
      final dateGroup = bucket(t);
      final active = t['status'] != 'done';
      final matchesDate = period == TaskWindow.active
          ? active
          : period == dateGroup;
      if (matchesDate) {
        owners[category] = owners[category]! + 1;
        owners[TaskOwner.all] = owners[TaskOwner.all]! + 1;
      }
      if (owner != TaskOwner.all && owner != category) continue;
      if (active) periods[TaskWindow.active] = periods[TaskWindow.active]! + 1;
      if (dateGroup != null) periods[dateGroup] = periods[dateGroup]! + 1;
      if (matchesDate) rows.add(t);
    }
    rows.sort(period == TaskWindow.done ? _recentFirst : compareTaskDeadlines);
    for (final t in rows) {
      final id = t['projectId'] ?? t['list'];
      final key = switch (grouping) {
        TaskGrouping.date => bucket(t)?.title ?? 'Позже',
        TaskGrouping.source => id as String,
        TaskGrouping.person => effectiveOwner(t, projects[id]) ?? '',
      };
      (groups[key] ??= []).add(t);
    }
  }

  /// Tasks in available sources before applying any view filters.
  int total = 0;
  late final Map<String, JsonObject> projects;
  final sources = <String, String>{'personal': 'Личные задачи', 'home': 'Дом'};
  final members = <String, String>{};
  final owners = {for (final value in TaskOwner.values) value: 0};
  final periods = {for (final value in TaskWindow.values) value: 0};
  final groups = <String, List<JsonObject>>{};
}

/// Snapshot only while the menu is open. An index in the filtered list is
/// never a task identity, especially after changing the owner or completing it.
class TaskActionTarget {
  TaskActionTarget(this.data, this.task)
    : space = data['activeWs'],
      id = task['id'],
      project = task['projectId'],
      list = task['list'],
      status = task['status'],
      priority = task['priority'],
      due = task['due'],
      completed = task['completed'],
      assignee = task['assignee'];

  final JsonObject data, task;
  final String space, id;
  final String? project, list, status, assignee;

  final Object? priority, completed, due;

  static bool _locked(Map row) =>
      row['readOnly'] == true ||
      row['readonly'] == true ||
      row['archived'] == true;

  static bool canWriteWorkspace(JsonObject data) {
    if (_locked(data)) return false;
    final space = data['activeWs'];
    final spaces = data['workspaces'];
    if (spaces is List &&
        spaces.whereType<Map>().any((w) => w['id'] == space && _locked(w))) {
      return false;
    }
    return true;
  }

  bool get writable {
    if (data['activeWs'] != space ||
        !canWriteWorkspace(data) ||
        _locked(task)) {
      return false;
    }
    if (project == null) return list == 'home' || list == 'personal';
    final p = _project;
    final members = p?['members'];
    return p != null &&
        !_locked(p) &&
        p['hidden'] != true &&
        members is List &&
        members.contains('me');
  }

  bool get current {
    if (data['activeWs'] != space ||
        task['id'] != id ||
        task['projectId'] != project ||
        task['list'] != list ||
        task['status'] != status ||
        task['completed'] != completed ||
        task['priority'] != priority ||
        task['assignee'] != assignee ||
        !identical(
          (data['tasks'] as List)
              .whereType<JsonObject>()
              .where((t) => t['id'] == id)
              .singleOrNull,
          task,
        )) {
      return false;
    }
    return writable;
  }

  JsonObject? get _project => (data['projects'] as List)
      .whereType<JsonObject>()
      .where((p) => p['id'] == project)
      .singleOrNull;

  Map<String, String> get people {
    final ids = project == null ? null : _project?['members'];
    if (project == null ? list != 'home' : ids is! List || ids.length < 2) {
      return {};
    }
    final result = <String, String>{'': 'Не назначен'};
    final seen = <String>{};
    for (final m in (data['members'] as List).whereType<JsonObject>()) {
      final id = m['id'];
      if (id is! String || id.isEmpty || ids is List && !ids.contains(id)) {
        continue;
      }
      if (!seen.add(id)) {
        result.remove(id);
      } else {
        result[id] = m['name']?.toString() ?? id;
      }
    }
    return result;
  }

  TaskStatusChange applyStatus(JsonObject currentData, String value) {
    if (!identical(currentData, data) || !current) {
      throw StateError('Задача или доступ изменились. Проверьте список.');
    }
    return setTaskStatus(data, spaceId: space, taskId: id, status: value);
  }

  void Function() assign(JsonObject currentData, String value) {
    if (!identical(currentData, data) ||
        !current ||
        !people.containsKey(value)) {
      throw StateError('Задача или доступ изменились. Проверьте список.');
    }
    return _set('assignee', value);
  }

  void Function() prioritize(JsonObject currentData, String value) {
    if (!identical(currentData, data) ||
        !current ||
        !const ['high', 'med', 'low', ''].contains(value)) {
      throw StateError('Задача или доступ изменились. Проверьте список.');
    }
    return _set('priority', value);
  }

  // A deadline is a civil day, independent of planned time blocks.
  void Function() rescheduleDue(JsonObject currentData, String value) {
    if (!identical(currentData, data) || !current || task['due'] != due) {
      throw StateError('Задача или доступ изменились. Проверьте список.');
    }
    if (value.isNotEmpty &&
        (value.length != 10 ||
            DateTime.tryParse('${value}T00:00:00Z')
                    ?.toIso8601String()
                    .substring(0, 10) !=
                value)) {
      throw ArgumentError.value(value, 'due', 'Некорректная дата');
    }
    return _set('due', value);
  }

  void Function() _set(String field, String value) {
    final old = task[field];
    final next = value.isEmpty ? null : value;
    final had = task.containsKey(field);
    task[field] = next;
    return () {
      if (task[field] != next) return;
      if (had) {
        task[field] = old;
      } else {
        task.remove(field);
      }
    };
  }
}
