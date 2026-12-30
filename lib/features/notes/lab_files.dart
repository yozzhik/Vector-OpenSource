import 'dart:io';
import 'dart:typed_data';

import 'package:file_selector/file_selector.dart';
import 'package:material_ui/material_ui.dart';

import '../../data/attachment_history.dart';
import '../../data/vector_document.dart';
import '../../data/workspace_store.dart';
import '../../shared/vector_dialog.dart';
import '../../domain/attachments.dart';
import '../../shared/vector_icon.dart';
import '../../shared/vector_palette.dart';
import '../projects/projects.dart';

part 'lab_file_versions.dart';

/// Saves a copy of an attachment with the native save dialog. Returns the
/// chosen path, or null when the dialog was cancelled.
Future<String?> saveAttachmentToDisk(
  JsonObject file, {
  Future<String?> Function(String name)? pickPath,
}) async {
  final name = file['name'].toString().replaceAll(RegExp(r'[\\/:*?"<>|]'), '_');
  final path = pickPath != null
      ? await pickPath(name)
      : (await getSaveLocation(suggestedName: name))?.path;
  if (path == null) return null;
  await XFile.fromData(attachmentBytes(file), name: name).saveTo(path);
  return path;
}

class LabFiles extends StatefulWidget {
  const LabFiles({
    super.key,
    required this.project,
    this.store,
    this.pickReplacement,
    required this.folder,
    required this.nextOrder,
    required this.commit,
  });
  final JsonObject project;
  final WorkspaceStore? store;
  final Future<String?> Function()? pickReplacement;
  final String? folder;
  final int Function() nextOrder;
  final Future<bool> Function(VoidCallback, VoidCallback) commit;
  @override
  State<LabFiles> createState() => _LabFilesState();
}

class _LabFilesState extends State<LabFiles> {
  int view = 0, filter = 0;
  bool busy = false;
  final Set<String> treeClosed = {};
  List<JsonObject> get files =>
      (widget.project['attachments'] as List).cast<JsonObject>();
  void _busy(bool value) {
    if (mounted) setState(() => busy = value);
  }

  void notify(String message) {
    if (mounted) {
      ScaffoldMessenger.of(context)
        ..removeCurrentSnackBar()
        ..showSnackBar(SnackBar(content: Text(message)));
    }
  }

  Future<void> pick() async {
    setState(() => busy = true);
    try {
      final selected = await openFiles();
      if (!mounted || selected.isEmpty) return;
      final added = <JsonObject>[], rejected = <String>[];
      var order = widget.nextOrder();
      final folder = widget.folder;
      for (final file in selected) {
        if (await file.length() > attachmentLimit) {
          rejected.add(file.name);
          continue;
        }
        added.add(
          makeAttachment(
            id: newEntityId('a'),
            name: file.name,
            bytes: await file.readAsBytes(),
            folder: folder,
            order: order,
          ),
        );
        order += 1000;
      }
      if (!mounted) return;
      if (rejected.isNotEmpty) {
        notify('Слишком большие файлы: ${rejected.join(', ')}. Лимит — 2 МБ.');
      }
      if (added.isNotEmpty) {
        final list = files;
        final ok = await widget.commit(
          () => list.addAll(added),
          () => list.removeWhere(added.contains),
        );
        if (ok && mounted) {
          setState(() => filter = 0);
          notify('Прикреплено файлов: ${added.length}');
        }
      }
    } catch (e) {
      notify('Не удалось прочитать файл');
    } finally {
      if (mounted) setState(() => busy = false);
    }
  }

  Future<void> save(JsonObject file) async {
    try {
      await saveAttachmentToDisk(file);
    } catch (e) {
      notify('Не удалось сохранить файл. $e');
    }
  }

  Future<void> remove(JsonObject file) async {
    final list = files, index = list.indexOf(file);
    if (index < 0) return;
    final ok = await widget.commit(
      () => list.removeAt(index),
      () => list.insert(index.clamp(0, list.length), file),
    );
    if (!ok || !mounted) return;
    ScaffoldMessenger.of(context)
      ..removeCurrentSnackBar()
      ..showSnackBar(
        SnackBar(
          content: const Text('Файл удалён'),
          action: SnackBarAction(
            label: 'Отменить',
            onPressed: () {
              if (list.contains(file)) return;
              widget.commit(
                () => list.insert(index.clamp(0, list.length), file),
                () => list.remove(file),
              );
            },
          ),
        ),
      );
  }

