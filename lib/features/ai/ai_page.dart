import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';
import 'package:vector/shared/workspace_ui.dart';

import '../../data/vector_document.dart';
import '../../data/workspace_store.dart';
import '../../domain/ai_context.dart';
import '../../shared/vector_dialog.dart';
import '../../shared/workspace_layout.dart';
import '../../shared/vector_icon.dart';
import '../../shared/vector_palette.dart';

class AiPage extends StatelessWidget {
  const AiPage({super.key, required this.store, this.adapter = localCheck});
  final WorkspaceStore store;
  final DemoAdapter adapter;

  @override
  Widget build(BuildContext context) => StreamBuilder<void>(
    stream: store.changes,
    builder: (context, _) {
      final doc = store.document;
      return _Draft(
        key: ValueKey((doc, doc.data['activeWs'])),
        store: store,
        document: doc,
        choices: contextChoices(doc.data),
        adapter: adapter,
      );
    },
  );
}

class _Draft extends StatefulWidget {
  const _Draft({
    super.key,
    required this.store,
    required this.document,
    required this.choices,
    required this.adapter,
  });
  final WorkspaceStore store;
  final VectorDocument document;
  final ContextSelection choices;
  final DemoAdapter adapter;
  @override
  State<_Draft> createState() => _DraftState();
}

class _DraftState extends State<_Draft> {
  Color _c(VectorColor role) => context.appearance.color(role);
  late final String space;
  late ContextSelection available;
  final selected = <ContextKey, ContextLine>{};
  final query = TextEditingController(), prompt = TextEditingController();
  final sourceFocus = FocusNode();
  final promptFocus = FocusNode();
  final sourceScroll = ScrollController();
  String? notice;
  bool success = false;
  int generation = 0;

  @override
  void initState() {
    super.initState();
    // Capture the active scope even when a caller mutates the document in place.
    available = widget.choices;
    space = widget.document.data['activeWs'];
  }

  @override
  void dispose() {
    sourceScroll.dispose();
    sourceFocus.dispose();
    promptFocus.dispose();
    query.dispose();
    prompt.dispose();
    super.dispose();
  }

  @override
  void didUpdateWidget(_Draft old) {
    super.didUpdateWidget(old);
    reconcile(widget.choices);
  }

  void reconcile(ContextSelection choices) {
    available = choices;
    final count = selected.length;
    selected.removeWhere((key, value) => choices[key] != value);
    if (selected.length != count) {
      success = false;
      notice = 'Состав изменился. Проверьте выбор ещё раз.';
    }
  }

  void clear() {
    setState(() {
      generation++;
      query.clear();
      prompt.clear();
      selected.clear();
      notice = null;
    });
  }

  void toggle(ContextKey key) {
    if (!identical(widget.store.document, widget.document) ||
        space != widget.document.data['activeWs']) {
      clear();
      return;
    }
    final live = contextChoices(widget.document.data);
    if (live[key] == null || live[key] != available[key]) {
      setState(() {
        reconcile(live);
        notice = 'Источник изменился. Обновите выбор.';
        success = false;
      });
      return;
    }
    setState(() {
      notice = null;
      reconcile(live);
      if (selected.remove(key) == null) selected[key] = live[key]!;
    });
  }

  void check() {
    if (!identical(widget.store.document, widget.document) ||
        space != widget.document.data['activeWs']) {
      clear();
      return;
    }
    if (prompt.text.trim().isEmpty || selected.isEmpty) return;
    try {
      final r = checkContext(
        widget.document.data,
        space,
        selected,
        prompt.text,
        adapter: widget.adapter,
      );
      setState(() {
        success = true;
        notice =
            'Проверено локально · элементов ${r.items} · знаков в запросе ${r.characters}. Модель не подключена.';
      });
    } catch (_) {
      setState(() {
        success = false;
        notice = 'Не удалось проверить. Черновик остался в этой вкладке.';
        reconcile(contextChoices(widget.document.data));
      });
    }
  }

  Widget line(
    String text, {
    double size = 13,
    VectorColor tone = VectorColor.text1,
    bool bold = false,
    int? lines,
  }) => Text(
    text,
    maxLines: lines,
    overflow: lines == null ? null : TextOverflow.ellipsis,
    style: TextStyle(
      fontSize: size,
      color: _c(tone),
      fontWeight: bold ? FontWeight.w600 : FontWeight.w400,
    ),
  );

