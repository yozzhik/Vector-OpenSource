import 'package:vector/shared/vector_icon.dart';
import 'package:vector/shared/context_actions.dart';
import 'package:vector/shared/project_tints.dart';
import 'package:vector/shared/vector_motion.dart';
import 'package:material_ui/material_ui.dart';
import 'package:flutter/services.dart';
import 'package:vector/shared/workspace_ui.dart';
import 'package:vector/shared/vector_dialog.dart';

import '../../shared/vector_palette.dart';
import '../../shared/calendar_date.dart';
import '../../data/vector_document.dart';
import '../../domain/task_list_target.dart';
import '../../data/workspace_store.dart';
import 'projects.dart';

class ProjectsPage extends StatefulWidget {
  const ProjectsPage({
    super.key,
    required this.store,
    required this.open,
    this.onChanged,
    this.onContext,
  });
  final WorkspaceStore store;
  final VoidCallback? onChanged;
  final void Function(JsonObject, Offset)? onContext;
  final ValueChanged<String> open;
  @override
  State<ProjectsPage> createState() => ProjectsPageState();
}

class ProjectsPageState extends State<ProjectsPage> {
  List<JsonObject> get projects =>
      (widget.store.document.data['projects'] as List).cast<JsonObject>();
  bool busy = false;
  late Map<String, ProjectCounts> counts;

  @override
  void initState() {
    super.initState();
    _refreshCounts();
  }

  @override
  void didUpdateWidget(ProjectsPage oldWidget) {
    super.didUpdateWidget(oldWidget);
    _refreshCounts();
  }

  void _refreshCounts() {
    counts = projectCounts(
      projects,
      (widget.store.document.data['tasks'] as List)
          .whereType<JsonObject>()
          .where(visibleTaskRow)
          .toList(),
      includeChildren: false,
    );
  }

