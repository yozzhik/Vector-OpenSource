import 'dart:async';
import 'dart:convert';
import 'dart:ui' show AppExitResponse;

import 'package:vector/shared/vector_motion.dart';
import 'package:flutter/gestures.dart'
    show PointerScrollEvent, kMiddleMouseButton;
import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';
import 'package:vector/shared/workspace_ui.dart';
import 'package:vector/shared/vector_dialog.dart';

import 'app_page.dart';
import 'navigation_history.dart';
import '../data/draft_book.dart';
import 'working_tabs.dart';
import 'window_caption.dart';
import 'search/search_entries.dart';
import 'search/search_palette.dart';
import 'shell_dialogs.dart';
import 'sidebar/sidebar_counts.dart';
import '../core/save_change.dart';
import '../core/updates/update_feed.dart' show UpdateWatcher;
import '../core/updates/updates.dart';
import '../data/vector_document.dart';
import '../data/workspace_store.dart';
import '../domain/ai_context.dart' show contextProjects, contextCaptions;
import '../domain/ideas.dart';
import '../domain/ics_import.dart' show calendarProjects;
import '../domain/task_source.dart';
import '../domain/task_list_target.dart';
import '../features/tasks/task_reveal.dart';
import '../domain/note_links.dart';

import '../domain/project_order.dart';
import '../domain/task_status.dart';
import '../domain/task_center.dart' show TaskActionTarget;
import '../features/tasks/inline_task_fields.dart';
import '../features/tasks/task_surface.dart';
import '../shared/context_actions.dart';
import '../features/projects/projects.dart' show newEntityId, projectColors;
import '../features/calendar/events_page.dart';
import '../features/ai/ai_page.dart';
import '../features/chat/general_chat.dart';
import '../features/focus/focus_page.dart';
import '../features/diary/diary_page.dart';
import '../features/notes/lab_files.dart';
import '../features/notes/note_preview.dart';
import '../features/notes/project_notes.dart';
import '../features/overview/overview_page.dart';
import '../features/overview/idea_writer.dart';
import '../features/planning/planning_page.dart';
import '../features/projects/project_tree.dart';
import '../features/projects/project_workspace.dart';
import '../features/projects/projects_page.dart';
import '../features/projects/remove_project.dart';
import '../features/settings/data_settings.dart';
import '../features/tabs/custom_tabs.dart';
import '../features/tasks/mine_page.dart';
import '../features/tasks/task_inspector.dart';
import '../features/tasks/task_list_page.dart';
import '../shared/vector_icon.dart';
import '../shared/vector_palette.dart';
import '../shared/workspace_layout.dart';
import '../features/notes/knowledge.dart';
import '../features/tasks/task_appearance.dart';

part 'shell_changes.dart';
part 'shell_content.dart';
part 'shell_projects.dart';
part 'shell_sidebar.dart';
part 'shell_tabs.dart';
part 'shell_bar.dart';
part 'workspace_controls.dart';
part 'shell_tab_strip.dart';
part 'shell_navigation.dart';

class MyHomePage extends StatefulWidget {
  const MyHomePage({
    super.key,
    required this.store,
    required this.enableAutomaticUpdates,
    this.diaryClock = DateTime.now,
    this.onAppearanceChanged,
  });
  final WorkspaceStore store;
  final bool enableAutomaticUpdates;
  final DateTime Function() diaryClock;
  final VoidCallback? onAppearanceChanged;
  @override
  State<MyHomePage> createState() => _MyHomePageState();
}

class _MyHomePageState extends State<MyHomePage> with WidgetsBindingObserver {
  // Drafts follow the live task object, never an id reused after import.
  final _commentDrafts = Expando<TextEditingValue>();
  late WorkingTabs _session;
  Timer? _viewWrite;
  bool _savingScale = false;
  void _rememberTaskView() {
    if (switchingSpace || !identical(_source, widget.store.document)) return;
    // Capture the workspace before any switch. The store also flushes the
    // latest snapshot on exit, even during the typing debounce.
    widget.store.rememberTabs(space, _session.encode());
    _viewWrite?.cancel();
    _viewWrite = Timer(
      const Duration(milliseconds: 260),
      widget.store.saveTabs,
    );
  }

