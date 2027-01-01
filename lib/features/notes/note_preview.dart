import 'dart:convert';
import 'dart:typed_data';

import 'package:vector/shared/vector_icon.dart';
import 'package:material_ui/material_ui.dart';

import '../../shared/vector_dialog.dart';
import '../../shared/vector_palette.dart';
import '../../shared/quote_menu.dart';
import '../../data/vector_document.dart';
import '../../domain/note_links.dart';
import '../../domain/attachments.dart' show hasAttachmentData;
import '../../domain/note_markdown.dart';

final _imageCache = <String, Uint8List?>{};

/// Global pointer position of the last link press, used to anchor context
/// menus for unresolved links.
Offset lastLabTapPosition = Offset.zero;

bool _isImageData(Object? data) =>
    data is String &&
    RegExp(r'^data:image/(?:png|jpeg|jpg|gif|webp);base64,[A-Za-z0-9+/=]+$')
        .hasMatch(data);

Uint8List? _imageFor(JsonObject file) {
  final data = file['data'];
  if (!_isImageData(data)) return null;
  final key = '${file['id']}\n${file['data']}';
  if (_imageCache.containsKey(key)) return _imageCache[key];
  try {
    final raw = data as String;
    final bytes = base64Decode(raw.substring(raw.indexOf(',') + 1));
    if (_imageCache.length > 24) _imageCache.clear();
    return _imageCache[key] = bytes;
  } on FormatException {
    _imageCache[key] = null;
    return null;
  }
}

JsonObject? _attachmentNamed(JsonObject? project, String name) {
  if (project == null) return null;
  final file = (project['attachments'] as List? ?? const [])
      .whereType<JsonObject>()
      .where((f) => f['name'] == name)
      .singleOrNull;
  return file != null &&
          file['hidden'] != true &&
          file['archived'] != true &&
          _isImageData(file['data'])
      ? file
      : null;
}

typedef ReadQuote = void Function(
  int line,
  String visible,
  TextSelection selection,
);

class NotePreview extends StatelessWidget {
  const NotePreview(
    this.body, {
    super.key,
    this.project,
    this.links,
    this.onOpen,
    this.onNewLink,
    this.header,
    this.bindings,
    this.onChecklist,
    this.onBlockPointerDown,
    this.startLine,
    this.markStart = false,
    this.footer,
    this.onQuote,
    this.padding = const EdgeInsets.symmetric(horizontal: 32, vertical: 12),
  });
  final int? startLine;
  final bool markStart;
  final String body;
  final JsonObject? project;
  final NoteLinks? links;
  final ValueChanged<LabTarget>? onOpen;
  final ValueChanged<String>? onNewLink;
  final Widget? header;
  final Map<String, String>? bindings;
  final ValueChanged<int>? onChecklist;
  final ValueChanged<PointerDownEvent>? onBlockPointerDown;
  final Widget? footer;
  final ReadQuote? onQuote;
  final EdgeInsets padding;
  @override
  Widget build(BuildContext context) {
    final blocks = parseNote(body, bindings: bindings).toList();
    // Keep the title, Markdown and backlinks in one scrollable. Only
    // paragraphs near the viewport need a selectable text renderer.
    final offset = header == null ? 0 : 1;
    // Offscreen paragraphs above the viewport can reflow on resize.
    // Recompute their offsets at the new width before restoring the saved
    // pixel position. The enclosing note owns the PageStorageKey.
    final count = offset + blocks.length + (footer == null ? 0 : 1);
    Widget rowBuilder(BuildContext context, int row) {
      final i = row - offset;
      if (i < 0) return header!;
      if (i == blocks.length) return footer!;
      final block = LabBlockView(
        // SelectableText has its own scroll position. Newly mounted
        // paragraphs must not overwrite the reader's saved offset.
        key: PageStorageKey<int>(i),
        block: blocks[i],
        onQuote: onQuote,
        index: i,
        project: project,
        links: links,
        onOpen: onOpen,
        onNewLink: onNewLink,
      );
      final Widget paragraph = markStart && blocks[i].line == startLine
          ? DecoratedBox(
              key: const ValueKey('linked-paragraph'),
              decoration: BoxDecoration(
                color: context.appearance.color(VectorColor.accentSoft),
                borderRadius: BorderRadius.circular(4),
              ),
              child: block,
            )
          : block;
      final content = onBlockPointerDown == null
          ? paragraph
          : Listener(onPointerDown: onBlockPointerDown, child: paragraph);
      if (onChecklist != null &&
          blocks[i].kind == BlockKind.checklist &&
          !blocks[i].checked &&
          blocks[i].spans.isNotEmpty) {
        return Row(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Expanded(child: content),
            TextButton(
              style: vectorActionStyle(appearance: context.appearance).copyWith(
                minimumSize: const WidgetStatePropertyAll(Size(64, 26)),
              ),
              onPressed: () => onChecklist!(blocks[i].line),
              child: const Text('В задачу'),
            ),
          ],
        );
      }
      return content;
    }

