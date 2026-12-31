import 'package:material_ui/material_ui.dart';
import 'package:vector/shared/workspace_ui.dart';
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
import '../../shared/workspace_layout.dart';
import '../../domain/task_center.dart';
import '../tasks/inline_task_fields.dart' show participantColor;
part 'batch_dialog.dart';
part 'chat_workspace.dart';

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
    this.inProject = false,
    this.sender,
    this.roomButton,
    this.onTask,
    this.reveal,
    this.embedded = false,
    this.direct = false,
    this.drafts,
    this.room = 'general',
    this.title = 'Общий чат',
  });
  final Widget? sender, roomButton;
  final bool inProject;
  final ChatDraft? onTask;
  final ChatReveal? reveal;
  final String room, title;
  final bool embedded, direct;
  final Map<String, TextEditingValue>? drafts;
  final WorkspaceStore store;
  @override
  State<GeneralChat> createState() => _GeneralChatState();
}

class _GeneralChatState extends State<GeneralChat> {
  final input = TextEditingController(), focus = FocusNode();
  bool sending = false;
  late final source = widget.store.document;
  bool get allowed =>
      identical(source, widget.store.document) &&
      (widget.direct
          ? _peer(source.data, widget.room) != null
          : canReadRoom(source.data, widget.room));
  bool get writable {
    if (!allowed || !TaskActionTarget.canWriteWorkspace(source.data)) {
      return false;
    }
    if (widget.direct || widget.room == 'general') return true;
    final p = (source.data['projects'] as List)
        .whereType<JsonObject>()
        .where((p) => p['id'] == widget.room)
        .singleOrNull;
    return p != null && p['readOnly'] != true && p['readonly'] != true;
  }

  @override
  void initState() {
    super.initState();
    input.value = widget.drafts?[widget.room] ?? TextEditingValue.empty;
    input.addListener(() {
      widget.drafts?[widget.room] = input.value;
    });
  }

  @override
  void dispose() {
    input.dispose();
    focus.dispose();
    super.dispose();
  }

