part of 'project_notes.dart';

extension _LabImport on _ProjectNotesState {
  void _draftChecklist(String body, int line) {
    final offset = _startOfLine(body, line);
    if (offset < 0) return;
    final newline = body.indexOf('\n', offset);
    final raw = body
        .substring(offset, newline < 0 ? body.length : newline)
        .trimRight();
    final marker = RegExp(r'^\s*[-*+]\s+\[ \]\s+').firstMatch(raw);
    if (marker != null && marker.end < raw.length) {
      _reviewSelection(body, offset + marker.end, offset + raw.length);
    }
  }

  Future<void> _importMarkdown() async {
    final store = widget.store;
    if (_importing || store == null || editing || section != 0) return;
    final destination = ImportDestination(
      store.document.data,
      widget.project,
      folder,
    );
    bool available() =>
        mounted &&
        identical(widget.project, destination.project) &&
        destination.available(store.document.data);
    if (!available()) {
      _notify('Нет доступа к проекту или папке');
      return;
    }
    _importing = true;
    try {
      final paths = await (widget.pickMarkdown ?? _pickMarkdown)();
      if (paths.isEmpty || !mounted) return;
      if (paths.length > maxMarkdownFiles) {
        _notify('Выберите до 100 файлов Markdown');
        return;
      }
      if (!available() || editing) {
        _notify('Проект изменился. Выберите файлы заново.');
        return;
      }
      final location = [
        destination.project['title'],
        if (destination.folder == null) 'Материалы',
        for (final f in _parents({'folderId': destination.folder})) f['name'],
      ].join('   /   ');
      final result = await showVectorDialog<List<JsonObject>>(
        context: context,
        builder: (_) => _MarkdownReview(
          changes: store.changes,
          available: available,
          location: location,
          paths: paths,
          previous: destination.previous,
          save: (entries) async {
            if (!available() ||
                !destination.unchanged(store.document.data) ||
                editing) {
              return null;
            }
            final created = createImportedNotes(
              entries,
              destination.folder,
              _nextOrder(destination.folder),
              () => newEntityId('n'),
            );
            if (created.isEmpty) return null;
            late VoidCallback undo;
            final ok = await widget.commit(() {
              undo = destination.append(store.document.data, created);
            }, () => undo());
            return ok ? created : <JsonObject>[];
          },
        ),
      );
      if (result == null || !available()) return;
      _refresh(() {
        _drawer = false;
        searchCtrl.clear();
      });
      widget.select(result.first['id']);
      _notify(
        'Добавлено заметок: ${result.length} из ${paths.length}. Задачи не создавались.',
      );
    } on Exception {
      _notify('Не удалось открыть выбранные файлы.');
    } finally {
      _importing = false;
    }
  }
}

Future<List<String>> _pickMarkdown() async {
  final files = await openFiles(
    acceptedTypeGroups: const [
      XTypeGroup(label: 'Markdown', extensions: ['md']),
    ],
  );
  return files.map((f) => f.path).toList();
}

class _MarkdownReview extends StatefulWidget {
  const _MarkdownReview({
    required this.changes,
    required this.available,
    required this.location,
    required this.paths,
    required this.previous,
    required this.save,
  });
  final Stream<void> changes;
  final bool Function() available;
  final String location;
  final List<String> paths;
  final List<JsonObject> previous;
  final Future<List<JsonObject>?> Function(List<MarkdownEntry>) save;
  @override
  State<_MarkdownReview> createState() => _MarkdownReviewState();
}

class _MarkdownReviewState extends State<_MarkdownReview> {
  Color color(VectorColor role) => context.appearance.color(role);
  late final _review = reviewMarkdown(widget.paths, widget.previous);
  int index = 0;
  bool compare = false, saving = false;
  String? failure;

  Future<void> _save(List<MarkdownEntry> rows) async {
    if (saving || !widget.available()) return;
    setState(() {
      saving = true;
      failure = null;
    });
    final result = await widget.save(rows);
    if (!mounted) return;
    if (result != null && result.isNotEmpty) {
      Navigator.pop(context, result);
      return;
    }
    setState(() {
      saving = false;
      failure = result == null
          ? 'Назначение изменилось. Повторите выбор файлов.'
          : 'Запись не удалась. Пакет отменён, можно повторить.';
    });
  }

