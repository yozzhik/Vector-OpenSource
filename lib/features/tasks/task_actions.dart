part of 'mine_page.dart';

class _TaskActions extends StatefulWidget {
  const _TaskActions({super.key, required this.page, required this.task});
  final MinePageState page;
  final JsonObject task;
  @override
  State<_TaskActions> createState() => _TaskActionsState();
}

class _TaskActionsState extends State<_TaskActions> {
  Color _c(VectorColor role) => context.appearance.color(role);
  final menu = MenuController();
  final trigger = FocusNode();
  final first = FocusNode();
  Timer? timer;
  bool pinned = false;
  TaskActionTarget? target;
  MinePageState get page => widget.page;
  JsonObject get data => page.widget.store.document.data;
  static const labels = inlineStatuses;

  @override
  void dispose() {
    timer?.cancel();
    if (page.activeActions == menu) page.activeActions = null;
    trigger.dispose();
    first.dispose();
    super.dispose();
  }

  void stale() {
    ScaffoldMessenger.of(context).showSnackBar(
      const SnackBar(
        content: Text('Задача или доступ изменились. Проверьте список.'),
      ),
    );
    page.change(() {});
  }

  void open({bool hover = false}) {
    timer?.cancel();
    if (!mounted ||
        page.writing ||
        !TickerMode.valuesOf(context).enabled ||
        ModalRoute.of(context)?.isCurrent != true) {
      return;
    }
    if (menu.isOpen && pinned) {
      if (!hover) menu.close();
      return;
    }
    if (!menu.isOpen) {
      final next = TaskActionTarget(data, widget.task);
      if (!next.current) {
        if (!hover) stale();
        return;
      }
      final previous = page.activeActions;
      if (hover && previous != null && previous != menu && previous.isOpen) {
        return;
      }
      previous?.close();
      target = next;
      page.activeActions = menu;
      menu.open();
    }
    pinned = !hover;
    if (pinned) {
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted && menu.isOpen) first.requestFocus();
      });
    }
  }

  void leave() {
    timer?.cancel();
    if (!pinned && menu.isOpen) {
      timer = Timer(const Duration(milliseconds: 200), () {
        if (mounted && menu.isOpen && !pinned) menu.close();
      });
    }
  }

  void choose(TaskActionTarget item, String value, bool owner) {
    if (!mounted || page.writing || !identical(item, target)) return;
    if ((owner ? item.assignee ?? '' : item.status) == value) return;
    try {
      if (owner) {
        page._saveRow(item.assign(data, value), reassigned: item);
      } else {
        page._saveStatus(item, value);
      }
    } on StateError {
      stale();
    }
  }

  Widget panel(BuildContext context) {
    final item = target!;
    final people = identical(data, item.data) && item.current
        ? item.people
        : <String, String>{};
    Widget section(String label) => Padding(
      padding: const EdgeInsets.fromLTRB(11, 7, 10, 4),
      child: Text(
        label,
        style: TextStyle(
          color: _c(VectorColor.text3),
          fontSize: 11,
          fontWeight: FontWeight.w600,
          letterSpacing: .6,
        ),
      ),
    );
    Widget option(MapEntry<String, String> e, {bool owner = false}) {
      final selected =
          (owner ? item.assignee ?? '' : item.status ?? 'todo') == e.key;
      final color = _c(selected ? VectorColor.accent : VectorColor.text1);
      return MenuItemButton(
        key: ValueKey('quick-${owner ? 'owner' : 'status'}-${e.key}'),
        focusNode: !owner && e.key == 'todo' ? first : null,
        requestFocusOnHover: false,
        onPressed: () => choose(item, e.key, owner),
        style: ButtonStyle(
          animationDuration: Duration.zero,
          minimumSize: const WidgetStatePropertyAll(Size(0, 32)),
          padding: const WidgetStatePropertyAll(
            EdgeInsets.symmetric(horizontal: 10),
          ),
          shape: WidgetStatePropertyAll(
            RoundedRectangleBorder(borderRadius: BorderRadius.circular(4)),
          ),
          overlayColor: WidgetStatePropertyAll(_c(VectorColor.active)),
          backgroundColor: WidgetStatePropertyAll(
            selected ? _c(VectorColor.accentSoft) : Colors.transparent,
          ),
        ),
        child: Semantics(
          selected: selected,
          child: Row(
            children: [
              Expanded(
                child: Text(
                  e.value,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(
                    color: color,
                    fontSize: 13.5,
                    fontWeight: selected ? FontWeight.w600 : FontWeight.w400,
                  ),
                ),
              ),
              if (selected) VectorIcon(Icons.check, size: 15, color: color),
            ],
          ),
        ),
      );
    }

    return MouseRegion(
      onEnter: (_) => timer?.cancel(),
      onExit: (_) => leave(),
      child: SizedBox(
        width: 226,
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            section('СТАТУС'),
            for (final e in labels.entries) option(e),
            if (people.isNotEmpty) ...[
              Divider(height: 10, color: _c(VectorColor.stroke2)),
              section('ИСПОЛНИТЕЛЬ'),
              for (final e in people.entries) option(e, owner: true),
            ],
          ],
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final task = widget.task;
    final done = task['status'] == 'done';
    final title = task['title'];
    final locked = !TaskActionTarget(data, task).writable;
    final status = labels[task['status']] ?? labels['todo'];
    return MenuAnchor(
      controller: menu,
      onClose: () {
        timer?.cancel();
        if (page.activeActions == menu) page.activeActions = null;
        if (pinned && mounted && trigger.canRequestFocus) {
          trigger.requestFocus();
        }
        pinned = false;
      },
      style: MenuStyle(
        elevation: const WidgetStatePropertyAll(3),
        padding: const WidgetStatePropertyAll(EdgeInsets.all(5)),
        backgroundColor: WidgetStatePropertyAll(_c(VectorColor.bg3)),
        surfaceTintColor: const WidgetStatePropertyAll(Colors.transparent),
        side: WidgetStatePropertyAll(
          BorderSide(color: _c(VectorColor.stroke3)),
        ),
        shape: WidgetStatePropertyAll(
          RoundedRectangleBorder(borderRadius: BorderRadius.circular(7)),
        ),
      ),
      menuChildren: [Builder(builder: panel)],
      builder: (_, controller, _) => MouseRegion(
        onEnter: (_) {
          timer?.cancel();
          if (!controller.isOpen) {
            timer = Timer(
              const Duration(milliseconds: 320),
              () => open(hover: true),
            );
          }
        },
        onExit: (_) => leave(),
        child: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            SizedBox(
              width: 36,
              child: Checkbox(
                key: ValueKey(done),
                value: done,
                semanticLabel: done
                    ? 'Вернуть в работу $title'
                    : 'Завершить $title',
                activeColor: _c(VectorColor.accent),
                checkColor: _c(VectorColor.onAccent),
                side: BorderSide(color: _c(VectorColor.text4), width: 1.2),
                onChanged: page.writing || locked
                    ? null
                    : (_) {
                        timer?.cancel();
                        if (menu.isOpen) menu.close();
                        try {
                          page._saveStatus(
                            TaskActionTarget(data, task),
                            done ? 'todo' : 'done',
                          );
                        } on StateError {
                          stale();
                        }
                      },
              ),
            ),
            Tooltip(
              message: locked ? 'Только чтение' : 'Статус · $status',
              child: TextButton(
                key: ValueKey('task-actions-${task['id']}'),
                focusNode: trigger,
                onPressed: page.writing || locked ? null : open,
                style:
                    TextButton.styleFrom(
                      animationDuration: Duration.zero,
                      minimumSize: const Size(34, 34),
                      padding: EdgeInsets.zero,
                      tapTargetSize: MaterialTapTargetSize.shrinkWrap,
                      foregroundColor: _c(VectorColor.accent),
                      backgroundColor: controller.isOpen
                          ? _c(VectorColor.accentSoft)
                          : Colors.transparent,
                      shape: RoundedRectangleBorder(
                        borderRadius: BorderRadius.circular(5),
                      ),
                    ).copyWith(
                      side: WidgetStateProperty.resolveWith(
                        (states) => states.contains(WidgetState.focused)
                            ? BorderSide(color: _c(VectorColor.accent))
                            : BorderSide.none,
                      ),
                    ),
                child:
                    (task['status'] ?? 'todo') == 'todo' && !controller.isOpen
                    ? RevealedAction(
                        child: statusGlyph(context, task['status']),
                      )
                    : statusGlyph(context, task['status']),
              ),
            ),
            const SizedBox(width: 6),
          ],
        ),
      ),
    );
  }
}
