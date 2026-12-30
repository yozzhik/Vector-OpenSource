import '../data/vector_document.dart';
import 'ideas.dart';
import 'proposal_rule.dart';
export 'proposal_rule.dart' show textRevision;

part 'chat_source.dart';
part 'chat_proposals.dart';
part 'chat_batch.dart';

/// All drafts use the same review format and writer. Only addressing
/// the source and storing its slot differ.
abstract interface class TaskSource {
  String get text;
  Object? get slot;
  Map<String, JsonObject?> indexTasks();
  void check(JsonObject current);
  void Function() attach(
    JsonObject current,
    List<JsonObject> tasks,
    Object slot,
  );
}

class IdeaSource implements TaskSource {
  IdeaSource(this.inbox, this.index, {this.proposal}) {
    final raw = inbox.entries[index];
    if (raw is! String || raw.trim().isEmpty) {
      throw StateError('Сначала заполните мысль.');
    }
    text = raw;
  }
  final IdeaInbox inbox;
  final JsonObject? proposal;
  String get draftText => proposal == null
      ? text
      : text.substring((proposal!['marker'] as String).length).trimLeft();
  final int index;
  @override
  late final String text;
  @override
  Object? get slot => inbox.slotAt(index);
  @override
  Map<String, JsonObject?> indexTasks() => inbox.indexTasks();
  @override
  void check(JsonObject current) {
    inbox.checkCurrent(current, index);
    if (proposal != null && inbox.proposals.resolveIndex(proposal!) != index) {
      throw StateError('Предложение изменилось или уже разобрано.');
    }
    if (inbox.entries[index] != text) {
      throw StateError('Текст мысли изменился. Откройте её заново.');
    }
  }

  @override
  void Function() attach(
    JsonObject current,
    List<JsonObject> tasks,
    Object slot,
  ) => inbox.linkTasks(current, index, tasks, slot);
}

/// Stable UTF-16 revision guard. Computed on explicit selection / reveal only.
/// Never persist surrounding draft text or search by matching words.
String _revision(String body) => textRevision(body);

class NoteQuote {
  const NoteQuote._(
    this.projectId,
    this.noteId,
    this.title,
    this.start,
    this.text,
    this.revision,
  );
  final String projectId, noteId, title, text, revision;
  final int start;
  int get end => start + text.length;

  static NoteQuote? read(Map row) {
    if (row['projectId'] is! String ||
        row['noteId'] is! String ||
        row['title'] is! String ||
        row['quote'] is! String ||
        row['quote'] == '' ||
        row['start'] is! int ||
        row['start'] < 0 ||
        row['revision'] is! String) {
      return null;
    }
    return NoteQuote._(
      row['projectId'],
      row['noteId'],
      row['title'],
      row['start'],
      row['quote'],
      row['revision'],
    );
  }

  JsonObject toJson() => {
    'projectId': projectId,
    'noteId': noteId,
    'title': title,
    'quote': text,
    'start': start,
    'revision': revision,
  };

  bool matches(String body) =>
      start <= body.length &&
      text.length <= body.length - start &&
      body.startsWith(text, start) &&
      _revision(body) == revision;

  JsonObject? resolve(JsonObject data) {
    final project = (data['projects'] as List)
        .whereType<JsonObject>()
        .where((p) => p['id'] == projectId)
        .singleOrNull;
    if (project == null ||
        project['hidden'] == true ||
        project['archived'] == true ||
        project['notes'] is! List) {
      return null;
    }
    return (project['notes'] as List)
        .whereType<JsonObject>()
        .where((n) => n['id'] == noteId)
        .singleOrNull;
  }

  static NoteQuote? forTask(JsonObject data, JsonObject task) {
    final links = data['noteTaskLinks'];
    final row = _taskRecord(links, task);
    return row == null ? null : read(row);
  }
}

