import 'dart:math' as math;

import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';

import '../../domain/quick_task.dart';
import '../../shared/vector_icon.dart';
import '../../shared/vector_palette.dart';

List<QuickTarget> projectTargets(
  List<Map> people,
  List members,
  List<Map> stages,
  List<Map> groups,
) {
  final ids = members.toSet();
  final names = <String, String>{};
  final targets = <QuickTarget>[];
  void add(List<Map> rows, QuickKind kind) {
    final seen = <String>{}, duplicates = <String>{};
    for (final row in rows) {
      final id = row['id'];
      if (id is String && !seen.add(id)) duplicates.add(id);
    }
    for (final row in rows) {
      final id = row['id'];
      final member = kind == QuickKind.member;
      if (id is! String ||
          id.isEmpty ||
          duplicates.contains(id) ||
          row['hidden'] == true ||
          row['archived'] == true ||
          member && !ids.contains(id)) {
        continue;
      }
      final label = row[member ? 'name' : 'title']?.toString().trim() ?? '';
      if (label.isEmpty) continue;
      if (kind == QuickKind.stage) names[id] = label;
      final stage = kind == QuickKind.group ? row['stageId'] : null;
      if (stage != null && (stage is! String || !names.containsKey(stage))) {
        continue;
      }
      final path = kind == QuickKind.group
          ? "${names[stage] ?? 'Общие'} / $label"
          : label;
      targets.add((
        kind: kind,
        id: id,
        label: label,
        path: path,
        parent: stage,
      ));
    }
  }

  add(people, QuickKind.member);
  add(stages, QuickKind.stage);
  add(groups, QuickKind.group);
  final counts = <String, int>{};
  for (final e in targets) {
    counts.update(e.path, (n) => n + 1, ifAbsent: () => 1);
  }
  return [
    for (final e in targets)
      if (counts[e.path] == 1)
        e
      else
        (
          kind: e.kind,
          id: e.id,
          label: e.label,
          path: '${e.path} · ${e.id}',
          parent: e.parent,
        ),
  ];
}

class ProjectQuickField extends StatefulWidget {
  const ProjectQuickField({
    super.key,
    required this.controller,
    required this.targets,
    required this.submit,
    required this.bindings,
    required this.decoration,
    this.fieldKey,
    this.onEdit,
    this.editorFocus,
    required this.busy,
    this.showButton = false,
  });
  final TextEditingController controller;
  final List<QuickTarget>? Function() targets;
  final QuickBindings bindings;
  final void Function(String, QuickTask) submit;
  final InputDecoration decoration;
  final Key? fieldKey;
  final VoidCallback? onEdit;
  final FocusNode? editorFocus;
  final bool showButton, busy;
  @override
  State<ProjectQuickField> createState() => _ProjectQuickFieldState();
}

class _ProjectQuickFieldState extends State<ProjectQuickField> {
  final overlay = OverlayPortalController();
  final scroll = ScrollController();
  late final focus = widget.editorFocus ?? FocusNode();
  Color color(VectorColor role) => context.appearance.color(role);
  QuickToken? active;
  int index = -1;
  TextEditingController get input => widget.controller;
  static const rowHeight = 38.0;

  @override
  void initState() {
    super.initState();
    focus.onKeyEvent = _key;
    focus.addListener(_refresh);
    input.addListener(_edited);
  }

  void _edited() {
    _refresh();
    widget.onEdit?.call();
  }

  @override
  void dispose() {
    input.removeListener(_edited);
    focus.removeListener(_refresh);
    if (focus.onKeyEvent == _key) focus.onKeyEvent = null;
    if (widget.editorFocus == null) focus.dispose();
    scroll.dispose();
    super.dispose();
  }

  void _hide() {
    active = null;
    if (overlay.isShowing) overlay.hide();
  }

  void _refresh() {
    final value = input.value;
    if (!value.text.contains(RegExp('[@#]'))) widget.bindings.clear();
    if (!focus.hasFocus ||
        !value.selection.isCollapsed ||
        !value.composing.isCollapsed ||
        !value.text.contains(RegExp('[@#]'))) {
      return _hide();
    }
    final offset = value.selection.extentOffset;
    final targets = widget.targets();
    if (targets == null) return _hide();
    final tokens = quickTokens(input.text, targets, widget.bindings).toList();
    widget.bindings.remember(input.text, tokens);
    for (final t in tokens) {
      if (offset > t.start &&
          offset <= t.end &&
          (t.options.isNotEmpty || t.choice == null)) {
        _show(t);
        return;
      }
    }
    _hide();
  }