    final start = startLine == null
        ? -1
        : blocks.indexWhere((b) => b.line == startLine);
    // Anchor the lazy viewport at the requested block. A pixel estimate
    // would drift with wrapping, images, mixed heading sizes and text scale.
    if (start >= 0) {
      const center = ValueKey('reader-section');
      final origin = start + offset;
      return CustomScrollView(
        center: center,
        slivers: [
          SliverList.builder(
            itemCount: origin,
            itemBuilder: (ctx, i) => rowBuilder(ctx, origin - i - 1),
          ),
          SliverList.builder(
            key: center,
            itemCount: count - origin,
            itemBuilder: (ctx, i) => rowBuilder(ctx, origin + i),
          ),
          SliverToBoxAdapter(child: SizedBox(height: padding.bottom)),
        ],
      );
    }
    return LayoutBuilder(
      builder: (_, bounds) => ListView.builder(
        key: ValueKey(bounds.maxWidth),
        padding: padding,
        itemCount: count,
        itemBuilder: rowBuilder,
      ),
    );
  }
}

/// Renders parsed Markdown blocks without a scroll view. Used by Live Preview rows.
class LabMarkdown extends StatelessWidget {
  const LabMarkdown(
    this.body, {
    super.key,
    this.project,
    this.links,
    this.onOpen,
    this.onNewLink,
    this.live = false,
    this.bindings,
    this.literal = false,
  });
  final String body;
  final JsonObject? project;
  final NoteLinks? links;
  final ValueChanged<LabTarget>? onOpen;
  final ValueChanged<String>? onNewLink;
  final bool live;
  final bool literal;
  final Map<String, String>? bindings;
  @override
  Widget build(BuildContext context) {
    final blocks = parseNote(
      body,
      bindings: bindings,
      literal: literal,
    ).toList();
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        for (final (i, b) in blocks.indexed)
          LabBlockView(
            block: b,
            index: i,
            project: project,
            links: links,
            onOpen: onOpen,
            onNewLink: onNewLink,
            live: live,
          ),
      ],
    );
  }
}

class LabBlockView extends StatelessWidget {
  const LabBlockView({
    super.key,
    required this.block,
    this.onQuote,
    required this.index,
    this.project,
    this.links,
    this.onOpen,
    this.onNewLink,
    this.live = false,
  });
  final ReadQuote? onQuote;
  final NoteBlock block;
  final int index;
  final JsonObject? project;
  final NoteLinks? links;
  final ValueChanged<LabTarget>? onOpen;
  final ValueChanged<String>? onNewLink;
  final bool live;

