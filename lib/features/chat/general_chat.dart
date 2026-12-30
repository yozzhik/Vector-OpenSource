import 'package:material_ui/material_ui.dart';
import 'package:flutter/services.dart';

import '../../core/save_change.dart';
import '../../shared/vector_dialog.dart';
import '../../data/workspace_store.dart';
import '../../data/vector_document.dart';
import '../../domain/task_source.dart';
import '../../shared/quote_menu.dart';
import '../../shared/vector_icon.dart';
import '../../shared/vector_palette.dart';
import '../projects/projects.dart';

import 'proposal_dialog.dart';
part 'batch_dialog.dart';

typedef ChatDraft = void Function(
  JsonObject message,
  TextSelection? selection, {
  JsonObject? proposal,
});

class ChatReveal {
  const ChatReveal(this.quote, this.back, {this.backLabel = 'К задаче'});
  final String backLabel;
  final ChatQuote quote;
  final VoidCallback back;
}

class GeneralChat extends StatefulWidget {
  const GeneralChat({
    super.key,
    required this.store,
    this.participants,
    this.sender,
    this.onTask,
    this.reveal,
    this.room = 'general',
    this.title = 'Общий чат',
  });
  final Widget? participants, sender;
  final ChatDraft? onTask;
  final ChatReveal? reveal;
  final String room, title;
  final WorkspaceStore store;
  @override
  State<GeneralChat> createState() => _GeneralChatState();
}

class _GeneralChatState extends State<GeneralChat> {
  final input = TextEditingController(), focus = FocusNode();
  bool sending = false;
  @override
  void dispose() {
    input.dispose();
    focus.dispose();
    super.dispose();
  }

