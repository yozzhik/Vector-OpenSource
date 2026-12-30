part of 'task_source.dart';

/// A manual rule for one project chat. Only selected records are evaluated.
class ChatProposals extends LocalProposals {
  ChatProposals(JsonObject data, this.room) : super(data, 'chatProposals');
  final String room;
  static const markers = LocalProposals.markers;
  static bool accepts(String marker, String text) =>
      LocalProposals.accepts(marker, text);

  @override
  JsonObject get scope => {'room': room};
  @override
  bool get available =>
      (data['chatTaskLinks'] == null || data['chatTaskLinks'] is List) &&
      super.available;
  @override
  bool readable(JsonObject current) =>
      identical(current, data) &&
      space is String &&
      space != '' &&
      current['activeWs'] == space &&
      room != 'general' &&
      canReadRoom(current, room);

  // Manual drafts (including a fragment) also settle this message. Creating
  // tasks and recording that decision therefore share one atomic write.
  Set<Object?> get _linked => {
    for (final link
        in (data['chatTaskLinks'] as List? ?? const []).whereType<Map>())
      if (link['type'] == 'chat' &&
          link['space'] == space &&
          link['room'] == room)
        link['messageId'],
  };

  @override
  List<JsonObject> get pending {
    if (!available || rule == null) return const [];
    final linked = _linked;
    return [
      for (final item in items)
        if ((item['state'] == 'new' || item['state'] == 'later') &&
            !linked.contains(item['messageId']))
          item,
    ];
  }

  bool matches(JsonObject item, JsonObject message) =>
      available &&
      message['room'] == room &&
      item['messageId'] == message['id'] &&
      item['author'] == message['author'] &&
      message['author'] != 'me' &&
      item['at'] == message['at'] &&
      message['at'] is int &&
      (message['at'] as int).abs() <= 8640000000000000 &&
      message['text'] is String &&
      markers.contains(item['marker']) &&
      accepts(item['marker'], message['text']) &&
      item['revision'] == _revision(message['text']);

  JsonObject? resolve(JsonObject item) {
    if (!pending.contains(item)) return null;
    final m = (data['chat'] as List)
        .whereType<JsonObject>()
        .where((m) => m['room'] == room && m['id'] == item['messageId'])
        .singleOrNull;
    return m != null && matches(item, m) ? m : null;
  }

  void Function() submit(JsonObject message) {
    final row = preview(data, [message]).rows.single;
    if (row.group == ChatGroup.handled) {
      throw StateError('Это сообщение уже проверено. ${row.reason}.');
    }
    if (row.group != ChatGroup.matched) {
      throw StateError(
        'Нет совпадения. Нужны $marker в начале, пробел или перенос и текст.',
      );
    }
    return _prepend([row]);
  }

  void Function() _prepend(List<ChatCheck> rows) => replaceRule({
    ...rule!,
    'items': [for (final row in rows) row._item, ...rule!['items']],
  });

  ChatBatch preview(JsonObject current, Iterable<JsonObject> selection) =>
      ChatBatch._(this, current, selection);
}
