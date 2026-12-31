import 'package:vector/shared/vector_icon.dart';
import 'package:file_selector/file_selector.dart' show XTypeGroup, openFile;
import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';

import '../../core/save_change.dart';
import '../../data/calendar_zones.dart';
import '../../data/vector_document.dart';
import '../../data/workspace_store.dart';
import '../../domain/ics_import.dart';
import '../../domain/event_time.dart';
import '../../shared/vector_dialog.dart';
import '../../shared/vector_palette.dart';
import '../projects/projects.dart';

Future<String?> _pick() async => (await openFile(
  acceptedTypeGroups: const [
    XTypeGroup(label: 'iCalendar', extensions: ['ics']),
  ],
))?.path;

Future<List<JsonObject>?> showIcsImport(
  BuildContext context,
  WorkspaceStore store, {
  Future<String?> Function()? pick,
}) async {
  final dest = IcsDestination(store.document.data);
  String? path;
  try {
    path = await (pick ?? _pick)();
  } on Exception {
    if (context.mounted) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('Не удалось выбрать календарь')),
      );
    }
    return null;
  }
  if (path == null || !context.mounted) return null;
  return showVectorDialog<List<JsonObject>>(
    context: context,
    builder: (_) => _IcsDialog(store, dest, path!),
  );
}

class _IcsDialog extends StatefulWidget {
  const _IcsDialog(this.store, this.dest, this.path);
  final WorkspaceStore store;
  final IcsDestination dest;
  final String path;
  @override
  State<_IcsDialog> createState() => _IcsDialogState();
}

class _IcsDialogState extends State<_IcsDialog> {
  Color _c(VectorColor role) => context.appearance.color(role);
  IcsReview? review;
  String? projectId, zone, error;
  bool loading = true, saving = false, invalidReview = false;
  int index = 0;
  int? limit;
  JsonObject get data => widget.store.document.data;
  @override
  void initState() {
    super.initState();
    _read();
  }

  Future<void> _read({int? nextLimit, String? nextZone}) async {
    if (!loading) {
      setState(() {
        loading = true;
        error = null;
      });
    }
    final before = review;
    try {
      final result = await reviewIcs(
        widget.path,
        widget.dest.previous,
        snapshot: before?.file,
        zone: nextZone,
        limit: nextLimit,
      );
      if (!mounted) return;
      for (var i = 0; i < result.rows.length; i++) {
        if (!widget.dest.mayUpdate(result.rows[i])) {
          result.rows[i] = IcsRow(
            result.rows[i].title,
            'Нет доступа к прежней записи',
          );
        }
      }
      if (before != null) {
        final oldByKey = {
          for (final row in before.rows)
            if (row.allowed) (row.values!['icsImport']['uid'], row.slot): row,
        };
        for (final row in result.rows.where((r) => r.allowed)) {
          final meta = row.values!['icsImport'];
          final old = oldByKey[(meta['uid'], row.slot)];
          if (old != null) {
            row.selected =
                old.values!['icsImport']['version'] == meta['version'] &&
                old.selected;
          }
        }
      }
      if (result.rows.any((row) => row.series != null)) {
        // Interleaved cycles are easier to inspect in calendar order.
        String date(IcsRow r) =>
            '${r.values?['start'] ?? '9999'}|${r.values?['time'] ?? ''}|${r.series?.uid ?? ''}|${r.slot ?? ''}';
        result.rows.sort((a, b) => date(a).compareTo(date(b)));
      }
      invalidReview = false;
      limit = nextLimit;
      zone = nextZone;
      index = 0;
      review = result;
    } on FormatException catch (e) {
      error = e.message;
    } on ArgumentError {
      error = 'Не удалось разобрать календарь на этом устройстве.';
    } on Exception {
      error = 'Не удалось прочитать файл календаря.';
    } finally {
      if (mounted) {
        setState(() {
          loading = false;
          invalidReview = error != null;
        });
      }
    }
  }

  Future<void> _confirm() async {
    final batch = review;
    if (invalidReview ||
        loading ||
        saving ||
        batch == null ||
        batch.rows.any((e) => e.unresolved) ||
        !batch.rows.any((e) => e.selected)) {
      return;
    }
    if (!widget.dest.unchanged(data, projectId) ||
        batch.rows.any((r) => r.selected && !widget.dest.mayUpdate(r))) {
      setState(() => error = 'Календарь изменился. Откройте файл заново.');
      return;
    }
    setState(() {
      saving = true;
      error = null;
    });
    final change = widget.dest.apply(
      data,
      batch,
      projectId,
      () => newEntityId('ev'),
    );
    final failed = await saveOrRollback(widget.store, change.rollback);
    if (!mounted) return;
    if (failed == null) {
      Navigator.pop(context, change.events);
      return;
    }
    setState(() {
      saving = false;
      error = 'Запись не удалась. Пакет отменён, можно повторить.';
    });
  }