  @override
  Widget build(BuildContext context) => StreamBuilder<void>(
    stream: widget.changes,
    builder: (_, _) => FutureBuilder<List<MarkdownEntry>>(
      future: _review,
      builder: (context, snapshot) {
        final rows = snapshot.data ?? const <MarkdownEntry>[];
        final count = rows.where((e) => e.selected).length;
        final blocked = !widget.available()
            ? 'Нет доступа к проекту или папке'
            : snapshot.hasError
            ? 'Не удалось прочитать пакет'
            : null;
        if (saving) {
          return PopScope(
            canPop: false,
            child: Center(
              child: Material(
                color: color(VectorColor.bg2),
                child: const Padding(
                  padding: EdgeInsets.all(24),
                  child: Text('Сохранение заметок…'),
                ),
              ),
            ),
          );
        }
        return CallbackShortcuts(
          bindings: {
            const SingleActivator(LogicalKeyboardKey.enter, control: true): () {
              if (blocked == null && count > 0) _save(rows);
            },
          },
          child: VectorDialog(
            title: const Text('Импорт Markdown'),
            contentWidth: 820,
            confirmLabel: 'Создать заметки · $count',
            onConfirm: blocked != null || count == 0 ? null : () => _save(rows),
            content: blocked != null
                ? Text(blocked)
                : rows.isEmpty
                ? const Text('Проверка выбранных файлов…')
                : _panel(context, rows),
          ),
        );
      },
    ),
  );

