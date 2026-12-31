import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:isolate';

import 'attachment_history.dart';
import 'draft_book.dart';
import 'note_history.dart';
import 'project_package.dart';
import 'profile_paths.dart';
import 'vector_document.dart';

final _books = Expando<DraftBook>();

extension WorkspaceRecovery on WorkspaceStore {
  DraftBook? get recovery => _books[this];
}

/// One writer per directory. The OS releases the lock on process exit.
class WorkspaceStore {
  WorkspaceStore._(this.directory, this._lock);

  final Directory directory;
  final RandomAccessFile _lock;
  late VectorDocument document;
  // Window state belongs to this machine, never to an exported workspace.
  final Map<String, dynamic> localTabs = {};
  // Keep the entire write chain on the store's I/O zone, even when a
  // navigation callback runs in a short-lived UI zone with its own clock.
  final _ioZone = Zone.current;
  Future<void> _writingTabs = Future.value();
  int _tabRevision = 0;
  String? _savedTabs;

  Future<void> _readTabs() async {
    try {
      final file = _file('local-tabs.json');
      if (!await file.exists()) return;
      final raw = await file.readAsString();
      final value = jsonDecode(raw);
      if (value is Map<String, dynamic>) {
        localTabs.addAll(value);
        _savedTabs = raw;
      }
    } on FormatException {
      // Discard damaged UI preferences without blocking document recovery.
    } on FileSystemException {
      // The document itself can still be opened.
    }
  }

  Future<void> saveTabs() => _ioZone.run(() {
    if (_closed) return _writingTabs;
    final revision = ++_tabRevision;
    return _writingTabs = _writingTabs.then((_) async {
      // Rapid cycling can queue a number of changes during one disk write.
      if (revision != _tabRevision) return;
      final snapshot = jsonEncode(localTabs);
      if (snapshot == _savedTabs) return;
      try {
        await _replace(_file('local-tabs.json'), utf8.encode(snapshot));
        _savedTabs = snapshot;
      } on FileSystemException {
        // Retry on the next change. Preferences never block document saves.
      }
    });
  });

  Future<void> changeSidebar(void Function(Set<String>) edit) =>
      _changeView('sidebarHidden', () {
        final hidden = hiddenSidebar;
        edit(hidden);
        return hidden.toList();
      });

  // A personal view setting. Merge inside the same queue as navigation writes
  // so two open projects cannot overwrite each other's choice.
  Future<void> saveStageRail(String projectId, bool visible) =>
      _changeViews(() {
        final session = localTabs[document.data['activeWs'].toString()];
        final previous = session is Map ? session['stageRail'] : null;
        final horizontal = session is Map ? session['stageStrip'] : null;
        final ids = <String>{
          if (previous is List) ...previous.whereType<String>(),
        };
        visible ? ids.add(projectId) : ids.remove(projectId);
        // Legacy lists already imply a horizontal choice for every absent
        // project. New workspaces distinguish explicit choices from auto.
        final strips = <String>{
          if (horizontal is List) ...horizontal.whereType<String>(),
        };
        visible ? strips.remove(projectId) : strips.add(projectId);
        return {
          'stageRail': ids.toList(),
          if (previous is! List || horizontal is List)
            'stageStrip': strips.toList(),
        };
      });

  Future<void> saveTaskColumnRatio(double value) =>
      _changeView('taskColumnRatio', () => value);

  Future<void> saveAppearance(JsonObject value) =>
      _changeView('appearance', () => value);

  Future<void> saveTaskAppearance(JsonObject value) =>
      _changeView('taskAppearance', () => value);

  /// Explicit preferences require an acknowledged write. Serialize with
  /// autosaves, publish only on success and preserve navigation during I/O.
  Future<void> _changeView(String key, Object Function() next) =>
      _changeViews(() => {key: next()});

  Future<void> _changeViews(JsonObject Function() next) => _ioZone.run(() {
    if (_closed) throw StateError('Closed');
    final space = document.data['activeWs'].toString();
    final source = document;
    final write = _writingTabs.then((_) async {
      if (!identical(document, source) ||
          document.data['activeWs'].toString() != space) {
        throw StateError('Workspace changed');
      }
      final value = next();
      JsonObject session() => {
        if (localTabs[space] case final JsonObject saved) ...saved,
        ...value,
      };
      final snapshot = jsonEncode({...localTabs, space: session()});
      if (snapshot != _savedTabs) {
        await _replace(_file('local-tabs.json'), utf8.encode(snapshot));
        _savedTabs = snapshot;
      }
      localTabs[space] = session();
    });
    // Report failure to the control, keep subsequent tab saves operational.
    _writingTabs = write.catchError((Object _) {});
    return write;
  });

