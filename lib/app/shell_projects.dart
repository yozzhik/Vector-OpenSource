part of 'shell_page.dart';

/// Actions of the shell that change spaces and projects: switching a space,
/// the order of projects and the context menu of a project.
extension _ShellProjects on _MyHomePageState {
  Future<void> selectSpace(String id) async {
    if (switchingSpace) return;
    String? name;
    if (id == '#new') {
      name = await askNewSpaceName(context);
      if (name == null || !mounted) return;
      id = newEntityId('ws');
    }
    if (id == widget.store.document.data['activeWs']) return;
    FocusManager.instance.primaryFocus?.unfocus();
    _refreshShell(() => switchingSpace = true);
    try {
      await _flushDrafts();
      await widget.store.recovery?.flushForExit();
      await widget.store.selectSpace(id, createName: name);
      if (mounted) {
        _refreshShell(() {
          restoreTabs();
          widget.onAppearanceChanged?.call();
        });
      }
    } catch (error) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text('Не удалось открыть пространство: $error')),
        );
      }
    } finally {
      if (mounted) _refreshShell(() => switchingSpace = false);
    }
  }

  Future<void> moveProject(String source, String target, bool before) async {
    final projects = widget.store.document.data['projects'] as List;
    final old = reorderProject(
      projects,
      source: source,
      target: target,
      before: before,
    );
    if (old == null) return;
    _refreshShell(() {});
    final error = await saveOrRollback(
      widget.store,
      () => projects.setAll(0, old),
    );
    if (error != null && mounted) {
      _refreshShell(() {});
      showSaveError(context, error, 'Не удалось сохранить порядок');
    }
  }

  ProjectView? get _projectView => switch (_page) {
    AppPage.project || AppPage.stage => ProjectView.list,
    AppPage.projectCalendar => ProjectView.calendar,
    AppPage.projectBoard => ProjectView.board,
    AppPage.projectChat => ProjectView.chat,
    _ => null,
  };

  void _navigateProject(ProjectView mode, [String? id]) =>
      _go(AppPage.ofProjectView(mode), id ?? _project!['id']);

  void withCatalog(void Function(ProjectsPageState) action) {
    _go(AppPage.projects);
    WidgetsBinding.instance.addPostFrameCallback((_) {
      final page = catalogKey.currentState;
      if (page != null) action(page);
    });
  }

  bool _canManageProject(JsonObject p) {
    final data = widget.store.document.data;
    bool locked(Map item) =>
        item['readOnly'] == true || item['readonly'] == true;
    final spaces = data['workspaces'];
    final members = p['members'];
    return !locked(data) &&
        !locked(p) &&
        members is List &&
        members.contains('me') &&
        identical(
          (data['projects'] as List)
              .where((q) => q['id'] == p['id'])
              .singleOrNull,
          p,
        ) &&
        !(spaces is List &&
            spaces.whereType<Map>().any(
              (w) => w['id'] == data['activeWs'] && locked(w),
            ));
  }

  Future<void> projectMenu(JsonObject p, Offset where) async {
    final space = widget.store.document.data['activeWs'];
    bool editable() =>
        space == widget.store.document.data['activeWs'] && _canManageProject(p);
    final siblings = (widget.store.document.data['projects'] as List)
        .where(
          (q) =>
              q['parentId'] == p['parentId'] &&
              q['archived'] != true &&
              q['hidden'] != true,
        )
        .toList();
    final index = siblings.indexOf(p);
    final act = await actionMenu(
      context,
      where,
      {
        'open': 'Открыть',
        'tab': 'Открыть в новой вкладке',
        if (contextProjects(widget.store.document.data).containsKey(p['id']))
          'ai': 'Обсудить с ИИ',
        if (editable()) ...{
          if (index > 0) 'up': 'Выше в списке',
          if (index >= 0 && index + 1 < siblings.length)
            'down': 'Ниже в списке',
          'edit': 'Переименовать',
          'color': 'Цвет',
          'desc': 'Описание',
          'stages': p['stagesOn'] == true
              ? 'Выключить этапы'
              : 'Включить этапы',
          if (p['parentId'] == null) 'child': 'Создать подпроект',
          'hide': p['hidden'] == true ? 'Вернуть в список' : 'Скрыть из списка',
          'archive': p['archived'] == true
              ? 'Вернуть из архива'
              : 'Архивировать',
          'delete': 'Удалить проект',
        },
      },
      separate: {
        'hide',
        if (index > 0)
          'up'
        else if (index >= 0 && index + 1 < siblings.length)
          'down'
        else
          'edit',
      },
      icons: {
        'ai': Icons.auto_awesome_outlined,
        if (p['hidden'] == true) 'hide': Icons.visibility_outlined,
        if (p['archived'] == true) 'archive': Icons.unarchive_outlined,
      },
    );
    if (!mounted || act == null) return;
    final id = p['id'] as String;
    if (act == 'ai') {
      if (space == widget.store.document.data['activeWs'] &&
          identical(contextProjects(widget.store.document.data)[id], p)) {
        _go(AppPage.ai, id);
      }
      return;
    }
    if (act == 'tab') {
      visit((page: AppPage.project, id: id), separate: true);
      return;
    }
    if (act == 'open') {
      _go(AppPage.project, id);
      return;
    }
    if (!editable()) return;
    if (act == 'delete') {
      await deleteProjectDialog(p);
      return;
    }
    if (act == 'child') {
      withCatalog((page) => page.edit(parentId: id));
      return;
    }
    if (act == 'stages') {
      final old = p['stagesOn'], stages = p['stages'] as List;
      final stage = {
        'id': newEntityId('s'),
        'title': 'Новый этап',
        'deadline': null,
      };
      await applyChange(
        () {
          p['stagesOn'] = old != true;
          if (old != true && stages.isEmpty) stages.add(stage);
        },
        () {
          p['stagesOn'] = old;
          stages.remove(stage);
        },
      );
      return;
    }
    if (act == 'desc' || act == 'color') {
      final field = act == 'desc' ? 'desc' : 'color';
      final old = p[field];
      final value = act == 'desc'
          ? await textDialog(
              'Описание проекта',
              old?.toString() ?? '',
              lines: 5,
            )
          : await pickProjectColor(
              context,
              projectColors,
              current: old?.toString(),
            );
      if (value != null && mounted && editable()) {
        await applyChange(() => p[field] = value, () => p[field] = old);
      }
      return;
    }
    if (act == 'edit') {
      withCatalog((page) => page.edit(existing: p));
      return;
    }
    if (act == 'up' || act == 'down') {
      final next = siblings.indexOf(p) + (act == 'up' ? -1 : 1);
      if (next >= 0 && next < siblings.length) {
        await moveProject(id, siblings[next]['id'], act == 'up');
      }
      return;
    }
    final field = act == 'hide' ? 'hidden' : 'archived';
    final old = p[field];
    await applyChange(() => p[field] = old != true, () => p[field] = old);
    if (mounted &&
        field == 'archived' &&
        p[field] == true &&
        _projectView != null) {
      _go(AppPage.projects);
    }
  }
}