  Future<void> send() async {
    if (input.text.trim().isEmpty || sending) return;
    final text = input.text;
    final msg = {
      'id': newEntityId('m'),
      'author': 'me',
      'room': widget.room,
      'text': text.trim(),
      'at': DateTime.now().millisecondsSinceEpoch,
    };
    final log = widget.store.document.data['chat'] as List;
    setState(() {
      sending = true;
      log.add(msg);
      input.clear();
    });
    try {
      await widget.store.save();
    } catch (e) {
      log.remove(msg);
      if (mounted) {
        if (input.text.isEmpty) input.text = text;
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text('Не удалось сохранить сообщение: $e')),
        );
      }
    } finally {
      if (mounted) setState(() => sending = false);
    }
  }

  ChatReveal? _lastReveal;
  final _header = GlobalKey();

  bool _reviewing = false;
  Future<void> _proposals(
    ChatProposals queue, {
    JsonObject? selected,
    List<JsonObject>? messages,
  }) async {
    if (_reviewing || sending) return;
    _reviewing = true;
    try {
      if (messages != null) {
        final added = await showVectorDialog<bool>(
          context: context,
          builder: (_) => _BatchDialog(widget.store, queue, messages),
        );
        if (!mounted ||
            added != true ||
            widget.room != queue.room ||
            !queue.readable(widget.store.document.data)) {
          return;
        }
        setState(() {});
      }
      final item = await showVectorDialog<JsonObject>(
        context: context,
        builder: (_) => ProposalDialog(widget.store, queue, selected: selected),
      );
      if (!mounted ||
          widget.room != queue.room ||
          !queue.readable(widget.store.document.data)) {
        return;
      }
      setState(() {});
      if (item == null) return;
      final message = queue.resolve(item);
      if (message != null) {
        widget.onTask!(message, null, proposal: item);
      }
    } finally {
      _reviewing = false;
    }
  }

  Widget _messages(List<JsonObject> messages, ChatProposals? queue) {
    final data = widget.store.document.data;
    final reveal = widget.reveal;
    final check = queue?.enabled == true;
    final target = reveal?.quote.resolve(data);
    final index = target == null ? -1 : messages.indexOf(target);
    final people = {
      for (final m in (data['members'] as List).whereType<Map>())
        m['id']: m['name'],
    };
    Widget row(int i) {
      final m = messages[i];
      final mine = m['author'] == 'me';
      final selected = i == index;
      final marker = selected ? reveal!.quote : null;
      final date = DateTime.fromMillisecondsSinceEpoch(m['at']);
      final color = context.appearance.color;
      final action = widget.onTask;
      final body = m['text'] as String;
      final canDraft = action != null && body.trim().isNotEmpty && !sending;
      return Align(
        alignment: mine ? Alignment.centerRight : Alignment.centerLeft,
        child: Container(
          margin: const EdgeInsets.symmetric(vertical: 3),
          padding: const EdgeInsets.fromLTRB(10, 6, 10, 7),
          decoration: BoxDecoration(
            color: color(mine ? VectorColor.active : VectorColor.bg2),
            border: selected
                ? Border.all(color: color(VectorColor.accent))
                : null,
            borderRadius: BorderRadius.circular(10),
          ),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Wrap(
                key: selected ? _header : null,
                crossAxisAlignment: WrapCrossAlignment.center,
                spacing: 9,
                children: [
                  if (!mine)
                    Text(
                      people[m['author']]?.toString() ??
                          m['author'].toString().replaceFirst('lan:', ''),
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: TextStyle(
                        fontSize: 12,
                        fontWeight: FontWeight.w600,
                        color: color(VectorColor.text2),
                      ),
                    ),
                  Text(
                    '${date.hour.toString().padLeft(2, '0')}:${date.minute.toString().padLeft(2, '0')}',
                    style: TextStyle(
                      fontSize: 11,
                      color: color(VectorColor.text3),
                    ),
                  ),
                  if (selected || canDraft)
                    if (i == 0 || selected)
                      TextButton(
                        key: ValueKey('chat-task-${m['id']}'),
                        style: TextButton.styleFrom(
                          padding: const EdgeInsets.symmetric(horizontal: 4),
                          minimumSize: const Size(28, 26),
                          tapTargetSize: MaterialTapTargetSize.shrinkWrap,
                          foregroundColor: color(VectorColor.accent),
                          textStyle: const TextStyle(
                            fontSize: 12,
                            fontWeight: FontWeight.w600,
                          ),
                        ),
                        onPressed: selected
                            ? reveal!.back
                            : () => action!(m, null),
                        child: Row(
                          mainAxisSize: MainAxisSize.min,
                          spacing: 5,
                          children: [
                            VectorIcon(
                              selected ? Icons.arrow_back : Icons.add_task,
                              size: 14,
                              color: color(VectorColor.accent),
                            ),
                            Text(selected ? reveal!.backLabel : 'В задачу'),
                          ],
                        ),
                      )
                    else
                      IconButton(
                        key: ValueKey('chat-task-${m['id']}'),
                        tooltip: 'В задачу',
                        style: IconButton.styleFrom(
                          minimumSize: const Size(28, 26),
                          padding: EdgeInsets.zero,
                          tapTargetSize: MaterialTapTargetSize.shrinkWrap,
                        ),
                        icon: VectorIcon(
                          Icons.add_task,
                          size: 14,
                          color: color(VectorColor.text3),
                        ),
                        onPressed: () => action!(m, null),
                      ),
                  if (check && canDraft && !mine)
                    if (i == 0)
                      TextButton.icon(
                        key: ValueKey('chat-check-${m['id']}'),
                        style: TextButton.styleFrom(
                          minimumSize: const Size(28, 26),
                          tapTargetSize: MaterialTapTargetSize.shrinkWrap,
                          padding: const EdgeInsets.symmetric(horizontal: 4),
                          foregroundColor: color(VectorColor.text2),
                          textStyle: const TextStyle(
                            fontSize: 12,
                            fontWeight: FontWeight.w600,
                          ),
                        ),
                        icon: VectorIcon(
                          Icons.playlist_add_check,
                          size: 16,
                          color: color(VectorColor.text2),
                        ),
                        label: const Text('Проверить'),
                        onPressed: () => _proposals(queue!, selected: m),
                      )
                    else
                      IconButton(
                        key: ValueKey('chat-check-${m['id']}'),
                        tooltip: 'Проверить по правилу ${queue!.marker}',
                        style: IconButton.styleFrom(
                          minimumSize: const Size(28, 26),
                          padding: EdgeInsets.zero,
                          tapTargetSize: MaterialTapTargetSize.shrinkWrap,
                        ),
                        icon: VectorIcon(
                          Icons.playlist_add_check,
                          size: 18,
                          color: color(VectorColor.text2),
                        ),
                        onPressed: () => _proposals(queue, selected: m),
                      ),
                ],
              ),
              SelectableText.rich(
                marker == null || marker.text == body
                    ? TextSpan(text: body)
                    : TextSpan(
                        children: [
                          TextSpan(text: body.substring(0, marker.start)),
                          TextSpan(
                            text: marker.text,
                            style: TextStyle(
                              color: color(VectorColor.accent),
                              fontWeight: FontWeight.w600,
                            ),
                          ),
                          TextSpan(
                            text: body.substring(
                              marker.start + marker.text.length,
                            ),
                          ),
                        ],
                      ),
                contextMenuBuilder: (_, field) {
                  final value = field.textEditingValue;
                  return quoteMenu(
                    field,
                    canDraft && value.text == body
                        ? () => action(m, value.selection)
                        : null,
                  );
                },
              ),
            ],
          ),
        ),
      );
    }

    if (index == 0 && reveal != null && _lastReveal != reveal) {
      _lastReveal = reveal;
      WidgetsBinding.instance.addPostFrameCallback((_) {
        final context = _header.currentContext;
        if (context != null && mounted && widget.reveal == reveal) {
          Scrollable.ensureVisible(
            context,
            alignmentPolicy: ScrollPositionAlignmentPolicy.keepVisibleAtStart,
          );
        }
      });
    }
    if (index <= 0) {
      return ListView.builder(
        key: ObjectKey(reveal),
        reverse: true,
        padding: const EdgeInsets.all(14),
        itemCount: messages.length,
        itemBuilder: (_, i) => row(i),
      );
    }
    // A variable-height history can be arbitrarily long. Start exactly at the
    // requested message, materialising neighbours lazily in both directions.
    const center = ValueKey('message-anchor');
    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: 14),
      child: CustomScrollView(
        key: ObjectKey(reveal),
        center: center,
        anchor: 0.22,
        slivers: [
          SliverList.builder(
            itemCount: messages.length - index - 1,
            itemBuilder: (_, i) => row(index + i + 1),
          ),
          SliverList.builder(
            key: center,
            itemCount: index + 1,
            itemBuilder: (_, i) => row(index - i),
          ),
        ],
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final color = context.appearance.color;
    final project = widget.participants != null;
    if ((project && widget.room == 'general') ||
        !canReadRoom(widget.store.document.data, widget.room)) {
      return const Center(child: Text('Чат недоступен'));
    }
    final queue = project && widget.onTask != null
        ? ChatProposals(widget.store.document.data, widget.room)
        : null;
    final count = queue?.pending.length ?? 0;
    final messages =
        (widget.store.document.data['chat'] as List)
            .whereType<JsonObject>()
            .where(
              (m) =>
                  m['room'] == widget.room &&
                  m['text'] is String &&
                  m['at'] is int &&
                  (m['at'] as int).abs() <= 8640000000000000,
            )
            .toList()
          ..sort((a, b) => (b['at'] as int).compareTo(a['at']));
    return Padding(
      padding: widget.room == "general"
          ? const EdgeInsets.all(32)
          : EdgeInsets.zero,
      child: Container(
        clipBehavior: Clip.antiAlias,
        decoration: BoxDecoration(
          color: project ? color(VectorColor.bg1) : null,
          border: Border.all(color: color(VectorColor.stroke1)),
          borderRadius: BorderRadius.circular(14),
        ),
        child: Column(
          children: [
            if (project)
              Container(
                height: 50,
                color: color(VectorColor.headBg),
                padding: const EdgeInsets.symmetric(horizontal: 16),
                child: Row(
                  children: [
                    VectorIcon(
                      Icons.chat_bubble_outline,
                      size: 15,
                      color: color(VectorColor.text3),
                    ),
                    const SizedBox(width: 8),
                    Expanded(
                      child: Text(
                        widget.title,
                        overflow: TextOverflow.ellipsis,
                        style: const TextStyle(
                          fontSize: 13.5,
                          fontWeight: FontWeight.w600,
                        ),
                      ),
                    ),
                    if (queue != null && queue.enabled)
                      TextButton(
                        key: const ValueKey('chat-batch'),
                        style: vectorActionStyle(
                          appearance: context.appearance,
                        ),
                        onPressed: sending
                            ? null
                            : () => _proposals(queue, messages: messages),
                        child: const Text('Выбрать'),
                      ),
                    if (queue != null)
                      TextButton.icon(
                        key: const ValueKey('chat-proposals'),
                        style: vectorActionStyle(
                          appearance: context.appearance,
                        ),
                        icon: VectorIcon(
                          Icons.playlist_add_check,
                          size: 18,
                          color: color(
                            queue.enabled || count > 0
                                ? VectorColor.accent
                                : VectorColor.text2,
                          ),
                        ),
                        label: Text(
                          count == 0 ? 'Предложения' : 'Предложения · $count',
                        ),
                        onPressed: sending ? null : () => _proposals(queue),
                      ),
                    widget.participants!,
                  ],
                ),
              )
            else
              ListTile(
                dense: true,
                leading: const VectorIcon(Icons.chat_bubble_outline, size: 16),
                title: Text(widget.title),
              ),
            Divider(height: 1, color: color(VectorColor.stroke1)),
            Expanded(
              child: messages.isEmpty
                  ? Center(
                      child: project
                          ? Column(
                              mainAxisSize: MainAxisSize.min,
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                VectorIcon(
                                  Icons.chat_bubble_outline,
                                  size: 18,
                                  color: color(VectorColor.text4),
                                ),
                                const SizedBox(height: 24),
                                Text(
                                  'Сообщений пока нет.',
                                  style: TextStyle(
                                    color: color(VectorColor.text4),
                                    fontSize: 13.5,
                                  ),
                                ),
                              ],
                            )
                          : const Text('Начните обсуждение в общем чате.'),
                    )
                  : _messages(messages, queue),
            ),
            Divider(height: 1, color: color(VectorColor.stroke1)),
            Container(
              color: project ? color(VectorColor.bg2) : null,
              padding: project
                  ? const EdgeInsets.fromLTRB(12, 10, 12, 8)
                  : const EdgeInsets.all(8),
              child: Row(
                spacing: project ? 8 : 0,
                children: [
                  if (widget.sender != null) widget.sender!,
                  Expanded(
                    child: Focus(
                      onKeyEvent: (_, e) {
                        if (e is KeyDownEvent &&
                            e.logicalKey == LogicalKeyboardKey.enter &&
                            !HardwareKeyboard.instance.isShiftPressed) {
                          send();
                          return KeyEventResult.handled;
                        }
                        return KeyEventResult.ignored;
                      },
                      child: TextField(
                        controller: input,
                        focusNode: focus,
                        minLines: 1,
                        maxLines: 4,
                        decoration: InputDecoration(
                          filled: widget.participants != null,
                          fillColor: color(VectorColor.bg3),
                          isDense: project,
                          contentPadding: project
                              ? const EdgeInsets.symmetric(
                                  horizontal: 12,
                                  vertical: 10,
                                )
                              : null,
                          enabledBorder: project
                              ? OutlineInputBorder(
                                  borderRadius: BorderRadius.circular(14),
                                  borderSide: BorderSide(
                                    color: color(VectorColor.stroke3),
                                  ),
                                )
                              : null,
                          border: widget.participants == null
                              ? null
                              : OutlineInputBorder(
                                  borderRadius: BorderRadius.circular(14),
                                ),
                          hintText: 'Написать сообщение…',
                        ),
                      ),
                    ),
                  ),
                  IconButton(
                    tooltip: 'Отправить',
                    style: widget.participants == null
                        ? null
                        : IconButton.styleFrom(
                            shape: RoundedRectangleBorder(
                              borderRadius: BorderRadius.circular(14),
                            ),
                            backgroundColor: color(VectorColor.accent),
                            foregroundColor: Colors.black,
                          ),
                    onPressed: sending ? null : send,
                    icon: const VectorIcon(Icons.send_outlined, size: 16),
                  ),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }
}
