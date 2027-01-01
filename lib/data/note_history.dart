import 'vector_document.dart';

typedef TextRevision = ({String body, DateTime at, bool beforeRestore});

/// A session is scoped to one open editor. Only previous bodies are persisted.
/// A fresh session always checkpoints its starting text, including on restore.
class NoteHistory {
  static const field = 'localTextHistory';
  static const limit = 12;
  static const interval = Duration(minutes: 5);
  Object? _group;
  String? _lastBody;

  static List<TextRevision> entries(JsonObject note) {
    final raw = note[field];
    if (raw is! List) return const [];
    return [
      for (final item in raw.take(limit))
        if (item case {'body': final String body, 'at': final int at}
            when at >= 0 && at <= 8640000000000000)
          (
            body: body,
            at: DateTime.fromMillisecondsSinceEpoch(at),
            beforeRestore: item['restore'] == true,
          ),
    ];
  }

  /// Replace, never mutate an existing history list. The note and its
  /// checkpoint share a single WorkspaceStore commit and rollback.
  void Function() write(
    JsonObject note,
    String body, {
    String? title,
    bool restore = false,
    int? now,
  }) {
    final previous = note['body']?.toString() ?? '';
    if (previous == body && (title == null || note['title'] == title)) {
      return () {};
    }
    final at = now ?? DateTime.now().millisecondsSinceEpoch;
    final old = {
      for (final k in ['body', 'updated', field, if (title != null) 'title'])
        if (note.containsKey(k)) k: note[k],
    };
    final oldGroup = _group;
    final oldBody = _lastBody;
    final history = note[field];
    if (body != previous) {
      final continuing =
          !restore &&
          history is List &&
          history.isNotEmpty &&
          identical(_group, history) &&
          previous == _lastBody &&
          at >= history.first['at'] &&
          at - history.first['at'] < interval.inMilliseconds;
      if (!continuing) {
        final next = [
          <String, dynamic>{
            'at': at,
            'body': previous,
            if (restore) 'restore': true,
          },
          if (history is List) ...history.take(limit - 1),
        ];
        _group = note[field] = next;
      }
      _lastBody = body;
    }
    if (title != null) note['title'] = title;
    note['body'] = body;
    note['updated'] = at;
    final applied = note[field];
    return () {
      if (note['body'] != body ||
          note['updated'] != at ||
          !identical(note[field], applied)) {
        return;
      }
      for (final k in [
        'body',
        'updated',
        field,
        if (title != null && note['title'] == title) 'title',
      ]) {
        if (old.containsKey(k)) {
          note[k] = old[k];
        } else {
          note.remove(k);
        }
      }
      _group = oldGroup;
      _lastBody = oldBody;
    };
  }
}

/// Validate both the workspace and the exact objects viewed. An import can
/// legitimately reuse all three IDs without referring to this note.
class NoteHistoryReview {
  NoteHistoryReview(this.data, this.project, this.note)
    : space = data['activeWs'],
      projectId = project['id'],
      id = note['id'],
      body = note['body'],
      updated = note['updated'],
      history = note[NoteHistory.field];
  final JsonObject data, project, note;
  final Object? space, projectId, id, body, updated, history;

  bool current(JsonObject active) {
    bool unique(Object? rows, Object? id, JsonObject target) =>
        id is String &&
        id.isNotEmpty &&
        rows is List &&
        identical(
          rows.whereType<JsonObject>().where((x) => x['id'] == id).singleOrNull,
          target,
        );
    return identical(active, data) &&
        active['activeWs'] == space &&
        project['hidden'] != true &&
        project['archived'] != true &&
        note['hidden'] != true &&
        note['archived'] != true &&
        project['members'] is List &&
        (project['members'] as List).contains('me') &&
        unique(active['projects'], projectId, project) &&
        unique(project['notes'], id, note) &&
        note['body'] == body &&
        note['updated'] == updated &&
        identical(history, note[NoteHistory.field]);
  }
}

/// Keep only references to text and the previous immutable checkpoint list.
/// Undo can recover even the oldest entry evicted at the twelve-version cap.
class NoteRestore {
  NoteRestore(NoteHistoryReview before, String text)
    : _before = before,
      _revert = NoteHistory().write(before.note, text, restore: true),
      applied = NoteHistoryReview(before.data, before.project, before.note);

  final NoteHistoryReview _before, applied;
  final void Function() _revert;
  String get original => _before.body?.toString() ?? '';
  bool current(JsonObject data) => applied.current(data);
  void rollback() => _revert();

  void Function() undo(JsonObject data) {
    if (!current(data)) throw StateError('Версия изменилась');
    _revert();
    return () {
      if (!_before.current(data)) return;
      applied.note.addAll({
        'body': applied.body,
        'updated': applied.updated,
        NoteHistory.field: applied.history,
      });
    };
  }
}
