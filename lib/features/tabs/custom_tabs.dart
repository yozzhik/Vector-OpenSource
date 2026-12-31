import 'package:material_ui/material_ui.dart';
import 'package:vector/shared/vector_dialog.dart';

import '../../data/vector_document.dart';
import '../../domain/task_list_target.dart';
import '../projects/projects.dart';

const tabTypes = {
  'note': 'Заметка',
  'tasks': 'Задачи',
  'calendar': 'Календарь',
  'project': 'Проект',
  'map': 'Интеллект-карта',
  'shared': 'Общая заметка',
};
const tabIcons = {
  'note': Icons.description_outlined,
  'tasks': Icons.list,
  'calendar': Icons.calendar_month_outlined,
  'project': Icons.layers_outlined,
  'map': Icons.account_tree_outlined,
  'shared': Icons.people_outline,
};

bool tabLocked(JsonObject item) =>
    !visibleTaskRow(item) ||
    item['readOnly'] == true ||
    item['readonly'] == true;

JsonObject? uniqueTabItem(Object? rows, Object? id) {
  if (rows is! List || id is! String || id.isEmpty) return null;
  final item = rows
      .whereType<JsonObject>()
      .where((row) => row['id'] == id)
      .singleOrNull;
  return item != null && visibleTaskRow(item) ? item : null;
}

JsonObject? tabProject(JsonObject data, JsonObject tab) {
  final p = uniqueTabItem(data['projects'], tab['projectId']);
  return p != null && readableTaskProject(p) ? p : null;
}

String tabCollection(JsonObject tab) =>
    tab['type'] == 'shared' ? 'notes' : 'mindMaps';

JsonObject? tabDocument(JsonObject data, JsonObject tab) {
  if (tab['type'] == 'map' && tab['projectId'] == '') {
    final own = tab['mindMap'];
    return own is JsonObject && visibleTaskRow(own) ? own : null;
  }
  final p = tabProject(data, tab);
  return uniqueTabItem(p?[tabCollection(tab)], tab['targetId']);
}

String _path(JsonObject row, List<JsonObject> parents, String? parentKey) {
  final names = [row['title']?.toString() ?? ''];
  final seen = <Object?>{};
  var parent = parentKey == null ? null : row[parentKey];
  while (parent != null && seen.add(parent)) {
    final item = parents
        .where((p) => p['id'] == parent && visibleTaskRow(p))
        .singleOrNull;
    if (item == null) break;
    names.insert(
      0,
      item['title']?.toString() ?? item['name']?.toString() ?? '',
    );
    parent = item['parentId'];
  }
  return names.join(' / ');
}

