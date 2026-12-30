import 'package:material_ui/material_ui.dart';

import '../../core/save_change.dart';
import '../../shared/vector_dialog.dart';
import '../../data/workspace_store.dart';
import '../../data/vector_document.dart';
import '../../domain/ideas.dart';
import '../../domain/task_source.dart';
import '../../domain/proposal_rule.dart';
import '../../shared/vector_icon.dart';
import '../../shared/vector_palette.dart';

class ProposalDialog extends StatefulWidget {
  const ProposalDialog(
    this.store,
    this.queue, {
    this.selected,
    this.startSettings = false,
    this.persist,
    super.key,
  });
  final Future<void> Function(void Function() Function())? persist;
  final WorkspaceStore store;
  final LocalProposals queue;
  final JsonObject? selected;
  final bool startSettings;
  @override
  State<ProposalDialog> createState() => _ProposalDialogState();
}

class _ProposalDialogState extends State<ProposalDialog> {
  LocalProposals get queue => widget.queue;
  bool get ideas => queue is IdeaProposals;
  Color color(VectorColor role) => context.appearance.color(role);
  late String marker;
  late bool settings;
  String sample = '#задача Проверить макет';
  String? error;
  bool checkFailed = false;
  bool saving = false, later = false;
  int index = 0;

  @override
  void initState() {
    super.initState();
    marker = queue.available ? queue.marker : LocalProposals.markers.first;
    final active = queue.pending;
    settings =
        queue.available &&
        (widget.startSettings || !queue.enabled && active.isEmpty);
    later =
        ideas &&
        active.isNotEmpty &&
        active.every((i) => i['state'] == 'later');
    final selected = widget.selected;
    final source = queue;
    if (ideas) sample = '$marker Проверить макет';
    if (selected != null && source is ChatProposals) {
      _save(() => source.submit(selected), checking: true);
    }
  }

  bool get available =>
      queue.readable(widget.store.document.data) && queue.available;

  Future<void> _save(
    void Function() Function() change, {
    bool close = false,
    bool checking = false,
  }) async {
    if (saving || !available) return;
    setState(() {
      saving = true;
      error = null;
    });
    try {
      final persist = widget.persist;
      if (persist != null) {
        await persist(change);
      } else {
        final failure = await saveOrRollback(widget.store, change());
        if (failure != null) {
          error = 'Не удалось сохранить изменения. Проверьте доступ к диску и повторите.';
          return;
        }
      }
      if (!mounted) return;
      if (close) {
        Navigator.pop(context);
      }
    } on StateError catch (e) {
      error = e.message;
    } catch (_) {
      error = 'Не удалось сохранить изменения. Проверьте доступ к диску и повторите.';
    } finally {
      if (mounted) {
        setState(() {
          checkFailed = checking && error != null;
          saving = false;
        });
      }
    }
  }

  Widget _button(String label, VoidCallback press, {bool danger = false}) =>
      TextButton(
        style: vectorActionStyle(
          appearance: context.appearance,
          destructive: danger,
        ),
        onPressed: press,
        child: Text(label),
      );

  List<Widget> _settings() {
    final matches = LocalProposals.accepts(marker, sample);
    return [
      if (ideas)
        const Text(
          'Только новые записи «В мысли» в этом пространстве. Старые мысли и правки пропускаются.',
        )
      else
        const Text(
          'Только входящие этого проекта. Для одной реплики нажмите «Проверить», для нескольких — «Выбрать» в шапке чата.',
        ),
      Wrap(
        spacing: 8,
        children: [
          for (final m in LocalProposals.markers)
            ChoiceChip(
              label: Text(m),
              selected: m == marker,
              onSelected: (_) => setState(() => marker = m),
            ),
        ],
      ),
      if (ideas)
        const Text(
          'В начале мысли укажите маркер, затем пробел или перенос строки и текст. Регистр важен.',
        )
      else
        const Text(
          'В начале сообщения — выбранный маркер, затем пробел или перенос строки и текст. Регистр важен.',
        ),
      TextFormField(
        key: const ValueKey('proposal-example'),
        initialValue: sample,
        maxLines: 3,
        minLines: 1,
        decoration: const InputDecoration(
          labelText: 'Проверить пример · без сохранения',
        ),
        onChanged: (s) => setState(() => sample = s),
      ),
      Text(
        matches
            ? 'Совпадение · в очередь на проверку'
            : ideas
            ? 'Нет совпадения · мысль останется в Обзоре'
            : 'Нет совпадения · сообщение будет пропущено',
        style: TextStyle(
          color: color(matches ? VectorColor.accent : VectorColor.text2),
        ),
      ),
      const Text('Задачи создаются только после подтверждения черновика.'),
      if (queue.enabled)
        Align(
          alignment: Alignment.centerLeft,
          child: _button(
            'Выключить правило',
            () => _save(
              () => queue.configure(queue.marker, enable: false),
              close: true,
            ),
            danger: true,
          ),
        ),
    ];
  }