  Widget field(
    TextEditingController controller,
    String hint, {
    bool search = false,
  }) => TextField(
    key: ValueKey((search, generation)),
    controller: controller,
    focusNode: search ? sourceFocus : promptFocus,
    enableIMEPersonalizedLearning: false,
    autocorrect: false,
    enableSuggestions: false,
    minLines: search ? 1 : 2,
    maxLines: search ? 1 : 4,
    cursorColor: _c(VectorColor.accent),
    style: TextStyle(fontSize: 14, color: _c(VectorColor.text1)),
    decoration: InputDecoration(
      suffixIcon: search && query.text.isNotEmpty
          ? IconButton(
              tooltip: 'Сбросить поиск источников',
              icon: const VectorIcon(Icons.close, size: 16),
              onPressed: resetSearch,
            )
          : null,
      suffixIconConstraints: const BoxConstraints.tightFor(
        width: 30,
        height: 30,
      ),
      prefixIcon: search
          ? VectorIcon(Icons.search, size: 16, color: _c(VectorColor.text3))
          : null,
      prefixIconConstraints: const BoxConstraints.tightFor(
        width: 34,
        height: 18,
      ),
      hintText: hint,
      hintStyle: TextStyle(color: _c(VectorColor.text3), fontSize: 13),
      filled: true,
      fillColor: _c(search ? VectorColor.bg2 : VectorColor.bg1),
      isDense: true,
      contentPadding: const EdgeInsets.symmetric(horizontal: 12, vertical: 12),
      enabledBorder: OutlineInputBorder(
        borderRadius: BorderRadius.circular(6),
        borderSide: BorderSide(color: _c(VectorColor.stroke2)),
      ),
      focusedBorder: OutlineInputBorder(
        borderRadius: BorderRadius.circular(6),
        borderSide: BorderSide(color: _c(VectorColor.accent)),
      ),
    ),
    onChanged: (_) => setState(() {
      if (!search) notice = null;
      if (search && sourceScroll.hasClients) sourceScroll.jumpTo(0);
    }),
  );