Future<JsonObject?> editTabDialog(
  BuildContext context,
  VectorDocument doc, [
  JsonObject? existing,
]) {
  final draft = JsonObject.of(
    existing ??
        {
          'id': newEntityId('ct'),
          'title': '',
          'type': 'note',
          'body': '',
          'projectId': '',
          'created': DateTime.now().millisecondsSinceEpoch,
        },
  );
  final projects = (doc.data['projects'] as List)
      .whereType<JsonObject>()
      .where(
        (p) =>
            readableTaskProject(p) &&
            identical(uniqueTabItem(doc.data['projects'], p['id']), p),
      )
      .toList();
  bool requiredProject() => const ['shared', 'project'].contains(draft['type']);
  // A rename must not silently convert a shortcut whose source was revoked
  // into a new document. Keep map and shared bindings immutable after creation.
  final fixed =
      existing != null && ['map', 'shared'].contains(existing['type']);
  if (!fixed && !projects.any((p) => p['id'] == draft['projectId'])) {
    draft['projectId'] = '';
  }
  return showVectorDialog<JsonObject>(
    context: context,
    builder: (ctx) => StatefulBuilder(
      builder: (ctx, update) {
        final map = draft['type'] == 'map', shared = draft['type'] == 'shared';
        final p = tabProject(doc.data, draft);
        final targets = p?[tabCollection(draft)];
        final choices = targets is List
            ? targets
                  .whereType<JsonObject>()
                  .where((m) => identical(uniqueTabItem(targets, m['id']), m))
                  .toList()
            : <JsonObject>[];
        final folders = (p?['labFolders'] as List? ?? const [])
            .whereType<JsonObject>()
            .toList();
        final create =
            p != null && !tabLocked(p) && (targets == null || targets is List);
        final linked = map || shared;
        final invalid =
            requiredProject() && p == null ||
            linked && p != null && (draft['targetId'] ?? '') == '' && !create;
        return VectorDialog(
          title: Text(existing == null ? 'Новая вкладка' : 'Настроить вкладку'),
          content: Column(
            spacing: 12,
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              DialogTitleField(
                label: 'Название вкладки',
                initialValue: draft['title'],
                onChanged: (v) => update(() => draft['title'] = v),
              ),
              if (!fixed) ...[
                const Text('Тип представления'),
                Wrap(
                  spacing: 4,
                  children: [
                    for (final e in tabTypes.entries)
                      ChoiceChip(
                        key: ValueKey('tab-type-${e.key}'),
                        label: Text(e.value),
                        side: BorderSide.none,
                        shape: RoundedRectangleBorder(
                          borderRadius: BorderRadius.circular(5),
                        ),
                        selected: draft['type'] == e.key,
                        onSelected: (_) => update(() {
                          if (draft['type'] == e.key) return;
                          draft['type'] = e.key;
                          draft.remove('targetId');
                          if (e.key == 'map') draft['projectId'] = '';
                          if (requiredProject() && projects.length == 1) {
                            draft['projectId'] = projects.single['id'];
                          }
                        }),
                      ),
                  ],
                ),
                if (draft['type'] == 'note')
                  TextFormField(
                    initialValue: draft['body'],
                    maxLines: 5,
                    decoration: const InputDecoration(
                      labelText: 'Текст заметки',
                    ),
                    onChanged: (v) => draft['body'] = v,
                  )
                else
                  DropdownButtonFormField<String>(
                    key: ValueKey('tab-project-${draft['type']}'),
                    isExpanded: true,
                    initialValue: p?['id'] ?? (requiredProject() ? null : ''),
                    hint: const Text('Выберите проект'),
                    decoration: const InputDecoration(labelText: 'Проект'),
                    items: [
                      if (!requiredProject())
                        DropdownMenuItem(
                          value: '',
                          child: Text(
                            map
                                ? 'Своя карта без проекта'
                                : 'Все задачи и события',
                          ),
                        ),
                      for (final project in projects)
                        DropdownMenuItem(
                          value: project['id'] as String,
                          child: Text(
                            _path(project, projects, 'parentId'),
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                          ),
                        ),
                    ],
                    onChanged: (v) => update(() {
                      draft['projectId'] = v ?? '';
                      draft.remove('targetId');
                    }),
                  ),
                if (linked && p != null)
                  DropdownButtonFormField<String>(
                    key: ValueKey('tab-source-${p['id']}-${draft['type']}'),
                    isExpanded: true,
                    initialValue: draft['targetId'] ?? (create ? '' : null),
                    hint: const Text('Выберите документ'),
                    decoration: InputDecoration(
                      labelText: map ? 'Карта проекта' : 'Заметка проекта',
                    ),
                    items: [
                      if (create)
                        const DropdownMenuItem(
                          value: '',
                          child: Text('Создать в Лаборатории'),
                        ),
                      for (final item in choices)
                        DropdownMenuItem(
                          value: item['id'] as String,
                          child: Text(
                            _path(item, folders, shared ? 'folderId' : null),
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                          ),
                        ),
                    ],
                    onChanged: (v) => update(() => draft['targetId'] = v),
                  ),
              ],
              if (linked && p != null)
                Text(
                  shared
                      ? 'Вкладка открывает один документ Лаборатории. Доступ определяется правами проекта.'
                      : 'Карта хранится в проекте. Удаление вкладки сохранит карту.',
                ),
              if (map && draft['projectId'] == '')
                const Text(
                  'Карта хранится в этой вкладке рабочего пространства.',
                ),
              if (requiredProject() && projects.isEmpty)
                const Text(
                  'Сначала создайте проект или получите к нему доступ.',
                ),
            ],
          ),
          confirmLabel: existing == null ? 'Создать вкладку' : 'Сохранить',
          onConfirm: draft['title'].toString().trim().isEmpty || invalid
              ? null
              : () {
                  draft['title'] = draft['title'].trim();
                  draft['updated'] = DateTime.now().millisecondsSinceEpoch;
                  if (draft['type'] == 'note') draft['projectId'] = '';
                  Navigator.pop(ctx, draft);
                },
        );
      },
    ),
  );
}
