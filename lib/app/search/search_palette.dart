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
  final input = FocusNode();
  var page = SearchPage(filterSearchEntries(entries, ''));
  var found = page.rows;
  const moreHeight = 36.0;
  double offset(int i) =>
      searchRowOffset(found, i, query) +
      (page.moreAfter >= 0 && i > page.moreAfter ? moreHeight : 0);
  double height() => offset(found.length) + 100;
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
        void refresh({bool changed = false}) {
          timer?.cancel();
          if (closed || !ctx.mounted) return;
          update(() {
            final retain = changed && pending == query;
            final task = retain && index >= 0 && index < found.length
                ? found[index].task
                : null;
            query = pending;
            page = SearchPage(
              filterSearchEntries(entries, query),
              limit: retain && page.shown > SearchPage.batch
                  ? page.shown
                  : SearchPage.batch,
            );
            found = page.rows;
            preferredHeight = height();
            // Never let Enter open a different task (or add a task) just
            // because the selected result disappeared while typing.
            index = task != null
                ? found.indexWhere((e) => identical(e.task, task))
                : retain && index < 0
                ? -1
                : 0;
            if ((!retain || task == null && index == 0) && scroll.hasClients) {
              scroll.jumpTo(0);
            }
          });
        }

        subscription ??= changes.listen((_) {
          if (closed || !ctx.mounted) return;
          entries = read();
          refresh(changed: true);
        });
        void submit({bool separate = false, SearchEntry? row}) {
          if (closed) return;
          if (query != pending) {
            if (row != null) return;
            refresh();
          }
          if (found.isEmpty || row != null && !found.contains(row)) return;
          if (row == null && index < 0) {
            input.requestFocus();
            return;
          }
          closed = true;
          if (separate) onSeparate?.call();
          Navigator.pop(ctx, row ?? found[index]);
        }

        final compact = MediaQuery.sizeOf(ctx).width < 560;
        final switching =
            !newTab &&
            found.isNotEmpty &&
            index >= 0 &&
            found[index].openRoute != null;

        void expand() {
          final creating =
              index >= 0 && found[index].kind == SearchKind.newTask;
          page.expand();
          if (creating) index = found.length - 1;
          preferredHeight = height();
        }

        void move(int delta) {
          if (query != pending) refresh();
          if (found.isEmpty) return;
          update(() {
            if (delta > 0 && index >= 0 && index == page.moreAfter) {
              expand();
            }
            index = (index + delta).clamp(0, found.length - 1);
          });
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
                  ListenableBuilder(
                    listenable: input,
                    builder: (_, field) => Container(
                      height: 52,
                      alignment: Alignment.centerLeft,
                      padding: const EdgeInsets.symmetric(horizontal: 16),
                      decoration: BoxDecoration(
                        border: Border(
                          bottom: BorderSide(
                            color: color(
                              input.hasPrimaryFocus
                                  ? VectorColor.accent
                                  : VectorColor.stroke2,
                            ),
                          ),
                        ),
                      ),
                      child: field,
                    ),
                    child: TextField(
                      focusNode: input,
                      // Returning from “Показать ещё” must not select and
                      // replace the entire query on the next keystroke.
                      selectAllOnFocus: false,
                      autofocus: true,
                      style: TextStyle(
                        fontSize: 15,
                        color: color(VectorColor.text1),
                      ),
                      decoration: InputDecoration(
                        isDense: true,
                        suffix: page.total == 0
                            ? null
                            : Semantics(
                                liveRegion: true,
                                child: Text(
                                  'Дела ${page.shown} из ${page.total}',
                                  style: TextStyle(
                                    fontSize: 12,
                                    fontWeight: FontWeight.w600,
                                    color: color(VectorColor.text2),
                                  ),
                                ),
                              ),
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
                      itemBuilder: (_, i) {
                        final entry = found[i];
                        return Column(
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
                                              found[i].kind ==
                                                  SearchKind.newTask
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
                              onTap: () => submit(row: entry),
                            ),
                            if (i == page.moreAfter)
                              SizedBox(
                                height: moreHeight,
                                child: TextButton.icon(
                                  style: TextButton.styleFrom(
                                    foregroundColor: color(VectorColor.accent),
                                    alignment: Alignment.centerLeft,
                                  ),
                                  onPressed: () {
                                    if (closed ||
                                        pending != query ||
                                        page.moreAfter != i ||
                                        !identical(found[i], entry)) {
                                      return;
                                    }
                                    update(expand);
                                    input.requestFocus();
                                  },
                                  icon: const VectorIcon(
                                    Icons.expand_more,
                                    size: 16,
                                  ),
                                  label: Text('Показать ещё ${page.next}'),
                                ),
                              ),
                          ],
                        );
                      },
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
                            index >= 0 &&
                                    found.isNotEmpty &&
                                    found[index].idea != null
                                ? 'Изменить'
                                : switching
                                ? 'Перейти'
                                : 'Открыть',
                          ),
                          if (!newTab &&
                              !compact &&
                              (index < 0 ||
                                  found.isEmpty ||
                                  found[index].idea == null))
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
  route.completed.whenComplete(() {
    input.dispose();
    scroll.dispose();
  });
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
