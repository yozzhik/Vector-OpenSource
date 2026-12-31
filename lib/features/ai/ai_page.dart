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

import 'local_model.dart';
import 'chatgpt.dart';
import 'model_picker.dart';

class AiPage extends StatelessWidget {
  const AiPage({
    super.key,
    required this.store,
    this.projectId,
    this.create = Ollama.new,
    this.adapter = localCheck,
  });
  final String? projectId;
  final WorkspaceStore store;
  final LocalModel Function() create;
  final DemoAdapter adapter;

  @override
  Widget build(BuildContext context) => StreamBuilder<void>(
    stream: store.changes,
    builder: (context, _) {
      final doc = store.document;
      final choices = contextChoices(doc.data);
      if (projectId != null) {
        choices.removeWhere((key, _) => key.project != projectId);
        if (choices.isEmpty) {
          return const Center(child: Text('Материалы проекта недоступны'));
        }
      }
      return _Draft(
        projectId: projectId,
        key: ValueKey((doc, doc.data['activeWs'], projectId)),
        store: store,
        document: doc,
        choices: choices,
        create: create,
        adapter: adapter,
      );
    },
  );
}

class _Draft extends StatefulWidget {
  const _Draft({
    super.key,
    required this.store,
    required this.projectId,
    required this.document,
    required this.choices,
    required this.create,
    required this.adapter,
  });
  final String? projectId;
  final WorkspaceStore store;
  final VectorDocument document;
  final ContextSelection choices;
  final LocalModel Function() create;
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
    invalidate();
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
    if (widget.projectId != null) {
      choices.removeWhere((key, _) => key.project != widget.projectId);
    }
    available = choices;
    final count = selected.length;
    selected.removeWhere((key, value) => choices[key] != value);
    if (selected.length != count) {
      invalidate();
      success = false;
      notice = 'Состав изменился. Проверьте выбор ещё раз.';
    }
  }

  void clear() {
    setState(() {
      invalidate();
      _expanded = false;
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
      invalidate();
      notice = null;
      reconcile(live);
      if (selected.remove(key) == null) selected[key] = live[key]!;
    });
  }

  LocalModel? pending;
  AssistantChoice? connection;
  String? get model => connection?.label;
  bool get chat => connection?.kind == ProviderKind.chat;
  bool get cloud => connection?.kind == ProviderKind.api;
  String? answer;
  bool confirming = false;
  void invalidate() {
    pending?.close();
    pending = null;
    answer = null;
  }

  Future<void> choose() async {
    final value = await showVectorDialog<AssistantChoice>(
      context: context,
      builder: (_) => ModelPicker(create: widget.create, current: connection),
    );
    if (!mounted || value == null) return;
    setState(() {
      invalidate();
      notice = null;
      connection = value.kind == ProviderKind.off ? null : value;
    });
  }

  void stop() {
    setState(() {
      invalidate();
      success = false;
      notice = cloud
          ? 'Ожидание остановлено. Уже отправленный запрос может быть оплачен.'
          : 'Запрос остановлен. Вопрос сохранён в поле ввода.';
    });
  }

  Future<void> send(String name) async {
    if (confirming) return;
    final choice = connection!;
    if (chat || cloud) {
      confirming = true;
      final items = Map<ContextKey, ContextLine>.of(selected);
      final text = prompt.text;
      bool? accepted;
      try {
        accepted = await showVectorDialog<bool>(
          context: context,
          builder: (ctx) => VectorDialog(
            title: Text(chat ? 'Открыть ChatGPT?' : 'Отправить в OpenAI API?'),
            icon: chat ? Icons.link : Icons.auto_awesome_outlined,
            content: Text(
              chat
                  ? 'Вопрос и выбранные материалы (${items.length}) будут скопированы в системный буфер обмена. Они могут остаться в его истории. Для отправки вставьте текст в открывшийся чат.'
                  : 'Вопрос, названия, типы и статусы выбранных материалов (${items.length}) получит OpenAI. Запрос к ${OpenAIClient.name} оплачивается по тарифу API.',
            ),
            confirmLabel: chat ? 'Скопировать и открыть' : 'Отправить в OpenAI',
            onConfirm: () => Navigator.pop(ctx, true),
          ),
        );
      } finally {
        confirming = false;
      }
      if (!mounted || accepted != true || connection != choice) return;
      if (prompt.text != text ||
          selected.length != items.length ||
          items.entries.any((e) => selected[e.key] != e.value)) {
        setState(() {
          success = false;
          notice = 'Состав изменился. Проверьте запрос ещё раз.';
        });
        return;
      }
    }
    final api = chat || cloud ? choice.client() : widget.create();
    final snapshot = Map<ContextKey, ContextLine>.of(selected);
    final question = prompt.text;
    DemoRequest review() {
      if (!mounted ||
          pending != api ||
          !identical(widget.store.document, widget.document)) {
        throw StateError('Expired');
      }
      late DemoRequest request;
      checkContext(
        widget.document.data,
        space,
        snapshot,
        question,
        adapter: (r) {
          request = r;
          return localCheck(r);
        },
      );
      return request;
    }

    setState(() {
      pending = api;
      answer = null;
      notice = null;
      _request = true;
    });
    try {
      review();
      final text = await api
          .ask(name, review)
          .timeout(const Duration(minutes: 2));
      review();
      setState(() {
        if (chat) {
          success = true;
          notice = text;
        } else {
          answer = text;
        }
      });
    } catch (error) {
      if (mounted && pending == api) {
        setState(() {
          success = false;
          notice = error is ApiFailure
              ? error.hint
              : chat
              ? 'Не удалось открыть ChatGPT. Проверьте адрес и права доступа к материалам.'
              : cloud
              ? 'Нет ответа от OpenAI. Проверьте подключение и доступ к материалам.'
              : 'Нет ответа. Проверьте Ollama, модель и размер запроса. Вопрос остался в поле ввода.';
          reconcile(contextChoices(widget.document.data));
        });
      }
    } finally {
      api.close();
      if (mounted && pending == api) setState(() => pending = null);
    }
  }

  void check() {
    if (pending != null) return;
    if (!identical(widget.store.document, widget.document) ||
        space != widget.document.data['activeWs']) {
      clear();
      return;
    }
    if (prompt.text.trim().isEmpty || selected.isEmpty) return;
    if (model != null) {
      if (selected.length > 30 || prompt.text.length > 4000) {
        setState(() {
          success = false;
          notice =
              'Выберите до 30 материалов и сократите вопрос до 4000 знаков.';
        });
        return;
      }
      send(model!);
      return;
    }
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
    bool compact = false,
  }) => TextField(
    key: ValueKey((search, generation)),
    controller: controller,
    focusNode: search ? sourceFocus : promptFocus,
    enableIMEPersonalizedLearning: false,
    autocorrect: false,
    enableSuggestions: false,
    minLines: search ? 1 : 2,
    maxLines: search
        ? 1
        : compact
        ? 2
        : 4,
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
      if (!search) {
        invalidate();
        notice = null;
      }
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
                if (project && !preview)
                  IconButton(
                    tooltip: 'Добавить открытые задачи проекта',
                    onPressed: () => projectPlan(key),
                    icon: const VectorIcon(Icons.checklist_rounded, size: 17),
                  ),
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
        .where(
          (e) =>
              e.value.title.toLowerCase().contains(filter) ||
              (available[(
                        project: e.key.project,
                        id: e.key.project,
                        kind: ContextKind.project,
                      )]
                      ?.title
                      .toLowerCase()
                      .contains(filter) ??
                  false),
        )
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

  Widget response() => Column(
    crossAxisAlignment: CrossAxisAlignment.stretch,
    children: [
      if (pending != null) ...[
        const LinearProgressIndicator(),
        const SizedBox(height: 12),
        line('Модель готовит ответ…'),
      ] else ...[
        Wrap(
          alignment: WrapAlignment.spaceBetween,
          crossAxisAlignment: WrapCrossAlignment.center,
          children: [
            line('Ответ модели', bold: true, size: 16),
            TextButton.icon(
              onPressed: () => setState(() => answer = null),
              icon: const VectorIcon(Icons.arrow_back, size: 16),
              label: const Text('К материалам'),
            ),
          ],
        ),
        const SizedBox(height: 8),
        SelectableText(
          answer!,
          style: TextStyle(
            fontSize: 15,
            height: 1.55,
            color: _c(VectorColor.text1),
          ),
        ),
        const SizedBox(height: 14),
        line('Проверьте выводы. Проект не изменён.', tone: VectorColor.text3),
      ],
    ],
  );

  void projectPlan(ContextKey project) {
    final live = contextChoices(widget.document.data);
    if (!identical(widget.document, widget.store.document) ||
        space != widget.document.data['activeWs'] ||
        live[project] != available[project]) {
      clear();
      return;
    }
    final items = live.entries
        .where(
          (e) =>
              e.key.project == project.project &&
              e.key.kind == ContextKind.task &&
              e.value.status != 'Готово',
        )
        .toList();
    setState(() {
      invalidate();
      reconcile(live);
      success = false;
      notice = null;
      _expanded = false;
      for (final e in items) {
        if (selected.length >= 30) break;
        selected[e.key] = e.value;
      }
      if (items.isEmpty) {
        notice = 'Нет доступных открытых задач.';
        return;
      }
      if (items.any((e) => !selected.containsKey(e.key))) {
        notice = 'Вместились не все задачи. Проверьте выбор.';
      }
      if (prompt.text.isEmpty) prompt.text = 'Составь короткий план по открытым задачам. Выдели ближайший шаг и вопросы для уточнения.';
      _request = true;
    });
  }

  bool _request = false;
  bool _expanded = false;

  Widget preview({bool stacked = false}) => Column(
    crossAxisAlignment: CrossAxisAlignment.stretch,
    children: [
      Row(
        children: [
          Expanded(
            child:
                stacked &&
                    selected.length > 2 &&
                    pending == null &&
                    answer == null
                ? Align(
                    alignment: Alignment.centerLeft,
                    child: TextButton.icon(
                      onPressed: () => setState(() => _expanded = !_expanded),
                      icon: VectorIcon(
                        _expanded ? Icons.expand_less : Icons.expand_more,
                        size: 17,
                      ),
                      label: Text(
                        _expanded
                            ? 'Свернуть список'
                            : 'Проверить материалы · ${selected.length}',
                      ),
                    ),
                  )
                : line('В запросе · ${selected.length}', size: 16, bold: true),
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
        stacked ? 'Только названия и статусы. Без файлов и текстов заметок.' : 'Только выбранные названия и статусы задач. Без текстов заметок и файлов.',
        tone: VectorColor.text3,
      ),
      const SizedBox(height: 12),
      if (answer != null || pending != null) ...[
        if (stacked)
          response()
        else
          Expanded(
            child: SingleChildScrollView(primary: false, child: response()),
          ),
      ] else if (stacked) ...[
        if (selected.isEmpty && widget.projectId != null)
          TextButton(
            onPressed: () => projectPlan((
              project: widget.projectId!,
              id: widget.projectId!,
              kind: ContextKind.project,
            )),
            child: const Text('Собрать план проекта'),
          ),
        if (selected.isEmpty)
          TextButton(
            onPressed: () => setState(() => _request = false),
            child: const Text('Выбрать источники'),
          )
        else ...[
          if (selected.length <= 2 || _expanded)
            for (final e in selected.entries)
              row(e.key, e.value, preview: true),
        ],
      ] else
        Expanded(
          child: selected.isEmpty
              ? WorkspaceEmpty(
                  Icons.layers_outlined,
                  'Выберите материалы',
                  hint: 'Выберите материалы слева или соберите план по открытым задачам.',
                  action: widget.projectId != null
                      ? TextButton.icon(
                          onPressed: () => projectPlan((
                            project: widget.projectId!,
                            id: widget.projectId!,
                            kind: ContextKind.project,
                          )),
                          icon: const VectorIcon(
                            Icons.checklist_rounded,
                            size: 16,
                          ),
                          label: const Text('Собрать план проекта'),
                        )
                      : TextButton.icon(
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
      field(
        prompt,
        'Что нужно уточнить по выбранным материалам?',
        compact: stacked,
      ),
      const SizedBox(height: 12),
      Row(
        children: [
          Expanded(
            child: line(
              chat
                  ? 'Через буфер обмена'
                  : cloud
                  ? 'Платный API · Ctrl+Enter'
                  : model == null
                  ? 'Без отправки'
                  : 'Ollama · Ctrl+Enter',
              size: 12,
              tone: VectorColor.text3,
            ),
          ),
          TextButton(
            style: vectorActionStyle(
              appearance: context.appearance,
              primary: true,
            ),
            onPressed: pending != null
                ? stop
                : selected.isEmpty || prompt.text.trim().isEmpty
                ? null
                : check,
            child: Text(
              pending != null
                  ? 'Остановить'
                  : model == null
                  ? 'Проверить локально'
                  : chat
                  ? 'В ChatGPT'
                  : cloud
                  ? 'В OpenAI'
                  : 'Отправить',
            ),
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
            widget.projectId == null
                ? (narrow ? 'ИИ проекта' : 'Помощник проекта')
                : 'ИИ · ${available[(project: widget.projectId!, id: widget.projectId!, kind: ContextKind.project)]?.title ?? 'Проект'}',
            Icons.auto_awesome_outlined,
            small: narrow,
          ),
        ),
        Flexible(
          child: Tooltip(
            message: model ?? 'Подключить ChatGPT, OpenAI API или Ollama',
            child: TextButton.icon(
              onPressed: pending == null ? choose : null,
              icon: VectorIcon(
                model == null ? Icons.link : Icons.check_circle_outline,
                size: 16,
              ),
              label: Text(
                model ?? 'Подключить ИИ',
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
              ),
            ),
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
