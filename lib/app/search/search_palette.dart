import 'dart:async';

import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';
import 'package:vector/shared/vector_icon.dart';
import 'package:vector/shared/vector_palette.dart';

import 'search_entries.dart';

/// The global search (Ctrl+K). Returns the chosen line or null.
Future<SearchEntry?> showSearchPalette(
  BuildContext context,
  List<SearchEntry> Function() read, {
  required Stream<void> changes,
  bool newTab = false,
  VoidCallback? onSeparate,
}) async {
  final color = context.appearance.color;
  var entries = read();
  var query = '', pending = '';
  Timer? timer;
  StreamSubscription<void>? subscription;
  var closed = false;
  var found = filterSearchEntries(entries, '');
  double height() => searchRowOffset(found, found.length, query) + 100;
  var preferredHeight = height();
  var index = 0;
  final scroll = ScrollController();
  final route = DialogRoute<SearchEntry?>(
    context: context,
    animationStyle: MediaQuery.disableAnimationsOf(context)
        ? AnimationStyle.noAnimation
        : null,
    builder: (ctx) => StatefulBuilder(
      builder: (ctx, update) {
        void refresh() {
          timer?.cancel();
          if (closed || !ctx.mounted) return;
          update(() {
            query = pending;
            found = filterSearchEntries(entries, query);
            preferredHeight = height();
            index = 0;
            if (scroll.hasClients) scroll.jumpTo(0);
          });
        }

        subscription ??= changes.listen((_) {
          if (closed || !ctx.mounted) return;
          entries = read();
          refresh();
        });
        void submit({bool separate = false, int? row}) {
          if (closed) return;
          if (query != pending) {
            if (row != null) return;
            refresh();
          }
          if (found.isEmpty) return;
          closed = true;
          if (separate) onSeparate?.call();
          Navigator.pop(ctx, found[row ?? index]);
        }

        final compact = MediaQuery.sizeOf(ctx).width < 560;
        final switching =
            !newTab && found.isNotEmpty && found[index].openRoute != null;
        double offset(int i) => searchRowOffset(found, i, query);
        void move(int delta) {
          if (query != pending) refresh();
          if (found.isEmpty) return;
          update(() => index = (index + delta).clamp(0, found.length - 1));
          if (scroll.hasClients) {
            final top = offset(index), bottom = offset(index + 1) + 12;
            if (top < scroll.offset) {
              scroll.jumpTo(top);
            } else if (bottom >
                scroll.offset + scroll.position.viewportDimension) {
              scroll.jumpTo(
                (bottom - scroll.position.viewportDimension).clamp(
                  0,
                  scroll.position.maxScrollExtent,
                ),
              );
            }
          }
        }

        return CallbackShortcuts(
          bindings: {
            const SingleActivator(LogicalKeyboardKey.enter, control: true): () {
              submit(separate: true);
            },
            const SingleActivator(LogicalKeyboardKey.arrowDown): () => move(1),
            const SingleActivator(LogicalKeyboardKey.arrowUp): () => move(-1),
            const SingleActivator(LogicalKeyboardKey.keyK, control: true): () =>
                Navigator.pop(ctx),
          },
          child: Dialog(
            alignment: Alignment.topCenter,
            backgroundColor: color(VectorColor.bg3),
            clipBehavior: Clip.antiAlias,
            insetPadding: EdgeInsets.only(
              top: MediaQuery.sizeOf(ctx).height * .12,
              left: 16,
              right: 16,
            ),
            shape: RoundedRectangleBorder(
              borderRadius: BorderRadius.circular(14),
            ),
            child: SizedBox(
              width: 600,
              height: preferredHeight.clamp(
                0,
                MediaQuery.sizeOf(ctx).height * .7,
              ),
              child: Column(
                children: [
                  Container(
                    height: 52,
                    alignment: Alignment.centerLeft,
                    padding: const EdgeInsets.symmetric(horizontal: 16),
                    decoration: BoxDecoration(
                      border: Border(
                        bottom: BorderSide(color: color(VectorColor.stroke2)),
                      ),
                    ),
                    child: TextField(
                      autofocus: true,
                      style: TextStyle(
                        fontSize: 15,
                        color: color(VectorColor.text1),
                      ),
                      decoration: InputDecoration(
                        isDense: true,
                        border: InputBorder.none,
                        contentPadding: EdgeInsets.zero,
                        prefixIconConstraints: const BoxConstraints.tightFor(
                          width: 30,
                          height: 20,
                        ),
                        prefixIcon: Align(
                          alignment: Alignment.centerLeft,
                          child: VectorIcon(
                            Icons.search,
                            size: 18,
                            color: color(VectorColor.text3),
                          ),
                        ),
                        hintText: newTab
                            ? 'Открыть в новой вкладке'
                            : 'Мысль, заметка, задача, проект или раздел',
                      ),
                      onChanged: (v) {
                        pending = v.trim();
                        timer?.cancel();
                        if (pending.isEmpty) {
                          refresh();
                          return;
                        }
                        timer = Timer(
                          const Duration(milliseconds: 90),
                          refresh,
                        );
                      },
                      onSubmitted: (_) => submit(),
                    ),
                  ),
                  Expanded(
                    child: ListView.builder(
                      padding: const EdgeInsets.symmetric(
                        horizontal: 6,
                        vertical: 6,
                      ),
                      controller: scroll,
                      itemCount: found.length,
                      itemBuilder: (_, i) => Column(
                        crossAxisAlignment: CrossAxisAlignment.stretch,
                        children: [
                          if (searchHeading(found, i))
                            SizedBox(
                              height: 21,
                              child: Align(
                                alignment: Alignment.centerLeft,
                                child: Padding(
                                  padding: const EdgeInsets.only(left: 10),
                                  child: Text(
                                    found.length == 1 &&
                                            found[i].kind == SearchKind.newTask
                                        ? 'Ничего не найдено'
                                        : found[i].group,
                                    style: TextStyle(
                                      fontSize: 11.5,
                                      fontWeight: FontWeight.w600,
                                      color: color(VectorColor.text3),
                                    ),
                                  ),
                                ),
                              ),
                            ),
                          _ResultRow(
                            entry: found[i],
                            query: query,
                            selected: i == index,
                            onTap: () => submit(row: i),
                          ),
                        ],
                      ),
                    ),
                  ),
                  Container(
                    height: 36,
                    decoration: BoxDecoration(
                      border: Border(
                        top: BorderSide(color: color(VectorColor.stroke2)),
                      ),
                    ),
                    padding: const EdgeInsets.symmetric(horizontal: 16),
                    child: Row(
                      children: [
                        for (final (key, action) in [
                          ('↑ ↓', 'Выбрать'),
                          (
                            'Enter',
                            found.isNotEmpty && found[index].idea != null
                                ? 'Изменить'
                                : switching
                                ? 'Перейти'
                                : 'Открыть',
                          ),
                          if (!newTab &&
                              !compact &&
                              (found.isEmpty || found[index].idea == null))
                            ('Ctrl+Enter', 'Новая вкладка'),
                          ('Esc', 'Закрыть'),
                        ])
                          Expanded(
                            flex: key == 'Ctrl+Enter' ? 3 : 2,
                            child: Text.rich(
                              TextSpan(
                                children: [
                                  TextSpan(
                                    text: key,
                                    style: TextStyle(
                                      color: color(VectorColor.text2),
                                      fontWeight: FontWeight.w600,
                                    ),
                                  ),
                                  TextSpan(text: '  $action'),
                                ],
                              ),
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                              style: TextStyle(
                                fontSize: 11.5,
                                color: color(VectorColor.text3),
                              ),
                            ),
                          ),
                      ],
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
  final chosen = await Navigator.of(context).push(route);
  closed = true;
  timer?.cancel();
  unawaited(subscription?.cancel());
  route.completed.whenComplete(scroll.dispose);
  return chosen;
}

class _ResultRow extends StatelessWidget {
  const _ResultRow({
    required this.entry,
    required this.query,
    required this.selected,
    required this.onTap,
  });
  final SearchEntry entry;
  final String query;
  final bool selected;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final color = context.appearance.color;
    final icon = switch (entry.kind) {
      SearchKind.openTab => entry.openRoute!.page.icon,
      SearchKind.project => Icons.layers_outlined,
      SearchKind.stage => Icons.flag_outlined,
      SearchKind.idea => Icons.lightbulb_outline,
      SearchKind.note => Icons.description_outlined,
      SearchKind.task => Icons.check_circle_outline,
      SearchKind.newTask => Icons.add,
      SearchKind.page => entry.page!.icon,
    };
    return Semantics(
      selected: selected,
      button: true,
      child: Material(
        color: selected ? color(VectorColor.accentSoft) : Colors.transparent,
        borderRadius: BorderRadius.circular(5),
        child: InkWell(
          onTap: onTap,
          borderRadius: BorderRadius.circular(5),
          child: Container(
            height: entry.expanded(query) ? 52 : 36,
            padding: const EdgeInsets.symmetric(horizontal: 10),
            child: Row(
              children: [
                VectorIcon(
                  icon,
                  size: 16,
                  color: color(
                    selected ? VectorColor.accent : VectorColor.text3,
                  ),
                ),
                const SizedBox(width: 9),
                Expanded(
                  flex: 2,
                  child: Column(
                    mainAxisAlignment: MainAxisAlignment.center,
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        entry.title,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: TextStyle(
                          fontSize: 13.5,
                          color: color(VectorColor.text1),
                        ),
                      ),
                      if (entry.expanded(query))
                        Text(
                          entry.detail(query),
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: TextStyle(
                            fontSize: 12,
                            color: color(
                              selected ? VectorColor.accent : VectorColor.text2,
                            ),
                          ),
                        ),
                    ],
                  ),
                ),
                if (entry.source.isNotEmpty) ...[
                  const SizedBox(width: 12),
                  Expanded(
                    child: Text(
                      entry.source,
                      textAlign: TextAlign.right,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: TextStyle(
                        fontSize: 12,
                        color: color(VectorColor.text3),
                      ),
                    ),
                  ),
                ],
                if (entry.openRoute != null) ...[
                  const SizedBox(width: 10),
                  VectorIcon(
                    Icons.north_east,
                    size: 15,
                    color: color(
                      selected ? VectorColor.accent : VectorColor.text3,
                    ),
                  ),
                ],
              ],
            ),
          ),
        ),
      ),
    );
  }
}