  @override
  Widget build(BuildContext context) => StreamBuilder<void>(
    stream: widget.store.changes,
    builder: (context, _) {
      if (saving) {
        return const PopScope(
          canPop: false,
          child: Center(
            child: Material(
              color: Colors.transparent,
              child: Text('Сохранение событий…'),
            ),
          ),
        );
      }
      final batch = review;
      final valid = widget.dest.available(data, projectId);
      final count = valid && !loading && !invalidReview
          ? batch?.rows.where((r) => r.selected).length ?? 0
          : 0;
      final blocked = !valid
          ? 'Пространство или проект недоступны. Выберите файл заново.'
          : loading
          ? 'Проверка календаря…'
          : batch == null
          ? error ?? 'Нет событий'
          : null;
      return CallbackShortcuts(
        bindings: {
          const SingleActivator(LogicalKeyboardKey.enter, control: true):
              _confirm,
        },
        child: VectorDialog(
          title: const Text('Импорт событий'),
          contentWidth: 846,
          confirmLabel:
              batch?.rows.any((r) => r.selected && r.updateBusy) == true
              ? 'Применить · $count'
              : 'Добавить · $count',
          onConfirm:
              blocked != null ||
                  count == 0 ||
                  batch?.rows.any((r) => r.unresolved) == true
              ? null
              : _confirm,
          content: blocked != null ? Text(blocked) : _panel(context, batch!),
        ),
      );
    },
  );

  Widget _menu(
    String label,
    String? value,
    Map<String, String> items,
    ValueChanged<String?> select,
  ) => DropdownButtonFormField<String>(
    initialValue: value ?? '',
    isExpanded: true,
    decoration: InputDecoration(labelText: label),
    items: [
      for (final e in items.entries)
        DropdownMenuItem(
          value: e.key,
          child: Text(e.value, maxLines: 1, overflow: TextOverflow.ellipsis),
        ),
    ],
    onChanged: (v) => select(v == '' ? null : v),
  );

  String _date(Object? date) => date.toString().split('-').reversed.join('.');

