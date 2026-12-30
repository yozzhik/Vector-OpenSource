part of 'task_source.dart';

enum ChatGroup { matched, skipped, handled }

class ChatCheck {
  ChatCheck._(this.message, this.group, this.reason, this._item);
  final JsonObject message;
  final ChatGroup group;
  final String reason;
  final JsonObject _item;
}

/// Detached, bounded review. Selection changes in the dialog never run the
/// matcher. The only persisted objects are normal #73 queue items.
class ChatBatch {
  static const limit = 100;
  final ChatProposals _queue;
  final String marker;
  late final List<ChatCheck> rows;

  ChatBatch._(this._queue, JsonObject current, Iterable<JsonObject> selection)
    : marker = _queue.enabled ? _queue.marker : '' {
    if (!_queue.readable(current) || !_queue.enabled) {
      throw StateError('Чат или правило недоступны.');
    }
    final chosen = selection.take(limit + 1).toList();
    if (chosen.isEmpty || chosen.length > limit) {
      throw StateError('Выберите от 1 до $limit сообщений.');
    }

    // One membership/ambiguity check by ID per explicit review or commit,
    // never a log scan per selected row. Inspect text only in the selection.
    final ids = <String>{};
    for (final m in chosen) {
      if (m['room'] != _queue.room ||
          m['author'] == 'me' ||
          ['id', 'author'].any((k) => m[k] is! String || m[k].trim().isEmpty) ||
          m['text'] is! String ||
          m['at'] is! int ||
          (m['at'] as int).abs() > 8640000000000000 ||
          !ids.add(m['id'])) {
        throw StateError('Выберите разные входящие сообщения одного проекта.');
      }
    }
    final live = <String, JsonObject>{};
    for (final m in (current['chat'] as List).whereType<JsonObject>()) {
      if (m['room'] != _queue.room || !ids.contains(m['id'])) continue;
      if (live.containsKey(m['id'])) {
        throw StateError('Повторяется ID сообщения. Обновите выбор.');
      }
      live[m['id']] = m;
    }
    final linked = _queue._linked;
    final states = {
      for (final item in _queue.items) item['messageId']: item['state'],
    };
    ChatCheck check(JsonObject message) {
      final id = message['id'];
      if (!identical(live[id], message)) {
        throw StateError('Сообщение изменилось или удалено. Обновите выбор.');
      }
      if (linked.contains(id) || states.containsKey(id)) {
        final reason = linked.contains(id)
            ? 'Есть связь с задачей'
            : switch (states[id]) {
                'dismissed' => 'Отклонено',
                'later' => 'Отложено',
                'new' => 'Уже в очереди',
                _ => 'Есть сохранённое решение',
              };
        return ChatCheck._(message, ChatGroup.handled, reason, const {});
      }
      final text = message['text'] as String;
      if (!ChatProposals.accepts(marker, text)) {
        return ChatCheck._(
          message,
          ChatGroup.skipped,
          text.startsWith(marker)
              ? 'После маркера нужны пробел или перенос и текст'
              : 'Нет $marker в начале',
          const {},
        );
      }
      return ChatCheck._(message, ChatGroup.matched, 'Начинается с $marker', {
        'messageId': id,
        'author': message['author'],
        'at': message['at'],
        'revision': _revision(text),
        'marker': marker,
        'state': 'new',
      });
    }

    rows = List.unmodifiable(chosen.map(check));
  }

  /// Refuse a stale review as a whole. A retry through preview then shows
  /// previously processed messages separately from the remaining matches.
  void Function() apply(JsonObject current, Set<ChatCheck> selected) {
    final chosen = rows.where(selected.contains).toList();
    if (chosen.isEmpty ||
        chosen.length != selected.length ||
        chosen.any((r) => r.group != ChatGroup.matched)) {
      throw StateError('Отметьте совпадения из текущего просмотра.');
    }
    final fresh = _queue.preview(current, chosen.map((row) => row.message));
    for (var i = 0; i < chosen.length; i++) {
      final item = fresh.rows[i];
      if (item.group != ChatGroup.matched ||
          chosen[i]._item.entries.any((e) => item._item[e.key] != e.value)) {
        throw StateError(
          'Правило, сообщения или очередь изменились. Проверьте выбор заново.',
        );
      }
    }
    return _queue._prepend(chosen);
  }
}