  void _show(QuickToken t) {
    index = -1;
    active = t;
    if (scroll.hasClients) scroll.jumpTo(0);
    if (!overlay.isShowing) {
      overlay.show();
    } else {
      setState(() {});
    }
  }

  void _warn(String text) {
    _hide();
    ScaffoldMessenger.of(context)
      ..removeCurrentSnackBar()
      ..showSnackBar(SnackBar(content: Text(text)));
  }

  void _submit() {
    if (widget.busy || input.text.trim().isEmpty) return;
    final targets = widget.targets();
    if (targets == null) {
      return _warn('Нет доступа к созданию задачи. Текст остался во вкладке.');
    }
    final tokens = quickTokens(input.text, targets, widget.bindings).toList();
    for (final t in tokens) {
      if (t.needsChoice) {
        focus.requestFocus();
        input.selection = TextSelection.collapsed(offset: t.end);
        _show(t);
        return;
      }
    }
    _hide();
    widget.submit(
      input.text,
      parseQuickTask(input.text, today: DateTime.now(), resolved: tokens),
    );
  }

  void _pick(QuickTarget? entry) {
    final t = active;
    if (t == null) return;
    final targets = widget.targets();
    if (targets == null || entry != null && !targets.contains(entry)) {
      return _warn('Выбор больше недоступен. Проверьте проект.');
    }
    final raw = input.text.substring(t.start, t.end);
    final token = entry == null
        ? '\\$raw'
        : '${raw[0]}[${entry.path.replaceAll("]", "］")}]';
    if (entry != null) widget.bindings.picks[token] = entry;
    final replacement = t.end == input.text.length ? '$token ' : token;
    final next = input.text.replaceRange(t.start, t.end, replacement);
    _hide();
    focus.requestFocus();
    input.value = TextEditingValue(
      text: next,
      selection: TextSelection.collapsed(offset: t.start + replacement.length),
    );
  }

  KeyEventResult _key(FocusNode _, KeyEvent event) {
    final t = active;
    if (t == null ||
        event is KeyUpEvent ||
        !input.value.composing.isCollapsed) {
      return KeyEventResult.ignored;
    }
    final key = event.logicalKey;
    final n = t.options.length;
    if (key == LogicalKeyboardKey.escape) {
      _hide();
    } else if (key == LogicalKeyboardKey.arrowDown ||
        key == LogicalKeyboardKey.arrowUp) {
      final down = key == LogicalKeyboardKey.arrowDown;
      setState(
        () => index = index < 0
            ? (down ? 0 : n)
            : (index + (down ? 1 : -1)) % (n + 1),
      );
      if (scroll.hasClients) {
        final pos = scroll.position;
        final y = index * rowHeight;
        if (y < pos.pixels) scroll.jumpTo(y);
        if (y + rowHeight > pos.pixels + pos.viewportDimension) {
          scroll.jumpTo(y + rowHeight - pos.viewportDimension);
        }
      }
    } else if (key == LogicalKeyboardKey.tab &&
            !HardwareKeyboard.instance.isShiftPressed ||
        key == LogicalKeyboardKey.enter ||
        key == LogicalKeyboardKey.numpadEnter) {
      if (index < 0 && key != LogicalKeyboardKey.tab) {
        _submit();
      } else if (index < 0 && t.choice == null && n > 0) {
        setState(() => index = 0);
      } else if (index == n || n == 0) {
        _pick(null);
      } else {
        _pick(index < 0 ? t.choice : t.options[index]);
      }
    } else {
      return KeyEventResult.ignored;
    }
    return KeyEventResult.handled;
  }

