import 'dart:async';

import 'writing_tools.dart';

import 'dart:convert';
import 'dart:math' as math;

import 'package:vector/shared/vector_motion.dart';
import 'package:vector/shared/context_actions.dart';
import 'package:file_selector/file_selector.dart' show XTypeGroup, openFiles;
import 'package:flutter/services.dart';
import 'package:flutter/gestures.dart' show DragStartBehavior;
import 'package:material_ui/material_ui.dart';
import 'package:vector/shared/workspace_ui.dart';

import '../../data/note_history.dart';
import '../../data/workspace_store.dart';
import '../../data/draft_book.dart';
import '../../shared/recovery_strip.dart';
import '../../domain/markdown_import.dart';
import '../../domain/markdown_tokens.dart';
import '../../shared/vector_dialog.dart';
import '../../shared/vector_icon.dart';
import '../../shared/vector_palette.dart';
import '../../data/vector_document.dart';
import '../../domain/note_links.dart';
import '../../domain/note_comparison.dart';
import '../../domain/attachments.dart' show hasAttachmentData;
import '../../domain/note_search.dart';
import '../../domain/task_center.dart' show TaskActionTarget;
import '../../domain/note_markdown.dart';
import '../../domain/task_source.dart';
import '../../domain/task_status.dart';
import '../../domain/task_list_target.dart';
import '../tasks/list_tasks.dart' show createListTask;
import '../projects/projects.dart';
import 'note_preview.dart';
import '../../shared/quote_menu.dart';
import 'lab_graph.dart';
import 'lab_layout.dart';
import 'lab_files.dart';

part 'lab_editor.dart';
part 'lab_link_composer.dart';
part 'lab_history.dart';
part 'lab_note_files.dart';
part 'lab_outline.dart';
part 'lab_backlinks.dart';
part 'lab_split_preview.dart';
part 'lab_tree.dart';
part 'lab_maps.dart';
part 'lab_library.dart';
part 'lab_reader.dart';
part 'lab_navigation.dart';
part 'lab_search.dart';
part 'lab_matches.dart';
part 'lab_toolbar.dart';
part 'lab_menu.dart';
part 'lab_tasks.dart';
part 'lab_task_panel.dart';
part 'lab_import.dart';

const _labRowHeight = 28.0;
const _labPaneWidth = LabLayout.normal;

/// One-shot handoff scoped to the new note and the initiating tab.
class LabCapture {
  LabCapture(this.note, this.back, {this.returnLabel});
  final JsonObject note;
  final VoidCallback back;
  final String? returnLabel;
  VoidCallback? requestBack;
  bool delivered = false;
}

const _labStatusAuto = 'Автосохранение';

String _trimChars(String s, int n) =>
    s.length > n ? '${s.substring(0, n - 1)}…' : s;

class ProjectNotes extends StatefulWidget {
  const ProjectNotes({
    super.key,
    required this.project,
    required this.current,
    required this.projects,
    required this.tasks,
    required this.openNote,
    required this.select,
    required this.commit,
    this.commitWithOwnError,
    required this.openTarget,
    this.store,
    this.pickMarkdown,
    this.showNoteTask,
    this.commitTask,
    this.openTask,
    this.reveal,
    this.searchRequest,
    this.openSearch,
    this.backlink,
    this.openBacklink,
    this.registerFlush,
    this.openEditors,
    this.pinNote,
    this.projectHeader,
    this.layout,
    this.onLayoutChanged,
    this.capture,
  });
  final WorkspaceStore? store;
  final Iterable<Object>? openEditors;
  final ValueChanged<JsonObject>? pinNote;
  final Future<List<String>> Function()? pickMarkdown;
  final ShowNoteTask? showNoteTask;
  final Future<bool> Function(VoidCallback, VoidCallback)? commitTask;
  final ValueChanged<JsonObject>? openTask;
  final RevealQuote? reveal;
  final LabBacklinkRequest? backlink;
  final ValueChanged<LabBacklinkRequest>? openBacklink;
  final LabSearchRequest? searchRequest;
  final ValueChanged<LabSearchRequest>? openSearch;
  final Widget? projectHeader;
  final LabLayout? layout;
  final VoidCallback? onLayoutChanged;
  final LabCapture? capture;
  final JsonObject project;
  final List<JsonObject> projects;
  final List<JsonObject> tasks;
  final void Function(JsonObject project, String noteId) openNote;
  final JsonObject? current;
  final ValueChanged<String> select;
  final Future<bool> Function(VoidCallback, VoidCallback) commit;
  final Future<bool> Function(VoidCallback, VoidCallback)? commitWithOwnError;

