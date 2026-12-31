import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:isolate';
import 'dart:math';
import 'dart:typed_data';

import 'package:crypto/crypto.dart';

import '../domain/task_center.dart';
import '../domain/task_list_target.dart';
import '../domain/event_access.dart';
import 'event_draft.dart';
import 'vector_document.dart';
import 'windows_draft_protection.dart';

// Capture only bytes and operation, never the store, file lock or UI zone.
Future<Uint8List> _protect(Uint8List data, bool seal) =>
    Isolate.run(() => protectDrafts(data, seal: seal));

enum DraftStatus { pending, saved, memoryOnly, failed }

enum DraftKind {
  idea,
  home,
  personal,
  note,
  diary,
  newEvent,
  eventEdit,
  subtask,
  projectTask,
}

extension EventDraftKind on DraftKind {
  bool get isEvent => this == DraftKind.newEvent || this == DraftKind.eventEdit;
}

typedef DraftTarget = ({
  DraftKind kind,
  String? project,
  String? id,
  String? child,
  String? origin,
});

DraftTarget draftTarget(
  DraftKind kind, {
  String? project,
  String? id,
  String? child,
  String? origin,
}) => (kind: kind, project: project, id: id, child: child, origin: origin);

class LocalDraft {
  LocalDraft._(this._data);
  final JsonObject _data;
  String get text => _data['text'];
  String? get title => _data['title'];
  bool get toProject => _data['toProject'] == true;
  String? get priority => _data['priority'];
  String? get due => _data['due'];
  int get offset => _data['offset'];
  int? get anchor => _data['anchor'];
  String? get taskId => _data['taskId'];
  JsonObject? get bindings => _data['bindings'];
  int get time => _data['time'];
  String get space => _data['space'];
  DraftTarget get target => draftTarget(
    DraftKind.values.byName(_data['kind']),
    project: _data['project'],
    id: _data['id'],
    child: _data['child'],
    origin: _data['origin'],
  );
  EventDraft? get event => EventDraft.read(_data['event']);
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

  bool allowsProjectTask(DraftTarget t) =>
      t.kind == DraftKind.projectTask && _allowed(t);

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
      case DraftKind.projectTask:
        final stage = t.id;
        if (p == null || stage == null || stage.isEmpty || t.origin != null) {
          return false;
        }
        if (stage == 'all') return t.child == null;
        if (p['stagesOn'] != true) return false;
        if (stage != 'none') {
          final row = _one(p['stages'], 'id', stage);
          if (row == null || _locked(row)) return false;
        }
        if (t.child == null) return true;
        final group = _one(p['groups'], 'id', t.child);
        return t.child!.isNotEmpty &&
            group != null &&
            !_locked(group) &&
            (group['stageId'] ?? 'none') == stage;
      case DraftKind.newEvent:
      case DraftKind.eventEdit:
        final id = t.id, rows = data['events'];
        if (id == null || id.isEmpty || rows is! List || t.child != null) {
          return false;
        }
        final matches = rows.whereType<JsonObject>().where(
          (row) => row['id'] == id,
        );
        if (t.kind == DraftKind.newEvent) {
          return matches.isEmpty &&
              RegExp(r'^ev\d+_\d+$').hasMatch(id) &&
              canEditEvent(data, null, t.origin, t.project);
        }
        final row = matches.singleOrNull;
        return row != null &&
            row['taskPlan'] == null &&
            canEditEvent(data, row, t.origin, t.project);
      case DraftKind.note:
        final n = _one(p?['notes'], 'id', t.id);
        return p != null &&
            t.id?.isNotEmpty == true &&
            n != null &&
            !_locked(n) &&
            _folderAllowed(p, n['folderId']);
      case DraftKind.diary:
        final rows = data['diaryNotes'];
        if (t.id == null ||
            t.project != null ||
            (rows != null && rows is! List)) {
          return false;
        }
        final parsed = DateTime.tryParse('${t.id}T00:00:00Z');
        if (parsed == null ||
            parsed.toIso8601String().split('T').first != t.id) {
          return false;
        }
        final days = _days(t);
        if (days.isNotEmpty &&
            (days.length != 1 ||
                _locked(days.first) ||
                days.first['body'] is! String)) {
          return false;
        }
        if (t.child == null) return true;
        final parent = days.singleOrNull;
        if (parent != null &&
            (parent['id'] is! String || (parent['id'] as String).isEmpty)) {
          return false;
        }
        final notes = parent?['extraNotes'] ?? const [];
        if (notes is! List) return false;
        final ids = <String>{};
        for (final n in notes) {
          if (n is! JsonObject ||
              n['id'] is! String ||
              (n['id'] as String).isEmpty ||
              !ids.add(n['id']) ||
              n['title'] is! String ||
              n['body'] is! String) {
            return false;
          }
          if (n['id'] == t.child && (_locked(n) || n['ownerId'] != 'me')) {
            return false;
          }
        }
        // Only a locally allocated, not-yet-committed ID may be missing.
        return ids.contains(t.child) ||
            RegExp(r'^note:\d+:\d+$').hasMatch(t.child!);
      case DraftKind.idea:
        return _folderAllowed(p, t.id);
      case DraftKind.subtask:
        final task = _one(data['tasks'], 'id', t.id);
        return task != null &&
            !_locked(task) &&
            t.child == null &&
            task['list'] == t.origin &&
            task['projectId'] == t.project &&
            TaskListTarget(data, task).current(data);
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