class NoteSource extends QuoteSource {
  NoteSource(
    this._data,
    JsonObject project,
    this._note,
    String body,
    int start,
    int end,
  ) : _space = _data['activeWs'],
      _savedBody = _note['body'],
      draftOnly = body != _note['body'] {
    if (start < 0 ||
        end > body.length ||
        start >= end ||
        body.substring(start, end).trim().isEmpty) {
      throw StateError('Выделите текст заметки.');
    }
    if (project['id'] is! String ||
        project['id'] == '' ||
        _note['id'] is! String ||
        _note['id'] == '') {
      throw StateError('Заметка недоступна.');
    }
    quote = NoteQuote._(
      project['id'],
      _note['id'],
      _note['title']?.toString() ?? 'Без названия',
      start,
      body.substring(start, end),
      _revision(body),
    );
    check(_data);
  }
  @override
  final JsonObject _data;
  final JsonObject _note;
  final Object? _space, _savedBody;
  late final NoteQuote quote;
  @override
  String get text => quote.text;
  final bool draftOnly;

  // A new revision may contain a different occurrence of the same words.
  // Warn on review, but never silently reuse the earlier links.
  late final bool earlierVersion =
      slot == null &&
      _links.whereType<Map>().any(
        (row) =>
            row['projectId'] == quote.projectId &&
            row['noteId'] == quote.noteId &&
            row['quote'] == text &&
            row['revision'] != quote.revision,
      );

  @override
  String get _field => 'noteTaskLinks';
  @override
  JsonObject _address() => quote.toJson();
  @override
  bool _matches(Map row) =>
      row['projectId'] == quote.projectId &&
      row['noteId'] == quote.noteId &&
      row['start'] == quote.start &&
      row['revision'] == quote.revision &&
      row['quote'] == text;

  @override
  void check(JsonObject current) {
    if (!identical(current, _data) ||
        current['activeWs'] != _space ||
        !identical(quote.resolve(current), _note) ||
        _note['body'] != _savedBody) {
      throw StateError(
        'Источник изменился или удалён. Проверьте выделение заново.',
      );
    }
  }
}

Map? _taskRecord(Object? links, JsonObject task) {
  final id = task['id'];
  if (links is! List || id is! String || id.isEmpty) return null;
  Map? found;
  for (final row in links.whereType<Map>()) {
    final slot = row['review'];
    final count = slot == id
        ? 1
        : slot is Map && slot['items'] is List
        ? (slot['items'] as List)
              .whereType<Map>()
              .where((item) => item['taskId'] == id)
              .length
        : 0;
    if (count == 0) continue;
    if (found != null || count != 1) return null;
    found = row;
  }
  return found;
}

/// A quote and its review are one atomic change, irrespective of the surface.
abstract class QuoteSource implements TaskSource {
  JsonObject get _data;
  String get _field;
  JsonObject _address();
  bool _matches(Map row);
  List get _links {
    final rows = _data[_field];
    if (rows != null && rows is! List) {
      throw StateError('Повреждены связи с задачами.');
    }
    return rows as List? ?? const [];
  }

  Map? get _record {
    Map? found;
    for (final row in _links.whereType<Map>()) {
      if (!_matches(row)) continue;
      if (found != null || row['review'] == null) {
        throw StateError('Неоднозначная связь с фрагментом.');
      }
      found = row;
    }
    return found;
  }

  @override
  Object? get slot => _record?['review'];
  @override
  Map<String, JsonObject?> indexTasks() => indexDraftTasks(_data);
  @override
  void Function() attach(
    JsonObject current,
    List<JsonObject> tasks,
    Object slot,
  ) {
    check(current);
    final old = _record;
    final next = List<dynamic>.of(_links);
    final row = {..._address(), 'review': slot};
    if (old == null) {
      next.add(row);
    } else {
      next[next.indexOf(old)] = row;
    }
    return attachTaskLinks(current, tasks, _field, next);
  }
}
