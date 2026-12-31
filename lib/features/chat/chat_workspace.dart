part of 'general_chat.dart';

JsonObject? _peer(JsonObject data, String room) {
  if (!room.startsWith('dm:') || room == 'dm:me' || room.length <= 3) {
    return null;
  }
  final members = (data['members'] as List).whereType<JsonObject>().where(
    (m) => m['hidden'] != true && m['archived'] != true,
  );
  if (members.where((m) => m['id'] == 'me').singleOrNull == null) return null;
  return members.where((m) => m['id'] == room.substring(3)).singleOrNull;
}

class _Face extends StatelessWidget {
  const _Face(this.id, this.name, {this.size = 28});
  final String id, name;
  final double size;
  @override
  Widget build(BuildContext context) => Tooltip(
    message: name,
    child: CircleAvatar(
      radius: size / 2,
      backgroundColor: participantColor(id),
      child: Text(
        name.isEmpty ? '?' : name.characters.first.toUpperCase(),
        style: TextStyle(
          fontSize: size * .44,
          fontWeight: FontWeight.w700,
          color: const Color(0xff171717),
        ),
      ),
    ),
  );
}

class ChatWorkspace extends StatefulWidget {
  const ChatWorkspace({
    super.key,
    required this.store,
    this.initialRoom = 'general',
    this.projectHeader,
    this.onTask,
    this.reveal,
  });
  final WorkspaceStore store;
  final String initialRoom;
  final Widget? projectHeader;
  final ChatDraft? onTask;
  final ChatReveal? reveal;
  @override
  State<ChatWorkspace> createState() => _Rooms();
}

class _Rooms extends State<ChatWorkspace> {
  late String room = widget.reveal?.quote.room ?? widget.initialRoom;
  bool drawer = false;
  final drafts = <String, TextEditingValue>{};
  @override
  void didUpdateWidget(ChatWorkspace old) {
    super.didUpdateWidget(old);
    if (widget.reveal != null && old.reveal != widget.reveal) {
      room = widget.reveal!.quote.room;
      drawer = false;
    }
  }