  String? _lastSaved;
  Future<void> _pending = Future.value();
  bool _closed = false;
  bool _fromBackup = false;
  int _revision = 0;
  int _failedWrites = 0;
  final _changes = StreamController<void>.broadcast();
  Stream<void> get changes => _changes.stream;

  File _file(String name) => File.fromUri(directory.uri.resolve(name));

  /// Runs CPU-bound work off the calling thread. The order of these steps is
  /// deterministic in tests through this seam, without timers.
  static Future<T> Function<T>(FutureOr<T> Function() task) runIsolated =
      Isolate.run;

  static Directory userDirectory() {
    final local = Platform.environment['LOCALAPPDATA'];
    if (local == null || local.isEmpty) {
      throw const FileSystemException('Не найден каталог LOCALAPPDATA');
    }
    return vectorDataDirectory(local);
  }

  static Future<WorkspaceStore> open(Directory directory) async {
    await directory.create(recursive: true);
    final lock = await File.fromUri(directory.uri.resolve('workspace.lock'))
        .open(mode: FileMode.append);
    try {
      await lock.lock(FileLock.exclusive);
      final store = WorkspaceStore._(directory, lock);
      final primary = await store._file('workspace.json').exists();
      await store._load();
      if (Platform.isWindows) {
        final book = DraftBook(store._file('drafts.dat'), () => store.document);
        _books[store] = book;
        if (primary && !store._fromBackup) {
          await book.load();
        } else {
          await book.reset();
        }
      }
      await store._readTabs();
      return store;
    } catch (_) {
      await lock.close();
      rethrow;
    }
  }

  static Future<VectorDocument> _decode(String raw) =>
      runIsolated(() => VectorDocument.decode(raw));

  Future<void> _load() async {
    final primary = _file('workspace.json');
    final backup = _file('previous.json');
    if (!await primary.exists()) {
      if (!await _recover()) {
        document = VectorDocument.decode(
          '{"projects":[],"tasks":[],"demoData":false}',
        );
        await save();
      }
      return;
    }
    final bytes = await primary.readAsBytes();
    late String raw;
    try {
      raw = utf8.decode(bytes);
      // A newer schema must surface as an error, even with an older backup.
      document = await _decode(raw);
    } on UnsupportedVectorSchema {
      rethrow;
    } on FormatException {
      if (!await _recover(damaged: bytes)) rethrow;
      return;
    }
    final normalized = document.encode();
    if (raw != normalized) {
      final original = _file('before-migration.json');
      if (!await original.exists()) await _replace(original, bytes);
      await _replace(backup, bytes);
      await _replace(primary, utf8.encode(normalized));
    }
    _lastSaved = normalized;
  }

  Future<bool> _recover({List<int>? damaged}) async {
    FormatException? invalid;
    for (final name in ['previous.json', 'before-migration.json']) {
      final backup = _file(name);
      if (!await backup.exists()) continue;
      try {
        await _restore(backup, damaged: damaged);
        _fromBackup = true;
        return true;
      } on UnsupportedVectorSchema {
        rethrow;
      } on FormatException catch (error) {
        invalid = error;
      }
    }
    if (invalid != null) throw invalid;
    return false;
  }

  Future<void> _restore(File backup, {List<int>? damaged}) async {
    final bytes = await backup.readAsBytes();
    document = await _decode(utf8.decode(bytes));
    if (damaged != null) {
      await _replace(
        _file('damaged-${DateTime.now().microsecondsSinceEpoch}.json'),
        damaged,
      );
    }
    final normalized = document.encode();
    await _replace(_file('workspace.json'), utf8.encode(normalized));
    _lastSaved = normalized;
  }

  Future<void> _enqueue(Future<void> Function() operation) {
    if (_closed) return Future.error(StateError('Хранилище закрыто'));
    final next = _pending.then((_) => operation());
    _pending = next.catchError((Object _) {});
    return next;
  }