  Widget _panel(BuildContext context, List<MarkdownEntry> rows) {
    final entry = rows[index];
    final skipped = rows.where((e) => !e.allowed).length;
    final review = rows
        .where((e) => e.allowed && (e.warning != null || e.previous != null))
        .length;
    return SizedBox(
      height: (MediaQuery.sizeOf(context).height - 216)
          .clamp(280, 510)
          .toDouble(),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Row(
            children: [
              VectorIcon(
                Icons.folder_outlined,
                size: 16,
                color: color(VectorColor.accent),
              ),
              const SizedBox(width: 8),
              Expanded(
                child: Tooltip(
                  message: widget.location,
                  child: Text(
                    widget.location,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: const TextStyle(fontWeight: FontWeight.w600),
                  ),
                ),
              ),
            ],
          ),
          const SizedBox(height: 12),
          Expanded(
            child: DecoratedBox(
              decoration: BoxDecoration(
                border: Border.all(color: color(VectorColor.stroke2)),
                borderRadius: BorderRadius.circular(5),
              ),
              child: Row(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  Expanded(
                    flex: 4,
                    child: ListView.builder(
                      primary: false,
                      itemCount: rows.length,
                      itemExtent: 61,
                      itemBuilder: (_, i) => _row(rows[i], i),
                    ),
                  ),
                  VerticalDivider(width: 1, color: color(VectorColor.stroke2)),
                  Expanded(flex: 6, child: _preview(entry)),
                ],
              ),
            ),
          ),
          const SizedBox(height: 10),
          Text(
            failure ??
                'Файлов: ${rows.length}     Совпадений и изменений: $review     Исключено: $skipped',
            style: TextStyle(
              fontSize: 12.5,
              color: color(
                failure == null ? VectorColor.text2 : VectorColor.danger,
              ),
            ),
          ),
        ],
      ),
    );
  }

  void _focus(int i) {
    if (index != i) compare = false;
    index = i;
  }

  String _size(int n) => n < 1024
      ? '$n Б'
      : '${(n / 1024).toStringAsFixed(1).replaceFirst('.', ',')} КиБ';

  Widget _row(MarkdownEntry e, int i) {
    return Material(
      color: color(i == index ? VectorColor.active : VectorColor.bg2),
      child: InkWell(
        autofocus: i == 0,
        focusColor: color(VectorColor.accentSoft),
        onTap: () => setState(() => _focus(i)),
        child: Row(
          children: [
            Checkbox(
              value: e.selected,
              activeColor: color(VectorColor.accent),
              checkColor: color(VectorColor.onAccent),
              semanticLabel: 'Добавить ${e.filename}',
              onChanged: e.allowed
                  ? (v) => setState(() {
                      _focus(i);
                      e.selected = v == true;
                    })
                  : null,
            ),
            Expanded(
              child: Column(
                mainAxisAlignment: MainAxisAlignment.center,
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Tooltip(
                    message: e.path,
                    child: Text(
                      e.filename,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: TextStyle(
                        fontSize: 13.5,
                        fontWeight: FontWeight.w600,
                        color: color(
                          i == index ? VectorColor.accent : VectorColor.text1,
                        ),
                      ),
                    ),
                  ),
                  const SizedBox(height: 3),
                  Text(
                    [
                      if (e.bytes != null) _size(e.bytes!),
                      e.status,
                    ].join(' · '),
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: TextStyle(
                      fontSize: 12,
                      color: color(
                        e.error != null
                            ? VectorColor.danger
                            : e.warning != null || e.previous != null
                            ? VectorColor.warn
                            : VectorColor.text2,
                      ),
                    ),
                  ),
                ],
              ),
            ),
            const SizedBox(width: 8),
          ],
        ),
      ),
    );
  }

  Widget _preview(MarkdownEntry e) {
    final unresolved = e.unresolved.toList();
    final connected = e.references.length - unresolved.length;
    final previous = e.previous;
    final body = compare ? (previous?['body']?.toString() ?? '') : e.body;
    return Padding(
      padding: const EdgeInsets.fromLTRB(14, 10, 12, 10),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Tooltip(
            message: e.path,
            child: Text(
              '${e.directory}  /  ${e.filename}',
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: const TextStyle(fontWeight: FontWeight.w600, fontSize: 15),
            ),
          ),
          if (previous != null) ...[
            Text(
              'Создастся отдельная версия. Исходная заметка сохранится.',
              style: TextStyle(color: color(VectorColor.warn), fontSize: 12),
            ),
            Align(
              alignment: Alignment.centerLeft,
              child: TextButton(
                style: vectorActionStyle(appearance: context.appearance),
                onPressed: () => setState(() => compare = !compare),
                child: Text(compare ? 'Показать файл' : 'Сравнить с заметкой'),
              ),
            ),
            if (compare)
              Text(
                'В проекте · ${previous['title']}',
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
              ),
          ] else if (e.error != null || e.replayId != null || e.warning != null)
            Text(e.status, style: TextStyle(color: color(VectorColor.warn))),
          const SizedBox(height: 8),
          Expanded(
            child: RepaintBoundary(
              child: _SourcePreview(
                key: ValueKey((index, compare)),
                text: body,
              ),
            ),
          ),
          if (!compare && (e.references.isNotEmpty || e.truncated)) ...[
            Divider(color: color(VectorColor.stroke2)),
            Text(
              'Ссылок: $connected    Останутся текстом: ${unresolved.length}${e.truncated ? '+' : ''}',
              style: TextStyle(fontSize: 12.5, color: color(VectorColor.text2)),
            ),
            if (unresolved.isNotEmpty || e.truncated)
              ConstrainedBox(
                constraints: const BoxConstraints(maxHeight: 62),
                child: ListView.builder(
                  primary: false,
                  shrinkWrap: true,
                  itemCount: unresolved.length + (e.truncated ? 1 : 0),
                  itemBuilder: (_, i) => Text(
                    i == unresolved.length
                        ? 'Остальные ссылки сверх 512 сохранены текстом'
                        : '${unresolved[i]}  ·  ${e.reason(unresolved[i])}',
                    maxLines: 2,
                    overflow: TextOverflow.ellipsis,
                    style: TextStyle(
                      fontSize: 12,
                      color: color(VectorColor.warn),
                    ),
                  ),
                ),
              ),
          ],
        ],
      ),
    );
  }
}

/// Plain text only. Bound the text laid out for a single preview row,
/// including documents with one very long line.
class _SourcePreview extends StatelessWidget {
  const _SourcePreview({super.key, required this.text});
  final String text;
  @override
  Widget build(BuildContext context) {
    const chunk = 512;
    int boundary(int index) {
      final end = math.min(index * chunk, text.length);
      if (end > 0 && end < text.length) {
        final line = text.substring(end - 160, end).lastIndexOf('\n');
        if (line >= 0) return end - 160 + line + 1;
      }
      return end > 0 &&
              end < text.length &&
              (text.codeUnitAt(end) & 0xfc00) == 0xdc00
          ? end + 1
          : end;
    }

    return ListView.builder(
      primary: false,
      itemCount: (text.length / chunk).ceil(),
      itemBuilder: (_, i) => Text(
        text
            .substring(boundary(i), boundary(i + 1))
            .replaceFirst(RegExp(r'\r?\n$'), ''),
        style: TextStyle(
          color: context.appearance.color(VectorColor.text2),
          fontSize: 13,
          height: 1.48,
        ),
      ),
    );
  }
}