  late final _ideas = IdeaWriter(widget.store);
  late VectorDocument _source;
  final _days = <String, DiaryDraft>{};
  void _clearDiary() {
    for (final draft in _days.values) {
      draft.dispose();
    }
    _days.clear();
  }

  static const _railWidth = 900.0;
  bool get _useRail => MediaQuery.sizeOf(context).width < _railWidth;
  bool _drawer = false;
  FocusNode? _drawerOrigin;
  final _pages = <WorkingTab, _LivePage>{};
  // Like daily drafts, follow undo-close without keeping a page mounted.
  var _ideaInputs = Expando<OverviewDraft>();
  OverviewDraft get _ideaDraft =>
      _ideaInputs[_session.active] ??= OverviewDraft();
  final _shellFocus = FocusNode();
  final _taskDetails = FocusNode();
  _LivePage get _live => _pages.putIfAbsent(_session.active, _LivePage.new);
  NavigationHistory get _history => _session.active.history;
  JsonObject? get _selected => _live.task;
  set _selected(JsonObject? value) {
    final owner = _live;
    if (value != null && owner.task == null) {
      final node = FocusManager.instance.primaryFocus;
      owner.inspectorOrigin =
          node?.context?.findAncestorWidgetOfExactType<PageStorage>()?.bucket ==
              owner.storage
          ? node
          : null;
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted &&
            _live == owner &&
            identical(_selected, value) &&
            _taskDetails.context != null &&
            !_taskDetails.hasFocus &&
            _taskDetails.canRequestFocus &&
            ModalRoute.isCurrentOf(context) == true) {
          _taskDetails.requestFocus();
        }
      });
    }
    if (!identical(value, owner.task)) owner.taskOrigin = null;
    if (value != null && !identical(owner.located?.target.task, value)) {
      owner.located = null;
    }
    owner.task = value;
  }

  GlobalKey<OverviewPageState> get overviewKey => _live.overview;
  GlobalKey<ProjectsPageState> get catalogKey => _live.catalog;
  bool _tabTaskBusy = false;
  final _stageChrome = ValueNotifier<int>(0);
  final _taskChanges = ValueNotifier<int>(0);
  final _listChanges = ValueNotifier<int>(0);
  final _draftFlushers = <Object, Future<void> Function()>{};
  bool switchingSpace = false;

  void _registerFlush(Object owner, Future<void> Function()? flush) {
    if (flush == null) {
      _draftFlushers.remove(owner);
    } else {
      _draftFlushers[owner] = flush;
    }
  }

  void _openPlanningLink(PlanningView view, PlanningDestination target) {
    if (switchingSpace || _page != AppPage.planning) return;
    final task = target.task;
    final data = widget.store.document.data;
    if (task != null && !TaskListTarget(data, task).current(data)) {
      unavailable();
      return;
    }
    final project = target.projectId;
    final route = project != null
        ? target.stageId != null
              ? stageRoute(project, target.stageId!)
              : (page: AppPage.project, id: project)
        : (
            page: task?['projectId'] != null
                ? AppPage.mine
                : task?['list'] == 'home'
                ? AppPage.home
                : AppPage.personal,
            id: null,
          );
    _live.planView = view;
    _history.replaceCurrent((page: AppPage.planning, id: view.nodeId));
    if (visit(route, reuse: true) && task != null) {
      setState(() => _selected = task);
    }
  }

  VoidCallback _showTaskAction(JsonObject task) {
    final target = TaskListTarget(widget.store.document.data, task);
    return () => locateTask(target);
  }

  void _openLinkedTask(
    JsonObject? task, {
    bool calendar = false,
    bool separate = false,
    bool resumeDraft = false,
    bool show = false,
  }) {
    final data = widget.store.document.data;
    if (task == null || !TaskListTarget(data, task).current(data)) {
      unavailable();
      return;
    }
    final id = task['projectId'];
    final route = id is String
        ? (page: AppPage.project, id: id)
        : (
            page: task['list'] == 'home' ? AppPage.home : AppPage.personal,
            id: null,
          );
    final source = _live, tab = _session.active;
    if (resumeDraft) {
      final existing = _session.findOpen(route);
      final inspected = _pages[existing]?.task;
      // Reuse a restored list, but never replace an unrelated inspector.
      separate =
          existing == null || inspected != null && !identical(inspected, task);
    }
    final origin = calendar
        ? (
            tab: tab,
            route: _route,
            day: _page == AppPage.events ? tab.calendarDay : tab.embeddedDay,
          )
        : null;
    if (visit(
      route,
      separate: calendar || separate,
      reuse: !separate,
      validate: true,
    )) {
      setState(() {
        if (calendar) source.task = null;
        _live.located = null;
        _selected = task;
        _live.taskOrigin = origin;
      });
      if (show) locateTask(TaskListTarget(data, task));
    }
  }

  void _openIdeaProject(JsonObject task) {
    final id = task['projectId'];
    if (id is! String ||
        !(widget.store.document.data['tasks'] as List).contains(task)) {
      unavailable();
      return;
    }
    if (visit((page: AppPage.project, id: id), reuse: true)) {
      setState(() => _selected = task);
    }
  }

  Future<void> _openIdeaSource(JsonObject task) async {
    final document = widget.store.document;
    final source = IdeaInbox(document.data).sourceOf(task);
    if (source == null || !(document.data['tasks'] as List).contains(task)) {
      unavailable();
      return;
    }
    if (!visit(overview, reuse: true)) return;
    setState(() => _selected = null);
    final back = await showVectorDialog<bool>(
      context: context,
      builder: (ctx) => VectorDialog(
        title: const Text('Исходная мысль'),
        content: SelectableText(source),
        confirmLabel: 'Открыть задачу',
        onConfirm: () => Navigator.pop(ctx, true),
      ),
    );
    if (mounted &&
        back == true &&
        identical(widget.store.document, document) &&
        (document.data['tasks'] as List).contains(task)) {
      setState(() => _selected = task);
    }
  }

  void _back() {
    if (_live.thoughtOrigin case final from?) {
      _returnFromThought(from, _session.active);
    } else if (_live.capture?.requestBack case final back?) {
      back();
    } else {
      _traverse(false);
    }
  }

  void _forward() => _traverse(true);
  void _traverse(bool forward) => changeTabs(
    () => _session.traverse(
      RouteIndex(widget.store.document.data),
      forward: forward,
    ),
  );

  AppRoute get _route => _history.current;
  AppPage get _page => _route.page;
  bool get _canBack =>
      _session.canBack ||
      _live.thoughtOrigin != null ||
      _live.capture?.returnLabel != null;
  bool get _canForward => _session.canForward;
  JsonObject? get _project {
    final id = projectOf(_route);
    if (id == null) return null;
    return (widget.store.document.data['projects'] as List)
        .cast<JsonObject>()
        .where((p) => p['id'] == id)
        .firstOrNull;
  }

  void _go(AppPage page, [String? id]) => visit((page: page, id: id));

  void _refreshShell(VoidCallback change) => setState(change);

  /// Search only the active workspace, including open editors and the inbox.
  Future<void> search({bool separate = false}) async {
    final session = _session;
    final document = widget.store.document;
    final workspace = space;
    List<SearchEntry> read() {
      if (!mounted ||
          switchingSpace ||
          session != _session ||
          document != widget.store.document ||
          workspace != space) {
        return [];
      }
      return searchEntries(
        document.data,
        openTabs: separate
            ? const []
            : session.tabs
                  .where((tab) => tab.route != session.active.route)
                  .map((tab) => tab.route),
      );
    }

    final entry = await showSearchPalette(
      context,
      read,
      changes: widget.store.changes,
      newTab: separate,
      onSeparate: () => separate = true,
    );
    if (!mounted ||
        entry == null ||
        switchingSpace ||
        session != _session ||
        document != widget.store.document ||
        workspace != space) {
      return;
    }
    final idea = entry.idea;
    if (idea != null) {
      void check() {
        if (!idea.inbox.proposals.readable(widget.store.document.data)) {
          throw StateError('Мысль недоступна');
        }
        idea.check(widget.store.document.data);
      }

      try {
        check();
        final value = await reviewIdeaText(
          context,
          widget.store,
          idea.text,
          origin: idea,
        );
        if (!mounted || value == null || value == idea.text) return;
        check();
        await _ideas.commit(idea.inbox, index: idea.index, text: value);
        if (mounted) setState(() {});
      } catch (error) {
        if (mounted) showSaveError(context, error, 'Изменения не сохранены');
      }
      return;
    }
    final task = entry.task;
    if (entry.kind != SearchKind.newTask &&
        !read().any(
          (e) =>
              e.kind != SearchKind.idea &&
              e.destination == entry.destination &&
              identical(e.record, entry.record) &&
              identical(e.task, task),
        )) {
      unavailable();
      return;
    }
    if (task != null && entry.destination == null) {
      _openLinkedTask(task, separate: separate);
      return;
    }
    final route = entry.destination ?? overview;
    if (!visit(route, separate: separate, reuse: !separate, validate: true)) {
      return;
    }
    if (task != null) setState(() => _selected = task);
    if (entry.kind == SearchKind.newTask) {
      final key = overviewKey;
      WidgetsBinding.instance.addPostFrameCallback(
        (_) => key.currentState?.newTask(entry.query),
      );
    }
  }

  late final VectorUpdates _updates;
  UpdateWatcher? _watcher;

  @override
  void initState() {
    super.initState();
    restoreTabs();
    if (vectorSaveBeforeUpdate == widget.store.save) {
      vectorSaveBeforeUpdate = _saveWithDrafts;
    }
    _updates = VectorUpdates();
    WidgetsBinding.instance.addObserver(this);
    if (widget.enableAutomaticUpdates && vectorUpdatesEnabled) {
      _watcher = UpdateWatcher(
        onCheck: () => _updates.check(),
        acceptHint: _updates.acceptsHint,
      );
      WidgetsBinding.instance.addPostFrameCallback((_) async {
        final restored = await _updates.restoreOutcome();
        if (restored) await Future<void>.delayed(const Duration(seconds: 5));
        if (mounted) _watcher?.start();
      });
    }
  }

  Future<void> _flushDrafts() async {
    if (_pages.values.any((page) => page.hasUnsavedProjectInput)) {
      throw StateError(
        'Черновик задачи только в памяти. Сохраните задачу или отбросьте черновик.',
      );
    }
    for (final draft in _days.values.toList()) {
      await draft.flush();
    }
    if (_ideas.busy) await _ideas.flush();
    for (final flush in _draftFlushers.values.toList()) {
      await flush();
    }
  }

  Future<void> _saveWithDrafts() async {
    await _flushDrafts();
    if (_page == AppPage.diary) _days[_route.id]?.rememberPosition();
    await widget.store.save();
    await widget.store.saveTabs();
    await widget.store.recovery?.flushForExit();
  }

  @override
  Future<AppExitResponse> didRequestAppExit() async {
    try {
      await _saveWithDrafts();
      return AppExitResponse.exit;
    } catch (error) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Text(
              'Не удалось сохранить данные перед закрытием. $error',
            ),
          ),
        );
      }
      return AppExitResponse.cancel;
    }
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.inactive) widget.store.saveTabs();
    if (state == AppLifecycleState.resumed) _watcher?.requestCheck();
  }

  @override
  void dispose() {
    if (vectorSaveBeforeUpdate == _saveWithDrafts) {
      vectorSaveBeforeUpdate = widget.store.save;
    }
    WidgetsBinding.instance.removeObserver(this);
    _viewWrite?.cancel();
    _clearDiary();
    for (final page in _pages.values) {
      page.releaseProjects();
    }
    _watcher?.dispose();
    _shellFocus.dispose();
    _taskDetails.dispose();
    _stageChrome.dispose();
    _taskChanges.dispose();
    _listChanges.dispose();
    _updates.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    if (!identical(_source, widget.store.document)) {
      // Preserve the import dialog's undo state, discard stale editors.
      if (_page == AppPage.settings &&
          _source.data['activeWs'] == widget.store.document.data['activeWs']) {
        _clearDiary();
        _source = widget.store.document;
        _session.discardDailyDrafts();
        _ideaInputs = Expando<OverviewDraft>();
        for (final page in _pages.values) {
          page.releaseProjects();
        }
        _pages.removeWhere((tab, _) => tab != _session.active);
      } else {
        restoreTabs();
      }
    }
    final size = MediaQuery.sizeOf(context);
    if (_drawer && !_useRail) _closeDrawer();
    final compact = sidebarCompact;
    final projectList = _projectView == ProjectView.list && _project != null;
    final taskList =
        projectList || _page == AppPage.personal || _page == AppPage.home;
    final data = widget.store.document.data;
    if (_live.located case final visit?
        when !taskList || !visit.target.current(data)) {
      _live.located = null;
    }
    if (taskList &&
        _selected != null &&
        !TaskListTarget(data, _selected!).current(data)) {
      _selected = null;
    }
    // The existing Overview tab may itself host the source inspector.
    // Temporarily uncover its input without dropping the selected task.
    final visibleTask = _live.thoughtOrigin == null ? _selected : null;
    final overlay =
        visibleTask != null && size.width < (projectList ? 780 : 1050);
    final calendar =
        _page == AppPage.events ||
        _page == AppPage.projectCalendar ||
        (_page == AppPage.tab && activeTab?['type'] == 'calendar');
    Widget inspector(JsonObject task) => ValueListenableBuilder<int>(
      valueListenable: _taskChanges,
      builder: (context, value, child) => TaskInspector(
        draft: _live.inspectors[task] ??= TaskInspectorDraft(),
        commentDrafts: _commentDrafts,
        focusNode: _taskDetails,
        key: ValueKey((_session.active, task)),
        store: widget.store,
        task: task,
        onOpenChat: ChatQuote.forTask(widget.store.document.data, task) == null
            ? null
            : () => _openMessage(task),
        onOpenQuote: NoteQuote.forTask(widget.store.document.data, task) == null
            ? null
            : () => _openQuote(task),
        onOpenIdea: IdeaInbox(widget.store.document.data).sourceOf(task) == null
            ? null
            : () => _openIdeaSource(task),
        onShowInList: calendar
            ? () => _openLinkedTask(task, calendar: true, show: true)
            : taskList && _live.located == null
            ? _showTaskAction(task)
            : null,
        onCalendarSource: calendar
            ? () => _openLinkedTask(task, calendar: true)
            : null,
        onOpenProject: projectList && _project?['id'] == task['projectId']
            ? null
            : () => _openIdeaProject(task),
        onChanged: () => _listChanges.value++,
        onClose: _closeInspector,
      ),
    );

    return CallbackShortcuts(
      bindings: shortcuts(),
      child: Focus(
        focusNode: _shellFocus,
        autofocus: true,
        child: Scaffold(
          backgroundColor: context.appearance.sidebar,
          body: Stack(
            key: ValueKey(widget.store.document.data['activeWs']),
            children: [
              Column(
                children: [
                  ValueListenableBuilder<int>(
                    valueListenable: _stageChrome,
                    builder: (_, _, _) => topBar(),
                  ),
                  Expanded(
                    child: Stack(
                      children: [
                        ExcludeFocus(
                          excluding: overlay || (_drawer && _useRail),
                          child: Row(
                            children: [
                              if (compact)
                                sidebar(true)
                              else
                                WorkspacePane(
                                  primary: true,
                                  child: sidebar(false),
                                ),
                              Expanded(
                                child: ValueListenableBuilder<int>(
                                  valueListenable: _listChanges,
                                  builder: (_, revision, _) => RepaintBoundary(
                                    child: Material(
                                      color: context.appearance.color(
                                        VectorColor.bg0,
                                      ),
                                      clipBehavior: Clip.hardEdge,
                                      child: RowPreferences(
                                        tasks: TaskAppearance.read(
                                          widget.store,
                                        ),
                                        child: livePages(revision),
                                      ),
                                    ),
                                  ),
                                ),
                              ),
                              if (!overlay && visibleTask != null)
                                SizedBox(width: projectList ? 336 : 384),
                            ],
                          ),
                        ),
                        // Keep one inspector subtree across the dock threshold.
                        // Its EditableText and native input connection stay live.
                        if (visibleTask != null)
                          Positioned(
                            key: const ValueKey('workspace-inspector'),
                            top: 0,
                            bottom: 0,
                            right: 0,
                            width: overlay
                                ? size.width.clamp(0, 384).toDouble()
                                : projectList
                                ? 336
                                : 384,
                            child: ExcludeFocus(
                              excluding: _drawer && _useRail,
                              child: PanelEntrance(
                                right: true,
                                child: inspector(visibleTask),
                              ),
                            ),
                          ),
                        if (_drawer && _useRail) ...[
                          Positioned.fill(
                            child: GestureDetector(
                              behavior: HitTestBehavior.opaque,
                              onTap: toggleSidebar,
                              child: const ColoredBox(color: Colors.black38),
                            ),
                          ),
                          Positioned(
                            left: 0,
                            top: 0,
                            bottom: 0,
                            child: SizedBox(
                              width: context.appearance.primaryWidth
                                  .toDouble()
                                  .clamp(
                                    180.0,
                                    MediaQuery.sizeOf(context).width - 30,
                                  ),
                              child: FocusScope(
                                autofocus: true,
                                child: PanelEntrance(child: sidebar(false)),
                              ),
                            ),
                          ),
                        ],
                      ],
                    ),
                  ),
                ],
              ),
              Positioned(
                right: 0,
                left: 0,
                bottom: 0,
                child: VectorUpdateBanner(updates: _updates),
              ),
              if (switchingSpace)
                const Positioned.fill(
                  child: ModalBarrier(
                    dismissible: false,
                    color: Colors.transparent,
                  ),
                ),
            ],
          ),
        ),
      ),
    );
  }

  void _closeRemoved(JsonObject task) {
    if (!mounted) return;
    if (identical(_live.located?.target.task, task)) {
      _live.located?.dismiss();
    } else if (identical(_selected, task)) {
      setState(() => _selected = null);
    }
  }

  Widget pageContent(int revision) => _page == AppPage.settings
      ? DataSettings(
          store: widget.store,
          onChanged: () {
            if (!mounted) return;
            widget.onAppearanceChanged?.call();
            setState(() {});
          },
        )
      : _page == AppPage.projects || (_projectView != null && _project == null)
      ? ProjectsPage(
          key: catalogKey,
          onContext: projectMenu,
          store: widget.store,
          onChanged: () => setState(() {}),
          open: (id) => visit(
            _session.projectEntry(id, RouteIndex(widget.store.document.data)),
          ),
        )
      : _projectView != null && _project != null
      ? ProjectWorkspace(
          openDiary: openJournal,
          calendarDay: _session.active.embeddedDay,
          calendarReturn: _session.active.embeddedReturn,
          onCalendarChanged: rememberEmbeddedCalendar,
          revealTask: _live.located,
          key: ValueKey(_project!['id']),
          store: widget.store,
          project: _project!,
          session: _live.projects.putIfAbsent(
            _project!['id'] as String,
            ProjectSession.new,
          ),
          openPlan: (id) => visit(
            (page: AppPage.planning, id: id),
            reuse: true,
            validate: true,
          ),
          view: _projectView,
          stageId: stageOf(_route)?.stage,
          onChatTask: _draftFromChat,
          chatReveal: _live.chatReveal,
          openPredecessor: (ref) =>
              visit(stageRoute(ref.projectId, ref.stageId), reuse: true),
          onStage: (stage) {
            final id = _project!['id'] as String;
            if (stage == 'all') {
              _go(AppPage.project, id);
            } else {
              visit(stageRoute(id, stage));
            }
          },
          navigate: _navigateProject,
          openLab: () => openLab(_project!),
          menu: projectMenu,
          selected: _selected?['id'],
          open: (t) {
            setState(() => _selected = t);
            if (t != null && _projectView == ProjectView.list) {
              _taskDetails.requestFocus();
            }
          },
          changed: () => _taskChanges.value++,
        )
      : _page == AppPage.tab
      ? tabScreen(revision)
      : _page == AppPage.knowledge
      ? KnowledgePage(
          store: widget.store,
          registerFlush: _registerFlush,
          session: _live.knowledge,
        )
      : _page == AppPage.note
      ? noteScreen()
      : _page == AppPage.ai
      ? AiPage(store: widget.store, projectId: _route.id)
      : _page == AppPage.chat
      ? ChatWorkspace(
          store: widget.store,
          onTask: _draftFromChat,
          reveal: _live.chatReveal,
        )
      : _page == AppPage.planning
      ? PlanningPage(
          key: ValueKey(_route),
          store: widget.store,
          initialNodeId: _route.id,
          initialView: _live.planView,
          openLinked: _openPlanningLink,
          registerFlush: _registerFlush,
        )
      : _page == AppPage.focus
      ? FocusPage(
          store: widget.store,
          open: (key) {
            if (key.type == 'project') {
              _go(AppPage.project, key.id);
              return;
            }
            if (key.type == 'list') {
              _go(key.id == 'home' ? AppPage.home : AppPage.personal);
              return;
            }
            final task = (widget.store.document.data['tasks'] as List)
                .cast<JsonObject>()
                .where((t) => t['id'] == key.id)
                .singleOrNull;
            _openLinkedTask(task);
          },
        )
      : _page == AppPage.mine
      ? MinePage(
          key: _live.tasks,
          state: _session.active.taskView,
          onViewChange: _rememberTaskView,
          selected: _selected?['id'],
          revision: revision,
          store: widget.store,
          onRowChange: () => _taskChanges.value++,
          onDeleted: _closeRemoved,
          openTask: (t) {
            setState(() => _selected = t);
            _taskDetails.requestFocus();
          },
          openSource: (id) => id == "personal"
              ? _go(AppPage.personal)
              : id == "home"
              ? _go(AppPage.home)
              : _go(AppPage.project, id),
        )
      : _page == AppPage.overview
      ? OverviewPage(
          key: overviewKey,
          draft: _ideaDraft,
          openMessage: _openProposalMessage,
          store: widget.store,
          revision: revision,
          openTask: (t) => setState(() {
            _live.thoughtOrigin = null;
            _selected = t;
          }),
          openProject: (id) => _go(AppPage.project, id),
          openFocus: () => _go(AppPage.focus),
          ideas: _ideas,
          opened: _session.recentNotes,
          openLab: openLab,
          editCapture: _editCapture,
          returnAction: switch (_live.thoughtOrigin) {
            final from? => (label: _returnLabel(from), back: _back),
            null => null,
          },
          openHome: () => _go(AppPage.home),
          openGoal: (id) => _go(AppPage.planning, id),
          createProject: () => withCatalog((p) => p.edit()),
          createEvent: () {
            if (!visit((page: AppPage.events, id: null))) return;
            final key = _live.events;
            WidgetsBinding.instance.addPostFrameCallback(
              (_) => key.currentState?.edit(),
            );
          },
          openProjects: () => _go(AppPage.projects),
          openEvents: () => _go(AppPage.events),
          openEvent: (id) => _go(AppPage.events, id),
        )
      : _page == AppPage.diary
      ? DiaryPage(
          clock: widget.diaryClock,
          history: _live.diaryHistory,
          onCalendar: openCalendar,
          dayRequest: _live.dayRequest,
          key: ValueKey(_route),
          draft: _days.putIfAbsent(
            _route.id!,
            () => DiaryDraft(widget.store, _route.id!),
          ),
          onToday: () => browseJournalDay(diaryRoute(widget.diaryClock()).id!),
          onDay: browseJournalDay,
          draftFor: (day) => _days[day],
          resolveDay: (day) =>
              _days.putIfAbsent(day, () => DiaryDraft(widget.store, day)),
        )
      : _page == AppPage.events
      ? EventsPage(
          openDiary: openJournal,
          key: _route.id == null ? _live.events : ValueKey(_route),
          initialEventId: _route.id,
          initialDay: _session.active.calendarDay,
          dayView: _route.id == null ? _session.active.dayView : null,
          initialAgenda: _session.active.agenda,
          initialWeekReturn: _session.active.calendarReturn,
          onViewChanged: _route.id != null
              ? null
              : (day, agenda, origin) {
                  if (_page != AppPage.events || _route.id != null) return;
                  _session.active.calendarDay = day;
                  _session.active.calendarReturn = origin;
                  _session.active.agenda = agenda;
                  _rememberTaskView();
                },
          store: widget.store,
          revision: revision,
          openTask: (t) => setState(() => _selected = t),
        )
      : TaskListPage(
          key: _page == AppPage.home ? _live.home : _live.personal,
          view: _session.active.daily(_page.name),
          onViewChange: _rememberTaskView,
          store: widget.store,
          list: _page.name,
          inspectedTask: _selected,
          revealTask: _live.located,
          onDeleted: _closeRemoved,
          revision: revision,
          onOpen: (t) => setState(() => _selected = t),
          onRowChange: () => _taskChanges.value++,
        );
}