  Future<void> _commit(String snapshot) async {
    if (snapshot == _lastSaved) return;
    await _writeRevision(directory.uri, _lastSaved, snapshot);
    _lastSaved = snapshot;
  }

  // UTF-8 conversion of the current and previous revisions can also take a
  // frame for large attachments. Keep that work with the file operations.
  static Future<void> _writeRevision(
    Uri directory,
    String? previous,
    String next,
  ) => runIsolated(() async {
    final primary = File.fromUri(directory.resolve('workspace.json'));
    if (previous == null) return _replace(primary, utf8.encode(next));

    final backup = File.fromUri(directory.resolve('previous.json'));
    // Keep small saves on the current worker. For a large revision, only
    // prepare bytes in parallel. Never open the primary temp file before
    // the backup is flushed and renamed, even if encoding finishes first.
    if (next.length < 1024 * 1024) {
      await _replace(backup, utf8.encode(previous));
      return _replace(primary, utf8.encode(next));
    }
    late final List<int> bytes;
    await Future.wait<void>([
      Isolate.run(() => utf8.encode(next)).then((result) {
        bytes = result;
      }),
      _replace(backup, utf8.encode(previous)),
    ]);
    await _replace(primary, bytes);
  });

  /// Capture this revision before queueing I/O. If an import ahead of it
  /// replaces the document, that import has already committed its own data.
  Future<void> save() async {
    final current = document;
    if (_closed) throw StateError('Хранилище закрыто');
    _revision++;
    final failuresAtCapture = _failedWrites;
    var committed = recovery?.diaryCommit();
    final prepared = runIsolated(current.encode);
    // Attach to both futures immediately. Encoding may complete before the
    // preceding disk write; only committing must follow submission order.
    final previous = _pending;
    final write = Future.wait<Object?>([previous, prepared])
        .then((values) async {
          if (!identical(current, document)) return;
          // A failed command may have rolled back after this snapshot was
          // captured. Never write its rejected changes back to disk.
          if (failuresAtCapture != _failedWrites) {
            committed = recovery?.diaryCommit();
          }
          final snapshot = failuresAtCapture == _failedWrites
              ? values[1] as String
              : await runIsolated(current.encode);
          await _commit(snapshot);
          committed?.call();
        });
    _pending = write.catchError((Object _) {
      _failedWrites++;
    });
    await write;
    recovery?.prune();
    if (!_closed) _changes.add(null);
  }

  /// The source remains intact. Publish the new in-memory state only after
  /// validating it and committing the replacement to disk.
  Future<void> importFile(File source) => _enqueue(() async {
    if (source.path.toLowerCase().endsWith('.vproject')) {
      throw const TransferError(
        'Для файла .vproject используйте «Добавить проект».',
      );
    }
    final bytes = await source.readAsBytes();
    final raw = utf8.decode(bytes);
    final imported = await _decode(raw);
    final snapshot = imported.encode();
    final original = _file('before-migration.json');
    if (raw != snapshot && !await original.exists()) {
      await _replace(original, bytes);
    }
    // The working file does not carry the snapshot of the active space while
    // an export does: a file equal to the current state in export form is
    // the same revision, so undo still returns to the state before the import.
    if (snapshot == await _exported(document)) {
      // An export can include edits that have not reached disk yet. Keep
      // the live document so queued saves still refer to the same object.
      await _commit(document.encode());
      _changes.add(null);
      return;
    }
    await _commit(document.encode());
    await _replaceDocument(imported, snapshot);
    _changes.add(null);
  });

  /// Preserve the live document and all open editors. Queue the addition
  /// with workspace switches, validate again and rollback only our own rows.
  Future<void> addProjectPackage(
    ProjectPackage package,
    VectorDocument target,
    String space,
  ) => _enqueue(() async {
    if (!identical(document, target) || target.data['activeWs'] != space) {
      throw const TransferError(
        'Пространство изменилось. Откройте файл заново.',
      );
    }
    final status = package.admission(target.data);
    if (status == ProjectAdmission.identical) return;
    if (status != ProjectAdmission.add) {
      throw const TransferError(
        'Нет доступа или ID уже занят. Данные не изменены.',
      );
    }
    final projects = target.data['projects'] as List;
    final tasks = target.data['tasks'] as List;
    final batch = package.materialize();
    final added = batch.tasks.toSet();
    _revision++;
    try {
      projects.add(batch.project);
      tasks.addAll(batch.tasks);
      await _commit(await runIsolated(target.encode));
    } catch (_) {
      _failedWrites++;
      projects.remove(batch.project);
      tasks.removeWhere(added.contains);
      rethrow;
    }
    _changes.add(null);
  });

