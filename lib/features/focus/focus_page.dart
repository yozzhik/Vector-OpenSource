import 'package:vector/shared/vector_icon.dart';
import 'package:vector/shared/vector_motion.dart';
import 'package:material_ui/material_ui.dart';
import 'package:vector/shared/workspace_ui.dart';

import '../../shared/vector_palette.dart';
import '../../data/vector_document.dart';
import '../../data/workspace_store.dart';
import '../projects/projects.dart';

import 'focus_links.dart';

class FocusPage extends StatefulWidget {
  const FocusPage({super.key, required this.store, required this.open});
  final WorkspaceStore store;
  final ValueChanged<TargetKey> open;
  @override
  State<FocusPage> createState() => _FocusPageState();
}

class _FocusPageState extends State<FocusPage> {
  List get priorities => widget.store.document.data['focus'];
  String? editing;
  Future<void> persist() async {
    try {
      await widget.store.save();
    } catch (e) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text('Не удалось сохранить приоритет: $e')),
        );
      }
    }
  }

  void change(VoidCallback action) {
    setState(action);
    persist();
  }

  @override
  Widget build(BuildContext context) {
    final targets = focusTargets(widget.store.document);
    final color = context.appearance.color;
    Widget card(JsonObject item, int index, double width) {
      final links = item['links'] as List? ?? [];
      final rows = focusLinks(item).where(targets.containsKey).toList();
      final (:done, :total) = focusProgress(rows, targets);
      return Container(
        key: ValueKey(item['id']),
        width: width,
        padding: const EdgeInsets.all(18),
        decoration: context.workPanel(
          tone: total > 0 && done == total ? color(VectorColor.success) : null,
        ),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Row(
              children: [
                Text(
                  (index + 1).toString().padLeft(2, '0'),
                  style: TextStyle(
                    color: color(VectorColor.accent),
                    fontSize: 20,
                    fontWeight: FontWeight.w700,
                  ),
                ),
                const Spacer(),
                if (total > 0) ...[
                  SizedBox(
                    width: 72,
                    child: LinearProgressIndicator(
                      value: total == 0 ? 0 : done / total,
                    ),
                  ),
                  const SizedBox(width: 6),
                  Text('$done/$total'),
                ],
                IconButton(
                  tooltip: 'Удалить приоритет',
                  icon: const VectorIcon(Icons.delete_outline, size: 15),
                  onPressed: () {
                    change(() => priorities.remove(item));
                    ScaffoldMessenger.of(context).showSnackBar(
                      SnackBar(
                        content: const Text('Приоритет удалён'),
                        action: SnackBarAction(
                          label: 'Отменить',
                          onPressed: () {
                            if (mounted && !priorities.contains(item)) {
                              change(
                                () => priorities.insert(
                                  index.clamp(0, priorities.length),
                                  item,
                                ),
                              );
                            }
                          },
                        ),
                      ),
                    );
                  },
                ),
              ],
            ),
            TextFormField(
              autofocus: item['id'] == editing,
              initialValue: item['title'],
              decoration: const InputDecoration.collapsed(
                hintText: 'Название приоритета',
              ),
              style: const TextStyle(fontSize: 17, fontWeight: FontWeight.w600),
              onChanged: (v) {
                if (v.trim().isNotEmpty) {
                  item['title'] = v.trim();
                  persist();
                }
              },
            ),
            const SizedBox(height: 8),
            TextFormField(
              initialValue: item['note'],
              minLines: 1,
              maxLines: null,
              decoration: const InputDecoration.collapsed(
                hintText: 'Почему это важно и что значит «решено»',
              ),
              onChanged: (v) {
                item['note'] = v;
                persist();
              },
            ),
            if (rows.isNotEmpty) const Divider(),
            for (final key in rows)
              if (targets.containsKey(key))
                Row(
                  children: [
                    Expanded(
                      child: InkWell(
                        onTap: () => widget.open(key),
                        child: Padding(
                          padding: const EdgeInsets.symmetric(vertical: 5),
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Text(targets[key]!.title),
                              if (rows.length > 1 && targets[key]!.total > 0)
                                Row(
                                  children: [
                                    SizedBox(
                                      width: 72,
                                      child: LinearProgressIndicator(
                                        value: targets[key]!.total == 0
                                            ? 0
                                            : targets[key]!.done /
                                                  targets[key]!.total,
                                      ),
                                    ),
                                    const SizedBox(width: 8),
                                    Text(
                                      '${targets[key]!.done} из ${targets[key]!.total}',
                                      style: TextStyle(
                                        fontSize: 12,
                                        color: color(VectorColor.text3),
                                      ),
                                    ),
                                  ],
                                ),
                            ],
                          ),
                        ),
                      ),
                    ),
                    IconButton(
                      tooltip: 'Убрать связь',
                      icon: const VectorIcon(Icons.close, size: 13),
                      onPressed: () => change(
                        () => links.removeWhere(
                          (l) => l['type'] == key.type && l['id'] == key.id,
                        ),
                      ),
                    ),
                  ],
                ),
            Align(
              alignment: Alignment.centerLeft,
              child: PopupMenuButton<TargetKey>(
                popUpAnimationStyle: VectorMotion.menu(context),
                clipBehavior: Clip.antiAlias,
                tooltip: 'Добавить связь',
                onSelected: (key) {
                  if (!rows.contains(key)) {
                    change(
                      () => (item['links'] ??= <dynamic>[]).add({
                        'type': key.type,
                        'id': key.id,
                      }),
                    );
                  }
                },
                itemBuilder: (_) => [
                  for (final group in ['project', 'list', 'task']) ...[
                    if (targets.entries.any(
                      (e) => e.key.type == group && e.value.selectable,
                    ))
                      PopupMenuItem(
                        enabled: false,
                        child: Text(
                          {
                            'project': 'Проекты',
                            'list': 'Списки',
                            'task': 'Крупные личные дела',
                          }[group]!,
                        ),
                      ),
                    for (final e in targets.entries)
                      if (e.key.type == group && e.value.selectable)
                        CheckedPopupMenuItem(
                          value: e.key,
                          checked: rows.contains(e.key),
                          child: Text(e.value.title),
                        ),
                  ],
                ],
                child: const Padding(
                  padding: EdgeInsets.all(6),
                  child: Text('＋ Добавить связь'),
                ),
              ),
            ),
          ],
        ),
      );
    }

    return Align(
      alignment: Alignment.topCenter,
      child: ConstrainedBox(
        constraints: BoxConstraints(
          maxWidth: context.appearance.listWidth(1240),
        ),
        child: ListView(
          padding: const EdgeInsets.all(32),
          children: [
            Wrap(
              alignment: WrapAlignment.spaceBetween,
              crossAxisAlignment: WrapCrossAlignment.center,
              runSpacing: 6,
              children: [
                const WorkspaceTitle('Приоритеты', Icons.track_changes),
                OutlinedButton.icon(
                  icon: const VectorIcon(Icons.add, size: 15),
                  label: const Text('Добавить приоритет'),
                  onPressed: () => change(() {
                    editing = newEntityId('f');
                    priorities.add({
                      'id': editing,
                      'title': 'Новый приоритет',
                      'note': '',
                      'links': [],
                    });
                  }),
                ),
              ],
            ),
            if (priorities.isEmpty)
              const WorkspaceEmpty(
                Icons.flag_outlined,
                'Что сейчас важно?',
                hint: 'Добавьте приоритет и свяжите его с проектом или списком, чтобы видеть общий прогресс.',
              ),
            const SizedBox(height: 18),
            LayoutBuilder(
              builder: (_, c) {
                final n = ((c.maxWidth + 14) / 314).floor().clamp(
                  1,
                  priorities.isEmpty ? 1 : priorities.length,
                );
                return Wrap(
                  spacing: 14,
                  runSpacing: 14,
                  children: [
                    for (var i = 0; i < priorities.length; i++)
                      card(
                        priorities[i],
                        i,
                        ((c.maxWidth - (n - 1) * 14) / n)
                            .clamp(0, 620)
                            .toDouble(),
                      ),
                  ],
                );
              },
            ),
            const SizedBox(height: 14),
          ],
        ),
      ),
    );
  }
}