  @override
  Widget build(BuildContext context) {
    final color = context.appearance.color;
    if (block.kind == BlockKind.rule) {
      return Padding(
        padding: const EdgeInsets.symmetric(vertical: 18),
        child: Container(height: 1, color: color(VectorColor.stroke1)),
      );
    }
    final fontSize = switch (block.kind) {
      BlockKind.heading => switch (block.headingLevel) {
        1 => 20.0,
        2 => 17.0,
        3 => 15.0,
        _ => 14.5,
      },
      _ => 14.5,
    };
    final linked = block.spans.any(
      (s) =>
          s.kind == SpanKind.wikiLink && (onOpen != null || onNewLink != null),
    );
    Widget text(double width) => LayoutBuilder(
      builder: (_, constraints) {
        final maxWidth = constraints.maxWidth.isFinite
            ? constraints.maxWidth
            : width;
        final span = TextSpan(
          style: TextStyle(
            fontFamily: 'Segoe UI',
            fontSize: fontSize,
            height: block.kind == BlockKind.heading ? 1.3 : 1.65,
            fontWeight: block.kind == BlockKind.heading
                ? FontWeight.w600
                : FontWeight.normal,
            color: block.kind == BlockKind.heading
                ? color(VectorColor.text1)
                : color(VectorColor.text2),
          ),
          children: [
            for (final s in block.spans) _span(context, s, maxWidth, color),
          ],
        );
        if (live) return Text.rich(span);
        return linked
            ? SelectionArea(child: Text.rich(span))
            : SelectableText.rich(
                span,
                contextMenuBuilder: (context, field) {
                  final action = onQuote;
                  final value = field.textEditingValue;
                  return quoteMenu(
                    field,
                    action == null ||
                            block.spans.any(
                              (s) => s.kind != SpanKind.text || s.bold,
                            )
                        ? null
                        : () => action(block.line, value.text, value.selection),
                  );
                },
              );
      },
    );
    switch (block.kind) {
      case BlockKind.heading:
        return Padding(
          padding: EdgeInsets.only(top: index == 0 ? 0 : 14, bottom: 6),
          child: text(double.infinity),
        );
      case BlockKind.quote:
        return Container(
          margin: const EdgeInsets.symmetric(vertical: 12),
          padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 4),
          decoration: BoxDecoration(
            border: Border(
              left: BorderSide(color: color(VectorColor.accent), width: 2),
            ),
          ),
          child: DefaultTextStyle.merge(
            style: TextStyle(color: color(VectorColor.text3)),
            child: _styledText(text(double.infinity), color(VectorColor.text3)),
          ),
        );
      case BlockKind.bullet:
      case BlockKind.ordered:
      case BlockKind.checklist:
        final marker = switch (block.kind) {
          BlockKind.bullet => '•',
          BlockKind.checklist => '',
          _ => block.marker,
        };
        return Padding(
          padding: const EdgeInsets.symmetric(vertical: 3),
          child: Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              SizedBox(
                width: 22,
                child: Padding(
                  padding: const EdgeInsets.only(top: 3, right: 6),
                  child: block.kind == BlockKind.checklist
                      ? Align(
                          alignment: Alignment.centerRight,
                          child: VectorIcon(
                            block.checked
                                ? Icons.check_box
                                : Icons.check_box_outline_blank,
                            size: 15,
                            color: block.checked
                                ? color(VectorColor.accent)
                                : color(VectorColor.stroke4),
                          ),
                        )
                      : Text(
                          marker,
                          textAlign: TextAlign.right,
                          style: TextStyle(
                            fontSize: 14.5,
                            height: 1.65,
                            color: color(VectorColor.text4),
                          ),
                        ),
                ),
              ),
              Expanded(child: text(double.infinity)),
            ],
          ),
        );
      default:
        return Padding(
          padding: EdgeInsets.symmetric(vertical: live ? 0 : 6),
          child: text(double.infinity),
        );
    }
  }

  Widget _styledText(Widget child, Color color) => DefaultTextStyle.merge(
    style: TextStyle(color: color),
    child: child,
  );

  void _follow(BuildContext context, LabTarget target, String address) {
    // A legacy ID without its project can point to an unrelated object after
    // deletion. Keep a valid foreign destination available by explicit choice.
    if ((target.type == LabTargetType.stage ||
            target.type == LabTargetType.note) &&
        !identical(project, target.project) &&
        address == '${target.type.name}:${target.id}') {
      ScaffoldMessenger.of(context)
        ..removeCurrentSnackBar()
        ..showSnackBar(
          SnackBar(
            content: Text(
              'Совпадение в другом проекте «${target.project['title']}»',
            ),
            action: SnackBarAction(
              label: 'Открыть',
              onPressed: () {
                if (context.mounted && TickerMode.valuesOf(context).enabled) {
                  onOpen?.call(target);
                }
              },
            ),
          ),
        );
      return;
    }
    onOpen?.call(target);
  }

  InlineSpan _span(
    BuildContext context,
    NoteSpan span,
    double maxWidth,
    Color Function(VectorColor) color,
  ) {
    switch (span.kind) {
      case SpanKind.attachment:
        final file = _attachmentNamed(project, span.target ?? span.text);
        final bytes = file == null ? null : _imageFor(file);
        if (bytes == null) {
          return TextSpan(
            text: span.text,
            style: TextStyle(
              color: color(VectorColor.text2),
              fontWeight: span.bold ? FontWeight.w600 : null,
            ),
          );
        }
        return WidgetSpan(
          alignment: PlaceholderAlignment.top,
          child: Padding(
            padding: const EdgeInsets.symmetric(vertical: 4),
            child: ConstrainedBox(
              constraints: BoxConstraints(maxWidth: maxWidth),
              child: Image.memory(
                bytes,
                fit: BoxFit.contain,
                alignment: Alignment.centerLeft,
                errorBuilder: (_, _, _) => Text(span.text),
              ),
            ),
          ),
        );
      case SpanKind.wikiLink:
        final targetName = span.target ?? span.text;
        final target = project == null || links == null
            ? null
            : links!.resolveTarget(project!, targetName);
        final damaged =
            target?.type == LabTargetType.file &&
            !hasAttachmentData(target!.item!);
        final resolved = !damaged && (target != null || links == null);
        final missingFile =
            damaged || !resolved && targetName.startsWith('file:');
        final missing =
            !resolved && (targetName.startsWith('note:') || missingFile);
        final description = missingFile
            ? 'Файл недоступен · Ссылка сохранена'
            : missing
            ? 'Заметка недоступна · Ссылка сохранена'
            : target?.type == LabTargetType.note && target!.title != span.text
            ? target.title
            : '';
        final label = Text(
          missingFile ? '${span.text} · файл недоступен' : span.text,
          style: TextStyle(
            fontFamily: 'Segoe UI',
            fontSize: 14.5,
            height: 1.3,
            fontWeight: span.bold ? FontWeight.w600 : FontWeight.normal,
            color: resolved
                ? color(VectorColor.accent)
                : color(VectorColor.text2),
            decoration: resolved
                ? TextDecoration.none
                : TextDecoration.underline,
            decorationStyle: TextDecorationStyle.dashed,
            decorationColor: color(VectorColor.stroke4),
          ),
        );
        final active = resolved
            ? onOpen != null && target != null
            : !missing && onNewLink != null;
        return WidgetSpan(
          alignment: PlaceholderAlignment.baseline,
          baseline: TextBaseline.alphabetic,
          child: Semantics(
            link: active,
            enabled: active,
            hint: description.isEmpty ? null : description,
            child: Tooltip(
              message: description,
              excludeFromSemantics: true,
              child: MouseRegion(
                cursor: active
                    ? SystemMouseCursors.click
                    : SystemMouseCursors.text,
                child: GestureDetector(
                  onTapDown: (d) => lastLabTapPosition = d.globalPosition,
                  onTap: active
                      ? () => resolved
                            ? _follow(context, target!, targetName)
                            : onNewLink!(targetName)
                      : null,
                  child: Container(
                    padding: const EdgeInsets.symmetric(horizontal: 1),
                    decoration: resolved
                        ? BoxDecoration(
                            border: Border(
                              bottom: BorderSide(
                                color: color(VectorColor.accentLine),
                              ),
                            ),
                          )
                        : null,
                    child: label,
                  ),
                ),
              ),
            ),
          ),
        );
      case SpanKind.code:
        return WidgetSpan(
          alignment: PlaceholderAlignment.middle,
          child: Container(
            padding: const EdgeInsets.symmetric(horizontal: 5, vertical: 1),
            decoration: BoxDecoration(
              color: color(VectorColor.bg3),
              border: Border.all(color: color(VectorColor.stroke2)),
              borderRadius: BorderRadius.circular(6),
            ),
            child: Text(
              span.text,
              style: TextStyle(
                fontFamily: 'Cascadia Mono',
                fontFamilyFallback: const ['Consolas', 'monospace'],
                fontSize: 12.5,
                fontWeight: FontWeight.w500,
                height: 1.4,
                color: color(VectorColor.accent),
              ),
            ),
          ),
        );
      case SpanKind.text:
        return TextSpan(
          text: span.text,
          style: TextStyle(
            color: span.bold ? color(VectorColor.text1) : null,
            fontWeight: span.bold ? FontWeight.w600 : null,
          ),
        );
    }
  }
}
