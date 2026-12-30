import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:isolate';
import 'dart:math';
import 'dart:typed_data';

import 'package:crypto/crypto.dart';

import '../domain/task_center.dart';
import 'vector_document.dart';
import 'windows_draft_protection.dart';

// Capture only bytes and operation, never the store, file lock or UI zone.
Future<Uint8List> _protect(Uint8List data, bool seal) =>
    Isolate.run(() => protectDrafts(data, seal: seal));

enum DraftStatus { pending, saved, memoryOnly, failed }

enum DraftKind { idea, home, personal, note, diary }

typedef DraftTarget = ({DraftKind kind, String? project, String? id});

DraftTarget draftTarget(DraftKind kind, {String? project, String? id}) =>
    (kind: kind, project: project, id: id);

class LocalDraft {
  LocalDraft._(this._data);
  final JsonObject _data;
  String get text => _data['text'];
  String? get title => _data['title'];
  bool get toProject => _data['toProject'] == true;
  String? get priority => _data['priority'];
  String? get due => _data['due'];
  int get offset => _data['offset'];
  int get time => _data['time'];
  String get space => _data['space'];
  DraftTarget get target => draftTarget(
    DraftKind.values.byName(_data['kind']),
    project: _data['project'],
    id: _data['id'],
  );
  String get _slot => _data['slot'];
}

String _hash(Object? data) =>
    sha256.convert(utf8.encode(jsonEncode(data))).toString();

bool _locked(JsonObject row) => const [
  'archived',
  'hidden',
  'readOnly',
  'readonly',
].any((field) => row[field] == true);

JsonObject? _one(Object? rows, String key, Object? id) => rows is List
    ? rows.whereType<JsonObject>().where((row) => row[key] == id).singleOrNull
    : null;

/// A private, bounded write queue. Only a locked desktop profile owns a book.
/// Live inputs have distinct slots, even in two tabs on the same route.
/// Restored entries never become document edits merely by opening a page.
class DraftBook {
  DraftBook(this._file, this._current);
  final File _file;
  final VectorDocument Function() _current;
  final _items = <String, LocalDraft>{};
  final _owners = Expando<String>();
  final _live = <String>{};
  final _restoredNotes = Expando<LocalDraft>();
  final _failed = Expando<bool>();
  final _events = StreamController<void>.broadcast();
  Stream<void> get changes => _events.stream;
  static const lifetime = Duration(days: 7);
  static const maxBytes = 96 * 1024, maxCount = 24;
  static const _fileLimit = 3 * 1024 * 1024;
  final _zone = Zone.current;
  Future<void> _writing = Future.value();
  Timer? _timer;
  bool _closed = false, _resetting = false, _error = false;
  int _revision = 0, _disk = 0;
  JsonObject get _data => _current().data;
  int get _now => DateTime.now().millisecondsSinceEpoch;
  String get _profile => _hash(_file.absolute.path.toLowerCase());

  // Schema 1 has one local principal ("me"). Also require a unique live
  // workspace and project membership. Missing and ambiguous IDs fail closed.
  bool _folderAllowed(JsonObject? project, Object? id) {
    final seen = <String>{};
    while (id != null && id != '') {
      if (id is! String || !seen.add(id)) return false;
      final folder = _one(project?['labFolders'], 'id', id);
      if (folder == null || _locked(folder)) return false;
      id = folder['parentId'];
    }
    return true;
  }

  bool _allowed(DraftTarget t) {
    final data = _data, space = data['activeWs'];
    final ws = _one(data['workspaces'], 'id', space);
    final user = _one(data['members'], 'id', 'me');
    if (_closed ||
        _resetting ||
        space is! String ||
        space.isEmpty ||
        ws == null ||
        _locked(ws) ||
        user == null ||
        _locked(user) ||
        !TaskActionTarget.canWriteWorkspace(data)) {
      return false;
    }
    final p = _one(data['projects'], 'id', t.project);
    if (t.project != null &&
        (t.project!.isEmpty ||
            p == null ||
            _locked(p) ||
            p['members'] is! List ||
            !(p['members'] as List).contains('me'))) {
      return false;
    }
    switch (t.kind) {
      case DraftKind.note:
        final n = _one(p?['notes'], 'id', t.id);
        return p != null &&
            t.id?.isNotEmpty == true &&
            n != null &&
            !_locked(n) &&
            _folderAllowed(p, n['folderId']);
      case DraftKind.diary:
        final rows = data['diaryNotes'];
        if (t.id == null || (rows != null && rows is! List)) return false;
        final days = _days(t);
        return days.isEmpty ||
            days.length == 1 &&
                !_locked(days.first) &&
                days.first['body'] is String;
      case DraftKind.idea:
        return _folderAllowed(p, t.id);
      case DraftKind.home:
      case DraftKind.personal:
        return t.id == null && t.project == null;
    }
  }