  @override
  Widget build(BuildContext context) => OverlayPortal.overlayChildLayoutBuilder(
    controller: overlay,
    overlayChildBuilder: (context, info) {
      final t = active;
      if (t == null || !focus.hasFocus) return const SizedBox.shrink();
      final current = widget.targets()?.toSet();
      if (current == null || !current.containsAll(t.options)) {
        return const SizedBox.shrink();
      }
      final origin = MatrixUtils.transformPoint(
        info.childPaintTransform,
        Offset.zero,
      );
      final size = info.overlaySize;
      final width = math.min(
        390.0,
        math.min(size.width - 16, math.max(310.0, info.childSize.width)),
      );
      final bottom = origin.dy + info.childSize.height + 4;
      final below =
          size.height - bottom - MediaQuery.viewInsetsOf(context).bottom - 8;
      final up = below < 160 && origin.dy > below;
      final height = math.min(
        rowHeight * (t.options.length + 1),
        math.max(rowHeight, up ? origin.dy - 12 : below),
      );
      return Stack(
        children: [
          Positioned(
            top: up ? origin.dy - height - 4 : bottom,
            left: origin.dx.clamp(8.0, size.width - width - 8),
            width: width,
            height: height,
            child: TextFieldTapRegion(
              child: Material(
                color: color(VectorColor.bg2),
                elevation: 5,
                clipBehavior: Clip.antiAlias,
                shape: RoundedRectangleBorder(
                  borderRadius: BorderRadius.circular(7),
                  side: BorderSide(color: color(VectorColor.stroke2)),
                ),
                child: ListView.builder(
                  controller: scroll,
                  padding: EdgeInsets.zero,
                  itemExtent: rowHeight,
                  itemCount: t.options.length + 1,
                  itemBuilder: (_, i) {
                    final entry = t.options.elementAtOrNull(i);
                    final label =
                        entry?.path ??
                        (t.stale
                            ? 'Выбор недоступен · оставить текстом'
                            : t.options.isEmpty
                            ? 'Нет совпадений · оставить текстом'
                            : 'Оставить текстом');
                    final selected = index == i;
                    return InkWell(
                      key: ValueKey('pick-${entry?.kind.name}-${entry?.id}'),
                      canRequestFocus: false,
                      onTap: () => _pick(entry),
                      child: Ink(
                        color: selected ? color(VectorColor.accentSoft) : null,
                        padding: const EdgeInsets.symmetric(horizontal: 12),
                        child: Row(
                          children: [
                            VectorIcon(
                              switch (entry?.kind) {
                                QuickKind.member => Icons.person_outline,
                                QuickKind.group => Icons.layers_outlined,
                                QuickKind.stage => Icons.flag_outlined,
                                null => Icons.text_fields,
                              },
                              size: 16,
                              color: color(
                                entry == null
                                    ? VectorColor.text2
                                    : VectorColor.accent,
                              ),
                            ),
                            const SizedBox(width: 9),
                            Expanded(
                              child: Tooltip(
                                message: label,
                                child: Text(
                                  label,
                                  maxLines: 1,
                                  overflow: TextOverflow.ellipsis,
                                  style: TextStyle(
                                    fontSize: 13,
                                    color: entry == null
                                        ? color(VectorColor.text2)
                                        : null,
                                  ),
                                ),
                              ),
                            ),
                            if (selected ||
                                entry != null && entry == t.choice && index < 0)
                              VectorIcon(
                                Icons.check,
                                size: 15,
                                color: color(VectorColor.accent),
                              ),
                          ],
                        ),
                      ),
                    );
                  },
                ),
              ),
            ),
          ),
        ],
      );
    },
    child: TextField(
      key: widget.fieldKey,
      selectAllOnFocus: widget.onEdit == null ? null : false,
      controller: input,
      focusNode: focus,
      onTap: _refresh,
      onSubmitted: (_) => _submit(),
      textInputAction: TextInputAction.done,
      decoration: widget.decoration.copyWith(
        suffixIcon: widget.showButton
            ? ValueListenableBuilder(
                valueListenable: input,
                builder: (_, value, child) => value.text.trim().isEmpty
                    ? const SizedBox.shrink()
                    : IconButton(
                        tooltip: 'Создать задачу',
                        onPressed: widget.busy ? null : _submit,
                        icon: VectorIcon(
                          Icons.arrow_forward,
                          size: 16,
                          color: color(VectorColor.accent),
                        ),
                      ),
              )
            : null,
      ),
    ),
  );
}
