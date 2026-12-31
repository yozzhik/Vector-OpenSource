part of 'data_settings.dart';

const _projectType = XTypeGroup(
  label: 'Проект Vector',
  extensions: [ProjectPackage.extension],
);

extension _ProjectTransfer on _DataSettingsState {
  Future<void> _shareProject() async {
    _projectOperation = true;
    final store = widget.store;
    final target = store.document;
    final space = target.data['activeWs'];
    bool current() =>
        identical(store.document, target) && space == target.data['activeWs'];
    final id = await showVectorDialog<String>(
      context: context,
      builder: (ctx) => StreamBuilder<void>(
        stream: store.changes,
        builder: (_, _) {
          final choices = current() ? ProjectPackage.choices(target.data) : [];
          final c = context.appearance.color;
          return Dialog(
            backgroundColor: c(VectorColor.bg2),
            surfaceTintColor: Colors.transparent,
            shape: RoundedRectangleBorder(
              borderRadius: BorderRadius.circular(9),
              side: BorderSide(color: c(VectorColor.stroke3)),
            ),
            child: SizedBox(
              width: 476,
              child: Padding(
                padding: const EdgeInsets.all(16),
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    Row(
                      children: [
                        const Expanded(
                          child: Text(
                            'Выберите один проект',
                            style: TextStyle(
                              fontSize: 18,
                              fontWeight: FontWeight.w600,
                            ),
                          ),
                        ),
                        IconButton(
                          tooltip: 'Закрыть',
                          onPressed: () => Navigator.pop(ctx),
                          icon: const VectorIcon(Icons.close, size: 18),
                        ),
                      ],
                    ),
                    Text(
                      choices.isEmpty
                          ? 'Нет доступных для экспорта проектов. Проверьте права и уникальность ID.'
                          : 'Подпроекты не включаются. Проверьте состав перед сохранением.',
                      style: TextStyle(
                        fontSize: 13,
                        color: c(VectorColor.text2),
                      ),
                    ),
                    const SizedBox(height: 12),
                    Flexible(
                      child: ListView.builder(
                        shrinkWrap: true,
                        itemCount: choices.length,
                        itemBuilder: (_, i) {
                          final p = choices[i];
                          return TextButton(
                            autofocus: i == 0,
                            style: vectorActionStyle(
                              appearance: context.appearance,
                            ),
                            onPressed: () => Navigator.pop(ctx, p['id']),
                            child: Row(
                              children: [
                                Expanded(
                                  child: Text(
                                    p['title'],
                                    maxLines: 2,
                                    overflow: TextOverflow.ellipsis,
                                  ),
                                ),
                                const SizedBox(width: 8),
                                ConstrainedBox(
                                  constraints: const BoxConstraints(
                                    maxWidth: 175,
                                  ),
                                  child: Text(
                                    p['id'],
                                    style: TextStyle(
                                      fontSize: 12,
                                      color: c(VectorColor.text3),
                                    ),
                                  ),
                                ),
                                const VectorIcon(Icons.chevron_right, size: 18),
                              ],
                            ),
                          );
                        },
                      ),
                    ),
                  ],
                ),
              ),
            ),
          );
        },
      ),
    );
    if (id == null || !mounted || !current()) return;
    final package = ProjectPackage.prepare(target.data, id);
    final hidden = <PackageKey>{};
    if (!await _review(package, hidden: hidden) || !mounted || !current()) {
      return;
    }
    final dest = await getSaveLocation(
      acceptedTypeGroups: [_projectType],
      suggestedName: 'project.vproject',
    );
    if (dest == null || !mounted) return;
    if (!current()) throw const TransferError('Пространство изменилось.');
    final hash = await package.write(
      dest.path,
      store.directory.path,
      target.data,
      hidden: hidden,
    );
    _message =
        'Проект сохранён. Скрыто вручную · ${hidden.length}. Ничего не отправлено.\nSHA-256 · $hash';
  }

  Future<void> _addProject() async {
    _projectOperation = true;
    final store = widget.store;
    final target = store.document;
    final String space = target.data['activeWs'];
    final selected = await openFile(acceptedTypeGroups: [_projectType]);
    if (selected == null || !mounted) return;
    final package = await ProjectPackage.read(selected.path);
    if (!mounted ||
        !identical(target, store.document) ||
        target.data['activeWs'] != space) {
      return;
    }
    if (!await _review(package) || !mounted) return;
    await store.addProjectPackage(package, target, space);
    if (!mounted) return;
    _canUndoImport = false;
    widget.onChanged?.call();
    _message = 'Проект добавлен в текущее пространство.';
  }

  Future<bool> _review(
    ProjectPackage package, {
    Set<PackageKey>? hidden,
  }) async {
    final incoming = hidden == null;
    final store = widget.store;
    final target = store.document;
    final space = target.data['activeWs'];
    final body = package.contents;
    final project = body['project'];
    final counts = body['counts'];
    final summary =
        "Этапы · ${counts['stages']}     Группы · ${counts['groups']}     Задачи · ${counts['tasks']}     Зависимости · ${counts['dependencies']}";
    final titles = !incoming
        ? const <String>[]
        : [
            for (final s in project['stages']) 'Этап · ${s['title']}',
            for (final g in project['groups']) 'Группа · ${g['title']}',
            for (final t in body['tasks'])
              'Задача · ${t['title']}${t['due'] == null ? '' : '   ·   ${t['due']}'}',
          ];
    final c = context.appearance.color;
    return await showVectorDialog<bool>(
          context: context,
          builder: (ctx) => StreamBuilder<void>(
            stream: store.changes,
            builder: (_, _) {
              bool valid() {
                if (!identical(store.document, target) ||
                    space != target.data['activeWs']) {
                  return false;
                }
                if (incoming) return true;
                try {
                  return ProjectPackage.prepare(
                        target.data,
                        package.id,
                      ).encoded ==
                      package.encoded;
                } on TransferError {
                  return false;
                }
              }

              if (!valid()) {
                return VectorDialog(
                  title: const Text('Состав изменился'),
                  content: const Text('Выберите проект заново.'),
                  confirmLabel: 'Закрыть',
                  onConfirm: () => Navigator.pop(ctx),
                );
              }
              if (hidden != null) {
                return _TitleReview(package, summary, hidden);
              }
              final status = package.admission(target.data);
              final blocked = status != ProjectAdmission.add;
              final message = switch (status) {
                ProjectAdmission.identical =>
                  'Этот проект уже добавлен. Повторный импорт не нужен.',
                ProjectAdmission.unavailable =>
                  'В этом пространстве нельзя добавлять проекты.',
                ProjectAdmission.conflict =>
                  'Конфликт ID. Существующие данные не заменены.',
                ProjectAdmission.add => 'Новый личный проект. Участники и назначения не переносятся. Другие данные останутся на месте.',
              };
              return VectorDialog(
                contentWidth: 520,
                title: const Text('Добавить проект'),
                content: Column(
                  mainAxisSize: MainAxisSize.min,
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    Text(
                      project['title'],
                      style: TextStyle(
                        color: c(VectorColor.accent),
                        fontWeight: FontWeight.w600,
                        fontSize: 17,
                      ),
                    ),
                    Text(
                      'ID · ${package.id}',
                      style: TextStyle(color: c(VectorColor.text2)),
                    ),
                    const SizedBox(height: 10),
                    Text(summary),
                    if (titles.isNotEmpty) ...[
                      Divider(height: 18, color: c(VectorColor.stroke2)),
                      SizedBox(
                        height: (titles.length * 32.0).clamp(32.0, 144.0),
                        child: ListView.builder(
                          primary: false,
                          itemCount: titles.length,
                          itemBuilder: (_, i) => Padding(
                            padding: const EdgeInsets.only(bottom: 7),
                            child: Text(
                              titles[i],
                              style: TextStyle(
                                fontSize: 13,
                                color: c(VectorColor.text2),
                              ),
                            ),
                          ),
                        ),
                      ),
                    ],
                    Divider(height: 18, color: c(VectorColor.stroke2)),
                    Text(
                      message,
                      style: TextStyle(
                        color: c(
                          blocked ? VectorColor.accent : VectorColor.text1,
                        ),
                      ),
                    ),
                    const SizedBox(height: 8),
                    Text(
                      'SHA-256 · ${package.hash}',
                      style: TextStyle(
                        fontSize: 11,
                        color: c(VectorColor.text3),
                      ),
                    ),
                  ],
                ),
                confirmLabel: blocked ? 'Закрыть' : 'Добавить',
                onConfirm: () => Navigator.pop(ctx, !blocked),
              );
            },
          ),
        ) ??
        false;
  }
}

