import 'package:material_ui/material_ui.dart';
import 'package:vector/shared/workspace_ui.dart';
import 'package:vector/shared/vector_dialog.dart';

import '../../shared/vector_palette.dart';
import '../../shared/calendar_date.dart';
import '../../data/vector_document.dart';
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
    counts = projectCounts(
      projects,
      (widget.store.document.data['tasks'] as List).cast<JsonObject>(),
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
              const Text('Цвет проекта'),
              Wrap(
                children: [
                  for (final choice in projectColors)
                    IconButton(
                      tooltip: choice,
                      onPressed: () => update(() => color = choice),
                      icon: Icon(
                        choice == color ? Icons.check_circle : Icons.circle,
                        color: _color(choice),
                        size: 22,
                      ),
                    ),
                ],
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

  Widget card(JsonObject p) {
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
                      child: Icon(Icons.layers_outlined, size: 18, color: tint),
                    ),
                    const SizedBox(width: 8),
                    Expanded(
                      child: Text(
                        p['title']?.toString() ?? '',
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: const TextStyle(
                          fontWeight: FontWeight.w600,
                          fontSize: 15,
                        ),
                      ),
                    ),
                    PopupMenuButton<String>(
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
                        await persist(
                          () => p[action] = old != true,
                          () => p[action] = old,
                        );
                      },
                      itemBuilder: (_) => [
                        const PopupMenuItem(
                          value: 'edit',
                          child: Text('Свойства проекта'),
                        ),
                        if (p['parentId'] == null && p['archived'] != true)
                          const PopupMenuItem(
                            value: 'child',
                            child: Text('Новый подпроект'),
                          ),
                        PopupMenuItem(
                          value: 'hidden',
                          child: Text(
                            p['hidden'] == true ? 'Вернуть в список' : 'Скрыть',
                          ),
                        ),
                        PopupMenuItem(
                          value: 'archived',
                          child: Text(
                            p['archived'] == true
                                ? 'Вернуть из архива'
                                : 'Архивировать',
                          ),
                        ),
                      ],
                      icon: const Icon(Icons.more_horiz, size: 16),
                    ),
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
                          fontSize: context.appearance.compact ? 23 : 28,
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
                    minHeight: 6,
                    borderRadius: BorderRadius.circular(5),
                    color: complete ? color(VectorColor.success) : tint,
                  ),
                ],
                Row(
                  children: [
                    Icon(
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
    final roots = projects.where((p) => p['parentId'] == null).toList();
    final groups = <String, List<JsonObject>>{
      '': roots
          .where((p) => p['hidden'] != true && p['archived'] != true)
          .toList(),
      'Скрытые': roots
          .where((p) => p['hidden'] == true && p['archived'] != true)
          .toList(),
      'Архив': roots.where((p) => p['archived'] == true).toList(),
    };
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
            return CustomScrollView(
              slivers: [
                SliverPadding(
                  padding: const EdgeInsets.fromLTRB(24, 24, 24, 18),
                  sliver: SliverToBoxAdapter(
                    child: Wrap(
                      alignment: WrapAlignment.spaceBetween,
                      runSpacing: 8,
                      children: [
                        const WorkspaceTitle('Проекты', Icons.layers_outlined),
                        Wrap(
                          spacing: 8,
                          children: [
                            PopupMenuButton<String>(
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
                              icon: const Icon(Icons.add, size: 15),
                              label: const Text('Новый проект'),
                            ),
                          ],
                        ),
                      ],
                    ),
                  ),
                ),
                if (roots.isEmpty)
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
                        padding: const EdgeInsets.fromLTRB(24, 14, 24, 8),
                        sliver: SliverToBoxAdapter(
                          child: Text('${group.key} · ${group.value.length}'),
                        ),
                      ),
                    SliverPadding(
                      padding: const EdgeInsets.symmetric(horizontal: 24),
                      sliver: SliverGrid.builder(
                        gridDelegate: SliverGridDelegateWithFixedCrossAxisCount(
                          crossAxisCount: cols,
                          mainAxisExtent:
                              (context.appearance.compact ? 144.0 : 164.0) +
                              (MediaQuery.textScalerOf(context).scale(14) - 14)
                                      .clamp(0, double.infinity) *
                                  6,
                          crossAxisSpacing: 12,
                          mainAxisSpacing: 12,
                        ),
                        itemCount: group.value.length,
                        itemBuilder: (_, i) => card(group.value[i]),
                      ),
                    ),
                  ],
              ],
            );
          },
        ),
      ),
    );
  }
}
