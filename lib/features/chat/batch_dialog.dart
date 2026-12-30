part of 'general_chat.dart';

class _BatchDialog extends StatefulWidget {
  const _BatchDialog(this.store, this.queue, this.messages);
  final WorkspaceStore store;
  final ChatProposals queue;
  final List<JsonObject> messages;

  @override
  State<_BatchDialog> createState() => _BatchDialogState();
}

class _BatchDialogState extends State<_BatchDialog> {
  Color color(VectorColor role) => context.appearance.color(role);
  ChatProposals get queue => widget.queue;
  JsonObject get current => widget.store.document.data;
  late final marker = queue.marker;
  // Reuse the already sorted project view. Read no message bodies for rules
  // until the user asks for preview, including on range and checkbox changes.
  late final incoming = widget.messages
      .where((m) => m['author'] != 'me')
      .toList();
  late final people = {
    for (final p in (current['members'] as List).whereType<Map>())
      p['id']: p['name'],
  };
  final selection = <JsonObject>{};
  final included = <ChatCheck>{};
  ChatBatch? batch;
  Map<ChatGroup, List<ChatCheck>> groups = {};
  ChatGroup group = ChatGroup.matched;
  bool saving = false;
  String? error;

  bool get available =>
      queue.readable(current) && queue.enabled && queue.marker == marker;

  void range(int count) {
    setState(() {
      error = null;
      selection
        ..clear()
        ..addAll(incoming.take(count));
    });
  }

  void preview() {
    if (selection.isEmpty || !available) return;
    setState(() {
      try {
        final result = queue.preview(current, selection);
        batch = result;
        groups = {for (final g in ChatGroup.values) g: []};
        for (final row in result.rows) {
          groups[row.group]!.add(row);
        }
        group = ChatGroup.values.firstWhere((g) => groups[g]!.isNotEmpty);
        included
          ..clear()
          ..addAll(groups[ChatGroup.matched]!);
        error = null;
      } on StateError catch (e) {
        error = e.message;
      }
    });
  }

  Future<void> apply() async {
    if (saving || included.isEmpty || !available) return;
    setState(() {
      saving = true;
      error = null;
    });
    try {
      final rollback = batch!.apply(current, included);
      final failure = await saveOrRollback(widget.store, rollback);
      if (!mounted) return;
      if (failure == null) {
        // Keep the route locked through its exit animation. The store emits
        // our own change before the outgoing dialog has been disposed.
        Navigator.pop(context, true);
        return;
      }
      error = 'Пакет не сохранён. Проверьте доступ к диску и повторите.';
    } on StateError catch (e) {
      error = e.message;
    }
    if (mounted) {
      setState(() => saving = false);
    }
  }

  Widget action(String label, VoidCallback onPressed) => TextButton(
    style: vectorActionStyle(appearance: context.appearance),
    onPressed: onPressed,
    child: Text(label),
  );