  String _version(DraftTarget t, {bool emptyDay = false}) {
    final p = _one(_data['projects'], 'id', t.project);
    if (t.kind.isEvent) {
      final original = _one(_data['events'], 'id', t.id);
      return _hash([
        t.kind.name,
        t.id,
        original,
        _one(_data['workspaces'], 'id', _data['activeWs'])?['created'],
        _one(_data['members'], 'id', 'me')?['created'],
        for (final id in [t.project, t.origin, original?['projectId']]) ...[
          id,
          if (id != null) _one(_data['projects'], 'id', id)?['created'],
        ],
      ]);
    }
    final parent = switch (t.kind) {
      DraftKind.note => _one(p?['notes'], 'id', t.id),
      DraftKind.subtask => _one(_data['tasks'], 'id', t.id),
      DraftKind.diary => _days(t).singleOrNull,
      _ => null,
    };
    final row = t.child == null
        ? parent
        : _one(parent?['extraNotes'], 'id', t.child);
    return _hash([
      if (t.kind == DraftKind.projectTask) ...[
        t.kind.name,
        t.project,
        t.id,
        t.child,
        _one(p?['stages'], 'id', t.id)?['created'],
        if (t.child != null) _one(p?['groups'], 'id', t.child)?['created'],
      ],
      if (t.child != null) ...[
        t.id,
        t.child,
        emptyDay ? null : parent?['id'],
        emptyDay ? null : parent?['created'],
      ],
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
        if (t.kind == DraftKind.subtask) ...[
          row['list'],
          row['projectId'],
          row['subs'],
        ],
      ],
    ]);
  }

  // A second editor on the same day can be touched before the first
  // write reaches disk. Keep the primary entry's original fingerprint
  // and distinguish a genuinely empty day from a replacement document.
  String? _dayBase(DraftTarget t) {
    if (t.kind != DraftKind.diary) return null;
    for (final item in _items.values) {
      if (_live.contains(item._slot) &&
          item.space == _data['activeWs'] &&
          item.target.kind == DraftKind.diary &&
          item.target.id == t.id) {
        return item._data['dayBase'] ??
            _version(draftTarget(DraftKind.diary, id: t.id));
      }
    }
    return _version(draftTarget(DraftKind.diary, id: t.id));
  }

  // Capture fingerprints at the same instant as WorkspaceStore's snapshot.
  // If the user keeps typing during I/O, their next checkpoint must be
  // compared to the version that actually landed, never to newer edits.
  void Function() diaryCommit() {
    final versions = <String, (String, String)>{};
    final adopted = <LocalDraft>[];
    for (final item in _items.values) {
      final t = item.target;
      if (item._data.containsKey('beforeCreation') && _valid(item)) {
        adopted.add(item);
      }
      if (t.kind == DraftKind.diary &&
          _live.contains(item._slot) &&
          _allowed(t)) {
        versions[item._slot] = (
          _version(t),
          _version(draftTarget(DraftKind.diary, id: t.id)),
        );
      }
    }
    return () {
      var changed = false;
      for (final item in adopted) {
        item._data.remove('beforeCreation');
        changed = true;
      }
      for (final entry in versions.entries) {
        final item = _items[entry.key];
        if (item == null ||
            !_live.contains(entry.key) ||
            item.space != _data['activeWs']) {
          continue;
        }
        item._data['version'] = entry.value.$1;
        item._data['dayBase'] = entry.value.$2;
        item._data['emptyDay'] = false;
        changed = true;
      }
      if (changed) _change();
    };
  }

  bool _fresh(LocalDraft item) =>
      item.time <= _now && _now - item.time < lifetime.inMilliseconds;
  bool _valid(LocalDraft item) =>
      item.space == _data['activeWs'] &&
      (!item.target.kind.isEvent || item.event != null && item.title != null) &&
      _fresh(item) &&
      _allowed(item.target) &&
      item._data['version'] == _version(item.target) &&
      !_alreadyWritten(item);

  bool _alreadyWritten(LocalDraft item) {
    final t = item.target;
    if (t.kind == DraftKind.projectTask) {
      // The document and the protected book commit independently. A crash
      // between the two must never offer a submitted task a second time.
      final id = item.taskId;
      return id == null ||
          !RegExp(r'^t\d+_\d+$').hasMatch(id) ||
          (_data['tasks'] as List).any((row) => row['id'] == id);
    }
    if (t.kind != DraftKind.diary) return false;
    final parent = _days(t).singleOrNull;
    final row = t.child == null
        ? parent
        : _one(parent?['extraNotes'], 'id', t.child);
    if (row == null &&
        item.text.trim().isEmpty &&
        (item.title ?? '').trim().isEmpty) {
      return true;
    }
    return row != null &&
        row['body'] == item.text &&
        (t.child == null || row['title'] == item.title);
  }

  // Restoring one of several new entries creates the day. Only advance
  // siblings which were verified against that exact empty day just before
  // creation. A replaced, hidden or already existing ID is never adopted.
  void Function() creatingDay(String day) {
    final siblings = _items.values
        .where(
          (item) =>
              !_live.contains(item._slot) &&
              item.target.kind == DraftKind.diary &&
              item.target.id == day &&
              item.target.child != null &&
              _valid(item),
        )
        .toList();
    return () {
      for (final item in siblings) {
        final t = item.target;
        final row = _days(t).singleOrNull;
        if (row?['id'] == 'day:me:$day' &&
            _allowed(t) &&
            _one(row?['extraNotes'], 'id', t.child) == null) {
          // A second interruption can occur before the new parent commits.
          // Keep the original fingerprint only across this write window.
          item._data['beforeCreation'] = item._data['version'];
          item._data['version'] = _version(t);
          item._data['dayBase'] = _version(
            draftTarget(DraftKind.diary, id: day),
          );
          item._data['emptyDay'] = false;
        }
      }
    };
  }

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
          if (row.containsKey('beforeCreation') &&
              item.target.kind == DraftKind.diary &&
              item.target.child != null &&
              item.space == _data['activeWs'] &&
              _allowed(item.target)) {
            final original = row.remove('beforeCreation');
            if (_days(item.target).isEmpty) {
              row['version'] = original;
              row['dayBase'] = _version(
                draftTarget(DraftKind.diary, id: item.target.id),
              );
              row['emptyDay'] = true;
            }
          }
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

  Iterable<LocalDraft> get pendingEvents sync* {
    for (final item in _items.values.toList().reversed) {
      if (!_live.contains(item._slot) &&
          item.target.kind.isEvent &&
          _valid(item)) {
        yield item;
      }
    }
  }

  /// A dismissed form remains an offer, never a document mutation.
  void parkProjectTask(Object owner) {
    if (_closed || _resetting) return;
    final item = _items[_owners[owner]];
    if (item == null || item.target.kind != DraftKind.projectTask) return;
    _live.remove(item._slot);
    _owners[owner] = null;
    _events.add(null);
  }

  void parkEvent(Object owner) {
    if (_closed || _resetting) return;
    final item = _items[_owners[owner]];
    if (item == null || !item.target.kind.isEvent) return;
    _live.remove(item._slot);
    _owners[owner] = null;
    if (!_valid(item)) {
      _items.remove(item._slot);
      _change();
    } else {
      _events.add(null);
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
    int? anchor,
    String? taskId,
    JsonObject? bindings,
    EventDraft? event,
  }) {
    if (!_allowed(target) ||
        (target.kind.isEvent && (title == null || event == null))) {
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
    final base = _dayBase(target);
    final emptyDay =
        base != null &&
        (_days(target).isEmpty ||
            _items.values.any(
              (i) =>
                  _live.contains(i._slot) &&
                  i.space == _data['activeWs'] &&
                  i.target.id == target.id &&
                  i._data['emptyDay'] == true,
            ));
    final item = LocalDraft._({
      'space': _data['activeWs'],
      'slot': slot,
      'kind': target.kind.name,
      'project': target.project,
      'id': target.id,
      'child': target.child,
      'origin': ?target.origin,
      'event': ?event?.encode(),
      'time': _now,
      'dayBase': ?base,
      if (emptyDay) 'emptyDay': true,
      'version': same
          ? last._data['version']
          : target.child == null && base != null
          ? base
          : _version(target, emptyDay: emptyDay),
      'text': text,
      'offset': offset,
      'anchor': ?anchor,
      'taskId': ?taskId,
      'bindings': ?bindings,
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
    // The field paints its own text. Other views only need transitions
    // between missing, pending, saved and failed, not each keystroke.
    _change(
      notify:
          target.kind != DraftKind.projectTask ||
          !same ||
          _disk == _revision ||
          _error,
    );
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

  void _change({bool notify = true}) {
    _revision++;
    if (notify) _events.add(null);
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

  /// Exit, update and workspace switches must not silently abandon unsaved
  /// project input or a pending removal of its last protected copy.
  Future<void> flushForExit() async {
    await flush();
    if (_disk != _revision || _error && _items.isNotEmpty) {
      throw const FileSystemException(
        'Не удалось записать локальные черновики. Повторите сохранение.',
      );
    }
  }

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