  List<JsonObject> _days(DraftTarget t) =>
      (_data['diaryNotes'] as List? ?? const [])
          .whereType<JsonObject>()
          .where((row) => row['date'] == t.id && row['ownerId'] == 'me')
          .toList();

  String _version(DraftTarget t) {
    final p = _one(_data['projects'], 'id', t.project);
    final row = switch (t.kind) {
      DraftKind.note => _one(p?['notes'], 'id', t.id),
      DraftKind.diary => _days(t).singleOrNull,
      _ => null,
    };
    return _hash([
      _one(_data['workspaces'], 'id', _data['activeWs'])?['created'],
      p?['created'],
      _one(_data['members'], 'id', 'me')?['created'],
      if (row != null) ...[
        row['id'],
        row['created'],
        row['updated'],
        row['folderId'],
        row['title'],
        row['body'],
      ],
    ]);
  }

  bool _fresh(LocalDraft item) =>
      item.time <= _now && _now - item.time < lifetime.inMilliseconds;
  bool _valid(LocalDraft item) =>
      item.space == _data['activeWs'] &&
      _fresh(item) &&
      _allowed(item.target) &&
      item._data['version'] == _version(item.target);

  Future<void> load() async {
    try {
      final temp = File('${_file.path}.tmp');
      if (await temp.exists()) await temp.delete();
      if (!await _file.exists()) return;
      if (await _file.length() > _fileLimit) throw const FormatException();
      final bytes = await _file.readAsBytes();
      final raw = await _protect(bytes, false);
      final payload = jsonDecode(utf8.decode(raw));
      if (payload['schema'] != 1 ||
          payload['user'] != 'me' ||
          payload['profile'] != _profile) {
        throw const FormatException();
      }
      for (final row in (payload['items'] as List).take(maxCount)) {
        final item = LocalDraft._(row);
        if (utf8.encode(jsonEncode(row)).length <= maxBytes) {
          _items[item._slot] = item;
        }
      }
      prune();
    } catch (_) {
      // Unreadable protection or malformed data must never block startup.
      _items.clear();
      _error = true;
    }
  }

  void prune({bool switching = false}) {
    if (_closed || _resetting) return;
    if (switching) _live.clear();
    final count = _items.length;
    _items.removeWhere(
      (key, item) =>
          !_fresh(item) ||
          item.space == _data['activeWs'] &&
              (!_allowed(item.target) || !_live.contains(key) && !_valid(item)),
    );
    _live.retainAll(_items.keys);
    if (count != _items.length) _change();
  }

  Iterable<DraftTarget> get pending sync* {
    for (final item in _items.values.toList().reversed) {
      if (!_live.contains(item._slot) && _valid(item)) yield item.target;
    }
  }

  LocalDraft? offer(DraftTarget target) {
    for (final item in _items.values.toList().reversed) {
      final t = item.target;
      if (_live.contains(item._slot) ||
          t.kind != target.kind ||
          t.kind != DraftKind.idea && t != target) {
        continue;
      }
      if (_valid(item)) return item;
    }
    return null;
  }

  bool resume(Object owner, LocalDraft item) {
    if (!identical(_items[item._slot], item) ||
        _live.contains(item._slot) ||
        _items.containsKey(_owners[owner]) ||
        !_valid(item)) {
      return false;
    }
    if (item.target.kind == DraftKind.note) _restoredNotes[owner] = item;
    _owners[owner] = item._slot;
    _live.add(item._slot);
    _events.add(null);
    return true;
  }

  // The user can leave a restored editor open before saving it. Refuse a
  // second writer even when the target has not changed its update stamp.
  bool maySaveNote(Object owner) {
    final source = _restoredNotes[owner];
    return source == null || _valid(source);
  }

  void savedNote(Object owner, {required bool fresh}) {
    _restoredNotes[owner] = null;
    if (fresh) {
      finish(owner);
    } else {
      final row = _items[_owners[owner]];
      if (row != null && _allowed(row.target)) {
        row._data['version'] = _version(row.target);
        _change();
      }
    }
  }