  @override
  Widget build(BuildContext context) {
    final data = widget.store.document.data;
    final inProject =
        widget.projectHeader != null && room == widget.initialRoom;
    final v = context.appearance, c = v.color;
    final projects = (data['projects'] as List)
        .whereType<JsonObject>()
        .where((p) => p['id'] is String && canReadRoom(data, p['id']))
        .toList();
    final members = (data['members'] as List)
        .whereType<JsonObject>()
        .where(
          (m) =>
              m['id'] is String && m['hidden'] != true && m['archived'] != true,
        )
        .toList();
    final project = projects.where((p) => p['id'] == room).singleOrNull;
    final peer = _peer(data, room);
    String name(JsonObject m) => m['name']?.toString() ?? '';
    final heading = peer == null
        ? (project?['title']?.toString() ?? context.ui('Общий чат'))
        : name(peer);
    Widget section(String text) => Padding(
      padding: const EdgeInsets.fromLTRB(10, 18, 8, 7),
      child: Text(
        context.ui(text),
        style: TextStyle(
          fontSize: 12,
          fontWeight: FontWeight.w600,
          color: c(VectorColor.text2),
        ),
      ),
    );
    Widget link(String id, String label, Widget icon) {
      final chosen = id == room;
      return Semantics(
        selected: chosen,
        button: true,
        child: Material(
          color: chosen ? c(VectorColor.bg4) : Colors.transparent,
          borderRadius: BorderRadius.circular(8),
          child: InkWell(
            key: ValueKey('chat-room-$id'),
            onTap: () => setState(() {
              room = id;
              drawer = false;
            }),
            borderRadius: BorderRadius.circular(8),
            child: Container(
              constraints: const BoxConstraints(minHeight: 40),
              padding: const EdgeInsets.symmetric(horizontal: 10),
              child: Row(
                children: [
                  icon,
                  const SizedBox(width: 10),
                  Expanded(
                    child: Tooltip(
                      message: label,
                      child: Text(
                        label,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: TextStyle(
                          fontWeight: chosen
                              ? FontWeight.w600
                              : FontWeight.w500,
                          fontSize: 14,
                        ),
                      ),
                    ),
                  ),
                  if (chosen)
                    Container(
                      width: 2,
                      height: 18,
                      color: c(VectorColor.accent),
                    ),
                ],
              ),
            ),
          ),
        ),
      );
    }

    Widget panel(bool compact) => Material(
      color: c(VectorColor.bg1),
      child: Container(
        decoration: BoxDecoration(
          border: Border(right: BorderSide(color: c(VectorColor.stroke1))),
        ),
        padding: const EdgeInsets.fromLTRB(10, 8, 10, 0),
        child: ListView(
          primary: false,
          children: [
            Row(
              children: [
                const SizedBox(width: 8),
                Expanded(
                  child: Text(
                    context.ui('Сообщения'),
                    style: const TextStyle(
                      fontWeight: FontWeight.w600,
                      fontSize: 16,
                    ),
                  ),
                ),
                IconButton(
                  tooltip: 'Скрыть диалоги',
                  onPressed: () => compact
                      ? setState(() => drawer = false)
                      : context.changeLook(
                          (look) => look.copyWith(chatHidden: true),
                        ),
                  icon: const VectorIcon(Icons.chevron_left),
                ),
              ],
            ),
            const Divider(height: 10),
            section('Каналы'),
            if (canReadRoom(data, 'general'))
              link(
                'general',
                context.ui('Общий чат'),
                const VectorIcon(Icons.chat_bubble_outline),
              ),
            if (projects.isNotEmpty) section('Проекты'),
            for (final p in projects)
              link(
                p['id'],
                p['title'].toString(),
                Icon(
                  Icons.circle,
                  size: 10,
                  color: Color(
                    int.tryParse(
                          p['color'].toString().replaceAll('#', 'ff'),
                          radix: 16,
                        ) ??
                        0xff91b7ef,
                  ),
                ),
              ),
            if (members.length > 1) section('Личные сообщения'),
            for (final m in members)
              if (_peer(data, 'dm:${m["id"]}') != null)
                link(
                  'dm:${m["id"]}',
                  name(m),
                  _Face(m['id'], name(m), size: 24),
                ),
          ],
        ),
      ),
    );
    return LayoutBuilder(
      builder: (_, box) {
        final small = box.maxWidth < 750;
        final side = !small && !v.chatHidden;
        Widget revealRooms() => IconButton(
          key: const ValueKey('show-rooms'),
          tooltip: 'Показать диалоги',
          onPressed: () => small
              ? setState(() => drawer = true)
              : context.changeLook((look) => look.copyWith(chatHidden: false)),
          icon: const VectorIcon(Icons.vertical_split),
        );
        return CallbackShortcuts(
          bindings: {
            if (small && drawer)
              const SingleActivator(LogicalKeyboardKey.escape): () =>
                  setState(() => drawer = false),
          },
          child: Stack(
            fit: StackFit.expand,
            children: [
              ExcludeFocus(
                excluding: small && drawer,
                child: Row(
                  children: [
                    if (side)
                      WorkspacePane(
                        maximum: box.maxWidth - 450,
                        child: panel(false),
                      ),
                    Expanded(
                      key: const ValueKey('room-content'),
                      child: Column(
                        children: [
                          if (inProject)
                            widget.projectHeader!
                          else
                            Container(
                              padding: const EdgeInsets.fromLTRB(
                                18,
                                16,
                                24,
                                16,
                              ),
                              child: Row(
                                children: [
                                  if (!side) revealRooms(),
                                  if (widget.projectHeader != null)
                                    IconButton(
                                      tooltip: 'Вернуться в чат проекта',
                                      onPressed: () => setState(
                                        () => room = widget.initialRoom,
                                      ),
                                      icon: const VectorIcon(
                                        Icons.arrow_back,
                                        size: 17,
                                      ),
                                    ),
                                  Expanded(
                                    child: Column(
                                      crossAxisAlignment:
                                          CrossAxisAlignment.start,
                                      children: [
                                        Text(
                                          heading,
                                          maxLines: 1,
                                          overflow: TextOverflow.ellipsis,
                                          style: const TextStyle(
                                            fontSize: 24,
                                            fontWeight: FontWeight.w600,
                                          ),
                                        ),
                                        Text(
                                          peer != null
                                              ? (v.english
                                                    ? 'Local conversation'
                                                    : 'Личный диалог на этом устройстве')
                                              : data['workspace']?.toString() ??
                                                    context.ui(
                                                      'Рабочее пространство',
                                                    ),
                                          maxLines: 1,
                                          overflow: TextOverflow.ellipsis,
                                          style: TextStyle(
                                            color: c(VectorColor.text2),
                                            fontSize: 13,
                                          ),
                                        ),
                                      ],
                                    ),
                                  ),
                                  if (!small)
                                    for (final m
                                        in members
                                            .where(
                                              (m) => project != null
                                                  ? (project['members'] as List)
                                                        .contains(m['id'])
                                                  : peer == null ||
                                                        m == peer ||
                                                        m['id'] == 'me',
                                            )
                                            .take(5))
                                      Padding(
                                        padding: const EdgeInsets.only(left: 2),
                                        child: _Face(
                                          m['id'],
                                          name(m),
                                          size: 25,
                                        ),
                                      ),
                                ],
                              ),
                            ),
                          if (!inProject)
                            Divider(height: 1, color: c(VectorColor.stroke1)),
                          Expanded(
                            child: GeneralChat(
                              key: ValueKey(room),
                              store: widget.store,
                              embedded: !inProject,
                              inProject: inProject,
                              roomButton: inProject && !side
                                  ? revealRooms()
                                  : null,
                              room: room,
                              title: heading,
                              drafts: drafts,
                              direct: peer != null,
                              onTask: peer == null ? widget.onTask : null,
                              reveal: widget.reveal?.quote.room == room
                                  ? widget.reveal
                                  : null,
                            ),
                          ),
                        ],
                      ),
                    ),
                  ],
                ),
              ),
              if (small && drawer) ...[
                GestureDetector(
                  onTap: () => setState(() => drawer = false),
                  child: const ColoredBox(color: Colors.black38),
                ),
                Positioned(
                  top: 0,
                  bottom: 0,
                  left: 0,
                  width: box.maxWidth.clamp(0, 272).toDouble(),
                  child: FocusScope(autofocus: true, child: panel(true)),
                ),
              ],
            ],
          ),
        );
      },
    );
  }
}