  Future<void> preview(JsonObject file) async {
    final bytes = _bytes(file);
    if (bytes == null) return;
    await showDialog<void>(
      context: context,
      builder: (ctx) => Dialog(
        backgroundColor: context.appearance.color(VectorColor.bg2),
        child: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 920, maxHeight: 720),
          child: Padding(
            padding: const EdgeInsets.all(12),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                Row(
                  children: [
                    Expanded(
                      child: Text(
                        file['name'].toString(),
                        overflow: TextOverflow.ellipsis,
                      ),
                    ),
                    IconButton(
                      tooltip: 'Закрыть',
                      icon: const VectorIcon(Icons.close, size: 16),
                      onPressed: () => Navigator.pop(ctx),
                    ),
                  ],
                ),
                const SizedBox(height: 8),
                Flexible(
                  child: InteractiveViewer(
                    child: Image.memory(bytes, fit: BoxFit.contain),
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }

  Uint8List? _bytes(JsonObject file) {
    if (!(file['type'] ?? '').toString().startsWith('image/')) return null;
    try {
      return attachmentBytes(file);
    } on FormatException {
      return null;
    }
  }

  Widget thumb(JsonObject file) {
    final fallback = VectorIcon(
      Icons.insert_drive_file_outlined,
      size: 22,
      color: context.appearance.color(VectorColor.text3),
    );
    final bytes = _bytes(file);
    if (bytes == null) return fallback;
    // Keep the thumbnail box filled before and after the image is decoded,
    // so the preview target does not shrink to zero while loading.
    return SizedBox.expand(
      child: Image.memory(
        bytes,
        cacheWidth: 128,
        fit: BoxFit.cover,
        errorBuilder: (_, _, _) => Center(child: fallback),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final color = context.appearance.color;
    final notes = (widget.project['notes'] as List).cast<JsonObject>();
    final items = files
        .where(
          (f) => switch (filter) {
            1 => f['ownerId'] == 'me',
            2 => linkedFile(f, notes),
            3 => f['starred'] == true,
            _ => true,
          },
        )
        .toList();
    Widget button(String text, bool active, VoidCallback action) => TextButton(
      style: TextButton.styleFrom(
        backgroundColor: active
            ? color(VectorColor.accent)
            : Colors.transparent,
        foregroundColor: color(
          active ? VectorColor.onAccent : VectorColor.text2,
        ),
        textStyle: const TextStyle(
          fontFamily: 'Segoe UI',
          fontSize: 12.5,
          fontWeight: FontWeight.w600,
        ),
        padding: const EdgeInsets.symmetric(horizontal: 10),
        minimumSize: const Size(0, 27),
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(8)),
        tapTargetSize: MaterialTapTargetSize.shrinkWrap,
      ),
      onPressed: action,
      child: Text(text),
    );
    Widget card(JsonObject file, {bool compact = false}) {
      final size = file['size'] as num? ?? 0;
      final label = size < 1024
          ? '$size Б'
          : size < 1048576
          ? '${(size / 1024).round()} КБ'
          : '${(size / 1048576).toStringAsFixed(1)} МБ';
      final star = file['starred'];
      final image = _bytes(file) != null;
      final thumbSize = compact ? 36.0 : 48.0;
      final face = Container(
        decoration: BoxDecoration(
          color: color(VectorColor.bg2),
          border: Border.all(color: color(VectorColor.stroke1)),
          borderRadius: BorderRadius.circular(10),
        ),
        child: Row(
          children: [
            Expanded(
              child: Padding(
                padding: const EdgeInsets.fromLTRB(10, 10, 0, 10),
                child: Row(
                  children: [
                    GestureDetector(
                      onTap: () => image ? preview(file) : save(file),
                      child: MouseRegion(
                        cursor: image
                            ? SystemMouseCursors.click
                            : SystemMouseCursors.basic,
                        child: Container(
                          width: thumbSize,
                          height: thumbSize,
                          clipBehavior: Clip.antiAlias,
                          decoration: BoxDecoration(
                            color: color(VectorColor.bg3),
                            borderRadius: BorderRadius.circular(8),
                            border: image
                                ? null
                                : Border.all(color: color(VectorColor.stroke2)),
                          ),
                          child: Center(child: thumb(file)),
                        ),
                      ),
                    ),
                    const SizedBox(width: 10),
                    Expanded(
                      child: Column(
                        mainAxisSize: MainAxisSize.min,
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          GestureDetector(
                            onTap: () => save(file),
                            child: MouseRegion(
                              cursor: SystemMouseCursors.click,
                              child: Text(
                                file['name'].toString(),
                                maxLines: 1,
                                overflow: TextOverflow.ellipsis,
                                style: TextStyle(
                                  fontSize: 13,
                                  color: color(VectorColor.text1),
                                ),
                              ),
                            ),
                          ),
                          const SizedBox(height: 4),
                          Text(
                            "$label · ${file['type'] == null || (file['type'] as String).isEmpty ? 'файл' : file['type']}",
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: TextStyle(
                              fontSize: 11.5,
                              color: color(VectorColor.text4),
                            ),
                          ),
                        ],
                      ),
                    ),
                  ],
                ),
              ),
            ),
            if (widget.store != null &&
                Platform.isWindows &&
                file['ownerId'] == 'me')
              IconButton(
                tooltip: 'Версии и замена файла',
                padding: EdgeInsets.zero,
                constraints: const BoxConstraints.tightFor(
                  width: 32,
                  height: 32,
                ),
                onPressed: busy ? null : () => _versions(file),
                icon: VectorIcon(
                  Icons.history,
                  size: 18,
                  color: color(
                    file[AttachmentReview.field] is List
                        ? VectorColor.accent
                        : VectorColor.text2,
                  ),
                ),
              ),
            IconButton(
              tooltip: 'Удалить файл',
              padding: EdgeInsets.zero,
              constraints: const BoxConstraints.tightFor(width: 28, height: 28),
              onPressed: busy ? null : () => remove(file),
              icon: VectorIcon(
                Icons.delete_outline,
                size: 14,
                color: color(VectorColor.text3),
              ),
            ),
          ],
        ),
      );
      final starButton = Tooltip(
        message: 'Избранное',
        child: InkWell(
          borderRadius: BorderRadius.circular(6),
          onTap: () => widget.commit(
            () => file['starred'] = star != true,
            () => file['starred'] = star,
          ),
          child: SizedBox(
            width: 28,
            height: 28,
            child: Center(
              child: Text(
                star == true ? '★' : '☆',
                style: TextStyle(
                  fontSize: 16,
                  color: star == true
                      ? color(VectorColor.accent)
                      : color(VectorColor.text3),
                ),
              ),
            ),
          ),
        ),
      );
      return Row(
        crossAxisAlignment: view == 0
            ? CrossAxisAlignment.stretch
            : CrossAxisAlignment.center,
        children: [
          Expanded(child: face),
          const SizedBox(width: 4),
          starButton,
        ],
      );
    }

    final folders = (widget.project['labFolders'] as List).cast<JsonObject>();
    final folderIds = {for (final f in folders) f['id']};
    final seen = <String>{};
    List<Widget> branch(String? parent) {
      final result = <Widget>[];
      for (final f in folders) {
        final pid = folderIds.contains(f['parentId']) ? f['parentId'] : null;
        if (pid != parent || !seen.add(f['id'] as String)) continue;
        final id = f['id'] as String;
        final closed = treeClosed.contains(id);
        result.add(
          Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              InkWell(
                onTap: () => setState(() {
                  if (closed) {
                    treeClosed.remove(id);
                  } else {
                    treeClosed.add(id);
                  }
                }),
                child: Padding(
                  padding: const EdgeInsets.symmetric(
                    horizontal: 4,
                    vertical: 6,
                  ),
                  child: Row(
                    children: [
                      VectorIcon(
                        closed ? Icons.arrow_right : Icons.arrow_drop_down,
                        size: 18,
                        color: color(VectorColor.text3),
                      ),
                      Text(
                        f['name']?.toString() ?? '',
                        style: TextStyle(
                          fontSize: 13,
                          color: color(VectorColor.text2),
                        ),
                      ),
                    ],
                  ),
                ),
              ),
              if (!closed)
                Container(
                  padding: const EdgeInsets.only(left: 16),
                  decoration: BoxDecoration(
                    border: Border(
                      left: BorderSide(color: color(VectorColor.stroke1)),
                    ),
                  ),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: branch(id),
                  ),
                ),
            ],
          ),
        );
      }
      for (final f in items) {
        final fid = folderIds.contains(f['folderId']) ? f['folderId'] : null;
        if (fid != parent) continue;
        result.add(
          Padding(
            padding: const EdgeInsets.only(bottom: 8),
            child: card(f, compact: true),
          ),
        );
      }
      return result;
    }

    // Files that point to a missing folder are still shown at the root.
    final orphan = items
        .where(
          (f) => f['folderId'] != null && !folderIds.contains(f['folderId']),
        )
        .toList();
    final children = [
      ...branch(null),
      for (final f in orphan)
        Padding(
          padding: const EdgeInsets.only(bottom: 8),
          child: card(f, compact: true),
        ),
    ];

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Row(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Expanded(
              child: Text(
                'Файлы проекта · ${items.length}',
                style: TextStyle(
                  fontWeight: FontWeight.w600,
                  fontSize: 20,
                  color: color(VectorColor.text1),
                ),
              ),
            ),
            TextButton.icon(
              style: TextButton.styleFrom(
                backgroundColor: color(VectorColor.bg3),
                foregroundColor: color(VectorColor.text1),
                side: BorderSide(color: color(VectorColor.stroke3)),
                shape: RoundedRectangleBorder(
                  borderRadius: BorderRadius.circular(8),
                ),
                minimumSize: const Size(0, 27),
                padding: const EdgeInsets.symmetric(horizontal: 10),
                textStyle: const TextStyle(
                  fontFamily: 'Segoe UI',
                  fontSize: 12.5,
                  fontWeight: FontWeight.w600,
                ),
                tapTargetSize: MaterialTapTargetSize.shrinkWrap,
              ),
              onPressed: busy ? null : pick,
              icon: const VectorIcon(Icons.upload, size: 14),
              label: const Text('Прикрепить'),
            ),
          ],
        ),
        const SizedBox(height: 14),
        LayoutBuilder(
          builder: (context, constraints) {
            final filters = [
              for (final (i, text) in [
                'Все',
                'Мои',
                'Вложения заметок',
                'Избранное',
              ].indexed)
                Padding(
                  padding: const EdgeInsets.only(right: 4),
                  child: button(
                    text,
                    i == filter,
                    () => setState(() => filter = i),
                  ),
                ),
            ];
            final views = [
              for (final (i, text) in ['Миниатюры', 'Список', 'Дерево'].indexed)
                Padding(
                  padding: const EdgeInsets.only(left: 4),
                  child: button(
                    text,
                    i == view,
                    () => setState(() => view = i),
                  ),
                ),
            ];
            return Wrap(
              alignment: WrapAlignment.spaceBetween,
              runSpacing: 6,
              children: [
                Wrap(runSpacing: 6, children: filters),
                Wrap(runSpacing: 6, children: views),
              ],
            );
          },
        ),
        const SizedBox(height: 14),
        Expanded(
          child: items.isEmpty
              ? Align(
                  alignment: Alignment.topLeft,
                  child: Padding(
                    padding: const EdgeInsets.symmetric(vertical: 8),
                    child: Text(
                      'Нет файлов в этом представлении',
                      style: TextStyle(
                        fontSize: 13,
                        color: color(VectorColor.text3),
                      ),
                    ),
                  ),
                )
              : switch (view) {
                  0 => GridView.builder(
                    padding: EdgeInsets.zero,
                    gridDelegate:
                        const SliverGridDelegateWithMaxCrossAxisExtent(
                          maxCrossAxisExtent: 410,
                          mainAxisExtent: 86,
                          crossAxisSpacing: 10,
                          mainAxisSpacing: 10,
                        ),
                    itemCount: items.length,
                    itemBuilder: (_, i) => card(items[i]),
                  ),
                  1 => ListView.separated(
                    padding: EdgeInsets.zero,
                    itemCount: items.length,
                    separatorBuilder: (_, _) => const SizedBox(height: 8),
                    itemBuilder: (_, i) => card(items[i], compact: true),
                  ),
                  _ => ListView(children: children),
                },
        ),
      ],
    );
  }
}
