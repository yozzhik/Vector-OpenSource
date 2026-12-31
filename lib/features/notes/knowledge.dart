import 'dart:async';

import 'writing_tools.dart';

import 'package:vector/shared/vector_motion.dart';
import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';

import '../../data/vector_document.dart';
import '../../data/workspace_store.dart';
import '../../domain/personal_knowledge.dart';
import '../../shared/context_actions.dart';
import '../../shared/vector_dialog.dart';
import '../../shared/vector_icon.dart';
import '../../shared/vector_palette.dart';
import '../../shared/workspace_layout.dart';
import '../projects/projects.dart';
import 'note_preview.dart';

/// Belongs to one live workspace tab. Never persist search text, draft text
/// or selections in the global preferences.
class KnowledgeSession {
  final tabs = <String>[];
  final offsets = <String, TextSelection>{};
  final folded = <String>{};
  String? active;
  bool visited = false;
}

class KnowledgePage extends StatefulWidget {
  const KnowledgePage({
    super.key,
    required this.store,
    required this.registerFlush,
    required this.session,
  });
  final WorkspaceStore store;
  final KnowledgeSession session;
  final void Function(Object, Future<void> Function()?) registerFlush;
  @override
  State<KnowledgePage> createState() => _KnowledgeState();
}

class _KnowledgeState extends State<KnowledgePage> {
  late final library = PersonalKnowledge(widget.store.document);
  final _activeTabKey = GlobalKey();
  final readerFocus = FocusNode(debugLabel: "Personal note preview");
  String _breadcrumb(JsonObject note) {
    final path = [name(note)];
    final seen = <String>{};
    var id = note['folder'];
    while (id is String && seen.add(id)) {
      final f = library.resolve(id);
      if (f == null || f['kind'] != 'folder') break;
      path.insert(0, name(f));
      id = f['folder'];
    }
    return path.join(' / ');
  }

  List<String> get _tabs => widget.session.tabs;
  Set<String> get folded => widget.session.folded;
  final title = TextEditingController(),
      body = TextEditingController(),
      search = TextEditingController();
  final nameFocus = FocusNode(),
      writing = FocusNode(),
      searchFocus = FocusNode();
  Map<String, TextSelection> get offsets => widget.session.offsets;
  JsonObject? active;
  String? folder;
  Timer? timer;
  int version = 0, written = 0;
  bool drawer = false,
      reading = false,
      saving = false,
      failed = false,
      conflict = false;
  String original = '', originalTitle = '';
  bool get current =>
      identical(widget.store.document, library.source) && library.readable;
  bool get canWrite => current && library.writable;
  bool get dirty => version != written;
  @override
  void initState() {
    super.initState();
    widget.registerFlush(this, flush);
    final session = widget.session;
    _tabs.removeWhere((id) => library.resolve(id)?['kind'] != 'note');
    final first = session.visited
        ? library.resolve(
            _tabs.contains(session.active) ? session.active : _tabs.lastOrNull,
          )
        : library.rows.where((n) => n['kind'] == 'note').firstOrNull;
    session.visited = true;
    if (first != null) select(first, initial: true);
  }

  @override
  void dispose() {
    timer?.cancel();
    if (active != null && current && _tabs.contains(active!['id'])) {
      offsets[active!['id']] = body.selection;
    }
    widget.registerFlush(this, null);
    if (dirty && canWrite) unawaited(save());
    for (final c in [title, body, search]) {
      c.dispose();
    }
    nameFocus.dispose();
    writing.dispose();
    readerFocus.dispose();
    searchFocus.dispose();
    super.dispose();
  }

  void refresh() {
    if (mounted) setState(() {});
  }

  Future<void> flush() async {
    timer?.cancel();
    if (dirty && !await save()) {
      throw StateError('Не удалось сохранить заметку');
    }
  }

  Future<bool> save() async {
    timer?.cancel();
    if (!dirty) return true;
    if (!canWrite) return false;
    final n = version;
    saving = true;
    failed = false;
    try {
      await widget.store.save();
      if (!current) return false;
      if (written < n) written = n;
      return true;
    } catch (_) {
      failed = written < n;
      return false;
    } finally {
      if (n == version) saving = false;
      refresh();
    }
  }

