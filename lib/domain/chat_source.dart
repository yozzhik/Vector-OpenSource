part of 'task_source.dart';

/// Local rooms only. Never resolve a DM, a hidden room or a same-named
/// project. The project ID is also the room ID in schema 1.
bool canReadRoom(JsonObject data, String room) {
  if (room.trim().isEmpty || room.startsWith('dm:')) return false;
  final projects = (data['projects'] as List).whereType<JsonObject>().where(
    (p) => p['id'] == room,
  );
  final hidden = data['settings']?['hiddenSections'];
  if (room == 'general') {
    return projects.isEmpty && !(hidden is List && hidden.contains('chat'));
  }
  final p = projects.singleOrNull;
  return p != null &&
      p['hidden'] != true &&
      p['archived'] != true &&
      p['members'] is List &&
      (p['members'] as List).contains('me');
}

class ChatQuote {
  ChatQuote._(this._row);
  final Map _row;
  String get room => _row['room'];
  String get text => _row['quote'];
  int get start => _row['start'];

  static ChatQuote? forTask(JsonObject data, JsonObject task) {
    final row = _taskRecord(data['chatTaskLinks'], task);
    if (row == null ||
        (data['tasks'] as List)
                .whereType<Map>()
                .where((t) => t['id'] == task['id'])
                .singleOrNull ==
            null ||
        row['type'] != 'chat' ||
        [
          'space',
          'room',
          'messageId',
          'author',
          'quote',
          'revision',
        ].any((k) => row[k] is! String || row[k].trim().isEmpty) ||
        row['at'] is! int ||
        row['start'] is! int ||
        row['start'] < 0) {
      return null;
    }
    return ChatQuote._(row);
  }

  bool readable(JsonObject data) =>
      data['activeWs'] == _row['space'] && canReadRoom(data, room);

  String label(JsonObject data) {
    if (!readable(data)) return 'Чат недоступен';
    final title = room == 'general'
        ? 'Общий чат'
        : (data['projects'] as List).singleWhere(
            (p) => p['id'] == room,
          )['title'];
    final author = (data['members'] as List)
        .whereType<Map>()
        .where((m) => m['id'] == _row['author'])
        .singleOrNull;
    return '$title · ${author?['name'] ?? _row['author']}';
  }

  JsonObject? resolve(JsonObject data) {
    if (!readable(data)) return null;
    final m = (data['chat'] as List)
        .whereType<JsonObject>()
        .where((m) => m['room'] == room && m['id'] == _row['messageId'])
        .singleOrNull;
    final body = m?['text'];
    if (m == null ||
        m['author'] != _row['author'] ||
        m['at'] != _row['at'] ||
        body is! String ||
        start > body.length ||
        !body.startsWith(text, start) ||
        _revision(body) != _row['revision']) {
      return null;
    }
    return m;
  }
}

class ChatSource extends QuoteSource {
  ChatSource(
    this._data,
    this._message, {
    int start = 0,
    int? end,
    this.proposal,
  }) {
    final body = _message['text'];
    final space = _data['activeWs'];
    if (space is! String ||
        space.isEmpty ||
        body is! String ||
        ['id', 'room', 'author'].any(
          (key) => _message[key] is! String || _message[key].trim().isEmpty,
        ) ||
        _message['at'] is! int ||
        start < 0 ||
        (end ?? body.length) > body.length ||
        start >= (end ?? body.length) ||
        body.substring(start, end).trim().isEmpty) {
      throw StateError('Выберите текст доступного сообщения.');
    }
    quote = ChatQuote._({
      'type': 'chat',
      'space': space,
      'room': _message['room'],
      'messageId': _message['id'],
      'author': _message['author'],
      'at': _message['at'],
      'start': start,
      'quote': body.substring(start, end),
      'revision': _revision(body),
    });
    check(_data);
  }

  @override
  final JsonObject _data;
  final JsonObject _message;
  final JsonObject? proposal;
  late final ChatQuote quote;
  String get draftText => proposal == null
      ? text
      : text.substring((proposal!['marker'] as String).length).trimLeft();
  @override
  String get text => quote.text;
  @override
  String get _field => 'chatTaskLinks';
  @override
  JsonObject _address() => quote._row.cast<String, dynamic>();

  bool _sameMessage(Map row) =>
      row['type'] == 'chat' &&
      row['space'] == _data['activeWs'] &&
      row['room'] == quote.room &&
      row['messageId'] == _message['id'];

  @override
  bool _matches(Map row) =>
      _sameMessage(row) &&
      _address().entries.every((e) => row[e.key] == e.value);

  late final bool otherQuote =
      slot == null && _links.whereType<Map>().any(_sameMessage);

  // A project conversation must not be copied to another project's audience.
  bool allows(JsonObject project) =>
      (quote.room == 'general' || project['id'] == quote.room) &&
      project['id'] != 'general' &&
      canReadRoom(_data, project['id']);

  @override
  void check(JsonObject current) {
    if (!identical(current, _data) ||
        !identical(quote.resolve(current), _message)) {
      throw StateError(
        'Сообщение изменилось или недоступно. Проверьте источник заново.',
      );
    }
    final item = proposal;
    if (item != null) {
      final queue = ChatProposals(current, quote.room);
      if (quote.start != 0 ||
          text != _message['text'] ||
          !queue.matches(item, _message) ||
          !queue.items.contains(item) ||
          (item['state'] != 'new' && item['state'] != 'later') ||
          slot == null && _links.whereType<Map>().any(_sameMessage)) {
        throw StateError('Предложение уже разобрано или изменилось.');
      }
    }
  }
}
