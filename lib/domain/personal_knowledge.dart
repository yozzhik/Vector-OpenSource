import '../data/vector_document.dart';
import 'task_center.dart';

/// Workspace-owned documents. No project, exported project package, index or
/// per-tab preference contains the personal document body.
class PersonalKnowledge {
  PersonalKnowledge(this.source) : space = source.data['activeWs'];
  final VectorDocument source;
  final Object? space;
  static const field = 'personalKnowledge';
  JsonObject get _data => source.data;
  bool get readable =>
      _data['activeWs'] == space &&
      (_data['members'] as List)
              .whereType<Map>()
              .where(
                (m) =>
                    m['id'] == 'me' &&
                    m['hidden'] != true &&
                    m['archived'] != true,
              )
              .length ==
          1 &&
      (_data[field] == null || _data[field] is List);
  bool get writable => readable && TaskActionTarget.canWriteWorkspace(_data);
  Iterable<JsonObject> get rows => !readable
      ? const []
      : ((_data[field] as List?) ?? const []).whereType<JsonObject>().where(
          (r) =>
              r['owner'] == 'me' &&
              r['archived'] != true &&
              r['hidden'] != true &&
              r['id'] is String,
        );
  JsonObject? resolve(Object? id) =>
      rows.where((r) => r['id'] == id).singleOrNull;
  bool editable(JsonObject row) =>
      writable &&
      identical(resolve(row['id']), row) &&
      row['readOnly'] != true &&
      row['readonly'] != true;
  void add(JsonObject item) {
    if (!writable ||
        item['owner'] != 'me' ||
        rows.any((n) => n['id'] == item['id'])) {
      throw StateError('Запись недоступна');
    }
    ((_data[field] ??= <dynamic>[]) as List).add(item);
  }
}
