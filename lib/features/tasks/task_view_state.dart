import '../../data/vector_document.dart';
import '../../domain/task_center.dart';

/// Local preferences of one working tab. Never exported with project data.
class TaskViewState {
  TaskViewState();
  TaskViewState.read(JsonObject data) {
    T readEnum<T extends Enum>(List<T> values, String key) =>
        values.where((e) => e.name == data[key]).firstOrNull ?? values.first;
    String? text(String key) =>
        data[key] is String ? data[key] as String : null;
    owner = readEnum(TaskOwner.values, 'owner');
    period = readEnum(TaskWindow.values, 'period');
    grouping = readEnum(TaskGrouping.values, 'grouping');
    source = text('source');
    person = text('person');
    if (const ['high', 'med', 'low', ''].contains(data['priority'])) {
      priority = text('priority');
    }
    query = text('query') ?? '';
    target = text('target') ?? 'personal';
    expanded = data['expanded'] == true;
    tiles = data['tiles'] == true;
    final y = data['scroll'];
    if (y is num && y.isFinite && y > 0) scroll = y.toDouble();
    if (data['folded'] case final List groups) {
      for (final entry in groups) {
        if (entry case [String name, String id]) {
          final by = TaskGrouping.values
              .where((g) => g.name == name)
              .firstOrNull;
          if (by != null) folded.add((by, id));
        }
      }
    }
  }

  bool tiles = false;
  double scroll = 0;
  TaskOwner owner = TaskOwner.mine;
  TaskWindow period = TaskWindow.active;
  TaskGrouping grouping = TaskGrouping.date;
  String? source, priority, person;
  String target = 'personal', query = '', draft = '';
  bool expanded = false;
  final folded = <(TaskGrouping, String)>{};

  int get filters => [source, priority, person].whereType<String>().length;

  // A new task under composition stays in memory. Never turn it into a task
  // or put its text into the saved view preferences.
  JsonObject encode() => {
    if (tiles) 'tiles': true,
    if (owner != TaskOwner.mine) 'owner': owner.name,
    if (period != TaskWindow.active) 'period': period.name,
    if (grouping != TaskGrouping.date) 'grouping': grouping.name,
    if (source != null) 'source': source,
    if (person != null) 'person': person,
    if (priority != null) 'priority': priority,
    if (query.isNotEmpty) 'query': query,
    if (target != 'personal') 'target': target,
    if (expanded) 'expanded': true,
    if (scroll > 0) 'scroll': scroll,
    if (folded.isNotEmpty)
      'folded': [
        for (final (by, id) in folded) [by.name, id],
      ],
  };
}