  // These actions report errors in the editor or their own dialog. A second
  // shell snackbar would cover the retry action or links in the reader.
  Future<bool> commitInEditor(VoidCallback change, VoidCallback rollback) =>
      (commitWithOwnError ?? commit)(change, rollback);
  final ValueChanged<LabTarget> openTarget;
  final void Function(Object owner, Future<void> Function()? flush)?
  registerFlush;
  @override
  State<ProjectNotes> createState() => _ProjectNotesState();
}

class _ProjectNotesState extends State<ProjectNotes>
    with WidgetsBindingObserver {
  String? folder;
  int section = 0;
  bool _folded = false, _drawer = false, _narrow = false;
  _LibraryView _library = _LibraryView.tree;
  bool _focusMode = false;
  bool _tasksOpen = false, _tasksBusy = false;
  int _taskFilter = 1;
  String? _outlineSource;
  JsonObject? _outlineNote;
  List<NoteHeading> _readerSections = const [];
  final _browseScroll = ScrollController();
  List? _temporaryClosed;

  void _rememberLayout() {
    final layout = widget.layout;
    if (layout == null ||
        (layout.width == _panelWidth.value && layout.hidden == _folded)) {
      return;
    }
    layout.width = _panelWidth.value;
    layout.hidden = _folded;
    widget.onLayoutChanged?.call();
  }

  void _receiveCapture() {
    final request = widget.capture;
    if (request != null && request.returnLabel != null) {
      request.requestBack = () => _backToIdeas(request);
    }
    if (request == null ||
        request.delivered ||
        !identical(widget.current, request.note)) {
      return;
    }
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted ||
          !_visible ||
          !identical(widget.capture, request) ||
          request.delivered ||
          editing ||
          !identical(widget.current, request.note) ||
          !_canEditNote(request.note)) {
        return;
      }
      request.delivered = true;
      _beginEdit(request.note, focusBody: true);
      bodyCtrl.selection = TextSelection.collapsed(
        offset: bodyCtrl.text.length,
      );
    });
  }

  bool _reviewing = false;
  bool _backlinksOpen = false;
  bool get _pickingLocation => _outlineOpen || _backlinksOpen;
  // A task dialog or its inspector may steal editor focus. The quoted
  // draft stays local until the next edit, an explicit save or normal exit.
  bool _holdQuoteDraft = false;
  VoidCallback? _returnToTask;
  bool _creatingNote = false;
  bool _importing = false;
  int _switchRequest = 0;
  int _liveSpan = 1;
  int? _liveOrigin;
  final _editScroll = ScrollController();
  // Only the outer viewport owns the document offset. The unconstrained
  // EditableText must not pick up its parent's PageStorage position.
  final _bodyScroll = ScrollController(keepScrollOffset: false);
  final _liveScroll = ScrollController(keepScrollOffset: false);
  int _choice = 0;
  _AtLink? _atLink;
  NoteLinks? _linksAtQuery;
  final _linkRevision = ValueNotifier<int>(0);
  final _chosenLink = GlobalKey();
  final _panelWidth = ValueNotifier<double>(_labPaneWidth);
  final _treeScroll = ScrollController();
  final _hitScroll = ScrollController();
  final _hitIndex = ValueNotifier<int>(0);
  List<JsonObject> _hits = const [];
  double _hitHeight = 72;
  String? _emptyQuery;
  NoteMatches? _matches;
  bool _matchTitle = false;
  String _lastQuery = '';
  Duration get _motion => MediaQuery.disableAnimationsOf(context)
      ? Duration.zero
      : const Duration(milliseconds: 140);

  final searchCtrl = TextEditingController();
  final searchFocus = FocusNode();

  // Inline editor state.
  bool editing = false;
  bool _historyOpen = false;
  bool _pickingFiles = false, _writingVersion = false;
  NoteRestore? _undoVersion;
  bool _undoFailed = false;
  VoidCallback? _closeRestoreError;
  bool _outlineOpen = false;
  int _liveJump = 0;
  NoteHistory _history = NoteHistory();
  JsonObject? editingNote;
  final titleCtrl = TextEditingController();
  final bodyCtrl = TextEditingController();
  final titleFocus = FocusNode();
  final bodyFocus = FocusNode();
  final _linkFocus = FocusNode(debugLabel: 'Open note at caret');
  FocusNode? lastEditorFocus;
  bool _visible = true;

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    final visible = TickerMode.valuesOf(context).enabled;
    if (visible && !_visible && editing) {
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted &&
            _visible &&
            editing &&
            !_drawer &&
            section == 0 &&
            !searchFocus.hasFocus &&
            ModalRoute.isCurrentOf(context) == true) {
          lastEditorFocus?.requestFocus();
        }
      });
    }
    _visible = visible;
  }

  final liveCtrl = TextEditingController();
  final liveFocus = FocusNode();
  bool live = false;
  bool split = false;
  int? liveLine;
  String status = _labStatusAuto;
  Timer? saveTimer, suggestTimer, expandTimer;
  List<LabTarget> suggestions = const [];
  int suggestStart = -1, suggestEnd = -1;
  Future<void> _saveQueue = Future.value();

  // Tree editing and drag state.
  String? renamingKey; // "folder:id" | "note:id" | "file:id"
  bool creatingFolder = false;
  String? creatingIn;
  final renameCtrl = TextEditingController();
  final renameFocus = FocusNode();
  Timer? renameBlur;
  LabDrop? drop;
  final rowKeys = <String, GlobalKey>{};
  List<LabRow> rows = const [];
  NoteLinks? _links;
  List<Object?> _sources = const [];
  Offset popupPos = Offset.zero;
  bool savingRename = false;
  String? _lastTapKey;
  DateTime _lastTapTime = DateTime.fromMillisecondsSinceEpoch(0);
  String? draggingKey;
  String expandKey = '';
  DateTime _lastPreviewDown = DateTime.fromMillisecondsSinceEpoch(0);
  Offset _lastPreviewDownPos = Offset.zero;

  List<JsonObject> get folders =>
      (widget.project['labFolders'] as List? ?? const []).cast<JsonObject>();
  List<JsonObject> get notes =>
      (widget.project['notes'] as List? ?? const []).cast<JsonObject>();
  List<JsonObject> get files =>
      (widget.project['attachments'] as List? ?? const []).cast<JsonObject>();
  List get closed => _canWriteProject
      ? (widget.project['labClosed'] ??= <dynamic>[]) as List
      : _temporaryClosed ??= List.of(
          widget.project['labClosed'] as List? ?? const [],
        );
  Color Function(VectorColor) get _color => context.appearance.color;

  void _refresh([VoidCallback? change]) {
    if (!mounted) return;
    setState(change ?? () {});
  }

  @override
  void initState() {
    super.initState();
    _folded = widget.layout?.hidden ?? false;
    _panelWidth.value = widget.layout?.width ?? _labPaneWidth;
    _receiveCapture();
    if (widget.reveal case final request?) _revealQuote(request);
    if (widget.backlink case final request?) _receiveBacklink(request);
    if (widget.searchRequest case final request?) _receiveMatch(request);
    if (widget.current != null) _scrollToNote(widget.current!);
    folder = _validFolder(widget.current?['folderId']);
    WidgetsBinding.instance.addObserver(this);
    HardwareKeyboard.instance.addHandler(_labKey);
    searchCtrl.addListener(_searchChanged);
    searchFocus.onKeyEvent = _searchKey;
    widget.registerFlush?.call(this, _flushForExit);
    titleFocus.addListener(_onTitleFocus);
    bodyFocus.addListener(_onBodyFocus);
    bodyFocus.onKeyEvent = _suggestionKey;
    _linkFocus.addListener(_scheduleSuggestions);
    bodyCtrl.addListener(_scheduleSuggestions);
    liveFocus.addListener(_onLiveFocus);
    renameFocus.addListener(_onRenameFocus);
  }

  @override
  void didUpdateWidget(ProjectNotes oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (widget.capture != oldWidget.capture) {
      oldWidget.capture?.requestBack = null;
      _receiveCapture();
    }
    if (widget.backlink != null && widget.backlink != oldWidget.backlink) {
      _receiveBacklink(widget.backlink!);
    }
    if (widget.searchRequest != oldWidget.searchRequest &&
        widget.searchRequest != null) {
      _receiveMatch(widget.searchRequest!);
    }
    if (widget.reveal != oldWidget.reveal && widget.reveal != null) {
      _revealQuote(widget.reveal!);
    }
    if (!identical(widget.current, oldWidget.current) ||
        !identical(widget.project, oldWidget.project)) {
      _undoVersion = null;
      _matches = null;
      _returnToTask = null;
      _atLink = null;
      _linksAtQuery = null;
      final target = widget.current;
      _switchRequest++;
      _cancelTimers();
      if (editing && editingNote != null && !identical(editingNote, target)) {
        _persistDraftNow(editingNote!);
        editing = false;
        editingNote = null;
        live = false;
        split = false;
        liveLine = null;
        suggestions = const [];
        status = _labStatusAuto;
      }
      if (target != null) _scrollToNote(target);
      folder = _validFolder(target?['folderId']);
      _lastPreviewDown = DateTime.fromMillisecondsSinceEpoch(0);
      if (!editing) {
        titleCtrl.text = target?['title']?.toString() ?? '';
        bodyCtrl.text = target?['body']?.toString() ?? '';
      }
    }
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (_reviewing || _holdQuoteDraft) return;
    if (state == AppLifecycleState.inactive ||
        state == AppLifecycleState.paused ||
        state == AppLifecycleState.hidden) {
      _flushDraft();
    }
  }

  @override
  void dispose() {
    HardwareKeyboard.instance.removeHandler(_labKey);
    searchCtrl.removeListener(_searchChanged);
    _panelWidth.dispose();
    _treeScroll.dispose();
    _browseScroll.dispose();
    _editScroll.dispose();
    _bodyScroll.dispose();
    _liveScroll.dispose();
    _hitIndex.dispose();
    _hitScroll.dispose();
    WidgetsBinding.instance.removeObserver(this);
    widget.registerFlush?.call(this, null);
    widget.capture?.requestBack = null;
    saveTimer?.cancel();
    suggestTimer?.cancel();
    expandTimer?.cancel();
    renameBlur?.cancel();
    _persistOnDispose();
    titleFocus.removeListener(_onTitleFocus);
    bodyFocus.removeListener(_onBodyFocus);
    liveFocus.removeListener(_onLiveFocus);
    renameFocus.removeListener(_onRenameFocus);
    titleCtrl.dispose();
    bodyCtrl.removeListener(_scheduleSuggestions);
    _linkRevision.dispose();
    bodyCtrl.dispose();
    liveCtrl.dispose();
    renameCtrl.dispose();
    searchCtrl.dispose();
    titleFocus.dispose();
    bodyFocus.dispose();
    _linkFocus.dispose();
    liveFocus.dispose();
    renameFocus.dispose();
    searchFocus.dispose();
    super.dispose();
  }

  String? _validFolder(Object? id) =>
      id is String && folders.any((f) => f['id'] == id) ? id : null;

  void _notify(String message, {SnackBarAction? action}) {
    if (!mounted) return;
    ScaffoldMessenger.of(context)
      ..removeCurrentSnackBar()
      ..showSnackBar(SnackBar(content: Text(message), action: action));
  }

  Widget _labButton(
    String label, {
    bool primary = false,
    bool pressed = false,
    bool danger = false,
    bool secondary = false,
    IconData? icon,
    VoidCallback? onPressed,
    double height = 26,
  }) {
    final color = _color;
    final background = primary
        ? color(VectorColor.accent)
        : pressed
        ? color(VectorColor.accentSoft)
        : danger
        ? color(VectorColor.dangerSoft)
        : secondary
        ? color(VectorColor.bg3)
        : Colors.transparent;
    final foreground = primary
        ? color(VectorColor.onAccent)
        : pressed
        ? color(VectorColor.accent)
        : danger
        ? color(VectorColor.danger)
        : secondary
        ? color(VectorColor.text1)
        : color(VectorColor.text2);
    final style = TextButton.styleFrom(
      backgroundColor: background,
      foregroundColor: foreground,
      disabledForegroundColor: color(VectorColor.text4),
      minimumSize: Size(0, height),
      padding: const EdgeInsets.symmetric(horizontal: 9),
      side: secondary && !primary && !pressed && !danger
          ? BorderSide(color: color(VectorColor.stroke3))
          : BorderSide.none,
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(4)),
      textStyle: const TextStyle(
        fontFamily: 'Segoe UI',
        fontSize: 12.5,
        fontWeight: FontWeight.w600,
      ),
      tapTargetSize: MaterialTapTargetSize.shrinkWrap,
      visualDensity: VisualDensity.standard,
    );
    if (icon != null) {
      return TextButton.icon(
        style: style,
        onPressed: onPressed,
        icon: VectorIcon(icon, size: 13),
        label: Text(label),
      );
    }
    return TextButton(
      style: style,
      onPressed: onPressed,
      child: Text(label, maxLines: 1, overflow: TextOverflow.ellipsis),
    );
  }

  Widget _iconButton({
    required String tooltip,
    required Widget icon,
    required VoidCallback? onPressed,
    double size = 26,
  }) => IconButton(
    tooltip: tooltip,
    padding: EdgeInsets.zero,
    constraints: BoxConstraints.tightFor(width: size, height: size),
    style: IconButton.styleFrom(
      tapTargetSize: MaterialTapTargetSize.shrinkWrap,
      minimumSize: Size.square(size),
      visualDensity: VisualDensity.standard,
    ),
    color: _color(VectorColor.text3),
    icon: icon,
    onPressed: onPressed,
  );

  NoteLinks _workspaceLinks() {
    // The index costs milliseconds: rebuild it only when its sources change.
    // Items are edited in place, so identity of the indexed fields is tracked.
    final data = widget.store?.document.data;
    final projects =
        (data?['projects'] as List?)?.cast<JsonObject>() ?? widget.projects;
    final tasks = (data?['tasks'] as List?)?.cast<JsonObject>() ?? widget.tasks;
    final sources = labSourcesFingerprint(projects, tasks, workspace: true);
    if (_links == null || !sameLabSources(_sources, sources)) {
      _links = NoteLinks(projects, tasks: tasks, workspace: true);
      _sources = sources;
      if (editing && suggestions.isNotEmpty) _scheduleSuggestions();
    }
    return _links!;
  }

  @override
  Widget build(BuildContext context) => _workspace(_workspaceLinks());

  double get _gutter => _narrow ? 20 : 28;

  Widget _emptyDocument() {
    final color = _color;
    return Center(
      child: SingleChildScrollView(
        padding: const EdgeInsets.all(18),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            VectorIcon(
              Icons.description_outlined,
              size: 30,
              color: color(VectorColor.text4),
            ),
            const SizedBox(height: 12),
            const Text(
              'Заметок пока нет',
              style: TextStyle(fontSize: 16, fontWeight: FontWeight.w600),
            ),
            const SizedBox(height: 8),
            ConstrainedBox(
              constraints: const BoxConstraints(maxWidth: 420),
              child: Text(
                'Заметки — это идеи, решения и подробности проекта. Ссылки вида [[Название]] соединяют их с другими проектами и заметками.',
                textAlign: TextAlign.center,
                style: TextStyle(
                  fontSize: 13,
                  height: 1.5,
                  color: color(VectorColor.text3),
                ),
              ),
            ),
            const SizedBox(height: 16),
            _labButton(
              'Создать заметку',
              primary: true,
              icon: Icons.add,
              onPressed: _canWriteProject ? _createNote : null,
              height: 28,
            ),
          ],
        ),
      ),
    );
  }

  Widget _readActions(JsonObject note) {
    final color = _color;
    return Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        if (widget.store != null)
          _iconButton(
            tooltip: 'История версий · Ctrl+Shift+H',
            icon: const VectorIcon(Icons.history, size: 18),
            onPressed: () => _openHistory(note),
            size: 30,
          ),
        _iconButton(
          tooltip: note['pinned'] == true
              ? 'Открепить заметку'
              : 'Закрепить заметку',
          size: 28,
          icon: VectorIcon(
            Icons.push_pin_outlined,
            size: 16,
            color: note['pinned'] == true
                ? color(VectorColor.accent)
                : color(VectorColor.text3),
          ),
          onPressed: _canEditNote(note) ? _togglePin : null,
        ),
        const SizedBox(width: 2),
        Tooltip(
          message: 'Редактировать · Ctrl+E',
          child: _labButton(
            'Редактировать',
            pressed: true,
            icon: Icons.edit_outlined,
            onPressed: _canEditNote(note)
                ? () => _beginEdit(note, focusBody: true)
                : null,
            height: 27,
          ),
        ),
        const SizedBox(width: 2),
        _moreButton('note', note, header: true),
      ],
    );
  }

  Widget _noteView(JsonObject note, NoteLinks links, Widget? related) {
    final color = _color;
    final bindings = importedBindings(widget.project, note);
    final anchor = _readerAnchor(note);
    final body = NotePreview(
      note['body']?.toString() ?? '',
      startLine: anchor?.line,
      markStart: anchor?.mention ?? false,
      key: PageStorageKey('read-${widget.project['id']}-${note['id']}'),
      padding: const EdgeInsets.only(bottom: 42),
      project: widget.project,
      links: links,
      onOpen: _activateTarget,
      onNewLink: bindings == null ? _newLinkMenu : null,
      bindings: bindings,
      onChecklist: bindings == null || widget.showNoteTask == null
          ? null
          : (line) => _draftChecklist(note['body'], line),
      header: Padding(
        padding: const EdgeInsets.only(bottom: 14),
        child: Text(
          note['title']?.toString() ?? '',
          style: TextStyle(
            fontSize: _narrow ? 22 : 26,
            fontWeight: FontWeight.w700,
            color: color(VectorColor.text1),
            height: 1.24,
            letterSpacing: -.35,
          ),
        ),
      ),
      onQuote: widget.showNoteTask == null ? null : _fromReader,
      onBlockPointerDown: (event) {
        if (event.buttons != 1) return;
        final now = DateTime.now();
        if (now.difference(_lastPreviewDown) <
                const Duration(milliseconds: 400) &&
            (event.position - _lastPreviewDownPos).distance < 12) {
          _lastPreviewDown = DateTime.fromMillisecondsSinceEpoch(0);
          _beginEdit(note, focusBody: true);
        } else {
          _lastPreviewDown = now;
          _lastPreviewDownPos = event.position;
        }
      },
      footer: related,
    );
    return Padding(
      padding: EdgeInsets.symmetric(horizontal: _gutter),
      child: NotificationListener<ScrollUpdateNotification>(
        onNotification: (event) {
          if (event.depth == 0) {
            // Two consecutive drags from the same point are not a double tap.
            _lastPreviewDown = DateTime.fromMillisecondsSinceEpoch(0);
            if (anchor != null) anchor.atStart = event.metrics.pixels.abs() < 1;
          }
          return false;
        },
        child: anchor == null
            ? body
            : PageStorage(
                key: ObjectKey(anchor),
                bucket: anchor.storage,
                child: body,
              ),
      ),
    );
  }

  Widget _backlinkRow(
    NoteRef ref,
    JsonObject note,
    NoteLinks links, {
    bool side = false,
  }) {
    final row = links.firstMention(widget.project, note, ref);
    final request = LabBacklinkRequest._(widget, row, false);
    final color = _color;
    final hex = ref.project['color']?.toString() ?? '#f2a66c';
    final tint = Color(
      int.tryParse('ff${hex.replaceFirst('#', '')}', radix: 16) ?? 0xfff2a66c,
    );
    return InkWell(
      borderRadius: BorderRadius.circular(6),
      onTap: () => _followBacklink(request),
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 6),
        child: Row(
          children: [
            Container(
              width: 8,
              height: 8,
              decoration: BoxDecoration(color: tint, shape: BoxShape.circle),
            ),
            const SizedBox(width: 8),
            if (side)
              Expanded(
                child: Tooltip(
                  message: "${ref.project['title']} / ${ref.note['title']}",
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        ref.note['title']?.toString() ?? '',
                        maxLines: 2,
                        overflow: TextOverflow.ellipsis,
                        style: TextStyle(
                          fontSize: 13.5,
                          color: color(VectorColor.text1),
                        ),
                      ),
                      if (!identical(ref.project, widget.project))
                        Text(
                          ref.project['title']?.toString() ?? '',
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: TextStyle(
                            fontSize: 12,
                            color: color(VectorColor.text3),
                          ),
                        ),
                    ],
                  ),
                ),
              )
            else ...[
              Flexible(
                child: Text(
                  ref.note['title']?.toString() ?? '',
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(
                    fontSize: 13.5,
                    color: color(VectorColor.text1),
                  ),
                ),
              ),
              const SizedBox(width: 8),
              Flexible(
                child: Text(
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  identical(ref.project, widget.project)
                      ? 'этот проект'
                      : ref.project['title']?.toString() ?? '',
                  style: TextStyle(
                    fontSize: 12.5,
                    color: color(VectorColor.text4),
                  ),
                ),
              ),
            ],
          ],
        ),
      ),
    );
  }
}