  Future<void> send() async {
    if (input.text.trim().isEmpty || sending || !writable) return;
    final text = input.text;
    final msg = {
      'id': newEntityId('m'),
      'author': 'me',
      'room': widget.room,
      if (widget.direct) 'recipient': widget.room.substring(3),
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
          const SnackBar(content: Text('Не удалось сохранить сообщение')),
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
      final day =
          i == messages.length - 1 ||
          !DateUtils.isSameDay(
            date,
            DateTime.fromMillisecondsSinceEpoch(messages[i + 1]['at']),
          );
      final author =
          people[m['author']]?.toString() ??
          m['author'].toString().replaceFirst('lan:', '');
      return Column(
        children: [
          if (day)
            Center(
              child: Container(
                margin: const EdgeInsets.only(top: 12, bottom: 9),
                padding: const EdgeInsets.symmetric(
                  horizontal: 10,
                  vertical: 4,
                ),
                decoration: BoxDecoration(
                  color: color(VectorColor.bg2),
                  border: Border.all(color: color(VectorColor.stroke2)),
                  borderRadius: BorderRadius.circular(9),
                ),
                child: Text(
                  '${MaterialLocalizations.of(context).formatMediumDate(date)} ${date.year}',
                  style: TextStyle(
                    fontSize: 12,
                    color: color(VectorColor.text2),
                  ),
                ),
              ),
            ),
          Row(
            mainAxisAlignment: mine
                ? MainAxisAlignment.end
                : MainAxisAlignment.start,
            crossAxisAlignment: CrossAxisAlignment.end,
            children: [
              if (!mine) ...[
                _Face(m['author'].toString(), author, size: 32),
                const SizedBox(width: 9),
              ],
              Flexible(
                child: ConstrainedBox(
                  constraints: const BoxConstraints(maxWidth: 620),
                  child: Container(
                    margin: const EdgeInsets.symmetric(vertical: 3),
                    padding: const EdgeInsets.fromLTRB(14, 8, 14, 11),
                    decoration: BoxDecoration(
                      color: mine
                          ? Color.alphaBlend(
                              color(VectorColor.accentSoft),
                              color(VectorColor.bg1),
                            )
                          : color(VectorColor.bg3),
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
                                    m['author'].toString().replaceFirst(
                                      'lan:',
                                      '',
                                    ),
                                maxLines: 1,
                                overflow: TextOverflow.ellipsis,
                                style: TextStyle(
                                  fontSize: 12,
                                  fontWeight: FontWeight.w600,
                                  color: context.appearance.light
                                      ? color(VectorColor.text1)
                                      : participantColor(
                                          m['author'].toString(),
                                        ),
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
                                    padding: const EdgeInsets.symmetric(
                                      horizontal: 4,
                                    ),
                                    minimumSize: const Size(28, 26),
                                    tapTargetSize:
                                        MaterialTapTargetSize.shrinkWrap,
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
                                        selected
                                            ? Icons.arrow_back
                                            : Icons.add_task,
                                        size: 14,
                                        color: color(VectorColor.accent),
                                      ),
                                      Text(
                                        selected
                                            ? reveal!.backLabel
                                            : 'В задачу',
                                      ),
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
                                    tapTargetSize:
                                        MaterialTapTargetSize.shrinkWrap,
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
                                    tapTargetSize:
                                        MaterialTapTargetSize.shrinkWrap,
                                    padding: const EdgeInsets.symmetric(
                                      horizontal: 4,
                                    ),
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
                                  onPressed: () =>
                                      _proposals(queue!, selected: m),
                                )
                              else
                                IconButton(
                                  key: ValueKey('chat-check-${m['id']}'),
                                  tooltip:
                                      'Проверить по правилу ${queue!.marker}',
                                  style: IconButton.styleFrom(
                                    minimumSize: const Size(28, 26),
                                    padding: EdgeInsets.zero,
                                    tapTargetSize:
                                        MaterialTapTargetSize.shrinkWrap,
                                  ),
                                  icon: VectorIcon(
                                    Icons.playlist_add_check,
                                    size: 18,
                                    color: color(VectorColor.text2),
                                  ),
                                  onPressed: () =>
                                      _proposals(queue, selected: m),
                                ),
                          ],
                        ),
                        SelectableText.rich(
                          marker == null || marker.text == body
                              ? TextSpan(text: body)
                              : TextSpan(
                                  children: [
                                    TextSpan(
                                      text: body.substring(0, marker.start),
                                    ),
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
                ),
              ),
            ],
          ),
        ],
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
        shrinkWrap: messages.length < 12,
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
    final project = widget.inProject;
    if ((project && widget.room == 'general') || !allowed) {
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
                  (!widget.direct ||
                      m['author'] == 'me' &&
                          m['recipient'] == widget.room.substring(3) ||
                      m['author'] == widget.room.substring(3) &&
                          m['recipient'] == 'me') &&
                  m['text'] is String &&
                  m['at'] is int &&
                  (m['at'] as int).abs() <= 8640000000000000,
            )
            .toList()
          ..sort((a, b) => (b['at'] as int).compareTo(a['at']));
    return Material(
      color: color(VectorColor.bg0),
      child: Column(
        children: [
          if (project && queue == null && widget.roomButton != null)
            Align(alignment: Alignment.centerLeft, child: widget.roomButton),
          if (project && queue != null)
            Container(
              height: 40,
              padding: const EdgeInsets.symmetric(horizontal: 16),
              child: Row(
                children: [
                  ?widget.roomButton,
                  const Spacer(),
                  if (queue.enabled)
                    TextButton(
                      key: const ValueKey('chat-batch'),
                      style: vectorActionStyle(appearance: context.appearance),
                      onPressed: sending
                          ? null
                          : () => _proposals(queue, messages: messages),
                      child: const Text('Выбрать'),
                    ),
                  TextButton.icon(
                    key: const ValueKey('chat-proposals'),
                    style: vectorActionStyle(appearance: context.appearance),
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
                ],
              ),
            )
          else if (!widget.embedded && !project)
            Container(
              alignment: Alignment.centerLeft,
              color: color(VectorColor.headBg),
              padding: const EdgeInsets.symmetric(horizontal: 18, vertical: 12),
              child: WorkspaceTitle(
                widget.title,
                Icons.chat_bubble_outline,
                small: true,
              ),
            ),
          if (!widget.embedded)
            Divider(height: 1, color: color(VectorColor.stroke1)),
          Expanded(
            child: messages.isEmpty
                ? WorkspaceEmpty(
                    Icons.chat_bubble_outline,
                    widget.direct
                        ? 'Напишите первое сообщение'
                        : widget.room != 'general'
                        ? 'Сообщений пока нет.'
                        : 'Начните обсуждение в общем чате.',
                    hint: writable
                        ? 'Enter — отправить · Shift+Enter — новая строка'
                        : 'Только чтение',
                  )
                : ReadingArea(
                    standard: 960,
                    child: Align(
                      alignment: Alignment.topCenter,
                      child: _messages(messages, queue),
                    ),
                  ),
          ),
          Center(
            child: ConstrainedBox(
              constraints: BoxConstraints(
                maxWidth: context.appearance.listWidth(960),
              ),
              child: Padding(
                padding: const EdgeInsets.fromLTRB(12, 10, 12, 16),
                child: Row(
                  spacing: 8,
                  children: [
                    widget.sender ??
                        _Face(
                          'me',
                          (widget.store.document.data['members'] as List)
                                  .whereType<Map>()
                                  .where((m) => m['id'] == 'me')
                                  .firstOrNull?['name']
                                  ?.toString() ??
                              'Я',
                        ),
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
                          enabled: writable,
                          focusNode: focus,
                          minLines: 1,
                          maxLines: MediaQuery.sizeOf(context).height < 510
                              ? 2
                              : 4,
                          decoration: InputDecoration(
                            filled: true,
                            fillColor: color(VectorColor.bg3),
                            isDense: true,
                            contentPadding: const EdgeInsets.symmetric(
                              horizontal: 12,
                              vertical: 11,
                            ),
                            enabledBorder: OutlineInputBorder(
                              borderRadius: BorderRadius.circular(10),
                              borderSide: BorderSide(
                                color: color(VectorColor.stroke3),
                              ),
                            ),
                            focusedBorder: OutlineInputBorder(
                              borderRadius: BorderRadius.circular(10),
                              borderSide: BorderSide(
                                color: color(VectorColor.accent),
                              ),
                            ),
                            hintText: 'Написать сообщение…',
                          ),
                        ),
                      ),
                    ),
                    ValueListenableBuilder<TextEditingValue>(
                      valueListenable: input,
                      builder: (_, value, _) => IconButton(
                        tooltip: 'Отправить',
                        style: IconButton.styleFrom(
                          shape: RoundedRectangleBorder(
                            borderRadius: BorderRadius.circular(10),
                          ),
                          backgroundColor: color(VectorColor.accent),
                          foregroundColor: color(VectorColor.onAccent),
                          disabledBackgroundColor: color(VectorColor.bg3),
                          disabledForegroundColor: color(VectorColor.text3),
                        ),
                        onPressed:
                            sending || !writable || value.text.trim().isEmpty
                            ? null
                            : send,
                        icon: const VectorIcon(Icons.send_outlined, size: 16),
                      ),
                    ),
                  ],
                ),
              ),
            ),
          ),
        ],
      ),
    );
  }
}
