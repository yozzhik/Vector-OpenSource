part of 'lab_files.dart';

// Pass only the selected attachment or the chosen path to the worker.
Future<FileVersions> _inspect(JsonObject file) =>
    WorkspaceStore.runIsolated(() => FileVersions.inspect(file));
Future<FileVersion> _read(String path, String name) =>
    WorkspaceStore.runIsolated(() => FileVersion.read(path, name));
Future<void> _space(String path, int growth) =>
    WorkspaceStore.runIsolated(() => checkAttachmentSpace(path, growth));

String _stamp(int value) {
  if (value == 0) return 'Без даты';
  final at = DateTime.fromMillisecondsSinceEpoch(value);
  String pad(int n) => n.toString().padLeft(2, '0');
  return '${pad(at.day)}.${pad(at.month)}.${at.year} · ${pad(at.hour)}:${pad(at.minute)}:${pad(at.second)}';
}

extension _FileHistory on _LabFilesState {
  Future<void> _versions(JsonObject file) async {
    final store = widget.store;
    if (store == null || busy) return;
    final review = AttachmentReview(store.document.data, widget.project, file);
    const stale = 'Файл или доступ изменились. Откройте список заново.';
    bool current() =>
        mounted &&
        identical(widget.project, review.project) &&
        identical(widget.store, store) &&
        review.current(store.document.data);
    void check() {
      if (!current()) throw const FormatException(stale);
    }

    Future<T?> dialog<T>(Widget Function(BuildContext) body) async {
      check();
      return showVectorDialog<T>(
        context: context,
        builder: (ctx) => StreamBuilder<void>(
          stream: store.changes,
          builder: (_, _) => current()
              ? body(ctx)
              : VectorDialog(
                  title: const Text('Версии файла'),
                  content: const Text(stale),
                  confirmLabel: 'Закрыть',
                  onConfirm: () => Navigator.pop(ctx),
                ),
        ),
      );
    }

    _busy(true);
    try {
      check();
      final name = review.name as String;
      final versions = await _inspect(file);
      if (!mounted) return;
      final original = versions.current;
      final c = context.appearance.color;
      Widget info(String label, FileVersion v, {bool active = false}) => Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            label,
            maxLines: 2,
            overflow: TextOverflow.ellipsis,
            style: TextStyle(
              fontSize: 14,
              fontWeight: FontWeight.w600,
              color: c(active ? VectorColor.accent : VectorColor.text1),
            ),
          ),
          const SizedBox(height: 3),
          Tooltip(
            message: v.hash,
            child: Text(
              '${v.size} Б  ·  SHA-256 ${v.hash.substring(0, 12)}…',
              style: TextStyle(fontSize: 12.5, color: c(VectorColor.text2)),
            ),
          ),
        ],
      );
      final line = Divider(height: 24, color: c(VectorColor.stroke2));
      final choice = await dialog<int>(
        (ctx) => VectorDialog(
          title: const Text('Версии файла'),
          contentWidth: 482,
          cancelLabel: 'Закрыть',
          confirmLabel: 'Выбрать замену',
          onConfirm: () => Navigator.pop(ctx, -1),
          content: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              info(name, original, active: true),
              const SizedBox(height: 4),
              Text('Текущая  ·  ${_stamp(original.at)}'),
              line,
              if (versions.past.isEmpty)
                const Text('Предыдущих версий пока нет.')
              else
                for (final (i, v) in versions.past.indexed)
                  Padding(
                    padding: const EdgeInsets.only(bottom: 10),
                    child: Row(
                      children: [
                        Expanded(child: info(_stamp(v.at), v)),
                        TextButton(
                          style: vectorActionStyle(
                            appearance: context.appearance,
                          ),
                          onPressed: () => Navigator.pop(ctx, i),
                          child: const Text('Посмотреть'),
                        ),
                      ],
                    ),
                  ),
              line,
              Text(
                'До 4 версий и 4 МиБ истории на файл. Только на этом устройстве, без экспорта. Для замены выберите .${name.split('.').last} до 2 МиБ.',
                style: TextStyle(color: c(VectorColor.text2), fontSize: 13),
              ),
            ],
          ),
        ),
      );
      if (choice == null || !mounted) return;
      check();
      final restore = choice >= 0;
      final FileVersion next;
      String? pickedName;
      if (restore) {
        next = versions.past[choice];
      } else {
        final path = widget.pickReplacement != null
            ? await widget.pickReplacement!()
            : (await openFile(
                acceptedTypeGroups: [
                  XTypeGroup(
                    label: 'Замена',
                    extensions: [name.split('.').last.toLowerCase()],
                  ),
                ],
              ))?.path;
        if (path == null || !mounted) return;
        check();
        pickedName = File(path).uri.pathSegments.last;
        next = await _read(path, name);
      }
      check();
      if (original.same(next)) {
        notify('Содержимое совпадает. Новая версия не нужна.');
        return;
      }
      final kept = versions.retained(next);
      final dropped = versions.past
          .where((v) => !v.same(next) && !kept.contains(v))
          .length;
      final yes = await dialog<bool>(
        (ctx) => VectorDialog(
          title: Text(
            restore ? 'Восстановить версию?' : 'Заменить содержимое?',
          ),
          contentWidth: 482,
          confirmLabel: restore ? 'Восстановить' : 'Заменить',
          onConfirm: () => Navigator.pop(ctx, true),
          content: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              info('Сейчас · $name', original),
              line,
              info(
                restore
                    ? 'Версия от ${_stamp(next.at)}'
                    : 'Выбрано · $pickedName',
                next,
                active: true,
              ),
              if (next.excerpt case final String text)
                Container(
                  width: double.infinity,
                  margin: const EdgeInsets.only(top: 12),
                  padding: const EdgeInsets.all(12),
                  color: c(VectorColor.bg1),
                  child: Text(
                    text.isEmpty ? 'Пустой файл' : text,
                    maxLines: 6,
                    overflow: TextOverflow.ellipsis,
                  ),
                ),
              line,
              const Text(
                'Имя и ссылки сохранятся. Текущее содержимое останется в истории.',
              ),
              if (dropped > 0)
                Text(
                  'Из-за лимита уйдут самые старые версии ($dropped).',
                  style: TextStyle(color: c(VectorColor.accent)),
                ),
            ],
          ),
        ),
      );
      if (yes != true || !mounted) return;
      check();
      await _space(store.directory.path, next.data.length);
      check();
      late VoidCallback rollback;
      final ok = await widget.commit(() {
        rollback = review.apply(store.document.data, versions, next);
      }, () => rollback());
      if (!mounted) return;
      if (!ok) {
        notify(
          'Запись не удалась. Проверьте место на диске и права. Прежняя версия сохранена.',
        );
      } else if (identical(widget.project, review.project)) {
        notify(
          restore
              ? 'Версия восстановлена'
              : 'Файл заменён. Имя и ссылки сохранены.',
        );
      }
    } on FormatException catch (e) {
      notify(e.message);
    } catch (_) {
      notify('Не удалось проверить файл. Проверьте формат и доступ.');
    } finally {
      _busy(false);
    }
  }
}