  @override
  Widget build(BuildContext context) => StreamBuilder<void>(
    stream: widget.store.changes,
    builder: (_, _) => _body(),
  );

  Widget _body() {
    if (!available) {
      return VectorDialog(
        title: const Text('Предложения'),
        content: Text(
          ideas
              ? 'Мысли или правило недоступны.'
              : 'Чат или правило недоступны.',
        ),
        confirmLabel: 'Закрыть',
        onConfirm: () => Navigator.pop(context),
      );
    }
    // Never present a different queued item as the result of a failed check.
    if (checkFailed) {
      return VectorDialog(
        title: const Text('Проверка сообщения'),
        content: Semantics(liveRegion: true, child: Text(error!)),
        cancelLabel: 'Закрыть',
        confirmLabel: 'К предложениям',
        onConfirm: () => setState(() {
          checkFailed = false;
          error = null;
        }),
      );
    }
    final source = queue;
    final project = source is ChatProposals
        ? (queue.data['projects'] as List).singleWhere(
            (p) => p['id'] == source.room,
          )
        : null;
    final all = queue.pending;
    final fresh = all.where((item) => item['state'] == 'new').length;
    final group = all
        .where((item) => (item['state'] == 'later') == later)
        .toList();
    final position = index.clamp(0, group.isEmpty ? 0 : group.length - 1);
    final item = group.elementAtOrNull(position);
    final message = item == null || settings || source is! ChatProposals
        ? null
        : source.resolve(item);
    final ideaIndex = item == null || settings || source is! IdeaProposals
        ? null
        : source.resolveIndex(item);
    final String? quote = ideaIndex == null
        ? (message?['text'])
        : queue.data['ideas'][ideaIndex];
    final sender = message == null
        ? null
        : (queue.data['members'] as List)
              .whereType<Map>()
              .where((m) => m['id'] == message['author'])
              .singleOrNull;
    final at = message == null
        ? null
        : DateTime.fromMillisecondsSinceEpoch(message['at']);
    String pad(int v) => v.toString().padLeft(2, '0');
    void show(bool deferred) {
      setState(() {
        later = deferred;
        index = 0;
        error = null;
      });
    }

    void configure() => setState(() {
      settings = true;
      error = null;
    });
    return PopScope(
      canPop: !saving,
      child: AbsorbPointer(
        absorbing: saving,
        child: ExcludeFocus(
          excluding: saving,
          child: VectorDialog(
            contentWidth: 470,
            title: Text(
              settings
                  ? (ideas ? 'Правило для мыслей' : 'Правило для чата')
                  : 'Предложения задач',
            ),
            content: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              mainAxisSize: MainAxisSize.min,
              spacing: 12,
              children: [
                Text(
                  ideas
                      ? 'Мысли   /   ${(queue.data['workspace'] as String).trim().isEmpty ? 'Текущее пространство' : queue.data['workspace']}'
                      : 'Локально   /   ${project['title']}',
                  maxLines: 2,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(
                    color: color(VectorColor.text2),
                    fontWeight: FontWeight.w600,
                  ),
                ),
                if (settings)
                  ..._settings()
                else ...[
                  Wrap(
                    crossAxisAlignment: WrapCrossAlignment.center,
                    spacing: 6,
                    children: [
                      ChoiceChip(
                        label: Text('Новые · $fresh'),
                        selected: !later,
                        onSelected: (_) => show(false),
                      ),
                      ChoiceChip(
                        label: Text('Позже · ${all.length - fresh}'),
                        selected: later,
                        onSelected: (_) => show(true),
                      ),
                      if (item != null)
                        _button(
                          queue.enabled
                              ? 'Правило · ${queue.marker}'
                              : 'Правило выключено',
                          configure,
                        ),
                    ],
                  ),
                  Divider(height: 1, color: color(VectorColor.stroke2)),
                  if (item == null)
                    Text(
                      later
                          ? 'Отложенных предложений пока нет.'
                          : queue.enabled
                          ? ideas
                                ? 'Новых предложений нет. Запишите мысль с маркером ${queue.marker} в начале.'
                                : 'Новых предложений нет. Нажмите «Проверить» у входящего сообщения с маркером ${queue.marker}.'
                          : 'Новых предложений нет. Правило выключено.',
                    )
                  else ...[
                    Row(
                      children: [
                        Expanded(
                          child: Text(
                            ideas
                                ? 'Маркер ${item['marker']} в начале мысли'
                                : 'Маркер ${item['marker']} в начале сообщения',
                            style: TextStyle(
                              color: color(VectorColor.accent),
                              fontWeight: FontWeight.w600,
                            ),
                          ),
                        ),
                        if (group.length > 1) ...[
                          IconButton(
                            tooltip: 'Предыдущее',
                            onPressed: position == 0
                                ? null
                                : () => setState(() => index = position - 1),
                            icon: const VectorIcon(
                              Icons.chevron_left,
                              size: 16,
                            ),
                          ),
                          Text('${position + 1} / ${group.length}'),
                          IconButton(
                            tooltip: 'Следующее',
                            onPressed: position == group.length - 1
                                ? null
                                : () => setState(() => index = position + 1),
                            icon: const VectorIcon(
                              Icons.chevron_right,
                              size: 16,
                            ),
                          ),
                        ],
                      ],
                    ),
                    if (quote == null)
                      const Text(
                        'Источник изменён или удалён. Создание задачи недоступно.',
                      )
                    else ...[
                      if (message != null)
                        Text(
                          "${sender?['name'] ?? message['author']}   ·   ${pad(at!.day)}.${pad(at.month)}.${at.year}    ${pad(at.hour)}:${pad(at.minute)}",
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: TextStyle(
                            color: color(VectorColor.text2),
                            fontWeight: FontWeight.w600,
                          ),
                        ),
                      Container(
                        decoration: BoxDecoration(
                          border: Border(
                            left: BorderSide(
                              width: 2,
                              color: color(VectorColor.accent),
                            ),
                          ),
                        ),
                        padding: const EdgeInsets.only(left: 12),
                        constraints: const BoxConstraints(maxHeight: 150),
                        child: SingleChildScrollView(
                          key: ObjectKey(item),
                          child: SelectableText(quote),
                        ),
                      ),
                      Text(
                        ideas
                            ? 'Проект и этап можно выбрать в черновике. Мысль сохранится.'
                            : 'В этот проект · без этапа. Можно изменить в черновике.',
                        style: TextStyle(color: color(VectorColor.text2)),
                      ),
                    ],
                    Wrap(
                      children: [
                        _button(
                          later
                              ? 'Вернуть'
                              : ideas
                              ? 'Отложить'
                              : 'Пропустить',
                          () => _save(() => queue.decide(item, dismiss: false)),
                        ),
                        _button(
                          'Отклонить',
                          () => _save(() => queue.decide(item, dismiss: true)),
                          danger: true,
                        ),
                      ],
                    ),
                  ],
                ],
                if (error != null)
                  Text(
                    error!,
                    style: TextStyle(color: color(VectorColor.danger)),
                  ),
              ],
            ),
            cancelLabel: settings ? 'Отмена' : 'Закрыть',
            confirmLabel: settings
                ? (queue.enabled ? 'Сохранить' : 'Включить правило')
                : item == null
                ? 'Настроить правило'
                : 'К черновику',
            onConfirm: settings
                ? () => _save(
                    () => queue.configure(marker, enable: true),
                    close: true,
                  )
                : item == null
                ? configure
                : quote == null
                ? null
                : () => Navigator.pop(context, item),
          ),
        ),
      ),
    );
  }
}
