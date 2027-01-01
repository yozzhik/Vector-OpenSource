part of 'shell_page.dart';

/// Screens of the content area that depend on the shell: the laboratory
/// of a project, its notes, and the screen of a custom tab.
extension _ShellContent on _MyHomePageState {
  void openLab(JsonObject project, [String? noteId]) {
    final first = (project['notes'] as List).firstOrNull;
    visit(noteRoute(project['id'], noteId ?? first?['id'] ?? ''), reuse: true);
  }

  void _returnFromThought(_ThoughtOrigin from, WorkingTab overviewTab) {
    if (!mounted || switchingSpace) return;
    _live.thoughtOrigin = null;
    final data = widget.store.document.data;
    if (_session.tabs.contains(from.tab) &&
        from.tab.route == from.route &&
        identical(_pages[from.tab]?.task, from.task?.task) &&
        (from.task?.current(data) ?? true) &&
        RouteIndex(data).exists(from.route)) {
      activateTab(from.tab);
      return;
    }
    if (_session.tabs.contains(overviewTab) && overviewTab.route == overview) {
      activateTab(overviewTab);
    } else {
      visit(overview, separate: true, reuse: true);
    }
    ScaffoldMessenger.of(context).showSnackBar(
      const SnackBar(
        content: Text(
          'Исходная вкладка изменилась или закрыта. Открыт «Обзор».',
        ),
      ),
    );
  }

  void _editCapture(
    JsonObject project,
    JsonObject note, {
    required bool fromInput,
  }) {
    final origin = _session.active;
    final from = fromInput ? _live.thoughtOrigin : null;
    if (!visit(
      noteRoute(project['id'], note['id']),
      separate: true,
      reuse: true,
    )) {
      return;
    }
    _live.capture = LabCapture(note, () {
      if (from != null) {
        _returnFromThought(from, origin);
      } else if (_session.tabs.contains(origin) && origin.route == overview) {
        activateTab(origin);
      } else {
        visit(overview, separate: true, reuse: true);
      }
    }, returnLabel: from == null ? null : _returnLabel(from));
    _pages[origin]?.thoughtOrigin = null;
  }

  String _returnLabel(_ThoughtOrigin from) =>
      from.task == null ? 'К списку' : 'К задаче';

  Future<void> openLabTarget(LabTarget target) async {
    switch (target.type) {
      case LabTargetType.stage:
        final route = stageRoute(target.project['id'] as String, target.id);
        if (!RouteIndex(widget.store.document.data).exists(route)) {
          ScaffoldMessenger.of(context).showSnackBar(
            const SnackBar(
              content: Text('Этап удалён или этапы проекта отключены'),
            ),
          );
          return;
        }
        visit(route, reuse: true);
        return;
      case LabTargetType.project:
        visit((
          page: AppPage.project,
          id: target.project['id'] as String,
        ), reuse: true);
        return;
      case LabTargetType.task:
        _openLinkedTask(target.item);
        return;
      case LabTargetType.file:
        final file = target.item;
        if (file == null) return;
        try {
          await saveAttachmentToDisk(
            file,
            store: widget.store,
            available: () => mounted,
          );
        } catch (error) {
          if (mounted) {
            ScaffoldMessenger.of(context).showSnackBar(
              SnackBar(content: Text('Не удалось сохранить файл. $error')),
            );
          }
        }
        return;
      case LabTargetType.note:
        openLab(target.project, target.id);
        return;
    }
  }

  Future<JsonObject?> _draftFromNote(
    JsonObject project,
    JsonObject note,
    String body,
    int start,
    int end,
  ) => _reviewSource(
    (data) => NoteSource(data, project, note, body, start, end),
  );

  Future<void> _draftFromChat(
    JsonObject message,
    TextSelection? selection, {
    JsonObject? proposal,
  }) async {
    final result = await _reviewSource(
      (data) => ChatSource(
        data,
        message,
        start: selection?.start ?? 0,
        end: selection?.end,
        proposal: proposal,
      ),
    );
    if (mounted && result != null) {
      _refreshShell(() => _selected = result);
    }
  }

