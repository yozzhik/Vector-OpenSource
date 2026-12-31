import '../data/vector_document.dart';
import 'task_center.dart' show TaskActionTarget;

bool _writable(Map row) =>
    row['archived'] != true &&
    row['hidden'] != true &&
    row['readOnly'] != true &&
    row['readonly'] != true;

bool eventProjectAvailable(JsonObject data, Object? id) {
  if (id == null || id == '') return true;
  if (id is! String || data['projects'] is! List) return false;
  final p = (data['projects'] as List)
      .whereType<JsonObject>()
      .where((row) => row['id'] == id)
      .singleOrNull;
  return p != null &&
      _writable(p) &&
      p['members'] is List &&
      (p['members'] as List).contains('me');
}

/// Both sides of a transfer, plus the calendar the form was opened from,
/// must remain writable through the final asynchronous validation.
bool canEditEvent(
  JsonObject data,
  JsonObject? original,
  Object? origin,
  Object? target,
) {
  if (!TaskActionTarget.canWriteWorkspace(data) || !_writable(data)) {
    return false;
  }
  for (final field in ['members', 'workspaces']) {
    final rows = data[field];
    if (rows is! List) continue;
    final id = field == 'members' ? 'me' : data['activeWs'];
    final matching = rows.whereType<Map>().where((row) => row['id'] == id);
    if (matching.length != 1 || matching.any((row) => !_writable(row))) {
      return false;
    }
  }
  return (original == null || _writable(original)) &&
      eventProjectAvailable(data, origin) &&
      eventProjectAvailable(data, original?['projectId']) &&
      eventProjectAvailable(data, target);
}