  String? lastLabel;
  void schedule({bool force = true}) {
    final update =
        !dirty ||
        failed ||
        active?['title'] != lastLabel ||
        search.text.isNotEmpty;
    lastLabel = active?['title'];
    version++;
    failed = false;
    timer?.cancel();
    timer = Timer(const Duration(milliseconds: 450), save);
    if (force || update) refresh();
  }

  void toggleReading() {
    if (active == null) return;
    setState(() => reading = !reading);
    if (reading) {
      readerFocus.requestFocus();
    } else {
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted && current && !reading && active != null) {
          writing.requestFocus();
        }
      });
    }
  }

  void format(DocumentMark mark) {
    final row = active;
    if (reading ||
        row == null ||
        !canWrite ||
        !library.editable(row) ||
        conflict) {
      return;
    }
    if (row['body'] != original || row['title'] != originalTitle) {
      setState(() => conflict = true);
      return;
    }
    final next = formatDocument(body.value, mark);
    if (next == body.value) return;
    body.value = next;
    change(next.text);
    writing.requestFocus();
  }

  void change(String _) {
    final row = active;
    if (row == null ||
        !canWrite ||
        !library.editable(row) ||
        row['body'] != original ||
        row['title'] != originalTitle) {
      conflict = true;
      refresh();
      return;
    }
    originalTitle = title.text;
    original = body.text;
    row
      ..['title'] = originalTitle
      ..['body'] = original
      ..['updated'] = DateTime.now().millisecondsSinceEpoch;
    schedule(force: false);
  }

  String name(JsonObject? row) {
    final raw = row?['title']?.toString() ?? '';
    return raw.trim().isEmpty
        ? (context.appearance.english ? 'Untitled' : 'Без названия')
        : raw;
  }

  void select(JsonObject? n, {bool initial = false}) {
    if (!current ||
        n != null &&
            (!identical(library.resolve(n['id']), n) || n['kind'] != 'note')) {
      return;
    }
    if (active != null && _tabs.contains(active!['id'])) {
      offsets[active!['id']] = body.selection;
    }
    widget.session.active = n?['id'];
    active = n;
    conflict = false;
    folder = n?['folder'];
    if (n != null && !_tabs.contains(n['id'])) _tabs.add(n['id']);
    title.text = originalTitle = n?['title'] ?? '';
    body.text = original = n?['body'] ?? '';
    final sel = offsets[n?['id']];
    if (sel != null && sel.isValid && sel.end <= body.text.length) {
      body.selection = sel;
    }
    drawer = false;
    reading = false;
    if (!initial) refresh();
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted || !current || active != n || n == null) return;
      final tab = _activeTabKey.currentContext;
      if (tab != null) {
        Scrollable.of(
          tab,
          axis: Axis.horizontal,
        ).position.ensureVisible(tab.findRenderObject()!, alignment: .5);
      }
    });
  }

  Future<String?> ask(String label, [String value = '']) async {
    var result = value;
    return showVectorDialog<String>(
      context: context,
      builder: (ctx) => VectorDialog(
        title: Text(label),
        content: TextFormField(
          initialValue: value,
          autofocus: true,
          onChanged: (s) => result = s,
          onFieldSubmitted: (s) => Navigator.pop(ctx, s.trim()),
        ),
        confirmLabel: context.ui('Сохранить'),
        onConfirm: () => Navigator.pop(ctx, result.trim()),
      ),
    );
  }

  Future<void> create(
    bool directory, {
    String? parent,
    bool root = false,
  }) async {
    if (!canWrite) return;
    final f = root ? null : parent ?? folder;
    final label = directory ? await ask(context.ui('Новая папка')) : '';
    if (!mounted || !canWrite || label == null || directory && label.isEmpty) {
      return;
    }
    if (f != null &&
        (library.resolve(f)?['kind'] != 'folder' ||
            !library.editable(library.resolve(f)!))) {
      return;
    }
    final n = <String, dynamic>{
      'id': newEntityId(directory ? 'pf' : 'pn'),
      'owner': 'me',
      'kind': directory ? 'folder' : 'note',
      'title': label,
      'folder': f,
      'updated': DateTime.now().millisecondsSinceEpoch,
      if (!directory) 'body': '',
    };
    library.add(n);
    search.clear();
    folded.remove(f);
    if (directory) {
      folder = n['id'];
    } else {
      select(n);
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted && identical(n, active)) nameFocus.requestFocus();
      });
    }
    schedule();
    await save();
  }

  Future<void> menu(JsonObject n, Offset at) async {
    if (!canWrite || !library.editable(n)) return;
    final dir = n['kind'] == 'folder';
    final choice = await actionMenu(context, at, {
      if (dir) 'note': context.ui('Новая заметка'),
      if (dir) 'folder': context.ui('Новая папка'),
      'rename': context.ui('Переименовать'),
      if (!dir)
        'move': context.appearance.english ? 'Move to…' : 'Переместить…',
    });
    if (!mounted || !canWrite || !library.editable(n) || choice == null) return;
    if (choice == 'rename') {
      final before = n['title'];
      final label = await ask(context.ui('Переименовать'), before);
      if (!mounted ||
          !canWrite ||
          !library.editable(n) ||
          before != n['title'] ||
          label == null ||
          label.isEmpty) {
        return;
      }
      n['title'] = label;
      if (active == n) title.text = originalTitle = label;
      schedule();
    } else if (choice == 'move') {
      final target = await actionMenu(context, at, {
        'root': context.ui('Заметки'),
        for (final f in library.rows)
          if (f['kind'] == 'folder' && library.editable(f)) f['id']: name(f),
      });
      if (!mounted ||
          !canWrite ||
          !library.editable(n) ||
          target == null ||
          target != 'root' && library.resolve(target)?['kind'] != 'folder') {
        return;
      }
      n['folder'] = target == 'root' ? null : target;
      if (n == active) folder = n['folder'];
      folded.remove(target);
      schedule();
    } else {
      await create(choice == 'folder', parent: n['id']);
    }
  }

  Widget icon(IconData glyph, String label, VoidCallback? action) => IconButton(
    tooltip: context.ui(label),
    padding: EdgeInsets.zero,
    constraints: const BoxConstraints.tightFor(width: 30, height: 32),
    onPressed: action,
    icon: VectorIcon(glyph, size: 16),
  );
  Widget tree(bool small) {
    final c = context.appearance.color;
    final q = search.text.trim().toLowerCase();
    final branch = <String?, List<JsonObject>>{};
    for (final n in library.rows) {
      (branch[n['folder']] ??= []).add(n);
    }
    final nodes = <(JsonObject, int)>[];
    final seen = <String>{};
    void visit(String? parent, int depth) {
      for (final row in branch[parent] ?? const <JsonObject>[]) {
        if (!seen.add(row['id'])) continue;
        if (q.isEmpty ||
            '${row["title"]} ${row["body"] ?? ""}'.toLowerCase().contains(q)) {
          nodes.add((row, q.isEmpty ? depth : 0));
        }
        if (row['kind'] == 'folder' &&
            (!folded.contains(row['id']) || q.isNotEmpty)) {
          visit(row['id'], depth + 1);
        }
      }
    }

    visit(null, 0);
    return Material(
      color: c(VectorColor.bg1),
      child: Container(
        padding: const EdgeInsets.fromLTRB(9, 8, 9, 0),
        decoration: BoxDecoration(
          border: Border(right: BorderSide(color: c(VectorColor.stroke1))),
        ),
        child: Column(
          children: [
            Row(
              children: [
                const SizedBox(width: 5),
                Expanded(
                  child: Text(
                    context.ui('Заметки'),
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: const TextStyle(
                      fontSize: 16,
                      fontWeight: FontWeight.w600,
                    ),
                  ),
                ),
                icon(
                  Icons.note_add_outlined,
                  'Новая заметка',
                  canWrite ? () => create(false) : null,
                ),
                icon(
                  Icons.create_new_folder_outlined,
                  'Новая папка',
                  canWrite ? () => create(true) : null,
                ),
                icon(
                  Icons.chevron_left,
                  'Скрыть дерево',
                  () => small
                      ? setState(() => drawer = false)
                      : context.changeLook(
                          (look) => look.copyWith(notesHidden: true),
                        ),
                ),
              ],
            ),
            const SizedBox(height: 8),
            TextField(
              controller: search,
              focusNode: searchFocus,
              onSubmitted: (_) {
                final first = nodes
                    .where((e) => e.$1['kind'] == 'note')
                    .firstOrNull;
                if (q.isNotEmpty && first != null) select(first.$1);
              },
              onChanged: (_) => refresh(),
              decoration: InputDecoration(
                isDense: true,
                hintText: context.ui('Поиск'),
                suffixIconConstraints: const BoxConstraints.tightFor(
                  width: 30,
                  height: 30,
                ),
                suffixIcon: search.text.isEmpty
                    ? null
                    : icon(Icons.close, 'Очистить поиск', () {
                        setState(search.clear);
                        searchFocus.requestFocus();
                      }),
                filled: true,
                fillColor: c(VectorColor.bg0),
                enabledBorder: OutlineInputBorder(
                  borderRadius: BorderRadius.circular(7),
                  borderSide: BorderSide(color: c(VectorColor.stroke2)),
                ),
                focusedBorder: OutlineInputBorder(
                  borderRadius: BorderRadius.circular(7),
                  borderSide: BorderSide(color: c(VectorColor.accent)),
                ),
                contentPadding: const EdgeInsets.symmetric(
                  vertical: 9,
                  horizontal: 8,
                ),
                prefixIcon: const VectorIcon(Icons.search, size: 15),
                prefixIconConstraints: const BoxConstraints.tightFor(
                  width: 32,
                  height: 32,
                ),
              ),
            ),
            TextButton(
              onPressed: () => setState(() {
                folder = null;
                search.clear();
              }),
              child: Align(
                alignment: Alignment.centerLeft,
                child: Text(
                  context.appearance.english ? 'All notes' : 'Все заметки',
                ),
              ),
            ),
            Expanded(
              child: nodes.isEmpty && q.isNotEmpty
                  ? Center(
                      child: Text(
                        context.appearance.english
                            ? 'No matching notes'
                            : 'Нет совпадений',
                        style: TextStyle(color: c(VectorColor.text2)),
                      ),
                    )
                  : ListView.builder(
                      primary: false,
                      itemCount: nodes.length,
                      itemBuilder: (_, i) {
                        final (n, depth) = nodes[i];
                        final parent = q.isEmpty
                            ? null
                            : library.resolve(n['folder']);
                        final dir = n['kind'] == 'folder',
                            selected = dir
                                ? active == null && n['id'] == folder
                                : identical(n, active);
                        return ActionReveal(
                          child: GestureDetector(
                            onSecondaryTapUp: (e) => menu(n, e.globalPosition),
                            child: Material(
                              color: selected
                                  ? c(VectorColor.accentSoft)
                                  : Colors.transparent,
                              borderRadius: BorderRadius.circular(7),
                              clipBehavior: Clip.antiAlias,
                              child: InkWell(
                                borderRadius: BorderRadius.circular(7),
                                onTap: () {
                                  if (dir) {
                                    setState(() {
                                      folder = n['id'];
                                      if (q.isNotEmpty) {
                                        search.clear();
                                        folded.remove(folder);
                                      } else if (!folded.remove(folder)) {
                                        folded.add(folder!);
                                      }
                                    });
                                  } else {
                                    select(n);
                                  }
                                },
                                child: Padding(
                                  padding: EdgeInsets.only(
                                    left: 8 + depth.clamp(0, 5) * 11.0,
                                  ),
                                  child: Row(
                                    children: [
                                      if (dir)
                                        AnimatedRotation(
                                          turns: folded.contains(n['id'])
                                              ? 0
                                              : .25,
                                          duration: VectorMotion.time(
                                            context,
                                            130,
                                          ),
                                          curve: Curves.easeOutCubic,
                                          child: const VectorIcon(
                                            Icons.chevron_right,
                                            size: 14,
                                          ),
                                        ),
                                      VectorIcon(
                                        dir
                                            ? Icons.folder_outlined
                                            : Icons.description_outlined,
                                        size: 16,
                                        color: c(
                                          selected
                                              ? VectorColor.accent
                                              : VectorColor.text2,
                                        ),
                                      ),
                                      const SizedBox(width: 7),
                                      Expanded(
                                        child: Tooltip(
                                          message: _breadcrumb(n),
                                          child: Padding(
                                            padding: EdgeInsets.symmetric(
                                              vertical: q.isEmpty ? 5 : 7,
                                            ),
                                            child: Column(
                                              crossAxisAlignment:
                                                  CrossAxisAlignment.start,
                                              mainAxisSize: MainAxisSize.min,
                                              children: [
                                                Text(
                                                  name(n),
                                                  maxLines: 1,
                                                  overflow:
                                                      TextOverflow.ellipsis,
                                                  style: TextStyle(
                                                    fontSize: 13,
                                                    fontWeight: selected
                                                        ? FontWeight.w600
                                                        : FontWeight.w400,
                                                  ),
                                                ),
                                                if (q.isNotEmpty)
                                                  Text(
                                                    parent == null
                                                        ? context.ui('Заметки')
                                                        : _breadcrumb(parent),
                                                    maxLines: 1,
                                                    overflow:
                                                        TextOverflow.ellipsis,
                                                    style: TextStyle(
                                                      fontSize: 11.5,
                                                      color: c(
                                                        VectorColor.text2,
                                                      ),
                                                    ),
                                                  ),
                                              ],
                                            ),
                                          ),
                                        ),
                                      ),
                                      Builder(
                                        builder: (ctx) => RevealedAction(
                                          child: icon(
                                            Icons.more_horiz,
                                            'Действия',
                                            canWrite
                                                ? () => menu(
                                                    n,
                                                    (ctx.findRenderObject()!
                                                            as RenderBox)
                                                        .localToGlobal(
                                                          Offset.zero,
                                                        ),
                                                  )
                                                : null,
                                          ),
                                        ),
                                      ),
                                    ],
                                  ),
                                ),
                              ),
                            ),
                          ),
                        );
                      },
                    ),
            ),
            if (canWrite)
              TextButton.icon(
                onPressed: () => create(false, root: true),
                icon: const VectorIcon(Icons.add),
                label: Text(
                  context.appearance.english ? 'New at root' : 'В корне',
                ),
              ),
          ],
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final v = context.appearance, c = v.color;
    final n = active;
    if (!current || n != null && !identical(n, library.resolve(n['id']))) {
      return const Center(child: Text('Запись недоступна'));
    }
    final enabled = n != null && canWrite && library.editable(n) && !conflict;
    return LayoutBuilder(
      builder: (_, box) {
        final boxIsNarrow = box.maxWidth < 785;
        return CallbackShortcuts(
          bindings: {
            if (n != null)
              const SingleActivator(LogicalKeyboardKey.keyE, control: true):
                  toggleReading,
            const SingleActivator(LogicalKeyboardKey.keyF, control: true): () {
              if (boxIsNarrow) {
                setState(() => drawer = true);
              } else if (v.notesHidden) {
                context.changeLook((look) => look.copyWith(notesHidden: false));
              }
              WidgetsBinding.instance.addPostFrameCallback((_) {
                if (mounted && current) searchFocus.requestFocus();
              });
            },
            if (search.text.isNotEmpty || drawer)
              const SingleActivator(LogicalKeyboardKey.escape): () {
                if (search.text.isNotEmpty) {
                  setState(search.clear);
                } else if (drawer) {
                  setState(() => drawer = false);
                }
              },
            const SingleActivator(LogicalKeyboardKey.keyS, control: true): save,
            if (canWrite)
              const SingleActivator(
                LogicalKeyboardKey.keyN,
                control: true,
              ): () =>
                  create(false),
          },
          child: Focus(
            focusNode: readerFocus,
            autofocus: true,
            child: Builder(
              builder: (_) {
                final small = boxIsNarrow, show = !small && !v.notesHidden;
                final editor = Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    Container(
                      decoration: BoxDecoration(
                        border: Border(
                          bottom: BorderSide(color: c(VectorColor.stroke1)),
                        ),
                      ),
                      height: 44,
                      child: Row(
                        children: [
                          if (!show)
                            icon(
                              Icons.vertical_split,
                              'Показать дерево',
                              () => small
                                  ? setState(() => drawer = true)
                                  : context.changeLook(
                                      (v) => v.copyWith(notesHidden: false),
                                    ),
                            ),
                          Expanded(
                            child: SingleChildScrollView(
                              scrollDirection: Axis.horizontal,
                              primary: false,
                              child: Row(
                                children: [
                                  for (final id in _tabs)
                                    if (library.resolve(id) case final note?)
                                      Tooltip(
                                        key: note == n
                                            ? _activeTabKey
                                            : ValueKey('personal-tab-$id'),
                                        message: _breadcrumb(note),
                                        child: Center(
                                          child: Container(
                                            margin: const EdgeInsets.only(
                                              left: 5,
                                            ),
                                            decoration: BoxDecoration(
                                              color: note == n
                                                  ? c(VectorColor.accentSoft)
                                                  : null,
                                              borderRadius:
                                                  BorderRadius.circular(6),
                                            ),
                                            child: Row(
                                              children: [
                                                TextButton(
                                                  onPressed: () => select(note),
                                                  child: ConstrainedBox(
                                                    constraints:
                                                        const BoxConstraints(
                                                          maxWidth: 145,
                                                        ),
                                                    child: Text(
                                                      name(note),
                                                      overflow:
                                                          TextOverflow.ellipsis,
                                                      style: TextStyle(
                                                        color: c(
                                                          note == n
                                                              ? VectorColor
                                                                    .accent
                                                              : VectorColor
                                                                    .text2,
                                                        ),
                                                      ),
                                                    ),
                                                  ),
                                                ),
                                                icon(
                                                  Icons.close,
                                                  'Закрыть',
                                                  () {
                                                    _tabs.remove(id);
                                                    offsets.remove(id);
                                                    if (note == n) {
                                                      select(
                                                        library.resolve(
                                                          _tabs.lastOrNull,
                                                        ),
                                                      );
                                                    } else {
                                                      refresh();
                                                    }
                                                  },
                                                ),
                                              ],
                                            ),
                                          ),
                                        ),
                                      ),
                                ],
                              ),
                            ),
                          ),
                          icon(
                            Icons.add,
                            'Новая заметка',
                            canWrite ? () => create(false) : null,
                          ),
                        ],
                      ),
                    ),
                    if (n == null)
                      Expanded(
                        child: Center(
                          child: FilledButton.icon(
                            onPressed: canWrite
                                ? () => create(false, root: true)
                                : null,
                            icon: const VectorIcon(Icons.add),
                            label: Text(context.ui('Новая заметка')),
                          ),
                        ),
                      )
                    else
                      Expanded(
                        child: Center(
                          child: ConstrainedBox(
                            constraints: BoxConstraints(
                              maxWidth: v.editorWidth,
                            ),
                            child: Padding(
                              padding: const EdgeInsets.symmetric(
                                horizontal: 20,
                                vertical: 10,
                              ),
                              child: Column(
                                children: [
                                  Row(
                                    children: [
                                      Expanded(
                                        child: Text(
                                          library.resolve(n['folder']) == null
                                              ? context.ui('Заметки')
                                              : name(
                                                  library.resolve(n['folder']),
                                                ),
                                          maxLines: 1,
                                          overflow: TextOverflow.ellipsis,
                                          style: TextStyle(
                                            fontSize: 12,
                                            color: c(VectorColor.text3),
                                          ),
                                        ),
                                      ),
                                      if (enabled && !reading)
                                        TextFieldTapRegion(
                                          child: WritingTools(onMark: format),
                                        ),
                                      const SizedBox(width: 6),
                                      icon(
                                        Icons.save_outlined,
                                        'Сохранить',
                                        dirty ? save : null,
                                      ),
                                      icon(
                                        reading
                                            ? Icons.edit_outlined
                                            : Icons.visibility_outlined,
                                        reading
                                            ? 'Редактировать'
                                            : 'Предпросмотр',
                                        toggleReading,
                                      ),
                                    ],
                                  ),
                                  const SizedBox(height: 10),
                                  TextField(
                                    key: const ValueKey('personal-note-title'),
                                    readOnly: reading || !enabled,
                                    controller: title,
                                    focusNode: nameFocus,
                                    onChanged: change,
                                    onSubmitted: (_) => writing.requestFocus(),
                                    style: const TextStyle(
                                      fontSize: 24,
                                      fontWeight: FontWeight.w600,
                                    ),
                                    decoration: InputDecoration.collapsed(
                                      hintText: context.ui('Название'),
                                    ),
                                  ),
                                  const SizedBox(height: 14),
                                  Expanded(
                                    child: reading
                                        ? NotePreview(
                                            body.text,
                                            padding: EdgeInsets.zero,
                                          )
                                        : TextField(
                                            key: const ValueKey(
                                              'personal-note-body',
                                            ),
                                            focusNode: writing,
                                            controller: body,
                                            onChanged: change,
                                            readOnly: !enabled,
                                            expands: true,
                                            maxLines: null,
                                            minLines: null,
                                            textAlignVertical:
                                                TextAlignVertical.top,
                                            style: const TextStyle(
                                              fontSize: 16,
                                              height: 1.55,
                                            ),
                                            decoration:
                                                InputDecoration.collapsed(
                                                  hintText: v.english
                                                      ? 'Write a note in Markdown…'
                                                      : 'Начните писать. Поддерживается Markdown…',
                                                ),
                                          ),
                                  ),
                                  const SizedBox(height: 8),
                                  Divider(
                                    height: 1,
                                    color: c(VectorColor.stroke2),
                                  ),
                                  const SizedBox(height: 8),
                                  Row(
                                    children: [
                                      VectorIcon(
                                        conflict || failed
                                            ? Icons.error_outline
                                            : dirty || saving
                                            ? Icons.edit_outlined
                                            : Icons.check_circle_outline,
                                        size: 15,
                                        color: c(
                                          conflict || failed
                                              ? VectorColor.danger
                                              : VectorColor.text2,
                                        ),
                                      ),
                                      const SizedBox(width: 6),
                                      Expanded(
                                        child: Semantics(
                                          liveRegion: true,
                                          child: Text(
                                            conflict
                                                ? 'Изменено в другой вкладке'
                                                : failed
                                                ? 'Ошибка записи'
                                                : dirty || saving
                                                ? 'Сохранение…'
                                                : !enabled
                                                ? 'Только чтение'
                                                : v.english
                                                ? 'Saved'
                                                : 'Сохранено',
                                            maxLines: 2,
                                            overflow: TextOverflow.ellipsis,
                                            style: TextStyle(
                                              color: c(
                                                failed || conflict
                                                    ? VectorColor.danger
                                                    : VectorColor.text2,
                                              ),
                                              fontSize: 12,
                                            ),
                                          ),
                                        ),
                                      ),
                                      Text(
                                        reading
                                            ? v.english
                                                  ? 'Preview'
                                                  : 'Предпросмотр'
                                            : v.english
                                            ? 'Editor'
                                            : 'Редактор',
                                        style: TextStyle(
                                          color: c(VectorColor.text2),
                                          fontSize: 12,
                                        ),
                                      ),
                                      const SizedBox(width: 9),
                                      Text(
                                        'Ctrl+E',
                                        style: TextStyle(
                                          color: c(VectorColor.text3),
                                          fontSize: 12,
                                        ),
                                      ),
                                    ],
                                  ),
                                ],
                              ),
                            ),
                          ),
                        ),
                      ),
                  ],
                );
                return Stack(
                  fit: StackFit.expand,
                  children: [
                    Row(
                      children: [
                        if (show)
                          WorkspacePane(
                            maximum: box.maxWidth - 440,
                            child: tree(false),
                          ),
                        Expanded(
                          key: const ValueKey('knowledge-editor'),
                          child: editor,
                        ),
                      ],
                    ),
                    if (small && drawer) ...[
                      GestureDetector(
                        onTap: () => setState(() => drawer = false),
                        child: const ColoredBox(color: Colors.black38),
                      ),
                      Positioned(
                        left: 0,
                        top: 0,
                        bottom: 0,
                        width: box.maxWidth.clamp(0, 275).toDouble(),
                        child: PanelEntrance(child: tree(true)),
                      ),
                    ],
                  ],
                );
              },
            ),
          ),
        );
      },
    );
  }
}
