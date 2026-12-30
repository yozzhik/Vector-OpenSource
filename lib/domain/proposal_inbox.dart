import '../data/vector_document.dart';
import 'ideas.dart';
import 'proposal_rule.dart';
import 'task_source.dart';

typedef ProposalKey = (String space, String? room, String id);

/// A transient projection. Decisions and task receipts stay with the source.
class ProposalRow {
  ProposalRow._(this.queue, this.item, this.text, this.project);
  final LocalProposals queue;
  final JsonObject item;
  final String text;
  final String? project;
  String? get room =>
      queue is ChatProposals ? (queue as ChatProposals).room : null;
  ProposalKey get key => (
    queue.space as String,
    room,
    (room == null ? item['ideaId'] : item['messageId']) as String,
  );
  bool get later => item['state'] == 'later';
  String get title =>
      text.substring((item['marker'] as String).length).trimLeft();

  TaskSource source(JsonObject current) {
    final q = queue;
    if (q.readable(current) && q.available) {
      if (q is IdeaProposals) {
        final index = q.resolveIndex(item);
        if (index != null) {
          return IdeaSource(IdeaInbox(current), index, proposal: item)
            ..check(current);
        }
      } else if (q is ChatProposals && current['chat'] is List) {
        final message = q.resolve(item);
        if (message != null) {
          return ChatSource(current, message, proposal: item);
        }
      }
    }
    throw StateError('Источник изменился или недоступен. Обновите список.');
  }
}

class ProposalInbox {
  // Local chat appends entries. Rebuild on replacement, size or access changes.
  // Cache only positions, never message bodies. Writes still resolve by ID.
  List? _chat;
  int _size = 0;
  Object? _space;
  Set<String> _rooms = {};
  final _positions = <(String, String), int?>{};

  void _index(List chat, Object? space, Set<String> rooms) {
    if (identical(_chat, chat) &&
        _size == chat.length &&
        space == _space &&
        _rooms.length == rooms.length &&
        _rooms.containsAll(rooms)) {
      return;
    }
    _chat = chat;
    _size = chat.length;
    _space = space;
    _rooms = rooms;
    _positions.clear();
    if (rooms.isEmpty) return;
    for (var i = 0; i < chat.length; i++) {
      final m = chat[i];
      if (m is! JsonObject) continue;
      final room = m['room'];
      if (room is! String || !rooms.contains(room)) continue;
      final id = m['id'];
      if (id is String && id.trim().isNotEmpty) {
        _positions.update((room, id), (_) => null, ifAbsent: () => i);
      }
    }
  }

  List<ProposalRow> read(JsonObject data) {
    final ideas = IdeaProposals(data);
    if (!ideas.readable(data)) return const [];
    final rows = <ProposalRow>[
      for (final entry in ideas.resolved)
        ProposalRow._(ideas, entry.item, data['ideas'][entry.index], null),
    ];
    final rules = data['chatProposals'], chat = data['chat'];
    if (rules is! List || chat is! List) return rows;
    final rooms = <String, ChatProposals>{};
    for (final rule in rules.whereType<JsonObject>()) {
      final room = rule['room'];
      if (rule['space'] != ideas.space || room is! String) continue;
      final queue = ChatProposals(data, room);
      if (queue.available && queue.items.isNotEmpty) rooms[room] = queue;
    }
    _index(chat, ideas.space, rooms.keys.toSet());
    for (final queue in rooms.values) {
      final project = (data['projects'] as List)
          .whereType<JsonObject>()
          .singleWhere((p) => p['id'] == queue.room);
      final ids = <Object?>{}, duplicates = <Object?>{};
      for (final item in queue.items) {
        if (!ids.add(item['messageId'])) duplicates.add(item['messageId']);
      }
      for (final item in queue.pending) {
        final id = item['messageId'];
        if (id is! String || duplicates.contains(id)) continue;
        final index = _positions[(queue.room, id)];
        if (index == null) continue;
        final message = chat[index];
        if (message is! JsonObject ||
            message['room'] != queue.room ||
            message['id'] != id) {
          _chat = null;
          continue;
        }
        final author = message['author'];
        if (author is String &&
            author.trim().isNotEmpty &&
            queue.matches(item, message)) {
          rows.add(
            ProposalRow._(
              queue,
              item,
              message['text'],
              project['title']?.toString() ?? queue.room,
            ),
          );
        }
      }
    }
    return rows;
  }
}
