import 'package:material_ui/material_ui.dart';
import 'package:vector/shared/vector_dialog.dart';

import '../../data/vector_document.dart';
import '../projects/projects.dart';

const tabTypes = {
  'note': 'Заметка',
  'tasks': 'Задачи',
  'calendar': 'Календарь',
  'project': 'Проект',
};
const tabIcons = {
  'note': Icons.description_outlined,
  'tasks': Icons.list,
  'calendar': Icons.calendar_month_outlined,
  'project': Icons.layers_outlined,
};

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
      .where((p) => p['archived'] != true || p['id'] == draft['projectId'])
      .toList();
  if (!projects.any((p) => p['id'] == draft['projectId'])) {
    draft['projectId'] = '';
  }
  return showVectorDialog<JsonObject>(
    context: context,
    builder: (ctx) => StatefulBuilder(
      builder: (ctx, update) => VectorDialog(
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
            const Text('Тип представления'),
            Wrap(
              spacing: 4,
              children: [
                for (final e in tabTypes.entries)
                  ChoiceChip(
                    label: Text(e.value),
                    side: BorderSide.none,
                    shape: RoundedRectangleBorder(
                      borderRadius: BorderRadius.circular(5),
                    ),
                    selected: draft['type'] == e.key,
                    onSelected: (_) => update(() => draft['type'] = e.key),
                  ),
              ],
            ),
            if (draft['type'] == 'note')
              TextFormField(
                initialValue: draft['body'],
                maxLines: 5,
                decoration: const InputDecoration(labelText: 'Текст заметки'),
                onChanged: (v) => draft['body'] = v,
              )
            else
              DropdownButtonFormField<String>(
                key: ValueKey(draft['type']),
                isExpanded: true,
                initialValue:
                    draft['projectId'] == '' && draft['type'] == 'project'
                    ? null
                    : draft['projectId'],
                hint: const Text('Выберите проект'),
                decoration: const InputDecoration(labelText: 'Проект'),
                items: [
                  if (draft['type'] != 'project')
                    const DropdownMenuItem(
                      value: '',
                      child: Text('Все задачи и события'),
                    ),
                  for (final p in projects)
                    DropdownMenuItem(
                      value: p['id'] as String,
                      child: Text(
                        p['title'],
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                      ),
                    ),
                ],
                onChanged: (v) => update(() => draft['projectId'] = v ?? ''),
              ),
          ],
        ),
        confirmLabel: existing == null ? 'Создать вкладку' : 'Сохранить',
        onConfirm:
            draft['title'].toString().trim().isEmpty ||
                draft['type'] == 'project' && draft['projectId'] == ''
            ? null
            : () {
                draft['title'] = draft['title'].trim();
                draft['updated'] = DateTime.now().millisecondsSinceEpoch;
                if (draft['type'] == 'note') {
                  draft['projectId'] = '';
                } else {
                  draft['body'] = '';
                }
                Navigator.pop(ctx, draft);
              },
      ),
    ),
  );
}