  Widget row(ContextKey key, ContextLine item, {required bool preview}) {
    final active = selected.containsKey(key);
    final project = key.kind == ContextKind.project;
    final icon = switch (key.kind) {
      ContextKind.project => Icons.layers_outlined,
      ContextKind.task => Icons.check_circle_outline,
      ContextKind.note => Icons.description_outlined,
    };
    final parent =
        available[(
          kind: ContextKind.project,
          project: key.project,
          id: key.project,
        )];
    final label = [
      item.kind.label,
      ?item.status,
      if ((preview || query.text.isNotEmpty) && !project) ?parent?.title,
    ].join(' · ');
    final action = preview || active ? 'Убрать' : 'Добавить';
    return Semantics(
      selected: active,
      button: true,
      label: '$action · $label',
      child: Material(
        color: active && !preview
            ? _c(VectorColor.accentSoft)
            : Colors.transparent,
        borderRadius: VectorTab.round,
        clipBehavior: Clip.antiAlias,
        animationDuration: Duration.zero,
        child: InkWell(
          key: ValueKey((preview, key)),
          borderRadius: VectorTab.round,
          onTap: () => toggle(key),
          focusColor: _c(VectorColor.accentLine),
          hoverColor: _c(VectorColor.hover),
          child: Padding(
            padding: EdgeInsets.fromLTRB(
              project || preview ? 9 : 19,
              context.appearance.compact ? 5 : 7,
              8,
              context.appearance.compact ? 5 : 7,
            ),
            child: Row(
              children: [
                VectorIcon(
                  icon,
                  size: 17,
                  color: _c(
                    active || project ? VectorColor.accent : VectorColor.text3,
                  ),
                ),
                const SizedBox(width: 10),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      line(
                        item.title,
                        size: preview ? 14 : 13.5,
                        bold: project || active,
                        lines: preview ? null : 2,
                      ),
                      if (preview || !project)
                        line(
                          label,
                          size: 12,
                          tone: VectorColor.text3,
                          lines: 1,
                        ),
                    ],
                  ),
                ),
                const SizedBox(width: 6),
                VectorIcon(
                  preview
                      ? Icons.close
                      : active
                      ? Icons.check
                      : Icons.add,
                  size: 17,
                  color: _c(
                    active && !preview ? VectorColor.accent : VectorColor.text3,
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }

  void resetSearch() {
    setState(query.clear);
    if (sourceScroll.hasClients) sourceScroll.jumpTo(0);
    sourceFocus.requestFocus();
  }

  void findSource() {
    setState(() => _request = false);
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted) sourceFocus.requestFocus();
    });
  }

  Widget sources({bool narrow = false}) {
    final filter = query.text.trim().toLowerCase();
    final entries = available.entries
        .where((e) => e.value.title.toLowerCase().contains(filter))
        .toList();
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        if (!narrow) ...[
          Padding(
            padding: const EdgeInsets.fromLTRB(8, 3, 7, 13),
            child: Row(
              children: [
                Expanded(child: line('Источники', size: 17, bold: true)),
                line('${entries.length}', tone: VectorColor.text3),
              ],
            ),
          ),
          Divider(height: 1, color: _c(VectorColor.stroke1)),
          const SizedBox(height: 12),
        ],
        field(query, 'Найти по названию', search: true),
        const SizedBox(height: 10),
        Expanded(
          child: entries.isEmpty
              ? SingleChildScrollView(
                  child: Padding(
                    padding: const EdgeInsets.all(9),
                    child: line(
                      filter.isEmpty
                          ? 'Нет доступных материалов проекта'
                          : 'Ничего не найдено',
                      tone: VectorColor.text3,
                    ),
                  ),
                )
              : Scrollbar(
                  controller: sourceScroll,
                  child: ListView.builder(
                    key: const PageStorageKey('ai-sources'),
                    controller: sourceScroll,
                    padding: const EdgeInsets.only(right: 4, bottom: 12),
                    itemCount: entries.length,
                    itemBuilder: (_, i) {
                      final e = entries[i];
                      return Padding(
                        padding: EdgeInsets.only(
                          top: i > 0 && e.key.kind == ContextKind.project
                              ? 14
                              : 2,
                        ),
                        child: row(e.key, e.value, preview: false),
                      );
                    },
                  ),
                ),
        ),
      ],
    );
  }

  bool _request = false;

  Widget preview({bool stacked = false}) => Column(
    crossAxisAlignment: CrossAxisAlignment.stretch,
    children: [
      Row(
        children: [
          Expanded(
            child: line('В запросе · ${selected.length}', size: 16, bold: true),
          ),
          TextButton(
            style: vectorActionStyle(appearance: context.appearance),
            onPressed:
                selected.isEmpty && prompt.text.isEmpty && query.text.isEmpty
                ? null
                : clear,
            child: const Text('Очистить'),
          ),
        ],
      ),
      const SizedBox(height: 6),
      line(
        'Только выбранные названия и статусы задач. Без текстов заметок и файлов.',
        tone: VectorColor.text3,
      ),
      const SizedBox(height: 12),
      if (stacked) ...[
        if (selected.isEmpty)
          TextButton(
            onPressed: () => setState(() => _request = false),
            child: const Text('Выбрать источники'),
          )
        else
          for (final e in selected.entries) row(e.key, e.value, preview: true),
      ] else
        Expanded(
          child: selected.isEmpty
              ? WorkspaceEmpty(
                  Icons.layers_outlined,
                  'Выберите материалы',
                  hint: 'Добавьте проект, задачу или заметку из списка слева.',
                  action: TextButton.icon(
                    onPressed: findSource,
                    icon: const VectorIcon(Icons.search, size: 16),
                    label: const Text('Найти источник · Ctrl+F'),
                  ),
                )
              : ListView(
                  primary: false,
                  children: [
                    for (final e in selected.entries)
                      row(e.key, e.value, preview: true),
                  ],
                ),
        ),
      if (notice != null)
        Semantics(
          liveRegion: true,
          child: Padding(
            padding: const EdgeInsets.symmetric(vertical: 10),
            child: line(
              notice!,
              tone: success ? VectorColor.success : VectorColor.warn,
            ),
          ),
        ),
      const SizedBox(height: 12),
      field(prompt, 'Что нужно уточнить по выбранным материалам?'),
      const SizedBox(height: 12),
      Row(
        children: [
          Expanded(
            child: line(
              'Без истории · Ctrl + Enter',
              size: 12,
              tone: VectorColor.text3,
            ),
          ),
          TextButton(
            style: vectorActionStyle(
              appearance: context.appearance,
              primary: true,
            ),
            onPressed: selected.isEmpty || prompt.text.trim().isEmpty
                ? null
                : check,
            child: const Text('Проверить локально'),
          ),
        ],
      ),
    ],
  );