  Future<void> selectSpace(
    String id, {
    String? createName,
  }) => _enqueue(() async {
    final current = document;
    if (current.data['activeWs'] == id) return;
    // A task editor can finish saving while the inactive snapshot is encoded.
    // Include that edit before publishing a different active workspace.
    late VectorDocument next;
    int captured;
    do {
      captured = _revision;
      next = await _spaceDocument(current, id, createName);
      if (captured == _revision) await _commit(await runIsolated(next.encode));
    } while (captured != _revision);
    document = next;
    recovery?.prune(switching: true);
    _changes.add(null);
  });

  /// Fields of the active space that live at the top level of the document
  /// (`WS_FIELDS` of the HTML original).
  static const spaceFields = [
    'members',
    'projects',
    'tasks',
    'events',
    'focus',
    'chat',
    'customTabs',
    'customTabGroupTitle',
    'planning',
    'ideas',
    'ideaTaskIds',
    'ideaProposals',
    'noteTaskLinks',
    'chatTaskLinks',
    'chatProposals',
    'diaryNotes',
    'personalKnowledge',
  ];

  /// Copy the active space from the top-level fields into its `workspaces`
  /// entry, as the HTML `persistCurrentWs()` does before every save. Unknown
  /// fields of an earlier snapshot survive; an empty name never replaces the
  /// stored one.
  static JsonObject? _persistActiveSpace(JsonObject data) {
    for (final space in (data['workspaces'] as List).cast<JsonObject>()) {
      if (space['id'] != data['activeWs']) continue;
      space['data'] = {
        ...?space['data'] as JsonObject?,
        for (final field in spaceFields)
          if (data.containsKey(field)) field: data[field],
      };
      for (final key in [
        'ideaTaskIds',
        'ideaProposals',
        'noteTaskLinks',
        'chatTaskLinks',
        'chatProposals',
        'diaryNotes',
        'personalKnowledge',
      ]) {
        if (!data.containsKey(key)) (space['data'] as JsonObject).remove(key);
      }
      final name = (data['workspace'] as String).trim();
      if (name.isNotEmpty) space['name'] = name;
      return space;
    }
    return null;
  }

  static Future<VectorDocument> _spaceDocument(
    VectorDocument current,
    String id,
    String? createName,
  ) => runIsolated(() {
    final data = current.data;
    final spaces = (data['workspaces'] as List).cast<JsonObject>();
    if (_persistActiveSpace(data) == null) {
      throw StateError('Активное пространство не найдено');
    }
    if (createName != null) {
      if (spaces.any((w) => w['id'] == id)) {
        throw StateError('Пространство уже существует');
      }
      spaces.add({
        'id': id,
        'name': createName.trim().isEmpty
            ? 'Новое пространство'
            : createName.trim(),
        'created': DateTime.now().millisecondsSinceEpoch,
        'data': null,
      });
    }
    final target = spaces.firstWhere((w) => w['id'] == id);
    final saved = target['data'] as JsonObject? ?? {};
    for (final field in spaceFields) {
      if ((field == 'ideaTaskIds' ||
              field == 'ideaProposals' ||
              field == 'noteTaskLinks' ||
              field == 'chatTaskLinks' ||
              field == 'chatProposals' ||
              field == 'diaryNotes' ||
              field == 'personalKnowledge') &&
          saved[field] == null) {
        data.remove(field);
        continue;
      }
      data[field] =
          saved[field] ??
          (field == 'customTabGroupTitle'
              ? 'Мои вкладки'
              : field == 'members'
              ? [
                  {'id': 'me', 'name': 'Я', 'color': '#f2a66c'},
                ]
              : []);
    }
    data['activeWs'] = id;
    data['workspace'] = target['name'];
    return VectorDocument.decode(current.encode());
  });