  Future<bool> discard(LocalDraft item) async {
    if (!identical(_items[item._slot], item) ||
        _live.contains(item._slot) ||
        !_valid(item)) {
      return false;
    }
    _items.remove(item._slot);
    _change();
    await flush();
    if (_error && _valid(item)) {
      _items[item._slot] = item;
      _change();
      return false;
    }
    return true;
  }

  DraftStatus? status(Object owner) {
    if (_failed[owner] == true) return DraftStatus.memoryOnly;
    final item = _items[_owners[owner]];
    if (item == null || !_live.contains(item._slot)) return null;
    if (_error) return DraftStatus.failed;
    return _disk == _revision ? DraftStatus.saved : DraftStatus.pending;
  }

  void stage(
    Object owner,
    DraftTarget target,
    String text, {
    String? title,
    bool toProject = false,
    String? priority,
    String? due,
    int offset = -1,
  }) {
    if (!_allowed(target)) {
      finish(owner);
      return;
    }
    final slot = _owners[owner] ??= List.generate(
      4,
      (_) => Random.secure().nextInt(1 << 30),
    ).join('-');
    final last = _items[slot];
    final same =
        last != null &&
        last.space == _data['activeWs'] &&
        last.target == target;
    final item = LocalDraft._({
      'space': _data['activeWs'],
      'slot': slot,
      'kind': target.kind.name,
      'project': target.project,
      'id': target.id,
      'time': _now,
      'version': same ? last._data['version'] : _version(target),
      'text': text,
      'offset': offset,
      'title': title,
      'toProject': toProject,
      'priority': priority,
      'due': due,
    });
    if (text.length > maxBytes ||
        utf8.encode(jsonEncode(item._data)).length > maxBytes ||
        last == null && _items.length >= maxCount) {
      finish(owner);
      _failed[owner] = true;
      _events.add(null);
      return;
    }
    _failed[owner] = false;
    _items[slot] = item;
    _live.add(slot);
    _change();
  }

  void finish(Object owner, {String? matching}) {
    if (_closed || _resetting) return;
    if (_failed[owner] == true) {
      _failed[owner] = false;
      _events.add(null);
    }
    final slot = _owners[owner];
    final item = _items[slot];
    if (item == null || matching != null && item.text != matching) return;
    _items.remove(slot);
    _live.remove(slot);
    _change();
  }

  void _change() {
    _revision++;
    _events.add(null);
    // Throttle rather than debounce: long uninterrupted typing also gets
    // checkpoints. Only one snapshot may be in flight.
    _timer ??= _zone.createTimer(const Duration(milliseconds: 160), flush);
  }

  Future<void> flush() => _zone.run(() {
    _timer?.cancel();
    _timer = null;
    return _writing = _writing.then((_) async {
      final rev = _revision;
      if (_disk == rev || _closed) return;
      try {
        if (_items.isEmpty) {
          if (await _file.exists()) await _file.delete();
          final temp = File('${_file.path}.tmp');
          if (await temp.exists()) await temp.delete();
        } else {
          final payload = utf8.encode(
            jsonEncode({
              'schema': 1,
              'user': 'me',
              'profile': _profile,
              'items': _items.values.map((e) => e._data).toList(),
            }),
          );
          final bytes = await _protect(payload, true);
          final temp = File('${_file.path}.tmp');
          await temp.writeAsBytes(bytes, flush: true);
          await temp.rename(_file.path);
        }
        _disk = rev;
        _error = false;
      } catch (_) {
        _error = true;
      }
      _events.add(null);
    });
  });

  // Invalidate before replacing the workspace, even if an import reuses IDs.
  Future<void> reset([Future<void> Function()? commit]) async {
    final prior = Map.of(_items);
    final active = Set.of(_live);
    _resetting = true;
    try {
      _items.clear();
      _live.clear();
      _change();
      await flush();
      if (_error) {
        throw const FileSystemException('Не удалось удалить локальные копии');
      }
      await commit?.call();
    } catch (_) {
      // A failed import must not consume unsubmitted input.
      _items.addAll(prior);
      _live.addAll(active);
      _change();
      await flush();
      rethrow;
    } finally {
      _resetting = false;
    }
  }

  Future<void> close() async {
    await flush();
    _closed = true;
    _timer?.cancel();
    _items.clear();
    await _events.close();
  }
}