  Widget _heading(bool narrow) {
    return Row(
      children: [
        Expanded(
          child: WorkspaceTitle(
            'Контекст для ИИ',
            Icons.auto_awesome_outlined,
            small: narrow,
          ),
        ),
        Tooltip(
          message: 'Демо / внешние запросы выключены',
          child: Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              VectorIcon(
                Icons.shield_outlined,
                size: 16,
                color: _c(VectorColor.text2),
              ),
              const SizedBox(width: 7),
              line(
                narrow ? 'Локально' : 'Демо / внешние запросы выключены',
                size: 12.5,
                tone: VectorColor.text2,
              ),
            ],
          ),
        ),
      ],
    );
  }

  @override
  Widget build(BuildContext context) => LayoutBuilder(
    builder: (_, box) {
      final narrow =
          box.maxWidth < 725 ||
          box.maxHeight < 490 ||
          MediaQuery.textScalerOf(context).scale(14) > 18;
      final pad = box.maxWidth >= 930 ? 28.0 : 16.0;
      return CallbackShortcuts(
        bindings: {
          const SingleActivator(LogicalKeyboardKey.enter, control: true): () {
            if (narrow &&
                selected.isNotEmpty &&
                prompt.text.trim().isNotEmpty) {
              setState(() => _request = true);
            }
            check();
          },
          const SingleActivator(LogicalKeyboardKey.keyF, control: true):
              findSource,
          if (query.text.isNotEmpty)
            const SingleActivator(LogicalKeyboardKey.escape): resetSearch,
        },
        child: Material(
          color: _c(VectorColor.bg0),
          child: narrow
              ? Padding(
                  padding: const EdgeInsets.fromLTRB(12, 10, 12, 8),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      _heading(true),
                      const SizedBox(height: 8),
                      Wrap(
                        spacing: VectorTab.gap,
                        children: [
                          for (final value in [false, true])
                            VectorTab(
                              key: ValueKey(
                                value ? 'ai-request' : 'ai-sources',
                              ),
                              kind: TabKind.section,
                              tint: true,
                              selected: _request == value,
                              height: 33,
                              onTap: () => setState(() => _request = value),
                              child: line(
                                value
                                    ? 'Запрос · ${selected.length}'
                                    : 'Источники',
                                tone: _request == value
                                    ? VectorColor.accent
                                    : VectorColor.text2,
                                bold: true,
                              ),
                            ),
                        ],
                      ),
                      Divider(height: 1, color: _c(VectorColor.stroke1)),
                      const SizedBox(height: 10),
                      Expanded(
                        child: _request
                            ? SingleChildScrollView(
                                primary: false,
                                child: preview(stacked: true),
                              )
                            : sources(narrow: true),
                      ),
                    ],
                  ),
                )
              : Row(
                  children: [
                    WorkspacePane(
                      maximum: box.maxWidth - 490,
                      child: ColoredBox(
                        color: _c(VectorColor.bg1),
                        child: Padding(
                          padding: const EdgeInsets.fromLTRB(10, 15, 12, 0),
                          child: sources(),
                        ),
                      ),
                    ),
                    Expanded(
                      child: Padding(
                        padding: EdgeInsets.fromLTRB(pad, 20, pad, 16),
                        child: Column(
                          children: [
                            _heading(box.maxWidth < 850),
                            const SizedBox(height: 14),
                            Divider(height: 1, color: _c(VectorColor.stroke1)),
                            const SizedBox(height: 12),
                            Expanded(
                              child: Align(
                                alignment: Alignment.topCenter,
                                child: ConstrainedBox(
                                  constraints: const BoxConstraints(
                                    maxWidth: 920,
                                  ),
                                  child: preview(),
                                ),
                              ),
                            ),
                          ],
                        ),
                      ),
                    ),
                  ],
                ),
        ),
      );
    },
  );
}
