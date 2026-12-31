part of 'shell_page.dart';

/// Let the focused editor (including IME and search fields) handle its own
/// navigation. A no-op CallbackShortcuts callback would still consume the key.
class _HistoryKey extends SingleActivator {
  const _HistoryKey(super.trigger) : super(alt: true, includeRepeats: false);

  @override
  bool accepts(KeyEvent event, HardwareKeyboard state) {
    if (!super.accepts(event, state)) return false;
    final ctx = FocusManager.instance.primaryFocus?.context;
    return ctx?.widget is! EditableText &&
        ctx?.findAncestorWidgetOfExactType<EditableText>() == null;
  }
}

typedef _ThoughtOrigin = ({
  WorkingTab tab,
  AppRoute route,
  TaskListTarget? task,
});

/// Live editors are created only after the user activates their tab. Keep the
/// last widget configuration for hidden tabs so the current route cannot
/// leak into them when the toolbar or the task inspector rebuilds.
class _LivePage {
  final overview = GlobalKey<OverviewPageState>();
  final tasks = GlobalKey<MinePageState>();
  final home = GlobalKey<TaskListPageState>();
  final personal = GlobalKey<TaskListPageState>();
  final projects = <String, ProjectSession>{};
  bool get hasUnsavedProjectInput =>
      projects.values.any((session) => session.hasUnsavedInput);
  void releaseProjects() {
    for (final session in projects.values) {
      session.close();
    }
    projects.clear();
  }

  final events = GlobalKey<EventsPageState>();
  int dayRequest = 0;
  final diaryHistory = DiarySearchHistory();
  ({WorkingTab tab, AppRoute route, String day})? calendarOrigin;
  final catalog = GlobalKey<ProjectsPageState>();
  final knowledge = KnowledgeSession();
  final storage = PageStorageBucket();
  RevealQuote? reveal;
  LabSearchRequest? searchRequest;
  LabCapture? capture;
  _ThoughtOrigin? thoughtOrigin;
  final inspectors = Expando<TaskInspectorDraft>();
  LabBacklinkRequest? backlink;
  ChatReveal? chatReveal;
  PlanningView? planView;
  JsonObject? task;
  TaskReveal? located;
  ({WorkingTab tab, AppRoute route, String? day})? taskOrigin;
  FocusNode? lastInput;
  FocusNode? inspectorOrigin;
  Widget? child;
  Size? lastSize;

  // Offstage still lays out its descendants. Opening a side inspector in
  // another tab must not reflow an invisible editor or clamp its scroll.
  Widget viewport(bool visible) => LayoutBuilder(
    builder: (_, box) {
      if (visible || lastSize == null) lastSize = box.biggest;
      final size = lastSize!;
      return OverflowBox(
        alignment: Alignment.topLeft,
        minWidth: size.width,
        maxWidth: size.width,
        minHeight: size.height,
        maxHeight: size.height,
        child: child,
      );
    },
  );
}

extension _ShellNavigation on _MyHomePageState {
  String get space => widget.store.document.data['activeWs'].toString();

  void restoreTabs() {
    _drawer = false;
    _drawerOrigin = null;
    _clearDiary();
    _source = widget.store.document;
    for (final page in _pages.values) {
      page.releaseProjects();
    }
    _pages.clear();
    // Unfocusing the previous workspace must not strand Ctrl+K on the root.
    if (_shellFocus.context != null) _shellFocus.requestFocus();
    _session = WorkingTabs(
      saved: widget.store.localTabs[space],
      index: RouteIndex(widget.store.document.data),
    );
  }

  Widget livePages(int revision) {
    final active = _session.active;
    _live.child = pageContent(revision);
    return Stack(
      fit: StackFit.expand,
      children: [
        for (final entry in _pages.entries)
          if (entry.value.child != null)
            Offstage(
              key: ObjectKey(entry.key),
              offstage: entry.key != active,
              child: TickerMode(
                enabled: entry.key == active,
                child: ExcludeFocus(
                  excluding: entry.key != active,
                  child: PageStorage(
                    bucket: entry.value.storage,
                    child: entry.value.viewport(entry.key == active),
                  ),
                ),
              ),
            ),
      ],
    );
  }

  void _rememberInput() {
    final node = FocusManager.instance.primaryFocus;
    final ctx = node?.context;
    if (_selected != null) {
      _live.lastInput = null;
      TaskInspector.rememberFocus(ctx);
    }
    if (ctx == null ||
        ModalRoute.of(ctx)?.isCurrent != true ||
        ctx.findAncestorWidgetOfExactType<EditableText>() == null) {
      return;
    }
    if (ctx.findAncestorWidgetOfExactType<PageStorage>()?.bucket ==
        _live.storage) {
      _live.lastInput = node;
    }
  }