  /// The caller selects the destination and confirms replacement in the picker.
  /// The file carries the active space in `workspaces`, the same as the
  /// working file after a switch. The working file itself keeps its layout:
  /// only [selectSpace] refreshes the snapshot of the live document.
  Future<void> exportFile(File destination) => _enqueue(() async {
    final parent = await destination.parent.resolveSymbolicLinks();
    final internal = await directory.resolveSymbolicLinks();
    if (FileSystemEntity.identicalSync(parent, internal)) {
      throw const FileSystemException(
        'Выберите файл вне рабочего каталога Вектора',
      );
    }
    final current = document;
    final snapshot = _exported(current);
    // A private sibling directory avoids collisions with user-owned .tmp files.
    final temporary = await destination.parent.createTemp('.vector-export-');
    try {
      final output = File.fromUri(temporary.uri.resolve('export.json'));
      await output.writeAsString(await snapshot, flush: true);
      await output.rename(destination.path);
    } finally {
      await temporary.delete(recursive: true);
    }
  });

  /// The isolate receives a deep copy of [current], so persisting the active
  /// space into it leaves the live document untouched.
  static Future<String> _exported(VectorDocument current) => runIsolated(() {
    _persistActiveSpace(current.data);
    // Old text and files may be sensitive. Strip local checkpoints
    // from this isolated export copy, including inactive workspaces.
    void omitHistory(JsonObject data) {
      if (data['projects'] case final List projects) {
        for (final project in projects.whereType<JsonObject>()) {
          if (project['attachments'] case final List files) {
            for (final file in files.whereType<JsonObject>()) {
              file.remove(AttachmentReview.field);
            }
          }
          if (project['notes'] case final List notes) {
            for (final note in notes.whereType<JsonObject>()) {
              note.remove(NoteHistory.field);
            }
          }
        }
      }
    }

    omitHistory(current.data);
    for (final space
        in (current.data['workspaces'] as List).whereType<JsonObject>()) {
      if (space['data'] case final JsonObject saved) omitHistory(saved);
    }
    return current.encode();
  });

  /// Restore the previous committed revision and retain the current one as
  /// the next backup, so an undo itself can be reversed.
  Future<void> undo() => _enqueue(() async {
    final backup = _file('previous.json');
    final raw = await backup.readAsString();
    final previous = await _decode(raw);
    await _replaceDocument(previous, previous.encode());
    _changes.add(null);
  });
  Future<void> _replaceDocument(VectorDocument next, String snapshot) async {
    final book = recovery;
    if (book == null) {
      await _commit(snapshot);
    } else {
      await book.reset(() => _commit(snapshot));
    }
    document = next;
  }

  Future<void> close() async {
    if (_closed) return;
    if (localTabs.isNotEmpty) saveTabs();
    _closed = true;
    await _pending;
    await _writingTabs;
    await recovery?.close();
    await _lock.close();
    await _changes.close();
  }

  static Future<void> _replace(File target, List<int> bytes) async {
    final temporary = File('${target.path}.tmp');
    await temporary.writeAsBytes(bytes, flush: true);
    await temporary.rename(target.path);
  }
}

/// Sidebar choices belong to the local Windows profile and workspace.
/// Old document flags seed the initial view only. In particular, never
/// change the document's chat/source restrictions from a display switch.
extension SidebarPreferences on WorkspaceStore {
  Object? get appearanceData {
    final session = localTabs[document.data['activeWs'].toString()];
    return session is Map ? session['appearance'] : null;
  }

  Set<String> get hiddenSidebar {
    final data = document.data;
    final session = localTabs[data['activeWs'].toString()];
    if (session is JsonObject && session['sidebarHidden'] is List) {
      return (session['sidebarHidden'] as List).whereType<String>().toSet();
    }
    final settings = data['settings'];
    return {
      for (final id in (settings['hiddenSections'] as List).whereType<String>())
        if (const {
          'mine',
          'chat',
          'events',
          'focus',
          'personal',
          'home',
        }.contains(id))
          id,
      if (settings['showProjects'] == false) 'projects',
    };
  }

  void rememberTabs(String space, JsonObject snapshot) {
    final previous = localTabs[space];
    if (previous is JsonObject) {
      for (final key in [
        'sidebarHidden',
        'appearance',
        'taskAppearance',
        'stageRail',
        'stageStrip',
        'diaryView',
        'taskColumnRatio',
      ]) {
        if (previous.containsKey(key)) snapshot[key] = previous[key];
      }
    }
    localTabs[space] = snapshot;
  }

  Future<void> setSidebarVisible(String id, bool visible) =>
      changeSidebar((hidden) => visible ? hidden.remove(id) : hidden.add(id));
}