  Widget row(int index) {
    final check = batch == null ? null : groups[group]![index];
    final m = check?.message ?? incoming[index];
    if (m['room'] != queue.room || m['author'] == 'me') {
      return const SizedBox.shrink();
    }
    final selected = check == null
        ? selection.contains(m)
        : included.contains(check);
    final selectable = check == null || check.group == ChatGroup.matched;
    final at = DateTime.fromMillisecondsSinceEpoch(m['at']);
    String pad(int n) => n.toString().padLeft(2, '0');
    final caption =
        '${people[m['author']] ?? m['author']}   ·   ${pad(at.day)}.${pad(at.month)}   ${pad(at.hour)}:${pad(at.minute)}';
    final label = Text(
      selectable ? caption : '${check.reason}   ·   $caption',
      style: TextStyle(
        fontSize: 12,
        color: color(selected ? VectorColor.accent : VectorColor.text3),
      ),
      maxLines: 1,
      overflow: TextOverflow.ellipsis,
    );
    final text = Text(
      m['text'],
      maxLines: check == null ? 2 : null,
      overflow: check == null ? TextOverflow.ellipsis : TextOverflow.clip,
      softWrap: true,
      style: TextStyle(fontSize: 13.5, color: color(VectorColor.text1)),
    );
    if (!selectable) {
      return ListTile(
        contentPadding: const EdgeInsets.symmetric(horizontal: 10),
        title: label,
        subtitle: text,
      );
    }
    return CheckboxListTile(
      key: ValueKey('batch-row-${m['id']}'),
      value: selected,
      controlAffinity: ListTileControlAffinity.leading,
      contentPadding: const EdgeInsets.only(right: 8),
      activeColor: color(VectorColor.accent),
      checkColor: color(VectorColor.onAccent),
      checkboxShape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(4),
      ),
      side: BorderSide(color: color(VectorColor.text3)),
      title: label,
      subtitle: text,
      onChanged: (v) => setState(() {
        error = null;
        if (check != null) {
          if (selected) {
            included.remove(check);
          } else {
            included.add(check);
          }
        } else if (selected) {
          selection.remove(m);
        } else if (selection.length < ChatBatch.limit) {
          selection.add(m);
        } else {
          error =
              'До ${ChatBatch.limit} сообщений за раз. Снимите одну отметку.';
        }
      }),
    );
  }

  Widget tab(ChatGroup value, String label) => ChoiceChip(
    label: Text('$label · ${groups[value]!.length}'),
    selected: group == value,
    onSelected: (_) => setState(() => group = value),
  );

  @override
  Widget build(BuildContext context) => StreamBuilder<void>(
    stream: widget.store.changes,
    builder: (_, snapshot) {
      if (!available ||
          (!saving && snapshot.connectionState == ConnectionState.active)) {
        return VectorDialog(
          title: const Text('Проверка остановлена'),
          content: const Text(
            'Данные или доступ изменились. Откройте выбор заново.',
          ),
          confirmLabel: 'Закрыть',
          onConfirm: () => Navigator.pop(context),
        );
      }
      final review = batch != null;
      final length = review ? groups[group]!.length : incoming.length;
      final project = (current['projects'] as List).singleWhere(
        (p) => p['id'] == queue.room,
      );
      final confirm = review
          ? (included.isEmpty ? null : apply)
          : (selection.isEmpty ? null : preview);
      return PopScope(
        canPop: !saving,
        child: AbsorbPointer(
          absorbing: saving,
          child: ExcludeFocus(
            excluding: saving,
            child: CallbackShortcuts(
              bindings: {
                const SingleActivator(LogicalKeyboardKey.enter, control: true):
                    ?confirm,
              },
              child: Focus(
                autofocus: true,
                skipTraversal: true,
                child: VectorDialog(
                  contentWidth: 580,
                  title: Text(
                    review ? 'Проверка сообщений' : 'Выберите входящие',
                  ),
                  content: Column(
                    mainAxisSize: MainAxisSize.min,
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    spacing: 10,
                    children: [
                      Text(
                        '${project['title']}   /   $marker в начале сообщения',
                        maxLines: 2,
                        overflow: TextOverflow.ellipsis,
                        style: TextStyle(color: color(VectorColor.text2)),
                      ),
                      Wrap(
                        spacing: 6,
                        crossAxisAlignment: WrapCrossAlignment.center,
                        children: [
                          if (review) ...[
                            tab(ChatGroup.matched, 'Совпали'),
                            tab(ChatGroup.skipped, 'Пропущены'),
                            tab(ChatGroup.handled, 'Обработаны'),
                            action(
                              'К выбору',
                              () => setState(() {
                                batch = null;
                                error = null;
                              }),
                            ),
                          ] else ...[
                            Text(
                              'Выбрано ${selection.length} / ${ChatBatch.limit}',
                              style: TextStyle(
                                fontWeight: FontWeight.w600,
                                color: color(VectorColor.accent),
                              ),
                            ),
                            for (final n in [20, ChatBatch.limit])
                              if (incoming.length >= n)
                                action('Последние $n', () => range(n)),
                            if (selection.isNotEmpty)
                              action('Снять все', () => range(0)),
                          ],
                        ],
                      ),
                      Divider(height: 1, color: color(VectorColor.stroke2)),
                      SizedBox(
                        height: (MediaQuery.sizeOf(context).height - 345).clamp(
                          150.0,
                          416.0,
                        ),
                        child: length == 0
                            ? Center(
                                child: Text(
                                  review
                                      ? 'В этой группе нет сообщений'
                                      : 'Входящих сообщений пока нет.',
                                ),
                              )
                            : ListView.separated(
                                key: PageStorageKey(
                                  review ? group.name : 'selection',
                                ),
                                primary: false,
                                padding: EdgeInsets.zero,
                                itemCount: length,
                                itemBuilder: (_, i) => row(i),
                                separatorBuilder: (_, _) => Divider(
                                  height: 1,
                                  color: color(VectorColor.stroke1),
                                ),
                              ),
                      ),
                      Text(
                        error ??
                            (review
                                ? 'В очередь попадут только отмеченные совпадения. Создание задач — отдельный шаг.'
                                : 'Отметьте сообщения или выберите последние входящие. Проверка начнётся по кнопке.'),
                        style: TextStyle(
                          color: color(
                            error == null
                                ? VectorColor.text2
                                : VectorColor.danger,
                          ),
                          fontSize: 12.5,
                        ),
                      ),
                    ],
                  ),
                  confirmLabel: saving
                      ? 'Сохранение…'
                      : review
                      ? 'В очередь · ${included.length}'
                      : 'Проверить · ${selection.length}',
                  onConfirm: saving ? null : confirm,
                ),
              ),
            ),
          ),
        ),
      );
    },
  );
}
