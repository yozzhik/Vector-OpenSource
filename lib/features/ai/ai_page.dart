import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';
import 'package:vector/shared/workspace_ui.dart';

import '../../data/vector_document.dart';
import '../../data/workspace_store.dart';
import '../../domain/ai_context.dart';
import '../../shared/vector_dialog.dart';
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
    enableIMEPersonalizedLearning: false,
    autocorrect: false,
    enableSuggestions: false,
    minLines: search ? 1 : 2,
    maxLines: search ? 1 : 4,
    cursorColor: _c(VectorColor.accent),
    style: TextStyle(fontSize: 14, color: _c(VectorColor.text1)),
    decoration: InputDecoration(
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
      fillColor: _c(VectorColor.bg2),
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
      if (!preview && !project && query.text.isNotEmpty) ?parent?.title,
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
        borderRadius: BorderRadius.circular(5),
        clipBehavior: Clip.antiAlias,
        animationDuration: Duration.zero,
        child: InkWell(
          onTap: () => toggle(key),
          focusColor: _c(VectorColor.accentLine),
          hoverColor: _c(VectorColor.hover),
          child: Padding(
            padding: EdgeInsets.fromLTRB(project || preview ? 9 : 24, 9, 9, 9),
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
                        size: 14,
                        bold: project,
                        lines: preview ? null : 2,
                      ),
                      line(label, size: 12, tone: VectorColor.text3, lines: 1),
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

  Widget sources() {
    final filter = query.text.trim().toLowerCase();
    final entries = available.entries
        .where((e) => e.value.title.toLowerCase().contains(filter))
        .toList();
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Row(
          children: [
            Expanded(child: line('Источники', size: 17, bold: true)),
            Text(
              '${entries.length}',
              style: TextStyle(
                fontSize: 13,
                color: context.appearance.color(VectorColor.text3),
              ),
            ),
            if (query.text.isNotEmpty)
              IconButton(
                tooltip: 'Сбросить поиск источников',
                icon: const Icon(Icons.close, size: 15),
                onPressed: () => setState(query.clear),
              ),
          ],
        ),
        const SizedBox(height: 12),
        field(query, 'Найти по названию', search: true),
        const SizedBox(height: 10),
        if (entries.isEmpty)
          Padding(
            padding: const EdgeInsets.only(top: 12),
            child: line(
              filter.isEmpty
                  ? 'Нет доступных материалов проекта'
                  : 'Ничего не найдено',
              tone: VectorColor.text3,
            ),
          ),
        Expanded(
          child: ListView.builder(
            primary: false,
            itemCount: entries.length,
            itemBuilder: (_, i) {
              final e = entries[i];
              return row(e.key, e.value, preview: false);
            },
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
            child: line('В запросе · ${selected.length}', size: 17, bold: true),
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
              ? const WorkspaceEmpty(
                  Icons.layers_outlined,
                  'Добавьте материалы слева',
                  hint: 'Выберите проект или отдельные задачи. Здесь появится состав запроса.',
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

  @override
  Widget build(BuildContext context) => CallbackShortcuts(
    bindings: {
      const SingleActivator(LogicalKeyboardKey.enter, control: true): check,
    },
    child: Material(
      color: _c(VectorColor.bg1),
      child: LayoutBuilder(
        builder: (_, box) {
          final pad = box.maxWidth < 860 ? 16.0 : 26.0;
          if (box.maxWidth < 680 ||
              box.maxHeight < 480 ||
              MediaQuery.textScalerOf(context).scale(14) > 18) {
            return Padding(
              padding: const EdgeInsets.all(12),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  line(
                    'Демо / внешние запросы выключены',
                    tone: VectorColor.accent,
                    bold: true,
                    size: 12,
                  ),
                  const SizedBox(height: 6),
                  Wrap(
                    spacing: 6,
                    children: [
                      for (final request in [false, true])
                        TextButton(
                          onPressed: () => setState(() => _request = request),
                          style: vectorActionStyle(
                            appearance: context.appearance,
                            primary: request == _request,
                          ),
                          child: Text(
                            request
                                ? 'Запрос · ${selected.length}'
                                : 'Источники',
                          ),
                        ),
                    ],
                  ),
                  const SizedBox(height: 6),
                  Expanded(
                    child: _request
                        ? SingleChildScrollView(
                            primary: false,
                            child: preview(stacked: true),
                          )
                        : sources(),
                  ),
                ],
              ),
            );
          }
          return Padding(
            padding: EdgeInsets.all(pad),
            child: Column(
              children: [
                Row(
                  children: [
                    Expanded(
                      child: WorkspaceTitle(
                        'Контекст для ИИ',
                        Icons.auto_awesome_outlined,
                        small: box.maxWidth < 700,
                      ),
                    ),
                    line(
                      'Демо / внешние запросы выключены',
                      tone: VectorColor.accent,
                      bold: true,
                    ),
                  ],
                ),
                SizedBox(height: pad),
                Expanded(
                  child: Row(
                    children: [
                      SizedBox(
                        width: (box.maxWidth * .38).clamp(220, 430),
                        child: Container(
                          decoration: context.workPanel(base: VectorColor.bg1),
                          padding: EdgeInsets.all(pad * .6),
                          child: sources(),
                        ),
                      ),
                      SizedBox(width: pad * .7),
                      Expanded(
                        child: Container(
                          decoration: context.workPanel(base: VectorColor.bg1),
                          padding: EdgeInsets.all(pad * .6),
                          child: preview(),
                        ),
                      ),
                    ],
                  ),
                ),
              ],
            ),
          );
        },
      ),
    ),
  );
}