  Widget _panel(BuildContext context, IcsReview batch) {
    final rows = batch.rows, file = batch.file;
    final excluded = rows.where((r) => !r.allowed).length;
    final projects = widget.dest.projects;
    final current = rows[index];
    final series = rows.map((r) => r.series).nonNulls.toSet();
    final count = rows.where((r) => r.values != null).length;
    final dates =
        rows
            .where((r) => r.values != null)
            .map((r) => r.values!['start'] as String)
            .toList()
          ..sort();
    final selected = rows.any((row) => row.selected);
    final previous = current.prior;
    final busyChange =
        current.updateBusy || rows.any((r) => r.selected && r.updateBusy);
    final compare =
        (current.allowed && previous != null) ||
        rows.any((row) => row.selected && row.prior != null);
    final names = {
      for (final p in projects) p['id'] as String: p['title'].toString(),
    };
    final canCompare =
        previous != null &&
        (previous['projectId'] == null ||
            names.containsKey(previous['projectId']));
    return SizedBox(
      height: (MediaQuery.sizeOf(context).height - 209)
          .clamp(300, 525)
          .toDouble(),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Row(
            children: [
              Expanded(
                child: Text(
                  file.name,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(
                    color: _c(VectorColor.text1),
                    fontWeight: FontWeight.w600,
                  ),
                ),
              ),
              Text(
                '${file.size} Б   ·   ${series.isEmpty ? 'Событий' : 'Строк'}: ${rows.length}   ·   Исключено: $excluded${file.other > 0 ? '   ·   Других записей: ${file.other}' : ''}',
                style: TextStyle(fontSize: 12, color: _c(VectorColor.text2)),
              ),
              const SizedBox(width: 10),
              TextButton(
                style: vectorActionStyle(appearance: context.appearance)
                    .copyWith(
                      minimumSize: const WidgetStatePropertyAll(Size(94, 24)),
                    ),
                onPressed: !selected && !rows.any((e) => e.suggested)
                    ? null
                    : () => setState(() {
                        for (final row in rows) {
                          row.selected = !selected && row.suggested;
                        }
                      }),
                child: Text(selected ? 'Снять выбор' : 'Выбрать новые'),
              ),
            ],
          ),
          const SizedBox(height: 10),
          Row(
            children: [
              Expanded(
                child: _menu('Назначение', projectId, {
                  '': 'Личные события',
                  ...names,
                }, (id) => setState(() => projectId = id)),
              ),
              if (file.floating) ...[
                const SizedBox(width: 12),
                Expanded(
                  child: _menu('Для времени без пояса', zone, {
                    '': 'Выберите пояс',
                    for (final z in calendarZones.keys) z: z,
                  }, (v) => _read(nextLimit: limit, nextZone: v)),
                ),
              ],
              if (file.needsLimit) ...[
                const SizedBox(width: 12),
                Expanded(
                  child: _menu(
                    'Серии без конца',
                    limit?.toString(),
                    {
                      '': 'Укажите предел',
                      for (final n in [1, 4, 10, 20, 50, 100])
                        '$n': 'Первые даты · $n',
                    },
                    (v) =>
                        _read(nextLimit: int.tryParse(v ?? ''), nextZone: zone),
                  ),
                ),
              ],
            ],
          ),
          if (series.isNotEmpty) ...[
            const SizedBox(height: 10),
            Row(
              children: [
                VectorIcon(
                  Icons.repeat_rounded,
                  size: 16,
                  color: _c(VectorColor.accent),
                ),
                const SizedBox(width: 7),
                Text(
                  'Серий: ${series.length}   ·   Дат: $count',
                  style: TextStyle(
                    color: _c(VectorColor.text1),
                    fontWeight: FontWeight.w600,
                    fontSize: 13,
                  ),
                ),
                const SizedBox(width: 12),
                Text(
                  '${_date(dates.first)} — ${_date(dates.last)}',
                  style: TextStyle(color: _c(VectorColor.text2), fontSize: 12),
                ),
              ],
            ),
          ],
          const SizedBox(height: 12),
          Expanded(
            child: DecoratedBox(
              decoration: BoxDecoration(
                borderRadius: BorderRadius.circular(5),
                border: Border.all(color: _c(VectorColor.stroke2)),
              ),
              child: Row(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  Expanded(
                    flex: 5,
                    child: ListView.builder(
                      primary: false,
                      itemExtent: series.isEmpty ? 61 : 51,
                      itemCount: rows.length,
                      itemBuilder: (_, i) => _row(rows[i], i),
                    ),
                  ),
                  VerticalDivider(width: 1, color: _c(VectorColor.stroke2)),
                  Expanded(
                    flex: 6,
                    child: SingleChildScrollView(
                      primary: false,
                      key: ValueKey(index),
                      padding: const EdgeInsets.symmetric(
                        horizontal: 15,
                        vertical: 12,
                      ),
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(
                            current.title,
                            style: TextStyle(
                              color: _c(VectorColor.text1),
                              fontSize: 16,
                              fontWeight: FontWeight.w600,
                            ),
                          ),
                          const SizedBox(height: 6),
                          Text(
                            current.status,
                            style: TextStyle(color: _tone(current)),
                          ),
                          if (current.busyConflict && canCompare) ...[
                            const SizedBox(height: 8),
                            const Text(
                              'Какую занятость сохранить?',
                              style: TextStyle(fontWeight: FontWeight.w600),
                            ),
                            for (final local in [true, false])
                              TextButton.icon(
                                style: vectorActionStyle(
                                  appearance: context.appearance,
                                ),
                                icon: VectorIcon(
                                  current.keepLocal == local
                                      ? Icons.radio_button_checked
                                      : Icons.radio_button_unchecked,
                                  size: 16,
                                  color: _c(
                                    current.keepLocal == local
                                        ? VectorColor.accent
                                        : VectorColor.text3,
                                  ),
                                ),
                                onPressed: () => setState(() {
                                  current.keepLocal = local;
                                  current.selected = true;
                                }),
                                label: Text(
                                  local
                                      ? 'Моя · ${availabilityLabels[eventAvailability(previous)]}'
                                      : 'Из файла · ${availabilityLabels[current.values!['icsImport']['transp']]}',
                                ),
                              ),
                          ],
                          if (current.series case final info?) ...[
                            const SizedBox(height: 10),
                            Text(
                              info.cadence,
                              style: TextStyle(
                                color: _c(VectorColor.text1),
                                fontWeight: FontWeight.w600,
                              ),
                            ),
                            Text(
                              '${info.first} — ${info.last}  ·  Дат: ${info.total}',
                              style: TextStyle(
                                color: _c(VectorColor.text2),
                                fontSize: 12.5,
                              ),
                            ),
                            Text(
                              'Исключений: ${info.excluded}  ·  Переносов: ${info.moved}',
                              style: TextStyle(
                                color: _c(VectorColor.text2),
                                fontSize: 12.5,
                              ),
                            ),
                            if (current.moved || current.values == null)
                              Text(
                                'Исходная дата · ${_slotLabel(current.slot!)}',
                                style: TextStyle(
                                  color: _c(VectorColor.warn),
                                  fontSize: 12.5,
                                ),
                              ),
                          ],
                          if (current.values case final v?) ...[
                            const SizedBox(height: 10),
                            IcsDetails(values: v),
                          ],
                          if (previous != null) ...[
                            Divider(height: 22, color: _c(VectorColor.stroke2)),
                            if (canCompare) ...[
                              Text(
                                'В календаре · ${names[previous['projectId']] ?? 'Личные события'}',
                                style: TextStyle(
                                  fontSize: 12,
                                  color: _c(VectorColor.text3),
                                ),
                              ),
                              Text(previous['title'].toString()),
                              if (previous['localTransp'] != null)
                                Text(
                                  'Мой выбор · ${availabilityLabels[eventAvailability(previous)]}',
                                  style: TextStyle(
                                    color: _c(VectorColor.accent),
                                  ),
                                ),
                              Text(
                                [
                                  _date(previous['start']),
                                  if (previous['start'] != previous['end'])
                                    _date(previous['end']),
                                  previous['time'] ?? '',
                                ].join('  '),
                              ),
                              if (previous['icsImport'] is Map)
                                Text(
                                  '${_busyLabel(previous['icsImport'])}\nВ исходном файле до ${previous['icsImport']['endLabel']}  ·  ${previous['icsImport']['duration']}',
                                  style: TextStyle(
                                    fontSize: 12,
                                    color: _c(VectorColor.text2),
                                  ),
                                ),
                              const SizedBox(height: 5),
                            ] else
                              const Text(
                                'Сведения о прежней записи недоступны',
                              ),
                          ],
                          if (file.needsLimit &&
                              !current.updateBusy &&
                              current.allowed &&
                              previous != null)
                            Text(
                              'При выборе появится отдельное событие. Прежняя запись сохранится.',
                              style: TextStyle(
                                color: _c(VectorColor.warn),
                                fontSize: 12.5,
                              ),
                            ),
                          if (current.values case final v?) ...[
                            if (v['note'] != '') ...[
                              Divider(
                                height: 20,
                                color: _c(VectorColor.stroke2),
                              ),
                              Text(
                                v['note'],
                                style: TextStyle(color: _c(VectorColor.text2)),
                              ),
                            ],
                          ],
                        ],
                      ),
                    ),
                  ),
                ],
              ),
            ),
          ),
          const SizedBox(height: 9),
          Text(
            error ??
                (rows.any((r) => r.unresolved)
                    ? 'Сравните занятость в отмеченных строках и выберите, что сохранить.'
                    : current.busyConflict
                    ? 'Выберите свою занятость или значение из файла. Подтвердите изменения кнопкой внизу.'
                    : busyChange
                    ? 'Занятость обновится в прежних событиях без копий. Для остальных выбранных строк будут созданы новые записи.'
                    : file.needsLimit
                    ? (limit == null
                          ? 'Без конечной даты нужен предел. Считаем с начала каждой серии до исключений.'
                          : 'Показана только часть бессрочных серий. Предел до исключений — $limit на серию.')
                    : compare
                    ? 'Изменения добавятся отдельно. Прежние события останутся в календаре.'
                    : 'Время показано в поясе события. Задачи и напоминания не создаются.'),
            style: TextStyle(
              color: _c(
                error == null
                    ? (file.needsLimit || compare)
                          ? VectorColor.warn
                          : VectorColor.text2
                    : VectorColor.danger,
              ),
              fontSize: 12.5,
            ),
          ),
        ],
      ),
    );
  }

  String _slotLabel(String s) {
    if (!RegExp(r'^\d{8}(T\d{6}Z?)?$').hasMatch(s)) return '—';
    final date =
        '${s.substring(6, 8)}.${s.substring(4, 6)}.${s.substring(0, 4)}';
    if (s.length == 8) return date;
    final seconds = s.substring(13, 15);
    return '$date  ${s.substring(9, 11)}:${s.substring(11, 13)}${seconds == '00' ? '' : ':$seconds'}${s.endsWith('Z') ? ' UTC' : ''}';
  }

  Color _tone(IcsRow row) => _c(
    !row.allowed
        ? VectorColor.text2
        : row.status == 'Новое'
        ? VectorColor.accent
        : VectorColor.warn,
  );
  Widget _row(IcsRow row, int i) {
    final meta = row.values?['icsImport'];
    return Material(
      color: _c(index == i ? VectorColor.active : VectorColor.bg2),
      child: InkWell(
        autofocus: i == 0,
        focusColor: _c(VectorColor.accentSoft),
        onTap: () => setState(() => index = i),
        child: Row(
          children: [
            Checkbox(
              value: row.selected,
              activeColor: _c(VectorColor.accent),
              checkColor: _c(VectorColor.onAccent),
              semanticLabel:
                  '${row.updateBusy ? 'Обновить занятость' : 'Добавить'} ${row.title}${row.slot == null ? '' : ' ${_slotLabel(row.slot!)}'}',
              onChanged: !row.allowed
                  ? null
                  : (v) => setState(() {
                      index = i;
                      row.selected = v == true;
                    }),
            ),
            Expanded(
              child: Column(
                mainAxisAlignment: MainAxisAlignment.center,
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    row.title,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: TextStyle(
                      fontSize: 13.5,
                      fontWeight: FontWeight.w600,
                      color: _c(
                        index == i ? VectorColor.accent : VectorColor.text1,
                      ),
                    ),
                  ),
                  const SizedBox(height: 3),
                  Text(
                    [
                      if (meta != null)
                        if (row.series != null)
                          meta['beginLabel'].toString().replaceAll('  ', ' ')
                        else
                          meta['beginLabel'].toString().split('  UTC').first,
                      if (meta == null && row.slot != null)
                        _slotLabel(row.slot!),
                      if (row.unresolved)
                        'Выберите занятость'
                      else if (row.busyConflict)
                        'Занятость отличается'
                      else if (row.moved && row.allowed)
                        'Перенос'
                      else
                        row.status,
                    ].join(' · '),
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: TextStyle(fontSize: 12, color: _tone(row)),
                  ),
                ],
              ),
            ),
            if (row.series != null)
              Padding(
                padding: const EdgeInsets.only(right: 5),
                child: VectorIcon(
                  Icons.repeat_rounded,
                  size: 16,
                  color: _c(
                    index == i ? VectorColor.accent : VectorColor.text3,
                  ),
                ),
              ),
            const SizedBox(width: 8),
          ],
        ),
      ),
    );
  }
}