  Future<bool> persist(VoidCallback change, VoidCallback rollback) async {
    if (busy) return false;
    setState(() {
      busy = true;
      change();
    });
    try {
      await widget.store.save();
      if (mounted) widget.onChanged?.call();
      return true;
    } catch (error) {
      rollback();
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text('Не удалось сохранить проект. $error')),
        );
      }
      return false;
    } finally {
      if (mounted) setState(() => busy = false);
    }
  }

  Future<void> edit({JsonObject? existing, String? parentId}) async {
    if (busy) return;
    var name = existing?['title']?.toString() ?? '';
    var color =
        existing?['color']?.toString() ??
        projectColors[projects.length % projectColors.length];
    var stages = existing?['stagesOn'] == true;
    final ok = await showVectorDialog<bool>(
      context: context,
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, update) => VectorDialog(
          icon: Icons.layers_outlined,
          title: Text(existing == null ? 'Новый проект' : 'Свойства проекта'),
          content: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              DialogTitleField(
                label: 'Название проекта',
                initialValue: name,
                onChanged: (v) => update(() => name = v),
                onSubmitted: (v) {
                  if (v.trim().isNotEmpty) Navigator.pop(ctx, true);
                },
              ),
              const SizedBox(height: 12),
              const Text(
                'Цвет проекта',
                style: TextStyle(fontSize: 12.5, fontWeight: FontWeight.w600),
              ),
              const SizedBox(height: 6),
              ProjectTints(
                colors: projectColors,
                value: color,
                select: (v) => update(() => color = v),
              ),
              if (existing == null)
                SwitchListTile(
                  dense: true,
                  controlAffinity: ListTileControlAffinity.leading,
                  contentPadding: EdgeInsets.zero,
                  title: const Text('Разделить проект на этапы'),
                  value: stages,
                  onChanged: (v) => update(() => stages = v),
                ),
            ],
          ),
          confirmLabel: existing == null ? 'Создать проект' : 'Сохранить',
          onConfirm: name.trim().isEmpty
              ? null
              : () => Navigator.pop(ctx, true),
        ),
      ),
    );
    if (ok != true || !mounted) return;
    if (existing == null) {
      final p = createProject(
        title: name,
        color: color,
        stages: stages,
        parentId: parentId,
      );
      final saved = await persist(
        () => projects.add(p),
        () => projects.remove(p),
      );
      if (saved && mounted) widget.open(p['id']);
    } else {
      final oldName = existing['title'], oldColor = existing['color'];
      await persist(
        () {
          existing['title'] = name.trim();
          existing['color'] = color;
        },
        () {
          existing['title'] = oldName;
          existing['color'] = oldColor;
        },
      );
    }
  }

  Color _color(String hex) => Color(
    int.tryParse('ff${hex.replaceFirst('#', '')}', radix: 16) ?? 0xfff2a66c,
  );
  ProjectCounts count(JsonObject p) =>
      counts[p['id']] ?? (total: 0, done: 0, due: null);
  int pct(ProjectCounts c) =>
      c.total == 0 ? 0 : (c.done / c.total * 100).round();

  String _taskUnit(int n) {
    if (n % 10 == 1 && n % 100 != 11) return 'дела';
    return 'дел';
  }

  Future<void> sort(String mode) async {
    final old = projects.toList();
    final active = projects
        .where((p) => p['hidden'] != true && p['archived'] != true)
        .toList();
    final rest = projects.where(
      (p) => p['hidden'] == true || p['archived'] == true,
    );
    active.sort((a, b) {
      final x = count(a), y = count(b);
      return switch (mode) {
        'count' => y.total.compareTo(x.total),
        'progress' => pct(y).compareTo(pct(x)),
        'due' => (x.due ?? '9999').compareTo(y.due ?? '9999'),
        _ => a['title'].toString().toLowerCase().compareTo(
          b['title'].toString().toLowerCase(),
        ),
      };
    });
    final next = [...active, ...rest];
    await persist(
      () => projects.setAll(0, next),
      () => projects.setAll(0, old),
    );
  }

  final _query = TextEditingController();
  final _searchFocus = FocusNode();
  final _scroll = ScrollController();
  int _status = 0;
  static const _filters = [
    'Все проекты',
    'В работе',
    'Просроченные',
    'Завершённые',
    'Без задач',
  ];
  @override
  void dispose() {
    _query.dispose();
    _scroll.dispose();
    _searchFocus.dispose();
    super.dispose();
  }

  void _filter([int? value]) {
    if (_scroll.hasClients) _scroll.jumpTo(0);
    setState(() => _status = value ?? _status);
  }

  void _reset() {
    _query.clear();
    _filter(0);
  }

  Widget _search(int found, int total) {
    return Padding(
      padding: const EdgeInsets.fromLTRB(24, 16, 24, 0),
      child: Row(
        children: [
          Expanded(
            child: TextField(
              key: const ValueKey('projects-query'),
              controller: _query,
              focusNode: _searchFocus,
              onChanged: (_) => _filter(),
              decoration: InputDecoration(
                isDense: true,
                hintText: 'Проект или путь',
                prefixIcon: const VectorIcon(Icons.search, size: 17),
                suffixIcon: _query.text.isEmpty
                    ? null
                    : IconButton(
                        tooltip: 'Очистить поиск',
                        icon: const VectorIcon(Icons.close, size: 15),
                        onPressed: () {
                          _query.clear();
                          _filter();
                          _searchFocus.requestFocus();
                        },
                      ),
              ),
            ),
          ),
          const SizedBox(width: 10),
          Text(
            '$found / $total',
            style: TextStyle(
              fontSize: 12,
              color: context.appearance.color(VectorColor.text2),
            ),
          ),
          const SizedBox(width: 8),
          PopupMenuButton<int>(
            popUpAnimationStyle: VectorMotion.menu(context),
            clipBehavior: Clip.antiAlias,
            key: const ValueKey('projects-filter'),
            initialValue: _status,
            tooltip: 'Фильтр проектов',
            onSelected: _filter,
            itemBuilder: (_) => [
              for (final (i, label) in _filters.indexed)
                CheckedPopupMenuItem(
                  value: i,
                  checked: _status == i,
                  child: Text(label),
                ),
            ],
            child: Padding(
              padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 10),
              child: Row(
                children: [
                  VectorIcon(
                    Icons.filter_list,
                    size: 17,
                    color: _status != 0
                        ? context.appearance.color(VectorColor.accent)
                        : null,
                  ),
                  if (MediaQuery.sizeOf(context).width > 720) ...[
                    const SizedBox(width: 6),
                    Text(_filters[_status]),
                  ],
                ],
              ),
            ),
          ),
        ],
      ),
    );
  }

  final _paths = <String, String>{};
  Widget _projectName(JsonObject p) {
    final path = _paths[p['id']] ?? '';
    final title = p['title']?.toString() ?? '';
    return Tooltip(
      message: [if (path.isNotEmpty) path, title].join(' / '),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          if (path.isNotEmpty)
            Text(
              path,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: TextStyle(
                fontSize: 11.5,
                color: context.appearance.color(VectorColor.text3),
              ),
            ),
          Text(
            title,
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: const TextStyle(fontWeight: FontWeight.w600, fontSize: 15),
          ),
        ],
      ),
    );
  }

  Widget _menu(JsonObject p) => PopupMenuButton<String>(
    popUpAnimationStyle: VectorMotion.menu(context),
    clipBehavior: Clip.antiAlias,
    tooltip: 'Действия с проектом',
    enabled: !busy,
    onSelected: (action) async {
      if (action == 'edit') {
        await edit(existing: p);
        return;
      }
      if (action == 'child') {
        await edit(parentId: p['id']);
        return;
      }
      final old = p[action];
      await persist(() => p[action] = old != true, () => p[action] = old);
    },
    itemBuilder: (_) => [
      const PopupMenuItem(
        value: 'edit',
        height: 34,
        child: CommandLabel('edit', 'Свойства проекта'),
      ),
      if (p['parentId'] == null && p['archived'] != true)
        const PopupMenuItem(
          value: 'child',
          height: 34,
          child: CommandLabel('child', 'Создать подпроект'),
        ),
      const PopupMenuDivider(height: 9),
      PopupMenuItem(
        value: 'hidden',
        height: 34,
        child: CommandLabel(
          'hide',
          p['hidden'] == true ? 'Вернуть в список' : 'Скрыть',
          icon: p['hidden'] == true ? Icons.visibility_outlined : null,
        ),
      ),
      PopupMenuItem(
        value: 'archived',
        height: 34,
        child: CommandLabel(
          'archive',
          p['archived'] == true ? 'Вернуть из архива' : 'Архивировать',
          icon: p['archived'] == true ? Icons.restore : null,
        ),
      ),
    ],
    icon: const VectorIcon(Icons.more_horiz, size: 16),
  );

  Widget _project(JsonObject p, {required bool list, bool slim = false}) {
    final c = count(p), color = context.appearance.color;
    final tint = _color(p['color']?.toString() ?? '');
    final today = DateTime.now().toIso8601String().substring(0, 10);
    final due = c.due;
    final late = due != null && due.isNotEmpty && due.compareTo(today) < 0;
    final complete = c.total > 0 && c.done == c.total;
    final tone = color(
      late
          ? VectorColor.danger
          : complete
          ? VectorColor.success
          : due == today
          ? VectorColor.accent
          : VectorColor.text3,
    );
    final caption = complete
        ? 'Все задачи выполнены'
        : c.total == 0
        ? 'Пока нет задач'
        : due == null || due.isEmpty
        ? 'Без срока'
        : due == today
        ? 'Сегодня'
        : '${late ? "Просрочено · " : ""}${shortCalendarDate(due, today)}';
    if (list) {
      return GestureDetector(
        onSecondaryTapDown: (e) => widget.onContext?.call(p, e.globalPosition),
        child: Material(
          color: Colors.transparent,
          child: InkWell(
            key: ValueKey('project-list-${p['id']}'),
            onTap: () => widget.open(p['id']),
            child: Container(
              padding: EdgeInsets.symmetric(
                vertical: context.appearance.compact ? 3 : 8,
                horizontal: 12,
              ),
              decoration: BoxDecoration(
                border: Border(
                  bottom: BorderSide(color: color(VectorColor.stroke1)),
                ),
              ),
              child: Row(
                children: [
                  Container(
                    width: 10,
                    height: 10,
                    decoration: BoxDecoration(
                      color: tint,
                      shape: BoxShape.circle,
                    ),
                  ),
                  const SizedBox(width: 12),
                  Expanded(flex: 5, child: _projectName(p)),
                  if (slim) ...[
                    const SizedBox(width: 6),
                    if (c.total > 0)
                      ConstrainedBox(
                        constraints: const BoxConstraints(maxWidth: 112),
                        child: Column(
                          mainAxisSize: MainAxisSize.min,
                          crossAxisAlignment: CrossAxisAlignment.end,
                          children: [
                            Text(
                              '${c.done} / ${c.total}',
                              maxLines: 1,
                              style: TextStyle(
                                fontSize: 13,
                                color: color(VectorColor.text2),
                              ),
                            ),
                            if (late || due == today)
                              Text(
                                caption,
                                maxLines: 1,
                                overflow: TextOverflow.ellipsis,
                                style: TextStyle(color: tone, fontSize: 11.5),
                              ),
                          ],
                        ),
                      ),
                  ] else ...[
                    const SizedBox(width: 12),
                    Expanded(
                      flex: 3,
                      child: c.total == 0
                          ? const SizedBox.shrink()
                          : Row(
                              children: [
                                Text(
                                  '${c.done} / ${c.total}',
                                  style: TextStyle(
                                    fontSize: 13,
                                    color: color(VectorColor.text2),
                                  ),
                                ),
                                const SizedBox(width: 12),
                                Flexible(
                                  child: ConstrainedBox(
                                    constraints: const BoxConstraints(
                                      maxWidth: 145,
                                    ),
                                    child: LinearProgressIndicator(
                                      value: c.done / c.total,
                                      minHeight: 4,
                                      backgroundColor: color(
                                        VectorColor.stroke2,
                                      ),
                                      color: complete
                                          ? color(VectorColor.success)
                                          : tint,
                                      borderRadius: BorderRadius.circular(4),
                                    ),
                                  ),
                                ),
                              ],
                            ),
                    ),
                    const SizedBox(width: 12),
                    SizedBox(
                      width: 186,
                      child: Text(
                        caption,
                        maxLines: 2,
                        textAlign: TextAlign.right,
                        style: TextStyle(color: tone, fontSize: 13),
                      ),
                    ),
                    const SizedBox(width: 9),
                  ],
                  _menu(p),
                ],
              ),
            ),
          ),
        ),
      );
    }
    return GestureDetector(
      onSecondaryTapDown: (e) => widget.onContext?.call(p, e.globalPosition),
      child: Material(
        color: context.surfaceTint(tint, amount: .055),
        shape: RoundedRectangleBorder(
          side: BorderSide(color: context.surfaceTint(tint, amount: .25)),
          borderRadius: BorderRadius.circular(16),
        ),
        child: InkWell(
          borderRadius: BorderRadius.circular(16),
          onTap: () => widget.open(p['id']),
          child: Padding(
            padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 10),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              mainAxisAlignment: MainAxisAlignment.spaceBetween,
              children: [
                Row(
                  children: [
                    Container(
                      padding: const EdgeInsets.all(7),
                      decoration: BoxDecoration(
                        color: context.surfaceTint(tint, amount: .16),
                        borderRadius: BorderRadius.circular(9),
                      ),
                      child: VectorIcon(
                        Icons.layers_outlined,
                        size: 18,
                        color: tint,
                      ),
                    ),
                    const SizedBox(width: 8),
                    Expanded(child: _projectName(p)),
                    _menu(p),
                  ],
                ),
                if (c.total > 0) ...[
                  Row(
                    crossAxisAlignment: CrossAxisAlignment.baseline,
                    textBaseline: TextBaseline.alphabetic,
                    children: [
                      Text(
                        '${pct(c)}%',
                        style: TextStyle(
                          fontSize: context.appearance.compact ? 17 : 20,
                          fontWeight: FontWeight.w700,
                          letterSpacing: -.8,
                        ),
                      ),
                      const SizedBox(width: 10),
                      Expanded(
                        child: Text(
                          '${c.done} из ${c.total} ${_taskUnit(c.total)}',
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: TextStyle(
                            fontSize: 13,
                            color: color(VectorColor.text2),
                          ),
                        ),
                      ),
                    ],
                  ),
                  LinearProgressIndicator(
                    value: c.done / c.total,
                    minHeight: 4,
                    borderRadius: BorderRadius.circular(5),
                    color: complete ? color(VectorColor.success) : tint,
                  ),
                ],
                Row(
                  children: [
                    VectorIcon(
                      complete
                          ? Icons.check_circle_outline
                          : late
                          ? Icons.schedule_outlined
                          : Icons.calendar_today_outlined,
                      size: 14,
                      color: tone,
                    ),
                    const SizedBox(width: 6),
                    Expanded(
                      child: Text(
                        complete
                            ? 'Все задачи выполнены'
                            : c.total == 0
                            ? 'Пока нет задач'
                            : due == null || due.isEmpty
                            ? 'Без срока'
                            : '${late ? "Просрочено" : "Ближайший срок"} · ${due == today ? "сегодня" : shortCalendarDate(due, today)}',
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: TextStyle(
                          color: tone,
                          fontWeight: FontWeight.w500,
                          fontSize: 12.5,
                        ),
                      ),
                    ),
                  ],
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final readable = projects
        .where(
          (p) =>
              p['id'] is String &&
              p['members'] is List &&
              (p['members'] as List).contains('me'),
        )
        .toList();
    final index = {for (final p in readable) p['id']: p};
    _paths.clear();
    final today = DateTime.now().toIso8601String().substring(0, 10);
    final words = _query.text.toLowerCase().trim().split(RegExp(r'\s+'));
    final groups = <String, List<JsonObject>>{
      '': [],
      'Скрытые': [],
      'Архив': [],
    };
    for (final p in readable) {
      final path = <String>[];
      var hidden = p['hidden'] == true, archived = p['archived'] == true;
      final seen = {p['id']};
      var parent = index[p['parentId']];
      while (parent != null && seen.add(parent['id'])) {
        path.add(parent['title']?.toString() ?? '');
        hidden = hidden || parent['hidden'] == true;
        archived = archived || parent['archived'] == true;
        parent = index[parent['parentId']];
      }
      final trail = path.reversed.join(' / ');
      _paths[p['id']] = trail;
      final haystack = '$trail ${p['title']}'.toLowerCase();
      if (!words.every(haystack.contains)) continue;
      final c = count(p);
      if (!switch (_status) {
        1 => c.done < c.total,
        2 => c.due != null && c.due!.isNotEmpty && c.due!.compareTo(today) < 0,
        3 => c.total > 0 && c.total == c.done,
        4 => c.total == 0,
        _ => true,
      }) {
        continue;
      }
      groups[archived
              ? 'Архив'
              : hidden
              ? 'Скрытые'
              : '']!
          .add(p);
    }
    final found = groups.values.fold<int>(0, (n, g) => n + g.length);
    final searchable =
        readable.length >= 5 || _status != 0 || _query.text.isNotEmpty;
    return Align(
      alignment: Alignment.topCenter,
      child: ConstrainedBox(
        constraints: BoxConstraints(
          maxWidth: context.appearance.listWidth(1480),
        ),
        child: LayoutBuilder(
          builder: (context, bounds) {
            final cols = ((bounds.maxWidth - 48 + 12) / 310).floor().clamp(
              1,
              20,
            );
            final canList = bounds.maxWidth >= 340;
            final list =
                canList &&
                (context.appearance.projectsList ??
                    (context.appearance.compact ||
                        readable.length >= 4 ||
                        bounds.maxWidth >= 1040));
            return CallbackShortcuts(
              bindings: {
                if (searchable)
                  const SingleActivator(LogicalKeyboardKey.keyF, control: true):
                      _searchFocus.requestFocus,
                if (_searchFocus.hasFocus ||
                    _query.text.isNotEmpty ||
                    _status != 0)
                  const SingleActivator(LogicalKeyboardKey.escape): _reset,
              },
              child: Column(
                children: [
                  if (searchable) _search(found, readable.length),
                  Expanded(
                    child: CustomScrollView(
                      controller: _scroll,
                      slivers: [
                        SliverPadding(
                          padding: const EdgeInsets.fromLTRB(24, 24, 24, 18),
                          sliver: SliverToBoxAdapter(
                            child: Wrap(
                              alignment: WrapAlignment.spaceBetween,
                              runSpacing: 8,
                              children: [
                                const WorkspaceTitle(
                                  'Проекты',
                                  Icons.layers_outlined,
                                ),
                                Wrap(
                                  spacing: 8,
                                  children: [
                                    if (canList && readable.isNotEmpty)
                                      IconButton(
                                        key: const ValueKey('projects-layout'),
                                        tooltip: list
                                            ? 'Показать карточки'
                                            : 'Показать списком',
                                        onPressed: () => context.changeLook(
                                          (look) => look.copyWith(
                                            projectsList: !list,
                                          ),
                                        ),
                                        icon: VectorIcon(
                                          list
                                              ? Icons.grid_view_rounded
                                              : Icons.format_list_bulleted,
                                          size: 19,
                                        ),
                                      ),
                                    PopupMenuButton<String>(
                                      popUpAnimationStyle: VectorMotion.menu(
                                        context,
                                      ),
                                      clipBehavior: Clip.antiAlias,
                                      tooltip: 'Сортировка проектов',
                                      onSelected: sort,
                                      itemBuilder: (_) => const [
                                        PopupMenuItem(
                                          value: 'alpha',
                                          child: Text('По алфавиту'),
                                        ),
                                        PopupMenuItem(
                                          value: 'count',
                                          child: Text('По количеству дел'),
                                        ),
                                        PopupMenuItem(
                                          value: 'progress',
                                          child: Text('По прогрессу'),
                                        ),
                                        PopupMenuItem(
                                          value: 'due',
                                          child: Text('По ближайшему сроку'),
                                        ),
                                      ],
                                      child: const Padding(
                                        padding: EdgeInsets.all(6),
                                        child: Text('Сортировка'),
                                      ),
                                    ),
                                    TextButton.icon(
                                      style: vectorActionStyle(
                                        appearance: context.appearance,
                                        primary: true,
                                      ),
                                      onPressed: busy ? null : () => edit(),
                                      icon: const VectorIcon(
                                        Icons.add,
                                        size: 15,
                                      ),
                                      label: const Text('Новый проект'),
                                    ),
                                  ],
                                ),
                              ],
                            ),
                          ),
                        ),
                        if (found == 0 && readable.isNotEmpty)
                          SliverToBoxAdapter(
                            child: WorkspaceEmpty(
                              Icons.search,
                              'Проектов не найдено',
                              action: TextButton(
                                onPressed: _reset,
                                child: const Text('Сбросить фильтры'),
                              ),
                            ),
                          ),
                        if (readable.isEmpty)
                          SliverToBoxAdapter(
                            child: Padding(
                              padding: const EdgeInsets.symmetric(
                                horizontal: 24,
                                vertical: 48,
                              ),
                              child: Column(
                                children: [
                                  const Text(
                                    'Проектов пока нет',
                                    style: TextStyle(
                                      fontWeight: FontWeight.w600,
                                      fontSize: 16,
                                    ),
                                  ),
                                  const SizedBox(height: 8),
                                  Text(
                                    'Создайте первый проект с помощью кнопки вверху.',
                                    textAlign: TextAlign.center,
                                    style: TextStyle(
                                      color: context.appearance.color(
                                        VectorColor.text3,
                                      ),
                                    ),
                                  ),
                                ],
                              ),
                            ),
                          ),
                        for (final group in groups.entries)
                          if (group.value.isNotEmpty) ...[
                            if (group.key.isNotEmpty)
                              SliverPadding(
                                padding: const EdgeInsets.fromLTRB(
                                  24,
                                  14,
                                  24,
                                  8,
                                ),
                                sliver: SliverToBoxAdapter(
                                  child: Text(
                                    '${group.key} · ${group.value.length}',
                                  ),
                                ),
                              ),
                            SliverPadding(
                              padding: const EdgeInsets.symmetric(
                                horizontal: 24,
                              ),
                              sliver: list
                                  ? SliverList.builder(
                                      itemCount: group.value.length,
                                      itemBuilder: (_, i) => _project(
                                        group.value[i],
                                        list: true,
                                        slim: bounds.maxWidth < 680,
                                      ),
                                    )
                                  : SliverGrid.builder(
                                      gridDelegate:
                                          SliverGridDelegateWithFixedCrossAxisCount(
                                            crossAxisCount: cols,
                                            mainAxisExtent:
                                                (context.appearance.compact
                                                    ? 136.0
                                                    : 148.0) +
                                                (MediaQuery.textScalerOf(
                                                              context,
                                                            ).scale(14) -
                                                            14)
                                                        .clamp(
                                                          0,
                                                          double.infinity,
                                                        ) *
                                                    6,
                                            crossAxisSpacing: 12,
                                            mainAxisSpacing: 12,
                                          ),
                                      itemCount: group.value.length,
                                      itemBuilder: (_, i) =>
                                          _project(group.value[i], list: false),
                                    ),
                            ),
                          ],
                      ],
                    ),
                  ),
                ],
              ),
            );
          },
        ),
      ),
    );
  }
}