class _TitleReview extends StatefulWidget {
  const _TitleReview(this.package, this.summary, this.hidden);
  final ProjectPackage package;
  final String summary;
  final Set<PackageKey> hidden;

  @override
  State<_TitleReview> createState() => _TitleReviewState();
}

class _TitleReviewState extends State<_TitleReview> {
  Color c(VectorColor role) => context.appearance.color(role);
  final scroll = ScrollController();
  late final rows = widget.package.titles;
  late final automatic = rows
      .where((r) => r.title == ProjectPackage.hiddenTitle)
      .length;
  late final first = rows.indexWhere(
    (r) => r.title != ProjectPackage.hiddenTitle,
  );
  Set<PackageKey> get hidden => widget.hidden;

  @override
  void dispose() {
    scroll.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final muted = TextStyle(fontSize: 12, color: c(VectorColor.text2));
    return VectorDialog(
      contentWidth: 620,
      title: const Text('Проверка названий'),
      content: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Text(widget.summary, style: muted),
          const SizedBox(height: 12),
          const Text(
            'Скройте личные названия в копии. В проекте всё останется как есть.',
          ),
          Divider(height: 16, color: c(VectorColor.stroke2)),
          SizedBox(
            height: (rows.length * 52.0).clamp(
              96.0,
              (MediaQuery.sizeOf(context).height * .49).clamp(128.0, 410.0),
            ),
            child: ScrollConfiguration(
              behavior: ScrollConfiguration.of(context)
                  .copyWith(scrollbars: false),
              child: RawScrollbar(
                controller: scroll,
                thumbVisibility: true,
                thumbColor: c(VectorColor.text3),
                radius: const Radius.circular(3),
                thickness: 5,
                child: ListView.builder(
                  controller: scroll,
                  padding: const EdgeInsets.only(right: 12),
                  itemCount: rows.length,
                  itemBuilder: (_, i) => _row(i, muted),
                ),
              ),
            ),
          ),
          Divider(height: 16, color: c(VectorColor.stroke2)),
          Semantics(
            liveRegion: true,
            child: Text(
              'Скрыто ${automatic + hidden.length} из ${rows.length}    ·    Вручную ${hidden.length}    ·    Уже было скрыто $automatic',
              style: TextStyle(
                color: c(VectorColor.accent),
                fontWeight: FontWeight.w600,
              ),
            ),
          ),
          const SizedBox(height: 6),
          Text(
            'Файл не зашифрован. Проверьте остальные названия, ID и сроки. Связи внутри проекта сохранятся.',
            style: muted,
          ),
        ],
      ),
      confirmLabel: 'Сохранить проект',
      onConfirm: () => Navigator.pop(context, true),
    );
  }

  Widget _row(int i, TextStyle muted) {
    final r = rows[i];
    final (kind, id) = r.key;
    final label = switch (kind) {
      ProjectPart.project => 'Проект',
      ProjectPart.stage => 'Этап',
      ProjectPart.group => 'Группа',
      ProjectPart.task => 'Задача',
    };
    final locked = r.title == ProjectPackage.hiddenTitle;
    final masked = hidden.contains(r.key);
    final accent = c(VectorColor.accent);
    final shown = masked ? ProjectPackage.hiddenTitle : r.title;
    final action = masked ? 'Вернуть' : 'Скрыть';
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 5),
      child: Row(
        children: [
          SizedBox(
            width: 68,
            child: Text(
              label,
              style: muted.copyWith(
                color: kind == ProjectPart.project ? accent : null,
              ),
            ),
          ),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  shown,
                  style: TextStyle(
                    fontSize: 14,
                    color: masked
                        ? accent
                        : locked
                        ? c(VectorColor.text2)
                        : c(VectorColor.text1),
                  ),
                ),
                Text(
                  'ID · $id${r.due == null ? '' : '    Срок · ${r.due}'}',
                  style: muted,
                ),
              ],
            ),
          ),
          const SizedBox(width: 8),
          SizedBox(
            width: 100,
            child: locked
                ? Text('Уже скрыто', textAlign: TextAlign.center, style: muted)
                : Semantics(
                    label: '$label · $shown · $id',
                    child: TextButton(
                      key: ValueKey(r.key),
                      autofocus: i == first,
                      style: vectorActionStyle(appearance: context.appearance),
                      onPressed: () => setState(() {
                        if (masked) {
                          hidden.remove(r.key);
                        } else {
                          hidden.add(r.key);
                        }
                      }),
                      child: Text(
                        action,
                        style: TextStyle(color: masked ? accent : null),
                      ),
                    ),
                  ),
          ),
        ],
      ),
    );
  }
}