String _busyLabel(Map meta) => switch (meta['transp']) {
  'OPAQUE' => 'Занимает время',
  'TRANSPARENT' => 'Не занимает время',
  _ => 'Прежняя занятость неизвестна',
};

class IcsDetails extends StatelessWidget {
  const IcsDetails({super.key, required this.values, this.source = false});
  final JsonObject values;
  final bool source;

  @override
  Widget build(BuildContext context) {
    final meta = values['icsImport'] as Map;
    final allDay = meta['allDay'] == true;
    final status = switch (meta['status']) {
      'TENTATIVE' => 'Предварительно',
      'CONFIRMED' => 'Подтверждено',
      _ => 'Статус не указан',
    };
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Text(
          [
            if (source) 'В файле ICS',
            allDay ? 'Весь день' : meta['zone'],
            meta['duration'],
          ].join('  ·  '),
          style: TextStyle(
            fontWeight: FontWeight.w600,
            color: context.appearance.color(VectorColor.text1),
          ),
        ),
        const SizedBox(height: 5),
        Text(
          _busyLabel(meta),
          style: TextStyle(
            color: context.appearance.color(
              meta['transp'] == 'TRANSPARENT'
                  ? VectorColor.text2
                  : VectorColor.warn,
            ),
          ),
        ),
        Text('С   ${meta['beginLabel']}'),
        Text('До  ${meta['endLabel']}${allDay ? '  (не включая)' : ''}'),
        if (!source) ...[
          const SizedBox(height: 5),
          Text(
            '$status  ·  Версия ${meta['sequence']}',
            style: TextStyle(
              color: context.appearance.color(VectorColor.text2),
              fontSize: 12,
            ),
          ),
        ],
      ],
    );
  }
}