  Future<JsonObject?> _reviewSource(
    TaskSource Function(JsonObject) make,
  ) async {
    if (switchingSpace || _ideas.busy) return null;
    final document = widget.store.document;
    try {
      final source = make(document.data);
      final result = await showTaskDraft(
        context,
        _ideas,
        IdeaTaskDraft.from(source),
      );
      if (!mounted || !identical(document, widget.store.document)) return null;
      return result;
    } on StateError catch (e) {
      if (mounted) {
        ScaffoldMessenger.of(context)
            .showSnackBar(SnackBar(content: Text(e.message)));
      }
      return null;
    }
  }

  VoidCallback _backToTask(JsonObject data, JsonObject task) {
    final from = _session.active;
    return () {
      if (!identical(widget.store.document.data, data) ||
          !(data['tasks'] as List).contains(task)) {
        unavailable();
        return;
      }
      if (_session.tabs.contains(from) && _session.active != from) {
        activateTab(from);
      }
      _refreshShell(() => _selected = task);
    };
  }

  Future<bool?> _confirmQuote({
    required String title,
    required String source,
    required String? warning,
    required String? text,
    required String label,
  }) => showVectorDialog<bool>(
    context: context,
    builder: (ctx) => VectorDialog(
      title: Text(title),
      content: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.stretch,
        spacing: 12,
        children: [
          Text(source, style: const TextStyle(fontWeight: FontWeight.w600)),
          if (warning != null)
            Text(
              warning,
              style: TextStyle(
                color: context.appearance.color(VectorColor.accent),
              ),
            ),
          if (text != null)
            Container(
              decoration: BoxDecoration(
                border: Border(
                  left: BorderSide(
                    width: 2,
                    color: context.appearance.color(VectorColor.accent),
                  ),
                ),
              ),
              padding: const EdgeInsets.only(left: 12),
              constraints: const BoxConstraints(maxHeight: 260),
              child: SingleChildScrollView(child: SelectableText(text)),
            ),
        ],
      ),
      confirmLabel: warning == null ? label : 'К задаче',
      onConfirm: () => Navigator.pop(ctx, warning == null),
    ),
  );

  Future<void> _openMessage(JsonObject task) async {
    final data = widget.store.document.data;
    final quote = ChatQuote.forTask(data, task);
    if (quote == null) {
      unavailable();
      return;
    }
    final allowed = quote.readable(data);
    final message = quote.resolve(data);
    final open = await _confirmQuote(
      title: 'Сообщение чата',
      source: quote.label(data),
      warning: !allowed
          ? 'Нет доступа к источнику. Цитата скрыта.'
          : message == null
          ? 'Сообщение изменено, перенесено или удалено. Сохранена исходная цитата.'
          : null,
      text: allowed ? quote.text : null,
      label: 'К сообщению',
    );
    if (!mounted || open != true) return;
    if (message == null ||
        !identical(widget.store.document.data, data) ||
        !identical(message, quote.resolve(data)) ||
        !(data['tasks'] as List).contains(task)) {
      unavailable();
      return;
    }
    _revealMessage(quote, _backToTask(data, task));
  }

  void _openProposalMessage(ChatQuote quote) {
    final from = _session.active;
    final data = widget.store.document.data;
    if (quote.resolve(data) == null) {
      unavailable();
      return;
    }
    _revealMessage(quote, () {
      if (!_session.tabs.contains(from) ||
          !identical(data, widget.store.document.data)) {
        return;
      }
      activateTab(from);
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted &&
            _session.active == from &&
            quote.readable(widget.store.document.data)) {
          overviewKey.currentState?.openProposals();
        }
      });
    }, backLabel: 'К предложениям');
  }

  void _revealMessage(
    ChatQuote quote,
    VoidCallback back, {
    String backLabel = 'К задаче',
  }) {
    final general = quote.room == 'general';
    if (!visit(
      (
        page: general ? AppPage.chat : AppPage.projectChat,
        id: general ? null : quote.room,
      ),
      reuse: true,
      separate: true,
    )) {
      return;
    }
    _refreshShell(() {
      _selected = null;
      _live.chatReveal = ChatReveal(quote, () {
        _refreshShell(() => _live.chatReveal = null);
        back();
      }, backLabel: backLabel);
    });
  }

  Future<void> _openQuote(JsonObject task) async {
    final data = widget.store.document.data;
    final quote = NoteQuote.forTask(data, task);
    if (quote == null) {
      unavailable();
      return;
    }
    final note = quote.resolve(data);
    final exact = note != null && quote.matches(note['body']?.toString() ?? '');
    final open = await _confirmQuote(
      title: 'Фрагмент заметки',
      source: note?['title']?.toString() ?? quote.title,
      warning: exact
          ? null
          : note == null
          ? 'Заметка удалена или недоступна. Сохранена исходная цитата.'
          : 'Текст изменился или фрагмент остался в черновике. Точное место не подтверждено.',
      text: quote.text,
      label: 'К фрагменту',
    );
    if (!mounted ||
        open != true ||
        !identical(widget.store.document.data, data)) {
      return;
    }
    if (!identical(note, quote.resolve(data)) ||
        !quote.matches(note?['body']?.toString() ?? '')) {
      unavailable();
      return;
    }
    final back = _backToTask(data, task);
    if (!visit(
      noteRoute(quote.projectId, quote.noteId),
      reuse: true,
      separate: true,
    )) {
      return;
    }
    _refreshShell(() {
      _selected = null;
      _live.reveal = RevealQuote(quote, back);
    });
  }

  Widget noteScreen({JsonObject? linkedProject, JsonObject? linkedNote}) {
    final page = _live;
    final segments = Uri.tryParse(_route.id ?? '')?.pathSegments;
    final project =
        linkedProject ??
        (widget.store.document.data['projects'] as List)
            .cast<JsonObject>()
            .where((p) => p['id'] == segments?.firstOrNull)
            .firstOrNull;
    if (project == null) return const Center(child: Text('Проект не найден'));
    if (!readableTaskProject(project)) {
      return const Center(child: Text('Проект недоступен'));
    }
    final current = linkedNote ?? activeNote?.note;
    if (current != null &&
        !identical(uniqueTabItem(project['notes'], current['id']), current)) {
      return const Center(child: Text('Заметка недоступна'));
    }
    return ProjectWorkspace(
      key: ValueKey("lab:${project['id']}"),
      store: widget.store,
      project: project,
      menu: projectMenu,
      openLab: () => openLab(project, activeNote?.note['id']),
      selected: _selected?['id'],
      open: (t) => _refreshShell(() => _selected = t),
      changed: () => _taskChanges.value++,
      navigate: (v) => _navigateProject(v, project['id']),
      lab: (header) => ProjectNotes(
        openEditors: _draftFlushers.keys,
        commitTask: _editTabTask,
        capture: page.capture,
        layout: _session.active.lab,
        onLayoutChanged: _rememberTaskView,
        store: widget.store,
        projectHeader: header,
        showNoteTask: (note, body, start, end) =>
            _draftFromNote(project, note, body, start, end),
        openTask: (task) => _refreshShell(() => _selected = task),
        reveal: page.reveal,
        backlink: page.backlink,
        openBacklink: (request) {
          final target = noteRoute(
            request.source.project['id'],
            request.source.note['id'],
          );
          if (visit(target, reuse: true, separate: request.separate)) {
            _refreshShell(() => _live.backlink = request);
          }
        },
        searchRequest: page.searchRequest,
        openSearch: (request) {
          if (visit(noteRoute(project['id'], request.id), reuse: true)) {
            _refreshShell(() => _live.searchRequest = request);
          }
        },
        key: ValueKey(project['id']),
        project: project,
        current: current,
        pinNote: (note) => pinProjectNote(project, note),
        projects: (widget.store.document.data['projects'] as List)
            .cast<JsonObject>(),
        tasks: (widget.store.document.data['tasks'] as List).cast<JsonObject>(),
        openNote: openLab,
        select: (id) => openLab(project, id),
        commit: applyChange,
        commitWithOwnError: (change, rollback) =>
            applyChange(change, rollback, showError: false),
        openTarget: openLabTarget,
        registerFlush: _registerFlush,
      ),
    );
  }

  Future<bool> _editTabTask(VoidCallback change, VoidCallback rollback) async {
    if (_tabTaskBusy) return false;
    try {
      return await applyChange(
        () {
          _tabTaskBusy = true;
          change();
          _taskChanges.value++;
        },
        () {
          rollback();
          _taskChanges.value++;
        },
      );
    } finally {
      if (mounted) _refreshShell(() => _tabTaskBusy = false);
    }
  }

  Widget tabScreen(int revision) {
    final tab = activeTab;
    if (tab == null) return const Center(child: Text('Вкладка не найдена'));
    final projectId = tab['projectId'] as String? ?? '';
    final data = widget.store.document.data;
    final projects = (data['projects'] as List).cast<JsonObject>();
    final project = projects.where((p) => p['id'] == projectId).firstOrNull;
    final readableIds = {
      for (final row in projects)
        if (readableTaskProject(row)) row['id'],
    };
    final ids = projectId.isEmpty ? null : <String>{projectId};
    void open(JsonObject? t) => _refreshShell(() => _selected = t);
    Widget content;
    switch (tab['type']) {
      case 'shared':
        final note = tabDocument(data, tab);
        if (note == null || project == null) {
          return const Center(child: Text('Заметка недоступна'));
        }
        return noteScreen(linkedProject: project, linkedNote: note);
      case 'map':
        final map = tabDocument(data, tab);
        if (map == null) return const Center(child: Text('Карта недоступна'));
        final space = data['activeWs'];
        bool writable() =>
            mounted &&
            identical(widget.store.document.data, data) &&
            data['activeWs'] == space &&
            identical(uniqueTabItem(tabs, tab['id']), tab) &&
            identical(tabDocument(data, tab), map) &&
            !tabLocked(tab) &&
            !tabLocked(map) &&
            TaskActionTarget.canWriteWorkspace(data) &&
            (projectId.isEmpty ||
                project != null &&
                    identical(tabProject(data, tab), project) &&
                    !tabLocked(project));
        content = MindMapTab(
          map: map,
          projectTitle: project?['title'],
          save: !writable()
              ? null
              : (next, snapshot) async {
                  if (!writable() || jsonEncode(map) != snapshot) return false;
                  if (projectId.isEmpty) {
                    final name = tab['title'];
                    return applyChange(
                      () {
                        tab['mindMap'] = next;
                        if (map['title'] != next['title']) {
                          tab['title'] = next['title'];
                        }
                      },
                      () {
                        tab['mindMap'] = map;
                        tab['title'] = name;
                      },
                    );
                  }
                  final rows = project!['mindMaps'] as List;
                  final i = rows.indexOf(map);
                  return applyChange(() => rows[i] = next, () => rows[i] = map);
                },
        );

      case 'project':
        content = project == null
            ? const Center(child: Text('Проект не найден'))
            : ProjectWorkspace(
                openDiary: openJournal,
                calendarDay: _session.active.embeddedDay,
                calendarReturn: _session.active.embeddedReturn,
                onCalendarChanged: rememberEmbeddedCalendar,
                key: ValueKey(projectId),
                store: widget.store,
                project: project,
                openPredecessor: (ref) =>
                    visit(stageRoute(ref.projectId, ref.stageId), reuse: true),
                open: open,
                changed: () => _taskChanges.value++,
                openLab: () => openLab(project),
                selected: _selected?['id'],
                menu: projectMenu,
              );
      case 'calendar':
        content = EventsPage(
          initialDay: _session.active.embeddedDay,
          initialWeekReturn: _session.active.embeddedReturn,
          onViewChanged: rememberEmbeddedCalendar,
          openDiary: openJournal,
          key: ValueKey(tab['id']),
          store: widget.store,
          revision: revision,
          openTask: open,
          tabMode: true,
          tabProjectId: projectId.isEmpty ? null : projectId,
          tabTaskProjects: ids,
        );
      case 'tasks':
        final rows =
            (data['tasks'] as List)
                .cast<JsonObject>()
                .where(
                  (t) =>
                      visibleTaskRow(t) &&
                      (ids == null || ids.contains(t['projectId'])) &&
                      (t['projectId'] == null ||
                          readableIds.contains(t['projectId'])),
                )
                .toList()
              ..sort((a, b) {
                String due(JsonObject t) =>
                    (t['due'] ?? '').isEmpty ? '9999' : t['due'];
                final dates = due(a).compareTo(due(b));
                if (dates != 0) return dates;
                const rank = {'high': 0, 'med': 1, 'low': 2};
                final priority = (rank[a['priority']] ?? 3).compareTo(
                  rank[b['priority']] ?? 3,
                );
                return priority != 0
                    ? priority
                    : ((a['order'] as num?) ?? 0).compareTo(
                        (b['order'] as num?) ?? 0,
                      );
              });
        content = ListView.builder(
          padding: const EdgeInsets.symmetric(horizontal: 32),
          itemCount: rows.length + 1,
          itemBuilder: (_, i) {
            if (i == 0) return Text('Задачи  ${rows.length}');
            final t = rows[i - 1];
            return TaskSurface(
              key: ObjectKey(t),
              host: context,
              store: widget.store,
              task: t,
              busy: _tabTaskBusy,
              open: () => open(t),
              deleted: () => _closeRemoved(t),
              commit: _editTabTask,
              child: ListTile(
                dense: true,
                title: Text(t['title']),
                onTap: () => open(t),
                trailing: InlineTaskFields(
                  store: widget.store,
                  task: t,
                  busy: _tabTaskBusy,
                  commit: _editTabTask,
                  label: MediaQuery.sizeOf(context).width > 850,
                ),
                leading: Checkbox(
                  value: t['status'] == 'done',
                  onChanged: _tabTaskBusy || !TaskActionTarget(data, t).writable
                      ? null
                      : (v) {
                          late bool Function() rollback;
                          if (!TaskActionTarget(data, t).current) return;
                          _editTabTask(() {
                            rollback = runTaskStatus(
                              widget.store.document.data,
                              (data) => toggleTaskStatus(
                                data,
                                spaceId: data['activeWs'] as String,
                                taskId: t['id'] as String,
                              ),
                            );
                          }, () => rollback());
                        },
                ),
              ),
            );
          },
        );
      default:
        content = NotePreview(
          (tab['body'] ?? '').isEmpty
              ? 'Текст заметки появится здесь. Нажмите «Настроить», чтобы добавить содержимое.'
              : tab['body'],
        );
    }
    return Align(
      alignment: Alignment.topCenter,
      child: ConstrainedBox(
        constraints: BoxConstraints(
          maxWidth: switch (tab['type']) {
            'note' => context.appearance.editorWidth,
            'tasks' => context.appearance.listWidth(1040),
            _ => double.infinity,
          },
        ),
        child: Column(
          children: [
            Padding(
              padding: const EdgeInsets.fromLTRB(32, 24, 32, 12),
              child: Row(
                children: [
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        WorkspaceTitle(
                          tab['title'],
                          tabIcons[tab['type']] ?? Icons.tab,
                        ),
                      ],
                    ),
                  ),
                  TextButton(
                    onPressed: () => editCustomTab(tab),
                    child: const Text('Настроить'),
                  ),
                  IconButton(
                    tooltip: 'Удалить вкладку',
                    icon: const VectorIcon(Icons.delete_outline, size: 16),
                    onPressed: () => deleteTab(tab),
                  ),
                ],
              ),
            ),
            Expanded(child: content),
          ],
        ),
      ),
    );
  }
}