  void closeWorkingTab(WorkingTab tab) {
    if (_pages[tab]?.hasUnsavedProjectInput == true) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(
          content: Text(
            'Черновик задачи только в памяти. Сохраните задачу или отбросьте черновик перед закрытием вкладки.',
          ),
        ),
      );
      return;
    }
    _session.close(tab);
  }

  void changeTabs(VoidCallback action, {bool stageOnly = false}) {
    if (switchingSpace) return;
    _rememberInput();
    final old = _session.active, previous = _route;
    void apply() {
      action();
      _pages.removeWhere((tab, page) {
        if (_session.tabs.contains(tab)) return false;
        page.releaseProjects();
        return true;
      });
      if (old == _session.active && previous != _route) {
        _live.lastInput = null;
        _live.reveal = null;
        _live.located = null;
        _live.taskOrigin = null;
        _live.searchRequest = null;
        _live.capture = null;
        _live.thoughtOrigin = null;
        _live.backlink = null;
        _live.chatReveal = null;
      }
      if (old != _session.active || previous != _route) {
        _drawer = false;
        _drawerOrigin = null;
        // A hover from the previous page must not intercept Escape in a dialog.
        Tooltip.dismissAllToolTips();
        if (_pages[old]?.thoughtOrigin?.tab == _session.active) {
          _pages[old]?.thoughtOrigin = null;
        }
        // Never keep two editable copies of a note. An old controller could
        // otherwise overwrite a newer draft on the next exit / update flush.
        if (_page == AppPage.note) {
          _session.recordNote(_route.id);
          _pages.removeWhere((tab, page) {
            if (tab == _session.active || tab.route != _route) return false;
            page.releaseProjects();
            return true;
          });
        }
        if (old != _session.active) _listChanges.value++;
        _shellFocus.requestFocus();
        if (old == _session.active) _selected = null;
        final task = _selected;
        if (task != null &&
            !(widget.store.document.data['tasks'] as List).contains(task)) {
          _selected = null;
        }
      }
      widget.store.rememberTabs(space, _session.encode());
      unawaited(widget.store.saveTabs());
    }

    // Moving inside one project leaves the outer navigation and window intact.
    if (stageOnly) {
      apply();
      _stageChrome.value++;
      _listChanges.value++;
    } else {
      _refreshShell(apply);
    }
  }

  void unavailable() {
    ScaffoldMessenger.of(context).showSnackBar(
      const SnackBar(content: Text('Объект удалён или больше недоступен')),
    );
  }

  void reopenTab() =>
      _session.reopen(index: RouteIndex(widget.store.document.data));

  bool visit(
    AppRoute target, {
    bool separate = false,
    bool background = false,
    bool reuse = false,
    bool withinDiary = false,
    bool validate = false,
  }) {
    if (target.page == AppPage.tab) {
      final tab = uniqueTabItem(tabs, target.id);
      if (tab != null && tab['type'] == 'shared') {
        if (tabDocument(widget.store.document.data, tab) == null) {
          unavailable();
          return false;
        }
        target = noteRoute(tab['projectId'], tab['targetId']);
        reuse = true;
      }
    }
    if (target.page == AppPage.diary && target.id == null) {
      target = diaryRoute(widget.diaryClock());
    }
    if ((validate || reuse) &&
        !RouteIndex(widget.store.document.data).exists(target)) {
      unavailable();
      return false;
    }
    var accepted = false;
    final closingDrawer = _drawer;
    if (!background) _drawer = false;
    changeTabs(
      () => accepted = _session.visit(
        target,
        separate: separate,
        background: background,
        reuse: reuse,
        withinDiary: withinDiary,
      ),
      stageOnly:
          !reuse &&
          !separate &&
          !background &&
          !closingDrawer &&
          _selected == null &&
          target != _route &&
          (_page == AppPage.project || _page == AppPage.stage) &&
          (target.page == AppPage.project || target.page == AppPage.stage) &&
          projectOf(target) == projectOf(_route),
    );
    if (!accepted && !switchingSpace) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(
          content: Text('Открыто 80 вкладок. Закройте одну из них.'),
        ),
      );
    }
    return accepted;
  }

  void browseJournalDay(String day) {
    if (visit(
      (page: AppPage.diary, id: day),
      withinDiary: true,
      validate: true,
    )) {
      _live.dayRequest++;
    }
  }

  void rememberEmbeddedCalendar(String? day, bool agenda, String? origin) {
    if (_page != AppPage.projectCalendar && _page != AppPage.tab) return;
    _session.active.embeddedCalendar = day == null
        ? null
        : (owner: _route, day: day, origin: origin);
    _rememberTaskView();
  }

  bool _canReturnToCalendar(WorkingTab tab, String? day) {
    final route = tab.route;
    final data = widget.store.document.data;
    final index = RouteIndex(data);
    if (!index.exists(route) || index.trail(route) == null) return false;
    if (route.page == AppPage.events) {
      return route.id != null || tab.calendarDay == day;
    }
    if (tab.embeddedDay != day) return false;
    final id = route.page == AppPage.tab
        ? (index.custom[route.id]?['projectId'])
        : route.id;
    return id == null ||
        id == '' ||
        calendarProjects(data).any((p) => p['id'] == id);
  }

  void locateTask(TaskListTarget target) {
    final owner = _live;
    if (!identical(owner.task, target.task) ||
        !target.current(widget.store.document.data)) {
      _refreshShell(() => _selected = null);
      unavailable();
      return;
    }
    final origin = owner.taskOrigin;
    late final TaskReveal visit;
    void finish({bool calendar = false}) {
      if (!mounted || owner.located != visit || owner != _live) return;
      _refreshShell(() {
        owner.located = null;
        _selected = null;
      });
      _shellFocus.requestFocus();
      if (!calendar || origin == null) return;
      if (_session.tabs.contains(origin.tab) &&
          origin.tab.route == origin.route &&
          _canReturnToCalendar(origin.tab, origin.day)) {
        activateTab(origin.tab);
      } else {
        unavailable();
      }
    }

    visit = TaskReveal(
      target,
      () => finish(),
      calendar: origin == null ? null : () => finish(calendar: true),
    );
    _refreshShell(() {
      _selected = null;
      owner.located = visit;
    });
  }

  void openJournal(String day) {
    final origin = (tab: _session.active, route: _route, day: day);
    if (!visit(
      (page: AppPage.diary, id: day),
      separate: true,
      reuse: true,
      validate: true,
    )) {
      return;
    }
    _live.calendarOrigin = origin;
    _live.dayRequest++;
  }

  void openCalendar(String day) {
    final origin = _live.calendarOrigin;
    if (origin != null &&
        day == origin.day &&
        _session.tabs.contains(origin.tab) &&
        origin.tab.route == origin.route &&
        _canReturnToCalendar(origin.tab, day)) {
      activateTab(origin.tab);
      return;
    }
    if (!visit(
      (page: AppPage.events, id: null),
      separate: true,
      reuse: true,
      validate: true,
    )) {
      return;
    }
    final page = _live;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted && identical(_live, page)) {
        page.events.currentState?.showDay(day);
      }
    });
  }

  void _resumeFocus(FocusNode? node, WorkingTab tab) {
    if (node == null) return;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      // The editor and diary may request default focus on reactivation.
      // Prefer the precise input that the user left, if still available.
      scheduleMicrotask(() {
        if (!mounted ||
            _session.active != tab ||
            node.context?.mounted != true ||
            !node.canRequestFocus ||
            !TickerMode.getValuesNotifier(node.context!).value.enabled ||
            ModalRoute.of(context)?.isCurrent != true) {
          return;
        }
        node.requestFocus();
      });
    });
  }

  void _closeInspector() {
    final origin = _live.inspectorOrigin;
    _live.inspectorOrigin = null;
    _refreshShell(() => _selected = null);
    _resumeFocus(origin ?? _shellFocus, _session.active);
  }

  void activateTab(WorkingTab tab) {
    if (!_session.tabs.contains(tab)) return;
    changeTabs(() => _session.active = tab);
    _resumeFocus(_live.lastInput, tab);
  }

  void cycle(int step) {
    final list = _session.tabs;
    activateTab(list[(list.indexOf(_session.active) + step) % list.length]);
  }

  void sidebarGo(AppPage page, [String? id]) {
    final keys = HardwareKeyboard.instance;
    final target =
        page == AppPage.project && id != null && !keys.isControlPressed
        ? _session.projectEntry(id, RouteIndex(widget.store.document.data))
        : (page: page, id: id);
    visit(
      target,
      reuse: !keys.isControlPressed,
      separate: keys.isControlPressed,
      background: keys.isControlPressed && !keys.isShiftPressed,
    );
  }

  Widget middleOpen(AppPage page, Widget child, [String? id]) => Listener(
    behavior: HitTestBehavior.translucent,
    onPointerDown: (e) {
      if (e.buttons == kMiddleMouseButton) {
        visit((page: page, id: id), separate: true, background: true);
      }
    },
    child: child,
  );

  void _closeDrawer() {
    _drawer = false;
    _resumeFocus(_drawerOrigin, _session.active);
    _drawerOrigin = null;
  }

  void toggleSidebar() {
    if (_useRail) {
      _refreshShell(() {
        if (_drawer) {
          _closeDrawer();
        } else {
          _drawerOrigin = FocusManager.instance.primaryFocus;
          _drawer = true;
        }
      });
    } else {
      _drawer = false;
      changeTabs(() => _session.compact = !_session.compact);
    }
  }

  void fold(String group) => changeTabs(() {
    if (!_session.folded.remove(group)) _session.folded.add(group);
  });

  Map<ShortcutActivator, VoidCallback> shortcuts() {
    const keys = [
      LogicalKeyboardKey.digit1,
      LogicalKeyboardKey.digit2,
      LogicalKeyboardKey.digit3,
      LogicalKeyboardKey.digit4,
      LogicalKeyboardKey.digit5,
      LogicalKeyboardKey.digit6,
      LogicalKeyboardKey.digit7,
      LogicalKeyboardKey.digit8,
      LogicalKeyboardKey.digit9,
    ];
    return {
      const SingleActivator(
        LogicalKeyboardKey.keyM,
        control: true,
        shift: true,
      ): _captureIdea,
      if (_page != AppPage.planning && _page != AppPage.note) ...{
        for (final key in [
          LogicalKeyboardKey.equal,
          LogicalKeyboardKey.numpadAdd,
        ])
          SingleActivator(key, control: true): () => _stepScale(1),
        const SingleActivator(
          LogicalKeyboardKey.equal,
          control: true,
          shift: true,
        ): () =>
            _stepScale(1),
        for (final key in [
          LogicalKeyboardKey.minus,
          LogicalKeyboardKey.numpadSubtract,
        ])
          SingleActivator(key, control: true): () => _stepScale(-1),
        const SingleActivator(LogicalKeyboardKey.digit0, control: true): () =>
            _saveScale(100),
      },
      if (_drawer && _useRail)
        const SingleActivator(LogicalKeyboardKey.escape): toggleSidebar,
      if (!_drawer && _selected == null && _live.located != null)
        const SingleActivator(LogicalKeyboardKey.escape):
            _live.located!.dismiss,
      if ((_page == AppPage.personal || _page == AppPage.home) &&
          _selected == null)
        const SingleActivator(LogicalKeyboardKey.keyN, control: true): () =>
            (_page == AppPage.home ? _live.home : _live.personal).currentState
                ?.focusNewTask(),
      if (_page == AppPage.mine && _selected == null)
        const SingleActivator(LogicalKeyboardKey.keyF, control: true): () =>
            _live.tasks.currentState?.focusSearch(),
      const SingleActivator(LogicalKeyboardKey.keyK, control: true): search,
      const SingleActivator(
        LogicalKeyboardKey.keyA,
        control: true,
        shift: true,
      ): () =>
          _manageTabs(RouteIndex(widget.store.document.data)),
      const SingleActivator(LogicalKeyboardKey.keyT, control: true): () =>
          search(separate: true),
      const SingleActivator(
        LogicalKeyboardKey.keyT,
        control: true,
        shift: true,
      ): () =>
          changeTabs(reopenTab),
      const SingleActivator(LogicalKeyboardKey.keyW, control: true): () =>
          changeTabs(() => closeWorkingTab(_session.active)),
      const SingleActivator(LogicalKeyboardKey.keyD, control: true): () =>
          changeTabs(_session.bookmark),
      const SingleActivator(LogicalKeyboardKey.keyB, control: true):
          toggleSidebar,
      const SingleActivator(LogicalKeyboardKey.comma, control: true): () =>
          _go(AppPage.settings),
      const _HistoryKey(LogicalKeyboardKey.arrowLeft): _back,
      const _HistoryKey(LogicalKeyboardKey.arrowRight): _forward,
      const SingleActivator(LogicalKeyboardKey.tab, control: true): () =>
          cycle(1),
      const SingleActivator(
        LogicalKeyboardKey.tab,
        control: true,
        shift: true,
      ): () =>
          cycle(-1),
      const SingleActivator(LogicalKeyboardKey.pageUp, control: true): () =>
          cycle(-1),
      const SingleActivator(LogicalKeyboardKey.pageDown, control: true): () =>
          cycle(1),
      for (var i = 0; i < keys.length; i++)
        SingleActivator(keys[i], control: true): () {
          if (i == 8) {
            activateTab(_session.tabs.last);
          } else if (i < _session.tabs.length) {
            activateTab(_session.tabs[i]);
          }
        },
      for (var i = 0; i < keys.length; i++)
        SingleActivator(keys[i], alt: true): () {
          if (i < _session.links.length) {
            visit(_session.links[i].route, reuse: true);
          }
        },
    };
  }
}
